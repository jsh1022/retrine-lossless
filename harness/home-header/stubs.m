// What HomeHeader.x links against and the header's layout does not use: the glass, the title's font, the edge effect,
// Top picks' Show all, the probes and the digits Kit/SGRRestyle.m rolls. The Home look is on, so the pill is laid out.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGUIMode.h"
#import "Core/SGViewTree.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Home.h"
#import "../album/motion-player-double.h"

// The hooks install: this is the redesign.
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return YES; }
BOOL SGRHomeLook(void) { return YES; }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) { return [UIFont systemFontOfSize:34 weight:weight]; }
UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent) { return nil; }
void SGRShowGlass(UIView *shape, BOOL shown) {}
void SGRGlassBacks(UIView *shape, UIControl *control) {}
// The pill's group with no menu up (system-menu/group-check.sh runs the Kit's group for real): the avatar fades itself.
UIView *SGRGlassGroupPillInside(UIView *holder, NSArray<UIView *> *controls, const void *key, CGSize size) { return nil; }
void SGRGlassGroupMenuOpened(UIView *source, id<UIContextMenuInteractionAnimating> animator) {}
void SGRGlassGroupMenuClosed(UIView *source) {}
void SGRGlassGroupSetAlpha(UIView *control, CGFloat alpha) { control.alpha = alpha; }
void SGRHardTopEdge(UIScrollView *scrollView) {}
UIControl *SGRHomeTopPicksShowAll(NSString **title) { return nil; }
CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) {}
UIFont *SGMonospacedDigitsFont(UIFont *font) { return font; }
void SGRRollingDigitsMovedToWindow(UIView *view) {}
void SGRRollingDigitsTextChanged(UIView *view) {}
BOOL SGRRollingDigitsWatched(UIView *view) { return NO; }
UIColor *SGRAccentColor(void) { return UIColor.whiteColor; }
// What HomeCards.x and HomeHeadings.x link against beyond the Kit: no shortcut glass, no shelf named or hidden.
BOOL SGRHomeShortcutGlass(void) { return NO; }
const CGFloat SGRHomeTileRadius = 14;
NSString *SGRHomeShelfIdentity(UIView *shelf) { return nil; }
void SGRHomeNoteShelf(NSString *identity) {}
BOOL SGRHomeShelfHidden(NSString *identity) { return NO; }
NSString *SGRHomeTopPicksFrom(void) { return nil; }
void SGRHomeMeasureAgain(UIView *view) {}

// The shelf Top picks draws large, as check.m builds it.
@interface HarnessTopPicksShelf : UIView
@end
@implementation HarnessTopPicksShelf
@end

BOOL SGRHomeInTopPicks(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:HarnessTopPicksShelf.class]) return YES;
    }
    return NO;
}

// HomeTopPicks.x's watching of a large card as it shows: from its width (kLargeCard) in the Top picks shelf, with
// Spotify's cover (in id=Encore.ImageView), the holder goes transparent under a copy of the cover across the card's top,
// bigger, and the cover's watcher in the view's one default place (SGRObserveImage) copies each picture and, with Top
// picks colors on, tints the card with it; a card it no longer draws large gets its holder back and loses the copy.
static const CGFloat kLargeCard = 200;
static char kCopyKey, kTintedKey;
BOOL harnessTopPicksColour = YES;

static UIImageView *coverOf(UIView *card, UIView **holder) {
    __block UIImageView *cover = nil;
    SGForEachView(card, ^(UIView *v) {
        if (!cover && [v isKindOfClass:UIImageView.class] && [v.superview.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) cover = (UIImageView *)v;
    });
    if (holder) *holder = cover.superview;
    return cover;
}

UIImageView *harnessTopPicksCopy(UIView *card) { return objc_getAssociatedObject(card, &kCopyKey); }
UIImage *harnessTinted(UIView *card) { return objc_getAssociatedObject(card, &kTintedKey); }

BOOL SGRHomeStyleLargeCard(UIView *card) {
    UIView *holder = nil;
    UIImageView *cover = coverOf(card, &holder);
    UIImageView *copy = objc_getAssociatedObject(card, &kCopyKey);
    if (!SGRHomeInTopPicks(card) || card.bounds.size.width < kLargeCard || !cover) {
        if (copy) {
            [copy removeFromSuperview];
            holder.alpha = 1;
            objc_setAssociatedObject(card, &kCopyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return NO;
    }
    if (!copy) {
        copy = [UIImageView new];
        objc_setAssociatedObject(card, &kCopyKey, copy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [card insertSubview:copy atIndex:0];
    }
    copy.frame = CGRectMake(0, 0, card.bounds.size.width, card.bounds.size.width);
    __weak UIView *weakCard = card;
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongCard = weakCard;
        if (!strongCard || ![view isDescendantOfView:strongCard]) return;
        harnessTopPicksCopy(strongCard).image = view.image;
        if (harnessTopPicksColour) objc_setAssociatedObject(strongCard, &kTintedKey, view.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    holder.alpha = 0;
    copy.image = cover.image;
    return YES;
}

// HomeTiles.m's watching of a shortcut tile: its cover's watcher in the same default place tints the tile.
void SGRHomeStyleTile(UIView *tile) {
    UIImageView *cover = coverOf(tile, NULL);
    __weak UIView *weakTile = tile;
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongTile = weakTile;
        if (strongTile && [view isDescendantOfView:strongTile]) objc_setAssociatedObject(strongTile, &kTintedKey, view.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}
void SGRHomeUnstyleTile(UIView *tile) {}

// What the sampler's double has been asked, for check.m.
NSUInteger harnessTintAsks;
// While check.m holds them, the double's answers are kept here for it to hand back in its own order.
NSMutableArray<dispatch_block_t> *harnessHeldTints;

// The sampler's double for covers of one color: that color, read off the picture drawn into one pixel, handed back on a
// later turn of the main queue as a sample that misses the cache is; nil for a picture with no bitmap, as SGRPalette.h
// documents.
void SGRHomeTintForCover(UIImage *image, BOOL strong, void (^completion)(UIColor *color)) {
    harnessTintAsks++;
    UIColor *color = nil;
    if (image.CGImage) {
        unsigned char pixel[4] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        color = [UIColor colorWithRed:pixel[0] / 255.0 green:pixel[1] / 255.0 blue:pixel[2] / 255.0 alpha:1];
    }
    dispatch_block_t answer = ^{ completion(color); };
    if (harnessHeldTints) [harnessHeldTints addObject:answer];
    else dispatch_async(dispatch_get_main_queue(), answer);
}
