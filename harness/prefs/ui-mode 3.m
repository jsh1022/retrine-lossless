#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../dispatch-clock.h"

@interface ModeDefaults : NSUserDefaults
@end
static NSUInteger flushes;
@implementation ModeDefaults
- (BOOL)synchronize { flushes++; return [super synchronize]; }
@end
static ModeDefaults *store;
static id testStore(id self, SEL selector) { return store; }

static UIApplicationState state;
@interface ModeApp : NSObject
+ (instancetype)sharedApplication;
@property (nonatomic, readonly) UIApplicationState applicationState;
@end
@implementation ModeApp
+ (instancetype)sharedApplication { return [self new]; }
- (UIApplicationState)applicationState { return state; }
@end

#define UIApplication ModeApp
#define dispatch_time HarnessTime
#define dispatch_after HarnessAfter
#import "SGUIMode.fixture.inc"
#undef UIApplication
#undef dispatch_time
#undef dispatch_after

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        NSString *suite = @(argv[1]), *phase = @(argv[2]);
        store = [[ModeDefaults alloc] initWithSuiteName:suite];
        method_setImplementation(class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults)), (IMP)testStore);
        [store registerDefaults:@{@"harness.below26":@YES}];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        NSString *marker = @"spotifyglass.redesign.untested.starting";
        if ([phase isEqual:@"verify-recovered"]) {
            HARNESS_CHECK(![store objectForKey:marker] && ![store boolForKey:SGKeyRedesign] && ![store boolForKey:SGKeyRedesignUntested]);
            [store removePersistentDomainForName:suite];
        } else if ([phase isEqual:@"recover"]) {
            HARNESS_CHECK(SGNativeUI() && SGRedesignFellBack() && flushes == 1);
        } else if ([phase isEqual:@"verify-clean"]) {
            HARNESS_CHECK(![store objectForKey:marker] && [store boolForKey:SGKeyRedesign] && [store boolForKey:SGKeyRedesignUntested]);
            [store removePersistentDomainForName:suite];
        } else {
            [store setBool:YES forKey:SGKeyRedesign];
            [store setBool:YES forKey:SGKeyRedesignUntested];
            HarnessStartClock();
            HARNESS_CHECK(SGRedesignedUI() && flushes == 1 && [[store objectForKey:marker] isEqual:@"loaded"]);
            if ([phase isEqual:@"loaded"]) return 0;
            if ([phase isEqual:@"boolean"]) {
                [store setBool:YES forKey:marker];
                [store synchronize];
                return 0;
            }
            state = [phase isEqual:@"background-launch"] ? UIApplicationStateBackground : UIApplicationStateInactive;
            [center postNotificationName:UIApplicationDidFinishLaunchingNotification object:nil];
            if (state != UIApplicationStateBackground) {
                HARNESS_CHECK([[store objectForKey:marker] isEqual:@"launched"]);
                [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
                HARNESS_CHECK([[store objectForKey:marker] isEqual:@"active"]);
                if ([phase isEqual:@"active"]) { [store synchronize]; return 0; }
                HarnessAdvanceClock(14 * NSEC_PER_SEC);
                HARNESS_CHECK([store objectForKey:marker] && flushes == 1);
                if ([phase isEqual:@"restart"]) SGRestartPrepareExit();
                else if ([phase isEqual:@"timer"]) HarnessAdvanceClock(NSEC_PER_SEC);
                else [center postNotificationName:[phase isEqual:@"resign"] ? UIApplicationWillResignActiveNotification : UIApplicationDidEnterBackgroundNotification object:nil];
            }
            HARNESS_CHECK(![store objectForKey:marker] && flushes == 2);
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            SGRestartPrepareExit();
            HarnessAdvanceClock(15 * NSEC_PER_SEC);
            HarnessStopClock();
            HARNESS_CHECK(![store objectForKey:marker] && flushes == 2);
        }
    }
    return 0;
}
