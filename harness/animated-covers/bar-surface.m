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

void CoverFixtureBarLayout(UIView *card, BOOL regular) {
    sg_capsule = regular;
    sg_cardGlass = (id)card;
    restyleCardContent(card);
}
