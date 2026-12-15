#import <UIKit/UIKit.h>
#import "../harness-fail.h"

static BOOL sg_redesigned = YES;
static BOOL sg_twoColumns = NO;

BOOL SGRedesignedUI(void) { return sg_redesigned; }
BOOL SGRPlayerTwoColumns(void) { return sg_twoColumns; }
void SGRequireClasses(NSArray *classes) {}
void SGLog(NSString *format, ...) {}

@interface _TtC21NowPlaying_ScrollImpl23NPVScrollViewController : UIViewController @end
@implementation _TtC21NowPlaying_ScrollImpl23NPVScrollViewController @end
@interface _TtC21NowPlaying_ScrollImpl28NPVTapToScrollViewController : UIViewController @end
@implementation _TtC21NowPlaying_ScrollImpl28NPVTapToScrollViewController @end
@interface _TtCO17NowPlaying_ECMKit11ProgressBar6Slider : UISlider @end
@implementation _TtCO17NowPlaying_ECMKit11ProgressBar6Slider @end

@interface HarnessCollectionView : UICollectionView
@end
@implementation HarnessCollectionView
@end

@interface CountingCompositionalLayout : UICollectionViewCompositionalLayout
@property (nonatomic) NSUInteger invalidationCount;
@end
@implementation CountingCompositionalLayout
- (void)invalidateLayout {
    self.invalidationCount++;
    [super invalidateLayout];
}
@end

@interface SingleItemSource : NSObject <UICollectionViewDataSource>
@end
@implementation SingleItemSource
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)path {
    return [cv dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    return [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kind forIndexPath:path];
}
@end

static NSCollectionLayoutSection *makeSection(NSCollectionLayoutDimension *headerHeight) {
    NSCollectionLayoutSize *itemSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                      heightDimension:[NSCollectionLayoutDimension absoluteDimension:44]];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:itemSize];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:itemSize subitems:@[item]];
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];

    NSCollectionLayoutSize *headerSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                        heightDimension:headerHeight];
    NSCollectionLayoutBoundarySupplementaryItem *header =
        [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:headerSize
                                                                                 elementKind:UICollectionElementKindSectionHeader
                                                                                   alignment:NSRectAlignmentTop
                                                                              absoluteOffset:CGPointMake(0, 2)];
    header.pinToVisibleBounds = YES;
    header.extendsBoundary = NO;
    header.zIndex = 7;
    header.contentInsets = NSDirectionalEdgeInsetsMake(4, 8, 6, 10);

    NSCollectionLayoutSize *footerSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                        heightDimension:[NSCollectionLayoutDimension absoluteDimension:40]];
    NSCollectionLayoutBoundarySupplementaryItem *footer =
        [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:footerSize
                                                                                 elementKind:UICollectionElementKindSectionFooter
                                                                                   alignment:NSRectAlignmentBottom];
    section.boundarySupplementaryItems = @[header, footer];
    return section;
}

static HarnessCollectionView *makeCollection(CGRect frame, UIUserInterfaceIdiom idiom, UICollectionViewLayout *layout, SingleItemSource *source) {
    HarnessCollectionView *cv = [[HarnessCollectionView alloc] initWithFrame:frame collectionViewLayout:layout];
    cv.traitOverrides.userInterfaceIdiom = idiom;
    [cv updateTraitsIfNeeded];
    [cv registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"cell"];
    [cv registerClass:UICollectionReusableView.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:UICollectionElementKindSectionHeader];
    [cv registerClass:UICollectionReusableView.class forSupplementaryViewOfKind:UICollectionElementKindSectionFooter withReuseIdentifier:UICollectionElementKindSectionFooter];
    cv.dataSource = source;
    return cv;
}

static CGFloat headerHeightOf(UICollectionView *cv) {
    [cv layoutIfNeeded];
    UICollectionViewLayoutAttributes *attrs =
        [cv.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                                                                atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    HARNESS_CHECK(attrs != nil);
    return attrs.frame.size.height;
}

static void checkInitPath(BOOL withConfiguration) {
    SingleItemSource *source = [SingleItemSource new];
    __block NSCollectionLayoutSection *playerSection = nil;
    __block NSCollectionLayoutSection *unrelatedSection = nil;
    UICollectionViewCompositionalLayoutSectionProvider playerProvider = ^NSCollectionLayoutSection *(NSInteger index, id<NSCollectionLayoutEnvironment> env) {
        playerSection = makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
        return playerSection;
    };
    UICollectionViewCompositionalLayoutSectionProvider unrelatedProvider = ^NSCollectionLayoutSection *(NSInteger index, id<NSCollectionLayoutEnvironment> env) {
        unrelatedSection = makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
        return unrelatedSection;
    };

    CountingCompositionalLayout *playerLayout = withConfiguration
        ? [[CountingCompositionalLayout alloc] initWithSectionProvider:playerProvider configuration:[UICollectionViewCompositionalLayoutConfiguration new]]
        : [[CountingCompositionalLayout alloc] initWithSectionProvider:playerProvider];
    CountingCompositionalLayout *unrelatedLayout = withConfiguration
        ? [[CountingCompositionalLayout alloc] initWithSectionProvider:unrelatedProvider configuration:[UICollectionViewCompositionalLayoutConfiguration new]]
        : [[CountingCompositionalLayout alloc] initWithSectionProvider:unrelatedProvider];

    HarnessCollectionView *playerCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, playerLayout, source);
    HarnessCollectionView *unrelatedCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, unrelatedLayout, source);
    unrelatedCV.accessibilityIdentifier = @"unrelated_collection";

    static const CGFloat kHeaderVerticalInsets = 4 + 6;
    // First pass before identifier: both collections stay untouched at 590pt (580pt after contentInsets).
    HARNESS_CHECK(fabs(headerHeightOf(playerCV) - (590 - kHeaderVerticalInsets)) < 0.5);
    HARNESS_CHECK(fabs(headerHeightOf(unrelatedCV) - (590 - kHeaderVerticalInsets)) < 0.5);
    HARNESS_CHECK(fabs(playerSection.boundarySupplementaryItems[0].layoutSize.heightDimension.dimension - 590) < 0.5);

    // Setting the NPV identifier triggers exactly one invalidation and expands ONLY the player's header.
    NSUInteger invalidationsBefore = playerLayout.invalidationCount;
    playerCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    if (playerLayout.invalidationCount != invalidationsBefore + 1) {
        HARNESS_FAIL(@"invalidationCount=%lu (before=%lu, withConfig=%d, headerH=%.1f)",
                     (unsigned long)playerLayout.invalidationCount, (unsigned long)invalidationsBefore, withConfiguration, headerHeightOf(playerCV));
    }
    HARNESS_CHECK(fabs(headerHeightOf(playerCV) - (844 - kHeaderVerticalInsets)) < 0.5);
    HARNESS_CHECK(fabs(headerHeightOf(unrelatedCV) - (590 - kHeaderVerticalInsets)) < 0.5);

    // Source section object returned by Spotify is never mutated in place (copied before editing).
    HARNESS_CHECK(playerSection.boundarySupplementaryItems.count == 2);
    HARNESS_CHECK(fabs(playerSection.boundarySupplementaryItems[0].layoutSize.heightDimension.dimension - 590) < 0.5);
    HARNESS_CHECK(fabs(playerSection.boundarySupplementaryItems[1].layoutSize.heightDimension.dimension - 40) < 0.5);

    // Preserved boundary supplementary item properties (insets, offset, zIndex, alignment, extendsBoundary,
    // pinToVisibleBounds, footer) must match a reference layout constructed directly at 844pt.
    UICollectionViewCompositionalLayout *expectedLayout =
        [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
            return makeSection([NSCollectionLayoutDimension absoluteDimension:844]);
        }];
    HarnessCollectionView *expectedCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, expectedLayout, source);
    [expectedCV layoutIfNeeded];

    UICollectionViewLayoutAttributes *headerAttrs =
        [playerCV.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                                                                      atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UICollectionViewLayoutAttributes *expectedHeaderAttrs =
        [expectedCV.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                                                                        atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UICollectionViewLayoutAttributes *footerAttrs =
        [playerCV.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionFooter
                                                                      atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UICollectionViewLayoutAttributes *expectedFooterAttrs =
        [expectedCV.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionFooter
                                                                        atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    HARNESS_CHECK(headerAttrs != nil && expectedHeaderAttrs != nil && footerAttrs != nil && expectedFooterAttrs != nil);
    HARNESS_CHECK(fabs(headerAttrs.frame.size.height - (844 - kHeaderVerticalInsets)) < 0.5);
    HARNESS_CHECK(fabs(headerAttrs.frame.size.width - expectedHeaderAttrs.frame.size.width) < 0.5);
    HARNESS_CHECK(fabs(headerAttrs.frame.origin.x - expectedHeaderAttrs.frame.origin.x) < 0.5);
    HARNESS_CHECK(fabs(headerAttrs.frame.origin.y - expectedHeaderAttrs.frame.origin.y) < 0.5);
    HARNESS_CHECK(headerAttrs.zIndex == expectedHeaderAttrs.zIndex);
    HARNESS_CHECK(CGRectEqualToRect(footerAttrs.frame, expectedFooterAttrs.frame));

    // Repeated layout passes do not loop invalidation.
    NSUInteger settledInvalidations = playerLayout.invalidationCount;
    [playerCV setNeedsLayout];
    [playerCV layoutIfNeeded];
    HARNESS_CHECK(playerLayout.invalidationCount == settledInvalidations);
}

static void checkReusedSectionNotMutated(void) {
    static const CGFloat kHeaderVerticalInsets = 4 + 6;
    SingleItemSource *source = [SingleItemSource new];
    // Spotify may reuse the same NSCollectionLayoutSection across portrait -> landscape transitions.
    NSCollectionLayoutSection *sharedSection = makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
    UICollectionViewCompositionalLayout *layout =
        [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
            return sharedSection;
        } configuration:[UICollectionViewCompositionalLayoutConfiguration new]];

    HarnessCollectionView *cv = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, layout, source);
    cv.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(cv) - (844 - kHeaderVerticalInsets)) < 0.5);
    // Source section object must remain unmutated at 590pt.
    HARNESS_CHECK(fabs(sharedSection.boundarySupplementaryItems[0].layoutSize.heightDimension.dimension - 590) < 0.5);

    // Rotating to landscape reuses sharedSection and must yield the original unexpanded 590pt height.
    cv.frame = CGRectMake(0, 0, 844, 390);
    [layout invalidateLayout];
    HARNESS_CHECK(fabs(headerHeightOf(cv) - (590 - kHeaderVerticalInsets)) < 0.5);
    HARNESS_CHECK(fabs(sharedSection.boundarySupplementaryItems[0].layoutSize.heightDimension.dimension - 590) < 0.5);
}

static void checkGuards(void) {
    static const CGFloat kHeaderVerticalInsets = 4 + 6;
    SingleItemSource *source = [SingleItemSource new];

    // Landscape phone: untouched.
    UICollectionViewCompositionalLayout *landscapeLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        return makeSection([NSCollectionLayoutDimension absoluteDimension:300]);
    } configuration:[UICollectionViewCompositionalLayoutConfiguration new]];
    HarnessCollectionView *landscapeCV = makeCollection(CGRectMake(0, 0, 844, 390), UIUserInterfaceIdiomPhone, landscapeLayout, source);
    landscapeCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(landscapeCV) - (300 - kHeaderVerticalInsets)) < 0.5);

    // iPad portrait: untouched.
    UICollectionViewCompositionalLayout *ipadLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        return makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
    }];
    HarnessCollectionView *ipadCV = makeCollection(CGRectMake(0, 0, 768, 1024), UIUserInterfaceIdiomPad, ipadLayout, source);
    ipadCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(ipadCV) - (590 - kHeaderVerticalInsets)) < 0.5);

    // Two-column mode: untouched.
    sg_twoColumns = YES;
    UICollectionViewCompositionalLayout *twoColLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        return makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
    }];
    HarnessCollectionView *twoColCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, twoColLayout, source);
    twoColCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(twoColCV) - (590 - kHeaderVerticalInsets)) < 0.5);
    sg_twoColumns = NO;

    // Focus/Fullscreen (dimension >= viewport height): untouched.
    UICollectionViewCompositionalLayout *focusLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        return makeSection([NSCollectionLayoutDimension absoluteDimension:920]);
    }];
    HarnessCollectionView *focusCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, focusLayout, source);
    focusCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(focusCV) - (920 - kHeaderVerticalInsets)) < 0.5);

    // Non-absolute dimension: untouched.
    __block NSCollectionLayoutSection *fracSection = nil;
    UICollectionViewCompositionalLayout *fracLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        fracSection = makeSection([NSCollectionLayoutDimension fractionalHeightDimension:0.7]);
        return fracSection;
    }];
    HarnessCollectionView *fracCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, fracLayout, source);
    fracCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    [fracCV layoutIfNeeded];
    HARNESS_CHECK(!fracSection.boundarySupplementaryItems[0].layoutSize.heightDimension.isAbsolute);

    // Native look (SGRedesignedUI == NO): untouched.
    sg_redesigned = NO;
    UICollectionViewCompositionalLayout *nativeLayout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger idx, id<NSCollectionLayoutEnvironment> env) {
        return makeSection([NSCollectionLayoutDimension absoluteDimension:590]);
    }];
    HarnessCollectionView *nativeCV = makeCollection(CGRectMake(0, 0, 390, 844), UIUserInterfaceIdiomPhone, nativeLayout, source);
    nativeCV.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    HARNESS_CHECK(fabs(headerHeightOf(nativeCV) - (590 - kHeaderVerticalInsets)) < 0.5);
    sg_redesigned = YES;
}

int main(void) {
    @autoreleasepool {
        @try {
            checkInitPath(YES);
            checkInitPath(NO);
            checkReusedSectionNotMutated();
            checkGuards();
            puts("PASS: NPV compositional layout header clamp, pre-identifier single invalidation, property preservation, and guards");
        } @catch (NSException *exception) {
            HARNESS_FAIL(@"uncaught exception: %@: %@", exception.name, exception.reason);
        }
    }
    return 0;
}
