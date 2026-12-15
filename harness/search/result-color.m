#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRRestyle.h"

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGEnabled(NSString *key) { return YES; }
const NSTimeInterval SGRCrossfade = 0.35;

@interface Cover : UIImageView
@property(nonatomic, copy) void (^changed)(UIImageView *);
- (void)reportAttachment;
@end
@implementation Cover {
    BOOL _reportingAttachment;
}
- (UIWindow *)window { return _reportingAttachment ? (UIWindow *)(id)self : super.window; }
- (void)reportAttachment {
    // The command-line harness supplies the window arrival without creating a Catalyst scene.
    _reportingAttachment = YES;
    [self didMoveToWindow];
    _reportingAttachment = NO;
}
- (void)setImage:(UIImage *)image { [super setImage:image]; if (_changed) _changed(self); }
@end
BOOL SGRObserveImageForKey(UIImageView *view, const void *key, void (^changed)(UIImageView *)) {
    ((Cover *)view).changed = changed;
    return YES;
}

static NSMutableArray<void (^)(UIColor *)> *pending;
static UIImage *expected;
@interface Palette : SGRPalette
@property(nonatomic, strong) UIColor *fieldColor;
@end
@implementation Palette
@synthesize fieldColor;
@end
@implementation SGRPalette
@dynamic fieldColor, backdrop, flowColors;
+ (void)paletteForImage:(UIImage *)image request:(SGRPaletteRequest)request completion:(void (^)(SGRPalette *))completion {
    HARNESS_CHECK(image == expected);
    expected = nil;
    [pending addObject:^(UIColor *color) {
        Palette *palette = [Palette new];
        palette.fieldColor = color;
        completion(palette);
    }];
}
@end

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface _TtC18Search_FeatureImpl29TouchCancellingCollectionView : UICollectionView
@property(nonatomic) BOOL empty;
@property(nonatomic, strong) UICollectionViewCell *first;
@property(nonatomic, strong) UICollectionViewCell *suggestion;
@end
@implementation _TtC18Search_FeatureImpl29TouchCancellingCollectionView
- (void)layoutSubviews {}
- (void)reloadData {}
- (void)reconfigureItemsAtIndexPaths:(NSArray *)paths {}
- (NSInteger)numberOfSections { return 1; }
- (NSInteger)numberOfItemsInSection:(NSInteger)s { return _empty ? 0 : 10; }
- (UICollectionViewCell *)cellForItemAtIndexPath:(NSIndexPath *)path {
    if (path.section) return nil;
    if (_suggestion) return path.item == 0 ? _suggestion : path.item == 1 ? _first : nil;
    return path.item == 0 ? _first : nil;
}
@end

static UIImage *picture(void) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [c fillRect:CGRectMake(0, 0, 48, 48)];
    }];
}

static void expectColor(UICollectionView *list, UIColor *color) {
    UIView *wash = list.backgroundView;
    HARNESS_CHECK(wash);
    wash.frame = CGRectMake(0, 0, 300, 800);
    [wash layoutSubviews];
    CAGradientLayer *layer = (CAGradientLayer *)wash.layer;
    HARNESS_CHECK(CGColorEqualToColor((__bridge CGColorRef)layer.colors.firstObject, color.CGColor));
    HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)layer.colors.lastObject) == 0);
    HARNESS_CHECK(fabs(layer.endPoint.y * 800 - 480) < 0.01);
}

static void (^take(void))(UIColor *) {
    HARNESS_CHECK(pending.count == 1);
    void (^completion)(UIColor *) = pending.firstObject;
    [pending removeAllObjects];
    return completion;
}

int main(void) { @autoreleasepool {
    pending = [NSMutableArray new];
    UIView *page = [UIView new];
    _TtC18Search_FeatureImpl29TouchCancellingCollectionView *list =
        [[_TtC18Search_FeatureImpl29TouchCancellingCollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    list.accessibilityIdentifier = @"search.results";
    UICollectionViewCell *row = [_TtC12Element_List18CollectionViewCell new];
    Cover *cover = [Cover new];
    [row.contentView addSubview:cover];
    list.first = row;
    [list layoutSubviews];
    HARNESS_CHECK(!list.backgroundView);
    UIImage *a = picture(), *b = picture();
    expected = a;
    cover.image = a;
    take()(UIColor.redColor);
    expectColor(list, UIColor.redColor);
    list.first = nil;
    [list layoutSubviews];
    expectColor(list, UIColor.redColor);
    [row prepareForReuse];
    row = [_TtC12Element_List18CollectionViewCell new];
    cover = [Cover new];
    [row.contentView addSubview:cover];
    list.first = row;
    [list layoutSubviews];
    expectColor(list, UIColor.redColor);
    cover.image = a;
    expectColor(list, UIColor.redColor);
    expected = b;
    cover.image = b;
    void (^stale)(UIColor *) = take();
    list.first = nil;
    [row prepareForReuse];
    stale(UIColor.blueColor);
    expectColor(list, UIColor.redColor);
    list.first = row;
    expected = b;
    [list layoutSubviews];
    stale = take();
    [list reloadData];
    cover.image = a;
    expected = a;
    [list layoutSubviews];
    take()(UIColor.redColor);
    stale(UIColor.blueColor);
    expectColor(list, UIColor.redColor);
    Cover *replacement = [Cover new];
    replacement.image = b;
    expected = b;
    [row.contentView addSubview:replacement];
    [replacement reportAttachment];
    [cover removeFromSuperview];
    take()(UIColor.blueColor);
    expectColor(list, UIColor.blueColor);
    Cover *late = [Cover new];
    [row.contentView addSubview:late];
    [late reportAttachment];
    expected = a;
    late.image = a;
    void (^loaded)(UIColor *) = take();
    [replacement removeFromSuperview];
    loaded(UIColor.redColor);
    expectColor(list, UIColor.redColor);
    cover = late;
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    list.accessibilityIdentifier = nil;
    page.accessibilityIdentifier = @"FilterSERPViewController";
    cover.image = b;
    expected = b;
    [list layoutSubviews];
    take()(UIColor.blueColor);
    expectColor(list, UIColor.blueColor);
    page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    UICollectionViewCell *query = [_TtC12Element_List18CollectionViewCell new];
    UIView *queryRow = [UIView new];
    queryRow.accessibilityIdentifier = @"Components.UI.AutocompleteRowSearch";
    [query.contentView addSubview:queryRow];
    list.suggestion = query;
    [list reloadData];
    expected = b;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    expectColor(list, UIColor.greenColor);
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    expectColor(list, UIColor.greenColor);
    UICollectionViewCell *next = [_TtC12Element_List18CollectionViewCell new];
    Cover *nextCover = [Cover new];
    [next.contentView addSubview:nextCover];
    list.first = next;
    [list layoutSubviews];
    HARNESS_CHECK(!list.backgroundView);
    expected = a;
    nextCover.image = a;
    take()(UIColor.redColor);
    expectColor(list, UIColor.redColor);
    list.first = row;
    [list reloadData];
    expected = b;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    HARNESS_CHECK(!list.backgroundView);
    list.first = nil;
    [list layoutSubviews];
    HARNESS_CHECK(!list.backgroundView);
    list.first = row;
    list.suggestion = nil;
    page.accessibilityIdentifier = @"FilterSERPViewController";
    expected = b;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    list.empty = YES;
    list.first = nil;
    [list layoutSubviews];
    HARNESS_CHECK(!list.backgroundView);
    NSLog(@"PASS Search wash");
    return 0;
} }
