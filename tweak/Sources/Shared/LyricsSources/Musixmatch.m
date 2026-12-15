// Lyrics from Musixmatch. It is the catalog Spotify licenses, and for part of it Musixmatch also
// has the time of every word (richsync), which Spotify never sends. The token is an anonymous one
// asked for as Musixmatch's iOS app, so Musixmatch learns the track's id and nothing of the Spotify
// account. It is the one source that matches by Spotify's own track id, so it never has to guess at
// a title, and what it learns about the track is passed to the sources asked after it. A local file has
// no id, so for one the matcher searches by its names and length (q_track, q_artist, q_album, q_duration).
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"
#import "Shared/LocalFiles/LocalFiles.h"

static NSString *const kAPI = @"https://apic-appmobile.musixmatch.com/ws/1.1/";
static NSString *const kAppID = @"mac-ios-v2.0";
static NSString *const kTokenKey = @"spotifyglass.musixmatch.token";
static const NSTimeInterval kTimeout = SGLyricsRequestTimeoutSeconds;
// After Musixmatch refused a token, typically with a captcha, it is not asked again for this long.
static const NSTimeInterval kTokenPause = SGLyricsCredentialPauseSeconds;
// A pause this long between two richsync lines gets a ♪ line, so Spotify's page does not hold the last one.
static const NSInteger kBreakMs = 3000;
static const NSUInteger kKeptTracks = 40;

// Main queue only. NSNull is kept for a track Musixmatch has nothing for.
@interface SGMusixmatchLookup : NSObject
@property (nonatomic, strong) SGLyricsRequestContext *transport;
@property (nonatomic, strong) NSMutableArray *subscribers;
@end
@implementation SGMusixmatchLookup
@end

static NSMutableDictionary<NSString *, id> *sg_kept;
static NSMutableDictionary<NSString *, SGMusixmatchLookup *> *sg_waiting;
static NSMutableArray<void (^)(NSString *, SGLyricsRequestContext *)> *sg_tokenWaiting;
static SGLyricsRequestContext *sg_tokenRequest;
static NSDate *sg_tokenRefused;
static BOOL sg_tokenFailed;
// Musixmatch's own id of a track, by Spotify's, as the lyrics call matched it; translations go by it.
static NSMutableDictionary<NSString *, NSString *> *sg_commontracks;
// The community translations, by track and language: those answered, and those still being asked for.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_translations;
static NSMutableDictionary<NSString *, SGMusixmatchLookup *> *sg_translationsWaiting;

static void setUp(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_kept = [NSMutableDictionary dictionary];
        sg_waiting = [NSMutableDictionary dictionary];
        sg_tokenWaiting = [NSMutableArray array];
        sg_commontracks = [NSMutableDictionary dictionary];
        sg_translations = [NSMutableDictionary dictionary];
        sg_translationsWaiting = [NSMutableDictionary dictionary];
    });
}

// Keys contain dots ("track.richsync.get"), so the path is split on slashes.
static id dig(id value, NSString *path) {
    for (NSString *key in [path componentsSeparatedByString:@"/"]) {
        if (![value isKindOfClass:NSDictionary.class]) return nil;
        value = value[key];
    }
    return value;
}

static BOOL truthy(id value) {
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

// A number Musixmatch gives, 0 when it gives none: a null is NSNull, which answers no number's selector.
static NSInteger integerOf(id value) {
    double number;
    return SGLyricsNumber(value, &number) ? (NSInteger)number : 0;
}

static NSInteger msOf(id seconds) {
    return SGLyricsSecondsToMs(seconds);
}

static id jsonOf(id text) {
    if ([text isKindOfClass:NSString.class]) text = [text dataUsingEncoding:NSUTF8StringEncoding];
    return [text isKindOfClass:NSData.class] ? [NSJSONSerialization JSONObjectWithData:text options:0 error:nil] : nil;
}

// token.get answers a request without the app's headers with a captcha.
static NSURLRequest *requestFor(NSString *method, NSDictionary<NSString *, NSString *> *query) {
    NSURLComponents *url = [NSURLComponents componentsWithString:[kAPI stringByAppendingString:method]];
    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray arrayWithObjects:
        [NSURLQueryItem queryItemWithName:@"format" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"app_id" value:kAppID], nil];
    [query enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
        [items addObject:[NSURLQueryItem queryItemWithName:name value:value]];
    }];
    url.queryItems = items;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:kTimeout];
    SGLyricsMarkRequest(request);
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"10.1.1" forHTTPHeaderField:@"x-mxm-app-version"];
    [request setValue:@"Musixmatch/2025120901 CFNetwork/3860.300.31 Darwin/25.2.0" forHTTPHeaderField:@"X-User-Agent"];
    return request;
}

static void call(SGLyricsRequestContext *context, NSString *method, NSDictionary<NSString *, NSString *> *query, void (^done)(NSDictionary *message)) {
    if (context.cancelled) return;
    NSURLRequest *request = requestFor(method, query);
    if (SGLyricsRemotePathBlocked()) {
        [context noteFailure:YES];
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil); });
        return;
    }
    if (SGLyricsSkipRateLimitedHost(context, request.URL)) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil); });
        return;
    }
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (context.cancelled) return;
        SGLyricsNoteReply(response, error);
        [context noteResponse:response error:error];
        id message = dig(jsonOf(data), @"message");
        NSInteger status = integerOf(dig(message, @"header/status_code"));
        [context noteFailure:!message || (status != 200 && status != 404)];
        if (error || !message) SGLog(@"musixmatch: %@ failed: status %ld, error %@ (%ld)", method, (long)[(NSHTTPURLResponse *)response statusCode], error.domain, (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!context.cancelled) done([message isKindOfClass:NSDictionary.class] ? message : nil);
        });
    });
    if (!context || [context trackTask:task]) [task resume];
}

static void withToken(SGLyricsRequestContext *context, void (^use)(NSString *token)) {
    NSString *token = [NSUserDefaults.standardUserDefaults stringForKey:kTokenKey];
    if (token.length) {
        use(token);
        return;
    }
    if (sg_tokenRefused && -sg_tokenRefused.timeIntervalSinceNow < kTokenPause) {
        [context noteFailure:sg_tokenFailed];
        use(nil);
        return;
    }
    void (^waiter)(NSString *, SGLyricsRequestContext *) = ^(NSString *token, SGLyricsRequestContext *transport) {
        [context noteFailure:transport.failed];
        context.rateLimitUntil = MAX(context.rateLimitUntil,transport.rateLimitUntil);
        if (!context.cancelled) use(token);
    };
    [sg_tokenWaiting addObject:waiter];
    __weak id weakWaiter = waiter;
    [context onCancel:^{
        void (^detach)(void) = ^{
            if (weakWaiter) [sg_tokenWaiting removeObjectIdenticalTo:weakWaiter];
            if (!sg_tokenWaiting.count) {
                SGLyricsRequestContext *request = sg_tokenRequest;
                sg_tokenRequest = nil;
                [request cancelRequests];
            }
        };
        if (NSThread.isMainThread) detach();
        else dispatch_async(dispatch_get_main_queue(), detach);
    }];
    if (sg_tokenWaiting.count > 1) return;
    SGLyricsRequestContext *request = sg_tokenRequest = [SGLyricsRequestContext new];
    request.bulk = context.bulk;
    call(request, @"token.get", @{}, ^(NSDictionary *message) {
        if (sg_tokenRequest != request) return;
        sg_tokenRequest = nil;
        id fresh = dig(message, @"body/user_token");
        BOOL usable = [fresh isKindOfClass:NSString.class] && [fresh length] && ![fresh isEqualToString:@"UpgradeRequired"];
        [request noteFailure:!usable];
        SGLog(@"musixmatch: token %@ (status %@, hint %@)", usable ? @"received" : @"refused", dig(message, @"header/status_code"), dig(message, @"header/hint"));
        if (usable) [NSUserDefaults.standardUserDefaults setObject:fresh forKey:kTokenKey];
        else if (!SGLyricsRemotePathBlocked() &&
                 (request.rateLimitUntil <= 0 || !SGLyricsHostCooldownActive(@"apic-appmobile.musixmatch.com", request.bulk))) {
            sg_tokenRefused = NSDate.date;
            sg_tokenFailed = request.failed;
        }
        NSArray *waiting = [sg_tokenWaiting copy];
        [sg_tokenWaiting removeAllObjects];
        [request finishRequests];
        for (void (^waiter)(NSString *, SGLyricsRequestContext *) in waiting) waiter(usable ? fresh : nil, request);
    });
}

#pragma mark - the three shapes Musixmatch has lyrics in

// [{ "ts": 27.16, "te": 28.25, "x": "I've been tryna call", "l": [{ "c": "I've", "o": 0.03 }, { "c": " ", "o": 0.41 }, …] }]
// o is from the line's start. A space entry ends the word before it; a word can come in more than
// one entry ("Milion", "+", ","), so everything between two spaces is one word.
static SGKaraokeLine *richsyncLine(NSDictionary *entry, NSInteger start, NSInteger end) {
    if (start < 0 || end < 0) return nil;
    NSMutableArray<SGKaraokePiece *> *pieces = [NSMutableArray array];
    id parts = entry[@"l"];
    for (NSDictionary *part in [parts isKindOfClass:NSArray.class] ? parts : @[]) {
        id text = dig(part, @"c");
        if (![text isKindOfClass:NSString.class]) continue;
        SGKaraokePiece *piece = [SGKaraokePiece new];
        piece.text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSInteger offset = msOf(part[@"o"]);
        if (offset < 0 || offset > SGKaraokeMaxTimeMs - start) return nil;
        piece.start = start + offset;
        [pieces addObject:piece];
    }
    // An entry has no end of its own: a word is sung until the next one starts, past any space between
    // them, and the last until the space after it or the line's end.
    NSInteger until = end;
    BOOL passed = NO;   // a word or a space comes after this entry
    for (SGKaraokePiece *piece in pieces.reverseObjectEnumerator) {
        if (piece.text.length) piece.end = MAX(until, piece.start);
        if (piece.text.length || !passed) until = piece.start;
        passed = YES;
    }
    return SGKaraokePieceLine(pieces, start, end);
}

SGLyricsResult *SGMusixmatchRichsyncResult(id body) {
    if (![body isKindOfClass:NSArray.class]) return nil;
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray<SGKaraokeLine *> *karaoke = [NSMutableArray array];
    for (NSDictionary *entry in body) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        SGKaraokeLine *line = richsyncLine(entry, msOf(entry[@"ts"]), msOf(entry[@"te"]));
        if (!line) continue;
        if (karaoke.count && line.start - karaoke.lastObject.end >= kBreakMs) {
            [starts addObject:@(karaoke.lastObject.end)];
            [texts addObject:@"♪"];
        }
        id text = entry[@"x"];
        [starts addObject:@(line.start)];
        [texts addObject:[text isKindOfClass:NSString.class] ? text : SGKaraokeLineText(line)];
        [karaoke addObject:line];
    }
    if (!karaoke.count) return nil;
    [starts addObject:@(karaoke.lastObject.end)];
    [texts addObject:@""];
    SGLyricsResult *lyrics = [SGLyricsResult new];
    lyrics.synced = lyrics.wordTimed = YES;
    lyrics.starts = starts;
    lyrics.texts = texts;
    lyrics.karaokeLines = karaoke;
    return lyrics;
}

// [{ "text": "Yeah, yeah", "time": { "total": 3.32 } }, …, { "text": "", "time": { "total": 241.15 } }]
// An empty text is a break, and the last one marks the end.
static SGLyricsResult *fromSubtitles(id body) {
    if (![body isKindOfClass:NSArray.class] || ![body count]) return nil;
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSArray *lines = body;
    for (NSUInteger i = 0; i < lines.count; i++) {
        id text = dig(lines[i], @"text");
        BOOL last = i + 1 == lines.count;
        if (![text isKindOfClass:NSString.class]) text = @"";
        NSInteger start = msOf(dig(lines[i], @"time/total"));
        if (start < 0) continue;
        [starts addObject:@(start)];
        [texts addObject:last ? @"" : ([text length] ? text : @"♪")];
    }
    SGLyricsResult *lyrics = [SGLyricsResult new];
    lyrics.synced = YES;
    lyrics.starts = starts;
    lyrics.texts = texts;
    lyrics.karaokeLines = SGKaraokeEstimatedLines(starts, texts);
    return lyrics.karaokeLines ? lyrics : nil;
}

static SGLyricsResult *fromPlain(id body) {
    if (![body isKindOfClass:NSString.class] || ![body length]) return nil;
    return SGLyricsPlainResult([body componentsSeparatedByString:@"\n"]);
}

// macro.subtitles.get runs the matcher and every lookup in one call; the best shape it has wins.
static SGLyricsResult *fromCalls(NSDictionary *calls) {
    if (truthy(dig(calls, @"matcher.track.get/message/body/track/instrumental"))) return nil;
    id richsync = dig(calls, @"track.richsync.get/message/body/richsync");
    SGLyricsResult *lyrics = nil;
    if (richsync && !truthy(dig(richsync, @"restricted"))) lyrics = SGMusixmatchRichsyncResult(jsonOf(dig(richsync, @"richsync_body")));
    if (lyrics) return lyrics;
    id list = dig(calls, @"track.subtitles.get/message/body/subtitle_list");
    id subtitle = [list isKindOfClass:NSArray.class] && [list count] ? dig([list firstObject], @"subtitle") : nil;
    if (subtitle && !truthy(dig(subtitle, @"restricted"))) lyrics = fromSubtitles(jsonOf(dig(subtitle, @"subtitle_body")));
    if (lyrics) return lyrics;
    id plain = dig(calls, @"track.lyrics.get/message/body/lyrics");
    return plain && !truthy(dig(plain, @"restricted")) ? fromPlain(dig(plain, @"lyrics_body")) : nil;
}

#pragma mark - asking

static void noteCommontrack(NSString *trackID, id commontrack) {
    if ([commontrack respondsToSelector:@selector(stringValue)]) commontrack = [commontrack stringValue];
    if (![commontrack isKindOfClass:NSString.class] || ![commontrack length] || [commontrack isEqualToString:@"0"]) return;
    if (sg_commontracks.count >= kKeptTracks) [sg_commontracks removeAllObjects];
    sg_commontracks[trackID] = commontrack;
}

static void finish(SGLyricsRequestContext *context, NSString *trackID, SGLyricsResult *lyrics, BOOL answered) {
    SGMusixmatchLookup *lookup = sg_waiting[trackID];
    if (lookup.transport != context || context.cancelled) return;
    if (answered && !context.failed && (lyrics || context.definiteMiss || context.emptyNameSearch)) {
        if (sg_kept.count >= kKeptTracks) [sg_kept removeAllObjects];
        sg_kept[trackID] = lyrics ?: NSNull.null;
    }
    NSArray *waiting = [lookup.subscribers copy];
    [lookup.subscribers removeAllObjects];
    [sg_waiting removeObjectForKey:trackID];
    [context finishRequests];
    for (void (^done)(SGLyricsResult *, SGLyricsRequestContext *) in waiting) done(lyrics, context);
}

// What the matcher settled on, kept even when Musixmatch may show no lyrics: the sources asked after
// this one search by name, and this is the best name anyone has.
static SGLyricsResult *withTrack(SGLyricsResult *lyrics, id track) {
    if (![track isKindOfClass:NSDictionary.class]) return lyrics;
    SGLyricsResult *result = lyrics ?: [SGLyricsResult new];
    id title = track[@"track_name"], artist = track[@"artist_name"], album = track[@"album_name"];
    if ([title isKindOfClass:NSString.class]) result.title = title;
    if ([artist isKindOfClass:NSString.class]) result.artist = artist;
    if ([album isKindOfClass:NSString.class]) result.album = album;
    result.seconds = integerOf(track[@"track_length"]);
    result.instrumental = truthy(track[@"instrumental"]);
    return result;
}

// `match` is what the matcher goes by: Spotify's id, or a local file's names.
static void ask(SGLyricsRequestContext *context, NSString *trackID, NSDictionary<NSString *, NSString *> *match, BOOL renewToken) {
    withToken(context, ^(NSString *token) {
        if (!token) {
            finish(context, trackID, nil, NO);
            return;
        }
        NSMutableDictionary<NSString *, NSString *> *query = [@{
            @"usertoken": token,
            @"namespace": @"lyrics_richsynched",
            @"subtitle_format": @"mxm",
            @"optional_calls": @"track.richsync",
            @"richsync_compact_type": @"words",
        } mutableCopy];
        [query addEntriesFromDictionary:match];
        call(context, @"macro.subtitles.get", query, ^(NSDictionary *message) {
            NSInteger status = integerOf(dig(message, @"header/status_code"));
            if (status == 401 && renewToken) {
                SGLog(@"musixmatch: token no longer accepted (hint %@), asking for a new one", dig(message, @"header/hint"));
                [NSUserDefaults.standardUserDefaults removeObjectForKey:kTokenKey];
                ask(context, trackID, match, NO);
                return;
            }
            if (status == 401) {
                [NSUserDefaults.standardUserDefaults removeObjectForKey:kTokenKey];
                sg_tokenRefused = NSDate.date;
                sg_tokenFailed = YES;
            }
            id calls = dig(message, @"body/macro_calls");
            if (status != 200 || ![calls isKindOfClass:NSDictionary.class] || ![calls count]) {
                [context noteFailure:YES];
                finish(context, trackID, nil, NO);
                return;
            }
            NSInteger matcherStatus = integerOf(dig(calls, @"matcher.track.get/message/header/status_code"));
            BOOL unmatched = matcherStatus == 404;
            BOOL emptyNameSearch = match[@"q_track"] && unmatched;
            for (id reply in [calls allValues]) {
                NSInteger substatus = integerOf(dig(reply, @"message/header/status_code"));
                [context noteFailure:substatus != 200 && substatus != 404];
                if (substatus != 200 && substatus != 404) emptyNameSearch = NO;
            }
            if (emptyNameSearch) context.emptyNameSearch = ^(SGLyricsQuery *again, void (^done)(SGLyricsResult *)) {
                // The refined name is a different search, not the cached miss for the original title.
                if (sg_kept[again.trackID] == NSNull.null) [sg_kept removeObjectForKey:again.trackID];
                SGMusixmatchAsk(again, done);
            };
            noteCommontrack(trackID, dig(calls, @"matcher.track.get/message/body/track/commontrack_id"));
            SGLyricsResult *lyrics = fromCalls(calls);
            BOOL instrumental = truthy(dig(calls, @"matcher.track.get/message/body/track/instrumental"));
            BOOL lyricsSubcallsPresent =
                dig(calls, @"track.lyrics.get/message/header/status_code") != nil &&
                dig(calls, @"track.subtitles.get/message/header/status_code") != nil;
            BOOL confirmedMiss = unmatched || (matcherStatus == 200 && lyricsSubcallsPresent);
            if (!lyrics && !instrumental && !context.failed && !emptyNameSearch && confirmedMiss)
                context.definiteMiss = YES;
            BOOL answered = lyrics != nil || instrumental || confirmedMiss || emptyNameSearch;
            SGLog(@"musixmatch: %@", !lyrics ? @"no lyrics it may show"
                  : lyrics.wordTimed ? [NSString stringWithFormat:@"%lu word timed lines", (unsigned long)lyrics.karaokeLines.count]
                  : lyrics.synced ? [NSString stringWithFormat:@"%lu line timed lines", (unsigned long)lyrics.karaokeLines.count]
                  : [NSString stringWithFormat:@"%lu untimed lines", (unsigned long)lyrics.texts.count]);
            finish(context, trackID, withTrack(lyrics, dig(calls, @"matcher.track.get/message/body/track")), answered);
        });
    });
}

// What the matcher goes by: Spotify's id, or for a local file, which has none, its names and length to
// search by. nil when there is nothing to go by.
static NSDictionary<NSString *, NSString *> *matchFor(NSString *trackID, NSString *title, NSString *artist, NSString *album, NSInteger seconds) {
    if (!trackID.length) return nil;
    if (!SGLocalFileIs(trackID)) return @{@"track_spotify_id": trackID};
    if (!title.length) return nil;
    NSMutableDictionary<NSString *, NSString *> *match = [NSMutableDictionary dictionaryWithObject:title forKey:@"q_track"];
    match[@"q_artist"] = artist;
    match[@"q_album"] = album;
    if (seconds > 0) match[@"q_duration"] = [NSString stringWithFormat:@"%ld", (long)seconds];
    return match;
}

SGLyricsAsk SGMusixmatchAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *lyrics)) {
    setUp();
    NSString *trackID = query.trackID;
    NSDictionary<NSString *, NSString *> *match = matchFor(trackID, query.title, query.artist, query.album, query.seconds);
    if (!match) {
        done(nil);
        return;
    }
    id kept = sg_kept[trackID];
    if (kept) {
        if (kept == NSNull.null) query.requestContext.definiteMiss = YES;
        done(kept == NSNull.null ? nil : kept);
        return;
    }
    if (query.requestContext.cancelled) return;
    SGMusixmatchLookup *lookup = sg_waiting[trackID];
    BOOL start = lookup == nil;
    if (start) {
        lookup = [SGMusixmatchLookup new];
        lookup.transport = [SGLyricsRequestContext new];
        lookup.transport.bulk = query.requestContext.bulk;
        lookup.subscribers = [NSMutableArray array];
        sg_waiting[trackID] = lookup;
    }
    void (^completed)(SGLyricsResult *, SGLyricsRequestContext *) = ^(SGLyricsResult *result, SGLyricsRequestContext *transport) {
        if (query.requestContext.cancelled) return;
        [query.requestContext noteFailure:transport.failed];
        query.requestContext.rateLimitUntil = transport.rateLimitUntil;
        query.requestContext.definiteMiss = transport.definiteMiss;
        query.requestContext.emptyNameSearch = transport.emptyNameSearch;
        done(result);
    };
    [lookup.subscribers addObject:completed];
    __weak SGMusixmatchLookup *weakLookup = lookup;
    __weak id weakCompleted = completed;
    [query.requestContext onCancel:^{
        void (^retire)(void) = ^{
            SGMusixmatchLookup *active = weakLookup;
            if (!active || sg_waiting[trackID] != active) return;
            if (weakCompleted) [active.subscribers removeObjectIdenticalTo:weakCompleted];
            if (!active.subscribers.count) {
                [sg_waiting removeObjectForKey:trackID];
                [active.transport cancelRequests];
            }
        };
        if (NSThread.isMainThread) retire();
        else dispatch_async(dispatch_get_main_queue(), retire);
    }];
    if (start) ask(lookup.transport, trackID, match, YES);
};

#pragma mark - translations

// The community's translations of a track's lines, by the line's text as SGMusixmatchLineKey makes it.
// Musixmatch pages them; a page that brings no line not seen yet ends the paging, whatever the API
// does with the page number.
static const NSInteger kTranslationPage = 100, kTranslationPages = 5;

// Musixmatch's codes for the Lyrics page's languages where they differ, tried in turn until one has
// lines. Asked on 5 October 2026: zh-Hans and zh-Hant had no lines where zh (Simplified) and z1
// (Traditional) had, and Norwegian is kept under nb on some tracks and no on others.
static NSArray<NSString *> *codesFor(NSString *language) {
    NSDictionary<NSString *, NSArray<NSString *> *> *codes = @{@"zh-Hans": @[@"zh"], @"zh-Hant": @[@"z1"], @"nb": @[@"nb", @"no"]};
    return codes[language] ?: @[language];
}

// What a page's status says about the answer: lost on the way or to a busy server is asked again later.
static BOOL lostStatus(NSInteger status) {
    return status == 0 || status == 429 || status >= 500;
}

NSString *SGMusixmatchLineKey(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    NSString *folded = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *word in [folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]) {
        if (word.length) [words addObject:word];
    }
    return [words componentsJoinedByString:@" "];
}

// done gets Musixmatch's status for the paging: 200 once it is over, the first other one where it stopped,
// 0 for a page that never came.
static void translationPage(SGLyricsRequestContext *context, NSString *token, NSString *commontrack, NSString *code,
                            NSInteger page, NSMutableDictionary<NSString *, NSString *> *found, void (^done)(NSInteger status)) {
    if (context.cancelled) return;
    call(context, @"crowd.track.translations.get", @{
        @"usertoken": token, @"commontrack_id": commontrack, @"selected_language": code,
        @"comment_format": @"text", @"part": @"user", @"translation_fields_set": @"minimal",
        @"page": @(page).stringValue, @"page_size": @(kTranslationPage).stringValue,
    }, ^(NSDictionary *message) {
        if (context.cancelled) return;
        NSInteger status = integerOf(dig(message, @"header/status_code"));
        if (status != 200) {
            done(status);
            return;
        }
        id list = dig(message, @"body/translations_list");
        NSUInteger before = found.count;
        for (id entry in [list isKindOfClass:NSArray.class] ? list : @[]) {
            id snippet = dig(entry, @"translation/snippet"), text = dig(entry, @"translation/description");
            if (![snippet isKindOfClass:NSString.class] || ![text isKindOfClass:NSString.class] || ![text length]) continue;
            NSString *key = SGMusixmatchLineKey(snippet);
            if (key.length && ![text isEqualToString:snippet]) found[key] = text;
        }
        BOOL more = found.count > before && [list count] >= 20 && page < kTranslationPages;
        if (more) translationPage(context, token, commontrack, code, page + 1, found, done);
        else done(200);
    });
}

// Each of the language's codes in turn, until one has lines.
static void translationsIn(SGLyricsRequestContext *context, NSString *token, NSString *commontrack,
                           NSArray<NSString *> *codes, NSMutableDictionary<NSString *, NSString *> *found,
                           void (^done)(NSInteger status)) {
    if (context.cancelled) return;
    translationPage(context, token, commontrack, codes.firstObject, 1, found, ^(NSInteger status) {
        if (context.cancelled) return;
        if (status == 200 && !found.count && codes.count > 1) {
            translationsIn(context, token, commontrack, [codes subarrayWithRange:NSMakeRange(1, codes.count - 1)], found, done);
            return;
        }
        done(status);
    });
}

// done gets what was found, and whether it is Musixmatch's whole answer rather than one cut short.
static void askTranslations(SGLyricsRequestContext *context, NSString *trackID, NSString *language, BOOL renewToken,
                            void (^done)(NSDictionary<NSString *, NSString *> *found, BOOL answered)) {
    if (context.cancelled) return;
    // A local file is matched by the names it goes by, its key's edit over its tags, as its lyrics were.
    NSDictionary *local = SGLocalFileInfo(trackID);
    NSDictionary<NSString *, NSString *> *match = matchFor(trackID, local[@"title"], local[@"artist"], local[@"album"], [local[@"seconds"] integerValue]);
    if (!match) {
        done(nil, YES);
        return;
    }
    withToken(context, ^(NSString *token) {
        if (context.cancelled) return;
        if (!token) {
            done(nil, NO);
            return;
        }
        // As ask() does: a token Musixmatch no longer takes is dropped and a new one asked for, once.
        void (^ended)(NSInteger, NSDictionary *) = ^(NSInteger status, NSDictionary *found) {
            if (context.cancelled) return;
            if (status == 401 && renewToken) {
                SGLog(@"musixmatch: token no longer accepted for translations, asking for a new one");
                [NSUserDefaults.standardUserDefaults removeObjectForKey:kTokenKey];
                askTranslations(context, trackID, language, NO, done);
                return;
            }
            done(found, !lostStatus(status) && status != 401);
        };
        void (^translate)(NSString *) = ^(NSString *commontrack) {
            NSMutableDictionary<NSString *, NSString *> *found = [NSMutableDictionary dictionary];
            translationsIn(context, token, commontrack, codesFor(language), found, ^(NSInteger status) { ended(status, found); });
        };
        // The lyrics call has usually matched the track already; the matcher is asked only when it has not.
        NSString *known = sg_commontracks[trackID];
        if (known) {
            translate(known);
            return;
        }
        NSMutableDictionary<NSString *, NSString *> *query = [match mutableCopy];
        query[@"usertoken"] = token;
        call(context, @"matcher.track.get", query, ^(NSDictionary *message) {
            if (context.cancelled) return;
            NSInteger status = integerOf(dig(message, @"header/status_code"));
            noteCommontrack(trackID, dig(message, @"body/track/commontrack_id"));
            NSString *commontrack = status == 200 ? sg_commontracks[trackID] : nil;
            if (commontrack) translate(commontrack);
            else ended(status, nil);
        });
    });
}

SGLyricsRequestContext *SGMusixmatchTranslationsIn(SGLyricsRequestContext *context, NSString *trackID, NSString *language,
                                                   void (^done)(NSDictionary<NSString *, NSString *> *byLine)) {
    setUp();
    if (!context) context = [SGLyricsRequestContext new];
    if (context.cancelled) return context;
    if (!trackID.length || !language.length) {
        done(nil);
        return context;
    }
    NSString *memo = [NSString stringWithFormat:@"%@|%@", trackID, language];
    NSDictionary *known = sg_translations[memo];
    if (known) {
        done(known.count ? known : nil);
        return context;
    }
    SGMusixmatchLookup *lookup = sg_translationsWaiting[memo];
    BOOL start = lookup == nil;
    if (start) {
        lookup = [SGMusixmatchLookup new];
        lookup.transport = [SGLyricsRequestContext new];
        lookup.transport.bulk = context.bulk;
        lookup.subscribers = [NSMutableArray array];
        sg_translationsWaiting[memo] = lookup;
    }
    void (^completed)(NSDictionary *, SGLyricsRequestContext *) = ^(NSDictionary *found, SGLyricsRequestContext *transport) {
        if (context.cancelled) return;
        [context noteFailure:transport.failed];
        context.rateLimitUntil = MAX(context.rateLimitUntil, transport.rateLimitUntil);
        done(found.count ? found : nil);
    };
    [lookup.subscribers addObject:completed];
    __weak SGMusixmatchLookup *weakLookup = lookup;
    __weak id weakCompleted = completed;
    [context onCancel:^{
        void (^retire)(void) = ^{
            SGMusixmatchLookup *active = weakLookup;
            if (!active || sg_translationsWaiting[memo] != active) return;
            if (weakCompleted) [active.subscribers removeObjectIdenticalTo:weakCompleted];
            if (!active.subscribers.count) {
                [sg_translationsWaiting removeObjectForKey:memo];
                [active.transport cancelRequests];
            }
        };
        if (NSThread.isMainThread) retire();
        else dispatch_async(dispatch_get_main_queue(), retire);
    }];
    if (start) {
        SGLyricsRequestContext *transport = lookup.transport;
        askTranslations(transport, trackID, language, YES, ^(NSDictionary<NSString *, NSString *> *found, BOOL answered) {
            if (sg_translationsWaiting[memo] != lookup || transport.cancelled) return;
            // Only a whole answer is kept: a page lost on the way leaves the track to be asked again.
            if (answered && transport.rateLimitUntil <= 0) {
                if (sg_translations.count >= kKeptTracks) [sg_translations removeAllObjects];
                sg_translations[memo] = [found copy] ?: @{};
            }
            SGLog(@"musixmatch: %lu translated lines in %@ for %@%@", (unsigned long)found.count, language, trackID,
                  answered ? @"" : @", cut short; not kept, so the next lines ask again");
            NSArray *waiters = [lookup.subscribers copy];
            [lookup.subscribers removeAllObjects];
            [sg_translationsWaiting removeObjectForKey:memo];
            [transport finishRequests];
            for (void (^waiter)(NSDictionary *, SGLyricsRequestContext *) in waiters) waiter(found, transport);
        });
    }
    return context;
}

void SGMusixmatchTranslations(NSString *trackID, NSString *language, void (^done)(NSDictionary<NSString *, NSString *> *byLine)) {
    SGMusixmatchTranslationsIn(nil, trackID, language, done);
}

NSArray<SGKaraokeLine *> *SGMusixmatchTranslatedLines(NSArray<SGKaraokeLine *> *lines, NSDictionary<NSString *, NSString *> *byLine) {
    NSMutableArray<SGKaraokeLine *> *translated = nil;
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGKaraokeLine *line = lines[i];
        NSString *text = byLine[SGMusixmatchLineKey(SGKaraokeLineText(line))];
        if (!text.length || line.translation.length) continue;
        if (!translated) translated = [lines mutableCopy];
        SGKaraokeLine *copy = [line copy];
        copy.translation = text;
        translated[i] = copy;
    }
    return translated;
}
