#import <Foundation/Foundation.h>

BOOL SGAddonMeasuredHiRes(NSDictionary *info);
NSComparisonResult SGAddonCompareMeasured(NSDictionary *a, NSDictionary *b);
// Resolve and prepare run concurrently; discard may run on any worker.
// Prepare reports the first received media bytes, and both callbacks honor stop.
// At the comparison deadline, already-started downloads can produce the first verified fallback.
NSDictionary *SGAddonRaceSources(NSArray<NSDictionary *> *sources,
    NSDictionary *(^resolve)(NSDictionary *source, BOOL (^stop)(void)),
    NSDictionary *(^prepare)(NSDictionary *resolved, BOOL (^stop)(void), dispatch_block_t receivedMedia),
    CFAbsoluteTime comparisonEnd, BOOL (^stop)(void), void (^discard)(NSDictionary *entry));
