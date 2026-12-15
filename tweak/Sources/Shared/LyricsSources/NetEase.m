// Word timing from NetEase Cloud Music, for the tracks the other sources only line-time, e.g. most
// of Eminem. It has no text of its own to offer Spotify's page, only the time of every word, so it
// earns its place at the end of the order rather than the front. Searched by title, artist and
// length; NetEase censors swear words with asterisks.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"

static const NSTimeInterval kTimeout = 3;
// A NetEase recording is only taken when its length is this close to the track's, so the words fall
// on the same beat.
static const NSInteger kLengthSlack = 3;
static const NSUInteger kTriedSongs = 3;

<<<<<<< HEAD
static void get(SGLyricsRequestContext *context, NSString *path, NSDictionary<NSString *, NSString *> *query, void (^done)(NSDictionary *root)) {
=======
static void get(SGLyricsRequestContext *context, NSString *path, NSDictionary<NSString *, NSString *> *query,
                void (^done)(NSDictionary *root, NSURLResponse *response, NSError *error)) {
    if (context.cancelled) return;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    NSURL *url = SGLyricsURL([@"https://music.163.com/api/" stringByAppendingString:path], query);
    if (SGLyricsRemotePathBlocked()) {
        [context noteFailure:YES];
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil, nil, nil); });
        return;
    }
    if (SGLyricsSkipRateLimitedHost(context, url)) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil, nil, nil); });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:kTimeout];
    SGLyricsMarkRequest(request);
    [request setValue:@"https://music.163.com" forHTTPHeaderField:@"Referer"];
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (context.cancelled) return;
        SGLyricsNoteReply(response, error);
        [context noteResponse:response error:error];
        id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        [context noteFailure:![root isKindOfClass:NSDictionary.class]];
        id code = SGLyricsField(root, @"code");
        if (code && ![code isEqual:@200]) [context noteFailure:YES];
        if (error || !root) SGLog(@"netease: %@ failed: status %ld, error %ld", path, (long)[(NSHTTPURLResponse *)response statusCode], (long)error.code);
<<<<<<< HEAD
        dispatch_async(dispatch_get_main_queue(), ^{ done([root isKindOfClass:NSDictionary.class] ? root : nil); });
=======
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!context.cancelled) done([root isKindOfClass:NSDictionary.class] ? root : nil, response, error);
        });
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    });
    if (!context || [context trackTask:task]) [task resume];
}

// [43060,3600](43060,120,0)To (43180,330,0)seize (43510,420,0)everything …
// A line's start and length in ms, then each piece's start and length before its text. A piece not
// ending in a space runs on into the next one ("wanted" "…"), as in richsync. KuGou's KRC is written
// the same way, its pieces in <> and timed from the start of their line instead of the track's.
NSArray<SGKaraokeLine *> *SGLyricsPieceLines(NSString *body, BOOL krc) {
    static NSRegularExpression *header, *yrcPiece, *krcPiece;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:@"^\\[(-?\\d+),(-?\\d+)\\]" options:0 error:nil];
        yrcPiece = [NSRegularExpression regularExpressionWithPattern:@"\\((-?\\d+),(-?\\d+),-?\\d+\\)" options:0 error:nil];
        krcPiece = [NSRegularExpression regularExpressionWithPattern:@"<(-?\\d+),(-?\\d+),-?\\d+>" options:0 error:nil];
    });
    NSRegularExpression *piece = krc ? krcPiece : yrcPiece;
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    for (NSString *row in [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSTextCheckingResult *head = [header firstMatchInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!head) continue;
        NSArray<NSTextCheckingResult *> *pieces = [piece matchesInString:row options:0 range:NSMakeRange(NSMaxRange(head.range), row.length - NSMaxRange(head.range))];
        double startMs, durationMs;
        if (!SGLyricsNumber([row substringWithRange:[head rangeAtIndex:1]], &startMs) ||
            !SGLyricsNumber([row substringWithRange:[head rangeAtIndex:2]], &durationMs) ||
            startMs + durationMs > SGKaraokeMaxTimeMs) return nil;
        NSInteger lineStart = (NSInteger)startMs, lineEnd = lineStart + (NSInteger)durationMs;
        NSInteger previous = lineStart;
        NSMutableArray<SGKaraokePiece *> *timed = [NSMutableArray array];
        for (NSUInteger i = 0; i < pieces.count; i++) {
            NSUInteger from = NSMaxRange(pieces[i].range), to = i + 1 < pieces.count ? pieces[i + 1].range.location : row.length;
            NSString *raw = [row substringWithRange:NSMakeRange(from, to - from)];
            SGKaraokePiece *piece = [SGKaraokePiece new];
            piece.text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            double atMs, lengthMs;
            if (!SGLyricsNumber([row substringWithRange:[pieces[i] rangeAtIndex:1]], &atMs) ||
                !SGLyricsNumber([row substringWithRange:[pieces[i] rangeAtIndex:2]], &lengthMs)) return nil;
            if (krc) atMs += lineStart;
            if (atMs < previous || atMs + MAX(lengthMs, 1) > SGKaraokeMaxTimeMs) return nil;
            piece.start = (NSInteger)atMs;
            // A piece of no length is still shown, for a moment.
            piece.end = piece.start + MAX((NSInteger)lengthMs, 1);
            previous = piece.start;
            // A space ends the word after the piece, even one in front of it.
            piece.spaceAfter = raw.length > piece.text.length;
            [timed addObject:piece];
        }
        SGKaraokeLine *line = SGKaraokePieceLine(timed, lineStart, lineEnd);
        if (line) [lines addObject:line];
    }
    return lines.count ? lines : nil;
}

<<<<<<< HEAD
static void tryLyrics(SGLyricsRequestContext *context, NSArray<NSString *> *songs, NSUInteger index, void (^done)(NSArray<SGKaraokeLine *> *)) {
    if (index >= songs.count) {
        done(nil);
        return;
    }
    get(context, @"song/lyric/v1", @{@"id": songs[index], @"lv": @"1", @"yv": @"1", @"tv": @"-1"}, ^(NSDictionary *root) {
=======
static void tryLyrics(SGLyricsRequestContext *context, NSArray<NSDictionary *> *songs, NSUInteger index,
                      SGLyricsResult *fallback, void (^done)(SGLyricsResult *)) {
    if (context.cancelled) return;
    if (index >= songs.count || (fallback && [songs[index][@"fallback"] boolValue] && ![songs[index - 1][@"fallback"] boolValue])) {
        if (!fallback && !context.failed && !context.emptyNameSearch) context.definiteMiss = YES;
        done(fallback);
        return;
    }
    get(context, @"song/lyric/v1", @{@"id": songs[index][@"id"], @"lv": @"1", @"yv": @"1", @"tv": @"-1"}, ^(NSDictionary *root, NSURLResponse *response, NSError *error) {
        if ([(NSHTTPURLResponse *)response statusCode] == 429) {
            SGLyricsRequestContext *attempt = fallback ? [SGLyricsRequestContext new] : context;
            attempt.bulk = context.bulk;
            [attempt noteResponse:response error:error];
            context.rateLimitUntil = attempt.rateLimitUntil;
            done(fallback);
            return;
        }
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        id yrc = [root[@"yrc"] isKindOfClass:NSDictionary.class] ? root[@"yrc"][@"lyric"] : nil;
        NSArray<SGKaraokeLine *> *lines = [yrc isKindOfClass:NSString.class] ? SGLyricsPieceLines(yrc, NO) : nil;
        if (yrc && yrc != NSNull.null && ![yrc isEqual:@""] && !lines) [context noteFailure:YES];
        if (lines) {
            SGLog(@"netease: %lu word timed lines", (unsigned long)lines.count);
            done(lines);
        } else {
            tryLyrics(context, songs, index + 1, done);
        }
    });
}

<<<<<<< HEAD
// A recording is only taken when its length is this close to the track's, so the words fall on the
// same beat as the recording Spotify is playing.
SGLyricsAsk SGNetEaseAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    void (^answer)(NSArray<SGKaraokeLine *> *) = ^(NSArray<SGKaraokeLine *> *lines) {
        if (!lines.count) {
            done(nil);
            return;
        }
        SGLyricsResult *result = [SGLyricsResult new];
        result.wordTimed = result.synced = YES;
        result.karaokeLines = lines;
        done(result);
    };
    NSString *lead = [query.artist componentsSeparatedByString:@" feat"].firstObject.lowercaseString;
    NSString *title = query.title;
    NSInteger seconds = query.seconds;
    if (!title.length || !lead.length || seconds <= 0) {
        answer(nil);
=======
static BOOL creditedArtist(id artist, NSString *lead, NSMutableArray *names) {
    for (NSString *key in @[@"name", @"alias", @"alia", @"tns", @"trans"]) {
        id value = SGLyricsField(artist, key);
        for (id name in [value isKindOfClass:NSArray.class] ? value : value ? @[value] : @[]) {
            if (SGLyricsSameArtist(name, lead)) return YES;
            if ([name isKindOfClass:NSString.class]) [names addObject:name];
        }
    }
    return NO;
}

static NSSet *translatedTitleVersion(NSString *title, NSString **suffixKey) {
    for (NSArray *pair in @[@[@"（", @"("], @[@"）", @")"], @[@"【", @"["], @[@"】", @"]"]])
        title = [title stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *base = SGLyricsBareTitle(title);
    // Removing the base first keeps "Live" in "(Live)" even if the song is called "Live Forever".
    NSString *suffix = [title hasPrefix:base] ? [title substringFromIndex:base.length] : nil;
    if (suffixKey) *suffixKey = SGLyricsChineseTitleKeyWithoutGuest(suffix);
    return SGLyricsTitleVersion(suffix ?: title);
}

static BOOL matchesTitle(NSDictionary *song, NSString *key, NSSet *version) {
    NSString *name = song[@"name"];
    if ([SGLyricsChineseTitleKeyWithoutGuest(name) isEqualToString:key]) return YES;
    if (![name isKindOfClass:NSString.class]) return NO;
    NSString *suffix;
    NSSet *canonicalVersion = translatedTitleVersion(name, &suffix);
    if (canonicalVersion.count && ![canonicalVersion isEqualToSet:version]) return NO;
    for (NSString *field in @[@"tns", @"transNames"]) {
        id translations = song[field];
        if (![translations isKindOfClass:NSArray.class]) continue;
        for (id translated in translations) {
            NSString *alias = SGLyricsChineseTitleKeyWithoutGuest(translated);
            if ([alias isEqualToString:key] || (canonicalVersion.count && alias.length &&
                [[alias stringByAppendingString:suffix] isEqualToString:key])) return YES;
        }
    }
    return NO;
}

SGLyricsAsk SGNetEaseAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGNetEaseAsk(query, done); }); return; }
    NSString *lead = [query.artist componentsSeparatedByString:@" feat"].firstObject.lowercaseString;
    NSString *title = query.title;
    NSInteger seconds = query.seconds;
    NSString *titleKey = SGLyricsChineseTitleKeyWithoutGuest(title);
    if (!titleKey.length || !lead.length || seconds <= 0) {
        done(nil);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        return;
    }
    get(query.requestContext, @"search/get", @{@"s": [NSString stringWithFormat:@"%@ %@", title, lead], @"type": @"1", @"limit": @"10"}, ^(NSDictionary *root) {
        id result = [root[@"result"] isKindOfClass:NSDictionary.class] ? root[@"result"] : nil;
        id songs = result[@"songs"];
        if (root && ![songs isKindOfClass:NSArray.class] && ![result[@"songCount"] isEqual:@0])
            [query.requestContext noteFailure:YES];
        if ([root[@"code"] isEqual:@200] && (([songs isKindOfClass:NSArray.class] && ![songs count])
            || (!songs && [result[@"songCount"] isEqual:@0])))
            query.requestContext.emptyNameSearch = SGNetEaseAsk;
        NSMutableArray<NSDictionary *> *fitting = [NSMutableArray array];
        NSSet *version = translatedTitleVersion(title, NULL);
        for (NSDictionary *song in [songs isKindOfClass:NSArray.class] ? songs : @[]) {
            if (![song isKindOfClass:NSDictionary.class]) continue;
            if (!matchesTitle(song, titleKey, version)) continue;
            NSString *identifier = SGLyricsDecimalID(song[@"id"]);
            double duration;
<<<<<<< HEAD
            if (!identifier || !SGLyricsNumber(song[@"duration"], &duration)
                || labs((NSInteger)duration / 1000 - seconds) > kLengthSlack) continue;
            id artists = song[@"artists"];
            for (NSDictionary *credited in [artists isKindOfClass:NSArray.class] ? artists : @[]) {
                NSString *name = [credited isKindOfClass:NSDictionary.class] && [credited[@"name"] isKindOfClass:NSString.class] ? [credited[@"name"] lowercaseString] : nil;
                if (name.length && ([name containsString:lead] || [lead containsString:name])) {
                    [fitting addObject:@{@"id": identifier, @"duration": @((NSInteger)duration)}];
=======
            if (!identifier || !SGLyricsNumber(song[@"dt"] ?: song[@"duration"], &duration)) continue;
            double distanceMs = fabs(duration - seconds * 1000.0);
            if (distanceMs > kLengthSlack * 1000) continue;
            id artists = song[@"ar"] ?: song[@"artists"];
            NSMutableArray *names = [NSMutableArray array];
            BOOL matched = NO;
            for (NSDictionary *credited in [artists isKindOfClass:NSArray.class] ? artists : @[]) {
                if (creditedArtist(credited, lead, names)) {
                    matched = YES;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
                    break;
                }
            }
            if (matched || (duration > 0 && SGLyricsOtherScriptCredit([names componentsJoinedByString:@"/"], lead)))
                [fitting addObject:@{@"id": identifier, @"fallback": @(!matched), @"distanceMs": @(distanceMs)}];
        }
        [fitting sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
<<<<<<< HEAD
            return [@(labs([a[@"duration"] integerValue] / 1000 - seconds)) compare:@(labs([b[@"duration"] integerValue] / 1000 - seconds))];
        }];
        NSArray *ids = [[fitting valueForKey:@"id"] subarrayWithRange:NSMakeRange(0, MIN(fitting.count, kTriedSongs))];
        if (!ids.count) SGLog(@"netease: no matching recording");
        tryLyrics(query.requestContext, ids, 0, answer);
=======
            NSComparisonResult tier = [a[@"fallback"] compare:b[@"fallback"]];
            return tier == NSOrderedSame ? [a[@"distanceMs"] compare:b[@"distanceMs"]] : tier;
        }];
        if (!fitting.count) SGLog(@"netease: no matching recording");
        tryLyrics(query.requestContext, [fitting subarrayWithRange:NSMakeRange(0, MIN(fitting.count, kTriedSongs))], 0, nil, done);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    });
};
