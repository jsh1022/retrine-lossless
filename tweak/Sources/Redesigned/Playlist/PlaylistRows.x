// Playlist redesign: the track rows on the field, the way the Music app has them -- no surface of their own,
// artwork with rounded corners, and a hairline from the text's edge between one row and the next.
//
// Tree (trees/clean/playlist/02.txt:164-247): a cell id=Playlist.ItemCell holds an Encore.ListRow painted the
// base surface, and in it Encore.ImageView 48x48 (the artwork), Track.Row.Content.Title,
// Track.Row.Content.Subtitle and, at the trailing edge, Components.UI.ContextMenuButton. The row's own paint
// is cleared here rather than left to the Kit's repaint hook, which only hears about a color when Spotify
// sets it and not when a reused cell already carries one.
//
// Spotify's type and its spacing are left alone: the row is 64pt for a title of 18pt, and a larger font of
// the Kit's would be cut off by the box the element framework measured for it.
//
// The pills over the first row (own-playlist/01.txt:33) are a cell of the list: Add, Mix, Notes, Video,
// Edit, Sort and Name & details. Unless switched off (SGRKeyPlaylistHideCuration), the row is closed up -- ListUXPlatform_LayoutKit.ListLayout gives every
// item its height, so the cell can only close up where the layout asks it how tall it wants to be -- and
// Sort and Mix are put on the ⋯ sheet instead (PlaylistMenu.x), where the rest of the row already is. The
// cell is handed over as it lays out, so the sheet has Spotify's own buttons to fire.
//
// Not every cell of the list is a track row. Under the tracks Spotify puts the extender -- Recommended
// songs, its rows and Refresh (ListUXPlatformConsumers_PlaylistExtenderImpl) -- and its heading and its
// Refresh cell paint the base surface over the field, where the black made bands of them (device,
// trees/continuous/2.txt 2026-09-20). So the paint comes off every cell of the page, the Kit's way, and
// only the row below is a row.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPress.h"
#import "Playlist.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"

// Under the text rather than the whole row, as the Music app draws it; the trailing end clears the page margin.
static const CGFloat kHairline = 0.5, kHairlineGap = 12;

static char kRowKey, kTrackRowKey, kArtKey, kArtHolderKey, kSubtitleKey, kLineKey, kToolbarKey, kTitleKey;
static char kChartOffsetsKey, kChartRankKey, kChartLikeKey, kChartClipStatesKey;
static const CGFloat kChartRankInsetReduction = 6, kChartArtworkGapReduction = 7.3;
static const CGFloat kChartLikeCountGap = 2;

@interface SGRChartClipState : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic) BOOL clipped;
@end
@implementation SGRChartClipState
@end

// Whether the curation pills close up (SGRKeyPlaylistHideCuration), read at launch.
static BOOL sg_hideCuration;

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

// `leading`: how far in from the row's leading edge the line starts; it ends SGRSideMargin short of the trailing edge,
// both mirrored right to left.
static void applyHairline(UIView *row, CGFloat leading, BOOL rtl) {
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
    CGRect frame = CGRectMake(rtl ? SGRSideMargin : leading, bounds.size.height - kHairline, width, kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

// Where the artwork has no Encore.ImageView of its own (Track.Row): the holder the picture is drawn in, a private
// class of the row kit that is told by its name. Kept on the row, as the lookups by identifier are.
static UIView *artHolderIn(UIView *row) {
    return SGFindRemembered(row, &kArtHolderKey, ^BOOL(UIView *view) {
        return SGClassEndsWith(view.class, @"ImageViewHolder");
    });
}

// A playlist's row is an Encore.ListRow; the songs liked by one artist have a Track.Row of the same kit.
static UIView *rowIn(UIView *cell) {
    return SGRFindByIdentifier(cell, @"Encore.ListRow", &kRowKey) ?: SGRFindByIdentifier(cell, @"Track.Row", &kTrackRowKey);
}

@interface SGRPlaylistTextFit : NSObject
@property(nonatomic, weak) UILabel *label;
@property(nonatomic) CGRect original, fitted;
@end
@implementation SGRPlaylistTextFit
@end

static char kTitleFit, kSubtitleFit;

static void restoreFit(UIView *cell, const void *key) {
    SGRPlaylistTextFit *fit = objc_getAssociatedObject(cell, key);
    if (!fit) return;
    if (CGRectEqualToRect(fit.label.frame, fit.fitted)) fit.label.frame = fit.original;
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UILabel *fitLabel(UIView *row, UIView *line) {
    UILabel *label = (id)SGFirstView(line, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return NO;
        for (UIView *p = v; p && p != row; p = p.superview)
            if ([p.accessibilityIdentifier isEqual:@"Components.UI.ExplicitIcon"] ||
                [p.accessibilityIdentifier isEqual:@"Components.UI.19andOverIcon"]) return NO;
        return YES;
    });
    return label && CGAffineTransformIsIdentity(label.transform) ? label : nil;
}

static void fitLine(UIView *cell, const void *key, UIView *row, UILabel *label, CGFloat leading, CGFloat end,
                    BOOL rtl, UIView *const __strong *marks, NSUInteger count) {
    if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail)
        label.lineBreakMode = NSLineBreakByTruncatingTail;
    if (key == &kSubtitleFit && ![label.textColor isEqual:SGRSecondary()]) label.textColor = SGRSecondary();
    CGRect box = [label convertRect:label.bounds toView:row];
    CGFloat width = row.bounds.size.width;
    CGFloat start = rtl ? width - CGRectGetMaxX(box) : CGRectGetMinX(box);
    CGFloat stop = start + box.size.width;
    for (NSUInteger i = 0; i < count; i++) {
        UIView *mark = marks[i];
        if (!mark || !SGRVisibleThroughRow(mark, row)) continue;
        CGRect badge = [mark convertRect:mark.bounds toView:row];
        if (CGRectGetMaxY(badge) <= CGRectGetMinY(box) || CGRectGetMinY(badge) >= CGRectGetMaxY(box)) continue;
        CGFloat edge = rtl ? width - CGRectGetMaxX(badge) : CGRectGetMinX(badge);
        if (edge < (start + stop) / 2) leading = MAX(leading, edge + badge.size.width + SGRGrid / 2);
        else end = MIN(end, edge - SGRGrid / 2);
    }
    CGFloat from = MAX(start, leading), to = MIN(stop, end);
    if ((from == start && to == stop) || to <= from) return;
    box.origin.x = rtl ? width - to : from;
    box.size.width = to - from;
    SGRPlaylistTextFit *fit = [SGRPlaylistTextFit new];
    fit.label = label;
    fit.original = label.frame;
    label.frame = [row convertRect:box toView:label.superview];
    fit.fitted = label.frame;
    objc_setAssociatedObject(cell, key, fit, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

static void restoreChartOffsets(UICollectionViewCell *cell) {
    NSMapTable<UIView *, NSValue *> *offsets = objc_getAssociatedObject(cell, &kChartOffsetsKey);
    if (offsets) {
        for (UIView *view in offsets) view.transform = [offsets objectForKey:view].CGAffineTransformValue;
        objc_setAssociatedObject(cell, &kChartOffsetsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSArray<SGRChartClipState *> *clipStates = objc_getAssociatedObject(cell, &kChartClipStatesKey);
    for (SGRChartClipState *state in clipStates) state.view.clipsToBounds = state.clipped;
    objc_setAssociatedObject(cell, &kChartClipStatesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void shiftChartView(UIView *view, CGFloat shift, NSMapTable<UIView *, NSValue *> *offsets) {
    CGAffineTransform original = view.transform;
    [offsets setObject:[NSValue valueWithCGAffineTransform:original] forKey:view];
    original.tx += shift;
    view.transform = original;
}

static BOOL isChartCountLabel(UILabel *label) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"[0-9][0-9,.]*\\s*(?:천만|억|만|천|million|billion|thousand|[kmb])"
                                                            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    NSString *text = label.text ?: @"";
    return [pattern firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
}

static void tightenChartLikeCount(UICollectionViewCell *cell, UIView *row, NSMapTable<UIView *, NSValue *> *offsets) {
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton", NULL);
    if (!menu || menu.hidden || menu.alpha <= 0.01 || CGRectIsEmpty(menu.bounds)) return;
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect menuFrame = [row convertRect:menu.bounds fromView:menu];
    __block UILabel *count = nil;
    __block CGFloat nearest = CGFLOAT_MAX;
    SGForEachView(row, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class] || !isChartCountLabel((UILabel *)view) ||
            view.hidden || view.alpha <= 0.01 || CGRectIsEmpty(view.bounds)) return;
        CGRect frame = [row convertRect:view.bounds fromView:view];
        CGFloat distance = rtl ? CGRectGetMinX(frame) - CGRectGetMaxX(menuFrame)
                               : CGRectGetMinX(menuFrame) - CGRectGetMaxX(frame);
        if (distance < -2 || distance >= nearest) return;
        nearest = distance;
        count = (UILabel *)view;
    });
    if (!count) return;

    UIView *like = SGFindRemembered(row, &kChartLikeKey, ^BOOL(UIView *view) {
        return !view.hidden && view.alpha > 0.01 && !CGRectIsEmpty(view.bounds) &&
            ([view.accessibilityIdentifier hasPrefix:@"Components.UI.AddToButton"] ||
             SGClassNamed(view.class, @"AddToButton"));
    });
    if (!like || like == menu) return;
    CGRect countFrame = [row convertRect:count.bounds fromView:count];
    CGRect likeFrame = [row convertRect:like.bounds fromView:like];
    CGFloat shift = rtl ? MAX(0, CGRectGetMaxX(countFrame) + kChartLikeCountGap - CGRectGetMinX(likeFrame))
                        : MIN(0, CGRectGetMinX(countFrame) - kChartLikeCountGap - CGRectGetMaxX(likeFrame));
    if (shift > -0.5 && shift < 0.5) return;

    CGPoint before = like.center;
    CGPoint inRow = [row convertPoint:before fromView:like.superview];
    inRow.x += shift;
    CGPoint after = [like.superview convertPoint:inRow fromView:row];
    CGAffineTransform original = like.transform;
    [offsets setObject:[NSValue valueWithCGAffineTransform:original] forKey:like];
    original.tx += after.x - before.x;
    like.transform = original;

    NSMutableArray<SGRChartClipState *> *clipStates = [NSMutableArray array];
    CGRect moved = [row convertRect:like.bounds fromView:like];
    for (UIView *parent = like.superview; parent && parent != row; parent = parent.superview) {
        if (!parent.clipsToBounds || CGRectContainsRect(parent.bounds, [parent convertRect:moved fromView:row])) continue;
        SGRChartClipState *state = [SGRChartClipState new];
        state.view = parent;
        state.clipped = YES;
        [clipStates addObject:state];
        parent.clipsToBounds = NO;
    }
    if (clipStates.count) objc_setAssociatedObject(cell, &kChartClipStatesKey, clipStates, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIView *chartRankIn(UICollectionViewCell *cell) {
    return SGFindRemembered(cell, &kChartRankKey, ^BOOL(UIView *view) {
        return SGClassNamed(view.class, @"RankIndicatorView");
    });
}

static void tightenChartRow(UICollectionViewCell *cell) {
    if (!chartRankIn(cell)) return;
    [cell.contentView layoutIfNeeded];
    UIView *rank = chartRankIn(cell);
    UIView *row = rowIn(cell);
    if (!row || !rank || rank.hidden || rank.alpha <= 0.01 || CGRectIsEmpty(rank.bounds)) return;
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey) ?: artHolderIn(row);
    UIView *title = SGRFindByIdentifier(row, @"Track.Row.Content.Title", NULL)
        ?: SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", NULL);
    UIView *subtitle = SGRFindByIdentifier(row, @"Track.Row.Content.Subtitle", &kSubtitleKey)
        ?: SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle", NULL);
    if (!art || !title) return;
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat towardLeading = rtl ? 1 : -1;
    CGFloat contentShift = towardLeading * (kChartRankInsetReduction + kChartArtworkGapReduction);
    NSMapTable<UIView *, NSValue *> *offsets = [NSMapTable weakToStrongObjectsMapTable];
    shiftChartView(rank, towardLeading * kChartRankInsetReduction, offsets);
    shiftChartView(art, contentShift, offsets);
    shiftChartView(title, contentShift, offsets);
    if (subtitle) shiftChartView(subtitle, contentShift, offsets);
    tightenChartLikeCount(cell, row, offsets);
    objc_setAssociatedObject(cell, &kChartOffsetsKey, offsets, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// YES when the cell holds a track row.
static BOOL applyRow(UIView *cell) {
    restoreFit(cell, &kTitleFit);
    restoreFit(cell, &kSubtitleFit);
    clearSurface(cell);
    UIView *row = rowIn(cell);
    // The Music app's highlight under the finger (SGRPress.h), on the rows only: not the pills or a heading.
    SGRPressRow(cell, row != nil);
    if (!row) return NO;
    clearSurface(row);

    // From the leading edge: right to left the artwork is on the right and the text ends at its left edge.
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat leading = SGRSideMargin + 48 + kHairlineGap;
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey) ?: artHolderIn(row);
    if (art) {
        if (art.layer.cornerRadius != SGRRadiusThumb) {
            art.layer.cornerRadius = SGRRadiusThumb;
            art.layer.cornerCurve = kCACornerCurveContinuous;
            art.clipsToBounds = YES;
        }
        CGRect frame = [row convertRect:art.bounds fromView:art];
        if (frame.size.width > 0) leading = (rtl ? row.bounds.size.width - CGRectGetMinX(frame) : CGRectGetMaxX(frame)) + kHairlineGap;
    }

    UIView *subtitle = SGRFindByIdentifier(row, @"Track.Row.Content.Subtitle", &kSubtitleKey);
    UIView *title = SGRFindByIdentifier(row, @"Track.Row.Content.Title", &kTitleKey);
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", NULL);
    CGFloat end = row.bounds.size.width - SGRSideMargin;
    if (menu && SGRVisibleThroughRow(menu, row)) {
        CGRect frame = [menu convertRect:menu.bounds toView:row];
        end = (rtl ? row.bounds.size.width - CGRectGetMaxX(frame) : CGRectGetMinX(frame)) - SGRGrid;
    }
    if (!art) leading = SGRSideMargin;
    UILabel *main = fitLabel(row, title), *detail = fitLabel(row, subtitle);
    if (main || detail) {
        UIView *marks[] = {
            SGRFindByIdentifier(row, @"Components.UI.ExplicitIcon", NULL),
            SGRFindByIdentifier(row, @"Components.UI.19andOverIcon", NULL),
            SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", NULL),
        };
        NSUInteger count = sizeof(marks) / sizeof(*marks);
        if (main) fitLine(cell, &kTitleFit, row, main, leading, end, rtl, marks, count);
        if (detail) fitLine(cell, &kSubtitleFit, row, detail, leading, end, rtl, marks, count);
    }

    applyHairline(row, leading, rtl);
    return YES;
}

static void updateBars(UIView *cell, UIView *row) {
    static char labelKey, barsKey;
    UIView *title = SGRFindByIdentifier(row, @"Track.Row.Content.Title", &kTitleKey);
    if (!title) row = nil;
    if ([SGRExtraCovers() watch:cell]) {
        UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey) ?: artHolderIn(row);
        [SGRExtraCovers() trackRow:cell artwork:art track:nil valid:nil];
    }
    if (!row) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    SGRWatchBarsRow(cell, SGRBarsPlaylist);
    UIView *wrapper = SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", NULL);
    UIView *bars = nil;
    if (SGRPlayingBarsEnabled()) {
        UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey) ?: artHolderIn(row);
        SGRObserveIndicator(cell, wrapper, row, nil, nil, nil);
        SGRArtworkBars(cell, row, art, wrapper);
        if (SGRHasMountedBars(cell)) bars = SGFindRemembered(row, &barsKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:SGRPlayingBarsView.class];
        });
    } else SGRWithdrawBars(cell);
    UILabel *label = (id)SGFindRemembered(title, &labelKey, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
    SGRFieldStyleTrack(cell, label, wrapper, bars, row, SGRPlaylistResolvedColor(cell));
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    restoreChartOffsets((UICollectionViewCell *)self);
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    tightenChartRow(cell);
    if (!SGRPlaylistHeaderOf(cell)) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    UIView *track = [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"] ?
        SGRFindByIdentifier(cell, @"Encore.ListRow", &kRowKey) : nil;
    updateBars(cell, track);
    SGRClearCellPaint(cell);
    // A track row is not the curation row, so only the other cells are searched for its toolbar.
    if (!applyRow(cell)) SGRPlaylistTakeCuration(cell);
}

- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    if (!sg_hideCuration || !SGRFindByIdentifier((UIView *)self, SGRPlaylistCurationIdentifier, &kToolbarKey)) return result;
    result.size = CGSizeMake(result.size.width, 0);
    ((UIView *)self).clipsToBounds = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign playlist: curation pills asked for a height, answered 0"); });
    return result;
}

- (void)didMoveToWindow {
    %orig;
    SGRBarsRowMoved((UIView *)self);
}
- (void)prepareForReuse {
    restoreFit((UIView *)self, &kTitleFit);
    restoreFit((UIView *)self, &kSubtitleFit);
    SGRFieldForgetTrack((UIView *)self);
    [SGRExtraCovers() forget:(UIView *)self];
    SGRForgetBarsRow((UIView *)self, SGRBarsPlaylist);
    restoreChartOffsets((UICollectionViewCell *)self);
    %orig;
}
%end

%hook _TtC28EncoreConsumerMobile_BaseKit17RankIndicatorView
- (void)didMoveToWindow {
    %orig;
    UIView *rank = (UIView *)self;
    if (!rank.window) return;
    for (UIView *view = rank.superview; view; view = view.superview) {
        if (![view isKindOfClass:%c(_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell)]) continue;
        [view setNeedsLayout];
        break;
    }
}
%end

#pragma mark - Spotify's chip row

#import "Redesigned/Kit/SGRRestyle.h"
#import "Core/SGPrefs.h"
#import "Shared/LikedSongs/LikedSearch.h"

static char kFindPull;
static const CGFloat kFindStartTolerance = 8, kFindPullDistance = 80;

@interface SGRFindPull : NSObject
@property(nonatomic, weak) UIScrollView *list;
@property(nonatomic, weak) UIView *field;
@property(nonatomic) CGFloat start, maximumPull;
@property(nonatomic) BOOL armed;
@end

static BOOL findAvailable(UIScrollView *list) {
    UIWindow *window = list.window;
    return window && SGEnabled(SGKeyLikedPullSearch) && !SGFirstView(window, ^BOOL(UIView *view) {
        if ([view.accessibilityIdentifier isEqual:@"PL.SearchViewController.SearchBar"]) return YES;
        return [view conformsToProtocol:@protocol(UITextInput)] &&
            (view.isFirstResponder || [(id<UITextInput>)view markedTextRange] != nil);
    });
}

@implementation SGRFindPull
- (void)pan:(UIPanGestureRecognizer *)pan {
    // FTP moves the list's recognizer onto a plain ancestor so header drags scroll too.
    UIScrollView *list = _list;
    if (pan.state == UIGestureRecognizerStateBegan) {
        CGFloat rest = SGRPlaylistRestingOffset(list);
        _start = list.contentOffset.y;
        _armed = _field && isfinite(rest) && _start <= rest + kFindStartTolerance &&
            _start >= -list.adjustedContentInset.top - kFindStartTolerance && findAvailable(list);
        _start = MIN(_start, rest);
        _maximumPull = 0;
        return;
    }
    if (!_armed) return;
    _maximumPull = MAX(_maximumPull, _start - list.contentOffset.y);
    if (pan.state == UIGestureRecognizerStateChanged) return;
    _armed = NO;
    if (pan.state != UIGestureRecognizerStateEnded || _maximumPull < kFindPullDistance) return;
    UIView *field = _field;
    UIWindow *window = list.window;
    if (!window || field.window != window || !findAvailable(list)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *owner = (id)SGRPlaylistPageOf(list).nextResponder;
        if (self.field != field || list.window != window || field.window != window ||
            ![owner isKindOfClass:UIViewController.class] || owner.presentedViewController ||
            owner.transitionCoordinator || !findAvailable(list)) return;
        // Encore can decline toolbar editing while handing focus to FTPSearchViewController.
        if ([field isKindOfClass:UITextField.class]) {
            if (((UITextField *)field).enabled) [field becomeFirstResponder];
        } else SGRActivate(field);
    });
}
@end

void SGRPlaylistBindFind(UIScrollView *list, UIView *field) {
    if (![list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) return;
    SGRFindPull *pull = objc_getAssociatedObject(list, &kFindPull);
    if (!pull && field) {
        pull = [SGRFindPull new];
        pull.list = list;
        objc_setAssociatedObject(list, &kFindPull, pull, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list.panGestureRecognizer addTarget:pull action:@selector(pan:)];
    }
    if (pull.field != field) {
        pull.armed = NO;
        pull.field = field;
    }
}

@protocol SGRPlaylistHeaderContent <NSObject>
@property(nonatomic, readonly) CGPoint snapOffset;
@end

@protocol SGRPlaylistHeaderMetrics <NSObject>
@property(nonatomic, readonly) id<SGRPlaylistHeaderContent> contentViewController;
@property(nonatomic, readonly) CGFloat minimumHeight;
@end

static id<SGRPlaylistHeaderMetrics> scrollHeader(UIScrollView *list) {
    static char headerKey;
    UIView *header = SGFindRemembered(list.superview, &headerKey, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"PL.Header"];
    });
    return (id)header.nextResponder;
}

%group PlaylistFindSnap
%hook SGRPlaylistScrollController
- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity targetContentOffset:(CGPoint *)target {
    CGFloat proposed = target ? target->y : NAN;
    %orig;
    if (!target || target->y == proposed || ![scroll.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) return;
    // FTP rounds a release inside Find to either end of the accessory. Keep UIKit's
    // projected stop there, leaving overscroll and other delegate adjustments alone.
    id<SGRPlaylistHeaderMetrics> header = scrollHeader(scroll);
    if (![header respondsToSelector:@selector(contentViewController)]) return;
    id<SGRPlaylistHeaderContent> content = header.contentViewController;
    if (![content respondsToSelector:@selector(snapOffset)]) return;
    CGFloat top = -scroll.contentInset.top, rest = content.snapOffset.y;
    if (proposed > top && proposed < rest && (target->y == top || target->y == rest)) target->y = proposed;
}
%end
%end

// Spotify 9.2.0 gives the playlists it makes itself (the mixes, the charts) a row of chips over the first track --
// Video, Duplicate, Sort, Select (ListUXPlatformConsumers_DefaultToolbarImpl's DefaultToolbarElement: a view of the
// page's beside the list, placed by its frame, not a cell of the list) -- and holds it under the navigation bar once
// the list has scrolled past it. The redesign has no bar there, so the held row stood over the rows going by under
// it, across their names, with nothing behind it. It goes with the list instead: held, it fades over the first
// kChipFade of scroll past where it was held and takes no touch, and comes back as the list brings its place back.
// Duplicate and Select are nowhere else, so the row itself stays whatever Hide the curation pills says.
static const CGFloat kChipFade = 24;
// FTP places the free toolbar 8pt below content zero, the pinned one 4pt below
// the collapsed header. Its sibling frame may still belong to the previous offset.
static const CGFloat kChipPinInset = 8 - 4;
static char kChipRowKey, kChipFadedKey;

@interface SGRWeakChipRow : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation SGRWeakChipRow
@end

static void followChipRow(UIScrollView *list) {
    UIView *superview = list.superview;
    if (!superview) return;
    SGRWeakChipRow *cached = objc_getAssociatedObject(list, &kChipRowKey);
    UIView *row = cached.view;
    if (!row || row.superview != superview) {
        row = nil;
        for (UIView *sibling in superview.subviews) {
            if (SGClassNamed(sibling.class, @"DefaultToolbarElement")) { row = sibling; break; }
        }
        if (row) {
            if (!cached) {
                cached = [SGRWeakChipRow new];
                objc_setAssociatedObject(list, &kChipRowKey, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            cached.view = row;
        } else if (cached) {
            objc_setAssociatedObject(list, &kChipRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!row) return;
    id<SGRPlaylistHeaderMetrics> header = scrollHeader(list);
    if (![header respondsToSelector:@selector(minimumHeight)]) return;
    CGFloat past = list.contentOffset.y + header.minimumHeight - kChipPinInset;
    CGFloat alpha = past <= 0 ? 1 : MAX(0, 1 - past / kChipFade);
    // Spotify's own alpha is left alone until the row has been faded here.
    BOOL faded = objc_getAssociatedObject(row, &kChipFadedKey) != nil;
    if (alpha >= 1 && !faded) return;
    if (row.alpha != alpha) row.alpha = alpha;
    row.userInteractionEnabled = alpha >= 1;
    row.accessibilityElementsHidden = alpha <= 0;
    if (faded != (alpha < 1)) objc_setAssociatedObject(row, &kChipFadedKey, alpha < 1 ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Both playlist list classes report dragging, deceleration and programmatic
// scrolling here, regardless of which content-offset setter UIKit uses.
%group PlaylistChips
%hook SGRPlaylistCollectionDelegate
- (void)scrollViewDidScroll:(UIScrollView *)list {
    %orig;
    if ([list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) followChipRow(list);
}
%end
%end

static void installChipRow(void) {
    Class controller = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController");
    if ([controller instancesRespondToSelector:@selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:)]) {
        %init(PlaylistFindSnap, SGRPlaylistScrollController = controller);
    }
    Class delegate = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPCollectionViewDelegate");
    if ([delegate instancesRespondToSelector:@selector(scrollViewDidScroll:)]) {
        %init(PlaylistChips, SGRPlaylistCollectionDelegate = delegate);
    }
}

// The rows of the songs liked by one artist are another cell (a UITableView's, Track.Row painted the base surface)
// with the same row kit in it, so they get the playlist's row: no paint, rounded artwork, the hairline.
%hook SPTEncoreSwipeableTableViewCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (!sgr_playlistRoot || !SGIsInside(cell, sgr_playlistRoot)) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    updateBars(cell, SGRFindByIdentifier(cell, @"Track.Row", &kTrackRowKey));
    SGRClearCellPaint(cell);
    applyRow(cell);
}
- (void)didMoveToWindow {
    %orig;
    SGRBarsRowMoved((UIView *)self);
}
- (void)prepareForReuse {
    restoreFit((UIView *)self, &kTitleFit);
    restoreFit((UIView *)self, &kSubtitleFit);
    SGRFieldForgetTrack((UIView *)self);
    [SGRExtraCovers() forget:(UIView *)self];
    SGRForgetBarsRow((UIView *)self, SGRBarsPlaylist);
    %orig;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_hideCuration = SGEnabled(SGRKeyPlaylistHideCuration);
    installChipRow();
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell", @"SPTEncoreSwipeableTableViewCell"]);
}
