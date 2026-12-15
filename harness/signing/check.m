#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "App/About/About.h"
#import "Settings/SGPageStyle.h"

// Launches share only this temporary preferences file, not the observer or the pending sheet.
static NSString *prefsPath;
@interface TestDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (NSString *)stringForKey:(NSString *)key;
- (void)setObject:(id)value forKey:(NSString *)key;
@end
@implementation TestDefaults
+ (instancetype)standardUserDefaults { return [self new]; }
- (NSString *)stringForKey:(NSString *)key { return [NSDictionary dictionaryWithContentsOfFile:prefsPath][key]; }
- (void)setObject:(id)value forKey:(NSString *)key {
    HARNESS_CHECK(([@{key: value} writeToFile:prefsPath atomically:YES]));
}
@end

static dispatch_semaphore_t profileLookup;
static NSString *profilePath;
@interface FixtureBundle : NSBundle
@end
@implementation FixtureBundle
+ (NSBundle *)mainBundle { return profileLookup ? [self new] : NSBundle.mainBundle; }
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext {
    HARNESS_CHECK(!NSThread.isMainThread);
    HARNESS_CHECK([name isEqual:@"embedded"] && [ext isEqual:@"mobileprovision"]);
    dispatch_semaphore_signal(profileLookup);
    return profilePath;
}
@end

#define SG_SIGNING_HARNESS 1
#define NSUserDefaults TestDefaults
#define NSBundle FixtureBundle
#define dispatch_after(when, queue, block) (block)()
#import "App/About/Signing.m"

static BOOL tour, presented;
@interface Presenter : UIViewController
@end
@implementation Presenter
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_CHECK([vc isKindOfClass:UIAlertController.class]);
    presented = YES;
    if (completion) completion();
}
@end
UIViewController *SGTopController(void) { return [Presenter new]; }
NSString *SGSigningAppIdentifier(void) { return @"paid.profile.id"; }
BOOL SGOnboardingShowing(void) { return tour; }
NSString *SGL(NSString *key, NSString *english) { return english; }
NSString *const SGRepoURL = nil;
void SGOpenURL(NSString *url) {}
SGModRow *SGWarningRow(NSString *title, NSString *subtitle, void (^action)(void)) { return nil; }
@implementation SGModRow
@end
SGModRow *SGStatRow(NSString *title, NSString *(^value)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.value = value;
    return row;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        NSString *launch = @(argv[1]);
        if ([launch isEqual:@"warm"]) {
            profilePath = @(argv[2]);
            NSDate *end = [NSDate dateWithTimeIntervalSince1970:7 * 86400];
            HARNESS_CHECK(([@{@"CreationDate": [NSDate dateWithTimeIntervalSince1970:0], @"ExpirationDate": end}
                writeToFile:profilePath atomically:YES]));
            profileLookup = dispatch_semaphore_create(0);
            SGWarmSigningProfile();
            HARNESS_CHECK(dispatch_semaphore_wait(profileLookup, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
            HARNESS_CHECK(SGSigningWeekLong());
            HARNESS_CHECK([NSFileManager.defaultManager removeItemAtPath:profilePath error:NULL]);
            SGModRow *row = SGSigningExpiryRow();
            NSDateFormatter *day = [NSDateFormatter new];
            [day setLocalizedDateFormatFromTemplate:@"EEEMMMd"];
            NSString *time = [NSDateFormatter localizedStringFromDate:end dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
            HARNESS_CHECK([row.title isEqual:@"Signed until"] && [row.value() isEqual:[day stringFromDate:end]]);
            HARNESS_CHECK(([row.subtitle isEqual:[NSString stringWithFormat:@"At %@. A free Apple ID signs for 7 days.", time]]));
            return 0;
        }
        prefsPath = @(argv[2]);
        tour = [launch isEqualToString:@"tour"];
        SGCheckSigningOnce();
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        if (presented != [launch isEqualToString:@"after-restart"])
            HARNESS_FAIL(@"%@: signing sheet %@", launch, presented ? @"unexpected" : @"missing");
        // Restart exits without the tour dismissal callback.
    }
    return 0;
}
