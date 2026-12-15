// Music Haptics on Spotify's audio chain rebuilt with real Core Audio units in the simulator (as harness/audio-effects/sim
// does: a converter fed by a render callback, a mixer and RemoteIO, wired with MakeConnection, slices of 4096),
// with MusicHaptics.x, the analyzer and the Vibrations settings compiled in and fakehaptics.m standing in for Core
// Haptics. The harness is the main executable, so its AudioOutputUnitStart goes through the rebound import slot as
// Spotify's does. The client format is Spotify's, 44.1 kHz float with a buffer per channel; the simulator's
// hardware is 48 kHz, and MusicHaptics.x logs which of the two it listens at.
//
// The generator plays a beat at 120 BPM, a kick on each whole second and a snare on each half, so the analyzer
// hears a kick and a snare a second. A script changes the settings every 6 s and checks what the stand-in was
// asked to play in the 4 s after the change has settled: what each Follows choice leaves out, the strength
// scaling the taps and the rumble, the two switches and the stand-down while iOS's own covers the song (as
// SystemMusicHaptics.x reports it), then a 16-bit interleaved client at 48 kHz. Before the audio starts, the
// move from the one choice of before to the two switches is checked for each stored choice.
//
//     THEOS=$HOME/theos ../build-sim.sh
//     xcrun simctl install <udid> build/sim/HapticsHarness.app
//     xcrun simctl launch --console-pty <udid> com.vojta.hapticsharness
//
// Built with -DBEFORE against the MusicHaptics.x of before the output format fix (build-sim.sh before), it runs
// only the format steps, which have no settings to change.
#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Player/SpeedPitch.h"
#if HARNESS_OWNERSHIP
#import "Shared/AudioEffects/AudioEffects.h"
#endif
#import "../../harness-fail.h"
#import "../../harness-wait.h"
#import "fakehaptics.h"

// Shared/Player/PlayerState.x's, which SpeedPitch.x reads for its clock away from 1x: no player here.
@class SPTPlayerState;
SPTPlayerState *SGPlayerState(void) {
    return nil;
}

// No song persistence in this audio-chain harness.
void SGSpeedPitchSongValuesChanged(NSString *control) {}

static atomic_uint_fast64_t sg_frame;
static atomic_bool sg_mute;
static atomic_bool sg_steadyBass;

// A kick (a falling sine, 120 to 50 Hz) on each whole second, a snare (noise and 190 Hz) on each half.
static float beatAt(uint64_t frame, double rate) {
    if (atomic_load(&sg_steadyBass)) return 0.25 * sin(2 * M_PI * 60 * frame / rate);
    double t = frame / rate, beat = fmod(t, 1.0), half = fmod(t, 0.5);
    float out = 0;
    if (beat < 0.25) {
        double phase = 2 * M_PI * (50 * beat + 70 / 30.0 * (1 - exp(-30 * beat)));
        out += 0.8f * (float)(sin(phase) * exp(-14 * beat));
    }
    if (beat >= 0.5 && half < 0.15) {
        uint32_t noise = (uint32_t)frame;
        noise ^= noise >> 16; noise *= 0x7feb352du; noise ^= noise >> 15; noise *= 0x846ca68bu; noise ^= noise >> 16;
        out += (float)((0.35 * ((noise & 0xffff) / 32768.0 - 1) + 0.3 * sin(2 * M_PI * 190 * half)) * exp(-28 * half));
    }
    return 0.5f * out;
}

static OSStatus generate(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *timestamp, UInt32 bus,
                         UInt32 frames, AudioBufferList *data) {
    uint64_t start = atomic_fetch_add(&sg_frame, frames);
    float *left = data->mBuffers[0].mData, *right = data->mNumberBuffers > 1 ? data->mBuffers[1].mData : NULL;
    for (UInt32 i = 0; i < frames; i++) {
        left[i] = !refCon || atomic_load(&sg_mute) ? 0 : beatAt(start + i, *(const double *)refCon);
        if (right) right[i] = left[i];
    }
    return noErr;
}

#pragma mark - the chain

static AudioUnit make(OSType type, OSType subType) {
    AudioComponentDescription description = {type, subType, kAudioUnitManufacturer_Apple, 0, 0};
    AudioUnit unit = NULL;
    AudioComponentInstanceNew(AudioComponentFindNext(NULL, &description), &unit);
    return unit;
}

static void check(OSStatus status, const char *what) {
    if (status) HARNESS_FAIL(@"%s: %d", what, (int)status);
}

static int sg_failures;

@interface HapticsHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HapticsHarnessDelegate {
    AudioUnit _converter, _mixer, _output;
    double _generatorRate;
}

- (void)stopChain {
    if (_output) AudioOutputUnitStop(_output);
    AudioUnit old[] = {_output, _mixer, _converter};
    for (int i = 0; i < 3; i++) {
        if (!old[i]) continue;
        AudioUnitUninitialize(old[i]);
        AudioComponentInstanceDispose(old[i]);
    }
    _output = _mixer = _converter = NULL;
}

// Spotify's way: float, one buffer per channel, converter -> mixer -> RemoteIO, slices of 4096.
- (void)startSpotifyChainAt:(double)rate {
    [self prepareAt:rate quiet:NO];
    check(AudioOutputUnitStart(_output), "start");
    [self logScopes];
}

- (void)prepareAt:(double)rate quiet:(BOOL)quiet {
    _generatorRate = rate;
    _converter = make(kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter);
    _mixer = make(kAudioUnitType_Mixer, kAudioUnitSubType_MultiChannelMixer);
    _output = make(kAudioUnitType_Output, kAudioUnitSubType_RemoteIO);
    AURenderCallbackStruct callback = {generate, quiet ? NULL : &_generatorRate};
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, sizeof callback), "callback");
    AudioStreamBasicDescription format = {rate, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof format), "converter in");
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, sizeof format), "converter out");
    check(AudioUnitSetProperty(_mixer, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof format), "mixer in");
    check(AudioUnitSetProperty(_mixer, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, sizeof format), "mixer out");
    check(AudioUnitSetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof format), "output in");
    AudioUnitConnection toMixer = {_converter, 0, 0}, toOutput = {_mixer, 0, 0};
    check(AudioUnitSetProperty(_mixer, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toMixer, sizeof toMixer), "connect mixer");
    check(AudioUnitSetProperty(_output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toOutput, sizeof toOutput), "connect output");
    UInt32 slice = 4096;
    AudioUnit units[] = {_converter, _mixer, _output};
    for (int i = 0; i < 3; i++) check(AudioUnitSetProperty(units[i], kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice, sizeof slice), "slice");
    for (int i = 0; i < 3; i++) check(AudioUnitInitialize(units[i]), "initialize");
}

// 16-bit interleaved at another rate, the converter straight into RemoteIO: the notify still gets the output
// side's float, a buffer per channel.
- (void)startInt16ChainAt:(double)rate {
    [self stopChain];
    atomic_store(&sg_frame, 0);
    _generatorRate = rate;
    _converter = make(kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter);
    _output = make(kAudioUnitType_Output, kAudioUnitSubType_RemoteIO);
    AURenderCallbackStruct callback = {generate, &_generatorRate};
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, sizeof callback), "callback");
    AudioStreamBasicDescription floats = {rate, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    AudioStreamBasicDescription shorts = {rate, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &floats, sizeof floats), "converter in");
    check(AudioUnitSetProperty(_converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &shorts, sizeof shorts), "converter out");
    check(AudioUnitSetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &shorts, sizeof shorts), "output in");
    AudioUnitConnection toOutput = {_converter, 0, 0};
    check(AudioUnitSetProperty(_output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toOutput, sizeof toOutput), "connect output");
    check(AudioUnitInitialize(_converter), "initialize converter");
    check(AudioUnitInitialize(_output), "initialize output");
    check(AudioOutputUnitStart(_output), "start");
    [self logScopes];
}

- (void)logScopes {
    AudioStreamBasicDescription client = {0}, hardware = {0};
    UInt32 size = sizeof client;
    AudioUnitGetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &client, &size);
    size = sizeof hardware;
    AudioUnitGetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &hardware, &size);
    NSLog(@"[harness] RemoteIO's client format %.0f Hz %u-bit flags 0x%x; its output side, which the notify gets, %.0f Hz %u-bit flags 0x%x",
          client.mSampleRate, (unsigned)client.mBitsPerChannel, (unsigned)client.mFormatFlags, hardware.mSampleRate,
          (unsigned)hardware.mBitsPerChannel, (unsigned)hardware.mFormatFlags);
}

// A timer rather than dispatch_after, whose leeway grows with the delay (a tenth of it) and lets a script's
// later steps fire out of order.
- (void)after:(double)seconds do:(void (^)(void))block {
    [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) { block(); }];
}

// What the stand-in played over the last `seconds`, checked against a kick and a snare a second (one more or
// less, for where the window falls), the taps' mean intensity and the rumble's loudest.
- (void)report:(NSString *)what seconds:(double)seconds kicks:(double)kicks snares:(double)snares rumble:(BOOL)rumble
     intensity:(double)intensity level:(double)level {
    FakeHaptics c = FakeHapticsTake();
    double tapMean = c.kicks + c.snares ? c.tapIntensity / (c.kicks + c.snares) : 0;
    BOOL ok = fabs(c.kicks - kicks * seconds) <= 1 && fabs(c.snares - snares * seconds) <= 1 && (rumble ? c.levels > 0 : c.levels == 0)
              && (isnan(intensity) || fabs(tapMean - intensity) <= 0.05) && (isnan(level) || fabs(c.levelMax - level) <= 0.02);
    if (!ok) sg_failures++;
    NSLog(@"[harness] %@ %-36@ %u kicks, %u snares in %.1f s (want %.0f, %.0f), taps %.2f strong on average (want %@), rumble %u levels, "
          @"%.3f at most (want %@)", ok ? @"  ok  " : @"FAILED", what, c.kicks, c.snares, seconds, kicks * seconds, snares * seconds, tapMean,
          isnan(intensity) ? @"any" : [NSString stringWithFormat:@"%.2f", intensity], c.levels, c.levelMax,
          rumble ? (isnan(level) ? @"some" : [NSString stringWithFormat:@"%.3f", level]) : @"none");
}

#ifndef BEFORE
// The move from the one choice of before to the two switches, from each thing someone could have stored: the
// choice (beside an old switch it overrides), the old switch alone, the redesign's old key alone, nothing. Run
// twice each, since every reader of the switches runs it. Leaves Music Haptics on and In the Background off.
- (void)checkMigration {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id none = NSNull.null;
    // The choice, the switch, the redesign's old key; then what the two switches should read.
    NSArray<NSArray *> *cases = @[
        @[@0, @YES, none, @NO, @NO], @[@1, @NO, none, @YES, @NO], @[@2, @YES, none, @NO, @YES], @[@7, none, none, @NO, @NO],
        @[none, @YES, none, @YES, @NO], @[none, none, @YES, @YES, @NO], @[none, none, none, @NO, @NO],
    ];
    NSArray<NSString *> *keys = @[SGKeyMusicHapticsMode, SGKeyMusicHaptics, SGKeyMusicHapticsWas];
    for (NSArray *c in cases) {
        for (NSString *key in [keys arrayByAddingObject:SGKeyMusicHapticsBackground]) [store removeObjectForKey:key];
        for (NSUInteger i = 0; i < keys.count; i++) if (c[i] != none) [store setObject:c[i] forKey:keys[i]];
        SGMigrateMusicHaptics();
        SGMigrateMusicHaptics();
        BOOL music = SGMusicHapticsOn(), background = SGMusicHapticsInBackground(), left = [store objectForKey:SGKeyMusicHapticsMode] != nil;
        BOOL ok = music == [c[3] boolValue] && background == [c[4] boolValue] && !left;
        if (!ok) sg_failures++;
        NSLog(@"[harness] %@ stored choice %@, switch %@, old key %@: Music Haptics %@, In the Background %@ (want %@, %@)%@", ok ? @"  ok  " : @"FAILED",
              c[0], c[1], c[2], music ? @"on" : @"off", background ? @"on" : @"off", [c[3] boolValue] ? @"on" : @"off", [c[4] boolValue] ? @"on" : @"off",
              left ? @", the choice still stored" : @"");
    }
    for (NSString *key in [keys arrayByAddingObject:SGKeyMusicHapticsBackground]) [store removeObjectForKey:key];
    SGSetEnabled(SGKeyMusicHaptics, YES);
}
#endif

#if HARNESS_OWNERSHIP
extern BOOL HarnessCheckStoppedOutput, HarnessRejectHapticAdd;
extern _Atomic(AudioUnit) HarnessHapticsAttachedOutput;
extern atomic_uint HarnessHapticEntries, HarnessEffectsCalls;
extern void HarnessMeterWindow(BOOL), HarnessCheckBudget(BOOL), HarnessFailStart(dispatch_block_t),
    HarnessFailStop(void), HarnessBeforeStopReturns(dispatch_block_t), HarnessObserveDisposal(BOOL);
extern unsigned HarnessChecks(void);
extern void *HarnessOutputSlot(AudioUnit);

- (void)checkOwnership {
    void (^enable)(BOOL) = ^(BOOL on) {
        SGSetEnabled(SGKeyMusicHaptics, on);
        [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHapticsSwitchesChangedNotification object:nil];
    };
    enable(NO);
    SGDSPSetSwitch(SGKeyDSP, NO);
    HarnessCheckStoppedOutput = YES;
    [self startSpotifyChainAt:44100];
    HapticsHarnessDelegate *b = [HapticsHarnessDelegate new], *c = [HapticsHarnessDelegate new];
    [b prepareAt:48000 quiet:NO];
    for (int selector = 0; selector <= 1; ++selector) {
        HARNESS_CHECK(SGPlayerMusicOutput() == _output && SGPlayerMusicOutputRunning() && !HarnessHapticsAttachedOutput);
        HarnessMeterWindow(selector);
        uint64_t from = sg_frame;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.6]];
        HARNESS_CHECK(sg_frame > from && !HarnessHapticEntries && !HarnessEffectsCalls);
        HarnessCheckBudget(selector);
    }
    puts("PASS neutral real output, stopped contender, with and without selector");
    HarnessObserveDisposal(NO);
    enable(YES);
    HARNESS_CHECK(!HarnessHapticsAttachedOutput);
    enable(NO);
    HarnessObserveDisposal(YES);
    HarnessRejectHapticAdd = YES;
    enable(YES);
    HARNESS_CHECK(!HarnessHapticsAttachedOutput);
    enable(NO);
    HarnessRejectHapticAdd = NO;
    enable(YES);
    HARNESS_CHECK(HarnessHapticsAttachedOutput == _output);
    HARNESS_AWAIT(FakeHapticsTake().kicks > 0);
    SGMusicHapticsSetSystemCovers(YES);
    HARNESS_CHECK(!HarnessHapticsAttachedOutput);
    SGMusicHapticsSetSystemCovers(NO);
    HARNESS_CHECK(HarnessHapticsAttachedOutput == _output);
    HARNESS_CHECK(AudioOutputUnitStart(b->_output) == noErr && HarnessHapticsAttachedOutput == b->_output);
    HarnessBeforeStopReturns(^{
        HarnessFailStart(nil);
        HARNESS_CHECK(AudioOutputUnitStart(b->_output) == kAudioUnitErr_FailedInitialization);
    });
    HARNESS_CHECK(AudioOutputUnitStop(b->_output) == noErr);
    HARNESS_CHECK(SGPlayerMusicOutput() == _output && SGPlayerMusicOutputRunning() && HarnessHapticsAttachedOutput == _output);
    HarnessMeterWindow(YES);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.6]];
    HarnessCheckBudget(YES);
    puts("PASS delayed successful stop survives failed restart; A plays without ownership scans or timer ticks");
    for (int attempt = 0; attempt < 3; ++attempt) {
        BOOL reuse = attempt == 2;
        dispatch_semaphore_t held = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
        dispatch_group_t join = dispatch_group_create();
        HarnessFailStart(^{
            dispatch_semaphore_signal(held);
            HARNESS_CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)));
        });
        __block OSStatus result;
        AudioUnit pending = b->_output;
        dispatch_group_async(join, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ result = AudioOutputUnitStart(pending); });
        HARNESS_CHECK(!dispatch_semaphore_wait(held, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        HARNESS_CHECK(HarnessHapticsAttachedOutput == pending);
        if (reuse) {
            void *slot = HarnessOutputSlot(pending);
            AudioStreamBasicDescription client;
            HARNESS_CHECK(slot && SGPlayerMusicClientFormat(&client) && client.mSampleRate == 48000);
            HARNESS_CHECK(AudioComponentInstanceDispose(pending) == noErr);
            b->_output = NULL;
            HARNESS_CHECK(HarnessHapticsAttachedOutput == _output);
            [c prepareAt:48000 quiet:YES];
            HARNESS_CHECK(AudioOutputUnitStart(c->_output) == noErr);
            HARNESS_CHECK(HarnessOutputSlot(c->_output) == slot);
        } else if (attempt == 1) {
            HarnessFailStart(nil);
            HARNESS_CHECK(AudioOutputUnitStart(pending) == kAudioUnitErr_FailedInitialization);
            HARNESS_CHECK(HarnessHapticsAttachedOutput == pending);
        }
        dispatch_semaphore_signal(release);
        HARNESS_CHECK(!dispatch_group_wait(join, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        HARNESS_CHECK(result == kAudioUnitErr_FailedInitialization);
        HARNESS_CHECK(HarnessHapticsAttachedOutput == (reuse ? c->_output : _output) && SGPlayerMusicOutputRunning());
        if (!reuse) {
            HarnessMeterWindow(YES);
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.6]];
            HarnessCheckBudget(YES);
        }
    }
    HarnessFailStart(nil);
    HARNESS_CHECK(AudioOutputUnitStart(_output) == kAudioUnitErr_FailedInitialization && HarnessHapticsAttachedOutput == c->_output);
    HarnessFailStop();
    HARNESS_CHECK(AudioOutputUnitStop(c->_output) == kAudioUnitErr_CannotDoInCurrentContext && HarnessHapticsAttachedOutput == c->_output);
    unsigned first = HarnessChecks();
    HARNESS_AWAIT(HarnessChecks() > first);
    HARNESS_CHECK(HarnessHapticsAttachedOutput == c->_output);
    HARNESS_AWAIT(HarnessHapticsAttachedOutput == self->_output);
    HARNESS_CHECK(AudioOutputUnitStop(c->_output) == noErr);
    unsigned last = HarnessChecks();
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.6]];
    HARNESS_CHECK(HarnessChecks() == last);
    HARNESS_CHECK(AudioOutputUnitStart(c->_output) == noErr && HarnessHapticsAttachedOutput == c->_output);
    HarnessBeforeStopReturns(^{ HARNESS_CHECK(AudioOutputUnitStart(c->_output) == noErr); });
    HARNESS_CHECK(AudioOutputUnitStop(c->_output) == noErr);
    HARNESS_CHECK(SGPlayerMusicOutputRunning() && HarnessHapticsAttachedOutput == c->_output);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(!HarnessHapticsAttachedOutput);
    [c stopChain];
    [b stopChain];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(HarnessHapticsAttachedOutput == _output);
    for (NSNumber *kind in @[@(AVAudioSessionInterruptionTypeBegan), @(AVAudioSessionInterruptionTypeEnded)]) {
        [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionInterruptionNotification object:nil
            userInfo:@{AVAudioSessionInterruptionTypeKey:kind}];
        HARNESS_AWAIT(HarnessHapticsAttachedOutput == (kind.intValue == AVAudioSessionInterruptionTypeBegan ? NULL : self->_output));
    }
    FakeHapticsTake();
    HARNESS_AWAIT(FakeHapticsTake().kicks > 0);
    enable(NO);
    HARNESS_CHECK(!HarnessHapticsAttachedOutput);
    SGDSPSetSwitch(SGKeyDSP, YES);
    HARNESS_AWAIT(HarnessEffectsCalls > 0);
    SGDSPSetSwitch(SGKeyDSP, NO);
    [self stopChain];
    puts("PASS failed and reused starts, silence grace, real-unit Haptics attachment lifetimes and resumed taps");
    exit(0);
}
#endif

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
#ifndef BEFORE
    [self checkMigration];
#endif
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    [AVAudioSession.sharedInstance setActive:YES error:nil];
#if HARNESS_OWNERSHIP
    [self after:0 do:^{ [self checkOwnership]; }];
    return YES;
#endif
#ifndef BEFORE
    extern void HarnessEmitLevel(float);
    extern unsigned HarnessPlayerWakes(void);
    NSArray *args = NSProcessInfo.processInfo.arguments;
    BOOL missedBeat = [args containsObject:@"quick-beat"];
    if (missedBeat || [args containsObject:@"grace-teardown"]) {
        extern void HarnessBetweenPlayerTurns(void (^body)(void));
        [self after:0.5 do:^{
            HarnessBetweenPlayerTurns(^{ HarnessEmitLevel(0.4f); });
            HarnessBetweenPlayerTurns(^{
                HARNESS_CHECK(FakeHapticsTake().rumbling);
                if (missedBeat) {
                    HarnessEmitLevel(0.4f); // queued under the old mode, still unread
                    SGSetInt(SGKeyMusicFollows, SGMusicFollowsBeat);
                    SGMusicHapticsSettingsChanged();
                    SGSetInt(SGKeyMusicFollows, SGMusicFollowsBass);
                    SGMusicHapticsSettingsChanged();
                }
                HarnessEmitLevel(0);
            });
            HarnessBetweenPlayerTurns(^{
                FakeHaptics c = FakeHapticsTake();
                if (missedBeat) {
                    HARNESS_CHECK(!c.rumbling && c.rumbleStops == 1 && !c.rumbleStarts);
                    puts("PASS queued pre-Beat bass cannot restart the stopped rumble");
                    exit(0);
                }
                HARNESS_CHECK(c.rumbling && c.levels && c.levelMax == 0);
                FakeHapticsBeginTeardownFailure(); // first engine stop returns a retryable error
                SGSetEnabled(SGKeyMusicHaptics, NO);
                [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHapticsSwitchesChangedNotification object:nil];
            });
            [self after:0.5 do:^{
                HARNESS_CHECK(FakeHapticsTake().running);
                unsigned before = HarnessPlayerWakes();
                [self after:0.25 do:^{
                    unsigned wakes = HarnessPlayerWakes() - before;
                    NSLog(@"[harness] %u player wakes during 250 ms of stop retry backoff", wakes);
                    HARNESS_CHECK(wakes == 0);
                }];
            }];
            [self after:2.6 do:^{
                HARNESS_CHECK(!FakeHapticsTake().running);
                puts("PASS disabled engine sleeps through backoff then retries teardown");
                exit(0);
            }];
        }];
        return YES;
    }
    if ([args containsObject:@"rumble-gap"] || [args containsObject:@"beat-silence"]) {
        [self after:0.5 do:^{
            HarnessEmitLevel(0.4f);
            [self after:0.05 do:^{
                HARNESS_CHECK(FakeHapticsTake().rumbling);
                if ([args containsObject:@"rumble-gap"]) {
                    HarnessEmitLevel(0);
                    [self after:0.18 do:^{
                        HarnessEmitLevel(0.03f); // cannot start a new player
                    }];
                    [self after:0.23 do:^{
                        FakeHaptics c = FakeHapticsTake();
                        HARNESS_CHECK(c.rumbling && !c.rumbleStops && fabs(c.levelMax - 0.03f) < 0.001f);
                        HarnessEmitLevel(0);
                    }];
                    [self after:0.44 do:^{ HARNESS_CHECK(FakeHapticsTake().rumbling); }];
                    [self after:0.64 do:^{
                        FakeHaptics c = FakeHapticsTake();
                        HARNESS_CHECK(!c.rumbling && c.rumbleStops == 1 && c.running);
                        puts("PASS sub-start bass continues through a short zero; sustained zero stops the rumble");
                        exit(0);
                    }];
                } else {
                    SGSetInt(SGKeyMusicFollows, SGMusicFollowsBeat);
                    SGMusicHapticsSettingsChanged();
                    // No level callbacks at all in Beat (e.g. flagged silence).
                    [self after:6 do:^{
                        HARNESS_CHECK(!FakeHapticsTake().running);
                        SGSetInt(SGKeyMusicFollows, SGMusicFollowsBass);
                        SGMusicHapticsSettingsChanged();
                        HarnessEmitLevel(0);
                    }];
                    [self after:6.3 do:^{
                        HARNESS_CHECK(!FakeHapticsTake().running);
                        puts("PASS Beat to Bass in silence leaves the engine stopped");
                        exit(0);
                    }];
                }
            }];
        }];
        return YES;
    }
#endif
    if ([NSProcessInfo.processInfo.arguments containsObject:@"output-lifecycle"]) {
        extern BOOL HarnessCheckStoppedOutput;
        extern _Atomic(AudioUnit) HarnessHapticsAttachedOutput;
        HarnessCheckStoppedOutput = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        atomic_store(&sg_mute, true);
        [self startSpotifyChainAt:44100];
        HARNESS_CHECK(atomic_load(&HarnessHapticsAttachedOutput) == _output && SGPlayerMusicOutputRunning());
        HARNESS_CHECK(AudioOutputUnitStop(_output) == noErr);
        HARNESS_CHECK(SGPlayerMusicOutput() == _output && !SGPlayerMusicOutputRunning() && !HarnessHapticsAttachedOutput);
        HARNESS_CHECK(AudioOutputUnitStart(_output) == noErr);
        HARNESS_CHECK(atomic_load(&HarnessHapticsAttachedOutput) == _output && SGPlayerMusicOutputRunning());
        [self stopChain];
        puts("PASS stopped selected output is not reconfigured by Music Haptics; restart remains usable");
        exit(0);
        return YES;
    }
    [self startSpotifyChainAt:44100];

    // Each step: the change, then after 1.5 s to settle, 4 s measured. The first measures what 100% and
    // Everything play, which the strength steps are held against.
    __block double tap100 = 0, level100 = 0;
    NSMutableArray *steps = [NSMutableArray arrayWithObject:@[@"44.1 kHz client, Everything, 100%", ^{}, ^(double s) {
        FakeHaptics peek = FakeHapticsTake();
        tap100 = peek.kicks + peek.snares ? peek.tapIntensity / (peek.kicks + peek.snares) : 0;
        level100 = peek.levelMax;
        BOOL ok = fabs(peek.kicks - s) <= 1 && fabs(peek.snares - s) <= 1 && peek.levels > 0;
        if (!ok) sg_failures++;
        NSLog(@"[harness] %@ %-36@ %u kicks, %u snares in %.1f s (want %.0f, %.0f), taps %.2f strong on average, rumble %u levels, %.3f at most",
              ok ? @"  ok  " : @"FAILED", @"44.1 kHz client, Everything, 100%", peek.kicks, peek.snares, s, s, s, tap100, peek.levels, level100);
    }]];
#ifndef BEFORE
    // What the page's switches do: store one and tell both engines.
    void (^flip)(NSString *, BOOL) = ^(NSString *key, BOOL on) {
        SGSetEnabled(key, on);
        [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHapticsSwitchesChangedNotification object:nil];
    };
    void (^set)(NSInteger, NSInteger) = ^(NSInteger follows, NSInteger strength) {
        SGSetInt(SGKeyMusicFollows, follows);
        SGSetInt(SGKeyMusicStrength, strength);
        SGMusicHapticsSettingsChanged();
    };
    __block unsigned wakesBefore;
    __block uint64_t framesBefore;
    void (^measureIdle)(void) = ^{
        [self after:6.5 do:^{
            HARNESS_CHECK(!FakeHapticsTake().running);
            wakesBefore = HarnessPlayerWakes();
            framesBefore = atomic_load(&sg_frame);
        }];
    };
    void (^checkIdle)(void) = ^{
        unsigned wakes = HarnessPlayerWakes() - wakesBefore;
        uint64_t frames = atomic_load(&sg_frame) - framesBefore;
        NSLog(@"[harness] idle haptics: %u player wakes over %llu rendered frames", wakes, frames);
        HARNESS_CHECK(frames > 0 && wakes == 0);
    };
    [steps addObjectsFromArray:@[
        @[@"unflagged silence", ^{ atomic_store(&sg_mute, true); measureIdle(); }, ^(double s) {
            FakeHaptics c = FakeHapticsTake();
            HARNESS_CHECK(!c.running && !c.rumbling);
            checkIdle();
        }, @9],
        @[@"Beat ignores sustained bass", ^{
            set(SGMusicFollowsBeat, 100);
            atomic_store(&sg_steadyBass, true);
            atomic_store(&sg_mute, false);
            SGMusicHapticsPreview();
            measureIdle();
        }, ^(double s) {
            HARNESS_CHECK(!FakeHapticsTake().running);
            checkIdle();
            atomic_store(&sg_steadyBass, false);
            set(SGMusicFollowsEverything, 100);
        }, @9],
        @[@"engine stopped: drain stops and recovers", ^{
            FakeHapticsBeginRecovery();
            [self after:8 do:^{
                if (!FakeHapticsRecovered()) sg_failures++;
                FakeHapticsBeginOperationFailure();
            }];
            [self after:9 do:^{ if (!FakeHapticsOperationRecovered()) sg_failures++; }];
            [self after:10 do:^{ FakeHapticsBeginRepeatedFailures(); }];
            [self after:15 do:^{ if (!FakeHapticsEndRepeatedFailures()) sg_failures++; }];
            [self after:18 do:^{
                FakeHapticsDeferStop(^{
                    flip(SGKeyMusicHaptics, YES);
                    SGMusicHapticsPreview();
                });
                flip(SGKeyMusicHaptics, NO);
            }];
            [self after:20 do:^{ if (!FakeHapticsCompleteStop()) sg_failures++; }];
            [self after:22 do:^{ FakeHapticsDeliverStoppedHandler(); }];
            [self after:24 do:^{
                if (!FakeHapticsAsyncStopRecovered()) sg_failures++;
                FakeHapticsBeginTeardownFailure();
            }];
            [self after:25 do:^{ set(SGMusicFollowsBeat, 100); }];
            [self after:30 do:^{
                if (!FakeHapticsTeardownRecovered()) sg_failures++;
                set(SGMusicFollowsEverything, 100);
            }];
        }, ^(double s) {}, @34],
        @[@"Beat: no rumble", ^{ set(SGMusicFollowsBeat, 100); }, ^(double s) {
            [self report:@"Beat: no rumble" seconds:s kicks:1 snares:1 rumble:NO intensity:tap100 level:NAN];
        }],
        @[@"Bass: no snares", ^{ set(SGMusicFollowsBass, 100); }, ^(double s) {
            [self report:@"Bass: no snares" seconds:s kicks:1 snares:0 rumble:YES intensity:NAN level:level100];
        }],
        @[@"Everything at 50%", ^{ set(SGMusicFollowsEverything, 50); }, ^(double s) {
            [self report:@"Everything at 50%" seconds:s kicks:1 snares:1 rumble:YES intensity:tap100 / 2 level:level100 / 2];
        }],
        @[@"Everything at 200%", ^{ set(SGMusicFollowsEverything, 200); }, ^(double s) {
            [self report:@"Everything at 200%" seconds:s kicks:1 snares:1 rumble:YES intensity:NAN level:MIN(1, level100 * 2)];
        }],
        @[@"Music Haptics off", ^{ flip(SGKeyMusicHaptics, NO); }, ^(double s) {
            [self report:@"Music Haptics off" seconds:s kicks:0 snares:0 rumble:NO intensity:NAN level:NAN];
        }],
        @[@"Music Haptics on, Everything, 100%", ^{
            set(SGMusicFollowsEverything, 100);
            flip(SGKeyMusicHaptics, YES);
        }, ^(double s) {
            [self report:@"Music Haptics on, Everything, 100%" seconds:s kicks:1 snares:1 rumble:YES intensity:tap100 level:level100];
        }],
        // In the Background on with iOS's switch off or nothing asked yet: iOS covers nothing, the mod's plays.
        @[@"both on, iOS covers nothing", ^{ flip(SGKeyMusicHapticsBackground, YES); }, ^(double s) {
            [self report:@"both on, iOS covers nothing" seconds:s kicks:1 snares:1 rumble:YES intensity:tap100 level:level100];
        }],
        // SystemMusicHaptics.x asking about the song (Checking) or having a haptic track named (Ready).
        @[@"both on, iOS covers the song", ^{ SGMusicHapticsSetSystemCovers(YES); }, ^(double s) {
            [self report:@"both on, iOS covers the song" seconds:s kicks:0 snares:0 rumble:NO intensity:NAN level:NAN];
        }],
        // A next song iOS has no haptic track for (Unavailable).
        @[@"both on, iOS has none for the next", ^{ SGMusicHapticsSetSystemCovers(NO); }, ^(double s) {
            [self report:@"both on, iOS has none for the next" seconds:s kicks:1 snares:1 rumble:YES intensity:tap100 level:level100];
        }],
        // Music Haptics flipped while iOS covers: still quiet, then on again once iOS lets go.
        @[@"covered, Music Haptics off and on", ^{
            SGMusicHapticsSetSystemCovers(YES);
            flip(SGKeyMusicHaptics, NO);
            flip(SGKeyMusicHaptics, YES);
        }, ^(double s) {
            [self report:@"covered, Music Haptics off and on" seconds:s kicks:0 snares:0 rumble:NO intensity:NAN level:NAN];
        }],
        @[@"In the Background alone", ^{
            SGMusicHapticsSetSystemCovers(NO);
            flip(SGKeyMusicHaptics, NO);
        }, ^(double s) {
            [self report:@"In the Background alone" seconds:s kicks:0 snares:0 rumble:NO intensity:NAN level:NAN];
        }],
        @[@"Music Haptics alone again", ^{
            flip(SGKeyMusicHapticsBackground, NO);
            flip(SGKeyMusicHaptics, YES);
        }, ^(double s) {
            [self report:@"Music Haptics alone again" seconds:s kicks:1 snares:1 rumble:YES intensity:tap100 level:level100];
        }],
    ]];
#endif
    [steps addObject:@[@"16-bit interleaved client at 48 kHz", ^{ [self startInt16ChainAt:48000]; }, ^(double s) {
        [self report:@"16-bit interleaved client at 48 kHz" seconds:s kicks:1 snares:1 rumble:YES intensity:NAN level:NAN];
    }]];

    // The window is measured as it was, however late its ends fired.
    __block double from = 0;
    double at = 0.5;
    for (NSArray *step in steps) {
        double duration = step.count > 3 ? [step[3] doubleValue] : 6;
        [self after:at do:^{
            NSLog(@"[harness] -> %@", step[0]);
            ((void (^)(void))step[1])();
        }];
        [self after:at + 1.5 do:^{
            FakeHapticsTake();
            from = CACurrentMediaTime();
        }];
        [self after:at + duration - 0.5 do:^{ ((void (^)(double))step[2])(CACurrentMediaTime() - from); }];
        at += duration;
    }
    [self after:at do:^{
        NSLog(@"[harness] %@: %d failed", sg_failures ? @"FAILED" : @"all passed", sg_failures);
        exit(sg_failures ? 1 : 0);
    }];
    return YES;
}

@end

// Music Haptics on and its settings at their defaults, before MusicHaptics.x's constructor reads them; the
// redesign on, as in the tweak.
__attribute__((constructor(101))) static void sgr_harnessDefaults(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in defaults.dictionaryRepresentation.allKeys) {
        if ([key hasPrefix:@"spotifyglass."]) [defaults removeObjectForKey:key];
    }
    [defaults setBool:YES forKey:SGKeyRedesign];
    [defaults setBool:YES forKey:SGKeyMusicHaptics];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HapticsHarnessDelegate.class));
    }
}
