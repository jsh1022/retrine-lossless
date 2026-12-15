// The lyrics card under the player on glass ("Glass lyrics" on the Lyrics page).
//
// Card (trees/now-playing.txt): a Lyrics_CardElementImpl.CardView inside an
// Element_List.CollectionViewCell 370x316. The cell is the painted surface with the 16pt corners,
// so the pane fills it and the cell's own clipping cuts the corners. The page the card expands into
// is Native/Lyrics/LyricsPage.x's.
#import "Core/SGCore.h"
#import "NowPlaying.h"
#import "Native/Appearance/Repaint.h"

static const CGFloat kCardRadius = 16;
<<<<<<< HEAD
static char kCardGlassKey;
=======
static char kCardGlassKey, kCardRefreshKey;
static char kCardKey, kPaintKey;

static void releaseCard(UIView *cell) {
    UIView *card = objc_getAssociatedObject(cell, &kCardKey);
    if (card) SGViewClearPendingRefresh(card, &kCardRefreshKey);
    UIView *glass = objc_getAssociatedObject(cell, &kCardGlassKey);
    if (!glass) return;
    if (sg_lyricsCardRoot == cell) sg_lyricsCardRoot = nil;
    [glass removeFromSuperview];
    [(SGCardPaint *)objc_getAssociatedObject(cell, &kPaintKey) restore];
    objc_setAssociatedObject(cell, &kPaintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &kCardKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &kCardGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC12Element_List18CollectionViewCell
- (void)prepareForReuse {
    releaseCard((UIView *)self);
    %orig;
}
- (void)layoutSubviews {
    UIView *cell = (UIView *)self;
    UIView *card = objc_getAssociatedObject(cell, &kCardKey);
    if (card && ![card isDescendantOfView:cell]) releaseCard(cell);
    %orig;
}
%end
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3

#pragma mark - the card in the player's scroll list

// The cell around the card, the view Spotify paints and rounds.
static UIView *cellAround(UIView *view) {
    static Class cell;
    if (!cell) cell = NSClassFromString(@"_TtC12Element_List18CollectionViewCell");
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:cell]) return v;
    }
    return nil;
}

static void applyCardGlass(UIView *card) {
    if (!SGFlag(SGKeyLyricsCard, NO)) return;
    UIView *cell = cellAround(card);
    // A card PlayerDeclutter.x collapsed reports no height; leave it alone.
    if (!cell || cell.bounds.size.height < 40) return;
    // Spotify repaints the card with the album color when the track changes, which is no layout
    // pass of its own; Native/Appearance/Repaint.x keeps it clear in between.
<<<<<<< HEAD
=======
    SGCardPaint *paint = objc_getAssociatedObject(cell, &kPaintKey);
    if (!paint) {
        paint = [SGCardPaint new];
        objc_setAssociatedObject(cell, &kPaintKey, paint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(cell, &kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    sg_lyricsCardRoot = cell;
    SGStripBackgrounds(cell);
    UIVisualEffectView *glass = SGGlassFor(cell, &kCardGlassKey);
    // Dark whatever the system is set to, as the player's header panes are (Player.x): light glass under
    // white lyrics otherwise, on a phone in light mode.
    if (glass.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    glass.frame = cell.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    SGShapeGlass(glass, kCardRadius, NO);
}

%hook _TtC22Lyrics_CardElementImpl8CardView
- (void)didMoveToWindow {
    %orig;
    SGViewFlushPendingRefresh((UIView *)self, &kCardRefreshKey);
}
- (void)layoutSubviews {
    %orig;
    if (!SGFlag(SGKeyLyricsCard, NO)) return;
    UIView *card = (UIView *)self;
    if (!SGViewForegroundActive(card)) {
        SGViewDeferRefresh(card, &kCardRefreshKey, ^(UIView *host) {
            applyCardGlass(host);
        });
        return;
    }
    SGViewClearPendingRefresh(card, &kCardRefreshKey);
    applyCardGlass(card);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC22Lyrics_CardElementImpl8CardView",
        @"_TtC12Element_List18CollectionViewCell",
    ]);
}
