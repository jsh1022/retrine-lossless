#import <mach/mach_time.h>
#import <stdatomic.h>
#import "../harness-fail.h"
#if SG_DRIVER
#error The neutral-render budget is for production, not driver probes.
#endif

static atomic_uint stamps, scans, checks, dsp, slices;
static _Thread_local unsigned rendering;
static uint64_t ownershipTime(void) {
    if (rendering) ++stamps;
    return mach_absolute_time();
}
#define mach_absolute_time ownershipTime
#import "SpeedPitch.m"
#undef mach_absolute_time

__attribute__((no_instrument_function)) void __cyg_profile_func_enter(void *fn, void *caller) {
    if (fn == feed || fn == rendered) ++rendering;
    if (fn == hasSound) ++scans;
    if (fn == checkSilence) ++checks;
    if (fn == shiftInPlace || fn == pullForUnit) ++dsp;
}
__attribute__((no_instrument_function)) void __cyg_profile_func_exit(void *fn, void *caller) {
    if (fn == feed || fn == rendered) --rendering;
}

static void selected(AudioUnit unit, uint64_t epoch, double frame, double rate, UInt32 frames, AudioBufferList *data) {
    ++slices;
}
void HarnessMeterWindow(BOOL selector) {
    SGPlayerSetSourceSelector(selector ? selected : NULL);
    scans = checks = dsp = stamps = slices = 0;
}
void HarnessCheckBudget(BOOL selector) {
    HARNESS_CHECK(!scans && !stamps && !checks && !dsp && (slices > 0) == selector);
}
unsigned HarnessChecks(void) { return checks; }
void *HarnessOutputSlot(AudioUnit unit) {
    pthread_mutex_lock(&sg_outputsLock);
    Output *slot = outputOf(unit);
    pthread_mutex_unlock(&sg_outputsLock);
    return slot;
}
void HarnessObserveDisposal(BOOL observe) { sg_observesDisposal = observe; }

static OSStatus (*realStart)(AudioUnit), (*realStop)(AudioUnit);
static dispatch_block_t duringFailure;
static OSStatus failedStart(AudioUnit unit) {
    sg_startOutput = realStart;
    dispatch_block_t body = duringFailure;
    duringFailure = nil;
    if (body) body();
    return kAudioUnitErr_FailedInitialization;
}
void HarnessFailStart(dispatch_block_t body) {
    realStart = sg_startOutput;
    duringFailure = body;
    sg_startOutput = failedStart;
}
static OSStatus failedStop(AudioUnit unit) {
    sg_stopOutput = realStop;
    return kAudioUnitErr_CannotDoInCurrentContext;
}
void HarnessFailStop(void) {
    realStop = sg_stopOutput;
    sg_stopOutput = failedStop;
}
static dispatch_block_t afterStop;
static OSStatus delayedStop(AudioUnit unit) {
    sg_stopOutput = realStop;
    dispatch_block_t body = afterStop;
    afterStop = nil;
    OSStatus status = realStop(unit);
    if (!status) body();
    return status;
}
void HarnessBeforeStopReturns(dispatch_block_t body) {
    realStop = sg_stopOutput;
    afterStop = body;
    sg_stopOutput = delayedStop;
}
