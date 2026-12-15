#import "landscape-lifecycle.h"
#import "../harness-fail.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Player/PlayerEvents.h"
#import <objc/runtime.h>

static NSInteger subscriptions = 1; // An independent UIKit client stays subscribed.
@implementation LandscapeDevice
+ (instancetype)currentDevice {
    static LandscapeDevice *device;
    if (!device) device = [self new];
    return device;
}
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    return getenv("LANDSCAPE_DEVICE") && !strcmp(getenv("LANDSCAPE_DEVICE"), "phone") ? UIUserInterfaceIdiomPhone : UIUserInterfaceIdiomPad;
}
- (void)beginGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && ++subscriptions == 2); }
- (void)endGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && --subscriptions == 1); }
@end

@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController
@end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController
@end

static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}
static void settings(BOOL lyrics, BOOL player) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLyricsLandscape:@(lyrics), SGRKeyPlayerLandscape:@(player)}
                                                  forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}
static UIWindow *landscape(UIWindowScene *scene) {
    for (UIWindow *window in scene.windows)
        if (window.userInteractionEnabled && !window.hidden &&
            [window.rootViewController isKindOfClass:NSClassFromString(@"SGRLandscapeLyricsController")]) return window;
    return nil;
}

void checkLandscapeLifecycle(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = [[UIWindow alloc] initWithWindowScene:scene];
    UIViewController *player = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
    window.rootViewController = player;
    [window makeKeyAndVisible];
    [player viewDidLayoutSubviews];
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    settings(YES, NO);
    if (device.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        puts("PASS iPad does not acquire or present");
        exit(0);
    }
    HARNESS_CHECK(subscriptions == 2 && landscape(scene));
    settings(YES, YES);
    settings(NO, YES);
    post(UIApplicationDidBecomeActiveNotification);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 2);
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    post(UIApplicationDidEnterBackgroundNotification);
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene));
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeRight;
    settings(NO, NO);
    settings(NO, YES);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    Method state = class_getInstanceMethod(scene.class, @selector(activationState));
    IMP actual = method_setImplementation(state, imp_implementationWithBlock(^UISceneActivationState(id s) {
        return UISceneActivationStateForegroundInactive;
    }));
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene));
    method_setImplementation(state, actual);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    UIWindow *shown = landscape(scene);
    HARNESS_CHECK(shown && [shown.rootViewController accessibilityPerformEscape]);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    [player viewWillDisappear:NO];
    window.rootViewController = nil;
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    window.rootViewController = player;
    [player viewDidLayoutSubviews];
    post(SGPlayerTransitionEndedNotification);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene));
        settings(NO, NO);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIDeviceOrientationDidChangeNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationLandscapeRight;
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        post(UIApplicationWillResignActiveNotification);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIApplicationDidBecomeActiveNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        puts("PASS iPhone balanced orientation and foreground reconciliation");
        exit(0);
    });
}
