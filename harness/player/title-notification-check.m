// Drive the production controller through notifications, observing its labels and controls.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "title-notification-stubs.h"
#import "landscape-lifecycle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

@interface SGRLandscapeLyricsController : UIViewController
- (void)setControlsShown:(BOOL)shown;
@end

static int failed, checked;
static SGRLandscapeLyricsController *screen;

static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
    checked++;
    if (!ok) failed++;
}
// KVC "title" resolves UIViewController.title rather than the displayed label.
static id field(NSString *name) {
    Ivar ivar = class_getInstanceVariable(SGRLandscapeLyricsController.class,
                                        [@"_" stringByAppendingString:name].UTF8String);
    if (!ivar) {
        fprintf(stderr, "FAIL missing display field %s\n", name.UTF8String);
        exit(1);
    }
    return object_getIvar(screen, ivar);
}
static void controlsShown(BOOL shown) {
    check(((UIView *)field(@"controls")).alpha == (shown ? 1 : 0),
          shown ? @"title delivery leaves controls visible" : @"title delivery does not reveal hidden controls");
}
static void textIs(NSString *title, NSString *artist, NSString *context) {
    SGMarqueeLabel *titleLabel = field(@"title"), *artistLabel = field(@"artist");
    check([titleLabel.text isEqual:title] && [artistLabel.text isEqual:artist], context);
    check([titleLabel.accessibilityLabel isEqual:title] && [artistLabel.accessibilityLabel isEqual:artist],
          [context stringByAppendingString:@" (accessibility)"]);
}
static void post(NSNotificationName name, id object) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:object];
}
static void asyncTitle(NSString *track, dispatch_block_t continuation) {
    dispatch_async(dispatch_get_main_queue(), ^{
        post(SGTranslatedTitleDidChangeNotification, track);
        continuation();
    });
}
static void finish(void) {
    [screen setControlsShown:YES];
    __weak id weakScreen = screen, weakTitle = field(@"title");
    // Attach landscape controller to a real window so SGMarqueeLabel installs sg.marquee,
    // then verify app resign and scene-only background pause it and block new animations on track change.
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIWindow *hostWindow = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 844, 390)];
    hostWindow.frame = CGRectMake(0, 0, 844, 390);
    [hostWindow addSubview:screen.view];
    [hostWindow makeKeyAndVisible];
    SGTitleHarnessState(@"spotify:track:longA",
                        @"A very long landscape track title that overflows the landscape column width easily",
                        @"Long Landscape Artist", NO);
    [screen.view layoutIfNeeded];
    SGMarqueeLabel *titleLabel = field(@"title");
    [titleLabel layoutIfNeeded];
    CALayer *titleLayer = titleLabel.subviews.firstObject.layer;
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
              @"active landscape player installs running sg.marquee on long title");
    }
    NSTimer *timer = field(@"rest");
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
        post(event, nil);
        [screen setControlsShown:YES];
        check(!timer.valid && !field(@"rest"), @"inactive controls cannot rearm the rest timer");
        check(![titleLayer animationForKey:@"sg.marquee"] || titleLayer.speed == 0,
              @"inactive landscape player pauses its marquee layer");
        SGTitleHarnessState([event isEqual:UIApplicationWillResignActiveNotification] ? @"spotify:track:longB" : @"spotify:track:longC",
                            [event isEqual:UIApplicationWillResignActiveNotification]
                                ? @"Another very long landscape track title delivered while resigned and locked"
                                : @"Third very long landscape track title delivered while backgrounded",
                            @"Locked Artist", NO);
        [screen.view layoutIfNeeded];
        [titleLabel layoutIfNeeded];
        check(![titleLayer animationForKey:@"sg.marquee"],
              @"track change while inactive installs no sg.marquee animation in landscape player");
        post(UIApplicationDidBecomeActiveNotification, nil);
        [titleLabel layoutIfNeeded];
        timer = field(@"rest");
        check(timer.valid, @"returning to playing lyrics rearms the rest timer");
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
                  @"returning active installs running sg.marquee for latest landscape title");
        }
    }
    if (scene) {
        post(UISceneDidEnterBackgroundNotification, scene);
        check(!timer.valid && !field(@"rest"), @"scene-only background stops landscape rest timer");
        check(![titleLayer animationForKey:@"sg.marquee"] || titleLayer.speed == 0,
              @"scene-only background pauses landscape marquee");
        post(UISceneDidActivateNotification, scene);
        [titleLabel layoutIfNeeded];
        timer = field(@"rest");
        check(timer.valid, @"scene activation rearms landscape rest timer");
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
                  @"scene activation resumes landscape marquee");
        }
    }
    [screen.view removeFromSuperview];
    hostWindow.hidden = YES;
    hostWindow = nil;
    check(timer.valid, @"deallocation fixture has an active rest timer");
    screen = nil;
    // UIKit's window detachment hands the controller to autorelease pools that drain on a later run-loop pass.
    HarnessWhen(@"landscape controller and title deallocation", ^BOOL { return weakScreen == nil && weakTitle == nil; }, ^{
        check(weakScreen == nil && weakTitle == nil, @"observers do not retain controller or displayed label");
        check(!timer.valid, @"deallocation invalidates the rest timer");
        check(SGTitleHarnessObserverCount() == 0, @"player-state weak observer released");
        post(SGTranslatedTitleDidChangeNotification, @"B");
        post(SGTitleTranslationSettingsDidChangeNotification, nil);
        printf("landscape title notifications: %d/%d passed\n", checked - failed, checked);
        fflush(stdout);
        exit(failed ? 1 : 0);
    });
}
static void edgeCases(void) {
    for (id uri in @[@"spotify:local:artist:album:song:123", @"spotify:episode:E", @42, NSNull.null]) {
        SGTitleHarnessState(uri == NSNull.null ? nil : uri, @"Local title", @"Local artist", NO);
        post(SGTranslatedTitleDidChangeNotification, @"B");
        post(SGTranslatedTitleDidChangeNotification, nil);
        textIs(@"Local title", @"Local artist", @"non-track metadata survives unrelated completions");
        post(SGTitleTranslationSettingsDidChangeNotification, nil);
        textIs(@"Local title", @"Local artist", @"settings preserve non-track metadata");
    }
    SGTitleHarnessClearState();
    post(SGTranslatedTitleDidChangeNotification, @"B");
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Local title", @"Local artist", @"no player state leaves displayed metadata intact");
    SGTitleHarnessState(@"spotify:track:B", @"Song B", @"Artist B", NO);
    finish();
}
static void settingsAndPause(void) {
    SGTitleHarnessUseTranslations(NO);
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Song B", @"Artist B", @"settings disable restores original metadata");
    controlsShown(NO);
    SGTitleHarnessUseTranslations(YES);
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"번역 B", @"가수 B", @"settings re-enable restores cached translation");
    controlsShown(NO);
    SGTitleHarnessState(@"spotify:track:B", @"Song B", @"Artist B", YES);
    SGTitleHarnessAnswer(@"B", @"Paused translation", @"Paused artist");
    post(SGTranslatedTitleDidChangeNotification, @"B");
    textIs(@"Paused translation", @"Paused artist", @"paused track receives translated metadata");
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Paused translation", @"Paused artist", @"paused settings retain translated metadata");
    edgeCases();
}
static void afterVisibleCompletion(void) {
    textIs(@"번역 A", @"가수 A", @"asynchronous translation updates displayed metadata");
    controlsShown(YES);
    post(SGTranslatedTitleDidChangeNotification, @"unrelated");
    post(SGTranslatedTitleDidChangeNotification, nil);
    post(SGTranslatedTitleDidChangeNotification, @17);
    textIs(@"번역 A", @"가수 A", @"irrelevant event objects leave metadata intact");
    [screen setControlsShown:NO];
    SGTitleHarnessState([NSURL URLWithString:@"spotify:track:B"], @"Song B", @"Artist B", NO);
    textIs(@"Song B", @"Artist B", @"player-state observer changes to track B");
    SGTitleHarnessAnswer(@"A", @"Stale A", @"Stale artist A");
    asyncTitle(@"A", ^{
        textIs(@"Song B", @"Artist B", @"late previous-track completion cannot replace B");
        controlsShown(NO);
        SGTitleHarnessAnswer(@"B", @"번역 B", @"가수 B");
        asyncTitle(@"B", ^{
            textIs(@"번역 B", @"가수 B", @"current NSURL track receives asynchronous metadata");
            controlsShown(NO);
            settingsAndPause();
        });
    });
}
static void runChecks(void) {
    extern UIImage *SGTitleHarnessArtwork;
    extern NSString *SGTitleHarnessArtworkOwner;
    SGTitleHarnessArtwork = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 8, 8));
    }];
    SGTitleHarnessArtworkOwner = @"spotify:track:A";
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    SGTitleHarnessMissingLines = YES;
    screen = [SGRLandscapeLyricsController new];
    [screen loadViewIfNeeded];
    screen.view.frame = CGRectMake(0, 0, 844, 390);
    [screen.view layoutIfNeeded];
    UIImageView *cover = field(@"cover");
    UIView *disc = field(@"cd");
    HARNESS_CHECK(disc && disc.superview == cover.superview);
    SGTitleHarnessMissingLines = NO;
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    [screen.view layoutIfNeeded];
    HARNESS_CHECK(!disc.superview && CGRectGetWidth(cover.frame) == CGRectGetHeight(cover.frame) &&
                  CGRectGetMaxY(cover.frame) < CGRectGetMinY([field(@"title") frame]));
    UIView *backdrop = field(@"field");
    id oldPixels = backdrop.layer.contents;
    HARNESS_CHECK(cover.image == SGTitleHarnessArtwork && oldPixels);
    // Track change while Kit still holds A's last-published artwork clears landscape cover and field to neutral.
    SGTitleHarnessState(@"spotify:track:pendingB", @"Song Pending B", @"Artist Pending B", NO);
    check(!cover.image && !backdrop.layer.contents && SGRNowPlayingArtwork(NULL, NULL) == SGTitleHarnessArtwork,
          @"skip with delayed B receipt clears landscape cover and field while preserving Kit last-published artwork");
    SGTitleHarnessArtworkOwner = @"spotify:track:pendingB";
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    check(cover.image == SGTitleHarnessArtwork && backdrop.layer.contents != nil,
          @"matching artwork publication restores landscape cover and field");
    SGTitleHarnessArtworkOwner = @"spotify:track:A";
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    oldPixels = backdrop.layer.contents;
    HARNESS_CHECK(cover.image == SGTitleHarnessArtwork && oldPixels);
    SGTitleHarnessArtwork = nil;
    SGTitleHarnessArtworkOwner = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    check(!cover.image && backdrop.layer.contents != oldPixels, @"clearing landscape artwork removes the cover and resets its field");
    textIs(@"Song A", @"Artist A", @"viewDidLoad displays original metadata");
    SGTitleHarnessAnswer(@"A", @"번역 A", @"가수 A");
    textIs(@"Song A", @"Artist A", @"provider answer alone cannot update labels before notification");
    asyncTitle(@"A", ^{ afterVisibleCompletion(); });
}
static void coldPlayerTitle(void) {
    SGTitleHarnessState(@"spotify:track:cold", @"Song - Live", @"Band", NO);
    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = @"now-playing-title-label";
    title.text = @"Song - Live";
    UIView *unit = [UIView new];
    [unit addSubview:title];
    SGRShownTitleWatch(unit);
    HARNESS_CHECK([title.text isEqual:@"Song - Live"]);
    SGTitleHarnessSimplify(YES);
    post(SGSimplifyTitlesDidChangeNotification, nil);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![title.text isEqual:@"Song"]) HARNESS_FAIL(@"Enabling simplification did not refresh the player's title");
        SGTitleHarnessSimplify(NO);
        post(SGSimplifyTitlesDidChangeNotification, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK([title.text isEqual:@"Song - Live"]);
            SGTitleHarnessAnswer(@"cold", @"Translated song", @"Band");
            SGTitleHarnessUseTranslations(YES);
            post(SGTitleTranslationSettingsDidChangeNotification, nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK([title.text isEqual:@"Translated song"]);
                runChecks();
            });
        });
    });
}
@interface SGTitleCheckApp : UIResponder <UIApplicationDelegate>
@end
@implementation SGTitleCheckApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
        fputs("FAIL landscape title checks timed out\n", stderr);
        exit(1);
    });
    return YES;
}
@end
@interface SGTitleCheckScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation SGTitleCheckScene
- (void)sceneDidBecomeActive:(UIScene *)scene {
    if (getenv("LANDSCAPE_DEVICE")) dispatch_async(dispatch_get_main_queue(), ^{ checkLandscapeLifecycle((UIWindowScene *)scene); });
    else dispatch_async(dispatch_get_main_queue(), ^{ coldPlayerTitle(); });
}
@end
int main(int argc, char **argv) {
    if (getenv("LANDSCAPE_DEVICE")) {
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLyricsLandscape:@NO, SGRKeyPlayerLandscape:@NO}
                                                      forName:NSArgumentDomain];
    }
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGTitleCheckApp.class)); }
}
