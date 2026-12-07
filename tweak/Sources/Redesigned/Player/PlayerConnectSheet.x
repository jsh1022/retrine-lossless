#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Navigation/TabIcons.h"
#import "Player.h"

static char kMarkKey;
static const CGFloat kMinGlyph = 30, kMinCard = 80;

static void forEachLayer(CALayer *layer, NSUInteger depth, void (^fn)(CALayer *)) {
    fn(layer);
    if (depth) for (CALayer *sub in layer.sublayers) forEachLayer(sub, depth - 1, fn);
}

@interface SGRSheetMark : NSObject
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) NSMapTable<CALayer *, CALayer *> *masks;
@property (nonatomic, strong) id observer;
@property (nonatomic, weak) UIViewController *picker;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic) BOOL reconciling;
- (void)watch:(CALayer *)layer key:(NSString *)key;
- (void)clearWatches;
- (void)maskGlyphs:(NSArray<CALayer *> *)acquired;
@end
static void markSheet(UIViewController *picker);
@implementation SGRSheetMark {
    NSMutableDictionary<NSString *, NSMutableSet<CALayer *> *> *_watched;
    BOOL _scheduled;
}
- (void)watch:(CALayer *)layer key:(NSString *)key {
    if (!_watched) _watched = [NSMutableDictionary dictionary];
    NSMutableSet *layers = _watched[key];
    if (!layers) _watched[key] = layers = [NSMutableSet set];
    if ([layers containsObject:layer]) return;
    [layers addObject:layer];
    [layer addObserver:self forKeyPath:key options:0 context:NULL];
}
- (void)clearWatches {
    for (NSString *key in _watched) for (CALayer *layer in _watched[key])
        [layer removeObserver:self forKeyPath:key];
    [_watched removeAllObjects];
}
- (void)invalidate {
    if (_scheduled || self.reconciling) return;
    _scheduled = YES;
    __weak SGRSheetMark *weakMark = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGRSheetMark *mark = weakMark;
        if (!mark || !mark->_scheduled) return;
        mark->_scheduled = NO;
        markSheet(mark.picker);
    });
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (NSThread.isMainThread) [self invalidate];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self invalidate]; });
}
- (void)maskGlyphs:(NSArray<CALayer *> *)acquired {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *layer in _masks.keyEnumerator.allObjects) if (![acquired containsObject:layer]) {
        if (layer.mask == [_masks objectForKey:layer]) layer.mask = nil;
        [_masks removeObjectForKey:layer];
    }
    for (CALayer *layer in acquired) if (!layer.mask) {
        CALayer *mask = [CALayer layer];
        [_masks setObject:mask forKey:layer];
        layer.mask = mask;
    }
    [CATransaction commit];
}
- (void)dealloc {
    [self clearWatches];
    if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer];
    [self maskGlyphs:nil];
    [_glyph removeFromSuperview];
}
@end

static BOOL visible(CALayer *layer, SGRSheetMark *mark) {
    BOOL shown = YES;
    for (; layer; layer = layer.superlayer) {
        for (NSString *key in @[@"hidden", @"opacity", @"bounds", @"position"]) [mark watch:layer key:key];
        if (layer.hidden || layer.opacity <= 0) shown = NO;
        if (layer == mark.picker.view.layer) break;
    }
    return shown;
}

static CALayer *indicatorLayer(UIView *root, SGRSheetMark *mark) {
    __block CALayer *found;
    __block NSUInteger count = 0;
    SGForEachView(root, ^(UIView *view) {
        [mark watch:view.layer key:@"sublayers"];
        if (SGClassNamed(view.class, @"PlayIndicator") && visible(view.layer, mark)) {
            found = view.layer;
            count++;
        }
    });
    return count == 1 ? found : nil;
}

static CALayer *playingCard(UIView *root, SGRSheetMark *mark, CALayer *indicator) {
    CGRect playing = [root.layer convertRect:indicator.bounds fromLayer:indicator];
    if (CGRectIsEmpty(playing)) return nil;
    __block CALayer *found;
    __block NSUInteger count = 0;
    forEachLayer(root.layer, NSUIntegerMax, ^(CALayer *card) {
        [mark watch:card key:@"sublayers"];
        if (card == root.layer || card == mark.glyph.layer) return;
        [mark watch:card key:@"backgroundColor"];
        if (!SGIsVisibleColor(card.backgroundColor) || !visible(card, mark)) return;
        CGRect frame = [root.layer convertRect:card.bounds fromLayer:card];
        if (frame.size.height >= kMinCard && CGRectContainsRect(frame, playing)) {
            found = card;
            count++;
        }
    });
    return count == 1 ? found : nil;
}

static NSArray<CALayer *> *cardGlyphs(CALayer *card, SGRSheetMark *mark) {
    if (!card) return nil;
    CALayer *root = mark.picker.view.layer;
    CGRect cardFrame = [root convertRect:card.bounds fromLayer:card];
    NSMutableArray *glyphs = [NSMutableArray array];
    forEachLayer(root, NSUIntegerMax, ^(CALayer *layer) {
        if (!SGClassNamed(layer.class, @"ImageLayer")) return;
        [mark watch:layer key:@"contents"];
        [mark watch:layer key:@"mask"];
        if (!layer.contents || !visible(layer, mark)) return;
        CGRect frame = [root convertRect:layer.bounds fromLayer:layer];
        if (frame.size.width >= kMinGlyph && fabs(frame.size.width - frame.size.height) <= 1 &&
            CGRectContainsRect(cardFrame, frame) && CGRectGetMidX(frame) >= CGRectGetMidX(cardFrame))
            [glyphs addObject:layer];
    });
    if (!glyphs.count) return nil;
    for (CALayer *owned in mark.masks)
        if (owned.hidden || owned.opacity <= 0 || owned.mask != [mark.masks objectForKey:owned]) return nil;
    CALayer *first = glyphs.firstObject;
    CGRect location = [root convertRect:first.bounds fromLayer:first];
    for (CALayer *layer in glyphs)
        if ((layer.mask && layer.mask != [mark.masks objectForKey:layer]) ||
            !CGRectEqualToRect(location, [root convertRect:layer.bounds fromLayer:layer])) return nil;
    return glyphs;
}

static void markSheet(UIViewController *picker) {
    SGRSheetMark *mark = objc_getAssociatedObject(picker, &kMarkKey);
    if (!mark || mark.reconciling) return;
    mark.reconciling = YES;
    [mark clearWatches];
    UIView *root = picker.view;
    NSString *symbol = root.window ? SGRPlayerLocalProductSymbol() : nil;
    UIImage *image = symbol ? SGSymbolImage(symbol) : nil;
    CALayer *indicator = image ? indicatorLayer(root, mark) : nil;
    NSArray *acquired = indicator ? cardGlyphs(playingCard(root, mark, indicator), mark) : nil;
    [mark maskGlyphs:acquired];
    if (!acquired.count) { [mark.glyph removeFromSuperview]; mark.reconciling = NO; return; }
    UIImageView *glyph = mark.glyph;
    if (!glyph) {
        mark.glyph = glyph = [UIImageView new];
        glyph.contentMode = UIViewContentModeScaleAspectFit;
        glyph.userInteractionEnabled = NO;
        glyph.isAccessibilityElement = NO;
    }
    CALayer *drawn = acquired.firstObject;
    CGRect frame = [root.layer convertRect:drawn.bounds fromLayer:drawn];
    if (![mark.symbol isEqual:symbol] || !CGSizeEqualToSize(frame.size, glyph.frame.size)) {
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:frame.size.height * 0.8
                                                                                           weight:UIImageSymbolWeightRegular];
        glyph.image = [image imageByApplyingSymbolConfiguration:size] ?: image;
        mark.symbol = symbol;
    }
    __block UIColor *ink;
    forEachLayer(indicator, 16, ^(CALayer *layer) {
        if ([layer isKindOfClass:CAShapeLayer.class]) {
            [mark watch:layer key:@"fillColor"];
            if (!ink && SGIsVisibleColor(((CAShapeLayer *)layer).fillColor))
                ink = [UIColor colorWithCGColor:((CAShapeLayer *)layer).fillColor];
        }
    });
    glyph.tintColor = ink ?: [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1];
    glyph.frame = frame;
    if (glyph.superview != root) [root addSubview:glyph];
    else if (root.subviews.lastObject != glyph) [root bringSubviewToFront:glyph];
    mark.reconciling = NO;
}

%group ConnectSheet
%hook _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIViewController *picker = (UIViewController *)self;
    SGRPlayerWatchProduct(picker, YES);
    SGRSheetMark *mark = [SGRSheetMark new];
    mark.masks = [NSMapTable strongToStrongObjectsMapTable];
    mark.picker = picker;
    __weak UIViewController *weakPicker = picker;
    mark.observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRLocalProductChanged object:nil queue:nil
        usingBlock:^(NSNotification *note) { markSheet(weakPicker); }];
    objc_setAssociatedObject(picker, &kMarkKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    markSheet(picker);
}

- (void)viewDidLayoutSubviews {
    %orig;
    markSheet((UIViewController *)self);
}

- (void)viewDidDisappear:(BOOL)animated {
    SGRPlayerWatchProduct((UIViewController *)self, NO);
    objc_setAssociatedObject(self, &kMarkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class picker = NSClassFromString(@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController");
    if ([picker isSubclassOfClass:UIViewController.class]) { %init(ConnectSheet); }
}
