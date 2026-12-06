// Production follower/catalog with deterministic player and HTTP boundaries. No Spotify or network.
#import <UIKit/UIKit.h>
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Core/SGDataRoot.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/Haptics/Haptics.h"
#import <objc/runtime.h>
#import "player-state.inc"

#define CHECK(value) do { if (!(value)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #value); exit(1); } } while (0)

@interface SPTPlayerTrack ()
@property (nonatomic, readwrite) id URI;
@property (nonatomic, readwrite) NSString *artistName;
@property (nonatomic, readwrite) NSString *trackTitle;
@property (nonatomic, readwrite) NSDictionary *metadata;
@end
@implementation SPTPlayerTrack
@dynamic artistURI, provider;
@end
@interface SPTPlayerState ()
@property (nonatomic, readwrite) SPTPlayerTrack *track;
@property (nonatomic, readwrite) NSArray *future;
@property (nonatomic, readwrite) id contextURI;
@property (nonatomic, readwrite) SPTPlayerOptions *options;
@property (nonatomic, readwrite) BOOL isPaused, isPlaying, isLoading;
@end
@implementation SPTPlayerState
@dynamic sleepTimer, position, positionAsOfTimestamp;
@dynamic timestamp, playbackSpeed, duration, reverse;
@end

static SPTPlayerState *state;
static __weak id<SGPlayerStateObserver> observer;
static NSURL *walkCanvas;
static NSArray *walkEvidence;
static NSURL *store;
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return store.URLByDeletingLastPathComponent; }
static NSURL *editionAsset, *downloadedEdition;
static NSString *editionRequest;
static NSString *edition = @"first";
static NSDictionary *editorialVideos;
static NSArray *coverResults;
static NSDictionary *barcodeReply;
static NSString *spotifyUPC;
static NSString *expectedTrack;
static NSDictionary *songsReply;
static NSUInteger recordingReads;
static NSInteger recordingStatus = 200;
static BOOL hapticsRequest;
static NSUInteger metadataGets, barcodeGets;
static BOOL appleOn = YES;
static BOOL holdMetadata;
static dispatch_block_t sendMetadata;
static NSString *heldRecording;
static dispatch_block_t sendRecording;
static NSArray *spotifyArtists;           // the album metadata's artists, none by default
static NSUInteger spotifyTrackCount = 1;  // its tracks; the first is spotify:track:0000000000000000000001
BOOL SGMotionAppleMusicOn(void) { return appleOn; }
void SGListCoverPublish(NSDictionary<NSString *, NSURL *> *files) {}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    if ([path isEqual:SGSpotifyExtendedMetadataPath]) {
        NSArray *entity = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
        NSString *uri = SGPBText(SGPBFirst(entity, 1));
        CHECK([uri isEqual:expectedTrack] && allow == hapticsRequest && NSThread.isMainThread);
        recordingReads++;
        NSData *external = SGPBSerialize(@[SGPBString(1, @"isrc"), SGPBString(2, @"GBN9Y2200015")]);
        NSData *track = SGPBSerialize(songsReply ? @[SGPBBytes(10, external)] : @[SGPBString(2, @"Song")]);
        NSData *any = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"), SGPBBytes(2, track)]);
        NSData *entry = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])), SGPBString(2, uri), SGPBBytes(3, any)]);
        NSData *reply = SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(@[SGPBBytes(3, entry)]))]);
        if ([uri isEqual:heldRecording]) sendRecording = ^{ done(reply, recordingStatus, nil); };
        else done(reply, recordingStatus, nil);
        return ^{};
    }
    CHECK([path hasPrefix:@"/metadata/4/album/"] && !body && !allow &&
          (appleOn || SGAlbumCoverChoice(@"spotify:album:0000000000000000000123", nil)));
    metadataGets++;
    NSArray *ids = spotifyUPC ? @[@{@"type": @"upc", @"id": spotifyUPC}] : @[];
    NSMutableArray *gids = [NSMutableArray array], *artists = [NSMutableArray array];
    for (NSUInteger i = 1; i <= spotifyTrackCount; i++) [gids addObject:@{@"gid": [NSString stringWithFormat:@"%032lx", (unsigned long)i]}];
    for (NSString *name in spotifyArtists) [artists addObject:@{@"name": name}];
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"external_id":ids, @"artist":artists,
        @"disc": @[@{@"track": gids}]} options:0 error:nil];
    dispatch_block_t send = ^{ dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(json, 200, nil); }); };
    if (holdMetadata) sendMetadata = send;
    else send();
    return ^{};
}
static NSMutableArray *coverSearches;
static NSUInteger masterHits, mediaHits;
static NSArray *exactRecords;
static NSUInteger sentinelReads;
extern NSString *fixtureSimplifiedTitle(NSString *);
NSString *SGLyricsSimplifiedTitle(NSString *title) {
    if ([title isEqual:@"catalog sentinel"]) sentinelReads++;
    return fixtureSimplifiedTitle(title);
}
static NSData *redLogo, *blueLogo;
static BOOL blue;

static BOOL advanceAllowed = YES;
BOOL SGOptionalWorkMayRun(BOOL expensive) { return advanceAllowed; }
static NSMutableArray<NSString *> *requested;
static NSMutableDictionary<NSString *, SGMotionTicket *> *tickets;
static NSString *pendingChoiceTrack, *expiredMediaPath;
NSArray *SGMotionSourceOrder(void) { return @[@"canvas", @"applemusic"]; }
CGFloat SGMotionPixels(void) { return 720; }
NSURL *SGMotionCanvasIn(NSDictionary *metadata) {
    NSString *address = metadata[@"canvas.url"];
    return address ? [NSURL URLWithString:address] : nil;
}
SGMotionTicket *SGMotionRequestAlbumSongClip(NSString *uri, NSURL *canvas, NSString *artist, NSString *album, NSString *song, NSString *albumURI,
                     CGFloat pixels, void (^done)(NSURL *, NSString *)) {
    walkCanvas = canvas;
    walkEvidence = @[artist ?: @"", album ?: @"", song ?: @"", albumURI ?: @""];
    SGMotionTicket *ticket = [SGMotionTicket new];
    [requested addObject:uri];
    tickets[uri] = ticket;
    if ([uri isEqual:pendingChoiceTrack]) { ticket.selectedCover = YES; return ticket; }
    done(canvas, canvas ? @"canvas" : nil);
    return ticket;
}
void SGMotionFile(NSURL *remote, void (^done)(NSURL *)) { done(remote); }
SGMotionTicket *SGMotionRequestFile(NSURL *remote, void (^done)(NSURL *)) {
    SGMotionTicket *ticket = [SGMotionTicket new];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (ticket.cancelled) return;
        if (!editionAsset) { done(remote); return; }
        editionRequest = remote.path;
        if ([editionRequest isEqual:expiredMediaPath]) { done(nil); return; }
        if (![NSFileManager.defaultManager fileExistsAtPath:downloadedEdition.path])
            CHECK([NSFileManager.defaultManager copyItemAtURL:editionAsset toURL:downloadedEdition error:nil]);
        done(downloadedEdition);
    });
    return ticket;
}
void SGMotionStoreBytes(void (^done)(uint64_t bytes)) { done(0); }
void SGMotionStoreClear(void (^done)(BOOL complete)) {
    if ([NSFileManager.defaultManager fileExistsAtPath:downloadedEdition.path])
        CHECK([NSFileManager.defaultManager removeItemAtURL:downloadedEdition error:nil]);
    done(YES);
}
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
NSURL *SGMotionTestAlbumAnswersFile(void) { return store; }

static void waitFor(BOOL (^ready)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
    while (!ready() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(ready());
}

@interface CatalogProtocol : NSURLProtocol
@end
@implementation CatalogProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSURL *url = self.request.URL;
        NSData *data;
        if ([url.host isEqual:@"amp-api.music.apple.com"]) {
            NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            NSMutableDictionary *query = [NSMutableDictionary dictionary];
            for (NSURLQueryItem *item in parts.queryItems) query[item.name] = item.value;
            if ([url.path isEqual:@"/v1/catalog/us/albums/456"]) {
                CHECK([query[@"extend"] isEqual:@"editorialVideo"] && !self.request.allowsConstrainedNetworkAccess);
                data = [NSJSONSerialization dataWithJSONObject:@{@"data":exactRecords} options:0 error:nil];
            } else if ([url.path isEqual:@"/v1/catalog/us/songs"]) {
                CHECK([query[@"filter[isrc]"] isEqual:@"GBN9Y2200015"] && [query[@"include"] isEqual:@"albums"] &&
                      [query[@"extend[albums]"] isEqual:@"editorialVideo"] && !self.request.allowsConstrainedNetworkAccess);
                data = [NSJSONSerialization dataWithJSONObject:songsReply options:0 error:nil];
            } else if ([url.path isEqual:@"/v1/catalog/us/albums"]) {
                CHECK([query[@"filter[upc]"] isEqual:spotifyUPC] && [query[@"extend"] isEqual:@"editorialVideo"]);
                CHECK(!self.request.allowsConstrainedNetworkAccess);
                barcodeGets++;
                data = [NSJSONSerialization dataWithJSONObject:barcodeReply options:0 error:nil];
            } else {
            BOOL artist = [query[@"types"] isEqual:@"artists"];
            NSString *term = query[@"term"];
            NSArray *records = coverResults;
            if (records) {
                [coverSearches addObject:term];
                if (![query[@"include[albums]"] isEqual:@"tracks"]) { // the normal search has no track relationship
                    NSMutableArray *bare = [NSMutableArray array];
                    for (NSDictionary *record in records) {
                        NSMutableDictionary *metadata = record.mutableCopy;
                        [metadata removeObjectForKey:@"relationships"];
                        [bare addObject:metadata];
                    }
                    records = bare;
                }
            } else {
                NSDictionary *attributes = artist
                    ? @{@"name": term, @"editorialArtwork": @{@"musicContentColorLogoTrimmed":
                        @{@"url": @"https://fixture.invalid/logo.png", @"width": @1024, @"height": @1024}}}
                    : @{@"name": [term substringFromIndex:@"Artist ".length], @"artistName": @"Artist",
                        @"editorialVideo": editorialVideos ?: @{@"motionTallVideo3x4": @{@"video":
                            [NSString stringWithFormat:@"https://fixture.invalid/%@/%@/master.m3u8", edition,
                                [[term substringFromIndex:@"Artist ".length] stringByReplacingOccurrencesOfString:@" " withString:@"-"]]}}};
                records = @[@{@"attributes": attributes}];
            }
            data = [NSJSONSerialization dataWithJSONObject:
                @{@"results": @{artist ? @"artists" : @"albums": @{@"data": records}}} options:0 error:nil];
            }
        } else if ([url.path hasSuffix:@"master.m3u8"]) {
            masterHits++;
            data = [@"#EXTM3U\n#EXT-X-STREAM-INF:RESOLUTION=720x960\nmedia.m3u8" dataUsingEncoding:NSUTF8StringEncoding];
        } else if ([url.path hasSuffix:@"media.m3u8"]) {
            mediaHits++;
            data = [@"#EXTM3U\nclip.mp4" dataUsingEncoding:NSUTF8StringEncoding];
        } else {
            CHECK([url.path isEqual:@"/logo.png"]);
            data = blue ? blueLogo : redLogo;
        }
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:data];
        [self.client URLProtocolDidFinishLoading:self];
    });
}
- (void)stopLoading {}
@end

static NSURL *album(NSString *name) {
    __block BOOL finished = NO;
    __block NSURL *value;
    SGMotionAlbumCover(@"Artist", name, 720, ^(NSURL *file) { value = file; finished = YES; });
    waitFor(^BOOL { return finished; });
    return value;
}
static UIImage *logo(NSString *artist) {
    __block BOOL finished = NO;
    __block UIImage *value;
    SGMotionArtistLogo(artist, 1024, ^(UIImage *image) { value = image; finished = YES; });
    waitFor(^BOOL { return finished; });
    return value;
}

static NSDictionary *release(NSString *name, NSString *artist, BOOL single, NSArray *songs) {
    return @{@"attributes": @{@"name": name, @"artistName": artist, @"isSingle": @(single),
        @"editorialVideo": @{@"motionTallVideo3x4": @{@"video": @"https://fixture.invalid/f1/master.m3u8"}}},
        @"relationships": @{@"tracks": @{@"data": songs}}};
}

static NSDictionary *clipRelease(NSString *name, NSString *artist, BOOL single, NSArray *songs, NSString *folder) {
    NSString *video = [NSString stringWithFormat:@"https://fixture.invalid/%@/master.m3u8", folder];
    return @{@"attributes": @{@"name": name, @"artistName": artist, @"isSingle": @(single),
        @"editorialVideo": @{@"motionTallVideo3x4": @{@"video": video}}},
        @"relationships": @{@"tracks": @{@"data": songs}}};
}

static NSURL *songCover(NSString *artist, NSString *album, NSString *song) {
    __block BOOL finished = NO;
    __block NSURL *result;
    SGMotionRequestSongCover(artist, album, song, nil, nil, 720, ^(NSURL *file) { result = file; finished = YES; });
    waitFor(^BOOL { return finished; });
    return result;
}

static NSURL *coverForTrack(NSString *name, NSString *song, NSString *uri, NSString *track) {
    __block BOOL finished = NO;
    __block NSURL *result;
    SGMotionRequestSongCover(@"Pink Floyd", name, song, uri, track, 720, ^(NSURL *file) {
        CHECK(NSThread.isMainThread);
        result = file;
        finished = YES;
    });
    waitFor(^BOOL { return finished; });
    return result;
}

static NSURL *coverWithURI(NSString *name, NSString *song, NSString *uri) {
    return coverForTrack(name, song, uri, @"spotify:track:0000000000000000000002");
}

static void checkBarcode(void) {
    NSString *name = @"The Dark Side Of The Moon (50th Anniversary) [2023 Remaster]";
    NSString *song = @"Speak to Me - 2023 Remaster", *uri = @"spotify:album:0000000000000000000001";
    barcodeReply = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"fixtures/196589805232.json"] options:0 error:nil];
    coverResults = barcodeReply[@"data"];
    spotifyUPC = @"00196589805232";
    CHECK(!coverWithURI(name, song, nil)); // a cached title miss must not mask a later barcode
    CHECK(!metadataGets && !barcodeGets);
    holdMetadata = YES;
    SGMotionTicket *cancelled = SGMotionRequestSongCover(@"Pink Floyd", name, song, uri, @"spotify:track:0000000000000000000002", 720, ^(NSURL *file) { CHECK(NO); });
    waitFor(^BOOL { return sendMetadata != nil; });
    __block BOOL page = NO, pageAsked = NO;
    SGMotionPageAlbumCover(@"Pink Floyd", name, uri, 720, ^(NSURL *file, BOOL identified) {
        CHECK(!file && !identified);
        SGMotionAlbumRowMatcher(@"Pink Floyd", name, uri, 720, ^(SGMotionRowMatch rows) { CHECK(!rows); }, ^(NSURL *row) {
            CHECK(!row);
            SGMotionPageIdentifierCover(uri, @"Pink Floyd", name, 720, ^(NSURL *clip, SGMotionIdentifierOutcome outcome) {
                CHECK([clip.path isEqual:@"/1665303755/clip.mp4"]); page = YES;
            });
            pageAsked = YES;
        });
    });
    waitFor(^BOOL { return pageAsked; });
    [cancelled cancel];
    holdMetadata = NO;
    sendMetadata();
    sendMetadata = nil;
    waitFor(^BOOL { return page; });
    CHECK([coverWithURI(name, song, uri).path isEqual:@"/1665303755/clip.mp4"]);
    CHECK(metadataGets == 1 && barcodeGets == 1);
    // The notes contain a still plain edition; they cannot override this URI's downloaded anniversary clip.
    CHECK([coverWithURI(@"The Dark Side of the Moon", song, uri).path isEqual:@"/1665303755/clip.mp4"]);
    CHECK(coverWithURI(coverResults[1][@"attributes"][@"name"], song, uri));
    CHECK(metadataGets == 1 && barcodeGets == 1);

    NSString *other = @"spotify:album:0000000000000000000002";
    expectedTrack = @"spotify:track:0000000000000000000002";
    spotifyUPC = @"093624912194"; // a different real barcode, with a significant leading zero
    CHECK(!coverWithURI(name, song, other)); // even the record with video has the wrong UPC
    CHECK(metadataGets == 2 && barcodeGets == 2);
    spotifyUPC = nil;
    other = @"spotify:album:0000000000000000000003";
    appleOn = NO;
    CHECK(!coverWithURI(name, song, other) && metadataGets == 2);
    appleOn = YES;
    CHECK(!coverWithURI(name, song, other) && metadataGets == 3 && barcodeGets == 2);
    CHECK(!coverWithURI(name, song, other) && metadataGets == 3);
    spotifyUPC = @"5054197493980"; // observed distributor UPC: neither returned album carries it
    NSDictionary *fixture = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"fixtures/GBN9Y2200015.json"] options:0 error:nil];
    songsReply = fixture;
    // The previous track on `other` had no ISRC. Its album's first track has one.
    expectedTrack = @"spotify:track:0000000000000000000001";
    CHECK([coverForTrack(name, @"Another recording", other, expectedTrack).path isEqual:@"/1665303755/clip.mp4"]);
    expectedTrack = @"spotify:track:0000000000000000000002";
    CHECK([coverWithURI(name, song, @"spotify:album:1ipVQZ4voJtfJxCNlR8lg4").path isEqual:@"/1665303755/clip.mp4"]);

    expectedTrack = @"spotify:track:0000000000000000000001"; // page uses the album's first GID, not the player
    __block BOOL firstTrack = NO;
    SGMotionPageIdentifierCover(@"spotify:album:0000000000000000000004", @"Pink Floyd", name, 720, ^(NSURL *file, SGMotionIdentifierOutcome outcome) {
        CHECK([file.path isEqual:@"/1665303755/clip.mp4"]); firstTrack = YES;
    });
    waitFor(^BOOL { return firstTrack; });

    expectedTrack = @"spotify:track:0000000000000000000002";
    NSDictionary *record = fixture[@"data"][0][@"relationships"][@"albums"][@"data"][0];
    NSMutableDictionary *second = [record mutableCopy];
    second[@"id"] = @"another-edition";
    NSDictionary *(^replyWithAlbums)(NSArray *) = ^NSDictionary *(NSArray *albums) {
        NSMutableDictionary *hit = [fixture[@"data"][0] mutableCopy];
        hit[@"relationships"] = @{@"albums": @{@"data": albums}};
        return @{@"data": @[hit]};
    };
    // Two exact barcodes for November Rain; three soundtrack editions for How Far I'll Go.
    // After delivery another track on the same URI must still consult its identifiers.
    NSDictionary *(^candidate)(NSString *, NSString *, NSString *, NSNumber *, NSString *) =
        ^NSDictionary *(NSString *identifier, NSString *album, NSString *upc, NSNumber *tracks, NSString *clip) {
            NSMutableDictionary *attrs = [@{@"name":album, @"isSingle":@NO, @"trackCount":tracks, @"upc":upc} mutableCopy];
            if (clip) attrs[@"editorialVideo"] = clipRelease(album, @"", NO, @[], clip)[@"attributes"][@"editorialVideo"];
            return @{@"id":identifier, @"attributes":attrs};
        };
    NSString *rain = @"Use Your Illusion I", *moana = @"Moana (Original Motion Picture Soundtrack)";
    NSString *rainURI = @"spotify:album:0000000000000000000031", *moanaURI = @"spotify:album:0000000000000000000032";
    NSDictionary *savedBarcode = barcodeReply;
    spotifyUPC = @"720642441527";
    NSDictionary *rainA = candidate(@"114561", rain, spotifyUPC, @16, @"P359497653");
    BOOL (^confirmedDuplicate)(NSString *, NSArray *) = ^BOOL(NSString *uri, NSArray *rows) {
        barcodeReply = @{@"data":rows};
        __block BOOL finished = NO, confirmed = NO;
        SGMotionPageIdentifierCover(uri, @"Guns N' Roses", rain, 720, ^(NSURL *file, SGMotionIdentifierOutcome outcome) {
            confirmed = outcome == SGMotionIdentifierClip && [file.path isEqual:@"/P359497653/clip.mp4"];
            finished = YES;
        });
        waitFor(^BOOL { return finished; });
        return confirmed;
    };
    BOOL skipStill = confirmedDuplicate(@"spotify:album:0000000000000000000033", @[candidate(@"114561", rain, spotifyUPC, @16, nil), rainA]);
    BOOL keepFirst = confirmedDuplicate(@"spotify:album:0000000000000000000034", @[rainA, candidate(@"114561", rain, spotifyUPC, @16, @"different")]);
    fprintf(stderr, "same UPC ID: still then video %s; first of two videos %s\n", skipStill ? "PASS" : "FAIL", keepFirst ? "PASS" : "FAIL");
    CHECK(skipStill && keepFirst);
    barcodeReply = @{@"data":@[rainA, candidate(@"1440896026", rain, spotifyUPC, @16, @"P359497653")]};
    BOOL rainClip = [coverWithURI(rain, @"November Rain", rainURI).path isEqual:@"/P359497653/clip.mp4"];
    barcodeReply = @{@"data":@[rainA, candidate(@"1440896026", rain, spotifyUPC, @16, nil)]};
    CHECK(!coverForTrack(rain, @"Another track", rainURI, @"spotify:track:0000000000000000000001"));
    spotifyUPC = nil;
    NSDictionary *a = candidate(@"40", moana, @"", @40, @"P561704611"), *b = candidate(@"59", moana, @"", @59, @"P561704611");
    songsReply = replyWithAlbums(@[a, b, candidate(@"66", moana, @"", @66, @"P561704611")]);
    BOOL moanaClip = [coverWithURI(moana, @"How Far I'll Go", moanaURI).path isEqual:@"/P561704611/clip.mp4"];
    songsReply = replyWithAlbums(@[a, b, candidate(@"66", moana, @"", @66, @"different")]);
    expectedTrack = @"spotify:track:0000000000000000000001";
    CHECK(!coverForTrack(moana, @"Another track", moanaURI, expectedTrack));
    fprintf(stderr, "issue 67: November Rain %s; How Far I'll Go %s\n", rainClip ? "PASS" : "FAIL", moanaClip ? "PASS" : "FAIL");
    CHECK(rainClip && moanaClip);
    expectedTrack = @"spotify:track:0000000000000000000002";
    barcodeReply = savedBarcode;
    NSMutableDictionary *attributes = [second[@"attributes"] mutableCopy];
    attributes[@"isSingle"] = @YES;
    second[@"attributes"] = attributes;
    songsReply = replyWithAlbums(@[second]);
    CHECK(!coverWithURI(name, song, @"spotify:album:0000000000000000000006"));

    // Persisted song4 misses include still releases identified only by a track, not the header artist.
    spotifyUPC = @"196589805232";
    coverResults = @[@{@"attributes": @{@"name": @"Legacy still", @"artistName": @"Compilation", @"isSingle": @NO},
                       @"relationships": @{@"tracks": @{@"data": @[@{@"attributes": @{@"name": @"One", @"artistName": @"Pink Floyd"}}]}}}];
    NSUInteger before = metadataGets;
    BOOL legacyStill = [coverWithURI(@"Legacy still", @"One", @"spotify:album:0000000000000000000007").path isEqual:@"/1665303755/clip.mp4"] && metadataGets == before + 1;
    // A clip kept under the older song key is still that track's clip: no search, no identifier lookup.
    NSUInteger searched = coverSearches.count;
    legacyStill = legacyStill && [coverWithURI(@"Legacy clip", @"One", @"spotify:album:0000000000000000000012").path isEqual:@"/legacy-clip.mp4"]
        && coverSearches.count == searched && metadataGets == before + 1;
    NSString *upgrade = @"spotify:album:0000000000000000000020";
    CHECK([coverWithURI(@"Upgrade", @"One", upgrade).path isEqual:@"/song-seven.mp4"]);
    CHECK(metadataGets == before + 1 && coverSearches.count == searched);
    CHECK([coverWithURI(@"Upgrade", @"Two", upgrade).path isEqual:@"/1665303755/clip.mp4"]);

    coverResults = @[];
    spotifyUPC = nil;
    songsReply = fixture;
    BOOL withoutUPC = [coverWithURI(name, song, @"spotify:album:0000000000000000000008").path isEqual:@"/1665303755/clip.mp4"];

    spotifyUPC = @"5054197493980";
    recordingStatus = 401;
    hapticsRequest = YES;
    __block BOOL hapticsDone = NO;
    SGSpotifyISRCWithOutcome(expectedTrack, 1, ^(NSString *code, BOOL failed) {
        CHECK(!code && !failed); hapticsDone = YES;  // legacy caller's 401 classification
    });
    waitFor(^BOOL { return hapticsDone; });
    hapticsRequest = NO;
    NSString *retryURI = @"spotify:album:0000000000000000000009";
    CHECK(!coverWithURI(name, song, retryURI));
    recordingStatus = 200;
    BOOL retried = [coverWithURI(name, song, retryURI).path isEqual:@"/1665303755/clip.mp4"];

    NSMutableDictionary *punctuation = [record mutableCopy], *punctAttrs = [record[@"attributes"] mutableCopy];
    punctAttrs[@"name"] = @"=";
    punctuation[@"attributes"] = punctAttrs;
    songsReply = replyWithAlbums(@[punctuation]);
    BOOL different = !coverWithURI(@"+", song, @"spotify:album:0000000000000000000010");
    BOOL identical = [coverWithURI(@"=", song, @"spotify:album:0000000000000000000011").path isEqual:@"/1665303755/clip.mp4"];
    fprintf(stderr, "motion: legacy still %s; absent UPC %s; unanswered retry %s; punctuation %s\n",
            legacyStill ? "PASS" : "FAIL", withoutUPC ? "PASS" : "FAIL", retried ? "PASS" : "FAIL", different && identical ? "PASS" : "FAIL");
    CHECK(legacyStill && withoutUPC && retried && different && identical);

    // The recording's only release is Apple's "X - Single" for Spotify's single "X" (MEOVV's HANDS UP, issue #48);
    // "Rich Man - Single" is not "Rich Man - The 6th Mini Album" although their edition-stripped names agree.
    NSDictionary *(^named)(NSString *, BOOL) = ^NSDictionary *(NSString *title, BOOL isSingle) {
        NSMutableDictionary *copy = [record mutableCopy], *attrs = [record[@"attributes"] mutableCopy];
        attrs[@"name"] = title;
        attrs[@"isSingle"] = @(isSingle);
        copy[@"attributes"] = attrs;
        copy[@"id"] = title;
        return copy;
    };
    spotifyUPC = nil;
    songsReply = replyWithAlbums(@[named(@"HANDS UP - Single", YES)]);
    BOOL recordingSingle = [coverWithURI(@"HANDS UP", song, @"spotify:album:0000000000000000000013").path isEqual:@"/1665303755/clip.mp4"];
    songsReply = replyWithAlbums(@[named(@"Rich Man - Single", YES)]);
    BOOL leadSingleKept = !coverWithURI(@"Rich Man - The 6th Mini Album", song, @"spotify:album:0000000000000000000014");
    fprintf(stderr, "motion: recording single %s, lead single not the album %s\n", recordingSingle ? "PASS" : "FAIL", leadSingleKept ? "PASS" : "FAIL");
    CHECK(recordingSingle && leadSingleKept);
    NSString *raceURI = @"spotify:album:0000000000000000000022", *raceAlbum = @"Concurrent editions";
    heldRecording = expectedTrack = @"spotify:track:0000000000000000000001";
    songsReply = nil;  // current track has no ISRC; retain its reply until the next track finishes
    coverResults = @[clipRelease(raceAlbum, @"Pink Floyd", NO, @[], @"edition-A")];
    NSUInteger searchesBeforeRace = coverSearches.count;
    __block BOOL currentDone = NO, pageDone = NO;
    __block NSURL *currentFile, *pageFile;
    SGMotionRequestSongCover(@"Pink Floyd", raceAlbum, @"Current", raceURI, heldRecording, 720, ^(NSURL *file) {
        currentFile = file; currentDone = YES;
    });
    waitFor(^BOOL { return sendRecording != nil; });
    SGMotionPageIdentifierCover(raceURI, @"Pink Floyd", raceAlbum, 720, ^(NSURL *file, SGMotionIdentifierOutcome outcome) {
        pageFile = file; pageDone = YES;
    });
    songsReply = replyWithAlbums(@[named(raceAlbum, NO)]);
    expectedTrack = @"spotify:track:0000000000000000000002";
    CHECK([coverForTrack(raceAlbum, @"Next", raceURI, expectedTrack).path isEqual:@"/1665303755/clip.mp4"]);
    sendRecording(); sendRecording = nil; heldRecording = nil;
    waitFor(^BOOL { return currentDone && pageDone; });
    fprintf(stderr, "concurrent editions: current=%s page=%s\n", currentFile.path.UTF8String ?: "none", pageFile.path.UTF8String ?: "none");
    CHECK([currentFile.path isEqual:@"/1665303755/clip.mp4"] && [pageFile.path isEqual:currentFile.path]);
    CHECK(coverSearches.count == searchesBeforeRace);
    songsReply = nil;
    expectedTrack = nil;
    coverResults = nil;
}

static void checkSoundtrack(void) {
    // Trimmed US catalog 1810796698 (the final five entries are music videos),
    // and the different display credits from Spotify album 2HwRKkEp7jXbxXwcGyZYHK.
    NSArray *rows = @[
        @[@"Lose My Mind (feat. Doja Cat)", @"Don Toliver", @"Don Toliver, Doja Cat"],
        @[@"No Room For A Saint (feat. Nathan Nicholson)", @"Dom Dolla & Nathan Nicholson", @"Dom Dolla, Nathan Nicholson"],
        @[@"Drive", @"Ed Sheeran"], @[@"Just Keep Watching", @"Tate McRae"], @[@"Messy", @"ROSÉ"],
        @[@"Don't Let Me Drown", @"Burna Boy"], @[@"Underdog", @"Roddy Ricch"], @[@"Grandma Calls The Boy Bad News", @"RAYE"],
        @[@"Bad As I Used To Be", @"Chris Stapleton"], @[@"Baja California", @"Myke Towers"],
        @[@"OMG!", @"Tiësto & Sexyy Red", @"Tiësto, Sexyy Red"], @[@"All At Once", @"Madison Beer"], @[@"D.A.N.C.E", @"Peggy Gou"],
        @[@"DOUBLE C", @"PAWSA"], @[@"Attention", @"Mr Eazi"], @[@"Give Me Love", @"Darkoo"], @[@"Gasoline", @"Obongjayar"]
    ];
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSArray *row in rows) [tracks addObject:@{@"attributes": @{@"name": row[0], @"artistName": row[1]}}];
    NSString *name = @"F1 The Album";
    coverResults = @[release(name, @"Various Artists", NO, tracks), release(@"F1 The Album (Cinematic Edition)", @"Hans Zimmer", NO, tracks)];
    CHECK(!songCover(name, name, nil)); // the old header strings alone don't identify a compilation
    CHECK(songCover(@"Various Artists", name, nil)); // opening the album fetched both playlists
    NSUInteger masters = masterHits, media = mediaHits;
    coverSearches = [NSMutableArray array];
    for (NSArray *row in rows) CHECK([songCover(row.lastObject, name, row[0]).path isEqual:@"/f1/clip.mp4"]);
    CHECK(masterHits == masters && mediaHits == media);
    CHECK([coverSearches isEqual:@[name]]); // no per-track search for the same soundtrack
    // A full first page would normally invite a narrower artist-qualified network search.
    // For album-page rows the same record set must be used even after a localized credit misses.
    NSString *page = @"Page soundtrack";
    NSArray *pageTracks = [tracks arrayByAddingObject:@{@"attributes": @{@"name": @"Catalog Sentinel", @"artistName": @"Singer"}}];
    NSMutableArray *full = [NSMutableArray arrayWithObject:release(page, @"Various Artists", NO, pageTracks)];
    while (full.count < 10) [full addObject:release(@"Other release", @"Another artist", NO, @[])];
    coverResults = full;
    [coverSearches removeAllObjects];
    __block BOOL rowDone = NO;
    SGMotionAlbumRowMatcher(@"Spotify soundtrack credit", page, nil, 720, ^(SGMotionRowMatch match) {
        CHECK(sentinelReads == 1); // catalog normalization finished before the first cell
        CHECK(match && !match(@"현지화된 이름", @"Drive"));
        CHECK(match(@"Ed Sheeran", @"Drive"));
        CHECK(sentinelReads == 1);
    }, ^(NSURL *clip) { CHECK([clip.path isEqual:@"/f1/clip.mp4"]); rowDone = YES; });
    waitFor(^BOOL { return rowDone; });
    CHECK([coverSearches isEqual:@[page]]);
    CHECK(!songCover(@"Someone Else", name, @"Drive"));
    CHECK(!songCover(@"Ed Sheeran", name, @"Different Song"));
    coverResults = @[release(@"Starboy", @"The Weeknd", NO, @[@{@"attributes":
        @{@"name": @"Starboy (feat. Daft Punk)", @"artistName": @"The Weeknd"}}])];
    CHECK(songCover(@"The Weeknd, Daft Punk", @"Starboy", @"Starboy"));
    CHECK(songCover(@"The Weeknd", @"Starboy", @"A song missing from the returned track list"));
    coverResults = @[release(@"Soundtrack", @"Cast", NO, @[@{@"attributes":
        @{@"name": @"Theme (2017 Remaster)", @"artistName": @"Singer"}}])];
    CHECK(songCover(@"Singer", @"Soundtrack", @"Theme - 2021 Remaster"));
    // Apple Music names an EP "X - EP" where Spotify names it "X" (aespa's Rich Man, issue #43).
    NSString *ep = @"Rich Man - The 6th Mini Album";
    coverResults = @[release([ep stringByAppendingString:@" - EP"], @"aespa", NO,
        @[@{@"attributes": @{@"name": @"Rich Man", @"artistName": @"aespa"}}])];
    BOOL epCover = songCover(@"aespa", ep, nil) != nil;
    __block BOOL epRow = NO, epRowClip = NO;
    SGMotionAlbumRowMatcher(@"aespa", ep, nil, 720, ^(SGMotionRowMatch match) { CHECK(!match); },
        ^(NSURL *clip) { epRowClip = clip != nil; epRow = YES; });
    waitFor(^BOOL { return epRow; });
    fprintf(stderr, "motion: EP suffix cover %s, rows %s\n", epCover ? "PASS" : "FAIL", epRowClip ? "PASS" : "FAIL");
    CHECK(epCover && epRowClip);
    // Apple Music names a single "X - Single" where Spotify names it "X" (MEOVV's HANDS UP, issue #48). Beside an
    // album of the same name it is the album's lead single, and a still one proves nothing.
    NSArray *handsUp = @[@{@"attributes": @{@"name": @"HANDS UP", @"artistName": @"MEOVV"}}];
    coverResults = @[clipRelease(@"HANDS UP - Single", @"MEOVV", YES, handsUp, @"single")];
    BOOL singleCover = [songCover(@"MEOVV", @"HANDS UP", nil).path isEqual:@"/single/clip.mp4"];
    BOOL singleSong = [songCover(@"MEOVV", @"HANDS UP", @"HANDS UP").path isEqual:@"/single/clip.mp4"];
    __block BOOL singleRow = NO, singleRowClip = NO;
    SGMotionAlbumRowMatcher(@"MEOVV", @"HANDS UP", nil, 720, ^(SGMotionRowMatch match) { CHECK(!match); },
        ^(NSURL *clip) { singleRowClip = [clip.path isEqual:@"/single/clip.mp4"]; singleRow = YES; });
    waitFor(^BOOL { return singleRow; });
    coverResults = @[clipRelease(@"Whiplash - Single", @"aespa", YES, tracks, @"lead"), clipRelease(@"Whiplash", @"aespa", NO, tracks, @"album")];
    BOOL albumOverLead = [songCover(@"aespa", @"Whiplash", nil).path isEqual:@"/album/clip.mp4"];
    __block BOOL leadRow = NO, leadRowClip = NO;
    SGMotionAlbumRowMatcher(@"aespa", @"Whiplash", nil, 720, ^(SGMotionRowMatch match) { CHECK(!match); },
        ^(NSURL *clip) { leadRowClip = [clip.path isEqual:@"/album/clip.mp4"]; leadRow = YES; });
    waitFor(^BOOL { return leadRow; });
    coverResults = @[@{@"attributes": @{@"name": @"Still Single - Single", @"artistName": @"Artist", @"isSingle": @YES}}];
    BOOL stillSingle = !songCover(@"Artist", @"Still Single", nil);
    // The singer's same-named single must not stand in for the soundtrack that holds the song.
    NSArray *theme = @[@{@"attributes": @{@"name": @"Theme Park", @"artistName": @"Singer"}}];
    coverResults = @[clipRelease(@"Theme Park - Single", @"Singer", YES, theme, @"lead-single"), clipRelease(@"Theme Park", @"Various Artists", NO, theme, @"ost")];
    stillSingle = stillSingle && [songCover(@"Singer", @"Theme Park", @"Theme Park").path isEqual:@"/ost/clip.mp4"];
    // Spotify's own "X - Single" keeps Apple's single apart from its album "X".
    coverResults = @[clipRelease(@"Spring - Single", @"Band", YES, @[], @"spring-single"), clipRelease(@"Spring", @"Band", NO, @[], @"spring-album")];
    stillSingle = stillSingle && [songCover(@"Band", @"Spring - Single", nil).path isEqual:@"/spring-single/clip.mp4"]
        && [songCover(@"Band", @"Spring", nil).path isEqual:@"/spring-album/clip.mp4"];
    fprintf(stderr, "motion: single suffix cover %s, song %s, rows %s; album over its lead single %s, rows %s; still single %s\n",
            singleCover ? "PASS" : "FAIL", singleSong ? "PASS" : "FAIL", singleRowClip ? "PASS" : "FAIL",
            albumOverLead ? "PASS" : "FAIL", leadRowClip ? "PASS" : "FAIL", stillSingle ? "PASS" : "FAIL");
    CHECK(singleCover && singleSong && singleRowClip && albumOverLead && leadRowClip && stillSingle);

    coverResults = @[release(@"Original (Deluxe)", @"Artist", NO, tracks)];
    CHECK(!album(@"Original"));
    CHECK(album(@"Original (Deluxe)")); // the bare miss must not mask the edition's hit
    coverResults = @[release(@"Only Remaster - 2011 Remaster", @"Various Artists", NO, tracks)];
    CHECK(!songCover(@"Ed Sheeran", @"Only Remaster", @"Drive"));
    coverResults = @[release(@"Single Trap", @"Ed Sheeran", YES, tracks)];
    CHECK(!songCover(@"Ed Sheeran", @"Single Trap", @"Drive"));
    coverResults = @[release(@"Ambiguous", @"Various Artists", NO, tracks), release(@"Ambiguous", @"Another Album Artist", NO, tracks)];
    CHECK(!songCover(@"Ed Sheeran", @"Ambiguous", @"Drive"));
    coverResults = @[release(@"Cast Recording", @"Stage Cast", NO, tracks)];
    CHECK(songCover(@"Ed Sheeran", @"Cast Recording", @"Drive"));
    CHECK(!songCover(@"Ed Sheeran & Band", @"Cast Recording", @"Drive"));
    NSString *hits = @"Greatest Hits";
    coverResults = @[@{@"attributes": @{@"name": hits, @"artistName": @"Artist", @"isSingle": @NO}},
                     release(hits, @"Other Band", NO, @[@{@"attributes": @{@"name": @"Theme", @"artistName": @"Artist"}}])];
    BOOL stayedStill = !songCover(@"Artist", hits, @"Theme");
    __block BOOL exactStill = NO;
    SGMotionPageAlbumCover(@"Artist", hits, nil, 720, ^(NSURL *file, BOOL identified) { CHECK(!file && identified); exactStill = YES; });
    waitFor(^BOOL { return exactStill; });
    [coverSearches removeAllObjects];
    coverResults = @[];
    CHECK(!songCover(@"Solo", @"Absent", @"Theme"));
    coverResults = @[release(@"Different Title", @"Artist", NO, tracks)];
    CHECK(!songCover(@"Solo", @"Short result", @"Theme"));
    CHECK(stayedStill);
    CHECK(([coverSearches isEqual:@[@"Absent", @"Short result"]]));
    coverResults = nil;
}
// Issue #82, Apple's US catalog and Spotify's metadata as read on 2026-11-28 (only the fields used here; local video URLs).
static NSDictionary *appleEdition(NSString *identifier, NSString *name, NSString *artist, NSNumber *tracks, NSString *clip, NSArray *songs) {
    NSMutableDictionary *attrs = [@{@"name": name, @"artistName": artist, @"isSingle": @NO, @"trackCount": tracks} mutableCopy];
    if (clip) attrs[@"editorialVideo"] = @{@"motionTallVideo3x4": @{@"video": [NSString stringWithFormat:@"https://fixture.invalid/%@/master.m3u8", clip]}};
    return @{@"id": identifier, @"attributes": attrs, @"relationships": @{@"tracks": @{@"data": songs ?: @[]}}};
}
static NSDictionary *recordingReply(NSArray *albums) {
    return @{@"data": @[@{@"id": @"song", @"attributes": @{@"isrc": @"GBN9Y2200015"}, @"relationships": @{@"albums": @{@"data": albums}}}]};
}
static void clearCatalog(void) {
    __block BOOL cleared = NO;
    SGMotionCacheClear(^(BOOL complete) { cleared = YES; });
    waitFor(^BOOL { return cleared; });
}
static NSURL *playerCover(NSString *artist, NSString *album, NSString *song, NSString *uri, NSString *track) {
    __block BOOL finished = NO;
    __block NSURL *result;
    expectedTrack = track;
    SGMotionRequestSongCover(artist, album, song, uri, track, 720, ^(NSURL *file) { result = file; finished = YES; });
    waitFor(^BOOL { return finished; });
    return result;
}
// The album page as AlbumHeader.x asks: the identifiers, then the title for a miss or, for a still edition, its year's.
static NSURL *pageCover(NSString *artist, NSString *album, NSString *uri, SGMotionIdentifierOutcome *outcome) {
    __block BOOL finished = NO;
    __block NSURL *result;
    expectedTrack = @"spotify:track:0000000000000000000001";
    SGMotionPageIdentifierCover(uri, artist, album, 720, ^(NSURL *file, SGMotionIdentifierOutcome found) {
        if (outcome) *outcome = found;
        if (file || (found != SGMotionIdentifierMiss && found != SGMotionIdentifierStill)) { result = file; finished = YES; return; }
        if (found == SGMotionIdentifierStill)
            SGMotionPageStillEditionCover(uri, artist, album, 720, ^(NSURL *clip) { result = clip; finished = YES; });
        else SGMotionPageAlbumCover(artist, album, uri, 720, ^(NSURL *clip, BOOL identified) { result = clip; finished = YES; });
    });
    waitFor(^BOOL { return finished; });
    return result;
}

static void checkIssue82(void) {
    NSString *track = @"spotify:track:0000000000000000000002";
    barcodeReply = @{@"data": @[]};
    // B4: Spotify's 2016 "Moana (Original Motion Picture Soundtrack)" (45f9e25da809496dbf10f7c811f0696c, UPC
    // 00050087334925, which Apple does not carry). The ISRCs of "An Innocent Warrior" (NZSO01600013) and the first track
    // (USWD11677853) are on these six editions whose names lose their brackets to "Moana"; three move, with one video.
    NSString *moana = @"Moana (Original Motion Picture Soundtrack)", *video = @"P555933341";
    NSArray *moanaEditions = @[
        appleEdition(@"1436926792", @"Moana (Original Motion Picture Soundtrack/Japanese Version)", @"Various Artists", @41, nil, nil),
        appleEdition(@"1442445678", moana, @"Various Artists", @40, nil, nil),
        appleEdition(@"1442346010", @"Moana (Te Hopukanga Puoro O Te Kiriata Taketake)", @"Various Artists", @42, nil, nil),
        appleEdition(@"1440639027", @"Moana (Original Motion Picture Soundtrack/Deluxe Edition)", @"Lin-Manuel Miranda & Mark Mancina", @59, video, nil),
        appleEdition(@"1440634928", moana, @"Lin-Manuel Miranda & Mark Mancina", @40, video, nil),
        appleEdition(@"1440647431", @"Moana (Original Motion Picture Soundtrack) [Deluxe Edition]",
                @"Lin-Manuel Miranda, Opetaia Foa’i, Mark Mancina & Auli'i Cravalho", @66, video, nil)];
    songsReply = recordingReply(moanaEditions);
    spotifyUPC = @"00050087334925";
    spotifyTrackCount = 40;
    spotifyArtists = @[@"Lin-Manuel Miranda", @"Mark Mancina", @"Disney"];
    clearCatalog();
    NSString *clip = [NSString stringWithFormat:@"/%@/clip.mp4", video];
    NSString *player = @"spotify:album:0000000000000000000082";
    CHECK(!SGMotionCachedAlbumAddress(player, nil, 720));
    BOOL warrior = [playerCover(@"Vai Mahina, Sulata Foai-Amiatu, Matthew Ineleo", moana, @"An Innocent Warrior", player, track).path isEqual:clip];
    SGMotionIdentifierOutcome outcome = SGMotionIdentifierUnavailable;
    BOOL afterPlayer = [pageCover(@"Lin-Manuel Miranda, Mark Mancina, Disney", moana, player, &outcome).path isEqual:clip]
        && outcome == SGMotionIdentifierClip;
    BOOL page = [pageCover(@"Lin-Manuel Miranda, Mark Mancina, Disney", moana, @"spotify:album:0000000000000000000083", &outcome).path isEqual:clip]
        && outcome == SGMotionIdentifierClip;
    // Without Spotify's album artists the edition named exactly so by Various Artists (still) keeps it ambiguous.
    spotifyArtists = nil;
    BOOL guarded = !playerCover(@"Vai Mahina, Sulata Foai-Amiatu, Matthew Ineleo", moana, @"An Innocent Warrior",
                                @"spotify:album:0000000000000000000084", track);
    fprintf(stderr, "issue 82 B4: An Innocent Warrior %s; album page after it %s, alone %s; no album artists stays ambiguous %s\n",
            warrior ? "PASS" : "FAIL", afterPlayer ? "PASS" : "FAIL", page ? "PASS" : "FAIL", guarded ? "PASS" : "FAIL");
    CHECK(warrior && afterPlayer && page && guarded);
    CHECK([SGMotionCachedAlbumAddress(player, nil, 720).path isEqual:clip]);
    appleOn = NO;
    CHECK(!SGMotionCachedAlbumAddress(player, nil, 720));
    appleOn = YES;

    // B7: Spotify's "Doo-Wops & Hooligans" (1uyf3l2d4XYwiEqAb7t7fX, ten tracks, UPC 075679974563; Marry You USAT21001887).
    // Apple's UPC reply is fuzzy and has none of it, and the ISRC is only on playlists' compilations, so the title decides:
    // Apple has the album by Bruno Mars twice, with these ten tracks (moving) and with two bonus tracks (still).
    NSString *dooWops = @"Doo-Wops & Hooligans";
    NSArray *marry = @[@{@"attributes": @{@"name": @"Marry You", @"artistName": @"Bruno Mars"}}];
    barcodeReply = @{@"data": @[appleEdition(@"578054234", dooWops, @"Bruno Mars", @12, nil, nil)]};
    songsReply = recordingReply(@[appleEdition(@"1632466562", @"Wedding Songs", @"Various Artists", @20, @"wedding", nil)]);
    coverResults = @[appleEdition(@"576670451", @"Doo-Wops & Hooligans (Deluxe)", @"Bruno Mars", @14, @"deluxe", marry),
                     appleEdition(@"576654788", dooWops, @"Bruno Mars", @10, @"dw10", marry),
                     appleEdition(@"578054234", dooWops, @"Bruno Mars", @12, nil, marry),
                     appleEdition(@"1841435033", @"Doo-Wops & Hooligans (Deluxe)", @"Bruno Mars", @13, nil, marry),
                     appleEdition(@"894313115", @"Tribute to Bruno Mars: Doo-Wops & Hooligans", @"Molotov Cocktail Piano", @12, nil, @[])];
    spotifyUPC = @"075679974563";
    spotifyArtists = @[@"Bruno Mars"];
    spotifyTrackCount = 10;
    clearCatalog();
    // From here on nothing is cleared: what one edition's lookup keeps must not answer another's. Asked without an album
    // (no track count), the two editions leave the title ambiguous; that must not hold back the edition that has one.
    BOOL countless = !playerCover(@"Bruno Mars", dooWops, @"Marry You", nil, track);
    __block BOOL countlessDone = NO, countlessPage = NO;
    SGMotionPageAlbumCover(@"Bruno Mars", dooWops, nil, 720, ^(NSURL *file, BOOL identified) { countlessPage = !file; countlessDone = YES; });
    waitFor(^BOOL { return countlessDone; });
    countless = countless && countlessPage;
    BOOL marryYou = [playerCover(@"Bruno Mars", dooWops, @"Marry You", @"spotify:album:0000000000000000000085", track).path isEqual:@"/dw10/clip.mp4"];
    BOOL dooWopsPage = [pageCover(@"Bruno Mars", dooWops, @"spotify:album:0000000000000000000086", &outcome).path isEqual:@"/dw10/clip.mp4"];
    // Spotify's twelve-track edition is Apple's still one, even after the ten-track edition kept its clip, and an
    // edition count neither has leaves them ambiguous.
    spotifyTrackCount = 12;
    BOOL twelve = !playerCover(@"Bruno Mars", dooWops, @"Marry You", @"spotify:album:0000000000000000000087", track)
        && !pageCover(@"Bruno Mars", dooWops, @"spotify:album:0000000000000000000089", &outcome);
    spotifyTrackCount = 11;
    BOOL eleven = !pageCover(@"Bruno Mars", dooWops, @"spotify:album:0000000000000000000088", &outcome);
    fprintf(stderr, "issue 82 B7: countless lookups ambiguous %s; Marry You %s; album page %s; twelve-track edition still %s; "
            "unmatched count ambiguous %s\n", countless ? "PASS" : "FAIL", marryYou ? "PASS" : "FAIL",
            dooWopsPage ? "PASS" : "FAIL", twelve ? "PASS" : "FAIL", eleven ? "PASS" : "FAIL");
    CHECK(countless && marryYou && dooWopsPage && twelve && eleven);
    barcodeReply = nil; songsReply = nil; coverResults = nil; spotifyUPC = nil; spotifyArtists = nil; spotifyTrackCount = 1; expectedTrack = nil;
    clearCatalog(); // behind every answer write still queued, so the store directory can be removed
}

static NSData *makeLogo(BOOL red) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1; format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1024, 1024) format:format]
        PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
            [(red ? UIColor.redColor : UIColor.blueColor) setFill];
            UIRectFill(CGRectMake(0, 0, 1024, 1024));
        }];
}
static BOOL isBlue(UIImage *image) {
    CHECK(image.CGImage);
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(context); CGColorSpaceRelease(space);
    return pixel[2] > 240 && pixel[0] < 10;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        __block BOOL visible = YES;
        __attribute__((objc_precise_lifetime)) SGMotionFollower *follower = [[SGMotionFollower alloc] initWithBegin:^BOOL(NSString *uri, SPTPlayerState *value) {
            return visible;
        } found:^(NSString *uri, NSURL *file) {}];
        observer = follower;
        requested = [NSMutableArray array];
        tickets = [NSMutableDictionary dictionary];
        state = [SPTPlayerState new];
        state.track = [SPTPlayerTrack new];
        state.track.URI = @"spotify:track:one";
        state.track.metadata = @{};
        publish(state);
        state.track.metadata = @{@"canvas.url": @"https://fixture.invalid/late.mp4"};
        CHECK([observer respondsToSelector:@selector(playerStateDidReport:)]);
        publish(state);
        CHECK([walkCanvas.absoluteString isEqual:@"https://fixture.invalid/late.mp4"]);
        [requested removeAllObjects];
        SPTPlayerTrack *a = [SPTPlayerTrack new]; a.URI = @"spotify:track:a";
        a.trackTitle = @"OMG!"; a.artistName = @"Tiësto";
        a.metadata = @{@"album_title": @"F1 The Album", @"album_uri": @"spotify:album:0000000000000000000001", @"artist_name": @"Tiësto", @"artist_name:1": @"Sexyy Red"};
        SPTPlayerTrack *b = [SPTPlayerTrack new]; b.URI = @"spotify:track:b";
        state.future = @[a]; publish(state);
        CHECK(([walkEvidence isEqual:@[@"Tiësto, Sexyy Red", @"F1 The Album", @"OMG!", @"spotify:album:0000000000000000000001"]]));
        CHECK(([requested isEqual:@[@"spotify:track:a"]]));
        SGMotionTicket *old = tickets[a.URI];
        state.future = @[b]; publish(state);
        CHECK(old.cancelled);
        CHECK(([requested isEqual:@[@"spotify:track:a", @"spotify:track:b"]]));
        publish(state);
        CHECK(requested.count == 2);
        state.future = @[]; publish(state);
        CHECK(tickets[b.URI].cancelled);
        state.future = (id)@[@"invalid"]; publish(state);
        CHECK(requested.count == 2);
        state.future = @[b]; advanceAllowed = NO; publish(state);
        CHECK(requested.count == 2);
        // Paused, nothing is fetched ahead; playing again fetches the next track's clip.
        advanceAllowed = YES; state.isPaused = YES; publish(state);
        CHECK(requested.count == 2);
        state.isPaused = NO; publish(state);
        CHECK(requested.count == 3 && [requested.lastObject isEqual:b.URI]);
        old = tickets[b.URI];
        state.track = b; publish(state);
        CHECK(old.cancelled);
        CHECK(requested.count == 4); // only B's own fetch, not another B ahead
        advanceAllowed = NO;
        state.track = a; state.future = @[b]; publish(state);
        CHECK(requested.count == 5 && [requested.lastObject isEqual:a.URI]);
        advanceAllowed = YES;
        [follower restart];
        SGMotionTicket *current = tickets[a.URI], *ahead = tickets[b.URI];
        NSUInteger beforeSuspending = requested.count;
        visible = NO;
        [follower restart];
        CHECK(current.cancelled && ahead.cancelled);
        CHECK(requested.count == beforeSuspending);
        visible = YES;
        [follower restart];
        CHECK(requested.count == beforeSuspending + 2);
        b.metadata = @{@"album_uri":@"spotify:album:0000000000000000000002"};
        current = tickets[a.URI]; ahead = tickets[b.URI];
        for (NSString *kind in @[SGAlbumCoverChangeKeys, SGAlbumCoverChangeStill]) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:a.metadata[@"album_uri"]
                userInfo:@{SGAlbumCoverChangeKindKey:kind}];
            CHECK(!current.cancelled && !ahead.cancelled);
        }
        [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:b.metadata[@"album_uri"]];
        CHECK(!current.cancelled && ahead.cancelled && !tickets[b.URI].cancelled);
        pendingChoiceTrack = a.URI;
        [follower restart];
        SGMotionTicket *pending = tickets[a.URI];
        NSMutableDictionary *late = a.metadata.mutableCopy;
        late[@"canvas.url"] = @"https://fixture.invalid/late-choice.mp4";
        a.metadata = late;
        publish(state);
        CHECK(!pending.cancelled);

        NSURL *root = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
            URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        CHECK([NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil]);
        store = argc == 3 ? [NSURL fileURLWithPath:@(argv[2])] : [root URLByAppendingPathComponent:@"answers.plist"];
        if (argc != 3) CHECK(([@{@"album\n4\nartist\nexpired": @{@"url": @"https://fixture.invalid/expired.mp4",
            @"at": [NSDate dateWithTimeIntervalSinceNow:-8 * 24 * 3600]},
            @"album\n1\nartist\noriginal": @{@"url": @"https://fixture.invalid/wrong-edition.mp4", @"at": NSDate.date},
            @"album\nsong4\npink floyd\nlegacy still\none": @{@"url": @"", @"identified": @NO, @"at": NSDate.date},
            @"album\nsong4\npink floyd\nlegacy clip\none": @{@"url": @"https://fixture.invalid/legacy-clip.mp4", @"at": NSDate.date},
            @"album\nsong7\npink floyd\nupgrade\none": @{@"url": @"https://fixture.invalid/song-seven.mp4", @"at": NSDate.date},
            @"album\nidentifiers2\nspotify:album:0000000000000000000020": @{@"url": @"https://fixture.invalid/ambiguous.mp4", @"at": NSDate.date},
            @"album\n4\nartist\nsaved": @{@"url": @"https://fixture.invalid/saved.mp4", @"at": NSDate.date}}
            writeToURL:store atomically:YES]));
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *tokenKey = @"spotifyglass.motion.token";
        id prior = [defaults objectForKey:tokenKey];
        NSData *claims = [NSJSONSerialization dataWithJSONObject:@{@"exp": @4102444800} options:0 error:nil];
        [defaults setObject:[NSString stringWithFormat:@"e30.%@.test", [claims base64EncodedStringWithOptions:0]] forKey:tokenKey];
        CHECK([NSURLProtocol registerClass:CatalogProtocol.class]);
        if (argc == 3) {
            BOOL first = [@(argv[1]) isEqual:@"seed"];
            NSString *name = @"The Dark Side Of The Moon (50th Anniversary) [2023 Remaster]";
            if (!first) {
                // Another edition was found by title after this release's clip was downloaded.
                NSMutableDictionary *answers = [[NSDictionary dictionaryWithContentsOfURL:store] mutableCopy];
                answers[[@"album\n6\npink floyd\n" stringByAppendingString:name.lowercaseString]] =
                    @{@"url":@"https://fixture.invalid/another-edition.mp4", @"at":NSDate.date};
                CHECK([answers writeToURL:store atomically:YES]);
            }
            coverSearches = [NSMutableArray array];
            coverResults = first ? @[release(@"Ordinary", @"Solo", NO, @[@{@"attributes": @{@"name": @"One", @"artistName": @"Solo"}}])] : @[];
            CHECK(songCover(@"Solo", @"Ordinary", first ? @"One" : @"Two"));
            if (first) {
                CHECK(coverSearches.count == 1);
                waitFor(^BOOL { return [NSDictionary dictionaryWithContentsOfURL:store].count > 0; });
            }
            else CHECK(!coverSearches.count && !masterHits && !mediaHits);
            NSString *uri = @"spotify:album:0000000000000000000001";
            barcodeReply = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"fixtures/196589805232.json"] options:0 error:nil];
            coverResults = barcodeReply[@"data"];
            spotifyUPC = @"5054197493980";
            expectedTrack = first ? @"spotify:track:0000000000000000000002" : nil;
            songsReply = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"fixtures/GBN9Y2200015.json"] options:0 error:nil];
            CHECK([coverWithURI(name, @"Speak to Me - 2023 Remaster", uri).path isEqual:@"/1665303755/clip.mp4"]);
            if (first) {
                CHECK(metadataGets == 1 && barcodeGets == 1 && recordingReads == 1);
                waitFor(^BOOL {
                    for (NSDictionary *entry in [NSDictionary dictionaryWithContentsOfURL:store].allValues)
                        if ([entry[@"url"] hasSuffix:@"/1665303755/clip.mp4"]) return YES;
                    return NO;
                });
            } else {
                __block BOOL opened = NO;
                SGMotionPageIdentifierCover(uri, @"Pink Floyd", name, 720, ^(NSURL *file, SGMotionIdentifierOutcome outcome) {
                    CHECK(outcome == SGMotionIdentifierClip && [file.path isEqual:@"/1665303755/clip.mp4"]);
                    opened = YES;
                });
                waitFor(^BOOL { return opened; });
                CHECK(!metadataGets && !barcodeGets && !coverSearches.count && !masterHits && !mediaHits);
            }
            if (prior) [defaults setObject:prior forKey:tokenKey]; else [defaults removeObjectForKey:tokenKey];
            CHECK([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
            return 0;
        }
        checkSoundtrack();
        checkBarcode();
        CHECK([album(@"Saved").absoluteString isEqual:@"https://fixture.invalid/saved.mp4"]);
        for (NSUInteger i = 0; i < 201; i++) {
            NSString *name = [NSString stringWithFormat:@"Album %lu", (unsigned long)i];
            CHECK(album(name) != nil);
        }
        waitFor(^BOOL {
            return [NSDictionary dictionaryWithContentsOfURL:store][@"album\n6\nartist\nalbum 200"] != nil;
        });
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:store];
        CHECK(saved.count == 200 && !saved[@"album\n4\nartist\nexpired"] && !saved[@"album\n6\nartist\nalbum 0"]);
        edition = @"second";
        CHECK([album(@"Album 200").absoluteString isEqual:@"https://fixture.invalid/first/Album-200/clip.mp4"]);
        CHECK([album(@"Album 0").absoluteString isEqual:@"https://fixture.invalid/second/Album-0/clip.mp4"]);

        editorialVideos = @{
            @"motionTallVideo3x4": @{@"video": @"https://fixture.invalid/tall/master.m3u8"},
            @"motionDetailTall": @{@"video": @"https://fixture.invalid/detail-tall/master.m3u8"},
            @"motionSquareVideo1x1": @{@"video": @"https://fixture.invalid/square/master.m3u8"},
            @"motionDetailSquare": @{@"video": @"https://fixture.invalid/detail-square/master.m3u8"},
        };
        CHECK([album(@"All formats").absoluteString isEqual:@"https://fixture.invalid/tall/clip.mp4"]);
        editorialVideos = @{
            @"motionDetailTall": @{@"video": @"https://fixture.invalid/detail-tall/master.m3u8"},
            @"motionSquareVideo1x1": @{@"video": @"https://fixture.invalid/square/master.m3u8"},
            @"motionDetailSquare": @{@"video": @"https://fixture.invalid/detail-square/master.m3u8"},
        };
        CHECK([album(@"Detail tall").absoluteString isEqual:@"https://fixture.invalid/detail-tall/clip.mp4"]);
        editorialVideos = @{
            @"motionSquareVideo1x1": @{@"video": @"https://fixture.invalid/square/master.m3u8"},
            @"motionDetailSquare": @{@"video": @"https://fixture.invalid/detail-square/master.m3u8"},
        };
        CHECK([album(@"Square fallback").absoluteString isEqual:@"https://fixture.invalid/square/clip.mp4"]);
        editorialVideos = @{
            @"motionDetailSquare": @{@"video": @"https://fixture.invalid/detail-square/master.m3u8"},
        };
        CHECK([album(@"Detail square fallback").absoluteString isEqual:@"https://fixture.invalid/detail-square/clip.mp4"]);
        editorialVideos = nil;

        redLogo = makeLogo(YES); blueLogo = makeLogo(NO);
        for (NSUInteger i = 0; i < 5; i++)
            CHECK(!isBlue(logo([NSString stringWithFormat:@"Singer %lu", (unsigned long)i])));
        blue = YES;
        CHECK(!isBlue(logo(@"Singer 4")));
        CHECK(isBlue(logo(@"Singer 0"))); // five 4 MiB rasters cannot all remain inside 16 MiB
        waitFor(^BOOL {
            return [[NSDictionary dictionaryWithContentsOfURL:store][@"album\n6\nartist\nalbum 0"][@"url"]
                isEqual:@"https://fixture.invalid/second/Album-0/clip.mp4"];
        });
        checkIssue82(); // clears the catalog, so it follows every check of the stored answers
        clearCatalog();
        appleOn = NO;
        NSDictionary *other = appleEdition(@"123", @"Choice", @"Artist", @10, @"first", nil);
        NSDictionary *deluxe = appleEdition(@"456", @"Choice (Deluxe)", @"Artist", @12, @"selected", nil);
        coverResults = @[other, deluxe, appleEdition(@"789", @"Choice", @"Other Artist", @9, @"namesake", nil),
            appleEdition(@"101", @"Choice", @"Artist", @10, nil, nil), appleEdition(@"102", @"Different", @"Artist", @12, @"wrong", nil)];
        __block NSArray *rows = nil;
        SGAlbumCoverEditions(@"Artist", @"Choice", ^(NSArray *value) { rows = value; });
        waitFor(^BOOL { return rows != nil; });
        CHECK(([[rows valueForKey:@"id"] isEqual:@[@"123", @"456"]]));
        NSString *chosenAlbum = @"spotify:album:0000000000000000000123";
        NSURL *picture = [root URLByAppendingPathComponent:@"still.png"];
        editionAsset = [root URLByAppendingPathComponent:@"fixture.mp4"];
        downloadedEdition = [root URLByAppendingPathComponent:@"download.mp4"];
        CHECK([makeLogo(YES) writeToURL:picture atomically:NO]);
        CHECK(SGCoverEncode(picture, UTTypePNG, editionAsset, 64, [NSProgress progressWithTotalUnitCount:100], nil));
        exactRecords = @[other, deluxe];
        __block BOOL picked = NO;
        [[SGAlbumCoverEdit beginForAlbum:chosenAlbum] selectEdition:rows[1] done:^(NSError *error) { CHECK(!error); picked = YES; }];
        waitFor(^BOOL { return picked; });
        CHECK([editionRequest isEqual:@"/selected/clip.mp4"]);
        CHECK([SGMotionCachedAlbumAddress(chosenAlbum, rows[1], 720).path isEqual:@"/selected/clip.mp4"]);
        expiredMediaPath = @"/selected/clip.mp4";
        SGMotionStoreClear(^(BOOL complete) { CHECK(complete); });
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:downloadedEdition.path]);
        exactRecords = @[other, appleEdition(@"456", @"Choice (Deluxe)", @"Artist", @12, @"refetched", nil)];
        __block NSURL *selected = nil;
        CHECK(SGAlbumCoverResolve(chosenAlbum, 720, ^(NSURL *file) { selected = file; }));
        waitFor(^BOOL { return selected != nil; });
        CHECK([editionRequest isEqual:@"/refetched/clip.mp4"] && SGCoverPlayable(selected));
        clearCatalog();
        [NSURLProtocol unregisterClass:CatalogProtocol.class];
        if (prior) [defaults setObject:prior forKey:tokenKey]; else [defaults removeObjectForKey:tokenKey];
        CHECK([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
        puts("motion state: late Canvas, bounded catalog/album store and logo pixel budget passed");
        return 0;
    }
}
