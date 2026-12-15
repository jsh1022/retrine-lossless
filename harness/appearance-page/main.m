// Mod Settings > Appearance as App/Pages.m builds it, with the real rows of either look's accent
// (Native/Appearance/AppearanceSettings.m, Redesigned/Kit/SGRAppearanceSettings.m), the font rows and their import
// (Shared/Fonts/FontImport.m) and the Settings/ framework, stubs.m for the hooks. The launch line sets the keys up
// and then plays actions, one every 0.9 s from 1 s in; screenshot after.
//
//     ./build.sh && xcrun simctl install <udid> build/AppearancePageHarness.app
//     xcrun simctl launch --console-pty <udid> com.vojta.appearancepageharness [setup...] [action...]
//
// Setup: keep (the stored settings stay; otherwise every spotifyglass.accent / .redesign.accent / .font key is
// cleared first), redesign (the redesign's rows), accent=<hex|-1>, raccent=<hex|-1>, font=<n>.
// Actions: open=<section>.<row> (the row's menu opened as a tap does), menu=<section>.<row>:<n> (its nth item
// picked), select=<section>.<row> (a tap on the row), color=<hex> (the open picker moved there), confirm (its
// checkmark), close (the sheet dismissed without it), import=<path,path> (those files handed to the font import as
// Files would), dismiss (whatever is presented goes), dump (the stored keys and every row with what it reads).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-wait.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
<<<<<<< HEAD
#import "Shared/Fonts/Fonts.h"

=======
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Pages/Pages.h"
#import "Redesigned/ContextMenu/MenuLayout.h"
#import "Shared/Fonts/Fonts.h"

@protocol SPTPageController <NSObject>
- (NSString *)spt_pageIdentifier;
- (NSURL *)spt_pageURI;
@end

@interface _TtC28ContainerUI_NavigationBarKit15SPNavigationBar : UINavigationBar
@property BOOL unknownContent;
@end
@implementation _TtC28ContainerUI_NavigationBarKit15SPNavigationBar
- (NSArray *)subviews {
    if (!_unknownContent) return super.subviews;
    NSMutableArray *views = super.subviews.mutableCopy;
    for (UIView *v in super.subviews)
        if ([v isKindOfClass:NSClassFromString(@"_UINavigationBarContentView")]) [views removeObjectIdenticalTo:v];
    return views;
}
@end
@interface SPNavigationController : UINavigationController @end
@implementation SPNavigationController @end
@interface SPTArtistAboutViewController : UIViewController @end
@implementation SPTArtistAboutViewController @end

@interface VisibilityPage : UIViewController @end
@implementation VisibilityPage
- (NSURL *)URI { return [NSURL URLWithString:@"spotify:internal:playlists:edit-profile-visibility"]; }
@end

__attribute__((objc_runtime_name("Creator_ReleasesPageImpl.ReleasesViewController")))
@interface ReleasesPage : UIViewController @end
@implementation ReleasesPage @end

__attribute__((objc_runtime_name("Campfire_ChatPageImpl.ChatPageViewController")))
@interface ChatPage : UIViewController @end
@implementation ChatPage @end
@interface _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController : UIViewController @end
@implementation _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController @end
@interface _TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer : UIView @end
@implementation _TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer @end

static __weak UIView *barCard;
static CGFloat barShift;
UIView *SGRInlineGlassSource(CGFloat *shift) {
    *shift = barShift;
    return barShift ? barCard : nil;
}
CGRect SGRLegacyNowPlayingTouchRect(UIView *host) { return [barCard convertRect:barCard.bounds toView:host]; }

>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
static void findViews(UIView *root, Class kind, NSMutableArray *found) {
    if ([root isKindOfClass:kind]) [found addObject:root];
    for (UIView *sub in root.subviews) findViews(sub, kind, found);
}

static UIView *legacyBarFixture(NSString *name, CGRect frame) {
    Class cls = NSClassFromString(name);
    if (!cls) {
        cls = objc_allocateClassPair(UIView.class, name.UTF8String, 0);
        objc_registerClassPair(cls);
    }
    return [[cls alloc] initWithFrame:frame];
}

static NSInteger hex(NSString *text) {
    return [text isEqualToString:@"-1"] ? -1 : (NSInteger)strtol(text.UTF8String, NULL, 16);
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

@implementation AppDelegate

// Exercise the production look-specific sections and the shared font controls.
- (UIViewController *)appearancePage {
    NSArray *sections = SGFlag(SGKeyRedesign, NO) ? SGRAppearanceSections() : SGNativeAppearanceSections();
    return [[SGModPage alloc] initWithTitle:@"Appearance" intro:SGRestartNote
        sections:[sections arrayByAddingObject:SGSection(@"Font & app icon", SGAppFontRows())] footer:nil];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    // The family grouping the font import goes by: one shared name passes, a mix, a missing name or no face does not.
    if (![SGFontSingleFamily(@[@"Inter", @"Inter", @"Inter"]) isEqualToString:@"Inter"]) HARNESS_FAIL(@"one family");
    if (![SGFontSingleFamily(@[@"Inter"]) isEqualToString:@"Inter"]) HARNESS_FAIL(@"one face");
    if (SGFontSingleFamily(@[@"Inter", @"Lato"])) HARNESS_FAIL(@"two families");
    if (SGFontSingleFamily(@[@"Inter", @""])) HARNESS_FAIL(@"a face without a family");
    if (SGFontSingleFamily(@[])) HARNESS_FAIL(@"no faces");
    NSLog(@"[harness] family grouping ok");
    if (![args containsObject:@"keep"]) {
        for (NSString *key in store.dictionaryRepresentation.allKeys) {
            if ([key hasPrefix:@"spotifyglass.accent"] || [key hasPrefix:@"spotifyglass.redesign.accent"] || [key hasPrefix:@"spotifyglass.font"] ||
                [key isEqualToString:SGKeyRedesign]) [store removeObjectForKey:key];
        }
    }
    NSMutableArray<NSString *> *actions = [NSMutableArray array];
    for (NSString *arg in [args subarrayWithRange:NSMakeRange(1, args.count - 1)]) {
        if ([arg isEqualToString:@"redesign"]) SGSetEnabled(SGKeyRedesign, YES);
        else if ([arg hasPrefix:@"accent="]) SGSetInt(SGKeyAccent, hex([arg substringFromIndex:7]));
        else if ([arg hasPrefix:@"raccent="]) SGSetInt(SGRKeyAccent, hex([arg substringFromIndex:8]));
        else if ([arg hasPrefix:@"font="]) SGSetInt(SGKeyAppFont, [arg substringFromIndex:5].integerValue);
        else if (![arg isEqualToString:@"keep"]) [actions addObject:arg];
    }

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.nav = [[UINavigationController alloc] initWithRootViewController:[self appearancePage]];
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
<<<<<<< HEAD
=======
    if ([args containsObject:@"header-back"]) {
        extern void HarnessCheckBackButton(UIView *);
        HarnessCheckBackButton(self.nav.view);
        puts("PASS legacy header back button");
        exit(0);
    }
    if ([args containsObject:@"floating-bar"]) {
        UIViewController *other = [UIViewController new];
        UINavigationController *nav = [[SPNavigationController alloc] initWithNavigationBarClass:_TtC28ContainerUI_NavigationBarKit15SPNavigationBar.class toolbarClass:nil];
        [nav setViewControllers:@[[SPTArtistAboutViewController new]]];
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        nav.navigationBar.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        self.window.rootViewController = nav;
        HarnessWhen(@"navigation bar mounted", ^BOOL { return nav.navigationBar.window.windowScene != nil; }, ^{
            [nav.view layoutIfNeeded];
            [nav.navigationBar layoutSubviews];
            NSMutableArray *rootContents = [NSMutableArray array];
            findViews(nav.navigationBar, NSClassFromString(@"_UINavigationBarContentView"), rootContents);
            HARNESS_CHECK(rootContents.count && nav.navigationBar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
            for (UIView *content in rootContents)
                for (UIView *v in content.subviews) HARNESS_CHECK(!SGRIsGlassShape(v.subviews.firstObject));
            [nav setViewControllers:@[other]];
            [nav pushViewController:[self appearancePage] animated:NO];
            [nav.view layoutIfNeeded];
            HARNESS_CHECK(nav.navigationBar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
            _TtC28ContainerUI_NavigationBarKit15SPNavigationBar *barView = (id)nav.navigationBar;
            UIView *background = nil;
            for (UIView *v in barView.subviews) if ([v isKindOfClass:NSClassFromString(@"_UIBarBackground")]) background = v;
            HARNESS_CHECK(background);
            UIView *content = legacyBarFixture(@"_UINavigationBarContentView", barView.bounds);
            UIView *title = legacyBarFixture(@"_UINavigationBarTitleControl", CGRectMake(80, 0, 26, 44));
            UIView *stack = legacyBarFixture(@"_UIButtonBarStackView", CGRectMake(0, 0, 44, 44));
            [stack addSubview:[[UIButton alloc] initWithFrame:stack.bounds]];
            [content addSubview:stack];
            [content addSubview:title];
            [barView addSubview:content];
            [content layoutSubviews];
            NSMutableArray *holders = [NSMutableArray array];
            for (UIView *v in content.subviews)
                if (SGRIsGlassShape(v.subviews.firstObject)) [holders addObject:v];
            HARNESS_CHECK(holders.count == 2 && background.layer.mask);
            UIViewController *about = [SPTArtistAboutViewController new];
            about.title = @"About";
            [nav pushViewController:about animated:NO];
            UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:barView.bounds];
            toolbar.items = @[[[UIBarButtonItem alloc] initWithTitle:@"Back" style:UIBarButtonItemStylePlain target:nil action:nil]];
            [about.view addSubview:toolbar];
            [toolbar layoutIfNeeded];
            NSMutableArray *buttons = [NSMutableArray array];
            findViews(toolbar, NSClassFromString(@"_UIButtonBarButton"), buttons);
            UIView *back = buttons.firstObject;
            HARNESS_CHECK(back);
            [content addSubview:back];
            back.frame = CGRectMake(5, 0, 60, 44);
            [content insertSubview:title atIndex:0];
            [content layoutSubviews];
            HARNESS_CHECK(content.subviews.count >= 6);
            UIView *backPlate = content.subviews[2];
            HARNESS_CHECK(SGRIsGlassShape(backPlate.subviews.firstObject) &&
                          CGSizeEqualToSize(backPlate.bounds.size, CGSizeMake(MAX(44, back.bounds.size.width), 44)) &&
                          fabs(backPlate.center.x - back.center.x) <= 0.5 && fabs(backPlate.center.y - back.center.y) <= 0.5);
            for (UIView *holder in holders) HARNESS_CHECK([content.subviews indexOfObject:holder] < 3);
            title.frame = CGRectMake(90, 0, 120, 44);
            [title layoutSubviews];
            UIView *titlePlate = content.subviews.firstObject;
            HARNESS_CHECK(CGRectEqualToRect(titlePlate.frame, CGRectMake(78, 0, 144, 44)));
            title.hidden = YES;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[2].subviews.firstObject));
            back.hidden = YES;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[1].subviews.firstObject));
            back.hidden = NO;
            CGRect buttonFrame = back.frame;
            back.frame = CGRectZero;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[1].subviews.firstObject));
            back.frame = buttonFrame;
            [content removeFromSuperview];
            barView.unknownContent = YES;
            [barView layoutSubviews];
            HARNESS_CHECK(!background.layer.mask);
            barView.unknownContent = NO;
            [barView addSubview:content];
            [content layoutSubviews];
            HARNESS_CHECK(background.layer.mask);
            NSArray *remaining = [content.subviews subarrayWithRange:NSMakeRange(0, 2)];
            [nav popToRootViewControllerAnimated:NO];
            [nav.view layoutIfNeeded];
            [barView layoutSubviews];
            for (UIView *holder in remaining) HARNESS_CHECK(!holder.superview);
            HARNESS_CHECK(!background.layer.mask && barView.overrideUserInterfaceStyle == UIUserInterfaceStyleLight);
            HARNESS_CHECK(nav.topViewController == other && nav.navigationBar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
            if (SGUseLegacyGlass()) {
                puts("PASS legacy page bar plates, late title and pop cleanup");
                exit(0);
            }
            [nav pushViewController:[VisibilityPage new] animated:NO];
            [nav.view layoutIfNeeded];
            HARNESS_CHECK(nav.navigationBar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            extern void HarnessSecondarySurfaces(UINavigationController *, UIViewController *);
            HarnessSecondarySurfaces(nav, nav.topViewController);
            ReleasesPage *releases = [ReleasesPage new];
            [nav pushViewController:releases animated:NO];
            [nav.view layoutIfNeeded];
            CGRect original = CGRectMake(0, 140, releases.view.bounds.size.width, 400);
            UIScrollView *list = [[UIScrollView alloc] initWithFrame:original];
            list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
            list.accessibilityIdentifier = @"Releases.Page.CollectionView";
            list.contentSize = CGSizeMake(original.size.width, 1600);
            [releases.view addSubview:list];
            list.contentOffset = CGPointMake(0, 190);
            [releases viewDidLayoutSubviews];
            HARNESS_CHECK(list.frame.origin.y == 0 && list.contentOffset.y == 50 && list.contentInset.top == 140);
            list.frame = original;
            [releases viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(list.frame) == 540 && list.contentOffset.y == 50 && list.contentInset.top == 140);
            ChatPage *chat = [ChatPage new];
            [nav pushViewController:chat animated:NO];
            [nav.view layoutIfNeeded];
            UIView *composer = [[_TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer alloc]
                initWithFrame:CGRectMake(0, 200, 320, 52)];
            [chat.view addSubview:composer];
            UITextField *field = [[UITextField alloc] initWithFrame:composer.bounds];
            field.accessibilityIdentifier = @"Components.UI.MessageComposeView.inputField";
            [composer addSubview:field];
            UIViewController *bar = [_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController new];
            [chat.view addSubview:bar.view];
            bar.view.frame = CGRectMake(0, 252, 320, 56);
            barCard = bar.view;
            [chat viewDidLayoutSubviews];
            barShift = 48;
            bar.view.transform = CGAffineTransformMakeTranslation(0, barShift);
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 300);
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 300);
            barShift = 0;
            bar.view.transform = CGAffineTransformIdentity;
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 252);
            puts("PASS settings navigation restores the next page's appearance");
            exit(0);
        });
        return YES;
    }
    if ([[store stringForKey:@"harness.scene"] isEqual:@"appearance"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkAppearance:nativeCheck]; });
        return YES;
    }
    if ([actions containsObject:@"menu-editor"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkMenuEditor]; });
        return YES;
    }
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3

    [actions enumerateObjectsUsingBlock:^(NSString *action, NSUInteger i, BOOL *stop) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((1 + 0.9 * i) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[harness] %@", action);
            [self run:action];
        });
    }];
    return YES;
}

- (UITableView *)table {
    return ((UITableViewController *)self.nav.topViewController).tableView;
}

- (NSIndexPath *)pathFrom:(NSString *)text {
    NSArray<NSString *> *at = [text componentsSeparatedByString:@"."];
    return [NSIndexPath indexPathForRow:at[1].integerValue inSection:at[0].integerValue];
}

- (UIButton *)buttonAt:(NSString *)text {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    findViews([self.table cellForRowAtIndexPath:[self pathFrom:text]], UIButton.class, buttons);
    return buttons.firstObject;
}

- (UIColorPickerViewController *)picker {
    UINavigationController *sheet = (UINavigationController *)self.nav.presentedViewController;
    return [sheet isKindOfClass:UINavigationController.class] ? (UIColorPickerViewController *)sheet.viewControllers.firstObject : nil;
}

- (void)run:(NSString *)action {
    NSArray<NSString *> *parts = [action componentsSeparatedByString:@"="];
    NSString *verb = parts.firstObject, *value = parts.count > 1 ? parts[1] : @"";
    UITableView *table = self.table;
    if ([verb isEqualToString:@"open"]) {
        UIButton *button = [self buttonAt:value];
        if (@available(iOS 17.4, *)) [button performPrimaryAction];
    } else if ([verb isEqualToString:@"menu"]) {
        NSArray<NSString *> *at = [value componentsSeparatedByString:@":"];
        UIButton *button = [self buttonAt:at[0]];
        UIAction *item = (UIAction *)button.menu.children[(NSUInteger)at[1].integerValue];
        NSLog(@"[harness] menu offers %@, picking %@", [[button.menu.children valueForKey:@"title"] componentsJoinedByString:@" / "], item.title);
        [item performWithSender:button target:nil];
    } else if ([verb isEqualToString:@"select"]) {
        [table.delegate tableView:table didSelectRowAtIndexPath:[self pathFrom:value]];
    } else if ([verb isEqualToString:@"color"]) {
        self.picker.selectedColor = SGColorRGB(hex(value));
    } else if ([verb isEqualToString:@"confirm"]) {
        UIBarButtonItem *done = self.picker.navigationItem.rightBarButtonItem;
        NSLog(@"[harness] the sheet's bar: left %@, right %@", self.picker.navigationItem.leftBarButtonItems, done);
        [UIApplication.sharedApplication sendAction:done.action to:done.target from:done forEvent:nil];
    } else if ([verb isEqualToString:@"close"]) {
        UIBarButtonItem *close = self.picker.navigationItem.leftBarButtonItem;
        [UIApplication.sharedApplication sendAction:close.action to:close.target from:close forEvent:nil];
    } else if ([verb isEqualToString:@"dismiss"]) {
        [self.nav dismissViewControllerAnimated:YES completion:nil];
    } else if ([verb isEqualToString:@"import"]) {
        id picker = [NSClassFromString(@"SGFontPicker") new];
        NSMutableArray<NSURL *> *urls = [NSMutableArray array];
        for (NSString *path in [value componentsSeparatedByString:@","]) [urls addObject:[NSURL fileURLWithPath:path]];
        [picker documentPicker:[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFont] asCopy:YES] didPickDocumentsAtURLs:urls];
    } else if ([verb isEqualToString:@"delete"]) {
        UIContextualAction *action = [table.delegate tableView:table trailingSwipeActionsConfigurationForRowAtIndexPath:[self pathFrom:value]].actions.firstObject;
        NSLog(@"[harness] swipe on %@ offers %@", value, action.title ?: @"nothing");
        if (action) action.handler(action, [UIView new], ^(BOOL done) {});
    } else if ([verb isEqualToString:@"dump"]) {
        NSDictionary *all = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        for (NSString *key in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if ([key hasPrefix:@"spotifyglass.accent"] || [key hasPrefix:@"spotifyglass.redesign.accent"] || [key hasPrefix:@"spotifyglass.font"])
                NSLog(@"[harness] stored %@ = %@", key, [all[key] isKindOfClass:NSNumber.class] && [all[key] integerValue] >= 0 ? [NSString stringWithFormat:@"%06lX", (long)[all[key] integerValue]] : all[key]);
        }
        NSLog(@"[harness] in effect: native #%06lX, redesign #%06lX", (long)SGAccentRGB(), (long)SGRAccentRGB());
        // What Fonts.x's launch would get: the file registered again, and a font made from its name.
        NSString *name = SGRegisterCustomFont();
        NSLog(@"[harness] the launch registers %@, which makes %@", name, name ? [UIFont fontWithName:name size:13] : nil);
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
                NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                findViews(cell.accessoryView, UILabel.class, labels);
                UIButton *button = [self buttonAt:[NSString stringWithFormat:@"%ld.%ld", (long)section, (long)row]];
                NSString *reads = button ? [NSString stringWithFormat:@"menu \"%@\" (VoiceOver: %@, %@)", button.configuration.attributedTitle.string, button.accessibilityLabel, button.accessibilityValue]
                                         : labels.firstObject.text;
                [rows addObject:[NSString stringWithFormat:@"%@ [%@]", [(UIListContentConfiguration *)cell.contentConfiguration text], reads ?: @""]];
            }
            NSLog(@"[harness] section %ld: %@", (long)section, [rows componentsJoinedByString:@", "]);
        }
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
