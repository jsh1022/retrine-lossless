#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <stdatomic.h>
#import "Shared/LyricsBackground/LyricsBackground.h"

CFAbsoluteTime harnessMotionNow;
static CFAbsoluteTime motionNow(void) { return harnessMotionNow ?: CFAbsoluteTimeGetCurrent(); }
#define CFAbsoluteTimeGetCurrent motionNow

atomic_uint harnessMotionBackdropRenders;
BOOL harnessHoldMotionBackdrop;
dispatch_semaphore_t harnessMotionBackdropEntered, harnessMotionBackdropRelease;
static CGImageRef countedMotionBackdrop(CGImageRef cover, CGSize size, SGLyricsBackgroundStyle style) {
    atomic_fetch_add(&harnessMotionBackdropRenders, 1);
    if (harnessHoldMotionBackdrop) {
        harnessHoldMotionBackdrop = NO;
        if (harnessMotionBackdropEntered) dispatch_semaphore_signal(harnessMotionBackdropEntered);
        if (harnessMotionBackdropRelease) dispatch_semaphore_wait(harnessMotionBackdropRelease, DISPATCH_TIME_FOREVER);
    }
    return SGLyricsBackgroundCreate(cover, size, style);
}
#define SGLyricsBackgroundCreate countedMotionBackdrop

#import "art-dispatch.h"
#include "LockScreenMotion.m"

BOOL harnessCoverRevisions(UIImage *a, UIImage *b) {
    __block BOOL reused;
    dispatch_sync(sg_queue, ^{
        NSString *first = coverSource(a.CGImage, NSUIntegerMax);
        NSString *again = coverSource(a.CGImage, NSUIntegerMax);
        NSString *second = coverSource(b.CGImage, NSUIntegerMax - 1);
        reused = first && second && first == again && ![first isEqual:second]
            && [first isEqual:coverSource(a.CGImage, NSUIntegerMax - 2)];
    });
    return reused;
}
