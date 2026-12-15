#import "SponsorBlockPlayback.m"
#import "../harness-fail.h"

static NSUInteger timingReads, playerReads;
static double seconds, clockTime;
@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
- (double)position { timingReads++; return seconds; }
- (double)duration { timingReads++; return 90; }
- (double)playbackSpeed { timingReads++; return 1; }
- (NSDate *)timestamp { timingReads++; return [NSDate dateWithTimeIntervalSinceReferenceDate:clockTime]; }
- (BOOL)isPlaying { timingReads++; return YES; }
@end
@interface PlaybackPlayer : NSObject
- (void)seekTo:(double)target;
@end
@implementation PlaybackPlayer
- (void)seekTo:(double)target { seconds = target; }
@end
@interface LockedApplication : NSObject
@end
@implementation LockedApplication
- (UIApplicationState)applicationState { return UIApplicationStateBackground; }
@end
static PlaybackPlayer *player;
static SPTPlayerState *state;
id SGPlayer(void) { playerReads++; return player; }
SPTPlayerState *SGPlayerState(void) { return state; }
NSString *SGURIString(id uri) { return uri; }
BOOL SGHidden(NSString *key) { return NO; }
BOOL SGFlag(NSString *key, BOOL fallback) { return NO; }
BOOL SGEnabled(NSString *key) { return NO; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGPlayFeedback(SGFeedback feedback) {}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
void SGSponsorBlockFetchSegments(NSString *episode, NSSet *selected, SGSponsorBlockReply reply) { HARNESS_FAIL(@"unexpected network"); }

static void report(NSString *uri) {
    [state.track setValue:uri forKey:@"URI"];
    clockTime++;
    [sg_observer playerStateDidReport:state];
}

int main(int argc, char **argv) { @autoreleasepool {
    NSData *data = [NSData dataWithContentsOfFile:@(argv[1])];
    NSString *episode = @"spotify:episode:0123456789ABCDEFGHIJKL", *music = @"spotify:track:music";
    NSArray *segments = SGSponsorBlockParse(data, 200, @"0123456789ABCDEFGHIJKL");
    __block dispatch_block_t undo, wake;
    __block SGSponsorBlockReply fetch;
    NSMutableArray *seeks = [NSMutableArray array];
    player = [PlaybackPlayer new];
    sg_presenter = (id)player;
    sg_observer = [SGSponsorBlockObserver new];
    state = [SPTPlayerState new];
    [state setValue:[SPTPlayerTrack new] forKey:@"track"];
    sg_session = [[SGSponsorBlockSession alloc] initWithBehaviors:@{@"sponsor":@(SGBlockAuto), @"intro":@(SGBlockAuto)}
        minimum:1 respectManual:NO fetch:^(NSString *key, NSSet *selected, SGSponsorBlockReply reply) { fetch = reply; }
        seek:^(double target) { [seeks addObject:@(target)]; [player seekTo:target]; }
        record:^dispatch_block_t(double saved) { return ^{}; }
        notice:^(BOOL ask, dispatch_block_t action) { undo = action; }];
    sg_session.now = ^{ return clockTime; };
    sg_session.readLive = ^BOOL(NSString *key, SGSponsorBlockReading *sample) { return readLive(key, sample); };
    sg_session.schedule = ^dispatch_block_t(double delay, dispatch_block_t fire) { wake = fire; return ^{ wake = nil; }; };

    Method shared = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    LockedApplication *locked = [LockedApplication new];
    IMP replacement = imp_implementationWithBlock(^id(id cls) { return locked; });
    IMP original = method_setImplementation(shared, replacement);
    report(music);
    HARNESS_CHECK(!timingReads && !playerReads);
    seconds = 10;
    report(episode);
    HARNESS_CHECK(fetch && SGSponsorBlockEpisodeDuration() == 90);
    SGSponsorBlockReply stale = fetch;
    fetch = nil;
    report(nil);
    stale(segments);
    HARNESS_CHECK(!SGSponsorBlockEpisodeDuration() && !SGSponsorBlockVisibleSegments().count && !seeks.count);
    report(episode);
    HARNESS_CHECK(fetch);
    fetch(segments);
    HARNESS_CHECK([seeks isEqual:@[@20.05]] && undo && wake && SGSponsorBlockVisibleSegments().count);
    dispatch_block_t oldWake = wake;
    timingReads = playerReads = 0;
    report(music);
    HARNESS_CHECK(!wake && !SGSponsorBlockVisibleSegments().count && !SGSponsorBlockEpisodeDuration());
    oldWake();
    undo();
    HARNESS_CHECK(!timingReads && !playerReads && seeks.count == 1);
    seconds = 25;
    report(episode);
    HARNESS_CHECK(wake);
    clockTime += 5;
    seconds = 30;
    wake();
    HARNESS_CHECK(([seeks isEqual:@[@20.05, @40.05]]));
    method_setImplementation(shared, original);
    imp_removeBlock(replacement);
    puts("PASS: playback observer leaves music untouched, retires episode actions and resumes skipping without activation");
    return 0;
} }
