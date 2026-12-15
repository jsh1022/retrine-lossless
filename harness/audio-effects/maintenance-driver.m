#import <Foundation/Foundation.h>
#if HARNESS_OWNERSHIP
#import <stdatomic.h>
#import "SGDSPEngine.h"
atomic_uint HarnessEffectsCalls;
static void countedEffects(SGDSPEngine *engine, float *left, float *right, uint32_t frames) {
    ++HarnessEffectsCalls;
    SGDSPEngineProcessEffects(engine, left, right, frames);
}
#define SGDSPEngineProcessEffects countedEffects
#endif
void (^HarnessMaintenanceChanged)(BOOL);
static void maintenanceResume(dispatch_source_t source) {
    dispatch_resume(source);
    if (HarnessMaintenanceChanged) HarnessMaintenanceChanged(YES);
}
static void maintenanceSuspend(dispatch_source_t source) {
    dispatch_suspend(source);
    if (HarnessMaintenanceChanged) HarnessMaintenanceChanged(NO);
}
#define dispatch_resume maintenanceResume
#define dispatch_suspend maintenanceSuspend
#import "AudioEffects.m"
