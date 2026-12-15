#import <Foundation/Foundation.h>

// Only the Spotify surface the extracted production helper consumes.
@interface SPTPlayerOptionOverrides : NSObject
@property (nonatomic, strong) NSNumber *shufflingContext;
@property (nonatomic, strong) NSNumber *repeatingContext;
@property (nonatomic, strong) NSNumber *repeatingTrack;
@end
@implementation SPTPlayerOptionOverrides
@end

@protocol SPTPlayer <NSObject>
- (id)setRepeatingContext:(BOOL)on;
- (id)setRepeatingTrack:(BOOL)on;
@optional
- (id)setOptions:(SPTPlayerOptionOverrides *)options;
- (id)setOptions:(SPTPlayerOptionOverrides *)options loggingParams:(id)loggingParams;
@end

@interface SPTPlayerOptions : NSObject
@property (nonatomic, readonly) BOOL repeatingContext;
@property (nonatomic, readonly) BOOL repeatingTrack;
@end
@implementation SPTPlayerOptions
@end

#include "player-state-repeat.inc"

// Records the commands in the order they arrive and answers each with its own token, so the caller's
// answer says which command it was taken from.
@interface LegacyFakePlayer : NSObject <SPTPlayer>
@property (nonatomic, strong) NSMutableArray<NSString *> *calls;
- (NSString *)setRepeatingContext:(BOOL)on;
- (NSString *)setRepeatingTrack:(BOOL)on;
@end
@implementation LegacyFakePlayer
- (instancetype)init {
    if ((self = [super init])) _calls = [NSMutableArray array];
    return self;
}
- (NSString *)setRepeatingContext:(BOOL)on {
    [_calls addObject:[NSString stringWithFormat:@"context %d", on]];
    return @"context";
}
- (NSString *)setRepeatingTrack:(BOOL)on {
    [_calls addObject:[NSString stringWithFormat:@"track %d", on]];
    return @"track";
}
@end

@interface OptionsOnlyFakePlayer : LegacyFakePlayer
@end
@implementation OptionsOnlyFakePlayer
- (id)setOptions:(SPTPlayerOptionOverrides *)options {
    [self.calls addObject:[NSString stringWithFormat:@"options context=%@ track=%@",
                           options.repeatingContext, options.repeatingTrack]];
    return @"options";
}
@end

@interface CombinedFakePlayer : OptionsOnlyFakePlayer
@end
@implementation CombinedFakePlayer
- (id)setOptions:(SPTPlayerOptionOverrides *)options loggingParams:(id)loggingParams {
    [self.calls addObject:[NSString stringWithFormat:@"options+logging context=%@ track=%@ logging=%@",
                           options.repeatingContext, options.repeatingTrack, loggingParams ?: @"nil"]];
    return @"combined";
}
@end

static SPTPlayerOptions *options(BOOL context, BOOL track) {
    SPTPlayerOptions *value = [SPTPlayerOptions new];
    // The double's options are fixed at construction, as Spotify's are.
    [value setValue:@(context) forKey:@"repeatingContext"];
    [value setValue:@(track) forKey:@"repeatingTrack"];
    return value;
}

static int failures;
static void check(BOOL passed, NSString *name) {
    if (!passed) failures++;
    NSLog(@"%@: %@", passed ? @"PASS" : @"FAIL", name);
}

static BOOL order(LegacyFakePlayer *player, NSArray<NSString *> *expected) {
    return [player.calls isEqualToArray:expected];
}

int main(void) {
    @autoreleasepool {
        CombinedFakePlayer *combined = [CombinedFakePlayer new];

        check([SGPlayerAdvanceRepeat(combined, options(NO, NO)) isEqualToString:@"combined"], @"combined off: returns setOptions:loggingParams: answer");
        check(order(combined, @[@"options+logging context=1 track=0 logging=nil"]), @"combined off: enables context and clears track");

        [combined.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(combined, options(YES, NO)) isEqualToString:@"combined"], @"combined context: returns setOptions:loggingParams: answer");
        check(order(combined, @[@"options+logging context=1 track=1 logging=nil"]), @"combined context: enables context and track together");

        [combined.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(combined, options(YES, YES)) isEqualToString:@"combined"], @"combined track: returns setOptions:loggingParams: answer");
        check(order(combined, @[@"options+logging context=0 track=0 logging=nil"]), @"combined track: clears both bits in one request");

        [combined.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(combined, options(NO, YES)) isEqualToString:@"combined"], @"combined track without context: returns setOptions:loggingParams: answer");
        check(order(combined, @[@"options+logging context=0 track=0 logging=nil"]), @"combined track wins over context flag alone");

        [combined.calls removeAllObjects];
        check(SGPlayerAdvanceRepeat(nil, nil) == nil, @"no player and no options: nothing sent, nil");
        check([SGPlayerAdvanceRepeat(combined, nil) isEqualToString:@"combined"], @"combined nil options: turns context on");
        check(order(combined, @[@"options+logging context=1 track=0 logging=nil"]), @"combined nil options: sends context=1 track=0");

        OptionsOnlyFakePlayer *optionsOnly = [OptionsOnlyFakePlayer new];
        check([SGPlayerAdvanceRepeat(optionsOnly, options(NO, NO)) isEqualToString:@"options"], @"setOptions:-only player uses setOptions:");
        check(order(optionsOnly, @[@"options context=1 track=0"]), @"setOptions:-only player receives context=1 track=0");

        LegacyFakePlayer *legacy = [LegacyFakePlayer new];
        check([SGPlayerAdvanceRepeat(legacy, options(NO, NO)) isEqualToString:@"context"], @"legacy fallback off: the context command's answer");
        check(order(legacy, @[@"context 1"]), @"legacy fallback off: turns the context on and nothing else");

        [legacy.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(legacy, options(YES, NO)) isEqualToString:@"track"], @"legacy fallback context: the track command's answer");
        check(order(legacy, @[@"track 1"]), @"legacy fallback context: turns the track on alone");

        [legacy.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(legacy, options(YES, YES)) isEqualToString:@"context"], @"legacy fallback track: the context command's answer");
        check(order(legacy, @[@"track 0", @"context 0"]), @"legacy fallback track: the track off first, then the context");

        [legacy.calls removeAllObjects];
        check([SGPlayerAdvanceRepeat(legacy, options(NO, YES)) isEqualToString:@"context"], @"legacy fallback track without context: the context command's answer");
        check(order(legacy, @[@"track 0", @"context 0"]), @"legacy fallback track wins over context flag alone");

        NSLog(@"repeat transition: %@", failures ? @"FAIL" : @"PASS");
        return failures ? 1 : 0;
    }
}
