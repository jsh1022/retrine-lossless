// Scene-only backgrounding (ink sampler, download mirror/glyph, Sing button) and first-reveal
// non-animated spinner sync on real production classes inside a Mac Catalyst UIApplication.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRBackdropInk.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRDownload.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Lyrics/SGRSingButton.h"
#import "Shared/Sing/Sing.h"
#import "../harness-fail.h"
#import "../harness-wait.h"

NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"SGRPlayerVisibilityDidChangeNotification";
NSString *const SGSingChangedNotification = @"SGSingChangedNotification";
NSString *const SGRAlbumQueueDidChangeNotification = @"SGRAlbumQueueDidChangeNotification";

static SGSingState sg_mockSingState = SGSingStateOff;
static double sg_mockSingProgress = 0;
static CGRect sg_mockSettledRect;

UIColor *SGRAccentColor(void) { return UIColor.systemGreenColor; }
CGRect SGRSettledPlayerRect(UIWindow *window) { return sg_mockSettledRect; }
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
BOOL SGRAlbumQueueCanToggle(void) { return NO; }
BOOL SGRAlbumQueueHasTrack(NSString *uri) { return NO; }
void SGRAlbumQueueToggle(void) {}
void SGAlbumQueueMarkSource(UIView *source) {}
void SGRHeaderInfoNotifyVisibility(UIView *view) {}
UIView *SGRHeaderInfoPinnedMore(UIView *page) { return nil; }
void SGRHeaderInfoSetPinnedMore(UIView *page, UIView *button) {}
UIView *SGRAlbumHeaderAnchor(UIView *view) { return nil; }
void SGRShowCoverViewer(UIImage *image, UIView *source) {}
BOOL SGUseRollingDigits(void) { return NO; }
void SGRInstallRollingDigits(UILabel *label) {}
void SGRRefreshRollingDigits(UILabel *label) {}
void SGRRemoveRollingDigits(UILabel *label) {}
BOOL SGRRollingDigitsWatched(UILabel *label) { return NO; }
void SGRRollingDigitsTextChanged(UILabel *label) {}
void SGRRollingDigitsMovedToWindow(UILabel *label) {}
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory cap) {
    return [UIFont systemFontOfSize:15 weight:weight];
}
UIFont *SGMonospacedDigitsFont(UIFont *font) { return font; }
@interface SGRHeaderInfo : UIView
@end
@implementation SGRHeaderInfo
@end
UIViewController *SGTopController(void) { return nil; }
BOOL SGRShowAlbumCover(void) { return NO; }
UIImage *SGAlbumCoverForURI(NSString *uri) { return nil; }
BOOL SGRRefinementsEnabled(void) { return NO; }
BOOL SGRRefinementsHide(NSString *key) { return NO; }

SGSingState SGSingCurrentState(void) { return sg_mockSingState; }
NSString *SGSingStatusText(void) { return @"Status"; }
NSString *SGSingStatusDetail(void) { return @"Detail"; }
NSString *SGSingMissing(void) { return @"Missing"; }
BOOL SGSingOn(void) { return sg_mockSingState >= SGSingStatePreparing; }
void SGSetSingOn(BOOL on) { sg_mockSingState = on ? SGSingStateSinging : SGSingStateOff; }
float SGSingLevel(void) { return 0.5f; }
void SGSetSingLevel(float level) {}
NSString *SGSingLevelText(double level) { return @"50%"; }
double SGSingModelProgress(void) { return sg_mockSingProgress; }
BOOL SGSingModelWaitingForNetwork(void) { return NO; }
NSString *SGSingModelSizeText(void) { return @"200 MB"; }
NSString *SGSingModelError(void) { return nil; }
void SGSingDownloadModel(void) {}
void SGSingCancelModelDownload(void) {}

@interface InkSourceView : UIView
@property (nonatomic) NSUInteger draws;
@end

@implementation InkSourceView
- (BOOL)drawViewHierarchyInRect:(CGRect)rect afterScreenUpdates:(BOOL)afterUpdates {
    _draws++;
    [UIColor.systemBlueColor setFill];
    UIRectFill(rect);
    return YES;
}
@end

static void spin(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void checkInkSamplerSceneBackground(UIWindow *window) {
    UIWindowScene *scene = window.windowScene;
    HARNESS_CHECK(scene != nil);
    InkSourceView *source = [[InkSourceView alloc] initWithFrame:CGRectMake(0, 0, 120, 120)];
    [window.rootViewController.view addSubview:source];
    SGRBackdropInkSetSource(source, YES);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
    while (source.draws == 0 && deadline.timeIntervalSinceNow > 0) spin(0.02);
    HARNESS_CHECK(source.draws >= 1);

    // Owning scene backgrounds while app remains UIApplicationStateActive: sampler must stop.
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:scene];
    HARNESS_CHECK(UIApplication.sharedApplication.applicationState == UIApplicationStateActive);
    NSUInteger drawsAtBackground = source.draws;
    SGRBackdropInkSetSource(source, YES);
    SGRBackdropInkFollow(0);
    spin(0.35);
    HARNESS_CHECK(source.draws == drawsAtBackground);

    // Owning scene returns: sampler resumes drawing.
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:scene];
    SGRBackdropInkSetSource(source, YES);
    deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
    while (source.draws == drawsAtBackground && deadline.timeIntervalSinceNow > 0) spin(0.02);
    HARNESS_CHECK(source.draws > drawsAtBackground);

    SGRBackdropInkSetSource(nil, NO);
    [source removeFromSuperview];
}

static void checkDownloadMirrorAndGlyph(UIWindow *window) {
    sg_mockSettledRect = CGRectNull;
    UIWindowScene *scene = window.windowScene;
    UIView *root = window.rootViewController.view;
    UIButton *source = [UIButton buttonWithType:UIButtonTypeSystem];
    source.frame = CGRectMake(0, 0, 44, 44);
    source.accessibilityIdentifier = @"DownloadButton.Granular.Waiting";
    SGRMirrorButton *mirror = [[SGRMirrorButton alloc] initWithFrame:CGRectMake(20, 20, 48, 48)];
    [root addSubview:mirror];
    [mirror feedFrom:source];
    [mirror layoutIfNeeded];

    SGRDownloadGlyph *glyph = [mirror valueForKey:@"download"];
    CAShapeLayer *arc = [glyph valueForKey:@"arc"];
    UIView *ring = [glyph valueForKey:@"ring"];
    UIImageView *symbol = [glyph valueForKey:@"symbol"];
    HARNESS_CHECK(glyph && glyph.state == SGRDownloadWaiting);
    HARNESS_CHECK([arc animationForKey:@"sgr.spin"] != nil);
    HARNESS_CHECK(!ring.hidden && symbol.hidden);
    HARNESS_CHECK([[mirror valueForKey:@"downloadTimer"] isValid]);

    // A1 + A4: scene-only background stops spinner & timer; completion while hidden snaps on scene return.
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:scene];
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"]);
    HARNESS_CHECK(![mirror valueForKey:@"downloadTimer"]);
    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloaded";
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:scene];
    HARNESS_CHECK(glyph.state == SGRDownloadDownloaded);
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"] && ![arc animationForKey:@"sgr.close"]);
    HARNESS_CHECK(![[glyph valueForKey:@"pendingSwap"] boolValue]);
    HARNESS_CHECK(ring.hidden && !symbol.hidden && symbol.alpha == 1);

    // A4: waiting download completing while app resigned snaps without 220ms ring-close or stale spin.
    source.accessibilityIdentifier = @"DownloadButton.Granular.Waiting";
    [mirror feedFrom:source];
    HARNESS_CHECK(glyph.state == SGRDownloadWaiting && [arc animationForKey:@"sgr.spin"] != nil);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"]);
    HARNESS_CHECK(![mirror valueForKey:@"downloadTimer"]);
    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloaded";
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(glyph.state == SGRDownloadDownloaded);
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"] && ![arc animationForKey:@"sgr.close"]);
    HARNESS_CHECK(![[glyph valueForKey:@"pendingSwap"] boolValue]);
    HARNESS_CHECK(ring.hidden && !symbol.hidden && symbol.alpha == 1);

    // Still-waiting download across lock restores sgr.spin on reveal.
    source.accessibilityIdentifier = @"DownloadButton.Granular.Waiting";
    [mirror feedFrom:source];
    HARNESS_CHECK([arc animationForKey:@"sgr.spin"] != nil);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(glyph.state == SGRDownloadWaiting && [arc animationForKey:@"sgr.spin"] != nil);

    // A4 round 2: mounted-but-covered mirror completing while locked must not restart rotation on unlock;
    // revealing the mirror later must show Completed without a transition.
    sg_mockSettledRect = window.bounds;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(![mirror valueForKey:@"downloadTimer"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"]);
    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloaded";
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"]);
    HARNESS_CHECK(![mirror valueForKey:@"downloadTimer"]);
    sg_mockSettledRect = CGRectNull;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(glyph.state == SGRDownloadDownloaded);
    HARNESS_CHECK(![arc animationForKey:@"sgr.spin"] && ![arc animationForKey:@"sgr.close"]);
    HARNESS_CHECK(![[glyph valueForKey:@"pendingSwap"] boolValue]);
    HARNESS_CHECK(ring.hidden && !symbol.hidden && symbol.alpha == 1);

    [mirror feedFrom:nil];
    [mirror removeFromSuperview];
}

static void checkSingButton(UIWindow *window) {
    UIWindowScene *scene = window.windowScene;
    UIView *root = window.rootViewController.view;
    BOOL reduced = UIAccessibilityIsReduceMotionEnabled();
    sg_mockSingState = SGSingStatePreparing;
    SGRSingButton *sing = [[SGRSingButton alloc] initWithFrame:CGRectMake(100, 260, 44, 44)];
    [root addSubview:sing];
    [sing layoutIfNeeded];

    CAShapeLayer *ring = [sing valueForKey:@"ring"];
    HARNESS_CHECK(ring.opacity == 1);
    if (!reduced) HARNESS_CHECK([ring animationForKey:@"turn"] != nil);

    // A1 + A4: scene-only background stops turning; completion while backgrounded snaps without opacity fade.
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:scene];
    HARNESS_CHECK(![ring animationForKey:@"turn"]);
    sg_mockSingState = SGSingStateSinging;
    [NSNotificationCenter.defaultCenter postNotificationName:SGSingChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:scene];
    HARNESS_CHECK(ring.opacity == 0);
    HARNESS_CHECK(![ring animationForKey:@"turn"] && ![ring animationForKey:@"opacity"]);

    // Still-preparing across resign/activate restores turning ring on reveal.
    sg_mockSingState = SGSingStatePreparing;
    [NSNotificationCenter.defaultCenter postNotificationName:SGSingChangedNotification object:nil];
    HARNESS_CHECK(ring.opacity == 1);
    if (!reduced) HARNESS_CHECK([ring animationForKey:@"turn"] != nil);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(![ring animationForKey:@"turn"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(ring.opacity == 1);
    if (!reduced) HARNESS_CHECK([ring animationForKey:@"turn"] != nil);

    // A4 cross note: held slider + resign dismisses panel; TouchCancel (letPanelGo) while inactive schedules no timer.
    [sing performSelector:@selector(showPanel)];
    HARNESS_CHECK([[sing valueForKey:@"panelShown"] boolValue] && [[sing valueForKey:@"hide"] isValid]);
    [sing performSelector:@selector(holdPanel)];
    HARNESS_CHECK([[sing valueForKey:@"panelShown"] boolValue] && ![sing valueForKey:@"hide"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(![[sing valueForKey:@"panelShown"] boolValue] && ![sing valueForKey:@"hide"]);
    [sing performSelector:@selector(letPanelGo)];
    HARNESS_CHECK(![sing valueForKey:@"hide"] && ![[sing valueForKey:@"panelShown"] boolValue]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];

    [sing removeFromSuperview];
}

@interface SceneSpinnerAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SceneSpinnerAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    __weak SceneSpinnerAppDelegate *weakSelf = self;
    HarnessWhen(@"active window scene", ^BOOL {
        return weakSelf.window.windowScene != nil &&
            UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    }, ^{
        checkInkSamplerSceneBackground(weakSelf.window);
        checkDownloadMirrorAndGlyph(weakSelf.window);
        checkSingButton(weakSelf.window);
        puts("PASS scene-only ink sampler, download mirror/glyph reveal, and Sing button reveal/timer");
        fflush(stdout);
        exit(0);
    });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SceneSpinnerAppDelegate.class));
    }
}
