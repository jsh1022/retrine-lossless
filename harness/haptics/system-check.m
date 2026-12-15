#import <MediaAccessibility/MediaAccessibility.h>
#import "../harness-fail.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

static BOOL background, listed = YES, active = YES, sysEnabled = YES;
static int reads, extras, status, covers;
static NSDictionary *lastExtras;
static BOOL lastCovered;
static NSString *lastStatus;
static void (^report)(NSString *, BOOL);
static int metadataRequests, metadataCancels, catalogRequests, availabilityRequests;
static SGSpotifyMetadataReply pendingMetadataReply;
static void (^pendingCatalogReply)(NSArray *songs);
static void (^pendingAvailabilityReply)(BOOL available);
static BOOL allowMetadata, allowCatalog, allowAvailability;

@interface HarnessTrack : NSObject
@property (nonatomic, copy) NSString *URI;
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@implementation HarnessTrack
@end

@interface HarnessState : NSObject
@property (nonatomic, strong) HarnessTrack *track;
@property (nonatomic) double duration;
@end
@implementation HarnessState
@end

static HarnessState *playerState;

@interface HarnessManager : NSObject
+ (instancetype)sharedManager;
@property(readonly) BOOL isActive;
@property(readonly) BOOL musicHapticsEnabled;
- (id)addStatusObserver:(void (^)(NSString *,BOOL))observer;
- (void)checkHapticTrackAvailabilityForMediaMatchingCode:(NSString *)s completionHandler:(void (^)(BOOL))done;
@end
@implementation HarnessManager
+ (instancetype)sharedManager { static HarnessManager *m; if (!m) m=[HarnessManager new]; return m; }
- (BOOL)isActive { reads++; return active; }
- (BOOL)musicHapticsEnabled { reads++; return sysEnabled; }
- (id)addStatusObserver:(void (^)(NSString *,BOOL))observer { report = observer; return [NSObject new]; }
- (void)checkHapticTrackAvailabilityForMediaMatchingCode:(NSString *)s completionHandler:(void (^)(BOOL))done {
    if (!allowAvailability) HARNESS_FAIL(@"unexpected recording lookup");
    availabilityRequests++;
    pendingAvailabilityReply = [done copy];
}
@end
#define MAMusicHapticsManager HarnessManager
#define MAMusicHapticsManagerActiveStatusDidChangeNotification @"test.active"
#include "SystemMusicHaptics.m"
static id<SGPlayerStateObserver> playerObserver;
static NSString *uri;
NSNotificationName const SGMusicHapticsSwitchesChangedNotification = @"test.switch";
void SGMigrateMusicHaptics(void) {}
BOOL SGMusicHapticsInBackground(void) { return background; }
BOOL SGMusicHapticsListedByInstall(void) { return listed; }
void SGMusicHapticsSetSystemCovers(BOOL covered) { covers++; lastCovered = covered; }
void SGSetMusicHapticsStatus(NSString *s) { status++; lastStatus = s; }
void SGSetSystemMusicHapticsOn(BOOL on) {}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { playerObserver = observer; }
NSString *SGURIString(id track) { return [track isKindOfClass:NSString.class] ? track : uri; }
SPTPlayerState *SGPlayerState(void) { return (id)playerState; }
void SGNowPlayingSetExtras(NSString *owner, NSDictionary *values, NSString *title) { extras++; lastExtras = values; }
void SGMotionSongsWithISRC(NSString *isrc, void (^done)(NSArray *songs)) {
    if (!allowCatalog) HARNESS_FAIL(@"unexpected catalog lookup");
    catalogRequests++;
    pendingCatalogReply = [done copy];
}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allowed, SGSpotifyMetadataReply done) {
    if (!allowMetadata) HARNESS_FAIL(@"unexpected metadata lookup");
    metadataRequests++;
    pendingMetadataReply = [done copy];
    return ^{ metadataCancels++; };
}

static NSData *isrcReply(NSString *trackURI, NSString *isrc) {
    NSData *ext = SGPBSerialize(@[SGPBString(1, @"isrc"), SGPBString(2, isrc)]);
    NSData *track = SGPBSerialize(@[SGPBBytes(10, ext)]);
    NSData *any = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"), SGPBBytes(2, track)]);
    NSData *dataHeader = SGPBSerialize(@[SGPBVarint(1, 200)]);
    NSData *entity = SGPBSerialize(@[SGPBBytes(1, dataHeader), SGPBString(2, trackURI), SGPBBytes(3, any)]);
    NSData *arrayHeader = SGPBSerialize(@[SGPBVarint(1, 200)]);
    NSData *array = SGPBSerialize(@[SGPBBytes(1, arrayHeader), SGPBVarint(2, 10), SGPBBytes(3, entity)]);
    return SGPBSerialize(@[SGPBBytes(2, array)]);
}

static HarnessState *makeTrackState(NSString *trackURI) {
    HarnessTrack *track = [HarnessTrack new];
    track.URI = trackURI;
    track.trackTitle = @"Song";
    track.metadata = @{@"duration": @180000};
    HarnessState *s = [HarnessState new];
    s.track = track;
    s.duration = 180;
    return s;
}

static void drain(void) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.05];
    while ([until timeIntervalSinceNow] > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
}

static void flip(BOOL on) {
    background = on;
    [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHapticsSwitchesChangedNotification object:nil];
}
int main(void) { @autoreleasepool {
    drain();
    if (reads || playerObserver) HARNESS_FAIL(@"system haptics active at off launch");
    flip(YES);
    if (!reads || !report || !playerObserver) HARNESS_FAIL(@"live enable did not observe playback and system status");
    // This status delivery is already headed to main when the switch goes off.
    report(@"old", YES);
    flip(NO);
    reads = extras = status = covers = 0;
    report(@"new", YES);
    uri = @"spotify:episode:new";
    [playerObserver playerStateDidChange:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drain();
    if (reads || extras || status || covers)
        HARNESS_FAIL(@"disabled callbacks: %d manager reads, %d extras, %d status, %d covers", reads, extras, status, covers);
    flip(YES);
    if (!reads || !extras || !status || !covers) HARNESS_FAIL(@"re-enable did not follow the current track");

    // Paused in Control Center: skip lookups, release fallback, then resume on the same track.
    allowMetadata = YES;
    allowCatalog = YES;
    allowAvailability = YES;
    active = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:MAMusicHapticsManagerActiveStatusDidChangeNotification object:nil];
    drain();
    NSString *trackA = @"spotify:track:1111111111111111111111";
    playerState = makeTrackState(trackA);
    uri = trackA;
    [playerObserver playerStateDidChange:(id)playerState];
    drain();
    if (metadataRequests != 0 || lastExtras != nil || lastCovered)
        HARNESS_FAIL(@"paused Control Center should not lookup, publish, or cover (req=%d extras=%@ covered=%d)",
                     metadataRequests, lastExtras, lastCovered);

    // Active-only Control Center resume re-evaluates the same track.
    active = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:MAMusicHapticsManagerActiveStatusDidChangeNotification object:nil];
    drain();
    if (metadataRequests != 1 || !pendingMetadataReply)
        HARNESS_FAIL(@"Control Center resume did not re-evaluate same track (req=%d)", metadataRequests);
    SGSpotifyMetadataReply replyA = pendingMetadataReply;
    pendingMetadataReply = nil;
    replyA(isrcReply(trackA, @"USRC17607839"), 200, nil);
    drain();
    if (catalogRequests != 1 || !pendingCatalogReply)
        HARNESS_FAIL(@"ISRC reply did not query Apple catalog (cat=%d)", catalogRequests);
    void (^catA)(NSArray *) = pendingCatalogReply;
    pendingCatalogReply = nil;
    catA(@[@{@"id": @"987654321", @"attributes": @{@"isrc": @"USRC17607839", @"durationInMillis": @180000, @"hasHaptics": @YES}}]);
    if (pendingAvailabilityReply) {
        void (^availA)(BOOL) = pendingAvailabilityReply;
        pendingAvailabilityReply = nil;
        availA(YES);
    }
    drain();
    if (!lastExtras || !lastCovered)
        HARNESS_FAIL(@"eligible track did not publish identifier and hold system coverage (extras=%@ covered=%d)",
                     lastExtras, lastCovered);

    // Pausing in Control Center while a lookup is in flight cancels retries, clears stale extras, releases fallback,
    // and invalidates a late callback from before the pause.
    NSString *trackB = @"spotify:track:2222222222222222222222";
    playerState = makeTrackState(trackB);
    uri = trackB;
    [playerObserver playerStateDidChange:(id)playerState];
    drain();
    if (metadataRequests != 2 || !pendingMetadataReply)
        HARNESS_FAIL(@"eligible track B did not start lookup (req=%d)", metadataRequests);
    SGSpotifyMetadataReply staleReplyB = pendingMetadataReply;
    pendingMetadataReply = nil;
    int cancelsBefore = metadataCancels;
    active = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:MAMusicHapticsManagerActiveStatusDidChangeNotification object:nil];
    drain();
    if (metadataCancels != cancelsBefore + 1 || lastExtras != nil || lastCovered)
        HARNESS_FAIL(@"Control Center pause did not cancel lookup, clear extras, and release fallback (cancels=%d extras=%@ covered=%d)",
                     metadataCancels, lastExtras, lastCovered);
    staleReplyB(isrcReply(trackB, @"USRC17607840"), 200, nil);
    drain();
    if (catalogRequests != 1 || lastExtras != nil || lastCovered)
        HARNESS_FAIL(@"late reply after Control Center pause was not invalidated (cat=%d extras=%@ covered=%d)",
                     catalogRequests, lastExtras, lastCovered);

    // Unlisted install skips lookups and releases fallback, then becoming listed re-evaluates the same track.
    active = YES;
    listed = NO;
    NSString *trackC = @"spotify:track:3333333333333333333333";
    playerState = makeTrackState(trackC);
    uri = trackC;
    [NSNotificationCenter.defaultCenter postNotificationName:MAMusicHapticsManagerActiveStatusDidChangeNotification object:nil];
    drain();
    if (metadataRequests != 2 || lastExtras != nil || lastCovered)
        HARNESS_FAIL(@"unlisted install started lookup or covered fallback (req=%d extras=%@ covered=%d)",
                     metadataRequests, lastExtras, lastCovered);
    listed = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drain();
    if (metadataRequests != 3 || !pendingMetadataReply)
        HARNESS_FAIL(@"becoming listed did not re-evaluate same track (req=%d)", metadataRequests);
    SGSpotifyMetadataReply replyC = pendingMetadataReply;
    pendingMetadataReply = nil;
    replyC(isrcReply(trackC, @"USRC17607841"), 200, nil);
    drain();
    void (^staleCatC)(NSArray *) = pendingCatalogReply;
    pendingCatalogReply = nil;
    if (catalogRequests != 2 || !staleCatC)
        HARNESS_FAIL(@"listed track C did not reach catalog (cat=%d)", catalogRequests);
    // Unlisted transition invalidates an in-flight catalog reply.
    listed = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drain();
    staleCatC(@[@{@"id": @"111222333", @"attributes": @{@"isrc": @"USRC17607841", @"durationInMillis": @180000, @"hasHaptics": @YES}}]);
    drain();
    if (lastExtras != nil || lastCovered)
        HARNESS_FAIL(@"late catalog reply after becoming unlisted published stale identifier (extras=%@ covered=%d)",
                     lastExtras, lastCovered);

    // Shared ISRC service remains available to motion artwork even when haptics is disabled/unlisted/paused.
    flip(NO);
    active = NO;
    listed = NO;
    NSString *trackD = @"spotify:track:4444444444444444444444";
    __block NSString *sharedISRC = nil;
    SGSpotifyISRC(trackD, 1, ^(NSString *isrc) { sharedISRC = isrc; });
    if (metadataRequests != 4 || !pendingMetadataReply)
        HARNESS_FAIL(@"shared ISRC service blocked when haptics is off/paused/unlisted (req=%d)", metadataRequests);
    SGSpotifyMetadataReply replyD = pendingMetadataReply;
    pendingMetadataReply = nil;
    replyD(isrcReply(trackD, @"USRC17607842"), 200, nil);
    drain();
    if (![sharedISRC isEqualToString:@"USRC17607842"])
        HARNESS_FAIL(@"shared ISRC service did not deliver ISRC (got=%@)", sharedISRC);

    puts("PASS off launch, zero callback work after disable, paused/unlisted gating, Control Center resume, late reply invalidation, shared ISRC");
    return 0;
} }
