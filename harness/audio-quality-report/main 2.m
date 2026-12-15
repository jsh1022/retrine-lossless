#import "report.inc"

static NSMutableArray *logs;
static BOOL local = YES, remote;
static NSUInteger invalidations;
void SGLogRemember(NSString *line) { [logs addObject:line]; }
NSString *SGL(NSString *key, NSString *english) { return english; }
NSString *SGURIString(id uri) { return uri; }
BOOL SGPlayerPlaybackIsLocal(void) { return local; }
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
static void checkDetails(void) { invalidations++; }

@interface LayoutUnit : UIView
@property (nonatomic) NSUInteger layouts;
@property (nonatomic) BOOL attached;
@end
@implementation LayoutUnit
- (UIWindow *)window { return self.attached ? (UIWindow *)self : [super window]; }
- (void)setNeedsLayout {
    self.layouts++;
    [super setNeedsLayout];
}
@end

@interface RestrictionValue : NSObject
@end
@implementation RestrictionValue
- (NSString *)description { return @"restricted"; }
@end

@interface Report : NSObject
@property (nonatomic, copy) NSString *URI;
@property (nonatomic) NSInteger reads;
@property (nonatomic, strong) NSNumber *hifiStatus;
@property (nonatomic, strong) NSNumber *playingSampleRateHz;
@property (nonatomic, strong) id qualityRestrictionReason;
@end
@implementation Report
- (id)track { return self; }
- (id)playbackQuality { return self; }
- (NSNumber *)bitrateLevel { return @5; }
- (NSNumber *)strategy { return @3; }
- (NSNumber *)fileOrigin { return @2; }
- (NSNumber *)hardwareSampleRateHz { return @48000; }
- (NSNumber *)isResampled { return @YES; }
- (id)valueForKey:(NSString *)key {
    if (![key isEqual:@"playbackQuality"]) self.reads++;
    return [super valueForKey:key];
}
@end

#define REQUIRE(test) do { if (!(test)) { fprintf(stderr, "FAIL: %s\n", #test); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        logs = [NSMutableArray array];
        sg_on = YES;
        LayoutUnit *unit = [LayoutUnit new];
        unit.attached = YES;
        unit.layouts = 0;
        sg_units = [NSHashTable weakObjectsHashTable];
        [sg_units addObject:unit];
        Report *r = [Report new];
        r.qualityRestrictionReason = @0;
        r.URI = @"spotify:track:test";
        r.playingSampleRateHz = @44100;
        update((id)r);
        REQUIRE(r.reads == 8 && sg_shown.tier == SGAudioTierLossless && sg_shown.playingHz == 44100);
        NSString *missing = @"audio quality: spotify:track:test, bitrateLevel 5, hifiStatus -, strategy 3, fileOrigin 2, playingSampleRateHz 44100, hardwareSampleRateHz 48000, isResampled 1, qualityRestrictionReason 0";
        REQUIRE([logs.lastObject isEqual:missing]);
        update((id)r);
        REQUIRE(r.reads == 16 && logs.count == 1 && invalidations == 1);
        r.hifiStatus = @0;
        update((id)r);
        REQUIRE(logs.count == 2 && [logs.lastObject containsString:@"hifiStatus 0,"] && invalidations == 2);
        NSArray *expectedLogs = @[missing, [missing stringByReplacingOccurrencesOfString:@"hifiStatus -" withString:@"hifiStatus 0"]];
        struct { BOOL local, remote; SGAudioTier tier; } transitions[] = {
            {NO, NO, SGAudioTierNone}, {NO, YES, SGAudioTierNone}, {YES, NO, SGAudioTierLossless},
            {NO, YES, SGAudioTierNone}, {YES, NO, SGAudioTierLossless},
        };
        for (NSUInteger i = 0; i < sizeof transitions / sizeof transitions[0]; i++) {
            local = transitions[i].local;
            remote = transitions[i].remote;
            update((id)r);
            REQUIRE(sg_shown.tier == transitions[i].tier && invalidations == 3 + i && unit.layouts == 3 + i);
            REQUIRE([logs isEqual:expectedLogs]);
        }
        r.URI = @"spotify:track:next";
        r.playingSampleRateHz = @96000;
        r.qualityRestrictionReason = [RestrictionValue new];
        update((id)r);
        REQUIRE([sg_shownTrack isEqual:@"spotify:track:next"] && sg_shown.playingHz == 96000);
        REQUIRE([logs.lastObject hasSuffix:@"qualityRestrictionReason restricted"]);

        // Inactive quality and route changes keep facts current while deferring details and layout until activation.
        LayoutUnit *detached = [LayoutUnit new];
        detached.attached = NO;
        detached.layouts = 0;
        [sg_units addObject:detached];
        NSUInteger invBefore = invalidations, layoutsBefore = unit.layouts, detachedBefore = detached.layouts;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        r.playingSampleRateHz = @192000;
        update((id)r);
        REQUIRE(sg_shown.tier == SGAudioTierLossless && sg_shown.playingHz == 192000);
        REQUIRE(invalidations == invBefore && unit.layouts == layoutsBefore && detached.layouts == detachedBefore);
        local = NO; remote = YES;
        update((id)r);
        REQUIRE(sg_shown.tier == SGAudioTierNone && invalidations == invBefore && unit.layouts == layoutsBefore && detached.layouts == detachedBefore);
        local = YES; remote = NO;
        r.URI = @"spotify:track:revealed";
        r.playingSampleRateHz = @48000;
        update((id)r);
        REQUIRE([sg_shownTrack isEqual:@"spotify:track:revealed"] && sg_shown.tier == SGAudioTierLossless && sg_shown.playingHz == 48000);
        REQUIRE(invalidations == invBefore && unit.layouts == layoutsBefore && detached.layouts == detachedBefore);
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        REQUIRE(invalidations == invBefore + 1 && unit.layouts == layoutsBefore + 1 && detached.layouts == detachedBefore);
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        REQUIRE(invalidations == invBefore + 1 && unit.layouts == layoutsBefore + 1 && detached.layouts == detachedBefore);
        puts("PASS mutable quality report, duplicate, absent vs zero, remote handoff and inactive deferral");
    }
}
