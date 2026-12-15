#import "../harness-fail.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerSettings.h"
#import "Redesigned/Kit/SGRGlyph.h"
#import <objc/runtime.h>

static NSMutableArray<dispatch_block_t> *deadlines;
static dispatch_time_t deadlineAt(dispatch_time_t when, int64_t delta) {
    return deadlines ? when + delta : dispatch_time(when, delta);
}
static void schedule(dispatch_time_t time, dispatch_queue_t queue, dispatch_block_t action) {
    if (deadlines) {
        HARNESS_CHECK(time == 5 * NSEC_PER_SEC);
        [deadlines addObject:action];
    }
    else dispatch_after(time, queue, action);
}
#define dispatch_time deadlineAt
#define dispatch_after schedule
#import "KeepPaused.inc"
#undef dispatch_after
#undef dispatch_time

void SGRHarnessSourceReport(id player, id state, BOOL platform);
void SGRPlayerPlayGlyphIn(UIView *);
static atomic_bool muted;
static _Thread_local BOOL expectedMuteAtIngress, interceptRead;
static atomic_uint forwardedSkips;
static unsigned pauses, seeks;
static __weak id pausedBy;
static dispatch_block_t duringPause, duringRead;
void SGPlayerSetHoldMuted(BOOL value) { muted = value; }

@interface SPTEsperantoPlayer : NSObject
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params;
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params;
@end

static BOOL scenarioEnabled(void) {
    const char *name = getenv("HARNESS_SCENARIO");
    return name && strcmp(name, "keep-paused") == 0;
}

static SPTPlayerState *live;
@implementation SPTEsperantoPlayer (KeepPausedCommands)
+ (void)load {
    if (!scenarioEnabled()) return;
    // Instrument Spotify's end of the dispatch, before the Logos constructors install their hooks.
    IMP forward = imp_implementationWithBlock(^id(id player, id options, id track, id params) {
        HARNESS_CHECK(muted == expectedMuteAtIngress);
        ++forwardedSkips;
        return player;
    });
    method_setImplementation(class_getInstanceMethod(self, @selector(skipToNextTrackWithOptions:track:loggingParams:)), forward);
    method_setImplementation(class_getInstanceMethod(self, @selector(skipToPreviousTrackWithOptions:track:loggingParams:)), forward);
}
- (id)state {
    SPTPlayerState *captured = live;
    if (interceptRead) {
        interceptRead = NO;
        duringRead();
    }
    return captured;
}
- (id)pause:(id)options { ++pauses; pausedBy = self; if (duringPause) duringPause(); return self; }
- (void)seekTo:(double)seconds { HARNESS_CHECK(muted && seconds == 0); [live setValue:@(seconds) forKey:@"position"]; ++seeks; }
- (id)resume:(id)options { HARNESS_CHECK(muted == expectedMuteAtIngress); return self; }
- (id)playContext:(id)context options:(id)options { HARNESS_CHECK(muted == expectedMuteAtIngress); return self; }
@end

@interface SGEntryReport : SPTPlayerState
@property(nonatomic, copy) NSString *playbackId;
@end
@implementation SGEntryReport
@end

static SPTPlayerTrack *entry(NSString *uid) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:@"spotify:track:duplicate" forKey:@"URI"];
    [track setValue:uid forKey:@"UID"];
    return track;
}

static SPTPlayerState *snapshot(NSString *uid, NSString *next, BOOL paused, BOOL loading) {
    SGEntryReport *state = [SGEntryReport new];
    state.playbackId = [@"playback:" stringByAppendingString:uid];
    [state setValue:entry(uid) forKey:@"track"];
    [state setValue:next ? @[entry(next)] : @[] forKey:@"future"];
    [state setValue:@(paused) forKey:@"isPaused"];
    [state setValue:@(!paused) forKey:@"isPlaying"];
    [state setValue:@(loading) forKey:@"isLoading"];
    return state;
}

static void report(SPTEsperantoPlayer *source, SPTPlayerState *state) {
    SGRHarnessSourceReport(source, state, YES);
}

static void next(SPTEsperantoPlayer *player) {
    BOOL outerExpectation = expectedMuteAtIngress;
    expectedMuteAtIngress = YES;
    HARNESS_CHECK([player skipToNextTrackWithOptions:nil track:nil loggingParams:nil] == player);
    expectedMuteAtIngress = outerExpectation;
}

static void previous(SPTEsperantoPlayer *player) {
    expectedMuteAtIngress = YES;
    HARNESS_CHECK([player skipToPreviousTrackWithOptions:nil track:nil loggingParams:nil] == player);
    expectedMuteAtIngress = NO;
}

static void awaitSignal(dispatch_semaphore_t s) {
    HARNESS_CHECK(dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
}

static dispatch_block_t stallRead(dispatch_block_t skip) {
    dispatch_semaphore_t captured = dispatch_semaphore_create(0), proceed = dispatch_semaphore_create(0);
    dispatch_semaphore_t returned = dispatch_semaphore_create(0);
    duringRead = ^{
        dispatch_semaphore_signal(captured);
        awaitSignal(proceed);
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        interceptRead = YES;
        skip();
        dispatch_semaphore_signal(returned);
    });
    awaitSignal(captured);
    return ^{
        dispatch_semaphore_signal(proceed);
        awaitSignal(returned);
        duringRead = nil;
    };
}

static void overlapRead(dispatch_block_t skip, dispatch_block_t intervening) {
    dispatch_block_t resumeRead = stallRead(skip);
    intervening();
    resumeRead();
}

static void foreignCommands(SPTEsperantoPlayer *owner) {
    SPTEsperantoPlayer *old = [SPTEsperantoPlayer new];
    live = snapshot(@"P1", @"A", YES, NO);
    next(old);
    live = snapshot(@"P2", @"B", YES, NO);
    next(owner);
    expectedMuteAtIngress = YES;
    [old skipToNextTrackWithOptions:nil track:entry(@"pick") loggingParams:nil];
    [old resume:nil];
    [old playContext:@"new context" options:nil];
    live = snapshot(@"P1", @"A", NO, NO);
    unsigned before = forwardedSkips;
    HARNESS_CHECK([old skipToNextTrackWithOptions:nil track:nil loggingParams:nil] == old);
    HARNESS_CHECK(forwardedSkips == before + 1);
    expectedMuteAtIngress = NO;
    HARNESS_CHECK(muted && SGKeepPausedHolding());
    pauses = seeks = 0;
    live = snapshot(@"B", nil, NO, NO);
    report(owner, live);
    HARNESS_CHECK(pausedBy == owner && pauses == 1 && seeks == 1);
    live = snapshot(@"B", nil, YES, NO);
    report(owner, live);
    HARNESS_CHECK(!muted);
}

static void queuedSkips(SPTEsperantoPlayer *player, BOOL trackless) {
    pauses = seeks = 0;
    [deadlines removeAllObjects];
    live = snapshot(@"A", nil, YES, NO);
    [live setValue:@[entry(@"B"), entry(@"C")] forKey:@"future"];
    unsigned before = forwardedSkips;
    if (trackless) {
        next(player);
        live = [SGEntryReport new];
        next(player);
    } else overlapRead(^{ next(player); }, ^{ next(player); });
    HARNESS_CHECK(forwardedSkips == before + 2 && deadlines.count == 2);
    deadlines[0]();
    live = snapshot(@"B", @"C", NO, NO);
    report(player, live);
    HARNESS_CHECK(muted && !pauses && !seeks);
    live = snapshot(@"C", nil, NO, NO);
    [live setValue:@2 forKey:@"position"];
    report(player, live);
    HARNESS_CHECK(pauses == 1 && seeks == 1 && live.position == 0);
    live = snapshot(@"C", nil, YES, NO);
    report(player, live);
    HARNESS_CHECK(!muted);
}

static void unmatchableSkips(SPTEsperantoPlayer *player) {
    live = snapshot(@"only", nil, YES, NO);
    [player skipToNextTrackWithOptions:nil track:nil loggingParams:nil];
    [player skipToPreviousTrackWithOptions:nil track:nil loggingParams:nil];
    HARNESS_CHECK(!SGKeepPausedHolding());
    live = snapshot(@"A", @"B", YES, NO);
    next(player);
    HARNESS_CHECK([player skipToNextTrackWithOptions:nil track:nil loggingParams:nil] == player);
    HARNESS_CHECK(!muted && !SGKeepPausedHolding());
}

static void expectLanding(SPTEsperantoPlayer *player, NSString *uid, NSString *successor) {
    unsigned beforePause = pauses, beforeSeek = seeks;
    live = snapshot(uid, successor, NO, NO);
    [live setValue:@1.2 forKey:@"position"];
    report(player, live);
    HARNESS_CHECK(pauses == beforePause + 1 && seeks == beforeSeek + 1 && live.position == 0);
    live = snapshot(uid, successor, YES, NO);
    report(player, live);
    HARNESS_CHECK(!muted);
}

static void nextAfterCompletion(SPTEsperantoPlayer *player) {
    live = snapshot(@"A", @"B", YES, NO);
    overlapRead(^{ next(player); }, ^{
        next(player);
        expectLanding(player, @"B", @"C");
    });
    expectLanding(player, @"C", nil);
}

static void nextAcrossThreeProgressions(SPTEsperantoPlayer *player) {
    live = snapshot(@"C", @"D", YES, NO);
    [live setValue:@30 forKey:@"position"];
    previous(player);
    NSArray<dispatch_block_t> *progressions = @[
        ^{
            live = snapshot(@"C", @"D", NO, NO);
            report(player, live);
        },
        ^{
            live = snapshot(@"C", @"D", YES, NO);
            report(player, live);
        },
        ^{
            next(player);
            expectLanding(player, @"D", @"E");
        }
    ];
    __block NSUInteger i = 0;
    duringRead = ^{
        progressions[i++]();
        interceptRead = i < progressions.count;
    };
    interceptRead = YES;
    next(player);
    interceptRead = NO;
    duringRead = nil;
    expectLanding(player, @"E", nil);
}

static SPTPlayerState *rewindSnapshot(BOOL paused, double position) {
    SPTPlayerState *state = snapshot(@"C", nil, paused, NO);
    [state setValue:@[entry(@"B")] forKey:@"reverse"];
    [state setValue:@(position) forKey:@"position"];
    return state;
}

static void previousInsideRewindPause(SPTEsperantoPlayer *player) {
    unsigned beforePause = pauses, beforeSeek = seeks;
    live = rewindSnapshot(YES, 30);
    previous(player);
    duringPause = ^{ previous(player); };
    live = rewindSnapshot(NO, 3.2);
    report(player, live);
    duringPause = nil;
    HARNESS_CHECK(pauses == beforePause + 1 && seeks == beforeSeek && live.position == 3.2 && muted);
    expectLanding(player, @"C", nil);
}

static void previousAcrossRewindSeek(SPTEsperantoPlayer *player) {
    live = rewindSnapshot(YES, 30);
    previous(player);
    __block dispatch_block_t resumeRead;
    duringPause = ^{
        resumeRead = stallRead(^{ previous(player); });
        // seekTo: updates live; the stalled getter must retain its pre-seek snapshot.
        live = rewindSnapshot(NO, 3.2);
    };
    live = rewindSnapshot(NO, 3.2);
    report(player, live);
    duringPause = nil;
    HARNESS_CHECK(resumeRead && live.position == 0 && muted);
    resumeRead();
    expectLanding(player, @"B", nil);
}

static void synchronousAck(SPTEsperantoPlayer *player) {
    seeks = 0;
    live = snapshot(@"A", @"B", YES, NO);
    next(player);
    duringPause = ^{
        live = snapshot(@"B", nil, YES, NO);
        [live setValue:@4 forKey:@"position"];
        report(player, live);
    };
    live = snapshot(@"B", nil, NO, NO);
    report(player, live);
    duringPause = nil;
    HARNESS_CHECK(seeks == 1 && live.isPaused && live.position == 0 && !muted);
}

static void previousAtTwoSeconds(SPTEsperantoPlayer *player) {
    live = snapshot(@"C", nil, YES, NO);
    [live setValue:@2 forKey:@"position"];
    [live setValue:@[entry(@"B")] forKey:@"reverse"];
    previous(player);
    expectLanding(player, @"B", nil);
}

static void delayedRewind(SPTEsperantoPlayer *player, BOOL continuing) {
    pauses = seeks = 0;
    if (continuing) {
        live = snapshot(@"A", @"B", YES, NO);
        next(player);
    }
    live = snapshot(@"B", nil, !continuing, NO);
    [live setValue:@30 forKey:@"position"];
    [live setValue:@[entry(@"A")] forKey:@"reverse"];
    previous(player);
    live = snapshot(@"A", nil, NO, NO);
    report(player, live);
    HARNESS_CHECK(!pauses && !seeks);
    expectLanding(player, @"B", nil);
}

static void twoSkips(SPTEsperantoPlayer *player, BOOL deliverPlaying) {
    [deadlines removeAllObjects];
    pauses = seeks = 0;
    live = snapshot(@"origin", @"A", YES, NO);
    next(player);
    live = snapshot(@"A", @"B", NO, NO);
    if (deliverPlaying) report(player, live);
    next(player);
    report(player, live);
    HARNESS_CHECK(pauses == (unsigned)deliverPlaying);
    live = snapshot(@"B", nil, NO, NO);
    report([SPTEsperantoPlayer new], live);
    HARNESS_CHECK(pauses == (unsigned)deliverPlaying);
    HARNESS_CHECK(deadlines.count == 2);
    deadlines[0]();
    HARNESS_CHECK(muted);
    if (deliverPlaying) {
        report(player, live);
        HARNESS_CHECK(pauses == 2 && seeks == 2);
        report(player, snapshot(@"A", nil, YES, NO));
        HARNESS_CHECK(muted);
    }
    deadlines[1]();
    HARNESS_CHECK(!muted && !SGKeepPausedHolding());
}

static void explicitPlay(SPTEsperantoPlayer *player, void (^play)(void)) {
    pauses = seeks = 0;
    live = snapshot(@"origin", @"A", YES, NO);
    next(player);
    live = snapshot(@"A", @"B", NO, NO);
    duringPause = ^{
        play();
        HARNESS_CHECK(!SGKeepPausedHolding());
        live = snapshot(@"A", @"B", YES, NO);
        next(player);
    };
    report(player, live);
    duringPause = nil;
    HARNESS_CHECK(pauses == 1 && seeks == 0);
    live = snapshot(@"B", nil, NO, NO);
    report(player, live);
    report(player, snapshot(@"A", nil, YES, NO));
    HARNESS_CHECK(muted);
    live = snapshot(@"B", nil, YES, NO);
    report(player, live);
    HARNESS_CHECK(!muted);
}

static void cancelDuringRead(SPTEsperantoPlayer *player, dispatch_block_t cancelIntent) {
    pauses = seeks = 0;
    live = snapshot(@"A", @"B", YES, NO);
    overlapRead(^{
        HARNESS_CHECK([player skipToNextTrackWithOptions:nil track:nil loggingParams:nil] == player);
    }, cancelIntent);
    HARNESS_CHECK(!muted && !SGKeepPausedHolding());
    live = snapshot(@"B", nil, NO, NO);
    report(player, live);
    HARNESS_CHECK(!pauses && !seeks);
}

static void twoPrevious(SPTEsperantoPlayer *player, BOOL rewindReported) {
    pauses = seeks = 0;
    NSArray *history = @[entry(@"A"), entry(@"B")];
    live = snapshot(@"C", nil, YES, NO);
    [live setValue:@30 forKey:@"position"];
    [live setValue:history forKey:@"reverse"];
    overlapRead(^{ previous(player); }, ^{
        previous(player);
        if (rewindReported) {
            live = snapshot(@"C", nil, NO, NO);
            [live setValue:history forKey:@"reverse"];
            report(player, live);
            HARNESS_CHECK(pauses == 1 && seeks == 1 && muted);
        }
    });
    live = snapshot(@"C", nil, NO, NO);
    report(player, live);
    HARNESS_CHECK(muted && pauses == (unsigned)rewindReported && seeks == (unsigned)rewindReported);
    expectLanding(player, @"B", nil);
    [live setValue:@[entry(@"A")] forKey:@"reverse"];
    previous(player);
    expectLanding(player, @"A", nil);
}

static void glyphTimeout(SPTEsperantoPlayer *player) {
    live = snapshot(@"origin", @"A", YES, NO);
    next(player);
    live = snapshot(@"A", nil, NO, YES);
    report(player, live);
    HARNESS_CHECK(!SGPlayerState().isPaused && SGPlayerState().isLoading);
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    UIView *play = [[NSClassFromString(@"_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView") alloc] initWithFrame:host.bounds];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    UIButton *button = [[UIButton alloc] initWithFrame:host.bounds];
    [button addSubview:[[UIImageView alloc] initWithFrame:host.bounds]];
    [play addSubview:button];
    [host addSubview:play];
    SGRPlayerPlayGlyphIn(host);
    SGRGlyphView *glyph = (id)button.subviews.lastObject;
    HARNESS_CHECK([glyph isKindOfClass:SGRGlyphView.class] && [glyph.symbol isEqual:@"play.fill"] && glyph.alpha == 1);
    play.alpha = 0.375;
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK([glyph.symbol isEqual:@"play.fill"]);
        deadlines.lastObject();
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK([glyph.symbol isEqual:@"pause.fill"] && play.alpha == 0.375);
            puts("PASS keep-paused: overlapping deadlines, command ingress, acknowledgement, real state and timeout glyph");
            fflush(stdout);
            exit(0);
        });
    });
}

__attribute__((constructor)) static void runKeepPausedChecks(void) {
    if (!scenarioEnabled()) return;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGSetKeepPausedOnSkip(YES);
                deadlines = [NSMutableArray new];
                SPTEsperantoPlayer *player = [SPTEsperantoPlayer new];
                twoSkips(player, NO);
                twoSkips(player, YES);
                foreignCommands(player);
                queuedSkips(player, NO);
                queuedSkips(player, YES);
                unmatchableSkips(player);
                nextAfterCompletion(player);
                nextAcrossThreeProgressions(player);
                previousInsideRewindPause(player);
                previousAcrossRewindSeek(player);
                cancelDuringRead(player, ^{ next(player); deadlines.lastObject(); });
                synchronousAck(player);
                previousAtTwoSeconds(player);
                delayedRewind(player, NO);
                delayedRewind(player, YES);
                twoPrevious(player, NO);
                twoPrevious(player, YES);
                cancelDuringRead(player, ^{ [player resume:nil]; });
                cancelDuringRead(player, ^{ [player skipToNextTrackWithOptions:nil track:entry(@"pick") loggingParams:nil]; });
                cancelDuringRead(player, ^{ [player playContext:@"new context" options:nil]; });
                cancelDuringRead(player, ^{ SGSetKeepPausedOnSkip(NO); SGSetKeepPausedOnSkip(YES); });
                explicitPlay(player, ^{ [player skipToNextTrackWithOptions:nil track:entry(@"pick") loggingParams:nil]; });
                explicitPlay(player, ^{ [player resume:nil]; });
                explicitPlay(player, ^{ [player playContext:@"new context" options:nil]; });
                glyphTimeout(player);
            });
        }];
}
