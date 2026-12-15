// Focused Check 2b/2c consumer demand tests against real AudioEffects.x and real Sing.x + SGSingEngine.m.
#import "../harness-fail.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Shared/Player/SpeedPitch.h"

#ifdef TEST_EFFECTS

#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/AudioEffects/AudioEffectsPresets.h"
#import "Shared/AudioEffects/SGDSPEngine.h"

static BOOL sg_testMasterOn;
static SGPlayerOutputWatcher sg_testWatcher;
static SGPlayerOutputEffects sg_testEffects;
static SGPlayerOutputProcessor sg_testReader;
static int sg_setEffectsCalls, sg_setReaderCalls;
static BOOL sg_engineAlive;
static float sg_engineGain = 0.5f;

BOOL SGDSPSwitch(NSString *key) { return [key isEqualToString:SGKeyDSP] ? sg_testMasterOn : NO; }
double SGDSPNumber(NSString *key) { return 0; }
NSString *SGDSPString(NSString *key) { return nil; }
NSArray<NSNumber *> *SGDSPGains(NSString *key) { return @[]; }
const double SGDSPEqualizerFrequencies[15] = {25,40,63,100,160,250,400,630,1000,1600,2500,4000,6300,10000,16000};
const double SGDSPCompanderFrequencies[7] = {95,200,400,800,1600,3200,6400};
void SGAutoEqOutputChanged(NSString *uid, NSString *name) {}
NSString *SGDSPLibraryPath(NSString *effect, NSString *name) { return nil; }
NSArray<NSString *> *SGDSPEffectSwitches(void) { return @[]; }
NSArray<NSString *> *SGDSPReverbPresetNames(void) { return @[@"Small"]; }
NSArray<NSString *> *SGDSPConvolverModeNames(void) { return @[@"Mono"]; }
NSArray<NSString *> *SGDSPCrossfeedModeNames(void) { return @[@"Light"]; }
NSString *SGDSPFileKey(SGDSPFileKind kind) { return nil; }
NSString *SGDSPLibraryDirectory(SGDSPFileKind kind) { return nil; }
NSMutableData *SGDSPReadTextFile(NSURL *url, NSError **error) { return nil; }
NSString *SGL(NSString *key, NSString *fallback) { return fallback; }
BOOL SGPlayerWatchMusicOutput(SGPlayerOutputWatcher w) { sg_testWatcher = w; return YES; }
BOOL SGPlayerMusicOutputRunning(void) { return YES; }
void SGPlayerSetOutputControl(BOOL on, double gainDB, double thresholdDB, double releaseMS) {}
void SGPlayerSetOutputEffects(SGPlayerOutputEffects e) { sg_testEffects = e; ++sg_setEffectsCalls; }
void SGPlayerSetOutputReader(SGPlayerOutputProcessor r) { sg_testReader = r; ++sg_setReaderCalls; }
void SGPlayerSetOutputProcessing(SGPlayerOutputEffects e, SGPlayerOutputProcessor r) {
    SGPlayerSetOutputEffects(e);
    SGPlayerSetOutputReader(r);
}

struct SGDSPEngine { double rate; };
SGDSPEngine *SGDSPEngineCreate(double rate) {
    SGDSPEngine *e = calloc(1, sizeof *e);
    e->rate = rate;
    sg_engineAlive = YES;
    return e;
}
void SGDSPEngineFree(SGDSPEngine *e) { free(e); }
double SGDSPEngineSampleRate(const SGDSPEngine *e) { return e ? e->rate : 0; }
void SGDSPEngineSetSampleRate(SGDSPEngine *e, double rate) { if (e) e->rate = rate; }
void SGDSPEngineReset(SGDSPEngine *e) {}
void SGDSPEngineCollect(SGDSPEngine *e) {}
void SGDSPEngineRestart(SGDSPEngine *e) {}
void SGDSPEngineLiveprogUserChange(SGDSPEngine *e) {}
const char *SGDSPEngineLiveprogError(const SGDSPEngine *e) { return NULL; }
SGDSPEngineStats SGDSPEngineReadStats(SGDSPEngine *e, bool reset) { return (SGDSPEngineStats){0}; }
void SGDSPEngineSetOutput(SGDSPEngine *e, double p, double l, double r) {}
void SGDSPEngineSetCompander(SGDSPEngine *e, bool on, double t, const double f[7], const double g[7]) {}
void SGDSPEngineSetBassBoost(SGDSPEngine *e, bool on, double g) {}
void SGDSPEngineSetEqualizer(SGDSPEngine *e, bool on, const double f[15], const double g[15]) {}
void SGDSPEngineSetReverb(SGDSPEngine *e, bool on, int p, float a) {}
void SGDSPEngineSetStereoWide(SGDSPEngine *e, bool on, double w) {}
void SGDSPEngineSetCrossfeed(SGDSPEngine *e, bool on, int p) {}
void SGDSPEngineSetTube(SGDSPEngine *e, bool on, double d) {}
bool SGDSPEngineSetGraphicEq(SGDSPEngine *e, bool on, const char *n, char *err, size_t sz) { return true; }
bool SGDSPEngineSetConvolver(SGDSPEngine *e, bool on, const char *p, int m, char *err, size_t sz) { return true; }
bool SGDSPEngineSetDDC(SGDSPEngine *e, bool on, const char *t, char *err, size_t sz) { return true; }
bool SGDSPEngineSetLiveprog(SGDSPEngine *e, bool on, const char *s, char *err, size_t sz) { return true; }
void SGDSPEngineEqualizerCurve(const double f[15], const double g[15], int n, double *of, double *od) {}
void SGDSPEngineCompanderCurve(const double f[7], const double g[7], int n, double *of, double *ov) {}
void SGDSPEngineProcess(SGDSPEngine *e, float *left, float *right, uint32_t frames) {
    for (uint32_t i = 0; i < frames; ++i) { left[i] *= sg_engineGain; right[i] *= sg_engineGain; }
}
void SGDSPEngineProcessEffects(SGDSPEngine *e, float *left, float *right, uint32_t frames) {
    for (uint32_t i = 0; i < frames; ++i) { left[i] *= sg_engineGain; right[i] *= sg_engineGain; }
}

static OSStatus mockGetFormat(AudioUnit u, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement el, void *data, UInt32 *size) {
    AudioStreamBasicDescription fmt = {44100, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    memcpy(data, &fmt, sizeof fmt);
    *size = sizeof fmt;
    return noErr;
}
#define AudioUnitGetProperty mockGetFormat
#import "AudioEffects.inc"
#undef AudioUnitGetProperty

static int readerCalls;
static float readerLastSample;
static void testVisReader(const float *mono, UInt32 frames, double rate) {
    ++readerCalls;
    readerLastSample = frames ? mono[0] : -1;
}

int main(void) {
    @autoreleasepool {
        // Launch ctor must NOT eagerly publish effects or reader.
        HARNESS_CHECK(sg_testWatcher != NULL);
        HARNESS_CHECK(sg_testEffects == NULL && sg_testReader == NULL);
        HARNESS_CHECK(sg_setEffectsCalls == 0 && sg_setReaderCalls == 0);

        // Notify output format so hardware format is known.
        sg_testWatcher((AudioUnit)(uintptr_t)0x1234);
        dispatch_sync(applyQueue(), ^{});
        HARNESS_CHECK(sg_testEffects == NULL && sg_testReader == NULL);

        // Register visualizer reader with effects OFF -> reader published, effects stays NULL.
        SGAudioSetOutputReader(testVisReader);
        HARNESS_CHECK(sg_testEffects == NULL && sg_testReader == readOutput);

        float l[64], r[64];
        for (int i = 0; i < 64; ++i) l[i] = r[i] = 0.8f;
        struct { AudioBufferList list; AudioBuffer second; } buf =
            {{2, {{1, sizeof l, l}}}, {1, sizeof r, r}};
        AudioUnitRenderActionFlags flags = 0;
        sg_testReader(&flags, 64, &buf.list);
        HARNESS_CHECK(readerCalls == 1 && fabsf(readerLastSample - 0.8f) < 1e-5f);

        // Toggle master effects ON -> effects published AFTER engine init; reader stays live!
        sg_testMasterOn = YES;
        dispatch_sync(applyQueue(), ^{ applyMaster(); });
        HARNESS_CHECK(sg_engineAlive && atomic_load(&sg_running));
        HARNESS_CHECK(sg_testEffects == renderEffects && sg_testReader == readOutput);

        for (int i = 0; i < 64; ++i) l[i] = r[i] = 0.8f;
        HARNESS_CHECK(sg_testEffects(l, r, 64, 44100));
        sg_testReader(&flags, 64, &buf.list);
        HARNESS_CHECK(readerCalls == 2 && fabsf(readerLastSample - 0.4f) < 1e-5f);

        // Toggle master effects OFF -> effects cleared to NULL; reader STAYS live with final PCM!
        sg_testMasterOn = NO;
        dispatch_sync(applyQueue(), ^{ applyMaster(); });
        HARNESS_CHECK(sg_testEffects == NULL && sg_testReader == readOutput);
        for (int i = 0; i < 64; ++i) l[i] = r[i] = 0.6f;
        sg_testReader(&flags, 64, &buf.list);
        HARNESS_CHECK(readerCalls == 3 && fabsf(readerLastSample - 0.6f) < 1e-5f);

        // Unregister reader -> both NULL (full idle).
        SGAudioSetOutputReader(NULL);
        HARNESS_CHECK(sg_testEffects == NULL && sg_testReader == NULL);

        puts("PASS Check 2c: AudioEffects independent reader/effects demand across toggles");
    }
    return 0;
}

#elif defined(TEST_SING)

#import "Shared/Player/PlayerState.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Sing/SGSingEngine.h"
#import "Shared/Sing/SGSingSeparator.h"
#import "Shared/Sing/SGSingLoader.h"
#import "Shared/Sing/SGSingCommands.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Lyrics/Lyrics.h"

@interface SPTPlayerTrack ()
@property (nonatomic, readwrite, strong) id URI;
@end
@implementation SPTPlayerTrack
@end
@interface SPTPlayerState ()
@property (nonatomic, readwrite, strong) SPTPlayerTrack *track;
@property (nonatomic, readwrite) double position, positionAsOfTimestamp, duration, playbackSpeed;
@property (nonatomic, readwrite, strong) NSDate *timestamp;
@property (nonatomic, readwrite) BOOL isPaused, isPlaying;
@end
@implementation SPTPlayerState
@end
@interface SPTEsperantoPlayer : NSObject
@end
@implementation SPTEsperantoPlayer
@end

@interface TestSeparator : SGSingSeparator
@end
@implementation TestSeparator
- (instancetype)initWithModel:(MLModel *)model { return [super init]; }
- (BOOL)separateLeft:(const float *)left right:(const float *)right vocalsLeft:(float *)vocalsLeft vocalsRight:(float *)vocalsRight error:(NSError **)error {
    memcpy(vocalsLeft, left, kSGSingWindowFrames * sizeof(float));
    memcpy(vocalsRight, right, kSGSingWindowFrames * sizeof(float));
    return YES;
}
@end
@implementation SGSingSeparator
- (instancetype)initWithModel:(MLModel *)model { return [super init]; }
- (BOOL)setFastModel:(MLModel *)model named:(NSString *)name { return NO; }
- (SGSingSeparatorStats)stats { return (SGSingSeparatorStats){0}; }
+ (double)warmUp:(MLModel *)model error:(NSError **)error { return 0; }
- (void)analyzeLeft:(const float *)left right:(const float *)right into:(float *)spectrum {}
- (void)synthesize:(const float *)spectrum left:(float *)left right:(float *)right {}
- (BOOL)separateLeft:(const float *)l right:(const float *)r vocalsLeft:(float *)vl vocalsRight:(float *)vr error:(NSError **)e { return NO; }
@end

typedef struct SGDSPReverb SGDSPReverb;
SGDSPReverb *SGDSPReverbCreate(double rate, int preset, float amount) { return NULL; }
void SGDSPReverbRun(void *reverb, float *left, float *right, uint32_t frames) {}
void SGDSPReverbFree(void *reverb) {}
void SGDSPReverbSetSend(SGDSPReverb *reverb, int preset) {}
void SGDSPReverbReset(SGDSPReverb *reverb) {}

static SGPlayerOutputWatcher sg_singWatcher;
static SGPlayerStage sg_installedStage;
static int sg_setStageCalls;
static SPTPlayerState *sg_state;
static TestSeparator *sg_testSep;
static BOOL sg_formatReady;
static double sg_formatRate = 44100;
static BOOL sg_speedAllowed = YES;

static BOOL sg_testSingSwitch;
NSString *SGL(NSString *key, NSString *fallback) { return fallback; }
BOOL SGEnabled(NSString *key) { return [key isEqualToString:SGKeySing] ? sg_testSingSwitch : NO; }
BOOL SGHidden(NSString *key) { return [key isEqualToString:SGKeySing] ? sg_testSingSwitch : NO; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
void SGSetEnabled(NSString *key, BOOL on) { if ([key isEqualToString:SGKeySing]) sg_testSingSwitch = on; }
NSString *SGURIString(id uri) { return uri; }
SPTPlayerState *SGPlayerState(void) { return sg_state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> o) {}
void SGRequireClasses(NSArray<NSString *> *c) {}
BOOL SGPlayerWatchMusicOutput(SGPlayerOutputWatcher w) { sg_singWatcher = w; return YES; }
void SGPlayerSetLeadReaders(SGPlayerHeldLead h, SGPlayerLeadOf o) {}
void SGPlayerSetStage(SGPlayerStage s) { sg_installedStage = s; ++sg_setStageCalls; }
BOOL SGPlayerMusicClientFormat(AudioStreamBasicDescription *f) {
    if (!sg_formatReady) return NO;
    *f = (AudioStreamBasicDescription){sg_formatRate, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    return YES;
}
double SGPlayerSpeed(void) { return 1; }
BOOL SGPlayerSpeedAllowed(void) { return sg_speedAllowed; }
void SGPlayerInvalidateSource(void) {}
NSNotificationName const SGLosslessSourceDidChange = @"lossless.source";
NSString *const SGSingChangedNotification = @"SGSingChangedNotification";
BOOL SGLyricsPageVisible(void) { return NO; }
void SGKaraokeSeek(NSInteger ms) {}
id SGKaraokePlayer(void) { return nil; }
void SGHeadMotionListen(NSString *name, void (^handler)(CMDeviceMotion *motion)) {}
void SGHeadMotionAskPermission(void) {}
BOOL SGHeadGesturesAllowed(void) { return NO; }
BOOL SGHeadGesturesAvailable(void) { return NO; }
BOOL SGSingOSSupported(void) { return YES; }
const char *SGSingThermalName(void) { return "nominal"; }
NSString *SGSingMemoryText(void) { return @"0 MB"; }
NSArray<NSString *> *SGSingComputeUnitNames(void) { return @[@"CPU"]; }
SGSingModelState SGSingModelCurrentState(void) { return SGSingModelReady; }
double SGSingModelProgress(void) { return 1; }
BOOL SGSingModelWaitingForNetwork(void) { return NO; }
BOOL SGSingModelOverCellular(void) { return NO; }
BOOL SGSingModelChecking(void) { return NO; }
BOOL SGSingModelUpdateAvailable(void) { return NO; }
NSString *SGSingModelSizeText(void) { return @"31 MB"; }
NSURL *SGSingModelURL(void) { return [NSURL fileURLWithPath:@"/tmp/fake-model"]; }
void SGSingRemoveOldModel(void) {}
double SGSingLoaderCPUDeadline = 30, SGSingLoaderNeuralDeadline = 60, SGSingLoaderKeepSeconds = 60;
static SGSingLoaderState sg_loaderState = SGSingLoaderReady;
SGSingLoaderState SGSingLoaderCurrentState(void) { return sg_loaderState; }
BOOL SGSingLoaderHasRoom(void) { return YES; }
NSURL *SGSingLoaderURL(void) { return SGSingModelURL(); }
SGSingSeparator *SGSingLoaderSeparator(void) { return sg_testSep; }
NSString *SGSingLoaderError(void) { return nil; }
NSTimeInterval SGSingLoaderSeconds(void) { return 0; }
SGSingFastState SGSingLoaderFastState(void) { return SGSingFastNone; }
NSTimeInterval SGSingLoaderFastSeconds(void) { return 0; }
NSTimeInterval SGSingLoaderPreparingSeconds(void) { return -1; }
void SGSingLoaderSetChanged(void (^cb)(void)) {}
void SGSingLoaderSetForeground(BOOL fg) {}
void SGSingLoaderWant(NSURL *url, BOOL neural) {}
BOOL SGSingLoaderPrepareNeural(NSURL *url, void (^done)(BOOL loaded)) { return NO; }
void SGSingLoaderRelease(void) {}
void SGSingLoaderPurge(NSString *why) {}
void SGSingLoaderDropFast(NSString *why) {}

#import "Sing.inc"

static unsigned sourceCursor;
static OSStatus fakePull(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    if (sounding) *sounding = frames;
    for (UInt32 b = 0; b < data->mNumberBuffers; ++b) {
        float *p = data->mBuffers[b].mData;
        for (UInt32 i = 0; i < frames; ++i) p[i] = (float)(1 + (sourceCursor + i) % 1000) / 2000.f;
    }
    sourceCursor += frames;
    return noErr;
}

static void renderBlock(UInt32 frames) {
    float l[1024], r[1024];
    struct { AudioBufferList list; AudioBuffer second; } buf =
        {{2, {{1, frames * (UInt32)sizeof(float), l}}}, {1, frames * (UInt32)sizeof(float), r}};
    HARNESS_CHECK(sg_installedStage != NULL);
    HARNESS_CHECK(sg_installedStage(frames, &buf.list, fakePull, NULL) == noErr);
}

int main(void) {
    @autoreleasepool {
        // Launch ctor must NOT install stage when Sing is off.
        HARNESS_CHECK(sg_singWatcher != NULL);
        HARNESS_CHECK(sg_installedStage == NULL && sg_setStageCalls == 0);

        sg_testSep = [[TestSeparator alloc] initWithModel:nil];
        sg_state = [SPTPlayerState new];
        sg_state.track = [SPTPlayerTrack new];
        sg_state.track.URI = @"spotify:track:test";
        sg_state.isPlaying = YES;
        sg_state.isPaused = NO;
        sg_state.playbackSpeed = 1;
        sg_state.duration = 180;
        sg_active = YES;

        // Provide valid 44.1 kHz stereo float format and turn Sing ON.
        sg_formatReady = YES;
        sg_singWatcher((AudioUnit)(uintptr_t)0x5678);
        SGSetSingLevel(0.2f);
        SGSetSingOn(YES);
        HARNESS_CHECK(atomic_load(&sg_engine) != NULL);
        HARNESS_CHECK(sg_installedStage == stage);

        // Render until SGSingEngine builds non-zero held lead.
        for (int i = 0; i < 40 && SGSingHeldLead() < 0.1; ++i) renderBlock(1024);
        HARNESS_CHECK(SGSingHeldLead() >= 0.1);

        // Turn Sing OFF while lead is held: stage MUST remain installed to drain held lead!
        SGSetSingOn(NO);
        HARNESS_CHECK(SGSingHeldLead() >= 0.1);
        tick();
        HARNESS_CHECK(sg_installedStage == stage);

        // Drain lead via end-of-queue position (updateCap sets leadCap=0) -> stage stays active while draining, then clears!
        SGSingEngine *eng = atomic_load(&sg_engine);
        sg_state.position = 179.5;
        sg_state.positionAsOfTimestamp = 179.5;
        sg_state.timestamp = [NSDate date];
        tick();
        for (int i = 0; i < 400 && SGSingHeldLead() > 0; ++i) {
            renderBlock(1024);
            if (i % 10 == 0) tick();
        }
        HARNESS_CHECK(SGSingHeldLead() == 0);
        // Format refusal must NOT falsely certify drain!
        atomic_store(&sg_formatTaken, false);
        for (int t = 0; t < 3; ++t) {
            renderBlock(512);
            tick();
        }
        HARNESS_CHECK(sg_installedStage == stage);
        atomic_store(&sg_formatTaken, true);
        // Once drained to 0, rendered engine passes let tick observe quiet pass-through and clear stage.
        for (int t = 0; t < 4 && sg_installedStage != NULL; ++t) {
            renderBlock(512);
            tick();
        }
        HARNESS_CHECK(sg_installedStage == NULL);
        HARNESS_CHECK(atomic_load(&sg_engine) != NULL); // Engine still retained, yet idle bypass restored!
        HARNESS_CHECK(sg_watch == nil);

        // SING-01: With retained drained engine & Sing off while paused/stopped, output stop/route change
        // must NOT publish flushPending, start sg_watch, or reinstall stage.
        sg_state.isPlaying = NO;
        sg_state.isPaused = YES;
        sg_singWatcher(NULL);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        HARNESS_CHECK(!atomic_load(&sg_flushPending) && sg_installedStage == NULL && sg_watch == nil);
        sg_singWatcher((AudioUnit)(uintptr_t)0x9999);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        HARNESS_CHECK(!atomic_load(&sg_flushPending) && sg_installedStage == NULL && sg_watch == nil);

        // A1-04: With retained drained engine & Sing off while playing, switching to an unsupported-format
        // or native route must NOT publish flushPending, start 0.5 s watch, or install stage.
        sg_state.isPlaying = YES;
        sg_state.isPaused = NO;
        sg_formatRate = 48000;
        sg_singWatcher((AudioUnit)(uintptr_t)0xAAAA);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        HARNESS_CHECK(!atomic_load(&sg_flushPending) && sg_installedStage == NULL && sg_watch == nil);
        sg_formatRate = 44100;
        sg_speedAllowed = NO;
        sg_singWatcher((AudioUnit)(uintptr_t)0xBBBB);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        HARNESS_CHECK(!atomic_load(&sg_flushPending) && sg_installedStage == NULL && sg_watch == nil);
        sg_speedAllowed = YES;

        // Interruption heartbeat: stage stays installed while interrupted, clears once resolved.
        sg_interrupted = YES;
        reconcileWatch();
        HARNESS_CHECK(sg_installedStage == stage);
        sg_interrupted = NO;
        reconcileWatch();
        HARNESS_CHECK(sg_installedStage == NULL && sg_watch == nil);

        SGSingEngineDestroy(eng);
        atomic_store(&sg_engine, NULL);
        puts("PASS Check 2b: Sing launch-idle, held-lead drain before bypass, retained-engine idle & heartbeat");
    }
    return 0;
}

#endif
