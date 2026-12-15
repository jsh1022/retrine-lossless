#import <UIKit/UIKit.h>
#import "../harness-fail.h"

static BOOL capturingSeek;
static dispatch_block_t seekDeadline;

dispatch_block_t SGRHarnessSeekDeadline(dispatch_block_t tap) {
    capturingSeek = YES;
    tap();
    capturingSeek = NO;
    dispatch_block_t deadline = seekDeadline;
    seekDeadline = nil;
    HARNESS_CHECK(deadline);
    return deadline;
}

static void scheduleControlsWork(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t work) {
    if (NSThread.isMainThread && capturingSeek) {
        HARNESS_CHECK(queue == dispatch_get_main_queue() && !seekDeadline);
        seekDeadline = [work copy];
    } else dispatch_after(when, queue, work);
}

#define dispatch_after scheduleControlsWork
