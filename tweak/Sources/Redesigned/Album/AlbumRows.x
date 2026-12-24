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
// **Track numbers.** As in the Music app: each centred in one column per album from the page margin, as wide as the
// album's widest number or the playing bars (the bars alone while the numbers are not known), and the title and the
// artist line start after it at one x in every row, playing or not; the hairline starts under them. Where Spotify's own
// playing indicator shows instead of the bars, it takes the number's place in the column. A title too narrow to move
// past the column keeps its place, and its hairline the margin.
//
// The row's paint is cleared here rather than left to the Kit's repaint hook, which only hears about a
// color when Spotify sets it and not when a reused cell already carries one.
//
// The collection trims a single line or adds room for wrapping. Spotify's content keeps its measured
// size, centred in the cell, so Encore's stacks and trailing buttons never have to change height.
//
// **The artist line, where it only repeats the album's.** The Music app shows a track's title alone on a
// standard album, so the line goes where AlbumCredits.m finds it says nothing the header does not. It goes by
// alpha on the Subtitle wrapper: Encore sets its inner label's alpha again later, `hidden` inside its stacks
// crashes, and the row keeps the height Spotify measured for it. The title is moved down to the middle of the
// row by a translation unless other subtitle content still needs its line. The explicit badge is drawn again as a
// picture after the title's text, 4pt on, and the badge itself goes by alpha; the title is narrowed by the
// badge's room so a long one cannot run under it or under ⋯. Right to left, all of it the other way round.
// The row's own accessibility label still names the artists and says explicit; the picture is not an element.
//
// **Play counts.** A track played in Listening stats says how many times, "12 plays", in the secondary color on
// the row's middle just before ⋯ (before the green check Spotify puts there on a liked track), as small as the row's
// own type allows; none for a track never played. The
// count is the album's title and the row's title matched in the log (AlbumPlays.m), so the rows are laid out
// again when the header's title arrives and when the counts change. The title and the artist line are narrowed
// so neither runs under it. This is done before the artist line's change, which then measures the narrowed
// title. That is the In the row place of the Albums page's Play counts; In menu the row shows
// none, and its ⋯ tells AlbumPlaysMenu.x which track the sheet it opens is for.
//
// Keep the overlays mounted and solve all label reservations against Spotify's geometry before writing a frame.
// Removing subviews or expanding and shrinking labels in a collection resize dirties the layout being solved.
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
#import "Redesigned/ContextMenu/PageURI.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Shared/Player/PlayerState.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefit.h"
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
// Spacing and optical insets for the count column and the native action icons.
static const CGFloat kCountTextGap = 8, kAlbumCountActionInset = 8.3, kAlbumCountMenuInset = 5.3;

static char kRowKey, kSubtitleKey, kLineKey, kTitleKey, kBadgeKey, kAgeBadgeKey, kArtistKey, kChangeKey, kRowSizeKey;
static char kAlbumKey, kMenuKey, kCountKey, kCountChangeKey;
static NSMutableSet<NSString *> *sg_loggedMenus;

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

// `leading`: how far in from the row's leading edge the line starts, where the text does; it ends SGRSideMargin short of
// the trailing edge, both mirrored right to left.
static void applyHairline(UIView *row, CGFloat leading, BOOL rtl, CGFloat bottom) {
    CALayer *line = objc_getAssociatedObject(row, &kLineKey);
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(row, &kLineKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    line.backgroundColor = SGRHairline().CGColor;
    if (line.superlayer != row.layer) [row.layer addSublayer:line];
    CGRect bounds = row.bounds;
    CGFloat width = MAX(0, bounds.size.width - leading - SGRSideMargin);
    CGRect frame = CGRectMake(rtl ? SGRSideMargin : leading, bottom - kHairline, width, kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

#pragma mark - the artist line

// What a row's credit change touched, and what each was before, to be put back.
@interface SGRCreditChange : NSObject
@property (nonatomic, weak) UIView *subtitle, *container, *badge, *otherBadge, *indicator, *shiftedSubtitle;
@property (nonatomic, weak) UILabel *title;
@property (nonatomic) CGFloat subtitleAlpha, badgeAlpha, otherBadgeAlpha;
@property (nonatomic) BOOL artistHidden, titleCentered, badgeSkipped, subtitleOccupied;
@property (nonatomic) CGAffineTransform shift, indicatorShift, subtitleShiftBefore, subtitleShiftAfter;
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

static char kSubtitleLabelKey;

// A loading row names its title Granular.Title; a loaded 9.1.90 row has no such identifier and draws it in
// RetrievalRowKit's TitleView instead (AlbumNotes.m reads both the same way).
static UIView *titleBoxOf(UIView *row) {
    static Class loaded;
    if (!loaded) loaded = NSClassFromString(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView");
    return SGFindRemembered(row, &kTitleKey, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"EncoreConsumerMobile.View.Granular.Title"] || [v isKindOfClass:loaded];
    });
}

static UILabel *titleOf(UIView *row) {
    return onlyLabel(titleBoxOf(row));
}

// The whole second line, including the badges in a loaded row.
static UIView *subtitleOf(UIView *row) {
    static Class loaded;
    if (!loaded) loaded = NSClassFromString(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView");
    return SGFindRemembered(row, &kSubtitleKey, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"EncoreConsumerMobile.View.Granular.Subtitle"] || [v isKindOfClass:loaded];
    });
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

static char kDrawnKey, kRenderingBadge;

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
    UIImage *image;
    if (style == SGRExplicitBadgeSpotify) {
        objc_setAssociatedObject(cell, &kRenderingBadge, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        image = pictureOf(badge);
        objc_setAssociatedObject(cell, &kRenderingBadge, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else image = SGRExplicitBadgeImage(style, MIN(badge.bounds.size.width, badge.bounds.size.height), SGRSecondary());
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

static char kBadgeVisibility, kTitleLayout, kLabelFrames, kEncoreLayout;

@interface SGRAlbumLabelFrame : NSObject
@property (nonatomic) CGRect natural, settled;
@property (nonatomic) BOOL wrapped;
@property (nonatomic, copy) NSParagraphStyle *sourceParagraph, *alignedParagraph;
@end
@implementation SGRAlbumLabelFrame @end

typedef NSMapTable<UILabel *, SGRAlbumLabelFrame *> SGRAlbumFrames;

static const NSInteger kTrackLines = 0;

static BOOL fitsTrackLine(UILabel *label, CGFloat width, CGSize *measured) {
    CGSize text = [label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    if (measured) *measured = text;
    return text.width <= width && [label.text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location == NSNotFound;
}

static BOOL singleLineSource(SGRAlbumFrames *frames, UILabel *label) {
    return label.numberOfLines == 1 || ([frames objectForKey:label].wrapped && label.numberOfLines == kTrackLines);
}

static CGRect layoutFrame(UILabel *label) {
    CGSize size = label.bounds.size;
    return CGRectMake(label.center.x - size.width / 2, label.center.y - size.height / 2, size.width, size.height);
}

static CGRect labelFrame(SGRAlbumFrames *frames, UILabel *label) {
    SGRAlbumLabelFrame *frame = [frames objectForKey:label];
    return frame ? frame.settled : layoutFrame(label);
}

static void reserveLabel(SGRAlbumFrames *frames, UILabel *label, CGRect rect) {
    SGRAlbumLabelFrame *frame = [frames objectForKey:label];
    if (!frame) {
        frame = [SGRAlbumLabelFrame new];
        frame.natural = layoutFrame(label);
        [frames setObject:frame forKey:label];
    }
    frame.settled = rect;
}

static void silenceBadge(UIView *cell, UIView *source, SGRCreditChange *change) {
    if (!source) return;
    source.alpha = 0;
    __weak UIView *weakCell = cell, *weakSource = source;
    __weak SGRCreditChange *weakChange = change;
    SGRObserveVisibilityForKey(source, &kBadgeVisibility, ^{
        UIView *badge = weakSource;
        SGRCreditChange *active = weakChange;
        if (!active || !badge) return;
        if (badge.alpha > 0) {
            if (badge == active.badge) active.badgeAlpha = badge.alpha;
            else active.otherBadgeAlpha = badge.alpha;
            [UIView performWithoutAnimation:^{ badge.alpha = 0; }];
        }
        [weakCell setNeedsLayout];
    });
}

// The pass that follows keeps or drops the drawn badge.
static void restoreCredit(UIView *cell) {
    SGRCreditChange *change = objc_getAssociatedObject(cell, &kChangeKey);
    if (!change) return;
    objc_setAssociatedObject(cell, &kChangeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (change.badge) SGRObserveVisibilityForKey(change.badge, &kBadgeVisibility, nil);
    if (change.otherBadge) SGRObserveVisibilityForKey(change.otherBadge, &kBadgeVisibility, nil);
    // Only where it is still this change's: a pass of Spotify's since may have put its own there.
    UILabel *title = change.title;
    if (title && !CGAffineTransformIsIdentity(change.shift) && CGAffineTransformEqualToTransform(title.transform, change.shift))
        title.transform = CGAffineTransformIdentity;
    if (change.indicator && CGAffineTransformEqualToTransform(change.indicator.transform, change.indicatorShift))
        change.indicator.transform = CGAffineTransformIdentity;
    if (change.shiftedSubtitle && CGAffineTransformEqualToTransform(change.shiftedSubtitle.transform, change.subtitleShiftAfter))
        change.shiftedSubtitle.transform = change.subtitleShiftBefore;
    if (change.artistHidden && change.subtitle.alpha == 0) change.subtitle.alpha = change.subtitleAlpha;
    if (change.badge.alpha == 0) change.badge.alpha = change.badgeAlpha;
    if (change.otherBadge.alpha == 0) change.otherBadge.alpha = change.otherBadgeAlpha;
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
    NSString *song = titleOf(row).text, *credit = onlyLabel(subtitleOf(row)).text;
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

static UIView *visibleBadge(UIView *row, NSString *identifier, Class cls, const void *key, SGRCreditChange *applied, UIView *layoutRoot) {
    UIView *badge = SGFindRemembered(row, key, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqualToString:identifier] || (cls && [v isKindOfClass:cls]);
    });
    // Settle the wrapper and badge stack without relaying out the row and undoing the title inset.
    if (layoutRoot && [badge isDescendantOfView:layoutRoot]) {
        UIView *stack = badge.superview;
        if (stack != layoutRoot) [stack.superview layoutIfNeeded];
        [stack layoutIfNeeded];
    }
    if (CGRectIsEmpty(badge.bounds)) return nil;
    for (UIView *v = badge; v && v != row; v = v.superview)
        if (v.hidden || (v.alpha <= 0.01 && v != applied.badge && v != applied.otherBadge)) return nil;
    return badge;
}

static BOOL subtitleItem(UIView *v) {
    if ([v isKindOfClass:UILabel.class])
        return [((UILabel *)v).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length != 0;
    if ([v isKindOfClass:%c(SPTEncoreIconView)] || [v.accessibilityIdentifier isEqual:@"Encore.IconView"] ||
        [v.accessibilityIdentifier isEqual:@"RetrievalRowElementUI.Subtitle.ImageView"] ||
        [v.accessibilityIdentifier isEqual:@"Components.UI.DownloadIcon"]) return YES;
    if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image) return YES;
    return v.layer.contents != nil;
}

static BOOL subtitleContent(UIView *v, UIView *artist, UIView *e, UIView *age, void (^measure)(UIView *)) {
    if (v == artist || v == e || v == age || v.hidden || v.alpha <= .01 || CGRectIsEmpty(v.bounds)) return NO;
    if (subtitleItem(v)) {
        if (measure) measure(v);
        return YES;
    }
    BOOL occupied = NO;
    for (UIView *child in v.subviews)
        occupied |= subtitleContent(child, artist, e, age, measure);
    return occupied;
}

static SGRCreditChange *startCreditChange(UIView *cell, UIView *subtitle, UIView *loadedContainer, BOOL hideArtistLine) {
    SGRCreditChange *change = [SGRCreditChange new];
    change.subtitle = subtitle;
    change.container = loadedContainer;
    change.shift = CGAffineTransformIdentity;
    change.indicatorShift = CGAffineTransformIdentity;
    change.subtitleShiftBefore = CGAffineTransformIdentity;
    change.subtitleShiftAfter = CGAffineTransformIdentity;
    if (hideArtistLine) {
        change.artistHidden = YES;
        change.subtitleAlpha = subtitle.alpha;
        subtitle.alpha = 0;
    }
    objc_setAssociatedObject(cell, &kChangeKey, change, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return change;
}

static BOOL occupiedCreditLine(UIView *row, UIView *container, UIView *subtitle, SGRCreditChange *applied,
                               UIView **badge, UIView **other, void (^measure)(UIView *)) {
    static Class explicitClass, ageClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        explicitClass = SGFileprivateViewClass("_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge", UIView.class);
        ageClass = SGFileprivateViewClass("_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge", UIView.class);
    });
    UIView *layoutRoot = measure ? container : nil;
    UIView *e = visibleBadge(row, @"Components.UI.ExplicitIcon", explicitClass, &kBadgeKey, applied, layoutRoot);
    UIView *age = visibleBadge(row, @"Components.UI.19andOverIcon", ageClass, &kAgeBadgeKey, applied, layoutRoot);
    *badge = e ?: age;
    *other = e ? age : nil;
    BOOL occupied = subtitleContent(container, subtitle, e, age, measure);
    for (UIView *sibling in container.superview.subviews)
        if (SGClassNamed(sibling.class, @"SubtitlePlacementMetadataStripView"))
            occupied |= subtitleContent(sibling, subtitle, e, age, measure);
    return occupied;
}

static void collapseBadgeGap(SGRCreditChange *change, UIView *row, UIView *subtitle, UIView *badge, UIView *other, CGRect content, BOOL rtl) {
    if (!subtitle || subtitle.hidden || subtitle.alpha <= 0.01 || !badge) return;
    CGRect subRect = [subtitle convertRect:subtitle.bounds toView:row];
    CGRect badgeRect = [badge convertRect:badge.bounds toView:row];
    CGFloat badgeLead = rtl ? CGRectGetMaxX(badgeRect) : CGRectGetMinX(badgeRect);
    if (other) {
        CGRect otherRect = [other convertRect:other.bounds toView:row];
        CGFloat otherLead = rtl ? CGRectGetMaxX(otherRect) : CGRectGetMinX(otherRect);
        badgeLead = rtl ? MAX(badgeLead, otherLead) : MIN(badgeLead, otherLead);
    }
    CGFloat subLead = rtl ? CGRectGetMaxX(subRect) : CGRectGetMinX(subRect);
    if (!CGRectIsNull(content)) {
        CGFloat edge = rtl ? CGRectGetMinX(content) - kBadgeGap : CGRectGetMaxX(content) + kBadgeGap;
        badgeLead = rtl ? MIN(badgeLead, edge) : MAX(badgeLead, edge);
    }
    if (rtl ? (badgeLead <= subLead) : (badgeLead >= subLead)) return;
    CGFloat dx = badgeLead - subLead;
    change.shiftedSubtitle = subtitle;
    change.subtitleShiftBefore = subtitle.transform;
    change.subtitleShiftAfter = CGAffineTransformTranslate(subtitle.transform, dx, 0);
    subtitle.transform = change.subtitleShiftAfter;
}

static void applyCredit(UIView *cell, UIView *row, UIView *page, UIView *container, UIView *subtitle, UILabel *title, UIView *indicator, SGRAlbumFrames *frames) {
    if (!title) return;
    NSString *album = hidesCredits() ? objc_getAssociatedObject(page, &kArtistKey) : nil;
    UILabel *artist = onlyLabel(subtitle);
    BOOL hideArtistLine = album && artist && SGRCreditRepeatsAlbum(album, artist.text, originalListTitle(title));
    UIView *loadedContainer = container == subtitle ? nil : container;
    SGRExplicitBadgeStyle style = SGRExplicitBadgeStyleNow();
    UIView *badge = nil, *other = nil;
    BOOL rtl = title.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect frame = labelFrame(frames, title);
    CGRect artistBox = [subtitle convertRect:subtitle.bounds toView:row];
    __block CGRect leading = CGRectNull;
    BOOL occupied = occupiedCreditLine(row, loadedContainer, subtitle, nil, &badge, &other, ^(UIView *item) {
        CGRect box = [item convertRect:item.bounds toView:row];
        if (rtl ? CGRectGetMinX(box) >= CGRectGetMaxX(artistBox) : CGRectGetMaxX(box) <= CGRectGetMinX(artistBox))
            leading = CGRectUnion(leading, box);
    });
    BOOL drawBadge = badge && style != SGRExplicitBadgeHidden;
    if (!hideArtistLine && !badge) return;

    CGFloat room = drawBadge ? badge.bounds.size.width + kBadgeGap : 0;
    CGFloat narrowWidth = frame.size.width - room;
    NSTextAlignment alignment = title.textAlignment;
    BOOL textAtRight = alignment == NSTextAlignmentRight || (alignment == NSTextAlignmentNatural && rtl);
    CGSize text = CGSizeZero;
    // The model geometry already describes the destination during a row animation.
    BOOL titleReady = CGAffineTransformIsIdentity(title.transform) && narrowWidth >= title.font.lineHeight;
    BOOL canPlaceBadge = titleReady && drawBadge && alignment != NSTextAlignmentCenter &&
        fitsTrackLine(title, narrowWidth, &text);
    BOOL centerTitle = hideArtistLine && !occupied && (!drawBadge || canPlaceBadge);
    if (centerTitle && !titleReady) return;

    UIImageView *drawn = canPlaceBadge ? drawnBadgeFor(cell, badge, style) : nil;
    SGRCreditChange *change = startCreditChange(cell, subtitle, loadedContainer, hideArtistLine);
    change.subtitleOccupied = occupied;
    if (centerTitle || canPlaceBadge) change.title = title;
    if (canPlaceBadge) {
        frame.size.width = narrowWidth;
        if (textAtRight) frame.origin.x += room;
        reserveLabel(frames, title, frame);
    } else if (drawBadge) {
        change.badgeSkipped = YES;
    }
    if (centerTitle) {
        change.titleCentered = YES;
        CGFloat scale = row.window.screen.scale ?: UIScreen.mainScreen.scale;
        CGPoint centre = [title.superview convertPoint:CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)) toView:row];
        CGFloat dy = round((CGRectGetMidY(row.bounds) - centre.y) * scale) / scale;
        change.shift = CGAffineTransformMakeTranslation(0, dy);
        title.transform = change.shift;
        if (indicator && !CGRectIsEmpty(indicator.bounds) && CGAffineTransformIsIdentity(indicator.transform)) {
            CGFloat offset = centre.y + dy
                           - CGRectGetMidY([indicator convertRect:indicator.bounds toView:row]);
            offset = round(offset * scale) / scale;
            if (offset != 0) {
                change.indicator = indicator;
                indicator.transform = change.indicatorShift = CGAffineTransformMakeTranslation(0, offset);
            }
        }
    }

    if (canPlaceBadge) {
        // The Spotify snapshot includes the source layer's opacity, but not its parents'.
        CGFloat alpha = style == SGRExplicitBadgeSpotify ? 1 : badge.alpha;
        for (UIView *v = badge.superview; v != row; v = v.superview) alpha *= v.alpha;
        drawn.alpha = alpha;
        CGSize size = badge.bounds.size;
        CGFloat textWidth = MIN(ceil(text.width), narrowWidth);
        CGFloat x = textAtRight ? narrowWidth - textWidth - kBadgeGap - size.width : textWidth + kBadgeGap;
        CGRect inBox = CGRectMake(frame.origin.x + x, CGRectGetMidY(frame) + change.shift.ty - size.height / 2, size.width, size.height);
        drawn.frame = [title.superview convertRect:inBox toView:row];
        if (drawn.superview != row) [row addSubview:drawn];
        change.drawnBadge = drawn;
    }
    if (badge) {
        change.badge = badge;
        change.badgeAlpha = badge.alpha;
        change.otherBadge = other;
        change.otherBadgeAlpha = other.alpha;
        if (canPlaceBadge || !drawBadge) {
            if (!hideArtistLine) collapseBadgeGap(change, row, subtitle, badge, other, leading, rtl);
            silenceBadge(cell, badge, change);
            silenceBadge(cell, other, change);
        }
    }
    static BOOL logged;
    if (!logged && (hideArtistLine || canPlaceBadge)) {
        logged = YES;
        SGLog(@"redesign album: credit layout artist=%@, badge=%@", hideArtistLine ? @"hidden" : @"shown", canPlaceBadge ? @"beside-title" : @"none");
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
        SGRAlbumPlaysMarkSpotifyMenu(SGSpotifyTrackFromMenu(control.accessibilityIdentifier), spotifyCountsForPage(page));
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

static void drawTrackCount(UIView *cell, UIView *row, UILabel *title, UIView *subtitle, UIView *menu, NSString *text,
                           CGFloat columnWidth, CGFloat menuInset, CGFloat actionInset);

static void applyCount(UIView *cell, UIView *row, UIView *page, UIView *container, UILabel *title) {
    if (!cell.window) return;
    NSString *album = objc_getAssociatedObject(page, &kAlbumKey);
    BOOL spotify = SGRAlbumUsesSpotifyCounts();
    if (!album && !spotify) return;
    if (!title) return;
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    if (!menu || !shownUnder(menu, row) || CGRectIsEmpty(menu.bounds)) return;
    SGRAlbumCountPage *state = spotify ? spotifyCountsForPage(page) : nil;
    NSString *uri = spotify ? SGSpotifyTrackFromMenu(menu.accessibilityIdentifier) : nil;
    NSString *text = spotify ? SGRAlbumSpotifyPlaysText(uri ? state.counts[uri] : nil)
                             : SGRAlbumPlaysText(SGRAlbumPlayCount(album, originalListTitle(title)));
    NSNumber *cached = objc_getAssociatedObject(page, &kAlbumCountWidthKey);
    CGFloat width = cached.doubleValue;
    if (!cached) {
        NSArray<NSNumber *> *counts = spotify ? state.counts.allValues : @[@(SGRAlbumPlayCount(album, originalListTitle(title)))];
        for (NSNumber *count in counts) {
            NSString *formatted = spotify ? SGRAlbumSpotifyPlaysText(count) : SGRAlbumPlaysText(count.unsignedIntegerValue);
            width = MAX(width, SGRTrackCountTextWidth(formatted));
        }
        objc_setAssociatedObject(page, &kAlbumCountWidthKey, @(width), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [UIView performWithoutAnimation:^{
        drawTrackCount(cell, row, title, container, menu, text, width, kAlbumCountMenuInset, kAlbumCountActionInset);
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
    if (!title || !menu || !shownUnder(menu, row) || CGRectIsEmpty(menu.bounds)) return;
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

    CGRect titleBox = [title convertRect:title.bounds toView:row];
    CGFloat available = rtl ? CGRectGetMaxX(titleBox) - MAX(CGRectGetMinX(titleBox), limit)
                            : MIN(CGRectGetMaxX(titleBox), limit) - CGRectGetMinX(titleBox);
    if (available < title.font.lineHeight * 3) return;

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
    drawTrackCount(cell, row, title, subtitle, menu, text, columnWidth, 0, 1);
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
    [UIView performWithoutAnimation:^{
        if (!CGRectEqualToRect(title.bounds, geometry.bounds)) title.bounds = geometry.bounds;
        if (!CGPointEqualToPoint(title.center, geometry.center)) title.center = geometry.center;
    }];
}

static SGRAlbumFrames *beginLabelLayout(UIView *cell) {
    SGRAlbumFrames *frames = objc_getAssociatedObject(cell, &kLabelFrames);
    for (UILabel *label in frames.keyEnumerator.allObjects) {
        SGRAlbumLabelFrame *frame = [frames objectForKey:label];
        CGRect current = layoutFrame(label);
        if (!CGRectEqualToRect(current, frame.settled)) frame.natural = current;
        frame.settled = frame.natural;
    }
    return frames ?: [NSMapTable weakToStrongObjectsMapTable];
}

static void alignContinuation(UILabel *label, SGRAlbumLabelFrame *frame, BOOL align) {
    if (!align && !frame.alignedParagraph) return;
    NSAttributedString *text = label.attributedText;
    NSRange range;
    NSParagraphStyle *style = text.length ? [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:&range] : nil;
    NSParagraphStyle *replacement = nil;
    if (frame.alignedParagraph && [style isEqual:frame.alignedParagraph]) {
        if (align) return;
        replacement = frame.sourceParagraph;
    }
    frame.sourceParagraph = frame.alignedParagraph = nil;
    if (align && style.firstLineHeadIndent && style.headIndent != style.firstLineHeadIndent) {
        NSMutableParagraphStyle *aligned = [style mutableCopy];
        aligned.headIndent = style.firstLineHeadIndent;
        frame.sourceParagraph = style;
        replacement = frame.alignedParagraph = aligned;
    }
    if (replacement) {
        NSMutableAttributedString *updated = [text mutableCopy];
        [updated addAttribute:NSParagraphStyleAttributeName value:replacement range:range];
        label.attributedText = updated;
    }
}

static void restoreLabels(UIView *cell) {
    SGRAlbumFrames *frames = objc_getAssociatedObject(cell, &kLabelFrames);
    for (UILabel *label in frames) {
        SGRAlbumLabelFrame *frame = [frames objectForKey:label];
        alignContinuation(label, frame, NO);
        if (frame.wrapped && label.numberOfLines == kTrackLines) label.numberOfLines = 1;
        if (CGRectEqualToRect(layoutFrame(label), frame.settled)) {
            CGRect bounds = label.bounds;
            bounds.size = frame.natural.size;
            setTitleGeometry(label, (SGRTitleGeometry){CGPointMake(CGRectGetMidX(frame.natural), CGRectGetMidY(frame.natural)), bounds});
        }
    }
    objc_setAssociatedObject(cell, &kLabelFrames, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Encore solves the label's constraints independently of the cell. Keep the final
// geometry after all decorators, whether or not the row has an ordinal.
static void keepLabelLayout(UIView *cell, UILabel *title, CGRect frame, NSMutableArray<dispatch_block_t> *checks) {
    UIView *owner = title.superview;
    if (!owner) return;
    __weak UILabel *weakTitle = title;
    __weak UIView *weakCell = cell, *weakOwner = owner;
    CGSize size = owner.bounds.size;
    SGRTitleGeometry settled = titleGeometry(title);
    settled.bounds.size = frame.size;
    settled.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if (!hasTitleGeometry(title, settled)) setTitleGeometry(title, settled);
    if (!checks) return;
    [checks addObject:^{
        UILabel *label = weakTitle;
        if (!label || label.superview != weakOwner) return;
        if (!CGSizeEqualToSize(weakOwner.bounds.size, size)) [weakCell setNeedsLayout];
        else if (!hasTitleGeometry(label, settled)) setTitleGeometry(label, settled);
    }];
    // A shared owner has one observer even when it lays out several labels.
    __weak NSArray *active = checks;
    void (^layout)(UIView *) = ^(UIView *view) {
        for (dispatch_block_t check in active) check();
    };
    // Encore.StackView observes its arranged labels' hidden state through KVO,
    // so the Kit can't subclass those owners. Observe their class pass instead.
    if ([owner isKindOfClass:%c(SPTEncoreLabel)])
        objc_setAssociatedObject(owner, &kEncoreLayout, layout, OBJC_ASSOCIATION_COPY_NONATOMIC);
    else SGRObserveLayout(owner, layout);
}

// Between the number's column, or the bars', and the text.
static const CGFloat kOrdinalGap = 6;

// With track numbers: the album's column for them, from the page margin at the row's leading edge (`start`, an x in the
// row) and as wide as the album's widest number or the playing bars, whichever is wider -- the bars alone while the
// album's numbers are loading or could not be read -- so every row's text starts at one x whatever its number and
// whether it plays. Zero wide while numbers are off.
typedef struct { CGFloat start, width; } SGRGutter;

@interface SGROrdinal : UILabel
@property (nonatomic, weak) UILabel *titleLabel;
@property (nonatomic) CGRect slot;
@property (nonatomic) BOOL inGutter;
@property (nonatomic, strong) NSMapTable<UIView *, NSArray<NSValue *> *> *lineShifts;
// Spotify's playing indicator moved into the column, made after the artist line's change and put back before it.
@property (nonatomic, weak) UIView *signal;
@property (nonatomic) CGAffineTransform signalBefore, signalShift;
@end
@implementation SGROrdinal
@end

static char kOrdinal;
static NSHashTable<UIView *> *ordinalCells;
static char kOrdinalSignal;

static void observeOrdinalSignal(UIView *cell, UIView *wrapper) {
    UIView *old = objc_getAssociatedObject(cell, &kOrdinalSignal);
    if (old == wrapper) return;
    if (old) SGRObserveVisibilityForKey(old, &kOrdinalSignal, nil);
    objc_setAssociatedObject(cell, &kOrdinalSignal, wrapper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (wrapper) {
        __weak UIView *weakCell = cell;
        SGRObserveVisibilityForKey(wrapper, &kOrdinalSignal, ^{ [weakCell setNeedsLayout]; });
    }
}

static void forgetOrdinalCell(UIView *cell) {
    [ordinalCells removeObject:cell];
    observeOrdinalSignal(cell, nil);
}

@interface SGROrdinalPlayback : NSObject <SGPlayerStateObserver>
@end
@implementation SGROrdinalPlayback
- (void)playerStateDidChange:(SPTPlayerState *)state {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!SGRPlayingBarsEnabled())
            for (UIView *cell in ordinalCells.allObjects) [cell setNeedsLayout];
    });
}
@end

static void restoreSignal(UIView *cell) {
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    UIView *signal = number.signal;
    if (signal && CGAffineTransformEqualToTransform(signal.transform, number.signalShift)) signal.transform = number.signalBefore;
    number.signal = nil;
}

static void restoreLine(SGROrdinal *number, NSArray<UIView *> *keep) {
    for (UIView *view in number.lineShifts.keyEnumerator.allObjects) {
        if ([keep containsObject:view]) continue;
        NSArray<NSValue *> *shift = [number.lineShifts objectForKey:view];
        if (CGAffineTransformEqualToTransform(view.transform, shift[1].CGAffineTransformValue)) view.transform = shift[0].CGAffineTransformValue;
        [number.lineShifts removeObjectForKey:view];
    }
}

static void restoreOrdinal(UIView *cell) {
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    restoreLine(number, nil);
    number.titleLabel = nil;
    [number removeFromSuperview];
}

// The second line, as far as it is laid out apart from the title: the artists' line (with the badges in a loaded row),
// a metadata strip beside it, and a loading row's badges, which are the row's own.
static NSArray<UIView *> *lineOf(UIView *row, UIView *container) {
    static char kLineBadgeKeys[2];
    NSArray<NSString *> *badges = @[@"Components.UI.ExplicitIcon", @"Components.UI.19andOverIcon"];
    NSMutableArray<UIView *> *line = [NSMutableArray array];
    if (container) [line addObject:container];
    for (UIView *sibling in container.superview.subviews)
        if (sibling != container && SGClassNamed(sibling.class, @"SubtitlePlacementMetadataStripView")) [line addObject:sibling];
    for (NSUInteger i = 0; i < badges.count; i++) {
        UIView *badge = SGRFindByIdentifier(row, badges[i], &kLineBadgeKeys[i]);
        if (badge && !(container && [badge isDescendantOfView:container])) [line addObject:badge];
    }
    return line;
}

static BOOL drawsInLine(UIView *view) {
    return !view.hidden && !CGRectIsEmpty(view.bounds);
}

// The numbers' digits, one width each, at the title's size. Not in the title's own face: Spotify sets an emoji-only title
// in AppleColorEmoji, whose digits are over twice as wide, and that row's column would stand 26pt in from its album's.
static UIFont *ordinalFont(UILabel *title) {
    return SGMonospacedDigitsFont([UIFont systemFontOfSize:title.font.pointSize]);
}

static SGRGutter gutterOf(UIView *page, UIView *row, UILabel *title, BOOL rtl) {
    if (!sg_trackNumbers) return (SGRGutter){0, 0};
    SGRAlbumTrackIndex *index = objc_getAssociatedObject(page, &kTrackIndex);
    CGFloat width = SGRInlineBarsWidth;
    if (index && title.font) {
        // The widest number is the one with the most digits.
        NSDictionary *font = @{NSFontAttributeName: ordinalFont(title)};
        width = MAX(width, ceil([@(index.highestNumber).stringValue sizeWithAttributes:font].width));
    }
    return (SGRGutter){rtl ? CGRectGetWidth(row.bounds) - SGRSideMargin : SGRSideMargin, width};
}

// How far into its label the title's text starts. Spotify makes room for its playing indicator inside the current track's
// title, not by moving the label: the label stays under the indicator and its first line is indented by the indicator's
// width (9.2.2: 16pt), the indent gone again with the indicator.
static CGFloat titleIndent(UILabel *title) {
    NSAttributedString *text = title.attributedText;
    if (!text.length) return 0;
    NSParagraphStyle *style = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    return style.firstLineHeadIndent;
}

// Where the text starts after the gutter: an x in the row, its left edge, or right to left its right edge.
static CGFloat columnOf(SGRGutter gutter, BOOL rtl) {
    return rtl ? gutter.start - gutter.width - kOrdinalGap : gutter.start + gutter.width + kOrdinalGap;
}

static CGAffineTransform originalLineTransform(SGROrdinal *number, UIView *view) {
    NSArray<NSValue *> *shift = [number.lineShifts objectForKey:view];
    return shift && CGAffineTransformEqualToTransform(view.transform, shift[1].CGAffineTransformValue)
        ? shift[0].CGAffineTransformValue : view.transform;
}

// Measure against the unshifted line, even when the previous translation is still installed.
static void shiftLine(SGROrdinal *number, UIView *row, NSArray<UIView *> *line, CGFloat column, BOOL rtl, SGRAlbumFrames *frames) {
    BOOL found = NO;
    CGFloat edge = 0, limit = 0;
    for (UIView *view in line) {
        if (!drawsInLine(view)) continue;
        CGAffineTransform base = originalLineTransform(number, view);
        CGRect frame = CGRectOffset(view.frame, base.tx - view.transform.tx, base.ty - view.transform.ty);
        if ([view isKindOfClass:UILabel.class]) frame = labelFrame(frames, (UILabel *)view);
        frame = [view.superview convertRect:frame toView:row];
        CGFloat lead = rtl ? CGRectGetMaxX(frame) : CGRectGetMinX(frame), end = rtl ? CGRectGetMinX(frame) : CGRectGetMaxX(frame);
        edge = !found ? lead : rtl ? MAX(edge, lead) : MIN(edge, lead);
        limit = !found ? end : rtl ? MIN(limit, end) : MAX(limit, end);
        found = YES;
    }
    if (!found || column == edge) {
        restoreLine(number, nil);
        return;
    }
    CGFloat step = column - edge;
    if (!number.lineShifts) number.lineShifts = [NSMapTable weakToStrongObjectsMapTable];
    for (UIView *view in line) {
        CGAffineTransform base = originalLineTransform(number, view);
        CGAffineTransform shift = CGAffineTransformTranslate(base, step, 0);
        BOOL directLabel = [view isKindOfClass:UILabel.class] && CGAffineTransformIsIdentity(base);
        if (!directLabel && !CGAffineTransformEqualToTransform(view.transform, shift)) {
            [number.lineShifts setObject:@[[NSValue valueWithCGAffineTransform:base], [NSValue valueWithCGAffineTransform:shift]] forKey:view];
            view.transform = shift;
        }
        SGForEachView(view, ^(UIView *v) {
            if (![v isKindOfClass:UILabel.class] || !CGAffineTransformIsIdentity(v.transform)) return;
            UILabel *label = (UILabel *)v;
            CGRect narrow = labelFrame(frames, label);
            if (v == view) narrow.origin.x += step;
            CGRect inRow = [v.superview convertRect:narrow toView:row];
            CGFloat over = rtl ? limit - CGRectGetMinX(inRow) : CGRectGetMaxX(inRow) - limit;
            if (over > 0) {
                over = MIN(over, narrow.size.width);
                narrow.size.width -= over;
                if (rtl) narrow.origin.x += over;
            } else if (v != view) return;
            reserveLabel(frames, label, narrow);
        });
    }
}

static SGROrdinal *applyOrdinal(UIView *cell, UIView *row, UIView *page, BOOL bars, UIView *indicator, SGRGutter gutter,
                                NSArray<UIView *> *line, BOOL *mark, SGRAlbumFrames *frames) {
    SGRAlbumTrackIndex *index = objc_getAssociatedObject(page, &kTrackIndex);
    if (!bars && !gutter.width) return nil;
    UILabel *title = titleOf(row);
    if (!title.text.length || !CGAffineTransformIsIdentity(title.transform)) return nil;
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    NSString *uri = SGSpotifyTrackFromMenu(menu.accessibilityIdentifier);
    NSNumber *position = sg_trackNumbers ? [index numberForURI:uri title:originalListTitle(title)] : nil;
    bars = bars && [uri isEqual:SGURIString(SGPlayerState().track.URI)] &&
        (indicator || ([objc_getAssociatedObject(page, &kIndexAlbum) isEqual:pageAlbumURI(page)] &&
                    [index numberForURI:uri title:nil] != nil));
    if (!bars && !gutter.width) return nil;
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    if (!number) {
        number = [SGROrdinal new];
        number.userInteractionEnabled = number.isAccessibilityElement = NO;
        number.textAlignment = NSTextAlignmentCenter;
        objc_setAssociatedObject(cell, &kOrdinal, number, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Spotify's own playing indicator stands in for the number where the bars do not.
    NSString *text = indicator && !bars ? nil : position.stringValue;
    if (number.text != text && ![number.text isEqual:text]) number.text = text;
    UIFont *font = ordinalFont(title);
    if (![number.font isEqual:font]) number.font = font;
    if (![number.textColor isEqual:SGRSecondary()]) number.textColor = SGRSecondary();
    if (position) {
        if (SGRHasMountedBars(cell)) SGRApplyOrdinalAlpha(cell, number, title.alpha);
        else if (number.alpha != title.alpha) number.alpha = title.alpha;
    }
    CGRect frame = labelFrame(frames, title);
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect inRow = [title.superview convertRect:frame toView:row];
    CGFloat width, lead, x;
    if (gutter.width) {
        // The title's text to the column, from wherever Spotify has it; the indicator's room in it now lies over the gutter.
        width = gutter.width;
        CGFloat column = columnOf(gutter, rtl), indent = titleIndent(title);
        lead = rtl ? CGRectGetMaxX(inRow) - indent - column : column - CGRectGetMinX(inRow) - indent;
        if (indent) {
            static dispatch_once_t once;
            dispatch_once(&once, ^{ SGLog(@"redesign album: the current track's title indented %.0fpt for Spotify's indicator, its text kept on the column", indent); });
        }
        x = rtl ? gutter.start - width : gutter.start;
    } else {
        // No numbers: the bars before this title alone, in the room a native indicator leaves before it.
        width = SGRInlineBarsWidth;
        CGFloat reserved = 0;
        if (indicator) {
            CGRect signal = [indicator convertRect:indicator.bounds toView:row];
            if (rtl ? CGRectGetMinX(signal) >= CGRectGetMaxX(inRow) : CGRectGetMaxX(signal) <= CGRectGetMinX(inRow))
                reserved = MIN(width + kOrdinalGap, rtl ? CGRectGetMaxX(signal) - CGRectGetMaxX(inRow) : CGRectGetMinX(inRow) - CGRectGetMinX(signal));
        }
        lead = width + kOrdinalGap - reserved;
        x = rtl ? CGRectGetMaxX(inRow) + reserved - width : CGRectGetMinX(inRow) - reserved;
    }
    if (frame.size.width <= lead || (bars && frame.size.height <= 0)) return nil;
    number.slot = CGRectMake(x, inRow.origin.y, width, inRow.size.height);
    number.inGutter = gutter.width > 0;
    frame.size.width -= lead;
    if (!rtl) frame.origin.x += lead;
    reserveLabel(frames, title, frame);
    if (gutter.width) shiftLine(number, row, line, columnOf(gutter, rtl), rtl, frames);
    if (number.superview != row) [row addSubview:number];
    number.titleLabel = title;
    *mark = bars;
    return number;
}

// The number's box on the title's line: the middle of the row where the artist line's change centred the title there,
// else of the title's element, which the row measured for its type and not for the glyphs in it.
static void placeOrdinal(SGROrdinal *number, UIView *row, CGFloat offset) {
    CGFloat scale = row.window.screen.scale ?: UIScreen.mainScreen.scale;
    UILabel *title = number.titleLabel;
    UIView *box = titleBoxOf(row);
    CGFloat middle = CGAffineTransformIsIdentity(title.transform) ? CGRectGetMidY([box convertRect:box.bounds toView:row])
                                                                   : CGRectGetMidY(row.bounds);
    CGFloat height = ceil(number.font.lineHeight * scale) / scale;
    CGRect frame = number.slot;
    frame.origin.y = round((middle + offset - height / 2) * scale) / scale;
    frame.size.height = height;
    if (!CGRectEqualToRect(number.frame, frame)) number.frame = frame;
}

// Spotify's playing indicator, where it stands in for the number, centred in the number's box.
static void centreSignal(SGROrdinal *number, UIView *row, UIView *indicator) {
    CGFloat scale = row.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGRect signal = [indicator convertRect:indicator.bounds toView:row];
    CGFloat dx = round((CGRectGetMidX(number.frame) - CGRectGetMidX(signal)) * scale) / scale;
    CGFloat dy = round((CGRectGetMidY(number.frame) - CGRectGetMidY(signal)) * scale) / scale;
    if (dx == 0 && dy == 0) return;
    number.signal = indicator;
    number.signalBefore = indicator.transform;
    number.signalShift = CGAffineTransformTranslate(indicator.transform, dx, dy);
    indicator.transform = number.signalShift;
}

static const CGFloat kSingleLineHeight = 52;
static char kTrackFitKey;

@interface SGRAlbumTrackFit : NSObject
@property (nonatomic, weak) UIView *content;
@property (nonatomic, copy) NSString *category;
@property (nonatomic) CGSize natural;
@property (nonatomic) UIViewAutoresizing resizing;
@property (nonatomic) BOOL clipped;
@property (nonatomic) CGFloat height, titleOffset;
@property (nonatomic, strong) NSHashTable<UIView *> *unclipped;
@property (nonatomic, strong) NSMapTable<UIView *, NSArray<NSValue *> *> *shifts;
@end
@implementation SGRAlbumTrackFit @end

static UIView *trackPage(UICollectionViewCell *cell) {
    if (!SGRIsTrackContent(cell.contentView.subviews.firstObject)) return nil;
    UIView *page = SGRAlbumPageOf(cell);
    return page && ![SGRCreativeWorkURI(page) hasPrefix:@"spotify:show:"] ? page : nil;
}

static void restoreTrackShifts(SGRAlbumTrackFit *fit) {
    for (UIView *view in fit.shifts) {
        NSArray<NSValue *> *shift = [fit.shifts objectForKey:view];
        if (CGAffineTransformEqualToTransform(view.transform, shift.lastObject.CGAffineTransformValue))
            view.transform = shift.firstObject.CGAffineTransformValue;
    }
    [fit.shifts removeAllObjects];
}

static void restoreTrackFit(UICollectionViewCell *cell) {
    SGRAlbumTrackFit *fit = objc_getAssociatedObject(cell, &kTrackFitKey);
    if (!fit) return;
    objc_setAssociatedObject(cell, &kTrackFitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    restoreTrackShifts(fit);
    for (UIView *view in fit.unclipped) view.clipsToBounds = YES;
    cell.contentView.autoresizingMask = fit.resizing;
    cell.contentView.frame = cell.bounds;
    cell.clipsToBounds = fit.clipped;
}

static void placeTrack(UICollectionViewCell *cell, SGRAlbumTrackFit *fit) {
    UIView *content = cell.contentView;
    content.autoresizingMask &= ~UIViewAutoresizingFlexibleHeight;
    cell.clipsToBounds = YES;
    CGRect frame = CGRectMake(0, (cell.bounds.size.height - fit.natural.height) / 2, cell.bounds.size.width, fit.natural.height);
    if (!CGRectEqualToRect(content.frame, frame)) content.frame = frame;
}

static CGFloat wrapTrackLabel(SGRAlbumFrames *frames, UILabel *label, BOOL inGutter) {
    if (!label.text.length || !singleLineSource(frames, label)) return 0;
    CGRect frame = labelFrame(frames, label);
    if (CGRectIsEmpty(frame)) return 0;
    if (fitsTrackLine(label, frame.size.width, NULL)) return 0;
    if (inGutter && titleIndent(label)) alignContinuation(label, [frames objectForKey:label], YES);
    if (label.numberOfLines != kTrackLines) label.numberOfLines = kTrackLines;
    CGFloat height = ceil([label sizeThatFits:CGSizeMake(frame.size.width, CGFLOAT_MAX)].height);
    if (height <= frame.size.height) {
        label.numberOfLines = 1;
        return 0;
    }
    CGFloat extra = height - frame.size.height;
    frame.size.height = height;
    reserveLabel(frames, label, frame);
    return extra;
}

static void shiftTrackPart(SGRAlbumTrackFit *fit, UIView *view, CGFloat dy) {
    if (!view || !dy) return;
    if (!fit.shifts) fit.shifts = [NSMapTable weakToStrongObjectsMapTable];
    CGAffineTransform shift = CGAffineTransformTranslate(view.transform, 0, dy);
    [fit.shifts setObject:@[[NSValue valueWithCGAffineTransform:view.transform], [NSValue valueWithCGAffineTransform:shift]] forKey:view];
    view.transform = shift;
}

// Only a settled row knows about the final title width, moved badges and late metadata.
// Ask the collection to refit on a transition, never from inside the fitting pass.
static CGFloat fitTrack(UICollectionViewCell *cell, UIView *row, SGRCreditChange *credit, UILabel *title,
                        UILabel *artist, NSArray<UIView *> *line, UIView *indicator, SGRAlbumFrames *frames) {
    SGRAlbumTrackFit *fit = objc_getAssociatedObject(cell, &kTrackFitKey);
    CGFloat bottom = CGRectGetMaxY(row.bounds);
    UICollectionView *list = (id)cell.superview;
    if (![list isKindOfClass:UICollectionView.class] ||
        ![list.collectionViewLayout isKindOfClass:UICollectionViewCompositionalLayout.class] ||
        ![list.superview isKindOfClass:%c(_TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView)]) {
        restoreTrackFit(cell);
        return bottom;
    }
    NSString *category = cell.traitCollection.preferredContentSizeCategory;
    if (!fit && (!cell.contentView.translatesAutoresizingMaskIntoConstraints ||
        !CGRectEqualToRect([row convertRect:row.bounds toView:cell], cell.bounds))) return bottom;
    BOOL compact = credit.titleCentered && singleLineSource(frames, title) && title.text.length &&
        UIContentSizeCategoryCompareToCategory(category, UIContentSizeCategoryLarge) != NSOrderedDescending &&
        MAX(title.font.lineHeight, labelFrame(frames, title).size.height) < kSingleLineHeight &&
        (fit ? fit.natural.height : cell.bounds.size.height) > kSingleLineHeight;
    SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
    CGFloat heading = wrapTrackLabel(frames, title, number.titleLabel == title && number.inGutter);
    CGFloat credits = title && SGRVisibleThroughRow(artist, row) ? wrapTrackLabel(frames, artist, NO) : 0;
    CGFloat extra = heading + credits;
    if (!fit) {
        if (!compact && !extra) return bottom;
        fit = [SGRAlbumTrackFit new];
        fit.content = cell.contentView.subviews.firstObject;
        fit.category = category;
        fit.natural = cell.bounds.size;
        fit.resizing = cell.contentView.autoresizingMask;
        fit.clipped = cell.clipsToBounds;
        objc_setAssociatedObject(cell, &kTrackFitKey, fit, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    fit.titleOffset = -extra / 2;
    if (!extra && fit.unclipped) {
        for (UIView *view in fit.unclipped) view.clipsToBounds = YES;
        fit.unclipped = nil;
    }
    if (extra) {
        if (!fit.unclipped) fit.unclipped = [NSHashTable weakObjectsHashTable];
        for (UIView *part in @[title.superview, artist.superview ?: row]) {
            for (UIView *v = part; v && v != cell; v = v.superview) {
                if (!v.clipsToBounds) continue;
                [fit.unclipped addObject:v];
                v.clipsToBounds = NO;
            }
        }
        reserveLabel(frames, title, CGRectOffset(labelFrame(frames, title), 0, fit.titleOffset));
        for (UIView *part in line) shiftTrackPart(fit, part, heading + fit.titleOffset);
        if (!sg_trackNumbers) shiftTrackPart(fit, indicator, fit.titleOffset);
        UIImageView *badge = credit.drawnBadge;
        badge.frame = CGRectOffset(badge.frame, 0, fit.titleOffset);
    }
    CGFloat height = (compact ? kSingleLineHeight : fit.natural.height) + ceil(extra);
    if (fit.height != height) {
        fit.height = height;
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_async(dispatch_get_main_queue(), ^{
            UICollectionViewCell *current = weakCell;
            if (current.superview != list || objc_getAssociatedObject(current, &kTrackFitKey) != fit ||
                fit.height != height || current.contentView.subviews.firstObject != fit.content) return;
            NSIndexPath *path = [list indexPathForCell:current];
            if (path) SGRFitHeight(list.collectionViewLayout, path, height);
        });
    }
    if (!compact && !extra && cell.bounds.size.height == fit.natural.height) restoreTrackFit(cell);
    else placeTrack(cell, fit);
    return CGRectGetMaxY([cell convertRect:cell.bounds toView:row]);
}

static void applyRow(UIView *cell, UIView *page) {
    clearSurface(cell);
    UIView *row = SGRFindByIdentifier(cell, @"Components.UI.RetrievalRow*", &kRowKey);
    if (!row) {
        restoreTrackFit((id)cell);
        restoreLabels(cell);
        restoreOrdinal(cell);
        SGRRestoreListTrackTitle(cell);
        forgetOrdinalCell(cell);
        SGRForgetBarsRow(cell, SGRBarsAlbum);
        SGRFieldForgetTrack(cell);
        restoreMore(cell);
        return;
    }
    // The row, and every box the element framework wraps it in on the way back up to the cell.
    for (UIView *v = row; v; v = v.superview) {
        clearSurface(v);
        if (v == cell) break;
    }

    offerMotionRow((UICollectionViewCell *)cell, row, page);
    // Child layouts during this solve see restored badges, not a change to a settled row.
    objc_setAssociatedObject(row, &kRowSizeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRWatchBarsRow(cell, SGRBarsAlbum);
    BOOL bars = SGRPlayingBarsEnabled() && cell.window && [row.accessibilityIdentifier isEqual:@"Components.UI.RetrievalRowElementUI_Loaded"];
    [((UICollectionViewCell *)cell).contentView layoutIfNeeded];
    UIView *container = subtitleOf(row);
    UIView *subtitle = [container.accessibilityIdentifier isEqual:@"EncoreConsumerMobile.View.Granular.Subtitle"] ? container
        : SGRFindByIdentifier(container ?: row, @"RetrievalRowElementUI.Subtitle.Label", &kSubtitleLabelKey);
    SGForEachView(subtitle, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)v;
        if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail)
            label.lineBreakMode = NSLineBreakByTruncatingTail;
        if (![label.textColor isEqual:SGRSecondary()]) label.textColor = SGRSecondary();
    });
    UILabel *title = titleOf(row);
    if (title.numberOfLines == 1 && title.lineBreakMode != NSLineBreakByTruncatingTail)
        title.lineBreakMode = NSLineBreakByTruncatingTail;
    SGRShowListTrackTitle(cell, SGFlag(SGRKeyAlbumSimplifyTrackTitles, NO) ? title : nil);
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL inRow = countsPlace() == SGRAlbumPlayCountsInRow;
    if (inRow) [title.superview layoutIfNeeded];
    if (container && container != subtitle) [subtitle.superview layoutIfNeeded];
    if (inRow) [subtitle layoutIfNeeded];
    NSArray<UIView *> *line = lineOf(row, container ?: subtitle);
    SGRGutter gutter = gutterOf(page, row, title, rtl);
    if (countsPlace() == SGRAlbumPlayCountsInMenu) watchMenu(cell, row);
    BOOL mark = NO;
    UIView *wrapper = SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", NULL);
    if (sg_trackNumbers) {
        [ordinalCells addObject:cell];
        observeOrdinalSignal(cell, SGRPlayingBarsEnabled() ? nil : wrapper);
    }
    SGRObserveIndicator(cell, wrapper, row, nil, nil, nil);
    UIView *indicator = SGRVisibleThroughRow(wrapper, row) ? wrapper : nil;
    restoreLine(objc_getAssociatedObject(cell, &kOrdinal), sg_trackNumbers ? line : nil);
    SGRAlbumFrames *frames = beginLabelLayout(cell);
    SGROrdinal *number = sg_trackNumbers || bars ? applyOrdinal(cell, row, page, bars, indicator, gutter, line, &mark, frames) : nil;
    if (!number) restoreOrdinal(cell);
    if (inRow) {
        applyCount(cell, row, page, container ?: subtitle, title);
        SGRCountChange *change = objc_getAssociatedObject(cell, &kCountChangeKey);
        for (UILabel *label in change.limitedLabels) {
            SGRTrackTextLimit *limit = objc_getAssociatedObject(label, &kTrackTextLimitKey);
            if (!limit) continue;
            CGRect narrow = labelFrame(frames, label);
            CGRect inRowBox = [label.superview convertRect:narrow toView:row];
            CGFloat over = limit.rtl ? limit.edge - CGRectGetMinX(inRowBox) : CGRectGetMaxX(inRowBox) - limit.edge;
            if (over <= 0 || narrow.size.width - over < label.font.lineHeight) continue;
            narrow.size.width -= over;
            if (limit.rtl) narrow.origin.x += over;
            reserveLabel(frames, label, narrow);
        }
    }
    applyCredit(cell, row, page, container, subtitle, title, wrapper, frames);
    SGRCreditChange *credit = objc_getAssociatedObject(cell, &kChangeKey);
    CGFloat bottom = fitTrack((id)cell, row, credit, title, onlyLabel(subtitle), line, indicator, frames);
    SGRAlbumTrackFit *fit = objc_getAssociatedObject(cell, &kTrackFitKey);
    if (frames.count) {
        NSMutableArray *checks = [NSMutableArray array];
        for (UILabel *label in frames.keyEnumerator.allObjects) {
            SGRAlbumLabelFrame *frame = [frames objectForKey:label];
            BOOL wrapped = frame.settled.size.height > frame.natural.size.height;
            if (!wrapped || label != number.titleLabel || !number.inGutter) alignContinuation(label, frame, NO);
            if (!wrapped && frame.wrapped && label.numberOfLines == kTrackLines) label.numberOfLines = 1;
            frame.wrapped = wrapped;
            BOOL restored = CGRectEqualToRect(frame.natural, frame.settled);
            keepLabelLayout(cell, label, frame.settled, restored ? nil : checks);
            if (restored) [frames removeObjectForKey:label];
        }
        objc_setAssociatedObject(cell, &kLabelFrames, frames, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &kTitleLayout, checks, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(row, &kRowSizeKey, [NSValue valueWithCGSize:row.bounds.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Under the text where it is drawn: after the numbers' column where the text was moved past it, else at the margin.
    CGFloat column = columnOf(gutter, rtl);
    applyHairline(row, !number.inGutter ? SGRSideMargin : rtl ? CGRectGetWidth(row.bounds) - column : column, rtl, bottom);
    if (number) {
        UILabel *title = number.titleLabel;
        if (number.inGutter) {
            placeOrdinal(number, row, fit.titleOffset);
            if (indicator && !mark) centreSignal(number, row, indicator);
        } else {
            CGRect frame = number.slot;
            frame.origin.y = CGRectGetMinY([title convertRect:title.bounds toView:row]);
            if (!CGRectEqualToRect(number.frame, frame)) number.frame = frame;
        }
    }
    if (mark) SGRMountBars(cell, row, number.frame, 0, kCACornerCurveContinuous, YES, indicator, number.text.length ? number : nil);
    else SGRWithdrawBars(cell);
    SGRFieldStyleTrack(cell, title, wrapper, mark ? row.subviews.lastObject : nil, row, SGRAlbumResolvedColor(cell));
    applyMore(cell, row, page);
}

// The row can change size with no layout of its cell: the first row of an album is laid out 150 pt tall while the page
// settles and then shrinks to 60, which left its hairline 90 pt down and the badge moved up beside its title 45 pt
// under it, over the next row. A row of ours that has changed size since its pass lays its cell out again.
static void rowLaidOut(UIView *view) {
    UIView *row = view;
    Class cellClass = %c(_TtC12Element_List18CollectionViewCell);
    NSValue *was;
    while (row && !(was = objc_getAssociatedObject(row, &kRowSizeKey))) {
        if ([row isKindOfClass:cellClass]) return;
        row = row.superview;
    }
    if (!row) return;
    UIView *cell = row.superview;
    while (cell && ![cell isKindOfClass:cellClass]) cell = cell.superview;
    if (!CGSizeEqualToSize(was.CGSizeValue, row.bounds.size)) {
        [cell setNeedsLayout];
        return;
    }
    for (dispatch_block_t check in objc_getAssociatedObject(cell, &kTitleLayout)) check();
    SGRCountChange *countChange = objc_getAssociatedObject(cell, &kCountChangeKey);
    if (countChange) refreshCountActions(row, NO);
    SGRCreditChange *applied = objc_getAssociatedObject(cell, &kChangeKey);
    UIView *container = applied.container ?: subtitleOf(row);
    if (!container || ![container isDescendantOfView:row]) return;
    UIView *subtitle = applied.subtitle ?: ([container.accessibilityIdentifier isEqual:@"EncoreConsumerMobile.View.Granular.Subtitle"] ? container
        : SGRFindByIdentifier(container, @"RetrievalRowElementUI.Subtitle.Label", &kSubtitleLabelKey));
    UIView *loadedContainer = container == subtitle ? nil : container;
    UIView *badge = nil, *other = nil;
    SGRExplicitBadgeStyle style = SGRExplicitBadgeStyleNow();
    BOOL occupied = occupiedCreditLine(row, loadedContainer, subtitle, applied, &badge, &other, nil);
    BOOL wantDrawn = badge != nil && style != SGRExplicitBadgeHidden;
    if ((applied && occupied != applied.subtitleOccupied) ||
        badge != applied.badge || other != applied.otherBadge ||
        (!applied.badgeSkipped && (wantDrawn != (applied.drawnBadge != nil))))
        [cell setNeedsLayout];
}

#pragma mark - the cells

%group SGRAlbumIndicatorInsertion
%hook UIView
- (void)didMoveToWindow {
    %orig;
    if (!self.window || ![self.accessibilityIdentifier isEqual:@"Components.UI.PlayIndicator"]) return;
    for (UIView *cell = self.superview; cell; cell = cell.superview) {
        SGRCreditChange *credit = objc_getAssociatedObject(cell, &kChangeKey);
        if (!credit.title && ![ordinalCells containsObject:cell]) continue;
        SGROrdinal *number = objc_getAssociatedObject(cell, &kOrdinal);
        if (credit.title || (number.superview && !SGRHasMountedBars(cell) && [self isDescendantOfView:number.superview]))
            [cell setNeedsLayout];
        break;
    }
}
%end
%end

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
    // A footer can bring in a prepainted wrapper without another layout pass on its cell.
    if (page) {
        for (UICollectionViewCell *cell in list.visibleCells) {
            if (SGRAlbumFooterContent(cell.contentView.subviews.firstObject)) SGRClearCellPaint(cell);
        }
    }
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
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (id)self;
    SGRAlbumTrackFit *fit = objc_getAssociatedObject(cell, &kTrackFitKey);
    if (!fit) return %orig;
    if (fit.content != cell.contentView.subviews.firstObject || !trackPage(cell) ||
        fit.natural.width != attributes.size.width || ![fit.category isEqual:cell.traitCollection.preferredContentSizeCategory]) {
        [UIView performWithoutAnimation:^{
            objc_setAssociatedObject(cell, &kTitleLayout, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGRRestoreTrackCount(cell);
            restoreTrackFit(cell);
            restoreSignal(cell);
            restoreCredit(cell);
            restoreLabels(cell);
        }];
        [cell setNeedsLayout];
        return %orig;
    }
    UICollectionViewLayoutAttributes *natural = %orig;
    UICollectionViewLayoutAttributes *result = [natural copy];
    result.size = CGSizeMake(result.size.width, fit.height);
    return result;
}

- (void)layoutSubviews {
    // renderInContext: can synchronously lay out the cell before the snapshot exists.
    if (objc_getAssociatedObject(self, &kRenderingBadge)) {
        %orig;
        return;
    }
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    SGRRestoreTrackCount(cell);
    objc_setAssociatedObject(cell, &kTitleLayout, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{
        restoreSignal(cell);
        restoreTrackShifts(objc_getAssociatedObject(cell, &kTrackFitKey));
        restoreCredit(cell);
    }];
    // Flagged again below while it is still an album's track row.
    unwatch((UIView *)self);
    %orig;
    UIView *page = trackPage(cell);
    SGRAlbumTrackFit *fit = objc_getAssociatedObject(cell, &kTrackFitKey);
    [UIView performWithoutAnimation:^{
        if (fit) {
            if (!page || fit.content != cell.contentView.subviews.firstObject) restoreTrackFit(cell);
            else placeTrack(cell, fit);
        }
        // A show's episodes use the same retrieval row, with a thumbnail in the album number column.
        if (page) applyRow(cell, page);
        else {
            restoreLabels(cell);
            restoreOrdinal(cell);
            SGRRestoreListTrackTitle(cell);
            forgetOrdinalCell(cell);
            SGRFieldForgetTrack(cell);
            SGRForgetBarsRow(cell, SGRBarsAlbum);
            restoreMore(cell);
        }
        if (!((SGRCreditChange *)objc_getAssociatedObject(cell, &kChangeKey)).drawnBadge) dropDrawnBadge(cell);
    }];
}

- (void)didMoveToWindow {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    SGRBarsRowMoved(cell);
    if (countsPlace() != SGRAlbumPlayCountsInRow || !cell.window) return;
    UIView *page = SGRIsTrackContent(cell.contentView.subviews.firstObject) ? SGRAlbumPageOf(cell) : nil;
    if (page && ![SGRCreativeWorkURI(page) hasPrefix:@"spotify:show:"]) {
        [cell setNeedsLayout];
        settlePage(page);
    }
}
- (void)prepareForReuse {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    BOOL barsSlot = ((SGROrdinal *)objc_getAssociatedObject(cell, &kOrdinal)).superview && (!sg_trackNumbers || SGRHasMountedBars(cell));
    [UIView performWithoutAnimation:^{
        restoreTrackFit(cell);
        forgetOrdinalCell(cell);
        SGRFieldForgetTrack(cell);
        SGRForgetBarsRow(cell, SGRBarsAlbum);
    }];
    if (!barsSlot) %orig;
    unwatch(cell);
    BOOL changed = objc_getAssociatedObject(cell, &kChangeKey) || objc_getAssociatedObject(cell, &kCountChangeKey);
    [UIView performWithoutAnimation:^{
        dropDrawnBadge(cell);
        objc_setAssociatedObject(cell, &kTitleLayout, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        restoreSignal(cell);
        restoreCredit(cell);
        SGRRestoreTrackCount(cell);
        SGRRestoreListTrackTitle(cell);
        restoreOrdinal(cell);
        restoreLabels(cell);
    }];
    if (barsSlot) %orig;
    if (changed || SGRIsTrackContent(cell.contentView.subviews.firstObject)) [cell setNeedsLayout];
}
%end

%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    rowLaidOut((UIView *)self);
}
%end

%group SGRLoadedCreditLayouts
%hook SPTEncoreLabel
- (void)layoutSubviews {
    %orig;
    void (^layout)(UIView *) = objc_getAssociatedObject(self, &kEncoreLayout);
    if (layout) layout((UIView *)self);
}
%end
%hook _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView
- (void)layoutSubviews {
    UIView *cell = cellOf((UIView *)self);
    NSArray *checks = objc_getAssociatedObject(cell, &kTitleLayout);
    // Don't animate the intermediate reset to Spotify's full-width frame.
    if (checks.count) {
        [UIView performWithoutAnimation:^{
            %orig;
        }];
        for (dispatch_block_t check in checks) check();
    } else %orig;
}
%end
%hook _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView
- (void)layoutSubviews {
    if ([objc_getAssociatedObject(cellOf((UIView *)self), &kTitleLayout) count]) {
        [UIView performWithoutAnimation:^{
            %orig;
        }];
    } else %orig;
    rowLaidOut((UIView *)self);
}
%end
%hook _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView
- (void)layoutSubviews {
    %orig;
    rowLaidOut((UIView *)self);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_trackNumbers = SGFlag(SGRKeyAlbumTrackNumbers, NO);
    if (sg_trackNumbers) {
        ordinalCells = [NSHashTable weakObjectsHashTable];
        static SGROrdinalPlayback *playback;
        playback = [SGROrdinalPlayback new];
        SGAddPlayerStateObserver(playback);
    }
    if (sg_trackNumbers || hidesCredits()) %init(SGRAlbumIndicatorInsertion);
    %init;
    %init(SGRLoadedCreditLayouts);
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
