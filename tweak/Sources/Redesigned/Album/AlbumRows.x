// Album redesign: the track rows on the field, the way the Music app has them -- no surface of their own
// and a hairline from the text's edge between one row and the next.
//
// Tree (trees/clean/album/03.txt:524-575): every row of the page is an Element_List.CollectionViewCell
// holding an Encore.ListRow, id=Components.UI.RetrievalRowElementUI, with the title
// (EncoreConsumerMobile.View.Granular.Title), the artists under it (…Granular.Subtitle) and, at the
// trailing edge, Components.UI.ContextMenuButton. A loaded 9.1.90 row carries neither Granular identifier: its
// title and artists are RetrievalRowKit's TitleView and SubtitleView (titleOf, subtitleOf). An album row carries no artwork -- every track on the
// page shares the cover the header is already showing -- so the hairline runs from the page's own margin,
// where the text starts.
//
// The row's paint is cleared here rather than left to the Kit's repaint hook, which only hears about a
// color when Spotify sets it and not when a reused cell already carries one.
//
// Spotify's type and its spacing are left alone: the row is 56pt for a title of 13pt, and a larger font of
// the Kit's would be cut off by the box the element framework measured for it.
//
// **The artist line, where it only repeats the album's.** The Music app shows a track's title alone on a
// standard album, so the line goes where AlbumCredits.m finds it says nothing the header does not. It goes by
// alpha on the Subtitle wrapper: Encore sets its inner label's alpha again later, `hidden` inside its stacks
// crashes, and the row keeps the height Spotify measured for it. The title is moved down to the middle of the
// row by a translation. The explicit badge is a sibling of the line, not inside it, so it is drawn again as a
// picture after the title's text, 4pt on, and the badge itself goes by alpha; the title is narrowed by the
// badge's room so a long one cannot run under it or under ⋯. Right to left, all of it the other way round.
// The row's own accessibility label still names the artists and says explicit; the picture is not an element.
//
// **Play counts.** A track played in Listening stats shows its count as "⏵︎ 12", in the secondary color on
// the row's middle just before ⋯ (after the green check Spotify puts there on a liked track), as small as the row's
// own type allows; none for a track never played. The
// count is the album's title and the row's title matched in the log (AlbumPlays.m), so the rows are laid out
// again when the header's title arrives and when the counts change. The title and the artist line are narrowed
// so neither runs under it. This is done before the artist line's change, which then measures the narrowed
// title, and put back after it. That is the In the row place of the Albums page's Play counts; In menu the row shows
// none, and its ⋯ tells AlbumPlaysMenu.x which track the sheet it opens is for.
//
// Everything changed is put back at the start of the cell's next pass and when the cell is prepared for reuse,
// which also asks for a pass: Spotify can show a cached row again at the same size without one, and the last
// row's state would stay on it.
//
// **⋯ in the page's colour.** The row's ⋯ (Components.UI.ContextMenuButton, its glyph the image view inside it) is drawn
// in a soft tint of the page's colour: OKLab lightness 0.80 (0.88 with Increase Contrast), the page's hue, chroma held
// to 0.08 and to what sRGB holds there. A template glyph takes it as its tint. Spotify also ships the glyph with its colour baked into the picture,
// which a tint does not reach: then a layer of the colour lies over the glyph in its superlayer, masked by the glyph's
// own picture at its scale and gravity, and an empty mask of this file's hides the glyph's own paint -- only where the
// glyph has no mask already; one someone else put there leaves the glyph alone. Unlike the rest this is kept from pass
// to pass, each property set only when it differs, and taken off (the tint and the mask put back only where they are
// still this file's) when the picture is replaced or gone, the row is laid out anywhere but an album's page, or a pass
// runs while the app is not active. The button, its action, its menu and what VoiceOver reads are Spotify's.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Shared/Player/PlayerState.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRCoverRead.h"
#import "Album.h"
#import "AlbumSpotifyCounts.h"

// The existing Shared/AlbumQueue Swift identity reader; no title or navigation-stack guessing.
@interface SGAlbumQueuePage : NSObject
+ (NSString *)albumURI:(id)controller;
@end

// Under the text rather than the whole row, as the Music app draws it; the trailing end clears the page
// margin.
static const CGFloat kHairline = 0.5;
// Between the end of the title's text and the badge drawn after it.
static const CGFloat kBadgeGap = 4;
<<<<<<< HEAD
static const CGFloat kCountTextGap = 8, kAlbumCountActionInset = 3, kAlbumCountMenuInset = 2;
=======
static const CGFloat kCountTextGap = 8, kAlbumCountActionInset = 8.3, kAlbumCountMenuInset = 5.3;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3

static char kRowKey, kSubtitleKey, kLineKey, kTitleKey, kBadgeKey, kAgeBadgeKey, kArtistKey, kChangeKey, kRowSizeKey;
static char kAlbumKey, kMenuKey, kCountKey, kCountChangeKey;
static NSMutableSet<NSString *> *sg_loggedMenus;

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

static void applyHairline(UIView *row) {
    CALayer *line = objc_getAssociatedObject(row, &kLineKey);
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(row, &kLineKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    line.backgroundColor = SGRHairline().CGColor;
    if (line.superlayer != row.layer) [row.layer addSublayer:line];
    CGRect bounds = row.bounds;
    CGRect frame = CGRectMake(SGRSideMargin, bounds.size.height - kHairline,
                              MAX(0, bounds.size.width - 2 * SGRSideMargin), kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

#pragma mark - the artist line

// What a row's credit change touched, and what each was before, to be put back.
@interface SGRCreditChange : NSObject
@property (nonatomic, weak) UIView *subtitle, *badge, *otherBadge;
@property (nonatomic, weak) UILabel *title;
@property (nonatomic) CGFloat subtitleAlpha, badgeAlpha, otherBadgeAlpha;
@property (nonatomic) CGRect titleFrame, narrowFrame;
@property (nonatomic) CGAffineTransform shift;
@property (nonatomic, strong) UIImageView *drawnBadge;
@end

@implementation SGRCreditChange
@end

// The badge picture a row keeps from one pass to the next, with how the source badge looked when it was drawn.
@interface SGRDrawnBadge : NSObject
@property (nonatomic, strong) UIImageView *view;
@property (nonatomic, weak) UIView *source;
@property (nonatomic) SGRExplicitBadgeStyle style;
@property (nonatomic) CGSize size;
@property (nonatomic) CGFloat alpha;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic, strong) UIColor *tint, *fill;
// Hide explicit badge swaps this for a transparent one (Kit/SGRExplicitBadge.x), which the picture takes with it.
@property (nonatomic, strong) CALayer *mask;
@end

@implementation SGRDrawnBadge
@end

static BOOL hidesCredits(void) {
    static NSInteger on = -1;
    if (on < 0) on = SGEnabled(SGRKeyAlbumHideTrackArtists);
    return on;
}

// The one label under `view`, itself included, with text in it; nil for none or for more than one.
static UILabel *onlyLabel(UIView *view) {
    __block UILabel *found = nil;
    __block NSUInteger count = 0;
    SGForEachView(view, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        NSString *text = [((UILabel *)v).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length) return;
        found = (UILabel *)v;
        count++;
    });
    return count == 1 ? found : nil;
}

static char kListTitleCell, kListTitleState;

@interface SGRListTitle : NSObject
@property (nonatomic, copy) NSString *originalText;
@property (nonatomic, copy) NSAttributedString *originalAttributes;
@property (nonatomic, copy) NSString *shownText;
@property (nonatomic, copy) NSAttributedString *shownAttributes;
@property (nonatomic) BOOL updating;
@end
@implementation SGRListTitle
@end

static BOOL showsListTitle(UILabel *label, SGRListTitle *state) {
    return state.shownText && [label.text isEqualToString:state.shownText] &&
        (!state.shownAttributes || [label.attributedText isEqualToAttributedString:state.shownAttributes]);
}

static NSString *originalListTitle(UILabel *label) {
    SGRListTitle *state = objc_getAssociatedObject(label, &kListTitleState);
    return showsListTitle(label, state) ? state.originalText : label.text;
}

static void simplifyListTitle(UILabel *label) {
    SGRListTitle *state = objc_getAssociatedObject(label, &kListTitleState);
    if (!state || state.updating || showsListTitle(label, state)) return;
    state.originalText = label.text;
    state.originalAttributes = label.attributedText;
    state.shownAttributes = nil;
    NSString *shortened = SGLyricsSimplifiedTitle(state.originalText);
    state.shownText = nil;
    if (!shortened.length || [shortened isEqualToString:state.originalText]) return;
    state.shownText = shortened;
    state.updating = YES;
    NSRange range = [state.originalText rangeOfString:shortened];
    if (state.originalAttributes && range.location != NSNotFound) {
        label.attributedText = [state.originalAttributes attributedSubstringFromRange:range];
        state.shownAttributes = label.attributedText;
    } else {
        label.text = shortened;
    }
    state.updating = NO;
}

void SGRRestoreListTrackTitle(UIView *cell) {
    UILabel *label = objc_getAssociatedObject(cell, &kListTitleCell);
    if (!label) return;
    SGRListTitle *state = objc_getAssociatedObject(label, &kListTitleState);
    objc_setAssociatedObject(cell, &kListTitleCell, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kListTitleState, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (showsListTitle(label, state)) {
        if (state.originalAttributes) label.attributedText = state.originalAttributes;
        else label.text = state.originalText;
    }
}

void SGRShowListTrackTitle(UIView *cell, UILabel *label) {
    if (objc_getAssociatedObject(cell, &kListTitleCell) != label) {
        SGRRestoreListTrackTitle(cell);
        if (!label) return;
        objc_setAssociatedObject(cell, &kListTitleCell, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label, &kListTitleState, [SGRListTitle new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveText(label, ^(UILabel *updated) { simplifyListTitle(updated); });
    }
    if (label) simplifyListTitle(label);
}

static char kLoadedTitleKey, kLoadedSubtitleKey;

// A loading row names its title Granular.Title; a loaded 9.1.90 row has no such identifier and draws it in
// RetrievalRowKit's TitleView instead (AlbumNotes.m reads both the same way).
static UILabel *titleOf(UIView *row) {
    static Class loaded;
    if (!loaded) loaded = NSClassFromString(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView");
    UIView *title = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", &kTitleKey)
        ?: SGFindRemembered(row, &kLoadedTitleKey, ^BOOL(UIView *v) { return loaded && [v isKindOfClass:loaded]; });
    return onlyLabel(title);
}

// The artist line the same way: Granular.Subtitle, or a loaded 9.1.90 row's SubtitleView. Only the count keeps clear
// of it; the artist line's change needs the Granular wrapper, whose sibling the explicit badge is.
static UIView *subtitleOf(UIView *row) {
    static Class loaded;
    if (!loaded) loaded = NSClassFromString(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView");
    return SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle", &kSubtitleKey)
        ?: SGFindRemembered(row, &kLoadedSubtitleKey, ^BOOL(UIView *v) { return loaded && [v isKindOfClass:loaded]; });
}

// The badge as it draws, rendered the moment before it goes: an unplayable row's is grayed, so it is not cached.
static UIImage *pictureOf(UIView *badge) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat formatForTraitCollection:badge.traitCollection];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:badge.bounds.size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [badge.layer renderInContext:context.CGContext];
    }];
}

static BOOL sameColor(UIColor *a, UIColor *b) {
    return a == b || [a isEqual:b];
}

static char kDrawnKey;

static void dropDrawnBadge(UIView *cell) {
    SGRDrawnBadge *kept = objc_getAssociatedObject(cell, &kDrawnKey);
    if (!kept) return;
    [kept.view removeFromSuperview];
    objc_setAssociatedObject(cell, &kDrawnKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The row's picture of `badge`: the one it already has while the badge is the same view and looks the same (size,
// traits, tint, fill, alpha and mask), else a new one drawn now.
static UIImageView *drawnBadgeFor(UIView *cell, UIView *badge, SGRExplicitBadgeStyle style) {
    SGRDrawnBadge *kept = objc_getAssociatedObject(cell, &kDrawnKey);
    if (kept && kept.style == style && kept.source == badge && CGSizeEqualToSize(kept.size, badge.bounds.size) && kept.alpha == badge.alpha
        && [kept.traits isEqual:badge.traitCollection] && sameColor(kept.tint, badge.tintColor)
        && sameColor(kept.fill, badge.backgroundColor) && kept.mask == badge.layer.mask) return kept.view;
    dropDrawnBadge(cell);
    kept = [SGRDrawnBadge new];
    kept.style = style;
    UIImage *image = style == SGRExplicitBadgeSpotify ? pictureOf(badge)
        : SGRExplicitBadgeImage(style, MIN(badge.bounds.size.width, badge.bounds.size.height), SGRSecondary());
    kept.view = [[UIImageView alloc] initWithImage:image];
    kept.view.contentMode = UIViewContentModeScaleAspectFit;
    kept.view.userInteractionEnabled = NO;
    kept.view.isAccessibilityElement = NO;
    kept.source = badge;
    kept.size = badge.bounds.size;
    kept.alpha = badge.alpha;
    kept.traits = badge.traitCollection;
    kept.tint = badge.tintColor;
    kept.fill = badge.backgroundColor;
    kept.mask = badge.layer.mask;
    objc_setAssociatedObject(cell, &kDrawnKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return kept.view;
}

// Puts back what the last change took, except the drawn badge, which the pass that follows keeps or drops. YES when
// there was one.
static BOOL restoreCredit(UIView *cell) {
    SGRCreditChange *change = objc_getAssociatedObject(cell, &kChangeKey);
    if (!change) return NO;
    objc_setAssociatedObject(cell, &kChangeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The transform before the frame, which is meaningless under one. Each only where it is still this change's:
    // a pass of Spotify's since may have put its own there.
    UILabel *title = change.title;
    if (title && CGAffineTransformEqualToTransform(title.transform, change.shift)) title.transform = CGAffineTransformIdentity;
    if (title && !CGRectIsNull(change.narrowFrame) && CGRectEqualToRect(title.frame, change.narrowFrame)) title.frame = change.titleFrame;
    if (change.subtitle.alpha == 0) change.subtitle.alpha = change.subtitleAlpha;
    if (change.badge.alpha == 0) change.badge.alpha = change.badgeAlpha;
    if (change.otherBadge.alpha == 0) change.otherBadge.alpha = change.otherBadgeAlpha;
    return YES;
}

// The rows on screen were laid out against what the header said before; the rest are laid out as they come.
static void layOutRowsAgain(UIView *page) {
    SGForEachView(page, ^(UIView *v) {
        if ([v isKindOfClass:%c(_TtC12Element_List18CollectionViewCell)]) [v setNeedsLayout];
    });
}

static char kMotionRowKey, kMotionBatchDepth, kMotionPageKey, kMotionOwnerKey;
static const NSUInteger kMotionPagePairs = 8;

@interface SGRAlbumMotionLifetime : NSObject
@property (nonatomic, copy) NSString *album, *releaseID;
@property (nonatomic) BOOL headerOnly;
@property (nonatomic, strong) NSMutableSet *pairs;
@end
@implementation SGRAlbumMotionLifetime
@end

static void observeRelease(SGRAlbumMotionLifetime *state, NSString *album, NSString *releaseID) {
    if ((state.album && album && ![state.album isEqual:album]) ||
        (state.releaseID && releaseID && ![state.releaseID isEqual:releaseID])) state.headerOnly = YES;
    if (!state.album && album) state.album = album;
    if (!state.releaseID && releaseID) state.releaseID = releaseID;
}

// A replaced hero must not forget the page's album, nor may a reparented list
// bring rows from its previous owner. The state holds no view or callback.
static SGRAlbumMotionLifetime *bindMotionOwner(UIView *page, UIView *owner) {
    SGRAlbumMotionLifetime *state = objc_getAssociatedObject(page, &kMotionPageKey);
    if (!state) {
        state = [SGRAlbumMotionLifetime new];
        objc_setAssociatedObject(page, &kMotionPageKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRAlbumMotionLifetime *prior = objc_getAssociatedObject(owner, &kMotionOwnerKey);
    if (state != prior) {
        observeRelease(state, prior.album, prior.releaseID);
        if (prior.headerOnly) state.headerOnly = YES;
        objc_setAssociatedObject(owner, &kMotionOwnerKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

void SGRAlbumMotionHeader(UIView *page, UIView *hero, NSString *albumKey, NSString *releaseID) {
    if (!page) return;
    SGRAlbumMotionLifetime *state = bindMotionOwner(page, hero);
    observeRelease(state, albumKey, releaseID);
    if (state.headerOnly) objc_setAssociatedObject(page, &kMotionRowKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

BOOL SGRAlbumMotionRowsAllowed(UIView *page) {
    SGRAlbumMotionLifetime *state = objc_getAssociatedObject(page, &kMotionPageKey);
    return state.album != nil && !state.headerOnly;
}

void SGRAlbumResetMotionEvidence(UIView *page) {
    SGRAlbumMotionLifetime *state = objc_getAssociatedObject(page, &kMotionPageKey);
    [state.pairs removeAllObjects];
}

void SGRAlbumWaitForMotionRow(UIView *page, BOOL evaluating, BOOL (^use)(NSString *, NSString *)) {
    if (!page) return;
    SGRAlbumMotionLifetime *state = objc_getAssociatedObject(page, &kMotionPageKey);
    if (!use || !SGRAlbumMotionRowsAllowed(page) || state.pairs.count >= kMotionPagePairs) {
        objc_setAssociatedObject(page, &kMotionRowKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }
    if (evaluating && !state.pairs) state.pairs = [NSMutableSet set];
    BOOL (^offer)(NSArray *) = ^BOOL(NSArray *pair) {
        if (!evaluating) return use(pair[0], pair[1]);
        if ([state.pairs containsObject:pair]) return NO;
        [state.pairs addObject:pair];
        return use(pair[0], pair[1]) || state.pairs.count >= kMotionPagePairs;
    };
    objc_setAssociatedObject(page, &kMotionRowKey, offer, OBJC_ASSOCIATION_COPY_NONATOMIC);
    layOutRowsAgain(page); // existing rows may have laid out while the header search was pending
}

static NSArray *motionEvidence(UIView *row) {
    NSString *song = originalListTitle(titleOf(row)), *credit = onlyLabel(subtitleOf(row)).text;
    if (!song.length || !credit.length) return nil;
    return @[[credit stringByReplacingOccurrencesOfString:@" 및 " withString:@", "], song];
}

static void offerMotionRow(UICollectionViewCell *cell, UIView *row, UIView *page) {
    NSString *kind = row.accessibilityIdentifier;
    if (![kind isEqual:@"Components.UI.RetrievalRowElementUI_Loaded"] && ![kind isEqual:@"Components.UI.RetrievalRowElementUI"]) return;
    // The device tree's track cell belongs directly to the template's list, not a carousel
    // or a header's nested collection. Recheck the live ancestry, not a recycled cell's cached place.
    UICollectionView *list = (id)cell.superview;
    if (![list isKindOfClass:UICollectionView.class] ||
        ![list.superview isKindOfClass:%c(_TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView)] ||
        SGRAlbumPageOf(list.superview) != page) return;
    if (bindMotionOwner(page, list).headerOnly) {
        objc_setAssociatedObject(page, &kMotionRowKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }
    BOOL (^use)(NSArray *) = objc_getAssociatedObject(page, &kMotionRowKey);
    if (!use || cell.hidden || [objc_getAssociatedObject(list, &kMotionBatchDepth) unsignedIntegerValue] ||
        ![list indexPathForCell:cell]) return;
    NSArray *pair = motionEvidence(row);
    if (!pair) return;
    if (use(pair) && objc_getAssociatedObject(page, &kMotionRowKey) == use)
        objc_setAssociatedObject(page, &kMotionRowKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

void SGRAlbumSetArtist(UIView *view, NSString *artist) {
    UIView *page = SGRAlbumPageOf(view);
    NSString *known = objc_getAssociatedObject(page, &kArtistKey);
    if (!page || known == artist || [known isEqualToString:artist]) return;
    objc_setAssociatedObject(page, &kArtistKey, artist, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (hidesCredits()) layOutRowsAgain(page);
}

static UIView *visibleBadge(UIView *row, NSString *identifier, const void *key) {
    UIView *badge = SGRFindByIdentifier(row, identifier, key);
    if (CGRectIsEmpty(badge.bounds)) return nil;
    for (UIView *v = badge; v && v != row; v = v.superview)
        if (v.hidden || v.alpha <= 0.01) return nil;
    return badge;
}

static void applyCredit(UIView *cell, UIView *row, UIView *page) {
    NSString *album = objc_getAssociatedObject(page, &kArtistKey);
    if (!album) return;
    UIView *subtitle = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle", &kSubtitleKey);
    UILabel *title = onlyLabel(SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", &kTitleKey));
    UILabel *artist = onlyLabel(subtitle);
    if (!title || !artist || !SGRCreditRepeatsAlbum(album, artist.text, originalListTitle(title))) return;
    // Mid animation the title's frame is not where it is going.
    if (!CGAffineTransformIsIdentity(title.transform) || title.layer.animationKeys.count) return;

    UIView *e = visibleBadge(row, @"Components.UI.ExplicitIcon", &kBadgeKey);
    UIView *age = visibleBadge(row, @"Components.UI.19andOverIcon", &kAgeBadgeKey);
    SGRExplicitBadgeStyle style = SGRExplicitBadgeStyleNow();
    UIView *badge = style == SGRExplicitBadgeHidden ? nil : (e ?: age);
    CGRect frame = title.frame;
    CGFloat room = badge ? badge.bounds.size.width + kBadgeGap : 0;
    if (frame.size.width - room < title.font.lineHeight) return;
    NSTextAlignment alignment = title.textAlignment;
    BOOL rtl = title.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL textAtRight = alignment == NSTextAlignmentRight || (alignment == NSTextAlignmentNatural && rtl);
    CGFloat narrowWidth = frame.size.width - room;
    CGSize text = [title textRectForBounds:CGRectMake(0, 0, narrowWidth, CGFLOAT_MAX) limitedToNumberOfLines:title.numberOfLines].size;
    // ponytail: one line only. A wrapped title's last line ends somewhere this does not measure, so its badge
    // would be placed against the widest line; such a row keeps its artist line instead.
    if (badge && (alignment == NSTextAlignmentCenter || text.height > title.font.lineHeight * 1.5)) return;

    SGRCreditChange *change = [SGRCreditChange new];
    change.subtitle = subtitle;
    change.subtitleAlpha = subtitle.alpha;
    change.title = title;
    change.titleFrame = frame;
    change.narrowFrame = CGRectNull;
    subtitle.alpha = 0;
    if (badge) {
        CGRect narrow = frame;
        narrow.size.width = narrowWidth;
        if (rtl) narrow.origin.x += room;
        title.frame = narrow;
        change.narrowFrame = narrow;
    }
    CGFloat scale = row.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGPoint centre = [title.superview convertPoint:title.center toView:row];
    CGFloat dy = round((CGRectGetMidY(row.bounds) - centre.y) * scale) / scale;
    change.shift = CGAffineTransformMakeTranslation(0, dy);
    title.transform = change.shift;

    if (badge) {
        UIImageView *drawn = drawnBadgeFor(cell, badge, style);
        CGSize size = badge.bounds.size;
        CGFloat textWidth = MIN(ceil(text.width), narrowWidth);
        CGFloat x = textAtRight ? narrowWidth - textWidth - kBadgeGap - size.width : textWidth + kBadgeGap;
        CGRect inTitle = CGRectMake(x, (title.bounds.size.height - size.height) / 2, size.width, size.height);
        // Through the title, whose transform the conversion takes along.
        drawn.frame = [title convertRect:inTitle toView:row];
        if (drawn.superview != row) [row addSubview:drawn];
        change.drawnBadge = drawn;
        change.badge = badge;
        change.badgeAlpha = badge.alpha;
        badge.alpha = 0;
        if (e && age) {
            change.otherBadge = age;
            change.otherBadgeAlpha = age.alpha;
            age.alpha = 0;
        }
    }
    objc_setAssociatedObject(cell, &kChangeKey, change, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    static BOOL logged;
    if (!logged) {
        logged = YES;
        SGLog(@"redesign album: a track's artist line hidden as the album's, badge %@", badge ? @"moved up" : @"none");
    }
}

#pragma mark - play counts

static SGRAlbumPlayCountsPlace countsPlace(void) {
    static NSInteger place = -1;
    if (place < 0) place = SGRAlbumPlayCountsWhere();
    return (SGRAlbumPlayCountsPlace)place;
}

// The album pages that have had a title, to lay out again when the counts change.
static char kAlbumCountWidthKey;

static NSHashTable<UIView *> *countedPages(void) {
    static NSHashTable<UIView *> *pages;
    if (!pages) pages = [NSHashTable weakObjectsHashTable];
    return pages;
}

static NSString *pageAlbumURI(UIView *page) {
    NSString *uri;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        uri = [NSClassFromString(@"SGAlbumQueuePage") albumURI:r];
        if (uri) break;
    }
    return uri;
}

static SGRAlbumCountPage *spotifyCountsForPage(UIView *page) {
    static char key;
    SGRAlbumCountPage *counts = objc_getAssociatedObject(page, &key);
    if (!counts) {
        counts = [[SGRAlbumCountPage alloc] initWithStore:SGRAlbumSpotifyCountsStore()];
        objc_setAssociatedObject(page, &key, counts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSString *uri = pageAlbumURI(page);
    __weak UIView *weakPage = page;
    [counts followAlbum:uri changed:^{
        UIView *page = weakPage;
        if (page) {
            objc_setAssociatedObject(page, &kAlbumCountWidthKey, nil, OBJC_ASSOCIATION_ASSIGN);
            layOutRowsAgain(page);
        }
        [NSNotificationCenter.defaultCenter postNotificationName:SGRAlbumPlayCountsDidChangeNotification object:nil];
    }];
    return counts;
}

static BOOL sg_trackNumbers;
static char kIndexAlbum, kTrackIndex;
static void followTrackIndex(UIView *page) {
    NSString *uri = pageAlbumURI(page);
    NSString *previous = objc_getAssociatedObject(page, &kIndexAlbum);
    if (previous == uri || [previous isEqual:uri]) return;
    objc_setAssociatedObject(page, &kIndexAlbum, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(page, &kTrackIndex, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    layOutRowsAgain(page);
    if (!uri) return;
    __weak UIView *weakPage = page;
    [SGRAlbumSpotifyCountsStore() loadTrackIndex:uri completion:^(SGRAlbumTrackIndex *index) {
        UIView *page = weakPage;
        if (![objc_getAssociatedObject(page, &kIndexAlbum) isEqual:uri]) return;
        objc_setAssociatedObject(page, &kTrackIndex, index, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (index) layOutRowsAgain(page);
    }];
}

void SGRAlbumSetTitle(UIView *view, NSString *title) {
    UIView *page = SGRAlbumPageOf(view);
    if (sg_trackNumbers && page) followTrackIndex(page);
    if (page && countsPlace() != SGRAlbumPlayCountsOff && SGRAlbumUsesSpotifyCounts()) {
        spotifyCountsForPage(page);
        return;
    }
    NSString *known = objc_getAssociatedObject(page, &kAlbumKey);
    if (!page || countsPlace() == SGRAlbumPlayCountsOff || known == title || [known isEqualToString:title]) return;
    objc_setAssociatedObject(page, &kAlbumKey, title, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(page, &kAlbumCountWidthKey, nil, OBJC_ASSOCIATION_ASSIGN);
    if (countsPlace() == SGRAlbumPlayCountsInMenu) {
        // No row asks for a count before a ⋯ is touched; the first ask starts reading the log, so it is read by then.
        SGRAlbumPlayCount(title, nil);
        return;
    }
    [countedPages() addObject:page];
    layOutRowsAgain(page);
}

// In menu: a row's ⋯ says which track the sheet it opens is for (AlbumPlaysMenu.x) as it sends its action, before
// Spotify's runs: a finger's tap, VoiceOver's activation, Full Keyboard Access and Switch Control all go through
// UIControl's sendAction, where a touch-down target would miss every one but the finger. A row's pass flags its ⋯
// as watched, so every other control pays one associated-object read. The cell holds the ⋯ it flagged and takes the
// flag back as it is prepared for reuse or laid out as anything but an album's track row; and the action checks the
// row again, so a ⋯ that is no longer an album track's leaves whatever mark there is alone.
static char kWatchedKey, kWatchedMenuKey;

static void unwatch(UIView *cell) {
    UIView *menu = objc_getAssociatedObject(cell, &kWatchedMenuKey);
    if (!menu) return;
    objc_setAssociatedObject(menu, &kWatchedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &kWatchedMenuKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIView *cellOf(UIView *view) {
    Class cellClass = %c(_TtC12Element_List18CollectionViewCell);
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:cellClass]) return v;
    }
    return nil;
}

static void markIfWatched(UIControl *control) {
    if (!objc_getAssociatedObject(control, &kWatchedKey)) return;
    UICollectionViewCell *cell = (UICollectionViewCell *)cellOf(control);
    UIView *page = cell ? SGRAlbumPageOf(cell) : nil;
    NSString *album = page ? objc_getAssociatedObject(page, &kAlbumKey) : nil;
    UIView *row = control.superview;
    while (row && ![row.accessibilityIdentifier hasPrefix:@"Components.UI.RetrievalRow"]) row = row.superview;
    UILabel *title = titleOf(row);
    BOOL eligible = cell && objc_getAssociatedObject(cell, &kWatchedMenuKey) == control
        && SGRIsTrackContent(cell.contentView.subviews.firstObject) && (SGRAlbumUsesSpotifyCounts() || album.length) && title.text.length
        && [control.accessibilityIdentifier hasPrefix:@"Components.UI.ContextMenuButton"] && [row isDescendantOfView:cell];
    if (!eligible) {
        objc_setAssociatedObject(control, &kWatchedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (cell && objc_getAssociatedObject(cell, &kWatchedMenuKey) == control) unwatch(cell);
        return;
    }
    if (SGRAlbumUsesSpotifyCounts()) {
        SGRAlbumPlaysMarkSpotifyMenu(SGRAlbumTrackURIFromMenuIdentifier(control.accessibilityIdentifier), spotifyCountsForPage(page));
    } else SGRAlbumPlaysMarkMenu(album, originalListTitle(title));
}

%group SGRAlbumMenuActions
%hook UIControl
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    markIfWatched(self);
    %orig;
}

- (void)sendAction:(UIAction *)action {
    markIfWatched(self);
    %orig;
}
%end
%end

static void watchMenu(UIView *cell, UIView *row) {
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    if (!menu) return;
    if (![menu isKindOfClass:UIControl.class]) {
        SGLogOnce(&sg_loggedMenus, NSStringFromClass(menu.class), @"redesign album: a track's ⋯ is a %@, not a control: its plays stay off its sheet");
        return;
    }
    // The cell holds its own descendant: no cycle.
    objc_setAssociatedObject(menu, &kWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &kWatchedMenuKey, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL shownUnder(UIView *view, UIView *top);
static void refreshCountActions(UIView *view, BOOL selectionChanged);

// An action can move outside Spotify's narrow trailing stack. Forward a hit in its new
// position to the original control, leaving the count and the rest of the row transparent to touches.
@interface SGRTrackCountReach : UIView
@property (nonatomic, strong) NSMapTable<UIView *, NSArray<NSValue *> *> *actions;
@end

@implementation SGRTrackCountReach
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![self pointInside:point withEvent:event]) return nil;
    for (UIView *action in self.actions) {
        BOOL control = [action isKindOfClass:UIControl.class];
        if ((control && !((UIControl *)action).enabled) || ![action isDescendantOfView:self.superview] ||
            !shownUnder(action, self.superview)) continue;
        UIView *hit = [action hitTest:[action convertPoint:point fromView:self] withEvent:event];
        for (UIView *view = hit; view; view = view.superview) {
            if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).enabled) return hit;
            if (view == action) break;
        }
    }
    return nil;
}
@end

// A nested text view can restore its own bounds after the cell's
// layout. Keep the same trailing limit at text measurement and drawing time.
@interface SGRTrackTextLimit : NSObject
@property (nonatomic, weak) UIView *row;
@property (nonatomic) CGFloat edge;
@property (nonatomic) BOOL rtl;
@end

@implementation SGRTrackTextLimit
@end

static char kTrackTextLimitKey;

static CGRect trackTextRect(UILabel *label, CGRect rect, SGRTrackTextLimit *limit) {
    UIView *row = limit.row;
    if (!row || ![label isDescendantOfView:row]) return rect;
    CGFloat edge = [label convertPoint:CGPointMake(limit.edge, 0) fromView:row].x;
    if (limit.rtl) {
        CGFloat minX = MAX(CGRectGetMinX(rect), edge);
        rect.size.width = MAX(0, CGRectGetMaxX(rect) - minX);
        rect.origin.x = minX;
    } else {
        rect.size.width = MAX(0, MIN(CGRectGetMaxX(rect), edge) - CGRectGetMinX(rect));
    }
    return rect;
}

%hook UILabel
- (CGRect)textRectForBounds:(CGRect)bounds limitedToNumberOfLines:(NSInteger)lines {
    SGRTrackTextLimit *limit = objc_getAssociatedObject(self, &kTrackTextLimitKey);
    if (limit) bounds = trackTextRect(self, bounds, limit);
    return %orig(bounds, lines);
}

- (void)drawTextInRect:(CGRect)rect {
    SGRTrackTextLimit *limit = objc_getAssociatedObject(self, &kTrackTextLimitKey);
    if (!limit) { %orig; return; }
    CGRect clip = trackTextRect(self, self.bounds, limit);
    rect = CGRectIntersection(rect, clip);
    if (CGRectIsEmpty(rect)) return;
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (context) {
        CGContextSaveGState(context);
        CGContextClipToRect(context, clip);
    }
    %orig(rect);
    if (context) CGContextRestoreGState(context);
}
%end

// The original geometry is restored before Spotify lays out or reuses the cell.
@interface SGRCountChange : NSObject
@property (nonatomic, strong) UILabel *count;
@property (nonatomic, copy) NSArray<UILabel *> *limitedLabels;
@property (nonatomic, weak) UIView *row, *menu;
@property (nonatomic, copy) NSArray<UIView *> *actions;
@property (nonatomic) CGRect menuFrame, actionsFrame;
@property (nonatomic) BOOL layoutPending;
@property (nonatomic, strong) SGRTrackCountReach *reach;
@property (nonatomic, copy) NSArray<UIView *> *unclipped;
@end

@implementation SGRCountChange
@end

static void restoreCountActions(SGRCountChange *change) {
    [change.reach removeFromSuperview];
    for (UIView *action in change.reach.actions) {
        NSArray<NSValue *> *previous = [change.reach.actions objectForKey:action];
        if (CGAffineTransformEqualToTransform(action.transform, previous[1].CGAffineTransformValue))
            action.transform = previous[0].CGAffineTransformValue;
    }
    for (UIView *view in change.unclipped) view.clipsToBounds = YES;
    change.reach = nil;
    change.unclipped = nil;
}

BOOL SGRRestoreTrackCount(UIView *cell) {
    SGRCountChange *change = objc_getAssociatedObject(cell, &kCountChangeKey);
    if (!change) return NO;
    objc_setAssociatedObject(cell, &kCountChangeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [change.count removeFromSuperview];
    for (UILabel *label in change.limitedLabels) {
        objc_setAssociatedObject(label, &kTrackTextLimitKey, nil, OBJC_ASSOCIATION_ASSIGN);
        [label setNeedsDisplay];
    }
    restoreCountActions(change);
    return YES;
}

// Whether `view` draws, as far as its own and its ancestors' hidden and alpha say, up to `top`.
static BOOL shownUnder(UIView *view, UIView *top) {
    for (UIView *v = view; v && v != top; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
    }
    return YES;
}

static UIView *countActionStack(UIView *menu, UIView *row) {
    for (UIView *stack = menu.superview; stack && stack != row; stack = stack.superview) {
        if ([stack.accessibilityIdentifier isEqualToString:@"Encore.StackView"]) return stack;
    }
    return nil;
}

static CGRect framesOfViews(NSArray<UIView *> *views, UIView *row) {
    CGRect frame = CGRectNull;
    for (UIView *view in views)
        frame = CGRectUnion(frame, [row convertRect:view.bounds fromView:view]);
    return frame;
}

// Move visible trailing actions together, preserving their order and spacing. The ⋯ stays anchored.
static NSArray<UIView *> *countActions(UIView *menu, UIView *row, CGRect menuFrame, BOOL rtl) {
    NSMutableOrderedSet<UIView *> *actions = [NSMutableOrderedSet orderedSet];
    UIView *stack = countActionStack(menu, row);
    if (stack) {
        SGForEachView(stack, ^(UIView *view) {
            if ([view isKindOfClass:UIControl.class]) [actions addObject:(UIControl *)view];
        });
    }
    // A loading row can contain both a placeholder and the live button during first presentation.
    SGForEachView(row, ^(UIView *view) {
        if (![view.accessibilityIdentifier hasPrefix:@"Components.UI.AddToButton"] &&
            !SGClassNamed(view.class, @"AddToButton")) return;
        SGForEachView(view, ^(UIView *candidate) {
            if ([candidate isKindOfClass:UIControl.class]) [actions addObject:candidate];
        });
    });
    NSMutableArray<UIView *> *visible = [NSMutableArray array];
    for (UIView *action in actions) {
        if (action == menu || [action isDescendantOfView:menu] || [menu isDescendantOfView:action] ||
            CGRectIsEmpty(action.bounds) || !shownUnder(action, row)) continue;
        CGRect frame = [row convertRect:action.bounds fromView:action];
        if (rtl ? CGRectGetMidX(frame) <= CGRectGetMidX(menuFrame) : CGRectGetMidX(frame) >= CGRectGetMidX(menuFrame))
            continue;
        [visible addObject:action];
    }
    NSIndexSet *contained = [visible indexesOfObjectsPassingTest:^BOOL(UIView *action, NSUInteger index, BOOL *stop) {
        for (UIView *parent = action.superview; parent && parent != row; parent = parent.superview)
            if ([visible containsObject:parent]) return YES;
        return NO;
    }];
    [visible removeObjectsAtIndexes:contained];
    return visible;
}

static void moveCountActions(SGRCountChange *change, UIView *row, NSArray<UIView *> *actions,
                             CGRect actionsFrame, CGFloat shift) {
    if (shift != 0) {
        SGRTrackCountReach *reach = [[SGRTrackCountReach alloc] initWithFrame:actionsFrame];
        reach.accessibilityElementsHidden = YES;
        reach.actions = [NSMapTable weakToStrongObjectsMapTable];
        NSMutableArray<UIView *> *unclipped = [NSMutableArray array];
        for (UIView *action in actions) {
            CGPoint before = action.center;
            CGPoint inRow = [row convertPoint:before fromView:action.superview];
            inRow.x += shift;
            CGPoint after = [action.superview convertPoint:inRow fromView:row];
            // Spotify may lay out a save button again without laying out its cell.
            CGAffineTransform original = action.transform, shifted = original;
            shifted.tx += after.x - before.x;
            shifted.ty += after.y - before.y;
            [reach.actions setObject:@[[NSValue valueWithCGAffineTransform:original], [NSValue valueWithCGAffineTransform:shifted]] forKey:action];
            action.transform = shifted;
            for (UIView *parent = action.superview; parent && parent != row; parent = parent.superview) {
                if (!parent.clipsToBounds || CGRectContainsRect(parent.bounds, [parent convertRect:action.bounds fromView:action])) continue;
                parent.clipsToBounds = NO;
                [unclipped addObject:parent];
            }
        }
        change.reach = reach;
        change.unclipped = unclipped;
        [row addSubview:reach];
    }
}

// A save may reconfigure the button or its trailing stack without laying out the cell.
static void refreshCountActions(UIView *view, BOOL selectionChanged) {
    UIView *cell = view;
    SGRCountChange *change = nil;
    for (; cell; cell = cell.superview) {
        change = objc_getAssociatedObject(cell, &kCountChangeKey);
        if (change || [cell isKindOfClass:UICollectionViewCell.class]) break;
    }
    UIView *row = change.row, *menu = change.menu;
    if (!row || !menu || change.layoutPending || (view != row && ![view isDescendantOfView:row])) return;
    if (!selectionChanged) {
        BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGRect menuFrame = [row convertRect:menu.bounds fromView:menu];
        NSArray *actions = countActions(menu, row, menuFrame, rtl);
        if ([actions isEqualToArray:change.actions] && CGRectEqualToRect(menuFrame, change.menuFrame) &&
            CGRectEqualToRect(framesOfViews(actions, row), change.actionsFrame)) return;
    }
    change.layoutPending = YES;
    __weak UIView *weakCell = cell;
    __weak SGRCountChange *weakChange = change;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *cell = weakCell;
        SGRCountChange *change = weakChange;
        if (!change || objc_getAssociatedObject(cell, &kCountChangeKey) != change) return;
        change.layoutPending = NO;
        [cell setNeedsLayout];
    });
}

// The stack the ⋯ and the save button sit in lays out again when one of them comes or goes.
static void watchCountStack(UIView *menu, UIView *row) {
    UIView *stack = countActionStack(menu, row) ?: menu.superview;
    static char kObservedCountStack;
    if (stack && !objc_getAssociatedObject(stack, &kObservedCountStack) &&
        SGRObserveLayout(stack, ^(UIView *view) { refreshCountActions(view, NO); }))
        objc_setAssociatedObject(stack, &kObservedCountStack, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The save button's state can reach a row after the pass that placed its count, by a path none of the hooks here hears
// (hidden or alpha on it or on a parent, a view that is not a UIButton). A few looks just after the pass catch it; each
// does nothing unless what it sees differs from what the pass saw.
static void settleCountActions(UIView *cell, SGRCountChange *change) {
    __weak UIView *weakCell = cell;
    __weak SGRCountChange *weakChange = change;
    for (NSNumber *delay in @[@0.1, @0.4, @1.2]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *cell = weakCell;
            SGRCountChange *change = weakChange;
            if (!cell || !change || objc_getAssociatedObject(cell, &kCountChangeKey) != change) return;
            BOOL pending = change.layoutPending;
            refreshCountActions(change.row, NO);
            static BOOL logged;
            if (!pending && change.layoutPending && !logged) {
                logged = YES;
                SGLog(@"redesign album: a track's save button or ⋯ moved after its count was placed; laid out again");
            }
        });
    }
}

%hook UIButton
- (void)setSelected:(BOOL)selected {
    BOOL changed = self.selected != selected;
    %orig;
    if (changed && [self.accessibilityIdentifier hasPrefix:@"Components.UI.AddToButton"])
        refreshCountActions(self, YES);
}

- (void)layoutSubviews {
    %orig;
    if ([self.accessibilityIdentifier hasPrefix:@"Components.UI.AddToButton"])
        refreshCountActions(self, NO);
}
%end

<<<<<<< HEAD
=======
static void drawTrackCount(UIView *cell, UIView *row, UILabel *title, UIView *subtitle, UIView *menu, NSString *text,
                           CGFloat columnWidth, CGFloat menuInset, CGFloat actionInset);

>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
static void applyCount(UIView *cell, UIView *row, UIView *page) {
    if (!cell.window) return;
    NSString *album = objc_getAssociatedObject(page, &kAlbumKey);
    BOOL spotify = SGRAlbumUsesSpotifyCounts();
    if (!album && !spotify) return;
    UILabel *title = titleOf(row);
    if (!title) return;
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    if (!menu || menu.alpha < 0.01 || CGRectIsEmpty(menu.bounds)) return;
    SGRAlbumCountPage *state = spotify ? spotifyCountsForPage(page) : nil;
    NSString *uri = spotify ? SGRAlbumTrackURIFromMenuIdentifier(menu.accessibilityIdentifier) : nil;
    NSString *text = spotify ? SGRAlbumSpotifyPlaysText(uri ? state.counts[uri] : nil)
                             : SGRAlbumPlaysText(SGRAlbumPlayCount(album, originalListTitle(title)));
    NSNumber *cached = objc_getAssociatedObject(page, &kAlbumCountWidthKey);
    CGFloat width = cached.doubleValue;
    if (!cached) {
<<<<<<< HEAD
        NSArray<NSNumber *> *counts = spotify ? state.counts.allValues : SGRLocalCountsForAlbum(album);
=======
        NSArray<NSNumber *> *counts = spotify ? state.counts.allValues : @[@(SGRAlbumPlayCount(album, originalListTitle(title)))];
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        for (NSNumber *count in counts) {
            NSString *formatted = spotify ? SGRAlbumSpotifyPlaysText(count) : SGRAlbumPlaysText(count.unsignedIntegerValue);
            width = MAX(width, SGRTrackCountTextWidth(formatted));
        }
        objc_setAssociatedObject(page, &kAlbumCountWidthKey, @(width), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [UIView performWithoutAnimation:^{
<<<<<<< HEAD
        SGRDrawTrackCount(cell, row, title, subtitleOf(row), menu, text, width);
=======
        drawTrackCount(cell, row, title, subtitleOf(row), menu, text, width, kAlbumCountMenuInset, kAlbumCountActionInset);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    }];
}

static UIFont *trackCountFont(void) {
    static UIFont *font;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular]; });
    return font;
}

CGFloat SGRTrackCountTextWidth(NSString *text) {
    return text.length ? ceil([text sizeWithAttributes:@{NSFontAttributeName: trackCountFont()}].width) : 0;
}

static void drawTrackCount(UIView *cell, UIView *row, UILabel *title, UIView *subtitle, UIView *menu, NSString *text,
                           CGFloat columnWidth, CGFloat menuInset, CGFloat actionInset) {
    if (!title || !menu || menu.alpha < 0.01 || CGRectIsEmpty(menu.bounds)) return;
    CGFloat width = MAX(columnWidth, SGRTrackCountTextWidth(text));
    if (width <= 0) return;

    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect menuFrame = [row convertRect:menu.bounds fromView:menu];
    CGFloat height = ceil(trackCountFont().lineHeight);
    CGFloat scale = row.window.screen.scale ?: UIScreen.mainScreen.scale;
    // Anchor the count to the row's ⋯ button. Some playlist rows grow to hold a note card;
    // centering in the expanded row puts the count over that note instead of beside the track.
    CGFloat y = round((CGRectGetMidY(menuFrame) - height / 2) * scale) / scale;
    CGFloat x = rtl ? CGRectGetMaxX(menuFrame) - menuInset : CGRectGetMinX(menuFrame) + menuInset - width;
    CGRect frame = CGRectMake(x, y, width, height);
    NSArray<UIView *> *actions = countActions(menu, row, menuFrame, rtl);
    CGRect actionsFrame = framesOfViews(actions, row);
    if (!text.length && CGRectIsNull(actionsFrame)) {
        // Nothing to draw or move yet; a save button that turns up later must still be found.
        SGRCountChange *idle = [SGRCountChange new];
        idle.row = row;
        idle.menu = menu;
        idle.actions = actions;
        idle.menuFrame = menuFrame;
        idle.actionsFrame = actionsFrame;
        watchCountStack(menu, row);
        objc_setAssociatedObject(cell, &kCountChangeKey, idle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        settleCountActions(cell, idle);
        return;
    }
    CGFloat shift = 0;
    if (!CGRectIsNull(actionsFrame)) {
        shift = rtl ? CGRectGetMaxX(frame) - actionInset - CGRectGetMinX(actionsFrame)
                    : CGRectGetMinX(frame) + actionInset - CGRectGetMaxX(actionsFrame);
        actionsFrame = CGRectOffset(actionsFrame, shift, 0);
    }
    CGRect reserved = CGRectUnion(frame, actionsFrame);
    CGFloat limit = rtl ? CGRectGetMaxX(reserved) + kCountTextGap : CGRectGetMinX(reserved) - kCountTextGap;

    // Clip drawing against the same edge even when Spotify lays the title out again.
    NSMutableArray<UILabel *> *labels = [NSMutableArray arrayWithObject:title];
    SGForEachView(subtitle, ^(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:(UILabel *)v];
    });
    SGRCountChange *change = [SGRCountChange new];
    change.row = row;
    change.menu = menu;
    change.actions = actions;
    change.menuFrame = menuFrame;
    change.actionsFrame = actionsFrame;
    watchCountStack(menu, row);
    SGRTrackTextLimit *textLimit = [SGRTrackTextLimit new];
    textLimit.row = row;
    textLimit.edge = limit;
    textLimit.rtl = rtl;
    change.limitedLabels = labels;
    for (UILabel *label in labels) {
        objc_setAssociatedObject(label, &kTrackTextLimitKey, textLimit, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [label setNeedsDisplay];
    }
    moveCountActions(change, row, actions, actionsFrame, shift);
    if (text.length) {
        UILabel *count = objc_getAssociatedObject(cell, &kCountKey);
        if (!count) {
            count = [UILabel new];
            count.font = trackCountFont();
            count.userInteractionEnabled = NO;
            count.isAccessibilityElement = NO;
            objc_setAssociatedObject(cell, &kCountKey, count, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        count.textColor = SGRSecondary();
        count.textAlignment = rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
        count.alpha = 1;
        count.text = text;
        count.frame = frame;
        [row addSubview:count];
        change.count = count;
    }
    objc_setAssociatedObject(cell, &kCountChangeKey, change, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    settleCountActions(cell, change);

    static BOOL logged;
    if (!logged) {
        logged = YES;
        SGLog(@"redesign: a track's plays shown, %@, %lu label(s) limited", text, (unsigned long)labels.count);
    }
}

void SGRDrawTrackCount(UIView *cell, UIView *row, UILabel *title, UIView *subtitle, UIView *menu, NSString *text, CGFloat columnWidth) {
    drawTrackCount(cell, row, title, subtitle, menu, text, columnWidth, kAlbumCountMenuInset, kAlbumCountActionInset);
}

void SGRDrawPlaylistTrackCount(UIView *cell, UIView *row, UILabel *title, UIView *subtitle, UIView *menu, NSString *text, CGFloat columnWidth) {
<<<<<<< HEAD
    drawTrackCount(cell, row, title, subtitle, menu, text, columnWidth, 0, 0);
=======
    drawTrackCount(cell, row, title, subtitle, menu, text, columnWidth, 0, 1);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
}

#pragma mark - the ⋯

// The ⋯'s tint in OKLab: its lightness, with Increase Contrast too, and the most chroma it takes from the page.
static const CGFloat kMoreLightness = 0.80, kMoreLightnessContrast = 0.88, kMoreMaxChroma = 0.08;

static char kMoreKey, kMoreColourKey, kMoreWatchedKey;

// The pages whose rows have drawn a ⋯, laid out again when what it is drawn in changes (the %ctor).
static NSHashTable<UIView *> *morePages(void) {
    static NSHashTable<UIView *> *pages;
    if (!pages) pages = [NSHashTable weakObjectsHashTable];
    return pages;
}

// A page's ⋯ tint, with the field colour and the contrast it was made for.
@interface SGRMoreColour : NSObject
@property (nonatomic, strong) UIColor *field, *tint;
@property (nonatomic) BOOL contrast;
@end

@implementation SGRMoreColour
@end

static UIColor *moreColourOf(UIView *page) {
    UIColor *field = SGRAlbumFieldColor(page);
    BOOL contrast = SGRIncreaseContrast();
    SGRMoreColour *kept = objc_getAssociatedObject(page, &kMoreColourKey);
    if (kept && kept.contrast == contrast && [kept.field isEqual:field]) return kept.tint;
    kept = [SGRMoreColour new];
    kept.field = field;
    kept.contrast = contrast;
    CGFloat red, green, blue, alpha;
    if ([field getRed:&red green:&green blue:&blue alpha:&alpha]) {
        SGRLab lab = SGRLabFromRGB(red, green, blue);
        CGFloat chroma = MIN(hypot(lab.a, lab.b), kMoreMaxChroma), hue = atan2(lab.b, lab.a);
        // Brought into sRGB by its chroma alone: a light tint of a saturated page is past sRGB's edge, and clamping it
        // there lightened it.
        SGRLabToRGB(SGRLabInSRGB(contrast ? kMoreLightnessContrast : kMoreLightness, chroma, hue), &red, &green, &blue);
        kept.tint = [UIColor colorWithRed:red green:green blue:blue alpha:1];
    } else kept.tint = SGRSecondary();
    objc_setAssociatedObject(page, &kMoreColourKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return kept.tint;
}

// What a row's ⋯ was given, for the picture it was given it for: a template glyph's tint (and Spotify's before it), or
// the colour over a baked one and the empty mask hiding the glyph's own paint.
@interface SGRMoreTint : NSObject
@property (nonatomic, weak) UIImageView *glyph;
@property (nonatomic, strong) UIImage *image;
// The tint set, and what the glyph read back right after (UIKit raises a tint itself for Increase Contrast).
@property (nonatomic, strong) UIColor *tint, *shownTint, *spotifyTint;
@property (nonatomic, strong) CALayer *overlay, *hider;
@end

@implementation SGRMoreTint
@end

static void restoreMore(UIView *cell) {
    SGRMoreTint *kept = objc_getAssociatedObject(cell, &kMoreKey);
    if (!kept) return;
    objc_setAssociatedObject(cell, &kMoreKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIImageView *glyph = kept.glyph;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [kept.overlay removeFromSuperlayer];
    if (kept.hider && glyph.layer.mask == kept.hider) glyph.layer.mask = nil;
    if (kept.shownTint && [glyph.tintColor isEqual:kept.shownTint]) glyph.tintColor = kept.spotifyTint;
    [CATransaction commit];
}

static UIImageView *glyphOf(UIView *menu) {
    __block UIImageView *glyph = nil;
    SGForEachView(menu, ^(UIView *v) {
        if (!glyph && [v isKindOfClass:UIImageView.class]) glyph = (UIImageView *)v;
    });
    return glyph;
}

// A symbol picture left to the image view draws in its tint, as one made a template does.
static BOOL isTemplate(UIImage *image) {
    return image.renderingMode == UIImageRenderingModeAlwaysTemplate
        || (image.renderingMode == UIImageRenderingModeAutomatic && image.isSymbolImage);
}

static void applyMore(UIView *cell, UIView *row, UIView *page) {
    [morePages() addObject:page];
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    [menu layoutIfNeeded];
    UIImageView *glyph = menu ? glyphOf(menu) : nil;
    UIImage *image = glyph.image;
    SGRMoreTint *kept = objc_getAssociatedObject(cell, &kMoreKey);
    if (kept && (kept.glyph != glyph || kept.image != image)) {
        restoreMore(cell);
        kept = nil;
    }
    if (!glyph) return;
    // A picture that lands, or replaces the one drawn over, without a pass of the row's.
    if (objc_getAssociatedObject(cell, &kMoreWatchedKey) != glyph) {
        objc_setAssociatedObject(cell, &kMoreWatchedKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakCell = cell;
        SGRObserveImage(glyph, ^(UIImageView *view) { [weakCell setNeedsLayout]; });
    }
    BOOL template = isTemplate(image);
    BOOL foreignMask = glyph.layer.mask && glyph.layer.mask != kept.hider;
    if (!image || glyph.hidden || UIApplication.sharedApplication.applicationState != UIApplicationStateActive
        || (!template && (!image.CGImage || foreignMask))) {
        restoreMore(cell);
        return;
    }
    if (!kept) {
        kept = [SGRMoreTint new];
        kept.glyph = glyph;
        kept.image = image;
        objc_setAssociatedObject(cell, &kMoreKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *tint = moreColourOf(page);
    if (template) {
        BOOL ours = kept.shownTint && [glyph.tintColor isEqual:kept.shownTint];
        if (ours && [kept.tint isEqual:tint]) return;
        // Spotify's own tint, kept to be put back; one it set since this file's is the one now.
        if (!ours) kept.spotifyTint = glyph.tintColor;
        kept.tint = tint;
        glyph.tintColor = tint;
        kept.shownTint = glyph.tintColor;
        return;
    }
    CALayer *source = glyph.layer, *overlay = kept.overlay;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!overlay) {
        overlay = kept.overlay = [CALayer layer];
        overlay.mask = [CALayer layer];
        kept.hider = [CALayer layer];
    }
    CALayer *shape = overlay.mask;
    if (shape.contents != (__bridge id)image.CGImage) shape.contents = (__bridge id)image.CGImage;
    if (shape.contentsScale != image.scale) shape.contentsScale = image.scale;
    if (![shape.contentsGravity isEqualToString:source.contentsGravity]) shape.contentsGravity = source.contentsGravity;
    if (!CGRectEqualToRect(overlay.bounds, source.bounds)) overlay.bounds = shape.frame = source.bounds;
    if (!CGPointEqualToPoint(overlay.anchorPoint, source.anchorPoint)) overlay.anchorPoint = source.anchorPoint;
    if (!CGPointEqualToPoint(overlay.position, source.position)) overlay.position = source.position;
    if (!CATransform3DEqualToTransform(overlay.transform, source.transform)) overlay.transform = source.transform;
    if (overlay.opacity != source.opacity) overlay.opacity = source.opacity;
    if (!CGColorEqualToColor(overlay.backgroundColor, tint.CGColor)) overlay.backgroundColor = tint.CGColor;
    if (overlay.superlayer != source.superlayer) [source.superlayer insertSublayer:overlay above:source];
    if (source.mask != kept.hider) source.mask = kept.hider;
    [CATransaction commit];
}

#pragma mark - the rows

// Layout coordinates, independent of the vertical transform that belongs to the credit change.
typedef struct { CGPoint center; CGRect bounds; } SGRTitleGeometry;

static SGRTitleGeometry titleGeometry(UILabel *title) {
    return (SGRTitleGeometry){title.center, title.bounds};
}

static BOOL hasTitleGeometry(UILabel *title, SGRTitleGeometry geometry) {
    return CGPointEqualToPoint(title.center, geometry.center) && CGRectEqualToRect(title.bounds, geometry.bounds);
}

static void setTitleGeometry(UILabel *title, SGRTitleGeometry geometry) {
    title.bounds = geometry.bounds;
    title.center = geometry.center;
}

@interface SGROrdinal : UILabel
@property (nonatomic, weak) UILabel *titleLabel;
@property (nonatomic, weak) UIView *observedOwner;
@property (nonatomic) SGRTitleGeometry original, inset, settled;
@property (nonatomic) CGSize ownerSize;
@end
@implementation SGROrdinal
@end

static char kOrdinal;
static void restoreOrdinal(UIView *cell) {
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    if (!number.superview) return;
    if (hasTitleGeometry(number.titleLabel, number.inset))
        setTitleGeometry(number.titleLabel, number.original);
    number.titleLabel = nil;
    [number removeFromSuperview];
}

static SGROrdinal *applyOrdinal(UIView *cell, UIView *row, UIView *page, BOOL bars, UIView *indicator, BOOL *mark) {
    SGRAlbumTrackIndex *index = objc_getAssociatedObject(page, &kTrackIndex);
    if (!bars && !(sg_trackNumbers && index)) return nil;
    UILabel *title = titleOf(row);
    if (!title.text.length || !CGAffineTransformIsIdentity(title.transform)) return nil;
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    NSString *uri = SGRAlbumTrackURIFromMenuIdentifier(menu.accessibilityIdentifier);
    NSNumber *position = sg_trackNumbers ? [index numberForURI:uri title:originalListTitle(title)] : nil;
    bars = bars && [uri isEqual:SGURIString(SGPlayerState().track.URI)] &&
        (indicator || ([objc_getAssociatedObject(page, &kIndexAlbum) isEqual:pageAlbumURI(page)] &&
                    [index numberForURI:uri title:nil] != nil));
    if (!position && !bars) return nil;
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    if (!number) {
        number = [SGROrdinal new];
        number.userInteractionEnabled = number.isAccessibilityElement = NO;
        objc_setAssociatedObject(cell, &kOrdinal, number, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    number.text = position.stringValue;
    number.font = SGMonospacedDigitsFont(title.font);
    number.textColor = title.textColor;
    if (position) {
        if (SGRHasMountedBars(cell)) SGRApplyOrdinalAlpha(cell, number, title.alpha);
        else if (number.alpha != title.alpha) number.alpha = title.alpha;
    }
    CGFloat ordinalWidth = position ? ceil(number.intrinsicContentSize.width) : 0;
    CGFloat width = bars ? MAX(ordinalWidth, SGRInlineBarsWidth) : ordinalWidth;
    CGRect frame = title.frame;
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    number.original = titleGeometry(title);
    CGRect inRow = [title.superview convertRect:frame toView:row];
    CGFloat reserved = 0;
    if (bars && indicator) {
        CGRect signal = [indicator convertRect:indicator.bounds toView:row];
        if (rtl ? CGRectGetMinX(signal) >= CGRectGetMaxX(inRow) : CGRectGetMaxX(signal) <= CGRectGetMinX(inRow))
            reserved = MIN(width + 6, rtl ? CGRectGetMaxX(signal) - CGRectGetMaxX(inRow) : CGRectGetMinX(inRow) - CGRectGetMinX(signal));
    }
    CGFloat lead = width + 6 - reserved;
    if (bars && frame.size.width <= lead && position) {
        bars = NO;
        reserved = 0;
        width = ordinalWidth;
        lead = width + 6;
    }
    if (frame.size.width <= lead || (bars && frame.size.height <= 0)) return nil;
    number.frame = CGRectMake(rtl ? CGRectGetMaxX(inRow) + reserved - width : CGRectGetMinX(inRow) - reserved, inRow.origin.y, width, inRow.size.height);
    frame.size.width -= lead;
    if (!rtl) frame.origin.x += lead;
    title.frame = frame; // Identity transform here, before applyCredit.
    number.inset = titleGeometry(title);
    [row addSubview:number];
    number.titleLabel = title;
    *mark = bars;
    return number;
}

static void applyRow(UIView *cell, UIView *page) {
    clearSurface(cell);
    UIView *row = SGRFindByIdentifier(cell, @"Components.UI.RetrievalRow*", &kRowKey);
    if (!row) {
        SGRRestoreListTrackTitle(cell);
        SGRForgetBarsRow(cell, SGRBarsAlbum);
        restoreMore(cell);
        return;
    }
    // The row, and every box the element framework wraps it in on the way back up to the cell.
    for (UIView *v = row; v; v = v.superview) {
        clearSurface(v);
        if (v == cell) break;
    }

    UIView *subtitle = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle", &kSubtitleKey);
    SGForEachView(subtitle, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)v;
        if (![label.textColor isEqual:SGRSecondary()]) label.textColor = SGRSecondary();
    });

    SGRShowListTrackTitle(cell, SGFlag(SGRKeyAlbumSimplifyTrackTitles, NO) ? titleOf(row) : nil);
    offerMotionRow((UICollectionViewCell *)cell, row, page);
    // Settle Spotify's text constraints once, before any decorator measures or insets the title.
    SGRWatchBarsRow(cell, SGRBarsAlbum);
    BOOL bars = SGRPlayingBarsEnabled() && cell.window && [row.accessibilityIdentifier isEqual:@"Components.UI.RetrievalRowElementUI_Loaded"];
    BOOL showCounts = countsPlace() == SGRAlbumPlayCountsInRow;
    // The count measures the ⋯ and the save button, so it needs the settled row as much as the others do.
    if (sg_trackNumbers || bars || hidesCredits() || showCounts)
        [((UICollectionViewCell *)cell).contentView layoutIfNeeded];
    // Measured once the content has settled, which can resize the row, and kept as the size it was drawn for.
    applyHairline(row);
    objc_setAssociatedObject(row, &kRowSizeKey, [NSValue valueWithCGSize:row.bounds.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (showCounts) applyCount(cell, row, page);
    else if (countsPlace() == SGRAlbumPlayCountsInMenu) watchMenu(cell, row);
    BOOL mark = NO;
    UIView *wrapper = bars ? SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", NULL) : nil;
    SGRObserveIndicator(cell, wrapper, row, nil, nil, nil);
    UIView *indicator = SGRVisibleThroughRow(wrapper, row) ? wrapper : nil;
    SGROrdinal *number = sg_trackNumbers || bars ? applyOrdinal(cell, row, page, bars, indicator, &mark) : nil;
    if (hidesCredits()) applyCredit(cell, row, page);
    if (number) {
        UILabel *title = number.titleLabel;
        number.center = CGPointMake(number.center.x, CGRectGetMidY([title convertRect:title.bounds toView:row]));
        // The Encore label wrapper lays its UILabel out again independently of the cell.
        // Keep the final box (including credit/badge and count geometry), not another
        // incremental inset. Reuse clears titleLabel before the next row takes ownership.
        number.settled = titleGeometry(title);
        number.ownerSize = title.superview.bounds.size;
        if (number.observedOwner != title.superview) {
            __weak SGROrdinal *weakNumber = number;
            __weak UIView *weakCell = cell;
            if (SGRObserveLayout(title.superview, ^(UIView *owner) {
                SGROrdinal *active = weakNumber;
                UILabel *label = active.titleLabel;
                if (label.superview != owner) return;
                if (!CGSizeEqualToSize(owner.bounds.size, active.ownerSize)) {
                    [weakCell setNeedsLayout];
                } else if (!hasTitleGeometry(label, active.settled))
                    setTitleGeometry(label, active.settled);
            })) number.observedOwner = title.superview;
        }
    }
    if (mark) SGRMountBars(cell, row, number.frame, 0, kCACornerCurveContinuous, YES, indicator, number.text.length ? number : nil);
    else SGRWithdrawBars(cell);
    applyMore(cell, row, page);
}

// The row can change size with no layout of its cell: the first row of an album is laid out 150 pt tall while the page
// settles and then shrinks to 60, which left its hairline 90 pt down and the badge moved up beside its title 45 pt
// under it, over the next row. A row of ours that has changed size since its pass lays its cell out again.
static void rowResized(UIView *row) {
    NSValue *was = objc_getAssociatedObject(row, &kRowSizeKey);
    if (!was || CGSizeEqualToSize(was.CGSizeValue, row.bounds.size)) return;
    for (UIView *v = row.superview; v; v = v.superview) {
        if (![v isKindOfClass:%c(_TtC12Element_List18CollectionViewCell)]) continue;
        [v setNeedsLayout];
        return;
    }
}

#pragma mark - the cells

// The playlist page lays its visible rows out again once the page has appeared (PlaylistPlays.x, viewDidAppear), after
// the saved state of its tracks has reached them. An album page has no such pass: its rows are placed during the push
// and the first one that follows comes with the next scroll. Twice, shortly after its first row is on screen.
static char kPageSettledKey;

static void settlePage(UIView *page) {
    if (objc_getAssociatedObject(page, &kPageSettledKey)) return;
    objc_setAssociatedObject(page, &kPageSettledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    for (NSNumber *delay in @[@0.5, @1.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *page = weakPage;
            if (page.window) layOutRowsAgain(page);
        });
    }
}

// As for album notes, a valid index path during a reload/batch can still name the
// previous snapshot. Track the album list itself, including when editorial notes are off.
static void motionBatch(UICollectionView *list, NSInteger delta) {
    NSInteger depth = [objc_getAssociatedObject(list, &kMotionBatchDepth) integerValue] + delta;
    objc_setAssociatedObject(list, &kMotionBatchDepth, depth ? @(depth) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!depth && objc_getAssociatedObject(SGRAlbumPageOf(list), &kMotionRowKey))
        for (UICollectionViewCell *cell in list.visibleCells) [cell setNeedsLayout];
}

%group SGRAlbumCollectionHooks
%hook SGRAlbumCollection
- (void)layoutSubviews {
    UICollectionView *list = (id)self;
    UIView *page = SGRAlbumPageOf(list.superview);
    if (page) bindMotionOwner(page, list);
    %orig;
}
- (void)reloadData {
    motionBatch((id)self, 1);
    %orig;
    motionBatch((id)self, -1);
}
- (void)performBatchUpdates:(void (^)(void))updates completion:(void (^)(BOOL))completion {
    UICollectionView *list = (id)self;
    motionBatch(list, 1);
    %orig(updates, ^(BOOL finished) { motionBatch(list, -1); if (completion) completion(finished); });
}
%end
%end

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    // In the reverse of the order they were made: the artist line's change measured the narrowed title.
    BOOL hadSlot = ((SGROrdinal *)objc_getAssociatedObject(self, &kOrdinal)).superview != nil;
    restoreCredit((UIView *)self);
    if (sg_trackNumbers || hadSlot) restoreOrdinal((UIView *)self);
    SGRRestoreTrackCount((UIView *)self);
    // Flagged again below while it is still an album's track row.
    unwatch((UIView *)self);
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UIView *page = SGRIsTrackContent(cell.contentView.subviews.firstObject) ? SGRAlbumPageOf(cell) : nil;
    if (page) applyRow(cell, page);
    else {
        SGRRestoreListTrackTitle(cell);
        SGRForgetBarsRow(cell, SGRBarsAlbum);
        restoreMore(cell);
    }
    // A pass that draws no badge drops the picture the last one kept.
    if (!((SGRCreditChange *)objc_getAssociatedObject(cell, &kChangeKey)).drawnBadge) dropDrawnBadge(cell);
}

- (void)didMoveToWindow {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    SGRBarsRowMoved(cell);
    if (countsPlace() != SGRAlbumPlayCountsInRow) return;
    UIView *page = cell.window && SGRIsTrackContent(cell.contentView.subviews.firstObject) ? SGRAlbumPageOf(cell) : nil;
    if (page) {
        [cell setNeedsLayout];
        settlePage(page);
    }
}
- (void)prepareForReuse {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    SGRRestoreListTrackTitle(cell);
    BOOL barsSlot = ((SGROrdinal *)objc_getAssociatedObject(cell, &kOrdinal)).superview && (!sg_trackNumbers || SGRHasMountedBars(cell));
    SGRForgetBarsRow(cell, SGRBarsAlbum);
    if (!barsSlot) %orig;
    unwatch(cell);
    dropDrawnBadge(cell);
    BOOL changed = restoreCredit(cell);
    if (sg_trackNumbers || barsSlot) restoreOrdinal(cell);
    changed = SGRRestoreTrackCount(cell) || changed;
    if (barsSlot) %orig;
    if (changed || SGRIsTrackContent(cell.contentView.subviews.firstObject)) [cell setNeedsLayout];
}
%end

%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    rowResized((UIView *)self);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_trackNumbers = SGFlag(SGRKeyAlbumTrackNumbers, NO);
    %init;
    Class list = SGFileprivateViewClass("_TtC32CreativeWorkPlatform_TemplateKitP33_5F894CA2C02A3F3767683E90D6AA015014CollectionView", UICollectionView.class);
    if (list) %init(SGRAlbumCollectionHooks, SGRAlbumCollection = list);
    if (countsPlace() == SGRAlbumPlayCountsInMenu) %init(SGRAlbumMenuActions);
    if (countsPlace() == SGRAlbumPlayCountsInRow) {
        // Posted on the main thread (AlbumPlays.m).
        [NSNotificationCenter.defaultCenter addObserverForName:SGRAlbumPlayCountsDidChangeNotification object:nil
                                                         queue:nil usingBlock:^(NSNotification *note) {
            for (UIView *page in countedPages().allObjects) {
                objc_setAssociatedObject(page, &kAlbumCountWidthKey, nil, OBJC_ASSOCIATION_ASSIGN);
                layOutRowsAgain(page);
            }
        }];
    }
    // What the ⋯ is drawn in: the page's colour, read after its rows have laid out, and Increase Contrast; and a pass
    // while the app was not active, which drew Spotify's own. All three are posted on the main thread.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:SGRFieldColorDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        UIView *page = SGRAlbumPageOf(note.object);
        if ([morePages() containsObject:page]) layOutRowsAgain(page);
    }];
    for (NSNotificationName name in @[SGRExplicitBadgeDidChangeNotification, UIAccessibilityDarkerSystemColorsStatusDidChangeNotification, UIApplicationDidBecomeActiveNotification]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (UIView *page in morePages().allObjects) layOutRowsAgain(page);
        }];
    }
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell", @"_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow"]);
}
