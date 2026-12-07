// Spotify's Connect sheet: the card of the device playing draws the same product glyph as the player's Connect
// button (SGRPlayerLocalProductSymbol), AirPods 4 for AirPods 4, where Spotify draws headphones for any of them. Only
// with Music app icons on (SGRKeyPlayerMusicIcons), as the button.
// The card is SwiftUI, so its glyph is an image layer of the sheet's hosting view, not a view: that layer is hidden
// and the glyph drawn over the same frame, in the color of the card's play indicator. Spotify redraws the card on its
// own time, not the audio route's, so what is hidden follows what Spotify has drawn (SGRSheetMark).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Navigation/TabIcons.h"
#import "Player.h"

static char kMarkKey;
static const CGFloat kMinGlyph = 30, kMinCard = 80;

// The layers under `layer`, depth first, `depth` levels down at most.
static void forEachLayer(CALayer *layer, NSUInteger depth, void (^fn)(CALayer *)) {
    fn(layer);
    if (depth) for (CALayer *sub in layer.sublayers) forEachLayer(sub, depth - 1, fn);
}

// The card's glyphs: square image layers at least kMinGlyph wide in the right half of the topmost card (a sibling with
// a background at least kMinCard tall), the card of the device playing being first. Two while SwiftUI crossfades
// Spotify's old glyph into its new one.
static NSArray<CALayer *> *cardGlyphs(CALayer *root) {
    NSMutableArray<CALayer *> *glyphs = [NSMutableArray array];
    __block CALayer *topCard;
    __block CGFloat top = CGFLOAT_MAX;
    NSMapTable<CALayer *, CALayer *> *cardOf = [NSMapTable strongToStrongObjectsMapTable];
    forEachLayer(root, 4, ^(CALayer *layer) {
        if (!SGClassNamed(layer.class, @"ImageLayer")) return;
        CGRect frame = layer.frame;
        if (frame.size.width < kMinGlyph || fabs(frame.size.width - frame.size.height) > 1) return;
        for (CALayer *card in layer.superlayer.sublayers) {
            if (card == layer || !card.backgroundColor || card.frame.size.height < kMinCard) continue;
            if (!CGRectContainsRect(card.frame, frame) || CGRectGetMidX(frame) < CGRectGetMidX(card.frame)) continue;
            [glyphs addObject:layer];
            [cardOf setObject:card forKey:layer];
            CGFloat y = [root convertRect:card.bounds fromLayer:card].origin.y;
            if (y < top) top = y, topCard = card;
            break;
        }
    });
    return [glyphs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(CALayer *layer, NSDictionary *b) {
        return [cardOf objectForKey:layer] == topCard;
    }]];
}

// The card's play indicator's color: the color Spotify draws the device playing in.
static UIColor *playingInk(CALayer *root) {
    __block UIColor *ink;
    forEachLayer(root, 16, ^(CALayer *layer) {
        if (!ink && [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).fillColor &&
            SGIsVisibleColor(((CAShapeLayer *)layer).fillColor)) ink = [UIColor colorWithCGColor:((CAShapeLayer *)layer).fillColor];
    });
    return ink;
}

static CALayer *indicatorLayer(UIView *root) {
    __block UIView *found;
    SGForEachView(root, ^(UIView *view) {
        if (!found && SGClassNamed(view.class, @"PlayIndicator")) found = view;
    });
    return found.layer;
}

// What one sheet shows over its card: the glyph, the layers of Spotify's it hides with the contents each had then, and
// what the glyph was last set to.
@interface SGRSheetMark : NSObject
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) NSMutableArray<CALayer *> *layers;
@property (nonatomic, strong) NSMutableArray *contents;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic) CGRect frame;
@property (nonatomic) CFTimeInterval lost;
@property (nonatomic) CFRunLoopObserverRef observer;
@end
@implementation SGRSheetMark
@end

// The longest Spotify's glyph stays hidden after the product goes (AirPods into their case) while Spotify has not drawn
// the device that took over: it takes about 1.2 s to, and shows headphones until then.
static const CFTimeInterval kRedrawWait = 5;

static SGRSheetMark *sheetMark(UIViewController *picker) {
    SGRSheetMark *mark = objc_getAssociatedObject(picker, &kMarkKey);
    if (!mark) {
        mark = [SGRSheetMark new];
        mark.layers = [NSMutableArray array];
        mark.contents = [NSMutableArray array];
        objc_setAssociatedObject(picker, &kMarkKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return mark;
}

static id contentsOf(CALayer *layer) {
    return layer.contents ?: NSNull.null;
}

// Only a layer Spotify shows is taken: one it hid itself is left alone, so giving layers back (releaseGlyph, which
// shows them) never shows one Spotify meant hidden.
static void hideGlyph(SGRSheetMark *mark, CALayer *layer) {
    NSUInteger at = [mark.layers indexOfObjectIdenticalTo:layer];
    if (at == NSNotFound) {
        if (layer.hidden) return;
        [mark.layers addObject:layer];
        [mark.contents addObject:contentsOf(layer)];
    } else mark.contents[at] = contentsOf(layer);
    if (!layer.hidden) layer.hidden = YES;
}

// Spotify's layer shown again and forgotten.
static void releaseGlyph(SGRSheetMark *mark, NSUInteger at) {
    mark.layers[at].hidden = NO;
    [mark.layers removeObjectAtIndex:at];
    [mark.contents removeObjectAtIndex:at];
}

// Everything given back to Spotify: its glyphs shown, the product's taken off. The sheet as Spotify left it, for a sheet
// shown again with nothing to draw over it.
static void releaseSheet(SGRSheetMark *mark) {
    for (NSInteger i = mark.layers.count - 1; i >= 0; i--) releaseGlyph(mark, i);
    [mark.glyph removeFromSuperview];
    mark.symbol = nil;
    mark.lost = 0;
}

static void showOverlay(SGRSheetMark *mark, UIView *root, NSString *symbol, CALayer *drawn) {
    UIImageView *glyph = mark.glyph;
    if (!glyph) {
        glyph = [UIImageView new];
        glyph.contentMode = UIViewContentModeScaleAspectFit;
        glyph.userInteractionEnabled = NO;
        glyph.isAccessibilityElement = NO;
        mark.glyph = glyph;
    }
    if (glyph.superview != root) [root addSubview:glyph];
    else if (root.subviews.lastObject != glyph) [root bringSubviewToFront:glyph];
    CGRect frame = [root.layer convertRect:drawn.bounds fromLayer:drawn];
    if (!glyph.hidden && glyph.alpha == 1 && [mark.symbol isEqual:symbol] && CGRectEqualToRect(mark.frame, frame)) return;
    UIImage *image = SGSymbolImage(symbol);
    // Spotify's headphones fill their square; the product glyphs are drawn at the same height.
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:frame.size.height * 0.8
                                                                                       weight:UIImageSymbolWeightRegular];
    glyph.image = [image imageByApplyingSymbolConfiguration:size] ?: image;
    glyph.tintColor = playingInk(indicatorLayer(root)) ?: [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1];
    glyph.frame = frame;
    glyph.hidden = NO;
    glyph.alpha = 1;
    mark.symbol = symbol;
    mark.frame = frame;
}

static void markSheet(UIViewController *picker) {
    SGRSheetMark *mark = sheetMark(picker);
    UIView *root = picker.view;
    NSString *symbol = root.window ? SGRPlayerLocalProductSymbol() : nil;
    if (symbol && !SGSymbolImage(symbol)) symbol = nil;
    NSArray<CALayer *> *glyphs = cardGlyphs(root.layer);
    // Layers SwiftUI let go of are given back and forgotten: shown, so one SwiftUI attaches again is not left hidden.
    for (NSInteger i = mark.layers.count - 1; i >= 0; i--)
        if (!mark.layers[i].superlayer) releaseGlyph(mark, i);
    // A layer no longer on the card playing (SwiftUI gave it to another card) draws for that card again, the product
    // there or gone. Not while no card is found at all (the list between two layouts): nothing is given back then.
    if (glyphs.count)
        for (NSInteger i = mark.layers.count - 1; i >= 0; i--)
            if (![glyphs containsObject:mark.layers[i]]) releaseGlyph(mark, i);

    if (symbol && glyphs.count) {
        mark.lost = 0;
        for (CALayer *layer in glyphs) hideGlyph(mark, layer);
        showOverlay(mark, root, symbol, glyphs.firstObject);
        return;
    }
    if (!mark.layers.count) {
        mark.glyph.hidden = YES;
        return;
    }
    // The product is gone but Spotify's glyph is still the headphones until it draws the device that took over (a new
    // layer, or new contents): until then it stays hidden under the product's glyph.
    CFTimeInterval now = CACurrentMediaTime();
    if (!mark.lost) {
        mark.lost = now;
        // The run loop observer runs only when something wakes main: the end of the wait wakes it once, for the same
        // sheet and the same loss only (not one closed since, or whose product came back).
        __weak UIViewController *weakPicker = picker;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kRedrawWait + 0.1) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *sheet = weakPicker;
            if (sheet && sheetMark(sheet).lost == now && sheetMark(sheet).observer) markSheet(sheet);
        });
    }
    BOOL expired = now - mark.lost > kRedrawWait, redrawn = NO;
    for (CALayer *layer in glyphs) if ([mark.layers indexOfObjectIdenticalTo:layer] == NSNotFound) redrawn = YES;
    for (NSUInteger i = 0; i < mark.layers.count; i++) if (contentsOf(mark.layers[i]) != mark.contents[i]) redrawn = YES;
    if (!redrawn && !expired) return;
    // Spotify crossfades its old glyph out and the new one in: the old stays hidden until it goes, and the product's
    // glyph over it fades out with it.
    float fading = 0;
    for (NSInteger i = mark.layers.count - 1; i >= 0; i--) {
        CALayer *layer = mark.layers[i];
        // Only a layer still on the card playing waits for its fade; one SwiftUI gave another card draws for it at once.
        if (!expired && [glyphs containsObject:layer] && contentsOf(layer) == mark.contents[i]) {
            fading = MAX(fading, (layer.presentationLayer ?: layer).opacity);
            continue;
        }
        releaseGlyph(mark, i);
    }
    mark.glyph.alpha = fading;
    mark.glyph.hidden = fading <= 0;
}

// SwiftUI draws the card again without telling UIKit (the sheet opening, the device playing changing, its list
// reloading), so each turn of the main run loop looks just before Core Animation commits (order 2000000): Spotify's
// glyph is hidden in the same frame it is drawn, never shown first.
static void unwatch(SGRSheetMark *mark) {
    if (!mark.observer) return;
    CFRunLoopObserverInvalidate(mark.observer);
    CFRelease(mark.observer);
    mark.observer = NULL;
}

static void watchSheet(UIViewController *picker, BOOL on) {
    SGRSheetMark *mark = sheetMark(picker);
    unwatch(mark);
    if (!on || !SGEnabled(SGRKeyPlayerMusicIcons)) return;
    __weak UIViewController *weakPicker = picker;
    mark.observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, kCFRunLoopBeforeWaiting | kCFRunLoopExit, true, 1999999,
                                                       ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
        UIViewController *sheet = weakPicker;
        if (sheet) markSheet(sheet);
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), mark.observer, kCFRunLoopCommonModes);
    markSheet(picker);
}

%group ConnectSheet
// Verified in Spotify 9.2.2's class metadata.
%hook _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    watchSheet((UIViewController *)self, YES);
}

- (void)viewDidDisappear:(BOOL)animated {
    watchSheet((UIViewController *)self, NO);
    releaseSheet(sheetMark((UIViewController *)self));
    %orig;
}

- (void)dealloc {
    unwatch(objc_getAssociatedObject(self, &kMarkKey));
    %orig;
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class picker = NSClassFromString(@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController");
    if ([picker isSubclassOfClass:UIViewController.class]) { %init(ConnectSheet); }
}
