// Observe the actual one-shot deadline without scheduling or firing another timer.
#import <Foundation/Foundation.h>
extern int64_t harnessArtDelay;
extern CFAbsoluteTime harnessExtrasNow;
extern int64_t harnessArtDue;
extern __weak dispatch_source_t harnessArmedArt;
NSUInteger harnessArtArms;
static CFAbsoluteTime artNow(void) { return harnessExtrasNow ?: CFAbsoluteTimeGetCurrent(); }
static _Thread_local int64_t deltaNs;
static dispatch_time_t artTime(dispatch_time_t start, int64_t delta) {
    deltaNs = delta;
    return dispatch_time(start, delta);
}
static void artTimer(dispatch_source_t source, dispatch_time_t start, uint64_t repeat, uint64_t leeway) {
    harnessArtArms++;
    harnessArtDelay = deltaNs;
    harnessArmedArt = source;
    harnessArtDue = (int64_t)(harnessExtrasNow * NSEC_PER_SEC) + deltaNs;
    dispatch_source_set_timer(source, start, repeat, leeway);
}
#define CFAbsoluteTimeGetCurrent artNow
#define dispatch_time artTime
#define dispatch_source_set_timer artTimer
extern NSUInteger harnessArtFires;
static void artHandler(dispatch_source_t source, dispatch_block_t block) {
    dispatch_source_set_event_handler(source, ^{ harnessArtFires++; block(); });
}
#define dispatch_source_set_event_handler artHandler
#import "art-dispatch.h"
#import <UIKit/UIKit.h>
#import <stdatomic.h>
#import "Core/SGFileHash.h"
NSUInteger harnessArtworkHashes;
atomic_uint harnessArtworkPNGEncodes;
static NSString *countArtworkHash(NSData *data) {
    harnessArtworkHashes++;
    return SGDataSHA256(data);
}
__attribute__((unused)) static NSData *countArtworkPNG(UIImage *image) {
    atomic_fetch_add(&harnessArtworkPNGEncodes, 1);
    return UIImagePNGRepresentation(image);
}
#define SGDataSHA256 countArtworkHash
#define UIImagePNGRepresentation countArtworkPNG
#include "LyricsArtwork.m"

// A marker behind both system requests lets the test hold main until the cache-hit job has returned.
void harnessAfterClipRequests(dispatch_block_t marker) { enqueueClip(marker, NO); }
