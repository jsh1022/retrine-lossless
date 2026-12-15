#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Home.h"
#import "harness-fail.h"

void CheckPlayingColour(void (^expect)(UIColor *), void (^scroll)(void));
void CheckRetainedHomeColour(void (^show)(BOOL second), void (^expect)(UIColor *));

BOOL SGRedesignAvailable(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:@"harness.legacy"]; }
SGPaneKind SGGlassPaneKind(void) { return SGRedesignAvailable() ? SGPaneSystem : SGPaneLegacy; }
void SGRedesignForceFlags(NSString *owner, NSDictionary *flags) {}

@interface SGRHomeFeed : NSObject
@end
@implementation SGRHomeFeed
+ (NSArray *)sectionsOf:(id)page items:(NSArray *)items generation:(id)generation {
    return @[@[@"musicPreview"]];
}
@end

@interface _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController : UIViewController <UICollectionViewDelegate>
@end
@implementation _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController
@end
@interface _TtC19Home_FunkisPageImpl20FunkisViewController : UIViewController {
@public UIViewController *contentViewController;
}
@end
@implementation _TtC19Home_FunkisPageImpl20FunkisViewController
@end
@interface FollowingHeader : UIView
@end
@implementation FollowingHeader
@end
@interface _TtC14Home_PillUIKit8PillView : UIView
@end
@implementation _TtC14Home_PillUIKit8PillView
@end
@interface _TtCO22Reprise_LiquidGlassKit11LiquidGlass13ChipGlassView : UIView
@end
@implementation _TtCO22Reprise_LiquidGlassKit11LiquidGlass13ChipGlassView
@end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell
@end
@implementation _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attrs {
    UICollectionViewLayoutAttributes *fit = attrs.copy;
    fit.size = CGSizeMake(attrs.size.width, self.contentView.hidden ? 0 : 84);
    return fit;
}
@end

static void waitFor(NSString *event, BOOL (^ready)(void)) {
    CFTimeInterval deadline = CACurrentMediaTime() + 5;
    while (!ready()) {
        if (CACurrentMediaTime() >= deadline) HARNESS_FAIL(@"%@", event);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .01, true);
    }
}

static UIControl *chip(NSString *identifier) {
    UIControl *control = [UIControl new];
    control.accessibilityIdentifier = identifier;
    UIView *paint = SGRedesignAvailable() ? [_TtCO22Reprise_LiquidGlassKit11LiquidGlass13ChipGlassView new]
                                         : [_TtC14Home_PillUIKit8PillView new];
    paint.accessibilityIdentifier = identifier;
    [control addSubview:paint];
    return control;
}

static void selectChip(UIControl *control, BOOL selected) {
    UIView *paint = control.subviews.firstObject;
    if (SGRedesignAvailable()) paint.hidden = selected;
    else paint.backgroundColor = selected ? UIColor.greenColor : UIColor.darkGrayColor;
}

static UICollectionView *addFeed(_TtC19Home_FunkisPageImpl20FunkisViewController *home, UICollectionViewLayout *layout) {
    _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController *page = [_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController new];
    [home addChildViewController:page];
    page.view.frame = CGRectMake(0, 64, 320, 400);
    [home.view addSubview:page.view];
    [page didMoveToParentViewController:home];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:page.view.bounds collectionViewLayout:layout];
    list.delegate = page;
    [page.view addSubview:list];
    home->contentViewController = page;
    return list;
}

static void check(UIWindow *window) {
    BOOL look = ![NSUserDefaults.standardUserDefaults boolForKey:@"harness.lookOff"];
    _TtC19Home_FunkisPageImpl20FunkisViewController *home = [_TtC19Home_FunkisPageImpl20FunkisViewController new];
    window.rootViewController = home;
    UIView *wrapper = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 64)];
    UIView *header = [[FollowingHeader alloc] initWithFrame:wrapper.bounds];
    UIControl *music = chip(@"home-feed-music-chip"), *following = chip(@"home-feed-music-following-chip");
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[music, following]];
    stack.frame = header.bounds;
    [header addSubview:stack];
    [wrapper addSubview:header];
    [home.view addSubview:wrapper];

    UICollectionView *inactive = addFeed(home, [UICollectionViewFlowLayout new]);
    UICollectionViewLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                heightDimension:[NSCollectionLayoutDimension estimatedDimension:84]];
            return [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
                subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
        }];
    UICollectionView *list = addFeed(home, layout);
    Class cellClass = _TtC12Element_List18CollectionViewCell.class;
    [list registerClass:cellClass forCellWithReuseIdentifier:@"release"];
    UICollectionViewDiffableDataSource *source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:list
        cellProvider:^UICollectionViewCell *(UICollectionView *collection, NSIndexPath *path, id item) {
            return [collection dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
        }];
    NSDiffableDataSourceSnapshot *snapshot = [NSDiffableDataSourceSnapshot new];
    [snapshot appendSectionsWithIdentifiers:@[@0]];
    [snapshot appendItemsWithIdentifiers:@[@"release"]];
    __block BOOL applied = NO;
    [source applySnapshot:snapshot animatingDifferences:YES completion:^{ applied = YES; }];
    waitFor(@"initial snapshot", ^{ return applied; });
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    void (^expectRelease)(BOOL) = ^(BOOL visible) {
        waitFor(visible ? @"Following release not rendered" : @"release not decluttered", ^BOOL{
            [list layoutIfNeeded];
            UICollectionViewLayoutAttributes *attrs = [layout layoutAttributesForItemAtIndexPath:path];
            UICollectionViewCell *release = [list cellForItemAtIndexPath:path];
            if (!visible) return attrs && attrs.size.height == 0;
            return attrs.size.height == 84 && release && !release.contentView.hidden && !release.accessibilityElementsHidden;
        });
    };
    expectRelease(NO);
    selectChip(following, YES);
    [home viewDidLayoutSubviews];
    expectRelease(NO);
    selectChip(music, YES);
    [home viewDidLayoutSubviews];
    expectRelease(look);

    UICollectionViewCell *reuse = [[cellClass alloc] initWithFrame:CGRectMake(0, 0, 320, 84)];
    UIView *element = [UIView new];
    [element addSubview:[UIView new]];
    [reuse.contentView addSubview:element];
    [inactive addSubview:reuse];
    UICollectionViewLayoutAttributes *fit = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
    fit.size = reuse.bounds.size;
    HARNESS_CHECK([reuse preferredLayoutAttributesFittingAttributes:fit].size.height == 0 && reuse.contentView.hidden);
    if (look) {
        [list addSubview:reuse];
        HARNESS_CHECK([reuse preferredLayoutAttributesFittingAttributes:fit].size.height == 84);
        HARNESS_CHECK(!reuse.contentView.hidden && !reuse.accessibilityElementsHidden && !reuse.clipsToBounds);
        [reuse prepareForReuse];
        [inactive addSubview:reuse];
        HARNESS_CHECK([reuse preferredLayoutAttributesFittingAttributes:fit].size.height == 0);
    }
    selectChip(following, NO);
    [home viewDidLayoutSubviews];
    expectRelease(NO);
    selectChip(following, YES);
    [home viewDidLayoutSubviews];
    expectRelease(look);
    UIViewController *originalPage = home->contentViewController;
    home->contentViewController = (UIViewController *)inactive.delegate;
    [home viewDidLayoutSubviews];
    expectRelease(NO);
    home->contentViewController = originalPage;
    [home viewDidLayoutSubviews];
    expectRelease(look);
    selectChip(music, NO);
    [home viewDidLayoutSubviews];
    expectRelease(NO);
    HARNESS_CHECK(source.snapshot.numberOfItems == 1);
    if ([NSUserDefaults.standardUserDefaults boolForKey:SGRKeyHomePlayingColour]) {
        UIView *page = originalPage.view;
        page.accessibilityIdentifier = @"HomePageView-playing";
        [originalPage viewDidLayoutSubviews];
        SGRHomeSetPageTint(UIColor.orangeColor);
        void (^expectTint)(UIColor *) = ^(UIColor *color) {
            CAGradientLayer *gradient = (id)home->contentViewController.view.subviews.firstObject.layer;
            HARNESS_CHECK([gradient isKindOfClass:CAGradientLayer.class]);
            HARNESS_CHECK(CGColorEqualToColor((__bridge CGColorRef)gradient.colors.firstObject, (color ?: UIColor.orangeColor).CGColor));
        };
        CheckPlayingColour(expectTint, ^{
            list.contentOffset = CGPointMake(0, list.contentOffset.y + 1);
            [originalPage viewDidLayoutSubviews];
        });
        UIViewController *secondPage = (UIViewController *)inactive.delegate;
        secondPage.view.accessibilityIdentifier = @"HomePageView-retained";
        CheckRetainedHomeColour(^(BOOL second) {
            originalPage.view.hidden = second;
            secondPage.view.hidden = !second;
            home->contentViewController = second ? secondPage : originalPage;
            [home viewDidLayoutSubviews];
            [home->contentViewController viewDidLayoutSubviews];
        }, expectTint);
    }
    NSLog(@"[harness] PASS Following feed");
    exit(0);
}

@interface FollowingStart : UIViewController
@end
@implementation FollowingStart
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UIWindow *window = self.view.window;
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ check(window); });
}
@end
@interface FollowingDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation FollowingDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [FollowingStart new];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        @try { return UIApplicationMain(argc, argv, nil, NSStringFromClass(FollowingDelegate.class)); }
        @catch (NSException *exception) { HARNESS_FAIL(@"%@", exception); }
    }
}
