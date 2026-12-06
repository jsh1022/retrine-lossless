#import "LibraryRows.gen.m"
#import "../harness-fail.h"

static __weak UIView *extraArt, *extraCell;
@interface FixtureCovers : NSObject
@end
@implementation FixtureCovers
+ (instancetype)shared { static FixtureCovers *covers; return covers ?: (covers = [self new]); }
- (void)libraryRow:(UIView *)cell artwork:(UIView *)art { extraCell = cell; extraArt = art; }
- (void)forget:(UIView *)owner { extraCell = nil; extraArt = nil; }
@end
@interface _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer : UICollectionViewCell
@end
@implementation _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
@end
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
BOOL SGEnabled(NSString *key) { return YES; }
UIColor *SGRAccentColor(void) { return nil; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return SGFindIdentifier(root, identifier, key); }
static BOOL solid;
BOOL UIAccessibilityIsReduceTransparencyEnabled(void) { return solid; }

int main(void) {
    @autoreleasepool {
        Class covers = objc_allocateClassPair(FixtureCovers.class, "SGRAnimatedCovers", 0);
        HARNESS_CHECK(covers);
        objc_registerClassPair(covers);
        UICollectionViewCell *cell = [[_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer alloc]
            initWithFrame:CGRectMake(0,0,402,80)];
        cell.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
        UIView *thumb = [[UIView alloc] initWithFrame:CGRectMake(322,8,64,64)];
        UIView *fill = [[UIView alloc] initWithFrame:thumb.bounds];
        fill.backgroundColor = UIColor.redColor;
        [cell.contentView addSubview:row];
        [row addSubview:thumb];
        [thumb addSubview:fill];
        for (NSString *identifier in @[@"AddArtist.Row.Library", @"AddPodcast.Row.Library", @"AddEvent.Row.Library", @"ImportMusic.Row.Library"]) {
            thumb.accessibilityIdentifier = @"Artwork.Row.Library";
            row.accessibilityIdentifier = identifier;
            solid = NO;
            [cell layoutSubviews];
            UIView *pane = thumb.subviews.firstObject;
            HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && !pane.userInteractionEnabled &&
                          CGColorGetAlpha(fill.backgroundColor.CGColor) == 0);
            HARNESS_CHECK(extraArt == thumb && extraCell == cell);
            CALayer *line = cell.layer.sublayers.lastObject;
            HARNESS_CHECK(!line.hidden && CGRectGetMinX(line.frame) == 0 && CGRectGetMaxX(line.frame) == 310);
            solid = YES;
            [cell layoutSubviews];
            HARNESS_CHECK(!pane.superview);
            pane = thumb.subviews.firstObject;
            HARNESS_CHECK([pane.backgroundColor isEqual:SGRSolidGlassFill()] && pane != fill);
            [cell prepareForReuse];
            HARNESS_CHECK(!pane.superview && [fill.backgroundColor isEqual:UIColor.redColor] && !extraCell);
            row.accessibilityIdentifier = @"Album.Row.Library";
            [cell layoutSubviews];
            HARNESS_CHECK(thumb.subviews.count == 1 && extraArt == thumb);
            row.accessibilityIdentifier = identifier;
            [cell layoutSubviews];
            pane = thumb.subviews.firstObject;
            thumb.accessibilityIdentifier = @"Components.UI.CardLibrary.Artwork";
            [cell layoutSubviews];
            HARNESS_CHECK(!pane.superview && [fill.backgroundColor isEqual:UIColor.redColor] && line.hidden && !extraArt);
        }
        thumb.accessibilityIdentifier = @"Artwork.Row.Library";
        row.accessibilityIdentifier = @"AddArtist.Row.Library";
        [cell layoutSubviews];
        fill.backgroundColor = nil;
        row.accessibilityIdentifier = @"Album.Row.Library";
        [cell layoutSubviews];
        HARNESS_CHECK(thumb.subviews.count == 1 && !fill.backgroundColor && !fill.layer.backgroundColor);
        thumb.accessibilityIdentifier = @"Artwork.Row.Library";
        thumb.bounds = CGRectMake(0,0,48,48);
        [cell layoutSubviews];
        HARNESS_CHECK(thumb.subviews.count == 1 && extraArt == thumb);
        puts("PASS four Add thumbnails, Kit transparency, reuse and reconfiguration, RTL hairline and ExtraCovers");
    }
    return 0;
}
