// Player redesign: the player never scrolls up, and has no top edge blur. Scrolling stays on because Spotify's dismiss pull rides on
// the list's own pan and starts only at its top, so the offset is clamped instead; the insets stay
// Spotify's, since changing one mid-drag moves the offset under the finger.
//
// That pull is no scrub's, though: a finger dragging the progress bar that drifts down closed the player
// instead of seeking (issue #172). A scroll view lets a UIControl in it track a touch while its own pan
// runs on the same touch, so the list's pan is turned off from the moment the slider tracks a touch until
// it lets go.
//
// Spotify's tap-to-scroll band, a plain view over the bottom 55pt drawn after the list, scrolls the list
// down a step on a tap. With the list held at the top that step is taken straight back, and the band
// covers the lower half of the footer's glyphs, which the redesign lowers into it (PlayerFooter.x). So the
// band takes no touches at all; they fall to the list, where the footer's reach and the dismiss pull are.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Player.h"

static NSString *const kListIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";

static __weak UIScrollView *sg_loggedList;

@interface SGRNPVLayoutBox : NSObject
@property (nonatomic, weak) UICollectionViewCompositionalLayout *layout;
@property (nonatomic) BOOL sawUnidentifiedUndersized;
@property (nonatomic) CGFloat lastInvalidatedHeight;
@end
@implementation SGRNPVLayoutBox
@end

static char kLayoutBoxKey;
static BOOL sg_wrappingSectionProvider;

static BOOL shouldExpandHeader(UICollectionView *cv) {
    if (!cv || !SGRedesignedUI()) return NO;
    if (![cv.accessibilityIdentifier isEqualToString:kListIdentifier]) return NO;
    if (SGRPlayerTwoColumns()) return NO;
    UIUserInterfaceIdiom idiom = cv.traitCollection.userInterfaceIdiom;
    if (idiom == UIUserInterfaceIdiomUnspecified) idiom = UIDevice.currentDevice.userInterfaceIdiom;
    if (idiom != UIUserInterfaceIdiomPhone) return NO;
    CGSize size = cv.bounds.size;
    return size.height > 0 && size.height > size.width;
}

static BOOL isUndersizedHeader(NSCollectionLayoutBoundarySupplementaryItem *item, CGFloat targetHeight) {
    if (![item.elementKind isEqualToString:UICollectionElementKindSectionHeader]) return NO;
    NSCollectionLayoutDimension *height = item.layoutSize.heightDimension;
    return height.isAbsolute && height.dimension < targetHeight;
}

static NSCollectionLayoutBoundarySupplementaryItem *expandedSectionHeader(NSCollectionLayoutBoundarySupplementaryItem *item, CGFloat targetHeight) {
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:item.layoutSize.widthDimension
                                                                  heightDimension:[NSCollectionLayoutDimension absoluteDimension:targetHeight]];
    NSCollectionLayoutBoundarySupplementaryItem *copy =
        [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:size
                                                                                 elementKind:item.elementKind
                                                                                   alignment:item.alignment
                                                                              absoluteOffset:item.offset];
    copy.extendsBoundary = item.extendsBoundary;
    copy.pinToVisibleBounds = item.pinToVisibleBounds;
    copy.zIndex = item.zIndex;
    copy.contentInsets = item.contentInsets;
    copy.edgeSpacing = item.edgeSpacing;
    return copy;
}

static UICollectionViewCompositionalLayoutSectionProvider wrapSectionProvider(
    UICollectionViewCompositionalLayoutSectionProvider original, SGRNPVLayoutBox *box) {
    UICollectionViewCompositionalLayoutSectionProvider provider = [original copy];
    return ^NSCollectionLayoutSection *(NSInteger sectionIndex, id<NSCollectionLayoutEnvironment> layoutEnvironment) {
        NSCollectionLayoutSection *section = provider(sectionIndex, layoutEnvironment);
        if (!section) return nil;
        UICollectionView *cv = box.layout.collectionView;
        if (!cv) return section;
        CGFloat targetHeight = cv.bounds.size.height;
        NSArray<NSCollectionLayoutBoundarySupplementaryItem *> *items = section.boundarySupplementaryItems;
        if (!items.count || targetHeight <= 0) return section;
        if (!shouldExpandHeader(cv)) {
            if (![cv.accessibilityIdentifier isEqualToString:kListIdentifier]) {
                for (NSCollectionLayoutBoundarySupplementaryItem *item in items) {
                    if (isUndersizedHeader(item, targetHeight)) {
                        box.sawUnidentifiedUndersized = YES;
                        box.lastInvalidatedHeight = 0;
                        break;
                    }
                }
            }
            return section;
        }
        NSMutableArray<NSCollectionLayoutBoundarySupplementaryItem *> *updated = nil;
        for (NSUInteger i = 0; i < items.count; i++) {
            NSCollectionLayoutBoundarySupplementaryItem *item = items[i];
            if (!isUndersizedHeader(item, targetHeight)) continue;
            if (!updated) updated = [items mutableCopy];
            updated[i] = expandedSectionHeader(item, targetHeight);
        }
        if (updated) {
            NSCollectionLayoutSection *adjusted = [section copy];
            adjusted.boundarySupplementaryItems = updated;
            box.sawUnidentifiedUndersized = NO;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                SGLog(@"redesign player: expanded NPV section header to %.0fpt", targetHeight);
            });
            return adjusted;
        }
        return section;
    };
}

static void expandHeaderIfNeeded(UICollectionView *cv) {
    if (!shouldExpandHeader(cv)) return;
    UICollectionViewLayout *layout = cv.collectionViewLayout;
    SGRNPVLayoutBox *box = objc_getAssociatedObject(layout, &kLayoutBoxKey);
    if (!box || !box.sawUnidentifiedUndersized) return;
    CGFloat height = cv.bounds.size.height;
    if (fabs(box.lastInvalidatedHeight - height) < 0.5) return;
    box.sawUnidentifiedUndersized = NO;
    box.lastInvalidatedHeight = height;
    [layout invalidateLayout];
}

// Nothing scrolls under the header, which is in the list itself: the top edge's blur only blurs it. Set from the
// list's own layout, since the first scroll waits for a finger.
static void hideTopEdge(UIScrollView *list) {
    if (@available(iOS 26.0, *)) {
        if (!list.topEdgeEffect.hidden && [list.accessibilityIdentifier isEqualToString:kListIdentifier]) list.topEdgeEffect.hidden = YES;
    }
}

static void holdAtTop(UIScrollView *list) {
    if (![list.accessibilityIdentifier isEqualToString:kListIdentifier]) return;
    CGFloat top = -list.adjustedContentInset.top;
    CGPoint offset = list.contentOffset;
    if (offset.y <= top) return;
    CGFloat past = offset.y - top;
    // Once the finger is up the list decelerates out of sight, and a decelerating list spends the next touch on
    // stopping: the player looked still yet took no tap for a second or two. The animated setter ends it.
    if (list.isDecelerating) [list setContentOffset:CGPointMake(offset.x, top) animated:NO];
    else list.contentOffset = CGPointMake(offset.x, top);

    if (sg_loggedList == list) return;
    sg_loggedList = list;
    SGLog(@"redesign player: scroll held at the top, %.0fpt up taken back (%@)", past, list.isDragging ? @"drag" : @"no finger");
}

%hook UICollectionViewCompositionalLayout
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)sectionProvider {
    if (sg_wrappingSectionProvider || !sectionProvider) return %orig;
    SGRNPVLayoutBox *box = [SGRNPVLayoutBox new];
    UICollectionViewCompositionalLayoutSectionProvider wrapped = wrapSectionProvider(sectionProvider, box);
    sg_wrappingSectionProvider = YES;
    UICollectionViewCompositionalLayout *layout = %orig(wrapped);
    sg_wrappingSectionProvider = NO;
    if (layout) {
        box.layout = layout;
        objc_setAssociatedObject(layout, &kLayoutBoxKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return layout;
}

- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)sectionProvider
                          configuration:(UICollectionViewCompositionalLayoutConfiguration *)configuration {
    if (sg_wrappingSectionProvider || !sectionProvider) return %orig;
    SGRNPVLayoutBox *box = [SGRNPVLayoutBox new];
    UICollectionViewCompositionalLayoutSectionProvider wrapped = wrapSectionProvider(sectionProvider, box);
    sg_wrappingSectionProvider = YES;
    UICollectionViewCompositionalLayout *layout = %orig(wrapped, configuration);
    sg_wrappingSectionProvider = NO;
    if (layout) {
        box.layout = layout;
        objc_setAssociatedObject(layout, &kLayoutBoxKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return layout;
}
%end

%hook UICollectionView
- (void)setAccessibilityIdentifier:(NSString *)identifier {
    NSString *before = self.accessibilityIdentifier;
    %orig;
    if (![before isEqualToString:kListIdentifier] && [identifier isEqualToString:kListIdentifier]) {
        hideTopEdge(self);
        expandHeaderIfNeeded(self);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        hideTopEdge(self);
        expandHeaderIfNeeded(self);
    }
}

- (void)layoutSubviews {
    %orig;
    hideTopEdge(self);
    expandHeaderIfNeeded(self);
}
%end

%hook _TtC21NowPlaying_ScrollImpl23NPVScrollViewController
- (void)scrollViewDidScroll:(UIScrollView *)list {
    holdAtTop(list);
    %orig;
}
%end

%hook _TtC21NowPlaying_ScrollImpl28NPVTapToScrollViewController
- (void)viewDidLoad {
    %orig;
    ((UIViewController *)self).view.userInteractionEnabled = NO;
}
%end

#pragma mark - a scrub is not a pull

// The list whose pan a scrub turned off, so only that one is turned back on: a pan off for some other
// reason stays off. One finger scrubs at a time, so one is enough.
static __weak UIScrollView *sg_scrubbedList;

static void scrubBegan(UIView *slider) {
    UIScrollView *list = nil;
    for (UIView *v = slider.superview; v && !list; v = v.superview) {
        if ([v isKindOfClass:UIScrollView.class] && [v.accessibilityIdentifier isEqualToString:kListIdentifier]) list = (UIScrollView *)v;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign player: a scrub %@", list ? @"holds the list's pan" : @"found no list above the slider"); });
    if (!list.panGestureRecognizer.enabled) return;
    list.panGestureRecognizer.enabled = NO;
    sg_scrubbedList = list;
}

static void scrubEnded(void) {
    sg_scrubbedList.panGestureRecognizer.enabled = YES;
    sg_scrubbedList = nil;
}

// Shared/Haptics/ControlHaptics.x hooks the same begin for the scrub's taps; both call through.
%hook _TtCO17NowPlaying_ECMKit11ProgressBar6Slider
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL tracking = %orig;
    if (tracking) scrubBegan((UIView *)self);
    return tracking;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    %orig;
    scrubEnded();
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    %orig;
    scrubEnded();
}

// A lock, a call or the player going some other way can take the slider off screen mid-scrub, and then
// neither of the two above may come.
- (void)didMoveToWindow {
    %orig;
    if (!((UIView *)self).window) scrubEnded();
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC21NowPlaying_ScrollImpl23NPVScrollViewController",
        @"_TtC21NowPlaying_ScrollImpl28NPVTapToScrollViewController",
        @"_TtCO17NowPlaying_ECMKit11ProgressBar6Slider",
    ]);
}
