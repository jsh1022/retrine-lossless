// Checks the Genius lyrics source without the phone: the search's pick of a song for a track
// (SGGeniusSongIn, SongMatch.m) on replies shaped like Genius's, with the titles and artists its search
// really gave for these tracks, and the lines read out of a made-up embed script (Genius.m). With
// `live`, the same tracks are searched on genius.com, the embed of each match is read, and the whole ask
// runs once; only line counts are printed, since the words are real lyrics. Exits non-zero on the first
// wrong answer.
#import <UIKit/UIKit.h>
#import "Shared/LyricsSources/LyricsSources.h"
#import "Settings/SGModPage.h"
#import "Core/SGCore.h"
#import "Headers/SPTPlayer.h"
#import "Shared/LyricsMeanings/Meanings.h"
#import <stdatomic.h>

static atomic_bool meaningMatchedOnMain;
static NSString *HarnessFoldedText(NSString *text) {
    if (NSThread.isMainThread) atomic_store(&meaningMatchedOnMain, true);
    return SGLyricsFoldedText(text);
}

// Only the network boundary is replaced; pagination, matching, caching and waiters are production.
static id (^sg_meaningReply)(NSURLRequest *, NSInteger *);
@interface HarnessMeaningTask : NSObject
@property (nonatomic, copy) dispatch_block_t work;
- (void)resume;
@end
@implementation HarnessMeaningTask
- (void)resume { dispatch_async(dispatch_get_main_queue(), self.work); }
@end
@interface HarnessMeaningSession : NSObject
+ (instancetype)sharedSession;
- (HarnessMeaningTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))done;
@end
@implementation HarnessMeaningSession
+ (instancetype)sharedSession { return [self new]; }
- (HarnessMeaningTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))done {
    HarnessMeaningTask *task = [HarnessMeaningTask new];
    task.work = ^{
        NSInteger status = 200;
        id response = sg_meaningReply(request, &status);
        NSData *body = response ? [NSJSONSerialization dataWithJSONObject:@{@"response": response} options:0 error:nil] : nil;
        done(body, [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:nil], nil);
    };
    return task;
}
@end
#define NSURLSession HarnessMeaningSession
#define SGLyricsFoldedText HarnessFoldedText
#import "Shared/LyricsMeanings/Meanings.m"
#undef SGLyricsFoldedText
#undef NSURLSession

@interface HarnessMeaningTrack : NSObject
@property (nonatomic, copy) NSString *trackTitle, *artistName;
@end
@implementation HarnessMeaningTrack
@end

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAILED line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

// What the files reach outside themselves for. The requests go to genius.com in live mode and
// answer nothing otherwise.
@implementation SGLyricsResult
@end
@implementation SGLyricsQuery
@end
NSInteger SGInt(NSString *key, NSInteger fallback) { return [key isEqual:SGKeyLyricsMeanings] ? SGLyricsMeaningsAll : fallback; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGLyricsSourceRequest(NSURL *url, NSDictionary *headers, NSData *body, void (^done)(NSData *, NSInteger)) { done(nil, 404); }
void SGLyricsSourceRequestIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, NSData *body, void (^done)(NSData *, NSInteger)) { done(nil, 404); }
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) { return nil; }
SPTPlayerTrack *SGKaraokeTrackFor(NSString *trackID) {
    HarnessMeaningTrack *track = [HarnessMeaningTrack new];
    track.trackTitle = @"Song"; track.artistName = @"Singer";
    return (id)track;
}
void SGLyricsPageLines(NSArray<SGKaraokeLine *> *lines, NSArray<NSNumber *> **starts, NSArray<NSString *> **texts) {}
NSURL *SGLyricsURL(NSString *base, NSDictionary<NSString *, NSString *> *query) {
    NSURLComponents *url = [NSURLComponents componentsWithString:base];
    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
    [query enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
        [items addObject:[NSURLQueryItem queryItemWithName:name value:value]];
    }];
    url.queryItems = items;
    return url.URL;
}
static BOOL sg_live;
static NSData *fetched(NSURL *url) {
    if (!sg_live) return nil;
    __block NSData *body = nil;
    dispatch_semaphore_t got = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if ([(NSHTTPURLResponse *)response statusCode] == 200) body = data;
        else fprintf(stderr, "%s answered %ld %s\n", url.absoluteString.UTF8String, (long)[(NSHTTPURLResponse *)response statusCode], error.description.UTF8String ?: "");
        dispatch_semaphore_signal(got);
    }] resume];
    dispatch_semaphore_wait(got, DISPATCH_TIME_FOREVER);
    return body;
}
void SGLyricsGetJSON(NSURL *url, NSDictionary *headers, void (^done)(id root)) {
    NSData *body = fetched(url);
    done(body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil);
}
void SGLyricsPostJSON(NSURL *url, NSDictionary *headers, id body, void (^done)(id root)) { done(nil); }
void SGLyricsPostJSONTransform(NSURL *url, NSDictionary *headers, id body, id (^transform)(id), void (^done)(id)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        id result = transform(nil);
        dispatch_async(dispatch_get_main_queue(), ^{ done(result); });
    });
}
void SGLyricsGetText(NSURL *url, void (^done)(NSString *text)) {
    NSData *body = fetched(url);
    done(body ? [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] : nil);
}
void SGLyricsGetJSONIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, void (^done)(id)) {
    SGLyricsGetJSON(url, headers, done);
}
void SGLyricsGetTextIn(SGLyricsRequestContext *context, NSURL *url, void (^done)(NSString *)) {
    SGLyricsGetText(url, done);
}
void SGLyricsPostJSONTransformIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, id body, id (^transform)(id), void (^done)(id)) {
    SGLyricsPostJSONTransform(url, headers, body, transform, done);
}

// A search reply holding these hits, in this order: {id, title, primary artists, instrumental, artist_names}.
static NSDictionary *reply(NSArray<NSArray *> *hits) {
    NSMutableArray *results = [NSMutableArray array];
    for (NSArray *hit in hits) {
        NSMutableArray *primaries = [NSMutableArray array];
        for (NSString *name in hit[2]) [primaries addObject:@{@"name": name}];
        [results addObject:@{@"result": @{@"id": hit[0], @"title": hit[1], @"primary_artists": primaries,
                                          @"instrumental": @(hit.count > 3 && [hit[3] boolValue]),
                                          @"artist_names": hit.count > 4 ? hit[4] : [hit[2] componentsJoinedByString:@" & "]}}];
    }
    return @{@"sections": @[@{@"type": @"song", @"hits": results}]};
}

// Each track with the song it should get, 0 for none. The player names a track by its lead artist alone
// ("Lil Nas X"); a local file can carry the whole list. The hits are what genius.com's search answered
// for the track in October 2026, cut to the ones that matter, a few moved up to make the point.
static void checkPicks(void) {
    NSArray *cohen = @[@1063905, @"Hallelujah", @[@"Leonard Cohen"]];
    NSArray *buckley = @[@84894, @"Hallelujah", @[@"Jeff Buckley"]];
    NSArray *buckleyLive = @[@8723374, @"Hallelujah (Live at Bearsville Studios, New York - 1993)", @[@"Jeff Buckley"]];
    NSArray *buckleySpanish = @[@10518208, @"Jeff Buckley - Hallelujah (Traducción al Español)", @[@"Genius Traducciones al Español"]];
    NSArray *pentatonix = @[@2888288, @"Hallelujah", @[@"Pentatonix"]];
    NSArray *pentatonixFeat = @[@7457112, @"Hallelujah (Feat. The String Mob)", @[@"Pentatonix"]];
    NSDictionary *hallelujah = reply(@[cohen, buckleySpanish, buckleyLive, buckley, pentatonixFeat, pentatonix]);
    NSDictionary *oldTownRoad = reply(@[
        @[@7746352, @"Old Town Road (8-Bit Lil Nas X & Billy Ray Cyrus Emulation)", @[@"8-Bit Arcade"], @YES],
        @[@4486068, @"Lil Nas X & Billy Ray Cyrus - Old Town Road (Young Thug & Mason Ramsey Remix) (Traducción al Español)", @[@"Genius Traducciones al Español"]],
        @[@4514622, @"Old Town Road (Diplo Remix)", @[@"Lil Nas X", @"Billy Ray Cyrus", @"Diplo"]],
        @[@4445394, @"Old Town Road (Remix)", @[@"Lil Nas X"]],
        @[@4133841, @"Old Town Road", @[@"Lil Nas X"]],
    ]);
    NSDictionary *blindingLights = reply(@[
        @[@6181749, @"Blinding Lights (Remix)", @[@"The Weeknd", @"ROSALÍA"]],
        @[@5953339, @"Blinding Lights (Instrumental)", @[@"The Weeknd"], @YES],
        @[@8879997, @"Blinding Lights (Live)", @[@"The Weeknd"]],
        @[@5049949, @"Blinding Lights", @[@"The Weeknd"]],
    ]);
    NSArray *cases = @[
        // A song of the same name by someone featuring a "Queen Key" is not Queen's.
        @[@"Yesterday", @"Queen", reply(@[@[@14401144, @"Yesterday", @[@"HearonTrackz"], @NO, @"HearonTrackz (Ft. Fat Money & Queen Key)"], @[@11550811, @"Yesterday Is Dead", @[@"Josiah Queen"]]]), @0],
        // Covers: the singer's own page, never the song's writer's, and nothing when Genius has no page for the cover.
        @[@"Hallelujah", @"Jeff Buckley", hallelujah, @84894],
        @[@"Hallelujah", @"Pentatonix", hallelujah, @2888288],
        @[@"Hallelujah", @"Some Choir", hallelujah, @0],
        // Remixes: the one named, the plain remix over another's, the song over its remixes.
        @[@"Old Town Road (feat. Billy Ray Cyrus) - Remix", @"Lil Nas X", oldTownRoad, @4445394],
        @[@"Old Town Road (feat. Billy Ray Cyrus) - Remix", @"Lil Nas X, Billy Ray Cyrus", oldTownRoad, @4445394],
        @[@"Old Town Road - Diplo Remix", @"Lil Nas X", oldTownRoad, @4514622],
        @[@"Old Town Road", @"Lil Nas X", oldTownRoad, @4133841],
        @[@"Blinding Lights", @"The Weeknd", blindingLights, @5049949],
        @[@"Blinding Lights - Instrumental", @"The Weeknd", blindingLights, @0],
        // A remaster is the song.
        @[@"Bohemian Rhapsody - Remastered 2011", @"Queen", reply(@[@[@2123526, @"Bohemian Rhapsody", @[@"The Muppets"]], @[@1063, @"Bohemian Rhapsody", @[@"Queen"]]]), @1063],
        // Two leads, a comma inside a name, a name Genius writes twice over either way.
        @[@"Under Pressure", @"Queen, David Bowie", reply(@[@[@6868363, @"Queen & David Bowie - Under Pressure (Traducción al Español)", @[@"Genius Traducciones al Español"]], @[@152350, @"Under Pressure", @[@"Queen", @"David Bowie"]]]), @152350],
        @[@"EARFQUAKE", @"Tyler, The Creator", reply(@[@[@4420287, @"EARFQUAKE", @[@"Tyler, The Creator"]]]), @4420287],
        @[@"Dynamite", @"BTS", reply(@[@[@5813592, @"Dynamite", @[@"BTS (방탄소년단)"]]]), @5813592],
        // A local file's tag naming the guest after the lead.
        @[@"Old Town Road", @"Lil Nas X feat. Billy Ray Cyrus", oldTownRoad, @4133841],
        // A title with no word of its own matches nothing, not every untitled hit.
        @[@"(Untitled)", @"Lil Nas X", reply(@[@[@1, @"[Untitled]", @[@"Lil Nas X"]]]), @0],
        @[@"ЗНАК (SIGN)", @"Dora", reply(@[@[@13935027, @"ЗНАК (SIGN)", @[@"Toxi$", @"Дора (Dora)"]]]), @13935027],
    ];
    // A null where Genius sends a boolean is not instrumental, and does not throw.
    NSDictionary *nullHit = @{@"result": @{@"id": @1063, @"title": @"Bohemian Rhapsody", @"primary_artists": @[@{@"name": @"Queen"}], @"instrumental": NSNull.null}};
    CHECK([SGGeniusSongIn(@{@"sections": @[@{@"hits": @[nullHit]}]}, @"Bohemian Rhapsody", @"Queen") isEqual:@1063]);
    for (NSArray *c in cases) {
        NSNumber *song = SGGeniusSongIn(c[2], c[0], c[1]);
        printf("%s by %s: %s\n", [c[0] UTF8String], [c[1] UTF8String], song ? song.stringValue.UTF8String : "none");
        CHECK((song ?: @0).integerValue == [c[3] integerValue]);
    }
}

// A made-up embed in the shape genius.com/songs/:id/embed.js has: the HTML as a JSON string inside a
// single-quoted JavaScript string, escaped twice over.
static NSString *embedScript(NSString *html) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:html options:NSJSONWritingFragmentsAllowed error:nil];
    NSString *string = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    string = [string stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    string = [string stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    string = [string stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"];
    string = [string stringByReplacingOccurrencesOfString:@"/" withString:@"\\/"];
    return [NSString stringWithFormat:@"if (document.getElementById('rg_embed_link_1')) {\n"
            "  document.write('<link rel=\"stylesheet\" href=\"x.css\" />')\n"
            "  document.write(JSON.parse('%@'))\n}\n", string];
}

static void checkEmbed(void) {
    NSString *html = @"\n  <div class=\"rg_embed music\" id=\"rg_embed_1\">\n    <div class=\"rg_embed_header\">x</div>\n"
        "    <div class=\"rg_embed_body\">\n  <p><a href=\"https://genius.com/1/A\" data-id=\"1\">[Verse 1]</a><br>\n"
        "<a href=\"https://genius.com/2/B\" data-id=\"2\">Filler line one, it&#39;s here<br>\nFiller &amp; line two</a><br>\n"
        "<i>Filler “line” three</i> &quot;quoted&quot; &#x2019;\n words<br>\n<br>\n<br>\n"
        "[Chorus: Someone]<br>\nFiller \\ line four <b>bold</b></p>\n\n</div>\n"
        "    <div class=\"rg_embed_footer\"><div class=\"song_title\">T</div></div>\n  </div>\n";
    NSArray<NSString *> *rows = SGGeniusEmbedRows(embedScript(html));
    printf("embed rows: %s\n", [rows componentsJoinedByString:@" | "].UTF8String);
    NSArray *want = @[@"Filler line one, it's here", @"Filler & line two", @"Filler “line” three \"quoted\" ’ words", @"",
                      @"Filler \\ line four bold"];
    CHECK([rows isEqualToArray:want]);
    // What is not the embed's shape, or an embed of a song whose words are not out yet, has no lines.
    CHECK(!SGGeniusEmbedRows(nil));
    CHECK(!SGGeniusEmbedRows(@"<!DOCTYPE html><title>Genius</title>"));
    CHECK(!SGGeniusEmbedRows(embedScript(@"<div class=\"rg_embed_body\">\n  \n</div>\n<div class=\"rg_embed_footer\"></div>")));
    CHECK(!SGGeniusEmbedRows(@"document.write(JSON.parse('\"unterminated"));
}

// The real thing, each track named as the player names it: searched on genius.com, the song it picks, and that song's embed read.
static NSDictionary *meaningsFor(NSString *track) {
    __block NSDictionary *answer;
    SGLyricsMeaningsFor(track, SGKaraokeStaticLines(@[@"Filler line"]), ^(NSDictionary *value) { answer = value; });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!answer && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(answer);
    return answer;
}

static void checkMeanings(void) {
    __block NSInteger failedPage = 1;
    __block BOOL twoPages = NO;
    __block NSString *body = @"Recovered";
    sg_meaningReply = ^id(NSURLRequest *request, NSInteger *status) {
        if ([request.URL.path containsString:@"search"]) return reply(@[@[@1, @"Song", @[@"Singer"]]]);
        NSInteger page = 1;
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems)
            if ([item.name isEqual:@"page"]) page = item.value.integerValue;
        if (page == failedPage) { *status = 503; return nil; }
        NSString *text = page == 2 ? @"Second page" : body;
        return @{@"referents": @[@{@"fragment": @"Filler line", @"is_description": NSNull.null,
            @"annotations": @[@{@"body": @{@"plain": text}, @"verified": @[], @"deleted": NSNull.null}]}],
            @"next_page": twoPages && page == 1 ? @2 : NSNull.null};
    };
    CHECK(meaningsFor(@"failed-first").count == 0);
    failedPage = 0;
    NSArray<SGLyricsMeaning *> *found = meaningsFor(@"failed-first")[@0];
    CHECK(found.count == 1 && [found[0].body isEqual:@"Recovered"] && found[0].author == SGLyricsMeaningByCommunity);
    twoPages = YES; failedPage = 2; body = @"Partial";
    CHECK([((SGLyricsMeaning *)[meaningsFor(@"failed-second")[@0] firstObject]).body isEqual:@"Partial"]);
    failedPage = 0; body = @"Fresh first page";
    found = meaningsFor(@"failed-second")[@0];
    CHECK(found.count == 2 && [found[0].body isEqual:@"Fresh first page"] && [found[1].body isEqual:@"Second page"]);
    twoPages = NO; body = @"Before eviction";
    CHECK(meaningsFor(@"evicted")[@0] != nil);
    for (NSUInteger i = 0; i < 41; i++) CHECK(meaningsFor([NSString stringWithFormat:@"cache-%lu", (unsigned long)i])[@0] != nil);
    body = @"After eviction";
    CHECK([((SGLyricsMeaning *)[meaningsFor(@"evicted")[@0] firstObject]).body isEqual:@"After eviction"]);
    NSMutableArray *choruses = [NSMutableArray array];
    for (NSUInteger i = 0; i < 40; i++)
        [choruses addObjectsFromArray:@[@"Filler line", @"Other verse", @"Filler line"]];
    NSArray *repeated = SGKaraokeStaticLines(choruses);
    __block NSDictionary *first, *second;
    SGLyricsMeaningsFor(@"evicted", repeated, ^(NSDictionary *value) { CHECK(NSThread.isMainThread); first = value; });
    SGLyricsMeaningsFor(@"evicted", repeated, ^(NSDictionary *value) { CHECK(NSThread.isMainThread); second = value; });
    CHECK(!first && !second); // even a warm raw-referent cache matches asynchronously
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while ((!first || !second) && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(first && first == second);
    CHECK(first.count == 80 && first[@0] && first[@2] && first[@3] && first[@119] && !first[@1]);
    __block BOOL stale = NO;
    NSMutableArray *changing = [repeated mutableCopy];
    SGLyricsMeaningsFor(@"evicted", changing, ^(NSDictionary *value) { stale = YES; });
    changing[0] = SGKaraokeStaticLines(@[@"Replacement source"]).firstObject;
    // A later request on the serial worker provides a completion boundary for the stale one.
    __block BOOL barrier = NO;
    SGLyricsMeaningsFor(@"evicted", repeated, ^(NSDictionary *value) { barrier = YES; });
    deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!barrier && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(barrier && !stale);
    CHECK(!atomic_load(&meaningMatchedOnMain));
    puts("meanings: malformed flags, retry after failed pages and bounded cache passed");
}

static void checkLive(void) {
    NSArray *tracks = @[
        @[@"Bohemian Rhapsody - Remastered 2011", @"Queen", @1063],
        @[@"Hallelujah", @"Jeff Buckley", @84894],
        @[@"Hallelujah", @"Pentatonix", @2888288],
        @[@"Old Town Road (feat. Billy Ray Cyrus) - Remix", @"Lil Nas X", @4445394],
        @[@"Blinding Lights", @"The Weeknd", @5049949],
        @[@"Under Pressure", @"Queen", @152350],
        @[@"Yesterday", @"Queen", @0],
        @[@"Blinding Lights - Instrumental", @"The Weeknd", @0],
    ];
    for (NSArray *t in tracks) {
        __block id root = nil;
        SGLyricsGetJSON(SGLyricsURL(SGGeniusSearchURL, SGGeniusSearchQuery(t[0], t[1])), nil, ^(id r) { root = r; });
        CHECK(root);
        NSNumber *song = SGGeniusSongIn(root[@"response"], t[0], t[1]);
        printf("live: %s by %s: %s", [t[0] UTF8String], [t[1] UTF8String], song ? song.stringValue.UTF8String : "none");
        CHECK((song ?: @0).integerValue == [t[2] integerValue]);
        if (!song) {
            printf("\n");
            continue;
        }
        __block NSString *js = nil;
        SGLyricsGetText([NSURL URLWithString:[NSString stringWithFormat:@"https://genius.com/songs/%@/embed.js", song]], ^(NSString *text) { js = text; });
        NSArray<NSString *> *rows = SGGeniusEmbedRows(js);
        NSUInteger stanzas = [rows filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length == 0"]].count;
        printf(", %lu rows in %lu stanzas\n", (unsigned long)rows.count, (unsigned long)stanzas + 1);
        CHECK(rows.count > 10);
        for (NSString *row in rows) {
            CHECK(![row containsString:@"<"] && ![row containsString:@">"] && ![row hasPrefix:@"["]);
            CHECK([row rangeOfString:@"&[a-z#0-9]+;" options:NSRegularExpressionSearch].location == NSNotFound);
        }
    }
    // The ask as the walk makes it: untimed lines, a ♪ for each gap.
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.title = @"Hallelujah";
    query.artist = @"Jeff Buckley";
    __block SGLyricsResult *result = nil;
    __block BOOL answered = NO;
    SGGeniusAsk(query, ^(SGLyricsResult *r) {
        CHECK(NSThread.isMainThread && !answered);
        result = r;
        answered = YES;
        CFRunLoopStop(CFRunLoopGetMain());
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!answered && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    CHECK(answered);
    printf("live ask: %lu lines, synced %d, timing %lu\n", (unsigned long)result.texts.count, result.synced,
           (unsigned long)SGKaraokeLinesTiming(result.karaokeLines));
    // The view's lines leave the ♪ out; Spotify's page keeps it.
    NSUInteger sung = [result.texts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != '♪'"]].count;
    CHECK(result.texts.count > 10 && !result.synced && result.karaokeLines.count == sung);
    CHECK(SGKaraokeLinesTiming(result.karaokeLines) == SGKaraokeTimingNone);
    CHECK([result.starts isEqualToArray:[result.starts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF == 0"]]]);
    CHECK([result.texts containsObject:@"♪"]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        sg_live = argc > 1 && !strcmp(argv[1], "live");
        checkPicks();
        checkEmbed();
        checkMeanings();
        if (sg_live) checkLive();
        printf("all good\n");
    }
    return 0;
}
