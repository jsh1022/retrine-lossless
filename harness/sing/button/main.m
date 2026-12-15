// Sing's mic button (Redesigned/Lyrics/SGRSingButton.m) on a field like the player's lyrics, in the state the
// launch line asks for (sing-stubs.m), its slider opened with -panel 1, -side across (44 by default), for
// screenshots in the simulator. -buttonCheck 1 runs button-check.m and -cardCheck 1 card-check.m instead.
//
//     ./build.sh && xcrun simctl install <udid> build/SingButtonHarness.app
//     xcrun simctl launch <udid> com.vojta.singbuttonharness -state 7 -panel 1 -level 0.4
//     xcrun simctl launch <udid> com.vojta.singbuttonharness -state 2 -progress 0.4 -waiting 1
//     xcrun simctl io <udid> screenshot shot.png
#import <UIKit/UIKit.h>
#import "Redesigned/Lyrics/SGRSingButton.h"
#import "../../reduce-motion-fixture.h"

UIColor *SGRAccentColor(void) { return nil; }

// The checks' own Reduce Motion, never the machine's.
void SGSingHarnessReduceMotion(BOOL reduce) {
    harnessMotion = reduce ? reduceMotion : allowMotion;
}

UIViewController *SGTopController(void) {
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIViewController *top = scene.windows.firstObject.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

@interface SGHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

#import "../../harness-wait.h"

@implementation SGHarnessDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = [UIColor colorWithRed:0.16 green:0.1 blue:0.22 alpha:1];
    CGSize size = UIScreen.mainScreen.bounds.size;
    UILabel *line = [[UILabel alloc] initWithFrame:CGRectMake(24, size.height * 0.3, size.width - 48, 80)];
    line.text = @"And the voice should come out clean";
    line.numberOfLines = 2;
    line.font = [UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    line.textColor = UIColor.whiteColor;
    [root.view addSubview:line];
    CGFloat side = [NSUserDefaults.standardUserDefaults doubleForKey:@"side"] ?: 44;
    SGRSingButton *button = [[SGRSingButton alloc] initWithFrame:CGRectMake(size.width - 24 - side, size.height - side - 12 - 120, side, side)];
    [root.view addSubview:button];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"cardCheck"]) {
        extern void SGCheckSingCard(UIView *);
        // The card reads levels only for an active app, so its graph's timer waits for that, not for the scene alone.
        HarnessWhen(@"active Sing card host", ^BOOL {
            return root.view.window.windowScene != nil && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{ SGCheckSingCard(root.view); });
    }
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"buttonCheck"]) {
        extern void SGCheckSingButton(SGRSingButton *);
        HarnessWhen(@"active Sing button", ^BOOL {
            return button.window.windowScene != nil && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{ SGCheckSingButton(button); });
    }
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"panel"]) {
        HarnessWhen(@"attached Sing button", ^BOOL { return button.window.windowScene != nil; }, ^{
            [button performSelector:@selector(showPanel)];
        });
    }
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGHarnessDelegate.class));
    }
}
