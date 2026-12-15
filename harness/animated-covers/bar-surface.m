#import "Core/SGCore.h"
#define SGRedesignedUI() NO
#import "Bar.gen.m"

__weak UIView *sgr_nowPlayingRoot;
UIColor *SGColorRGB(NSInteger rgb) { return UIColor.blackColor; }
UIColor *SGRAccentColor(void) { return nil; }
NSInteger SGRAccentRGB(void) { return 0; }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
void SGRBarPlaceConnect(UIView *bar) {}
void SGRPressAnimateLayer(CALayer *layer, NSString *key, id value, BOOL animated) {}
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
CGRect SGRTabBarGlassRow(UIView *host) { return CGRectNull; }
CGRect SGRTabBarInlineSlot(UIView *host, CGFloat height) { return CGRectNull; }
// The bar styling these serve never runs here: SGRedesignedUI() is NO.
NSHashTable<UIView *> *sgr_nowPlayingPainted;
@implementation SGLegacyGlassView
- (void)setSolidFill:(UIColor *)fill { HARNESS_FAIL(@"unexpected Legacy bar glass"); }
@end
UIView *SGGlassFor(UIView *host, const void *key) { HARNESS_FAIL(@"unexpected bar glass"); }
UIVisualEffect *SGRGlassEffect(void) { HARNESS_FAIL(@"unexpected bar glass effect"); }
void SGRShowGlass(UIView *shape, BOOL shown) { HARNESS_FAIL(@"unexpected bar glass visibility"); }
void SGRPressWatch(UIView *view, SGRPressKind kind, BOOL (^begins)(UITouch *touch), void (^changed)(BOOL pressed, BOOL tapped)) {
    HARNESS_FAIL(@"unexpected bar press watch");
}
BOOL SGRPressOnSmallControl(UITouch *touch, UIView *container) { HARNESS_FAIL(@"unexpected bar press"); }
BOOL SGOpenSpotifyURI(NSURL *uri) { HARNESS_FAIL(@"unexpected URI %@", uri); }
void SGRPlayerShowLyricsOnOpen(void) { HARNESS_FAIL(@"unexpected lyrics open"); }

void CoverFixtureBarLayout(UIView *card, BOOL regular) {
    sg_capsule = regular;
    sg_cardGlass = (id)card;
    restyleCardContent(card);
}
