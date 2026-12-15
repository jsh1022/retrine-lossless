#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static char kReachKey;
static NSString *const SGRKeyPlayerVolume = @"harness.volume";
// The Volume switch, on unless HARNESS_VOLUME=0; production reads it once per launch.
static BOOL SGEnabled(NSString *key) {
    const char *volume = getenv("HARNESS_VOLUME");
    return ![key isEqual:SGRKeyPlayerVolume] || !(volume && strcmp(volume, "0") == 0);
}
// The cover's lift (PlayerArtwork.x) over a column with Spotify's lyric preview shown or not.
static NSHashTable<UIView *> *sg_tilts;
static BOOL sg_previewShown;
static NSArray<CALayer *> *SGRPlayerPreviewLayers(UIView *column, BOOL *showing) {
    *showing = sg_previewShown;
    return @[];
}
static NSUInteger coverPlacements;
static void SGRPlayerPaintCover(UIView *stack) { coverPlacements++; }
static BOOL SGRPlayerTwoColumns(void) { return NO; }
#define SGLog(...) ((void)0)
void SGRPlayerLowerRow(UIView *row);

// Only drawing is absent: production creates and places this row against the actual button geometry.
@interface SGRVolumeRow : UIView
@end
@implementation SGRVolumeRow
@end
static NSUInteger identifierVisits;
static UIView *SGRFindByIdentifier(UIView *view, NSString *identifier, const void *key) {
    identifierVisits++;
    if ([view.accessibilityIdentifier isEqual:identifier]) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, key);
        if (found) return found;
    }
    return nil;
}
static BOOL SGRPlayerLyricsFadeView(UIView *view, BOOL fits) {
    if (!fits) view.alpha = 0;
    return !fits;
}

// The layout needs window geometry, not an application or a visible desktop window.
@interface HarnessFooter : UIView
@property BOOL layoutRunning;
@end
@implementation HarnessFooter
- (UIWindow *)window { return self.layoutRunning ? (UIWindow *)self : nil; }
@end
@interface PlaybackControlsElementsUnit : UIViewController
@end
@implementation PlaybackControlsElementsUnit
@end
@interface DJMHeadUnitViewController : UIViewController
@end
@implementation DJMHeadUnitViewController
@end
@interface DJMFooterUnitViewController : UIViewController
@end
@implementation DJMFooterUnitViewController
@end
@interface _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl : UIView
@end
@implementation _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl
@end
@interface _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation : UIView
@end
@implementation _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation
@end
@interface SPTVideoSurfaceImpl : UIView
@property (nonatomic, getter=isAttached) BOOL attached;
@end
@implementation SPTVideoSurfaceImpl
@end

static BOOL sg_volumeResigned;
static BOOL volumeAppIsActive(void) { return !sg_volumeResigned; }

#include "volume-margins-production.inc"
#include "volume-placement-production.inc"
#include "volume-cover-production.inc"
@interface UIView (HarnessLayoutWindow)
- (UIWindow *)layoutWindow;
@end
@implementation UIView (HarnessLayoutWindow)
- (UIWindow *)layoutWindow { return self.window; }
@end

static NSMutableArray<dispatch_block_t> *layoutQueue;
static void scheduleLayout(dispatch_queue_t queue, dispatch_block_t block) {
    if (layoutQueue) [layoutQueue addObject:block];
    else dispatch_async(queue, block);
}
#define dispatch_async scheduleLayout
#define window layoutWindow
#include "volume-layout-production.inc"
#undef window
#undef dispatch_async

#pragma mark - the cover over the rhythm (issue #71)

// A 390x844 iPhone's screen (47 pt safe area on top, 34 under), never in a hierarchy: the cover's cell and the footer
// row take it for their window while the production code reads them.
static UITraitCollection *phoneTraits(void) {
    return [UITraitCollection traitCollectionWithTraits:^(id<UIMutableTraits> traits) {
        traits.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
        traits.displayScale = 3;
    }];
}
@interface HarnessWindow : UIView
@end
@implementation HarnessWindow
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47, 0, 34, 0); }
- (UITraitCollection *)traitCollection { return phoneTraits(); }
@end
static UIView *sg_screen;
static BOOL sg_onScreen;
@interface HarnessScreen : UIView
@end
@implementation HarnessScreen
- (UIWindow *)window { return sg_onScreen ? (UIWindow *)sg_screen : [super window]; }
- (UITraitCollection *)traitCollection { return sg_onScreen ? phoneTraits() : [super traitCollection]; }
@end
@interface HarnessPlayer : UIView
@end
@implementation HarnessPlayer
- (UIWindow *)layoutWindow { return sg_onScreen ? (UIWindow *)sg_screen : nil; }
@end
@interface DJMFooterUnitView : HarnessPlayer
@end
@implementation DJMFooterUnitView
@end

typedef struct { CGFloat cover, title, underRow, withPreview; } CoverPlace;

static UIView *arrangedRow(UIStackView *stack, UIView *row, CGFloat height) {
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintEqualToConstant:height].active = YES;
    [stack addArrangedSubview:row];
    return row;
}

// Spotify's bottom stack pinned 61 pt over the screen's bottom, laid out as the footer and the run loop's settling pass
// lay it out, and the cover where it is drawn over Spotify's tilt view (its top 140 pt down, under the Music app's).
typedef void (^ColdLayout)(UIView *player, UIStackView *stack, UIView *artist, UIView *slider, UIView *play, UIView *footer);
static CoverPlace measureCover(ColdLayout cold) {
    CGSize size = CGSizeMake(390, 844);
    sg_screen = [[HarnessWindow alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIView *player = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIView *cell = [[HarnessScreen alloc] initWithFrame:player.bounds];
    [player addSubview:cell];
    UIView *tilt = [[UIView alloc] initWithFrame:CGRectMake(24, 140, 342, 342)];
    [cell addSubview:tilt];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [player addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:player.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:player.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:player.bottomAnchor constant:-61],
    ]];
    UIView *info = arrangedRow(stack, [UIView new], 64);
    UIView *artist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    [info addSubview:artist];
    UIView *duration = arrangedRow(stack, [UIView new], 40);
    UIView *slider = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
    slider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
    [duration addSubview:slider];
    PlaybackControlsElementsUnit *controls = [PlaybackControlsElementsUnit new];
    arrangedRow(stack, controls.view, 88);
    UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    [controls.view addSubview:play];
    UIView *footer = arrangedRow(stack, cold ? [HarnessPlayer new] : [HarnessScreen new], 44);
    if (cold) {
        [player layoutIfNeeded];
        sg_onScreen = YES;
        @try { cold(player, stack, artist, slider, play, footer); }
        @finally { sg_onScreen = NO; }
        return (CoverPlace){0};
    }
    for (int pass = 0; pass < 3; pass++) {
        [player layoutIfNeeded];
        sg_onScreen = YES;
        SGRPlayerLowerRow(footer);
        sg_onScreen = NO;
    }
    [player layoutIfNeeded];
    CoverPlace place;
    place.title = CGRectGetMinY([stack convertRect:info.frame toView:player]);
    sg_onScreen = YES;
    place.cover = CGRectGetMinY(tilt.frame) - coverLift(tilt, cell);
    sg_previewShown = YES;
    place.withPreview = CGRectGetMinY(tilt.frame) - coverLift(tilt, cell);
    sg_previewShown = NO;
    // The AI DJ's header row, taking touches 50 to 98 pt down in the same player (SGRPlayerCoverUnderRow's record).
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 50, size.width, 48)], *follower = [UIView new];
    [player addSubview:row];
    [player insertSubview:follower atIndex:0];
    if (!sg_liveRows) sg_liveRows = [NSHashTable weakObjectsHashTable];
    [sg_liveRows addObject:row];
    objc_setAssociatedObject(row, &kFollowerKey, follower, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    place.underRow = CGRectGetMinY(tilt.frame) - coverLift(tilt, cell);
    [sg_liveRows removeObject:row];
    sg_onScreen = NO;
    return place;
}

// With Volume on, the Music app's cover top (33 pt under the safe area) and under the DJ's row; with it off, the room
// the volume row leaves above the title splits evenly over and under the cover, except beside Spotify's lyric preview.
static int checkCover(int argc, char **argv) {
    CoverPlace now = measureCover(nil);
    const CGFloat side = 342;
    if (argc < 5) {
        if (now.cover != 47 + 33 || now.withPreview != now.cover || now.underRow != 98) {
            NSLog(@"FAIL Volume on: cover top %.1f (want 80), beside the preview %.1f, under the DJ row %.1f (want 98)",
                  now.cover, now.withPreview, now.underRow);
            return 1;
        }
        NSLog(@"PASS Volume on: cover top 80, gap to the title %.1f, under the DJ row 98", now.title - now.cover - side);
        printf("%g %g %g\n", now.cover, now.title, now.underRow);
        return 0;
    }
    CoverPlace on = { atof(argv[2]), atof(argv[3]), atof(argv[4]), 0 };
    CGFloat titleMove = now.title - on.title, coverMove = now.cover - on.cover;
    CGFloat gapMove = (now.title - now.cover - side) - (on.title - on.cover - side);
    CGFloat rowMove = now.underRow - on.underRow;
    BOOL ok = titleMove >= 40 && coverMove > 0 && fabs(coverMove - gapMove) <= 1 && rowMove == coverMove
        && now.withPreview == on.cover;
    NSLog(@"%@ Volume off: title %.1f lower, cover %.1f lower, gap under it %.1f wider; under the DJ row %.1f lower; "
          @"beside the preview the cover at %.1f (Volume on %.1f)", ok ? @"PASS" : @"FAIL", titleMove, coverMove, gapMove,
          rowMove, now.withPreview, on.cover);
    return ok ? 0 : 1;
}

static BOOL checkPhone(CGSize size, CGFloat stackTop, BOOL expectsVolume) {
        UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(0, stackTop, size.width, 240)];
        [host addSubview:stack];
        UIView *duration = [[UIView alloc] initWithFrame:CGRectMake(0, 67, size.width, 41)];
        UIControl *time = [[UIControl alloc] initWithFrame:CGRectMake(24, 26, size.width - 48, 15)];
        [duration addSubview:time];
        [stack addSubview:duration];
        PlaybackControlsElementsUnit *controls = [PlaybackControlsElementsUnit new];
        controls.view.frame = CGRectMake(0, 108, size.width, 88);
        UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 16, 64, 64)];
        play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
        [controls.view addSubview:play];
        [stack addSubview:controls.view];
        HarnessFooter *footer = [[HarnessFooter alloc] initWithFrame:CGRectMake(0, 196, size.width, 44)];
        [stack addSubview:footer];
        footer.layoutRunning = YES;
        SGRPlayerLowerRow(footer);
        footer.layoutRunning = NO;
        UIView *hit = [stack hitTest:CGPointMake(size.width / 2, 104) withEvent:nil];
        if (hit != time) {
            NSLog(@"FAIL volume layout covers time row: hit %@ instead of its control", NSStringFromClass(hit.class));
            return NO;
        }
        UIView *volume = nil;
        for (UIView *view in stack.subviews) if ([view isKindOfClass:SGRVolumeRow.class]) volume = view;
        if (!volume || (volume.alpha > 0.01) != expectsVolume) {
            NSLog(@"FAIL %@ volume should be %@", NSStringFromCGSize(size), expectsVolume ? @"shown" : @"omitted");
            return NO;
        }
        if (volume.alpha > 0.01 && (CGRectIntersectsRect(volume.frame, duration.frame) ||
            CGRectIntersectsRect(volume.frame, controls.view.frame) || CGRectIntersectsRect(volume.frame, footer.frame))) {
            NSLog(@"FAIL %@ volume overlaps another row", NSStringFromCGSize(size));
            return NO;
        }
        CGPoint playPoint = [play convertPoint:CGPointMake(32, 32) toView:stack];
        if ([stack hitTest:playPoint withEvent:nil] != play) {
            NSLog(@"FAIL %@ volume blocks playback controls", NSStringFromCGSize(size));
            return NO;
        }
        NSLog(@"PASS %@ real placement: volume %@, time and controls touchable", NSStringFromCGSize(size),
              expectsVolume ? @"shown without overlap" : @"omitted");
        if (expectsVolume) {
            // Spotify grows a bottom-pinned stack upwards to allocate a
            // floating unit. Footer and play keep their size and screen Y;
            // volume is *not* an arranged view.
            CGFloat before = CGRectGetMidY([host convertRect:volume.bounds fromView:volume]);
            [host layoutIfNeeded];
            stack.frame = CGRectMake(0, stackTop-32, size.width, 272);
            for (UIView *view in @[duration, controls.view, footer])
                view.center = CGPointMake(view.center.x, view.center.y+32);
            [host layoutIfNeeded];
            CGFloat after = CGRectGetMidY([host convertRect:volume.bounds fromView:volume]);
            if (fabs(after-before) > .01) {
                NSLog(@"FAIL stack grew above the controls: volume moved %.0f pt", after-before);
                return NO;
            }
        }
        return YES;
}

// A reused row already has its last frame when Spotify installs fresh side
// pins. Layout of the new 12 pt pins follows the unit's first measurement.
static BOOL checkReusedTitle(void) {
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(20, 0, 362, 64)];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:row];
    NSLayoutConstraint *leading = [row.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:12];
    [NSLayoutConstraint activateConstraints:@[
        leading,
        [row.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-12],
        [row.topAnchor constraintEqualToAnchor:host.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
    ]];
    SGRPlayerHoldMargin(row, 12);
    [host layoutIfNeeded];
    SGRPlayerHoldMargin(row, 12);
    [host layoutIfNeeded];
    BOOL ok = CGRectGetMinX(row.frame) + 12 == 32 && CGRectGetMaxX(row.frame) == 382;
    NSLog(@"%@ reused title starts at %.0f", ok ? @"PASS" : @"FAIL", CGRectGetMinX(row.frame)+12);
    if (!ok) return NO;
    // Issue #35: once inset, the row lays its title out 8 pt in for 12. That is the inset row's own layout, not
    // Spotify's offset, so the row stays where the first reading put it.
    SGRPlayerHoldMargin(row, 8);
    [host setNeedsLayout];
    [host layoutIfNeeded];
    ok = CGRectGetMinX(row.frame) == 20 && CGRectGetMaxX(row.frame) == 382;
    NSLog(@"%@ inset title row holds at %.0f", ok ? @"PASS" : @"FAIL", CGRectGetMinX(row.frame));
    if (!ok) return NO;
    // A row first read while it still held a video podcast's thumbnail (the title 60 pt in) is not inset, and is
    // read again without it: only a reading that inset the row is kept.
    UIView *late = [UIView new];
    late.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:late];
    [NSLayoutConstraint activateConstraints:@[
        [late.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:12],
        [late.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-12],
        [late.topAnchor constraintEqualToAnchor:host.topAnchor],
        [late.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
    ]];
    [host layoutIfNeeded];
    SGRPlayerHoldMargin(late, 60);
    [host layoutIfNeeded];
    BOOL native = CGRectGetMinX(late.frame) == 12;
    SGRPlayerHoldMargin(late, 12);
    [host setNeedsLayout];
    [host layoutIfNeeded];
    ok = native && CGRectGetMinX(late.frame) == 20 && CGRectGetMaxX(late.frame) == 382;
    NSLog(@"%@ row read with a thumbnail, then without, starts at %.0f", ok ? @"PASS" : @"FAIL", CGRectGetMinX(late.frame));
    [late removeFromSuperview];
    if (!ok) return NO;
    // UIKit can normalize a direct leadingMargin constraint into one on
    // the unit's own guide. A sibling's margin is genuinely not that pin.
    UIView *rail = [[UIView alloc] initWithFrame:host.bounds];
    rail.layoutMargins = UIEdgeInsetsMake(0,12,0,12);
    [host addSubview:rail];
    leading.active = NO;
    [NSLayoutConstraint constraintWithItem:row attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual
                                   toItem:rail attribute:NSLayoutAttributeLeadingMargin multiplier:1 constant:0].active = YES;
    // Still at the adjusted x=20; the replacement pin's native x is 12.
    SGRPlayerHoldMargin(row, 12);
    [host layoutIfNeeded];
    ok = CGRectGetMinX(row.frame) + 12 == 32;
    NSLog(@"%@ title re-pinned to leadingMargin starts at %.0f", ok ? @"PASS" : @"FAIL", CGRectGetMinX(row.frame)+12);
    return ok;
}

static void nextLayoutTurn(void) {
    NSArray *turn = layoutQueue.copy;
    [layoutQueue removeAllObjects];
    for (dispatch_block_t block in turn) block();
}

static BOOL checkColdRhythm(NSString *scenario) {
    __block BOOL ok = NO;
    layoutQueue = [NSMutableArray new];
    measureCover(^(UIView *player, UIStackView *stack, UIView *artist, UIView *slider, UIView *play, UIView *footer) {
        UIView *late = [scenario isEqual:@"slider last"] ? slider : [scenario isEqual:@"play last"] ? play : artist;
        SGRRhythmLeaf role = late == artist ? SGRRhythmArtist : late == slider ? SGRRhythmSlider : SGRRhythmPlay;
        UIView *upper = late.superview;
        CGRect ready = late.frame;
        BOOL hidden = [scenario isEqual:@"hidden ancestor"];
        BOOL early = [scenario isEqual:@"report before footer"];
        BOOL retained = [scenario isEqual:@"removed retained artist"];
        UIView *container = nil;
        if (hidden) {
            container = [[UIView alloc] initWithFrame:upper.bounds];
            [upper addSubview:container];
            [container addSubview:late];
            container.hidden = YES;
        } else {
            if (!early && !retained) [late removeFromSuperview];
            late.frame = CGRectZero;
            if (early) SGRPlayerNoteRhythmLeaf(upper, role, late);
        }
        SGRPlayerLowerRow(footer);
        if (early) late.frame = ready;
        else nextLayoutTurn();
        if (retained) {
            [artist removeFromSuperview];
            SGRPlayerNoteRhythmLeaf(slider.superview, SGRRhythmSlider, slider);
            SGRPlayerNoteRhythmLeaf(play.superview, SGRRhythmPlay, play);
            if (layoutQueue.count) return;
            [upper addSubview:artist];
            SGRPlayerNoteRhythmLeaf(upper, role, artist);
            if (layoutQueue.count != 1) return;
            [artist removeFromSuperview];
            nextLayoutTurn();
            [upper addSubview:artist];
            SGRPlayerNoteRhythmLeaf(slider.superview, SGRRhythmSlider, slider);
            ok = !layoutQueue.count;
            return;
        }
        BOOL missing = [scenario isEqual:@"missing"];
        if (hidden || missing) {
            NSUInteger visits = identifierVisits, placements = coverPlacements;
            for (int turn = 0; turn < 3; turn++) {
                SGRPlayerNoteRhythmLeaf(slider.superview, SGRRhythmSlider, slider);
                SGRPlayerNoteRhythmLeaf(play.superview, SGRRhythmPlay, play);
                if (layoutQueue.count > (hidden ? 1 : 0)) return;
                nextLayoutTurn();
                if (layoutQueue.count || identifierVisits != visits || coverPlacements != placements) return;
            }
            if ([stack customSpacingAfterView:upper] != UIStackViewSpacingUseDefault) return;
            if (missing) { ok = YES; return; }
            container.hidden = NO;
        } else if (!early) [upper addSubview:late];
        if ([scenario isEqual:@"landscape"]) {
            player.bounds = CGRectMake(0, 0, 844, 390);
            SGRPlayerLowerRow(footer);
            player.bounds = CGRectMake(0, 0, 390, 844);
        }
        if ([scenario isEqual:@"insert artist before frame"]) {
            SGRPlayerNoteRhythmLeaf(upper, role, late);
            late.frame = ready;
        } else if (!early) {
            if (late == play) {
                NSUInteger placements = coverPlacements;
                SGRPlayerNoteRhythmLeaf(upper, role, play);
                if (layoutQueue.count != 1) return;
                nextLayoutTurn();
                if (layoutQueue.count || coverPlacements != placements) return;
            }
            late.frame = ready;
            SGRPlayerNoteRhythmLeaf(upper, role, late);
            SGRPlayerNoteRhythmLeaf(upper, role, late);
        }
        if ([scenario isEqual:@"landscape"]) {
            ok = !layoutQueue.count && [stack customSpacingAfterView:upper] == UIStackViewSpacingUseDefault;
            return;
        }
        if (layoutQueue.count > 1) return;
        if ([scenario isEqual:@"moved"] || [scenario isEqual:@"detached"]) {
            if (!layoutQueue.count) return;
            if ([scenario isEqual:@"moved"]) [player addSubview:footer];
            else sg_onScreen = NO;
            nextLayoutTurn();
            if (footer.superview != stack) [stack addArrangedSubview:footer];
            sg_onScreen = YES;
            SGRPlayerNoteRhythmLeaf(upper, role, late);
            ok = !layoutQueue.count && [stack customSpacingAfterView:upper] == UIStackViewSpacingUseDefault;
            return;
        }
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        CGFloat bar = CGRectGetMidY([slider convertRect:slider.bounds toView:player]);
        CGFloat button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        CGFloat row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        ok = !layoutQueue.count && bar - bottom == 37 && button - bar == 90 && row - button == 142;
        if (!ok) NSLog(@"observed rhythm gaps: %g %g %g", bar-bottom, button-bar, row-button);
    });
    layoutQueue = nil;
    NSLog(@"%@ cold rhythm: %@", ok ? @"PASS" : @"FAIL", scenario);
    return ok;
}

static BOOL checkDJRhythm(void) {
    layoutQueue = [NSMutableArray new];
    CGSize size = CGSizeMake(390, 844);
    sg_screen = [[HarnessWindow alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIView *player = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [player addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:player.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:player.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:player.bottomAnchor constant:-61],
    ]];
    UIView *info = arrangedRow(stack, [UIView new], 64);
    UIView *artist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    [info addSubview:artist];
    UIView *duration = arrangedRow(stack, [UIView new], 40);
    UIView *slider = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
    slider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
    [duration addSubview:slider];
    DJMHeadUnitViewController *controls = [DJMHeadUnitViewController new];
    arrangedRow(stack, controls.view, 88);
    UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    [controls.view addSubview:play];
    DJMFooterUnitViewController *footerUnit = [DJMFooterUnitViewController new];
    footerUnit.view = [DJMFooterUnitView new];
    UIView *footer = arrangedRow(stack, footerUnit.view, 44);

    CGFloat expectedToRow = kPlayToVolume + (SGRPlayerVolumeOn() ? SGRPlayerVolumeToRow : 0);
    BOOL ok = YES;
    [player layoutIfNeeded];
    sg_onScreen = YES;
    @try {
        // Phase 1: DJ track 1 settles full rhythm.
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        CGFloat bar = CGRectGetMidY([slider convertRect:slider.bounds toView:player]);
        CGFloat button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        CGFloat row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL DJ track 1 rhythm: %g %g %g (want 37 90 %g)", bar - bottom, button - bar, row - button, expectedToRow);
            ok = NO;
        }

        // Phase 2: DJ speech hides info & duration; stale spacing clears and triggers settling.
        [artist removeFromSuperview];
        [slider removeFromSuperview];
        info.hidden = YES;
        duration.hidden = YES;
        [player layoutIfNeeded];
        SGRPlayerLowerRow(footer);
        BOOL staleCleared = [stack customSpacingAfterView:info] == UIStackViewSpacingUseDefault &&
                            [stack customSpacingAfterView:duration] == UIStackViewSpacingUseDefault;
        BOOL queuedSettle = layoutQueue.count > 0;
        if (!staleCleared || !queuedSettle) {
            NSLog(@"FAIL DJ speech clear/settle: staleCleared=%d queuedSettle=%d", staleCleared, queuedSettle);
            ok = NO;
        }
        nextLayoutTurn();
        nextLayoutTurn();
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL DJ speech play-to-footer gap: %g (want %g, volume=%d)", row - button, expectedToRow, SGRPlayerVolumeOn());
            ok = NO;
        }
        UIView *volume = nil;
        for (UIView *sub in stack.subviews) if ([sub isKindOfClass:SGRVolumeRow.class]) volume = sub;
        if (SGRPlayerVolumeOn()) {
            if (!volume || volume.alpha < 0.99 || CGRectIntersectsRect(volume.frame, controls.view.frame) || CGRectIntersectsRect(volume.frame, footer.frame)) {
                NSLog(@"FAIL DJ speech volume ON: volume=%@ alpha=%g", volume, volume.alpha);
                ok = NO;
            }
        } else {
            if (volume && volume.alpha >= 0.01) {
                NSLog(@"FAIL DJ speech volume OFF: volume still visible alpha=%g", volume.alpha);
                ok = NO;
            }
        }
        if (!objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL DJ speech: SGRPendingRhythm retired prematurely");
            ok = NO;
        }

        // Phase 3: next DJ track's title and slider arrive separately after footer pass (no footer layout call).
        info.hidden = NO;
        UIView *artist2 = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
        artist2.accessibilityIdentifier = @"now-playing-subtitle-label";
        [info addSubview:artist2];
        [player layoutIfNeeded];
        SGRPlayerNoteRhythmLeaf(info, SGRRhythmArtist, artist2);
        nextLayoutTurn();
        if (!objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL DJ next track: SGRPendingRhythm retired before slider arrived");
            ok = NO;
        }
        duration.hidden = NO;
        UIView *slider2 = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
        slider2.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
        [duration addSubview:slider2];
        [player layoutIfNeeded];
        SGRPlayerNoteRhythmLeaf(duration, SGRRhythmSlider, slider2);
        nextLayoutTurn();
        nextLayoutTurn();
        nextLayoutTurn();
        bottom = CGRectGetMaxY([artist2 convertRect:artist2.bounds toView:player]);
        bar = CGRectGetMidY([slider2 convertRect:slider2.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5 ||
            objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:)) != nil) {
            NSLog(@"FAIL DJ next track auto-restore: %g %g %g (want 37 90 %g)", bar - bottom, button - bar, row - button, expectedToRow);
            ok = NO;
        }
    } @finally {
        sg_onScreen = NO;
        layoutQueue = nil;
    }

    // A2: DJ speech cold-mount where DJ footer lays out BEFORE play button mounts (no artist/slider, no second footer layout).
    layoutQueue = [NSMutableArray new];
    UIView *coldDJPlayer = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIStackView *coldDJStack = [UIStackView new];
    coldDJStack.axis = UILayoutConstraintAxisVertical;
    coldDJStack.translatesAutoresizingMaskIntoConstraints = NO;
    [coldDJPlayer addSubview:coldDJStack];
    [NSLayoutConstraint activateConstraints:@[
        [coldDJStack.leadingAnchor constraintEqualToAnchor:coldDJPlayer.leadingAnchor],
        [coldDJStack.trailingAnchor constraintEqualToAnchor:coldDJPlayer.trailingAnchor],
        [coldDJStack.bottomAnchor constraintEqualToAnchor:coldDJPlayer.bottomAnchor constant:-61],
    ]];
    UIView *coldInfo = arrangedRow(coldDJStack, [UIView new], 64);
    coldInfo.hidden = YES;
    UIView *coldDuration = arrangedRow(coldDJStack, [UIView new], 40);
    coldDuration.hidden = YES;
    DJMHeadUnitViewController *coldControls = [DJMHeadUnitViewController new];
    arrangedRow(coldDJStack, coldControls.view, 88);
    DJMFooterUnitViewController *coldFooterUnit = [DJMFooterUnitViewController new];
    coldFooterUnit.view = [DJMFooterUnitView new];
    UIView *coldFooter = arrangedRow(coldDJStack, coldFooterUnit.view, 44);
    [coldDJPlayer layoutIfNeeded];
    sg_onScreen = YES;
    @try {
        // Footer lays out first with NO play button yet.
        SGRPlayerLowerRow(coldFooter);
        nextLayoutTurn();
        if (!objc_getAssociatedObject(coldDJStack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL DJ cold-mount: SGRPendingRhythm not armed");
            ok = NO;
        }
        // Now play button mounts and reports via SGRPlayerNoteRhythmLeaf (no manual SGRPlayerLowerRow call).
        UIControl *coldPlay = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
        coldPlay.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
        [coldControls.view addSubview:coldPlay];
        [coldDJPlayer layoutIfNeeded];
        SGRPlayerNoteRhythmLeaf(coldControls.view, SGRRhythmPlay, coldPlay);
        nextLayoutTurn();
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat coldButton = CGRectGetMidY([coldPlay convertRect:coldPlay.bounds toView:coldDJPlayer]);
        CGFloat coldRow = CGRectGetMidY([coldFooter convertRect:coldFooter.bounds toView:coldDJPlayer]);
        if (fabs((coldRow - coldButton) - expectedToRow) > 0.5) {
            NSLog(@"FAIL DJ cold-mount speech gap: %g (want %g)", coldRow - coldButton, expectedToRow);
            ok = NO;
        }
        if (layoutQueue.count > 0) {
            NSLog(@"FAIL DJ cold-mount: queue did not settle (%lu pending)", (unsigned long)layoutQueue.count);
            ok = NO;
        }
        if (!objc_getAssociatedObject(coldDJStack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL DJ cold-mount: SGRPendingRhythm retired before track leaves arrived");
            ok = NO;
        }
        // Then title + slider arrive later -> full rhythm restores automatically.
        coldInfo.hidden = NO;
        UIView *coldArtist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
        coldArtist.accessibilityIdentifier = @"now-playing-subtitle-label";
        [coldInfo addSubview:coldArtist];
        coldDuration.hidden = NO;
        UIView *coldSlider = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
        coldSlider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
        [coldDuration addSubview:coldSlider];
        [coldDJPlayer layoutIfNeeded];
        SGRPlayerNoteRhythmLeaf(coldInfo, SGRRhythmArtist, coldArtist);
        SGRPlayerNoteRhythmLeaf(coldDuration, SGRRhythmSlider, coldSlider);
        nextLayoutTurn();
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat cBottom = CGRectGetMaxY([coldArtist convertRect:coldArtist.bounds toView:coldDJPlayer]);
        CGFloat cBar = CGRectGetMidY([coldSlider convertRect:coldSlider.bounds toView:coldDJPlayer]);
        coldButton = CGRectGetMidY([coldPlay convertRect:coldPlay.bounds toView:coldDJPlayer]);
        coldRow = CGRectGetMidY([coldFooter convertRect:coldFooter.bounds toView:coldDJPlayer]);
        if (fabs((cBar - cBottom) - 37) > 0.5 || fabs((coldButton - cBar) - 90) > 0.5 || fabs((coldRow - coldButton) - expectedToRow) > 0.5 ||
            objc_getAssociatedObject(coldDJStack, @selector(sgr_noteRhythmLeaf:role:inStack:)) != nil) {
            NSLog(@"FAIL DJ cold-mount full rhythm restore: %g %g %g", cBar - cBottom, coldButton - cBar, coldRow - coldButton);
            ok = NO;
        }
    } @finally {
        sg_onScreen = NO;
        layoutQueue = nil;
    }

    // Negative check: partially mounted ordinary player (missing artist/slider) must NOT get DJ controls spacing.
    layoutQueue = [NSMutableArray new];
    UIView *ordinaryPlayer = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIStackView *ordinaryStack = [UIStackView new];
    ordinaryStack.axis = UILayoutConstraintAxisVertical;
    ordinaryStack.translatesAutoresizingMaskIntoConstraints = NO;
    [ordinaryPlayer addSubview:ordinaryStack];
    [NSLayoutConstraint activateConstraints:@[
        [ordinaryStack.leadingAnchor constraintEqualToAnchor:ordinaryPlayer.leadingAnchor],
        [ordinaryStack.trailingAnchor constraintEqualToAnchor:ordinaryPlayer.trailingAnchor],
        [ordinaryStack.bottomAnchor constraintEqualToAnchor:ordinaryPlayer.bottomAnchor constant:-61],
    ]];
    PlaybackControlsElementsUnit *ordControls = [PlaybackControlsElementsUnit new];
    arrangedRow(ordinaryStack, ordControls.view, 88);
    UIControl *ordPlay = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
    ordPlay.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    [ordControls.view addSubview:ordPlay];
    UIView *ordFooter = arrangedRow(ordinaryStack, [HarnessPlayer new], 44);
    [ordinaryPlayer layoutIfNeeded];
    sg_onScreen = YES;
    @try {
        SGRPlayerLowerRow(ordFooter);
        nextLayoutTurn();
        if ([ordinaryStack customSpacingAfterView:ordControls.view] != UIStackViewSpacingUseDefault) {
            NSLog(@"FAIL ordinary partial player got DJ controls spacing: %g", [ordinaryStack customSpacingAfterView:ordControls.view]);
            ok = NO;
        }
    } @finally {
        sg_onScreen = NO;
        layoutQueue = nil;
    }
    NSLog(@"%@ DJ rhythm (volume %@)", ok ? @"PASS" : @"FAIL", SGRPlayerVolumeOn() ? @"on" : @"off");
    return ok;
}

static BOOL checkVideoClampAndChapterSlider(void) {
    layoutQueue = [NSMutableArray new];
    CGSize size = CGSizeMake(375, 667);
    sg_screen = [[HarnessWindow alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIView *player = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [player addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:player.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:player.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:player.bottomAnchor constant:-44],
    ]];
    UIView *floatingStrip = arrangedRow(stack, [UIView new], 36);
    (void)floatingStrip;
    UIView *info = arrangedRow(stack, [UIView new], 64);
    UIView *artist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    [info addSubview:artist];
    UIView *duration = arrangedRow(stack, [UIView new], 40);
    PlaybackControlsElementsUnit *controls = [PlaybackControlsElementsUnit new];
    arrangedRow(stack, controls.view, 88);
    UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    [controls.view addSubview:play];
    UIView *footer = arrangedRow(stack, [HarnessPlayer new], 44);

    BOOL ok = YES;
    [player layoutIfNeeded];
    sg_onScreen = YES;
    @try {
        // A3-3: Standard SPTNowPlayingSliderV2 inside a transparent (alpha = 0) inner wrapper BEFORE the chapter
        // slider mounts must NOT declare full rhythm or retire SGRPendingRhythm.
        UIView *transparentWrapper = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
        transparentWrapper.alpha = 0;
        UIView *staleStandard = [[UIView alloc] initWithFrame:transparentWrapper.bounds];
        staleStandard.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
        [transparentWrapper addSubview:staleStandard];
        [duration addSubview:transparentWrapper];

        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        if (!objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL A3-3: transparent inner standard slider prematurely retired SGRPendingRhythm");
            ok = NO;
        }
        // Even an explicit leaf note for the transparent inner standard slider must not declare full rhythm.
        SGRPlayerNoteRhythmLeaf(duration, SGRRhythmSlider, staleStandard);
        nextLayoutTurn();
        if (!objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:))) {
            NSLog(@"FAIL A3-3: leaf note for transparent standard slider prematurely retired SGRPendingRhythm");
            ok = NO;
        }

        // Chaptered podcast slider mounts after footer pass and settles full rhythm automatically.
        UIView *chapterSlider = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 6)];
        chapterSlider.accessibilityIdentifier = @"ProgressBar.AudioScrubberView.Slider";
        [duration addSubview:chapterSlider];
        SGRPlayerNoteRhythmLeaf(duration, SGRRhythmSlider, chapterSlider);
        nextLayoutTurn();
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat expectedToRow = kPlayToVolume + (SGRPlayerVolumeOn() ? SGRPlayerVolumeToRow : 0);
        CGFloat bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        CGFloat bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        CGFloat button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        CGFloat row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5 ||
            objc_getAssociatedObject(stack, @selector(sgr_noteRhythmLeaf:role:inStack:)) != nil) {
            NSLog(@"FAIL chapter slider audio rhythm: %g %g %g", bar - bottom, button - bar, row - button);
            ok = NO;
        }

        // Verify fadeControls setting the arranged duration unit's own alpha = 0 does NOT break full rhythm.
        duration.alpha = 0;
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL fadeControls duration.alpha=0 broke rhythm: %g %g %g", bar - bottom, button - bar, row - button);
            ok = NO;
        }
        duration.alpha = 1;

        // Detached surface (even inside a visible video cell) or off-screen prefetched video cell must NOT clamp audio rhythm.
        _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl *offscreenCell =
            [[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl alloc] initWithFrame:CGRectMake(size.width, 0, size.width, size.height)];
        [player insertSubview:offscreenCell atIndex:0];
        _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl *detachedCell =
            [[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl alloc] initWithFrame:player.bounds];
        SPTVideoSurfaceImpl *detached = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 90, size.width, 220)];
        detached.attached = NO;
        [detachedCell addSubview:detached];
        [player insertSubview:detachedCell atIndex:0];
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        CGFloat audioStackTop = CGRectGetMinY([stack convertRect:stack.bounds toView:player]);
        if (audioStackTop >= 310) {
            NSLog(@"FAIL detached/offscreen video falsely clamped stackTop=%g", audioStackTop);
            ok = NO;
        }
        [offscreenCell removeFromSuperview];
        [detachedCell removeFromSuperview];

        // B1: Full-bleed vertical video (VerticalVideoCellImplementation + attached full-height SPTVideoSurfaceImpl)
        // must NOT collapse rhythm or hide volume.
        _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation *verticalCell =
            [[_TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation alloc] initWithFrame:player.bounds];
        SPTVideoSurfaceImpl *verticalSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:player.bounds];
        verticalSurface.attached = YES;
        [verticalCell addSubview:verticalSurface];
        [player insertSubview:verticalCell atIndex:0];
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        nextLayoutTurn();
        bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL vertical video collapsed rhythm: %g %g %g (want 37 90 %g)", bar - bottom, button - bar, row - button, expectedToRow);
            ok = NO;
        }
        UIView *vertVolume = nil;
        for (UIView *sub in stack.subviews) if ([sub isKindOfClass:SGRVolumeRow.class]) vertVolume = sub;
        if (SGRPlayerVolumeOn() && (!vertVolume || vertVolume.alpha < 0.99)) {
            NSLog(@"FAIL vertical video hid volume row: volume=%@ alpha=%g", vertVolume, vertVolume.alpha);
            ok = NO;
        }
        [verticalCell removeFromSuperview];

        // B1 (non-cell full-bleed background surface): also must NOT collapse rhythm.
        SPTVideoSurfaceImpl *fullBleedSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:player.bounds];
        fullBleedSurface.attached = YES;
        [player insertSubview:fullBleedSurface atIndex:0];
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL full-bleed surface collapsed rhythm: %g %g %g", bar - bottom, button - bar, row - button);
            ok = NO;
        }
        [fullBleedSurface removeFromSuperview];

        // Active video on short viewport (videoBottom = 320): bottomStackView top must stay >= 320 without translating views.
        _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl *videoCell =
            [[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl alloc] initWithFrame:player.bounds];
        SPTVideoSurfaceImpl *surface = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 100, size.width, 220)];
        surface.attached = YES;
        [videoCell addSubview:surface];
        [player insertSubview:videoCell atIndex:0];
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat videoBottom = CGRectGetMaxY([surface convertRect:surface.bounds toView:player]);
        CGFloat videoStackTop = CGRectGetMinY([stack convertRect:stack.bounds toView:player]);
        if (videoStackTop < videoBottom - 0.5 || !CGAffineTransformIsIdentity(stack.transform) || !CGAffineTransformIsIdentity(surface.transform)) {
            NSLog(@"FAIL short viewport video overlap: stackTop=%g videoBottom=%g", videoStackTop, videoBottom);
            ok = NO;
        }

        // A5: Detaching surface while RETAINING visible HorizontalVideoCellImpl restores full audio rhythm.
        surface.attached = NO;
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        nextLayoutTurn();
        bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL detached-surface-in-retained-cell rhythm restore: %g %g %g", bar - bottom, button - bar, row - button);
            ok = NO;
        }
        // Also removing surface completely while retaining empty HorizontalVideoCellImpl must NOT clamp rhythm.
        [surface removeFromSuperview];
        SGRPlayerLowerRow(footer);
        nextLayoutTurn();
        bottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        bar = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        button = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        row = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        if (fabs((bar - bottom) - 37) > 0.5 || fabs((button - bar) - 90) > 0.5 || fabs((row - button) - expectedToRow) > 0.5) {
            NSLog(@"FAIL empty HorizontalVideoCellImpl falsely clamped rhythm: %g %g %g", bar - bottom, button - bar, row - button);
            ok = NO;
        }
        [videoCell removeFromSuperview];
        // A3-3 (zero-height discovery): duration unit mounts & reports a zero-height visible slider BEFORE footer
        // lays out; footer lays out and must record pending.slider so when the slider receives a non-zero height,
        // full rhythm settles automatically without needing another slider report.
        UIView *zeroPlayer = [[HarnessPlayer alloc] initWithFrame:(CGRect){CGPointZero, size}];
        UIStackView *zeroStack = [UIStackView new];
        zeroStack.axis = UILayoutConstraintAxisVertical;
        zeroStack.translatesAutoresizingMaskIntoConstraints = NO;
        [zeroPlayer addSubview:zeroStack];
        [NSLayoutConstraint activateConstraints:@[
            [zeroStack.leadingAnchor constraintEqualToAnchor:zeroPlayer.leadingAnchor],
            [zeroStack.trailingAnchor constraintEqualToAnchor:zeroPlayer.trailingAnchor],
            [zeroStack.bottomAnchor constraintEqualToAnchor:zeroPlayer.bottomAnchor constant:-44],
        ]];
        UIView *zInfo = arrangedRow(zeroStack, [UIView new], 64);
        UIView *zArtist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
        zArtist.accessibilityIdentifier = @"now-playing-subtitle-label";
        [zInfo addSubview:zArtist];
        UIView *zDuration = arrangedRow(zeroStack, [UIView new], 40);
        UIView *zSlider = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 0)];
        zSlider.accessibilityIdentifier = @"ProgressBar.AudioScrubberView.Slider";
        [zDuration addSubview:zSlider];
        PlaybackControlsElementsUnit *zControls = [PlaybackControlsElementsUnit new];
        arrangedRow(zeroStack, zControls.view, 88);
        UIControl *zPlay = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
        zPlay.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
        [zControls.view addSubview:zPlay];
        UIView *zFooter = arrangedRow(zeroStack, [HarnessPlayer new], 44);
        [zeroPlayer layoutIfNeeded];

        // Duration reports zero-height slider before footer lays out.
        SGRPlayerNoteRhythmLeaf(zDuration, SGRRhythmSlider, zSlider);
        SGRPlayerLowerRow(zFooter);
        SGRPendingRhythm *zPending = objc_getAssociatedObject(zeroStack, @selector(sgr_noteRhythmLeaf:role:inStack:));
        if (!zPending || zPending.slider != zSlider) {
            NSLog(@"FAIL A3-3 zero-height discovery: pending=%@ slider=%@", zPending, zPending.slider);
            ok = NO;
        }
        // Slider now receives its non-zero frame before the queued check runs (no second slider report needed).
        zSlider.frame = CGRectMake(24, 8, size.width - 48, 6);
        nextLayoutTurn();
        nextLayoutTurn();
        nextLayoutTurn();
        CGFloat zBottom = CGRectGetMaxY([zArtist convertRect:zArtist.bounds toView:zeroPlayer]);
        CGFloat zBar = CGRectGetMidY([zSlider convertRect:zSlider.bounds toView:zeroPlayer]);
        CGFloat zButton = CGRectGetMidY([zPlay convertRect:zPlay.bounds toView:zeroPlayer]);
        CGFloat zRow = CGRectGetMidY([zFooter convertRect:zFooter.bounds toView:zeroPlayer]);
        if (fabs((zBar - zBottom) - 37) > 0.5 || fabs((zButton - zBar) - 90) > 0.5 || fabs((zRow - zButton) - expectedToRow) > 0.5 ||
            objc_getAssociatedObject(zeroStack, @selector(sgr_noteRhythmLeaf:role:inStack:)) != nil) {
            NSLog(@"FAIL A3-3 zero-height slider auto-settle: %g %g %g", zBar - zBottom, zButton - zBar, zRow - zButton);
            ok = NO;
        }
    } @finally {
        sg_onScreen = NO;
        layoutQueue = nil;
    }
    // While inactive, settle() must not queue extra layout turns.
    layoutQueue = [NSMutableArray array];
    sg_volumeResigned = YES;
    UIView *inactiveStack = [UIView new], *inactiveRow = [UIView new];
    settle(inactiveStack, inactiveRow, YES, CGRectMake(0, 100, 300, 36));
    if (layoutQueue.count != 0) {
        NSLog(@"FAIL inactive settle queued %lu turns", (unsigned long)layoutQueue.count);
        ok = NO;
    }
    sg_volumeResigned = NO;
    layoutQueue = nil;
    NSLog(@"%@ chapter slider & video clamp", ok ? @"PASS" : @"FAIL");
    return ok;
}

int main(int argc, char **argv) {
    @autoreleasepool {
      if (argc > 1 && strcmp(argv[1], "cover") == 0) return checkCover(argc, argv);
      if (argc > 1 && strcmp(argv[1], "dj") == 0) return checkDJRhythm() ? 0 : 1;
      @try {
        for (NSString *scenario in @[@"report before footer", @"insert artist before frame", @"slider last", @"play last",
                                      @"removed retained artist", @"missing", @"hidden ancestor",
                                      @"landscape", @"moved", @"detached"]) {
            if (!checkColdRhythm(scenario)) return 1;
        }
        if (!checkDJRhythm()) return 1;
        if (!checkVideoClampAndChapterSlider()) return 1;
        if (!checkReusedTitle()) return 1;
        if (!checkPhone(CGSizeMake(402, 874), 572, YES)) return 1;
        // The SE has no bottom safe-area inset; the same Spotify units end at its 667 pt screen edge.
        if (!checkPhone(CGSizeMake(375, 667), 427, NO)) return 1;
      } @catch (NSException *exception) {
        NSLog(@"FAIL volume layout exception: %@", exception.reason);
        return 1;
      }
    }
    return 0;
}
