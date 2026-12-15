// Scenario 5 regression: real PlayerTitle.x + PlayerLyricLine.x + VideoSwitch.x + FireControl.m through Logos.
// Covers:
// - Video switch enabled (!SGVideoSwitchHidden()): repeated layout leaves exactly 1 title-row button beside Add
//   (and beside ... when Star is off) carrying Spotify's localized accessibilityLabel.
// - Icon is speaker.wave.2 ONLY for a visible, attached SPTVideoSurfaceImpl with
//   identifier == @"now-playing-view", else play.rectangle.
// - One tap fires current switch control once via SGRFireControl.
// - Reuse (identifier changes to Full Episode), detachment, losing title slot, landscape, or iPad two-column:
//   old action fires NOTHING and still-available native pill regains prior visibility/interaction/accessibility.
// - SGVideoSwitchHidden() == YES: switch pill suppressed in Redesigned portrait, NO title icon mounts;
//   in Native look VideoSwitch.x detaches it only when SGVideoSwitchHidden() == YES.
// - Non-target pills (Full Episode, Lyrics switch, Speaker chip, Audiobook, PiP, Skip Ad) are NEVER suppressed.
// - With lyric line OFF or ON (no synced lyrics), cover fills strip (SGRPlayerEmptyStripIn(host)) ONLY while
//   nothing else paints in FloatingElementsUnit.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerSettings.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerLyricLine.h"
#import "Redesigned/Lyrics/AutoTranslation.h"
#import "Redesigned/Lyrics/LyricsText.h"
#import "Settings/SGModPage.h"
#import "../harness-fail.h"

static NSString *sg_trackURI;
@implementation SPTPlayerTrack
- (NSURL *)URI { return (NSURL *)sg_trackURI; }
@end
@implementation SPTPlayerState
- (SPTPlayerTrack *)track { return sg_trackURI.length ? [SPTPlayerTrack new] : nil; }
@end

static BOOL sg_redesigned = YES;
static BOOL sg_starAdd = YES;
static BOOL sg_pageOpen = NO;
static __weak UIView *sg_overlayFadedView;
static BOOL sg_twoColumns = NO;
static BOOL sg_hideVideoSwitch = NO;
static BOOL sg_menuAvailable = YES;
static __weak UIView *sg_emptyStripHost;
static __weak UIView *sg_showingCover;
static __weak UIView *sg_reservedTilt;
static CGFloat sg_reservedSide;
static __weak UIView *sg_menuTitleRow;
static UIControl *(^sg_chaptersLiveBlock)(void);
static BOOL (^sg_chaptersFireBlock)(void);
static int checked, failed;

extern UIViewController *fp_lyricsInfo(void);
extern UIViewController *fp_lyricsFloating(void);

static BOOL harnessLyricLineEnv(void) {
    const char *v = getenv("HARNESS_LYRIC_LINE");
    return v && strcmp(v, "1") == 0;
}

BOOL SGRedesignedUI(void) { return sg_redesigned; }
BOOL SGNativeUI(void) { return !sg_redesigned; }
BOOL SGRStarAddOn(void) { return sg_starAdd; }
SGAppFont SGAppFontDrawn(void) { return SGAppFontSystem; }
BOOL SGEnabled(NSString *key) { return NO; }
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqualToString:SGKeyHideVideoSwitch]) return sg_hideVideoSwitch;
    return fallback;
}
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
BOOL SGHidden(NSString *key) {
    if ([key isEqualToString:SGRKeyPlayerLyricLine]) return harnessLyricLineEnv();
    return NO;
}
static NSHashTable<id<SGPlayerStateObserver>> *sg_playerStateObservers;
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observer) return;
    if (!sg_playerStateObservers) sg_playerStateObservers = [NSHashTable weakObjectsHashTable];
    [sg_playerStateObservers addObject:observer];
}
static void fp_publishTrackURI(NSString *uri) {
    sg_trackURI = [uri copy];
    SPTPlayerState *state = [SPTPlayerState new];
    for (id<SGPlayerStateObserver> obs in [sg_playerStateObservers.allObjects copy]) {
        [obs playerStateDidChange:state];
    }
}
NSString *SGLyricsGeminiLanguage(void) { return @"en"; }
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"fp.offsets";
NSNotificationName const SGLyricsTranslationSavedNotification = @"fp.trSaved";
NSNotificationName const SGLyricsTranslationsDidChangeNotification = @"fp.trsChanged";
NSNotificationName const SGRLyricsTextDidChangeNotification = @"fp.textChanged";
NSNotificationName const SGRQueueSheetPlacedNotification = @"fp.queuePlaced";
NSNotificationName const SGRTranslationNotification = @"fp.translation";
UIFontWeight SGRLyricsTextFontWeight(NSInteger weight) { return UIFontWeightSemibold; }
SGRLyricsTextLook SGRLyricsTextLookOf(SGRLyricsText text) { return (SGRLyricsTextLook){100, 1, 100}; }
void SGRPlayerMotionLineMoved(void) {}
void SGRPlayerOpenPreviewLyrics(UIView *preview) {}
SGModRow *SGHideRow(NSString *title, NSString *subtitle, NSString *key) { return nil; }
void SGPresentDark(UIViewController *controller) {}
UIColor *SGRAccentColor(void) { return nil; }
SPTPlayerState *SGPlayerState(void) {
    return sg_trackURI.length ? [SPTPlayerState new] : nil;
}
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSString.class] ? uri : nil; }
BOOL SGRPlayerPageOpen(void) { return sg_pageOpen; }
BOOL SGRPlayerOverlayFaded(UIView *view) { return sg_overlayFadedView && view == sg_overlayFadedView; }
BOOL SGRPlayerTwoColumns(void) { return sg_twoColumns; }
BOOL SGRPlayerMotionShowing(void) { return NO; }
void SGRBackdropInkObserve(UIView *view, void (^changed)(void)) {}
UIColor *SGRInkFor(UIView *view, CGFloat alpha, CGFloat lightAlpha, BOOL *plusL) {
    if (plusL) *plusL = NO;
    return [UIColor colorWithWhite:1 alpha:alpha];
}
UIColor *SGRInkPlainColor(UIView *view, CGFloat floorAlpha, CGFloat add) { return [UIColor colorWithWhite:1 alpha:floorAlpha]; }
NSString *SGLyricsTranslatedTitle(NSString *trackID, NSString *title, NSString *artist, NSString **artistOut) { return nil; }
NSString *SGLyricsSimplifiedTitle(NSString *title) { return title; }
NSNotificationName const SGTranslatedTitleDidChangeNotification = @"fp.translated";
NSNotificationName const SGTitleTranslationSettingsDidChangeNotification = @"fp.settings";
NSNotificationName const SGSimplifyTitlesDidChangeNotification = @"fp.simplify";
NSNotificationName const SGKaraokeLinesKeptNotification = @"fp.karaokeKept";
NSNotificationName const SGLyricsTranslationSettingsDidChangeNotification = @"fp.trSettings";
NSNotificationName const SGLyricsTranslationDidChangeNotification = @"fp.trChanged";
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"fp.speed";

UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, cacheKey);
        if (found) return found;
    }
    return nil;
}
void SGRPlayerHoldMargin(UIView *view, CGFloat inset) {}
void SGRPlayerMenuInTitleRow(UIView *title) { sg_menuTitleRow = title; }
void SGRPlayerEmptyStripIn(UIView *host) { sg_emptyStripHost = host; }
UIView *SGRPlayerShowingCover(void) { return sg_showingCover; }
UIView *SGRPlayerCoverList(void) { return nil; }
CGRect SGRPlayerNormalCover(UIView *host, UIView *tilt, CGFloat maxSide) {
    return host && tilt && [tilt isDescendantOfView:host] ? CGRectMake(24, 95, maxSide, maxSide) : CGRectNull;
}
void SGRPlayerReserveCover(UIView *tilt, CGFloat reserve) {
    sg_reservedTilt = tilt;
    sg_reservedSide = reserve;
}
BOOL SGRPlayerReservingCover(void) { return NO; }
void SGRPlayerToggleLyrics(void) {}
void SGRPlayerLyricsChanged(void) {}
BOOL SGRPlayerMenuAvailableIn(UIWindow *window) { return sg_menuAvailable && window != nil; }
void SGRPlayerMenuSetChaptersProvider(UIControl *(^live)(void), BOOL (^fire)(void)) {
    sg_chaptersLiveBlock = [live copy];
    sg_chaptersFireBlock = [fire copy];
}
NSString *SGKaraokePlayingTrack(void) { return @"spotify:track:fp"; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return nil; }
NSInteger SGKaraokePositionMs(void) { return 0; }
NSInteger SGKaraokeDelayMs(void) { return 0; }
double SGPlayerSpeed(void) { return 1.0; }
void SGLyricsLoadTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines,
                             BOOL (^current)(void), void (^done)(void)) {}
BOOL SGRAutoTranslationShowsLine(NSString *trackID, NSArray<SGKaraokeLine *> *lines) { return NO; }
NSString *SGRLyricsDisplayText(SGKaraokeLine *line) { return @""; }
CGFloat SGRLyricsTranslationSizeFactor(void) { return 0.7; }
UIFontWeight SGRLyricsTranslationWeight(void) { return UIFontWeightMedium; }
CGFloat SGRLyricsTranslationBrightness(void) { return 0.8; }
void SGRequireClasses(NSArray<NSString *> *names) {}

@interface _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView : UIView @end
@implementation _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView @end

@interface _TtC22Lyrics_NPVContainerKit19LyricsContainerView : UIView @end
@implementation _TtC22Lyrics_NPVContainerKit19LyricsContainerView @end

@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController
@property (nonatomic) NSUInteger willAppearCount;
@end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.willAppearCount++;
}
@end

@interface _TtC21NowPlaying_ScrollImpl23NPVScrollViewController : UIViewController @end
@implementation _TtC21NowPlaying_ScrollImpl23NPVScrollViewController @end

@interface FPManualContainerVC : UIViewController @end
@implementation FPManualContainerVC
- (BOOL)shouldAutomaticallyForwardAppearanceMethods { return NO; }
@end

@interface _TtC20NowPlaying_ModesImpl20FloatingElementsUnit : UIViewController
@property (nonatomic) NSUInteger layoutCount;
@end
@implementation _TtC20NowPlaying_ModesImpl20FloatingElementsUnit
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.layoutCount++;
}
@end

@interface _TtC20NowPlaying_ModesImpl23InformationElementsUnit : UIViewController
@property (nonatomic) NSUInteger layoutCount;
@end
@implementation _TtC20NowPlaying_ModesImpl23InformationElementsUnit
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.layoutCount++;
}
@end

@interface SPTVideoSurfaceImpl : UIView
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL isAttached;
@end
@implementation SPTVideoSurfaceImpl @end

@interface _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl : UIView @end
@implementation _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl @end

@interface _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation : UIView @end
@implementation _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation @end

@interface _TtCO22NowPlaying_ElementsKit10NowPlaying6Button : UIControl
@property (nonatomic) NSUInteger fires;
@property (nonatomic) NSUInteger superEnabledCalls;
@property (nonatomic) NSUInteger superLayoutCalls;
@end
@implementation _TtCO22NowPlaying_ElementsKit10NowPlaying6Button
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.9];
    [self addTarget:self action:@selector(onFire) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)onFire { self.fires++; }
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.superEnabledCalls++;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.superLayoutCalls++;
}
@end

// Mirrors Spotify 9.1.90-9.2.4 identically: concrete Primary subclass with 0 directly declared ObjC methods.
@interface _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary : _TtCO22NowPlaying_ElementsKit10NowPlaying6Button
@end
@implementation _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary
@end

@interface FPControl : UIControl
@property (nonatomic) NSUInteger fires;
@end
@implementation FPControl
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.9];
    [self addTarget:self action:@selector(onFire) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)onFire { self.fires++; }
@end

static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static NSArray<UIButton *> *titleVideoButtonsIn(UIView *row) {
    NSMutableArray<UIButton *> *found = [NSMutableArray array];
    for (UIView *v in row.subviews) {
        if ([v isKindOfClass:UIButton.class] && [v.accessibilityIdentifier isEqualToString:SGRTitleVideoSwitchIdentifier]) {
            [found addObject:(UIButton *)v];
        }
    }
    return found;
}

static BOOL isSuppressedByMask(UIView *v) {
    return v.layer.mask != nil && CGRectIsEmpty(v.layer.mask.bounds) && !v.userInteractionEnabled && v.accessibilityElementsHidden;
}

static BOOL isRestoredFromMask(UIView *v) {
    return v.layer.mask == nil && v.userInteractionEnabled && !v.accessibilityElementsHidden;
}

static void pumpRunLoop(NSTimeInterval seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
}

static _TtC20NowPlaying_ModesImpl23InformationElementsUnit *makeInfoUnit(
    NSString *titleText, UIStackView **rowOut, UIView **elementOut, UIButton **moreOut) {
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *info = [_TtC20NowPlaying_ModesImpl23InformationElementsUnit new];
    info.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 64)];

    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(32, 8, 329, 48)];
    row.spacing = 12;
    UIView *element = [UIView new];
    [element setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [element setContentCompressionResistancePriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIView *addSlot = [UIView new];
    [addSlot.widthAnchor constraintEqualToConstant:48].active = YES;
    UIView *addBtn = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    addBtn.accessibilityIdentifier = @"Components.UI.AddToButton";
    [addSlot addSubview:addBtn];
    [row addArrangedSubview:element];
    [row addArrangedSubview:addSlot];

    UIView *container = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [element addSubview:container];
    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = @"now-playing-title-label";
    title.text = titleText;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *artist = [UILabel new];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    artist.text = @"Artist";
    artist.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:title];
    [container addSubview:artist];
    [NSLayoutConstraint activateConstraints:@[
        [container.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [container.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [container.topAnchor constraintEqualToAnchor:element.topAnchor],
        [container.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
        [title.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [title.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [title.topAnchor constraintEqualToAnchor:container.topAnchor],
        [title.heightAnchor constraintEqualToConstant:28],
        [artist.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [artist.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [artist.topAnchor constraintEqualToAnchor:title.bottomAnchor],
        [artist.heightAnchor constraintEqualToConstant:20],
    ]];
    [info.view addSubview:row];
    [row layoutIfNeeded];

    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(CGRectGetMaxX(row.bounds) - 48, 0, 48, 48);
    [row addSubview:more];

    if (rowOut) *rowOut = row;
    if (elementOut) *elementOut = element;
    if (moreOut) *moreOut = more;
    return info;
}

static void runChecks(void) {
    BOOL wantLyricLine = harnessLyricLineEnv();
    check(SGRPlayerLyricLineOn() == wantLyricLine,
          [NSString stringWithFormat:@"runtime SGRPlayerLyricLineOn()=%d matches HARNESS_LYRIC_LINE=%d", SGRPlayerLyricLineOn(), wantLyricLine]);

    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    window.rootViewController = [UIViewController new];
    window.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    window.hidden = NO;

    _TtC19NowPlaying_ViewImpl24NowPlayingViewController *npv = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
    npv.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    npv.view.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    [window addSubview:npv.view];

    UIView *stack = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    stack.accessibilityIdentifier = @"npv.bottomStackView";
    [npv.view addSubview:stack];

    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floating = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floating.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [stack addSubview:floating.view];

    // Enclosing ancestor above InformationElementsUnit to test full-chain ancestor visibility (HR B-03).
    UIView *infoWrapper = [[UIView alloc] initWithFrame:CGRectMake(0, 40, 393, 64)];
    [stack addSubview:infoWrapper];

    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *info = [_TtC20NowPlaying_ModesImpl23InformationElementsUnit new];
    info.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 64)];
    [infoWrapper addSubview:info.view];

    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(32, 8, 329, 48)];
    row.spacing = 12;
    UIView *element = [UIView new];
    [element setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [element setContentCompressionResistancePriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIView *addSlot = [UIView new];
    [addSlot.widthAnchor constraintEqualToConstant:48].active = YES;
    UIView *addBtn = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    addBtn.accessibilityIdentifier = @"Components.UI.AddToButton";
    [addSlot addSubview:addBtn];
    [row addArrangedSubview:element];
    [row addArrangedSubview:addSlot];

    UIView *container = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [element addSubview:container];
    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = @"now-playing-title-label";
    title.text = @"Video Track Title";
    title.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *artist = [UILabel new];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    artist.text = @"Artist";
    artist.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:title];
    [container addSubview:artist];
    [NSLayoutConstraint activateConstraints:@[
        [container.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [container.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [container.topAnchor constraintEqualToAnchor:element.topAnchor],
        [container.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
        [title.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [title.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [title.topAnchor constraintEqualToAnchor:container.topAnchor],
        [title.heightAnchor constraintEqualToConstant:28],
        [artist.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [artist.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [artist.topAnchor constraintEqualToAnchor:title.bottomAnchor],
        [artist.heightAnchor constraintEqualToConstant:20],
    ]];
    [info.view addSubview:row];
    [row layoutIfNeeded];

    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(CGRectGetMaxX(row.bounds) - 48, 0, 48, 48);
    [row addSubview:more];

    SGRShownTitleWatch(info.view);

    // 1. Video switch enabled (!SGVideoSwitchHidden()): suppressed in FloatingElementsUnit, 1 title button beside Add.
    FPControl *switchCtrl = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchCtrl.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchCtrl.accessibilityLabel = @"비디오로 전환";
    [floating.view addSubview:switchCtrl];

    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    // Repeated layout passes must keep exactly 1 title button.
    [floating viewDidLayoutSubviews];
    [npv viewDidLayoutSubviews];

    NSArray<UIButton *> *buttons = titleVideoButtonsIn(row);
    check(buttons.count == 1, [NSString stringWithFormat:@"repeated layout leaves exactly 1 title video button (got %lu)", (unsigned long)buttons.count]);
    UIButton *videoBtn = buttons.firstObject;
    check(switchCtrl.superview == floating.view && switchCtrl.alpha == 1 && isSuppressedByMask(switchCtrl),
          @"native switch pill stays attached, keeps authentic alpha=1, and is suppressed via empty 0x0 mask");
    check([videoBtn.accessibilityLabel isEqualToString:@"비디오로 전환"],
          [NSString stringWithFormat:@"title button carries Spotify localized label (got %@)", videoBtn.accessibilityLabel]);
    check(fabs(CGRectGetMaxX(videoBtn.frame) - CGRectGetMinX(addSlot.frame)) <= 0.5,
          [NSString stringWithFormat:@"Star ON: video button (%.1f-%.1f) sits directly left of Add (%.1f)", CGRectGetMinX(videoBtn.frame), CGRectGetMaxX(videoBtn.frame), CGRectGetMinX(addSlot.frame)]);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          [NSString stringWithFormat:@"no video surface -> play.rectangle (got %@)", [videoBtn valueForKey:@"symbolName"]]);
    check(sg_emptyStripHost == npv.view, @"nothing else paints in FloatingElementsUnit -> cover fills strip");

    // Star OFF: addSlot alpha=0 holds more at trailing edge (PlayerMenu.m puts more at addSlot.frame after title layout).
    sg_starAdd = NO;
    addSlot.alpha = 0;
    SGRShownTitleRestyle();
    more.frame = addSlot.frame;
    SGRShownTitleRestyle();
    [floating viewDidLayoutSubviews];
    videoBtn = titleVideoButtonsIn(row).firstObject;
    check(videoBtn && fabs(CGRectGetMaxX(videoBtn.frame) - CGRectGetMinX(more.frame)) <= 0.5,
          [NSString stringWithFormat:@"Star OFF: video button (%.1f-%.1f) sits directly left of ... (%.1f)", CGRectGetMinX(videoBtn.frame), CGRectGetMaxX(videoBtn.frame), CGRectGetMinX(more.frame)]);
    sg_starAdd = YES;
    addSlot.alpha = 1;
    more.frame = CGRectMake(CGRectGetMaxX(row.bounds) - 48, 0, 48, 48);
    SGRShownTitleRestyle();

    // 2. Video surface identity + clipsToBounds/scroll ancestor + cell visibility checks (HR B-04, HR-2).
    SPTVideoSurfaceImpl *wrongSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 100, 393, 220)];
    wrongSurface.identifier = @"now-playing-bar";
    wrongSurface.isAttached = YES;
    [npv.view addSubview:wrongSurface];
    [floating viewDidLayoutSubviews];
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"non-content video surface identifier (now-playing-bar) stays play.rectangle");
    [wrongSurface removeFromSuperview];

    UIScrollView *clipScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 100, 393, 220)];
    clipScroll.clipsToBounds = YES;
    clipScroll.contentSize = CGSizeMake(393, 700);
    [npv.view addSubview:clipScroll];

    _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl *hCell =
        [[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl alloc] initWithFrame:CGRectMake(0, 0, 393, 220)];
    [clipScroll addSubview:hCell];

    SPTVideoSurfaceImpl *contentSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 0, 393, 220)];
    contentSurface.identifier = @"now-playing-view";
    contentSurface.isAttached = NO;
    [hCell addSubview:contentSurface];
    [floating viewDidLayoutSubviews];
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"detached content video surface stays play.rectangle");

    [window layoutIfNeeded];
    [CATransaction flush];
    pumpRunLoop(0.03);
    [CATransaction flush];
    NSUInteger layoutsBeforeHR2 = floating.layoutCount;
    contentSurface.isAttached = YES;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          [NSString stringWithFormat:@"attached visible content video surface (now-playing-view) -> speaker.wave.2 (got %@)", [videoBtn valueForKey:@"symbolName"]]);

    // Scrolled outside its clipsToBounds=YES ancestor via surface frame WITHOUT manual floating layout.
    contentSurface.frame = CGRectMake(0, 300, 393, 220);
    [CATransaction flush];
    pumpRunLoop(0.03);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          [NSString stringWithFormat:@"surface moved outside clipsToBounds ancestor (no floating layout) -> play.rectangle (got %@)", [videoBtn valueForKey:@"symbolName"]]);

    contentSurface.frame = CGRectMake(0, 0, 393, 220);
    [CATransaction flush];
    pumpRunLoop(0.03);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"surface moved back inside clipsToBounds ancestor (no floating layout) -> speaker.wave.2");

    // Clipping ancestor UIScrollView scrolls off-viewport and back WITHOUT changing surface frame or floating layout.
    clipScroll.contentOffset = CGPointMake(0, 300);
    [CATransaction flush];
    pumpRunLoop(0.03);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          [NSString stringWithFormat:@"clipping ancestor scroll off-viewport (no floating layout) -> play.rectangle (got %@)", [videoBtn valueForKey:@"symbolName"]]);

    clipScroll.contentOffset = CGPointZero;
    [CATransaction flush];
    pumpRunLoop(0.03);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"clipping ancestor scroll back on-viewport (no floating layout) -> speaker.wave.2");

    // Enclosing HorizontalVideoCellImpl hidden/alpha transitions WITHOUT floating layout.
    hCell.hidden = YES;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"HorizontalVideoCellImpl hidden=YES (no floating layout) -> play.rectangle");
    hCell.hidden = NO;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"HorizontalVideoCellImpl hidden=NO (no floating layout) -> speaker.wave.2");
    hCell.alpha = 0;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"HorizontalVideoCellImpl alpha=0 (no floating layout) -> play.rectangle");
    hCell.alpha = 1;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"HorizontalVideoCellImpl alpha=1 (no floating layout) -> speaker.wave.2");

    // Enclosing VerticalVideoCellImplementation hidden/alpha transitions WITHOUT floating layout.
    _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation *vCell =
        [[_TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation alloc] initWithFrame:CGRectMake(0, 0, 393, 220)];
    [clipScroll addSubview:vCell];
    [vCell addSubview:contentSurface];
    vCell.hidden = YES;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"VerticalVideoCellImplementation hidden=YES (no floating layout) -> play.rectangle");
    vCell.hidden = NO;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"VerticalVideoCellImplementation hidden=NO (no floating layout) -> speaker.wave.2");
    vCell.alpha = 0;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"VerticalVideoCellImplementation alpha=0 (no floating layout) -> play.rectangle");
    vCell.alpha = 1;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"VerticalVideoCellImplementation alpha=1 (no floating layout) -> speaker.wave.2");

    contentSurface.hidden = YES;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"hidden content video surface reverts to play.rectangle");
    contentSurface.hidden = NO;
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"],
          @"unhidden content video surface returns to speaker.wave.2");
    check(floating.layoutCount == layoutsBeforeHR2,
          [NSString stringWithFormat:@"HR-2 clipping/cell transitions triggered 0 floating layouts (before=%lu after=%lu)",
           (unsigned long)layoutsBeforeHR2, (unsigned long)floating.layoutCount]);
    [contentSurface removeFromSuperview];
    [vCell removeFromSuperview];
    [hCell removeFromSuperview];
    [clipScroll removeFromSuperview];
    // Mutating detached containers after teardown must remain safe (no leaked KVO observers).
    clipScroll.contentOffset = CGPointMake(0, 120);
    hCell.hidden = YES;
    vCell.alpha = 0;
    pumpRunLoop(0.02);
    check([[videoBtn valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"],
          @"removed content video surface reverts to play.rectangle and tears down ancestor watch cleanly");

    // 3. One tap fires current switch control once via SGRFireControl.
    [videoBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchCtrl.fires == 1, [NSString stringWithFormat:@"one tap fires switch control once (got %lu)", (unsigned long)switchCtrl.fires]);

    // 4. Non-target pills (Full Episode, Lyrics switch) are NEVER suppressed and prevent empty-strip fill.
    UIView *coverColumn = [[UIView alloc] initWithFrame:CGRectMake(24, 110, 345, 345)];
    _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *coverTilt =
        [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:CGRectMake(13, 0, 319, 319)];
    UIView *coverArt = [[UIView alloc] initWithFrame:coverTilt.bounds];
    [coverTilt addSubview:coverArt];
    [coverColumn addSubview:coverTilt];
    [npv.view addSubview:coverColumn];
    sg_showingCover = coverArt;

    FPControl *fullEpisode = [[FPControl alloc] initWithFrame:CGRectMake(170, 2, 120, 32)];
    fullEpisode.accessibilityIdentifier = @"nowplaying-npv-entity-segments-full-episode-button";
    [floating.view addSubview:fullEpisode];
    [floating viewDidLayoutSubviews];
    check(fullEpisode.alpha == 1 && isRestoredFromMask(fullEpisode),
          @"Full Episode pill is never suppressed");
    check(sg_emptyStripHost == nil, @"Full Episode painting in strip prevents cover strip fill");
    if (!wantLyricLine) {
        check(sg_reservedSide == 0,
              @"lyric-line OFF with visible non-lyric control and no preview must not reserve full column");
    }
    [fullEpisode removeFromSuperview];

    FPControl *lyricsSwitch = [[FPControl alloc] initWithFrame:CGRectMake(170, 2, 110, 32)];
    lyricsSwitch.accessibilityIdentifier = @"lyrics-npv-switch-button";
    [floating.view addSubview:lyricsSwitch];
    [floating viewDidLayoutSubviews];
    check(lyricsSwitch.alpha == 1 && isRestoredFromMask(lyricsSwitch) && sg_emptyStripHost == nil,
          @"Lyrics switch pill is never suppressed and prevents strip fill");
    if (!wantLyricLine) {
        check(sg_reservedSide == 0,
              @"lyric-line OFF with visible Lyrics switch pill and no preview must not reserve full column");
    }
    [lyricsSwitch removeFromSuperview];

    [floating viewDidLayoutSubviews];
    check(sg_emptyStripHost == npv.view, @"once non-target pills leave, empty strip fills again");
    if (!wantLyricLine) {
        _TtC22Lyrics_NPVContainerKit19LyricsContainerView *preview =
            [[_TtC22Lyrics_NPVContainerKit19LyricsContainerView alloc] initWithFrame:CGRectMake(0, 281, 345, 64)];
        [coverColumn addSubview:preview];
        [floating viewDidLayoutSubviews];
        check(sg_reservedTilt == coverTilt && fabs(sg_reservedSide - 345) < 0.5 &&
              preview.layer.mask != nil && CGRectIsEmpty(preview.layer.mask.bounds) && preview.accessibilityElementsHidden,
              @"lyric-line OFF reclaims hidden lyric-preview room when floating strip is empty");
        [floating.view addSubview:fullEpisode];
        [floating viewDidLayoutSubviews];
        check(sg_reservedSide == 0,
              @"lyric-line OFF does not expand cover over a visible non-lyric floating control even with a preview");
        // R2: overlay fading the floating unit to alpha=0 while lyrics are open must still respect
        // a visible non-lyric control, and removing it must keep full-size cover even while page-open
        // temporarily restores the suppressed switch pill.
        sg_pageOpen = YES;
        sg_overlayFadedView = floating.view;
        floating.view.alpha = 0;
        [floating viewDidLayoutSubviews];
        check(sg_reservedSide == 0,
              @"overlay-faded floating unit still respects visible non-lyric control while lyrics are open");
        [fullEpisode removeFromSuperview];
        [floating viewDidLayoutSubviews];
        check(sg_reservedTilt == coverTilt && fabs(sg_reservedSide - 345) < 0.5,
              @"overlay-faded floating unit keeps 345 pt cover when only page-restored switch pill remains");
        sg_pageOpen = NO;
        sg_overlayFadedView = nil;
        floating.view.alpha = 1;
        [floating viewDidLayoutSubviews];
        check(isSuppressedByMask(switchCtrl) && sg_reservedTilt == coverTilt && fabs(sg_reservedSide - 345) < 0.5,
              @"closing lyrics restores switch suppression and keeps 345 pt cover");
        [preview removeFromSuperview];
        [floating viewDidLayoutSubviews];
        check(sg_reservedSide == 0 && sg_emptyStripHost == npv.view,
              @"removing preview releases reservation and hands empty strip back to SGRPlayerEmptyStripIn");
    }
    sg_showingCover = nil;
    [coverColumn removeFromSuperview];

    // 5. HR B-02: Spotify fading a suppressed pill to alpha=0 alone makes it non-live and preserves alpha=0 on restore.
    videoBtn = titleVideoButtonsIn(row).firstObject;
    switchCtrl.alpha = 0;
    [videoBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchCtrl.fires == 1,
          [NSString stringWithFormat:@"Spotify alpha=0 fade on suppressed pill blocks tap (fires=%lu)", (unsigned long)switchCtrl.fires]);
    check(titleVideoButtonsIn(row).count == 0 && switchCtrl.layer.mask == nil && switchCtrl.alpha == 0 && switchCtrl.userInteractionEnabled,
          @"alpha=0 fade unmounts title button, removes mask, and preserves Spotify alpha=0");
    switchCtrl.alpha = 1;
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"alpha=1 restores switch mounting");

    // HR B-02: Native userInteractionEnabled=NO pill is NOT treated as live / NOT exposed as clickable button.
    FPControl *nonInteractiveSwitch = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    nonInteractiveSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier;
    nonInteractiveSwitch.userInteractionEnabled = NO;
    [switchCtrl removeFromSuperview];
    [floating.view addSubview:nonInteractiveSwitch];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && nonInteractiveSwitch.layer.mask == nil && !nonInteractiveSwitch.userInteractionEnabled,
          @"natively non-interactive switch pill is not suppressed or mounted in title row");
    [nonInteractiveSwitch removeFromSuperview];
    [floating.view addSubview:switchCtrl];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"interactive switch pill mounts cleanly again");

    // 6. HR B-03: Hiding enclosing ancestor above info unit blocks tap and restores live native pill.
    videoBtn = titleVideoButtonsIn(row).firstObject;
    infoWrapper.hidden = YES;
    [videoBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchCtrl.fires == 1,
          [NSString stringWithFormat:@"activating video button while enclosing title ancestor is hidden fires NOTHING (fires=%lu)", (unsigned long)switchCtrl.fires]);
    check(titleVideoButtonsIn(row).count == 0 && isRestoredFromMask(switchCtrl),
          @"hidden enclosing title ancestor unmounts title button and restores native switch pill");
    infoWrapper.hidden = NO;
    SGRShownTitleRestyle();
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"unhiding title ancestor re-mounts video button");

    // Detaching title row restores live native pill immediately via didMoveToWindow.
    [row removeFromSuperview];
    check(isRestoredFromMask(switchCtrl), @"detaching title row immediately restores native switch pill");
    [info.view addSubview:row];
    [row layoutIfNeeded];
    SGRShownTitleRestyle();
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"re-attaching title row re-mounts video button");

    // 7. Reuse / re-identification safety: control reused as Full Episode BEFORE relayout.
    videoBtn = titleVideoButtonsIn(row).firstObject;
    switchCtrl.accessibilityIdentifier = @"nowplaying-npv-entity-segments-full-episode-button";
    [videoBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchCtrl.fires == 1, [NSString stringWithFormat:@"reused pill is NOT fired by stale title button (fires=%lu)", (unsigned long)switchCtrl.fires]);
    check(switchCtrl.alpha == 1 && isRestoredFromMask(switchCtrl),
          @"reused pill immediately regains prior visibility, interaction, and accessibility");
    check(titleVideoButtonsIn(row).count == 0, @"stale title video button unmounts after reuse");

    // Restore switch ID and mount again.
    switchCtrl.accessibilityIdentifier = SGVideoSwitchIdentifier;
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"switch re-mounts when ID is switch again");

    // 8. Detachment / leaving FloatingElementsUnit: stale action fires NOTHING and unmounts.
    videoBtn = titleVideoButtonsIn(row).firstObject;
    [switchCtrl removeFromSuperview];
    [videoBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchCtrl.fires == 1 && titleVideoButtonsIn(row).count == 0,
          @"detached switch is NOT fired and unmounts title button");
    check(switchCtrl.alpha == 1 && isRestoredFromMask(switchCtrl),
          @"detached switch regains prior visibility/interaction");

    [floating.view addSubview:switchCtrl];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"re-attached switch suppresses cleanly");

    // 9. Losing title slot (page open) AND ineligible modes (landscape, iPad two-column) restore native pill when Hide=NO.
    sg_pageOpen = YES;
    SGRShownTitleSlide(88);
    check(titleVideoButtonsIn(row).count == 0 && isRestoredFromMask(switchCtrl),
          @"page open restores native switch pill and removes title button");
    sg_pageOpen = NO;
    SGRShownTitleSlide(0);
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"page close re-mounts title video button");

    // Landscape phone with Hide=NO: restores native pill.
    npv.view.frame = CGRectMake(0, 0, 852, 393);
    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && isRestoredFromMask(switchCtrl),
          @"landscape phone (Hide=NO) restores native switch pill and unmounts title button");
    npv.view.frame = CGRectMake(0, 0, 393, 852);
    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"portrait phone restores suppression");

    // iPad two-column with Hide=NO: restores native pill.
    sg_twoColumns = YES;
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && isRestoredFromMask(switchCtrl),
          @"iPad two-column (Hide=NO) restores native switch pill");
    sg_twoColumns = NO;
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1 && isSuppressedByMask(switchCtrl), @"single column restores suppression");

    // 10. Opus B1: Authoritative Hide setting (SGVideoSwitchHidden() == YES) suppresses switch pill in ALL Redesigned modes
    // (portrait phone, landscape phone, AND iPad two-column), never mounts title button, and only expands strip in eligible portrait.
    sg_hideVideoSwitch = YES;
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && switchCtrl.superview == floating.view && isSuppressedByMask(switchCtrl),
          @"SGVideoSwitchHidden()=YES suppresses switch pill reversibly without mounting title icon");
    check(sg_emptyStripHost == npv.view, @"SGVideoSwitchHidden()=YES in eligible portrait restores full cover strip");

    // Landscape phone with Hide=YES: pill STAYS suppressed (even through alpha=0 -> alpha=1 without relayout).
    npv.view.frame = CGRectMake(0, 0, 852, 393);
    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && isSuppressedByMask(switchCtrl) && sg_emptyStripHost == nil,
          @"SGVideoSwitchHidden()=YES under phone landscape keeps switch pill suppressed with no title icon or strip fill");
    switchCtrl.alpha = 0;
    [floating viewDidLayoutSubviews];
    check(isSuppressedByMask(switchCtrl), @"Hide=YES landscape: alpha=0 during layout keeps switch pill masked & non-interactive");
    switchCtrl.alpha = 1; // Fade back to 1 WITHOUT another layout pass.
    check(isSuppressedByMask(switchCtrl), @"Hide=YES landscape: fading alpha=1 without relayout stays masked & non-interactive");
    npv.view.frame = CGRectMake(0, 0, 393, 852);

    // iPad / two-column with Hide=YES: pill STAYS suppressed (even through alpha=0 / hidden=YES -> restored without relayout).
    window.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPad;
    npv.view.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPad;
    [window updateTraitsIfNeeded];
    [npv.view updateTraitsIfNeeded];
    [row updateTraitsIfNeeded];
    sg_twoColumns = YES;
    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 0 && isSuppressedByMask(switchCtrl) && sg_emptyStripHost == nil,
          @"SGVideoSwitchHidden()=YES under iPad two-column keeps switch pill suppressed with no title icon or strip fill");
    switchCtrl.alpha = 0;
    switchCtrl.hidden = YES;
    [floating viewDidLayoutSubviews];
    check(isSuppressedByMask(switchCtrl), @"Hide=YES iPad two-column: alpha=0 & hidden=YES during layout keeps switch pill masked");
    switchCtrl.hidden = NO;
    switchCtrl.alpha = 1; // Unhide & fade back to 1 WITHOUT another layout pass.
    check(isSuppressedByMask(switchCtrl), @"Hide=YES iPad two-column: unhiding & fading alpha=1 without relayout stays masked & non-interactive");

    window.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    npv.view.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    [window updateTraitsIfNeeded];
    [npv.view updateTraitsIfNeeded];
    [row updateTraitsIfNeeded];
    sg_twoColumns = NO;
    sg_hideVideoSwitch = NO;
    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(titleVideoButtonsIn(row).count == 1, @"SGVideoSwitchHidden()=NO back in portrait mounts title icon again");

    // 11. Regression (a): Video-mode bottom UIStackView WITHOUT id=npv.bottomStackView where "오디오로 전환"
    // appears asynchronously after initial layout — KVO watch reconciles with NO manual floating/npv relayout,
    // under both lyric line OFF and ON (including after lyric clock stops), while covering the player releases watch.
    [stack removeFromSuperview];
    UIStackView *videoBottomStack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 480, 393, 100)];
    videoBottomStack.axis = UILayoutConstraintAxisVertical;
    // Deliberately NO accessibilityIdentifier (not npv.bottomStackView).
    [npv.view addSubview:videoBottomStack];

    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingVideo = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingVideo.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [floatingVideo.view.heightAnchor constraintEqualToConstant:36].active = YES;
    UIView *videoFloatingWrap = [[UIView alloc] initWithFrame:floatingVideo.view.bounds];
    UIView *videoFloatingSlot = [[UIView alloc] initWithFrame:videoFloatingWrap.bounds];
    [videoFloatingWrap addSubview:videoFloatingSlot];
    [floatingVideo.view addSubview:videoFloatingWrap];
    [videoBottomStack addArrangedSubview:floatingVideo.view];

    UIStackView *rowVideo = nil;
    UIView *elementVideo = nil;
    UIButton *moreVideo = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoVideo = makeInfoUnit(@"Video Mode Track", &rowVideo, &elementVideo, &moreVideo);
    infoVideo.view.frame = CGRectMake(0, 40, 393, 64);
    [infoVideo.view.heightAnchor constraintEqualToConstant:64].active = YES;
    [videoBottomStack addArrangedSubview:infoVideo.view];

    SPTVideoSurfaceImpl *videoModeSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 100, 393, 220)];
    videoModeSurface.identifier = @"now-playing-view";
    videoModeSurface.isAttached = YES;
    [npv.view addSubview:videoModeSurface];

    [npv viewDidLayoutSubviews];
    [infoVideo viewDidLayoutSubviews];
    [floatingVideo viewDidLayoutSubviews];
    [window layoutIfNeeded];
    [CATransaction flush];
    pumpRunLoop(0.05);
    [CATransaction flush];
    check(titleVideoButtonsIn(rowVideo).count == 0, @"audio/video without live native switch mounts no title button");
    check(sg_emptyStripHost == nil, @"unnamed video-mode UIStackView does NOT broaden SGRPlayerEmptyStripIn");

    // Insert "오디오로 전환" asynchronously into child slot WITHOUT triggering [floatingVideo viewDidLayoutSubviews] or [npv viewDidLayoutSubviews].
    NSUInteger layoutsBeforeAsync = floatingVideo.layoutCount;
    FPControl *audioSwitchCtrl = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    audioSwitchCtrl.accessibilityIdentifier = SGVideoSwitchIdentifier;
    audioSwitchCtrl.accessibilityLabel = @"오디오로 전환";
    [videoFloatingSlot addSubview:audioSwitchCtrl];
    pumpRunLoop(0.05);

    NSArray<UIButton *> *videoModeBtns = titleVideoButtonsIn(rowVideo);
    check(floatingVideo.layoutCount == layoutsBeforeAsync,
          [NSString stringWithFormat:@"async insertion did NOT trigger FloatingElementsUnit relayout (before=%lu after=%lu)",
           (unsigned long)layoutsBeforeAsync, (unsigned long)floatingVideo.layoutCount]);
    check(videoModeBtns.count == 1 && isSuppressedByMask(audioSwitchCtrl),
          @"video-mode unnamed UIStackView: async '오디오로 전환' mounts 1 title button and masks native pill without relayout");
    check(videoModeBtns.count == 1 && [[videoModeBtns.firstObject valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"]
          && [videoModeBtns.firstObject.accessibilityLabel isEqualToString:@"오디오로 전환"],
          @"video-mode async button shows speaker.wave.2 and carries '오디오로 전환'");
    check(sg_emptyStripHost == nil, @"video-mode unnamed UIStackView still does NOT trigger SGRPlayerEmptyStripIn");

    // Stop the lyric playback clock via queue-sheet coverage (when lyric line is ON) and verify floating watch stays armed.
    UIView *queueCoverSheet = [[UIView alloc] initWithFrame:window.bounds];
    [window addSubview:queueCoverSheet];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRQueueSheetPlacedNotification object:queueCoverSheet];
    if (wantLyricLine) {
        UIView *lyricLineView = nil;
        for (UIView *sub in npv.view.subviews) {
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGRLyricLineView"]) { lyricLineView = sub; break; }
        }
        check(lyricLineView != nil && ![[lyricLineView valueForKey:@"running"] boolValue],
              @"lyric line ON: queue coverage stops SGRLyricLineView clock");
    }
    [audioSwitchCtrl removeFromSuperview];
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(rowVideo).count == 0, @"removing switch pill while lyric clock stopped unmounts title button");

    NSUInteger layoutsBeforeStoppedClock = floatingVideo.layoutCount;
    FPControl *audioSwitchCtrl2 = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    audioSwitchCtrl2.accessibilityIdentifier = SGVideoSwitchIdentifier;
    audioSwitchCtrl2.accessibilityLabel = @"오디오로 전환";
    [videoFloatingSlot addSubview:audioSwitchCtrl2];
    pumpRunLoop(0.05);
    check(floatingVideo.layoutCount == layoutsBeforeStoppedClock
          && titleVideoButtonsIn(rowVideo).count == 1 && isSuppressedByMask(audioSwitchCtrl2),
          @"after lyric clock stops, async '오디오로 전환' still mounts title button and masks pill without relayout");

    // Clear queue sheet coverage.
    [queueCoverSheet removeFromSuperview];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRQueueSheetPlacedNotification object:queueCoverSheet];

    // Covering / disappearing the player MUST release the floating watch and leave a newly arriving
    // hooked Primary switch unmasked even after an intervening host viewDidLayoutSubviews,
    // while reconciling on uncover and preserving detach cleanup while covered.
    [audioSwitchCtrl2 removeFromSuperview];
    pumpRunLoop(0.05);
    [npv viewDidDisappear:NO];
    [npv viewDidLayoutSubviews];
    _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *coveredSwitchCtrl =
        [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    coveredSwitchCtrl.accessibilityIdentifier = SGVideoSwitchIdentifier;
    coveredSwitchCtrl.accessibilityLabel = @"오디오로 전환";
    [videoFloatingSlot addSubview:coveredSwitchCtrl];
    pumpRunLoop(0.05);
    check(isRestoredFromMask(coveredSwitchCtrl) && titleVideoButtonsIn(rowVideo).count == 0,
          @"B-01: player viewDidDisappear + intervening host layout leaves newly attached Primary switch unmasked and unmounted while covered");
    // Uncovering reconciles without requiring another layout pass.
    NSUInteger layoutsBeforeUncover = floatingVideo.layoutCount;
    [npv viewWillAppear:NO];
    pumpRunLoop(0.05);
    check(floatingVideo.layoutCount == layoutsBeforeUncover
          && titleVideoButtonsIn(rowVideo).count == 1 && isSuppressedByMask(coveredSwitchCtrl),
          @"B-01: player viewWillAppear reconciles waiting Primary switch on uncover");
    // Covering then detaching an already-suppressed Primary switch still performs detach cleanup.
    [npv viewDidDisappear:NO];
    [npv viewDidLayoutSubviews];
    [coveredSwitchCtrl removeFromSuperview];
    pumpRunLoop(0.05);
    check(isRestoredFromMask(coveredSwitchCtrl) && titleVideoButtonsIn(rowVideo).count == 0,
          @"B-01: detaching suppressed Primary switch while covered restores mask and clears title button");
    [npv viewWillAppear:NO];
    [npv viewDidLayoutSubviews];
    [floatingVideo viewDidLayoutSubviews];
    [videoModeSurface removeFromSuperview];
    [videoBottomStack removeFromSuperview];

    // 12. Regression (b): Audio -> Video mode-unit swap with retained detached old FloatingElementsUnit /
    // InformationElementsUnit laying out in BOTH orders, plus mismatched-window units.
    sg_trackURI = @"spotify:episode:swap-test";

    UIView *modeContainerA = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    [npv.view addSubview:modeContainerA];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingA = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingA.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [modeContainerA addSubview:floatingA.view];
    FPControl *switchA = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchA.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchA.accessibilityLabel = @"비디오로 전환";
    [floatingA.view addSubview:switchA];
    FPControl *chaptersA = [[FPControl alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
    chaptersA.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    [floatingA.view addSubview:chaptersA];

    UIStackView *rowA = nil;
    UIView *elementA = nil;
    UIButton *moreA = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoA = makeInfoUnit(@"Audio Unit A", &rowA, &elementA, &moreA);
    infoA.view.frame = CGRectMake(0, 40, 393, 64);
    [modeContainerA addSubview:infoA.view];

    [npv viewDidLayoutSubviews];
    [infoA viewDidLayoutSubviews];
    [floatingA viewDidLayoutSubviews];
    check(titleVideoButtonsIn(rowA).count == 1 && sg_menuTitleRow == elementA && sg_chaptersLiveBlock() == chaptersA,
          @"swap setup: Audio mode unit A owns switch, title menu, and chapters");

    // Order 1: Detach A (kept retained in memory!), attach B, lay out B first, then detached A + mismatched window.
    [modeContainerA removeFromSuperview];
    UIView *modeContainerB = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    [npv.view addSubview:modeContainerB];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingB = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingB.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [modeContainerB addSubview:floatingB.view];
    FPControl *switchB = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchB.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchB.accessibilityLabel = @"오디오로 전환";
    [floatingB.view addSubview:switchB];
    FPControl *chaptersB = [[FPControl alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
    chaptersB.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    [floatingB.view addSubview:chaptersB];

    UIStackView *rowB = nil;
    UIView *elementB = nil;
    UIButton *moreB = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoB = makeInfoUnit(@"Video Unit B", &rowB, &elementB, &moreB);
    infoB.view.frame = CGRectMake(0, 40, 393, 64);
    [modeContainerB addSubview:infoB.view];

    [infoB viewDidLayoutSubviews];
    [floatingB viewDidLayoutSubviews];

    // Detached A lays out AFTER B.
    [infoA viewDidLayoutSubviews];
    [floatingA viewDidLayoutSubviews];

    // Mismatched-window unit lays out while sg_host is live.
    UIWindow *otherWindow = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    otherWindow.hidden = NO;
    UIStackView *rowOther = nil;
    UIView *elementOther = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoOther = makeInfoUnit(@"Other Window", &rowOther, &elementOther, nil);
    [otherWindow addSubview:infoOther.view];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingOther = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingOther.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [otherWindow addSubview:floatingOther.view];
    [infoOther viewDidLayoutSubviews];
    [floatingOther viewDidLayoutSubviews];
    otherWindow.hidden = YES;

    check(fp_lyricsInfo() == infoB && fp_lyricsFloating() == floatingB && sg_menuTitleRow == elementB,
          @"swap order 1 (B then detached A & other window): live B keeps info/floating/menu ownership");
    NSArray<UIButton *> *btnsB = titleVideoButtonsIn(rowB);
    check(btnsB.count == 1 && isSuppressedByMask(switchB),
          @"swap order 1: B mounts 1 title button and masks switchB");
    [btnsB.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchB.fires == 1 && switchA.fires == 0,
          [NSString stringWithFormat:@"swap order 1: B's button fires B once and A never (B=%lu A=%lu)",
           (unsigned long)switchB.fires, (unsigned long)switchA.fires]);
    check(sg_chaptersLiveBlock() == chaptersB && isSuppressedByMask(chaptersB) && sg_chaptersFireBlock()
          && chaptersB.fires == 1 && chaptersA.fires == 0,
          @"swap order 1: Chapters stays owned by B and fires B once (A never)");

    // Order 2: Detach B (retained!), attach C, lay out detached B FIRST, then live C.
    [modeContainerB removeFromSuperview];
    UIView *modeContainerC = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    [npv.view addSubview:modeContainerC];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingC = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingC.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [modeContainerC addSubview:floatingC.view];
    FPControl *switchC = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchC.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchC.accessibilityLabel = @"비디오로 전환";
    [floatingC.view addSubview:switchC];
    FPControl *chaptersC = [[FPControl alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
    chaptersC.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    [floatingC.view addSubview:chaptersC];

    UIStackView *rowC = nil;
    UIView *elementC = nil;
    UIButton *moreC = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoC = makeInfoUnit(@"Audio Unit C", &rowC, &elementC, &moreC);
    infoC.view.frame = CGRectMake(0, 40, 393, 64);
    [modeContainerC addSubview:infoC.view];

    // Detached B lays out FIRST.
    [infoB viewDidLayoutSubviews];
    [floatingB viewDidLayoutSubviews];
    // Live C lays out SECOND.
    [infoC viewDidLayoutSubviews];
    [floatingC viewDidLayoutSubviews];

    check(fp_lyricsInfo() == infoC && fp_lyricsFloating() == floatingC && sg_menuTitleRow == elementC,
          @"swap order 2 (detached B then C): live C owns info/floating/menu");
    NSArray<UIButton *> *btnsC = titleVideoButtonsIn(rowC);
    check(btnsC.count == 1 && isSuppressedByMask(switchC),
          @"swap order 2: C mounts 1 title button and masks switchC");
    [btnsC.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchC.fires == 1 && switchB.fires == 1,
          [NSString stringWithFormat:@"swap order 2: C's button fires C once and B stays 1 (C=%lu B=%lu)",
           (unsigned long)switchC.fires, (unsigned long)switchB.fires]);
    check(sg_chaptersLiveBlock() == chaptersC && isSuppressedByMask(chaptersC) && sg_chaptersFireBlock()
          && chaptersC.fires == 1 && chaptersB.fires == 1,
          @"swap order 2: Chapters stays owned by C and fires C once (B unchanged)");

    // Order 3 (HR-1a): Prepared incoming unit pair D laid out off-window, then attached with ZERO post-attachment
    // viewDidLayoutSubviews on either infoD or floatingD.
    UIView *modeContainerD = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingD = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingD.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [modeContainerD addSubview:floatingD.view];
    FPControl *switchD = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchD.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchD.accessibilityLabel = @"오디오로 전환";
    [floatingD.view addSubview:switchD];
    FPControl *chaptersD = [[FPControl alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
    chaptersD.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    [floatingD.view addSubview:chaptersD];

    UIStackView *rowD = nil;
    UIView *elementD = nil;
    UIButton *moreD = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoD = makeInfoUnit(@"Prepared Unit D", &rowD, &elementD, &moreD);
    infoD.view.frame = CGRectMake(0, 40, 393, 64);
    [modeContainerD addSubview:infoD.view];

    // Off-window preparation layouts must NOT steal ownership from live C.
    [infoD viewDidLayoutSubviews];
    [floatingD viewDidLayoutSubviews];
    check(fp_lyricsInfo() == infoC && fp_lyricsFloating() == floatingC && sg_menuTitleRow == elementC,
          @"HR-1a prep: off-window layout of D does not steal ownership from live C");

    NSUInteger floatingDLayoutsBeforeAttach = floatingD.layoutCount;
    [modeContainerC removeFromSuperview];
    [npv.view addSubview:modeContainerD];
    // NO [infoD viewDidLayoutSubviews] and NO [floatingD viewDidLayoutSubviews] after attachment!
    check(floatingD.layoutCount == floatingDLayoutsBeforeAttach,
          @"HR-1a: prepared D had 0 post-attachment floating layouts");
    check(fp_lyricsInfo() == infoD && fp_lyricsFloating() == floatingD && sg_menuTitleRow == elementD,
          @"HR-1a: prepared D acquires info/floating/menu ownership on attachment with no post-attachment layout");
    NSArray<UIButton *> *btnsD = titleVideoButtonsIn(rowD);
    check(btnsD.count == 1 && isSuppressedByMask(switchD) && isRestoredFromMask(switchC),
          @"HR-1a: prepared D mounts 1 title button, masks switchD, and restores detached switchC");
    [btnsD.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchD.fires == 1 && switchC.fires == 1,
          [NSString stringWithFormat:@"HR-1a: D's button fires D once and C stays 1 (D=%lu C=%lu)",
           (unsigned long)switchD.fires, (unsigned long)switchC.fires]);
    check(sg_chaptersLiveBlock() == chaptersD && isSuppressedByMask(chaptersD) && sg_chaptersFireBlock()
          && chaptersD.fires == 1 && chaptersC.fires == 1,
          @"HR-1a: Chapters transfers to prepared D and fires D once");

    // Order 4 (HR-1b / CR-1): Animated swap where incoming E is attached while old D is still in-window,
    // old D lays out LAST while still in-window, and then old D detaches with ZERO post-detach layout on E.
    UIView *modeContainerE = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floatingE = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floatingE.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [modeContainerE addSubview:floatingE.view];
    FPControl *switchE = [[FPControl alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    switchE.accessibilityIdentifier = SGVideoSwitchIdentifier;
    switchE.accessibilityLabel = @"비디오로 전환";
    [floatingE.view addSubview:switchE];
    FPControl *chaptersE = [[FPControl alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
    chaptersE.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    [floatingE.view addSubview:chaptersE];

    UIStackView *rowE = nil;
    UIView *elementE = nil;
    UIButton *moreE = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *infoE = makeInfoUnit(@"Animated Incoming E", &rowE, &elementE, &moreE);
    infoE.view.frame = CGRectMake(0, 40, 393, 64);
    [modeContainerE addSubview:infoE.view];

    [npv.view addSubview:modeContainerE];
    NSUInteger floatingELayoutsBeforeDetach = floatingE.layoutCount;
    // Old D lays out LAST while still attached in window!
    [infoD viewDidLayoutSubviews];
    [floatingD viewDidLayoutSubviews];
    // Now animated swap completes and old D detaches (retained in memory), with NO subsequent layout on E.
    [modeContainerD removeFromSuperview];
    check(floatingE.layoutCount == floatingELayoutsBeforeDetach,
          @"HR-1b: incoming E had 0 post-detach floating layouts");
    check(fp_lyricsInfo() == infoE && fp_lyricsFloating() == floatingE && sg_menuTitleRow == elementE,
          @"HR-1b: live E resolves info/floating/menu ownership after old D lays out last in-window then detaches");
    NSArray<UIButton *> *btnsE = titleVideoButtonsIn(rowE);
    check(btnsE.count == 1 && isSuppressedByMask(switchE) && isRestoredFromMask(switchD) && isRestoredFromMask(chaptersD),
          @"HR-1b: live E mounts 1 title button, masks switchE, and restores detached D pills");
    [btnsE.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchE.fires == 1 && switchD.fires == 1,
          [NSString stringWithFormat:@"HR-1b: E's button fires E once and D stays 1 (E=%lu D=%lu)",
           (unsigned long)switchE.fires, (unsigned long)switchD.fires]);
    check(sg_chaptersLiveBlock() == chaptersE && isSuppressedByMask(chaptersE) && sg_chaptersFireBlock()
          && chaptersE.fires == 1 && chaptersD.fires == 1,
          @"HR-1b: Chapters resolves to live E and fires E once (D unchanged)");

    // Order 5 (HR-1a retained re-attach): Detach E and re-attach retained D with ZERO post-attachment layouts.
    NSUInteger floatingDLayoutsBeforeReattach = floatingD.layoutCount;
    [modeContainerE removeFromSuperview];
    [npv.view addSubview:modeContainerD];
    check(floatingD.layoutCount == floatingDLayoutsBeforeReattach,
          @"HR-1a re-attach: retained D had 0 post-attachment floating layouts");
    check(fp_lyricsInfo() == infoD && fp_lyricsFloating() == floatingD && sg_menuTitleRow == elementD,
          @"HR-1a re-attach: retained D re-acquires info/floating/menu ownership on re-attachment");
    btnsD = titleVideoButtonsIn(rowD);
    check(btnsD.count == 1 && isSuppressedByMask(switchD) && isRestoredFromMask(switchE),
          @"HR-1a re-attach: retained D mounts 1 title button, masks switchD, and restores detached switchE");

    // Re-attach C for section 13 below.
    [modeContainerD removeFromSuperview];
    [npv.view addSubview:modeContainerC];
    check(fp_lyricsInfo() == infoC && fp_lyricsFloating() == floatingC && titleVideoButtonsIn(rowC).count == 1
          && isSuppressedByMask(switchC),
          @"re-attaching retained C restores ownership with no layout before section 13");

    sg_trackURI = nil;

    // 13. Regression (c): Same-row unready -> ready transition with NO floating layout or forced refresh,
    // including when sg_videoSwitchControl was cleared during a transition (hidden->visible AND 0-width->ready).
    rowC.hidden = YES;
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(rowC).count == 0 && isRestoredFromMask(switchC),
          @"unready (row hidden): title button unmounts and native pill restores as accessibility fallback");
    // Simulate transition clearing sg_videoSwitchControl while rowC remains the observed row.
    SGRPlayerTitleSetVideoSwitch(nil, NO, nil);
    rowC.hidden = NO;
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(rowC).count == 1 && isSuppressedByMask(switchC),
          @"same-row hidden->visible with cleared switch mounts title button & masks pill with NO floating layout");

    // Zero-width -> ready width on the same row with cleared switch and NO floating layout.
    rowC.frame = CGRectMake(32, 8, 0, 48);
    [rowC layoutIfNeeded];
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(rowC).count == 0 && isRestoredFromMask(switchC),
          @"unready (row zero-width): title button unmounts and native pill restores");
    SGRPlayerTitleSetVideoSwitch(nil, NO, nil);
    rowC.frame = CGRectMake(32, 8, 329, 48);
    [rowC layoutIfNeeded];
    pumpRunLoop(0.05);
    btnsC = titleVideoButtonsIn(rowC);
    check(btnsC.count == 1 && isSuppressedByMask(switchC),
          @"same-row zero-width->ready with cleared switch mounts title button & masks pill with NO floating layout");
    [btnsC.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(switchC.fires == 2,
          [NSString stringWithFormat:@"title button mounted via readiness edge fires switchC (fires=%lu)", (unsigned long)switchC.fires]);

    // Audio-only track with no native switch mounts no title button.
    [switchC removeFromSuperview];
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(rowC).count == 0,
          @"removing native switch leaves no title button on audio-only track");
    [modeContainerC removeFromSuperview];

    // 14. Gate 3: Subclass-only hook safety on _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary
    // and lyric-line-independent SGPlayerStateObserver registration.
    check(sg_playerStateObservers.allObjects.count >= 1,
          @"strongly retained track-URI SGPlayerStateObserver is registered regardless of HARNESS_LYRIC_LINE");
    {
        Class primaryCls = [_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary class];
        Class baseBtnCls = [_TtCO22NowPlaying_ElementsKit10NowPlaying6Button class];
        _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *probe =
            [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(0, 0, 120, 32)];
        check(object_getClass(probe) == primaryCls,
              @"Gate 3: Primary button keeps exact class without isa swizzling");
        SEL hookedSels[] = {
            @selector(setEnabled:), @selector(setUserInteractionEnabled:),
            @selector(setAccessibilityIdentifier:), @selector(setHidden:),
            @selector(setAlpha:), @selector(layoutSubviews), @selector(didMoveToWindow),
        };
        BOOL allSubclassOnly = YES;
        for (size_t s = 0; s < sizeof(hookedSels) / sizeof(hookedSels[0]); s++) {
            SEL sel = hookedSels[s];
            IMP pIMP = class_getMethodImplementation(primaryCls, sel);
            IMP bIMP = class_getMethodImplementation(baseBtnCls, sel);
            IMP cIMP = class_getMethodImplementation(UIControl.class, sel);
            IMP vIMP = class_getMethodImplementation(UIView.class, sel);
            if (pIMP == bIMP || pIMP == cIMP || pIMP == vIMP) allSubclassOnly = NO;
            if (sel != @selector(setEnabled:) && sel != @selector(layoutSubviews) && bIMP != vIMP) allSubclassOnly = NO;
        }
        check(allSubclassOnly,
              @"Gate 3: Primary hooks are subclass-only without mutating UIView/UIControl/NowPlaying.Button IMPs");
        NSUInteger beforeEn = probe.superEnabledCalls;
        NSUInteger beforeLo = probe.superLayoutCalls;
        probe.enabled = NO;
        probe.enabled = YES;
        [probe layoutSubviews];
        check(probe.superEnabledCalls == beforeEn + 2 && probe.superLayoutCalls == beforeLo + 1,
              @"Gate 3: Primary subclass hooks chain cleanly to superclass IMPs via objc_msgSendSuper");
    }

    // 15. Gate 1: Retained reverse Audio -> Video -> Audio transition with last-write-wins for
    // enabled, userInteractionEnabled, accessibilityIdentifier, hidden, and alpha (0.3 and 0.0),
    // plus reversed URI-vs-binding order — with 0 post-attach unit layouts, 0 menu notifications,
    // 0 surface events, 0 player reopen, and 0 manual refresh.
    UIView *revAudioStack = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    revAudioStack.accessibilityIdentifier = @"npv.bottomStackView";
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *revAudioFloating = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    revAudioFloating.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [revAudioStack addSubview:revAudioFloating.view];
    _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *revAudioSwitch =
        [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    revAudioSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier;
    revAudioSwitch.accessibilityLabel = @"비디오로 전환";
    [revAudioFloating.view addSubview:revAudioSwitch];

    UIStackView *revAudioRow = nil;
    UIView *revAudioElement = nil;
    UIButton *revAudioMore = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *revAudioInfo =
        makeInfoUnit(@"Music Audio Track", &revAudioRow, &revAudioElement, &revAudioMore);
    revAudioInfo.view.frame = CGRectMake(0, 40, 393, 64);
    [revAudioStack addSubview:revAudioInfo.view];
    [npv.view addSubview:revAudioStack];

    fp_publishTrackURI(@"spotify:track:music-audio-initial");
    [npv viewDidLayoutSubviews];
    [revAudioInfo viewDidLayoutSubviews];
    [revAudioFloating viewDidLayoutSubviews];
    pumpRunLoop(0.05);
    check(titleVideoButtonsIn(revAudioRow).count == 1
          && [[titleVideoButtonsIn(revAudioRow).firstObject valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"]
          && isSuppressedByMask(revAudioSwitch) && sg_emptyStripHost == npv.view,
          @"Gate 1 setup: initial Audio mode mounts play.rectangle, masks Primary switch, and fills empty strip");

    // Forward Audio -> Video (Audio unit pair is detached and kept strongly retained).
    UIView *revVideoStack = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *revVideoFloating = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    revVideoFloating.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [revVideoStack addSubview:revVideoFloating.view];
    _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *revVideoSwitch =
        [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
    revVideoSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier;
    revVideoSwitch.accessibilityLabel = @"오디오로 전환";
    [revVideoFloating.view addSubview:revVideoSwitch];

    UIStackView *revVideoRow = nil;
    UIView *revVideoElement = nil;
    UIButton *revVideoMore = nil;
    _TtC20NowPlaying_ModesImpl23InformationElementsUnit *revVideoInfo =
        makeInfoUnit(@"Music Video Track", &revVideoRow, &revVideoElement, &revVideoMore);
    revVideoInfo.view.frame = CGRectMake(0, 40, 393, 64);
    [revVideoStack addSubview:revVideoInfo.view];

    SPTVideoSurfaceImpl *revVideoSurface = [[SPTVideoSurfaceImpl alloc] initWithFrame:CGRectMake(0, 100, 393, 220)];
    revVideoSurface.identifier = @"now-playing-view";
    revVideoSurface.isAttached = YES;

    [revAudioStack removeFromSuperview];
    [npv.view addSubview:revVideoSurface];
    [npv.view addSubview:revVideoStack];
    fp_publishTrackURI(@"spotify:track:music-video-0");
    [revVideoInfo viewDidLayoutSubviews];
    [revVideoFloating viewDidLayoutSubviews];
    pumpRunLoop(0.05);
    NSArray<UIButton *> *revVideoBtns = titleVideoButtonsIn(revVideoRow);
    check(revVideoBtns.count == 1
          && [[revVideoBtns.firstObject valueForKey:@"symbolName"] isEqualToString:@"speaker.wave.2"]
          && [revVideoBtns.firstObject.accessibilityLabel isEqualToString:@"오디오로 전환"]
          && isSuppressedByMask(revVideoSwitch) && isRestoredFromMask(revAudioSwitch),
          @"Gate 1 forward Audio -> Video mounts speaker.wave.2, masks video switch, restores retained audio switch");
    [revVideoBtns.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(revVideoSwitch.fires == 1 && revAudioSwitch.fires == 0,
          @"Gate 1 forward Audio -> Video tap fires video switch once and audio switch never");

    // Reverse Video -> Audio across all unready native switch states:
    // 0: enabled=NO, 1: userInteractionEnabled=NO, 2: accessibilityIdentifier=nil,
    // 3: hidden=YES, 4: alpha=0.3, 5: alpha=0.0.
    NSArray<NSString *> *unreadyNames = @[
        @"enabled=NO", @"userInteractionEnabled=NO", @"accessibilityIdentifier=nil",
        @"hidden=YES", @"alpha=0.3", @"alpha=0.0"
    ];
    for (NSUInteger mode = 0; mode < unreadyNames.count; mode++) {
        NSString *label = unreadyNames[mode];
        if (mode > 0) {
            // Return to active Video mode first.
            [revAudioStack removeFromSuperview];
            revVideoSurface.hidden = NO;
            revVideoSurface.isAttached = YES;
            [npv.view addSubview:revVideoStack];
            fp_publishTrackURI([NSString stringWithFormat:@"spotify:track:music-video-%lu", (unsigned long)mode]);
            pumpRunLoop(0.05);
        }
        // Reset retained Audio switch to clean baseline, then apply the single unready gate while detached.
        revAudioSwitch.enabled = YES;
        revAudioSwitch.userInteractionEnabled = YES;
        revAudioSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier;
        revAudioSwitch.hidden = NO;
        revAudioSwitch.alpha = 1.0;
        switch (mode) {
            case 0: revAudioSwitch.enabled = NO; break;
            case 1: revAudioSwitch.userInteractionEnabled = NO; break;
            case 2: revAudioSwitch.accessibilityIdentifier = nil; break;
            case 3: revAudioSwitch.hidden = YES; break;
            case 4: revAudioSwitch.alpha = 0.3; break;
            case 5: revAudioSwitch.alpha = 0.0; break;
        }

        // Destroy/detach Video units + hide video surface, re-attach retained Audio unit pair.
        revVideoSurface.hidden = YES;
        revVideoSurface.isAttached = NO;
        [revVideoStack removeFromSuperview];
        [npv.view addSubview:revAudioStack];

        NSUInteger layoutsAfterAttach = revAudioFloating.layoutCount;
        NSUInteger infoLayoutsAfterAttach = revAudioInfo.layoutCount;
        NSUInteger audioFiresBefore = revAudioSwitch.fires;
        NSUInteger videoFiresBefore = revVideoSwitch.fires;

        // Deliver Audio track URI change while native switch is STILL unready.
        fp_publishTrackURI([NSString stringWithFormat:@"spotify:track:music-audio-rev-%lu", (unsigned long)mode]);
        pumpRunLoop(0.05);

        check(titleVideoButtonsIn(revAudioRow).count == 0 && revAudioSwitch.layer.mask == nil
              && revAudioFloating.layoutCount == layoutsAfterAttach
              && revAudioInfo.layoutCount == infoLayoutsAfterAttach,
              [NSString stringWithFormat:@"Gate 1 (%@): unready switch + URI change leaves 0 aux button, unmasked native, 0 unit layouts", label]);

        // Now flip ONLY the single native property to make Audio's switch live (no unit layouts, no surface events, no refresh).
        switch (mode) {
            case 0: revAudioSwitch.enabled = YES; break;
            case 1: revAudioSwitch.userInteractionEnabled = YES; break;
            case 2: revAudioSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier; break;
            case 3: revAudioSwitch.hidden = NO; break;
            case 4: revAudioSwitch.alpha = 1.0; break;
            case 5: revAudioSwitch.alpha = 1.0; break;
        }
        pumpRunLoop(0.05);

        NSArray<UIButton *> *audioBtns = titleVideoButtonsIn(revAudioRow);
        check(revAudioFloating.layoutCount == layoutsAfterAttach
              && revAudioInfo.layoutCount == infoLayoutsAfterAttach
              && audioBtns.count == 1
              && [[audioBtns.firstObject valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"]
              && [audioBtns.firstObject.accessibilityLabel isEqualToString:@"비디오로 전환"]
              && isSuppressedByMask(revAudioSwitch)
              && sg_emptyStripHost == npv.view,
              [NSString stringWithFormat:@"Gate 1 (%@): last-write-wins mounts 1 play.rectangle aux button, masks native, fills strip with 0 unit layouts", label]);
        [audioBtns.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
        check(revAudioSwitch.fires == audioFiresBefore + 1 && revVideoSwitch.fires == videoFiresBefore,
              [NSString stringWithFormat:@"Gate 1 (%@): tap forwards once to Audio control and never Video (A=%lu V=%lu)",
               label, (unsigned long)revAudioSwitch.fires, (unsigned long)revVideoSwitch.fires]);
    }

    // Reversed order: native switch becomes live BEFORE Audio track URI publication.
    {
        [revAudioStack removeFromSuperview];
        revVideoSurface.hidden = NO;
        revVideoSurface.isAttached = YES;
        [npv.view addSubview:revVideoStack];
        fp_publishTrackURI(@"spotify:track:music-video-rev-order");
        pumpRunLoop(0.05);

        revAudioSwitch.enabled = NO;
        revVideoSurface.hidden = YES;
        revVideoSurface.isAttached = NO;
        [revVideoStack removeFromSuperview];
        [npv.view addSubview:revAudioStack];
        NSUInteger layoutsBefore = revAudioFloating.layoutCount;
        NSUInteger infoLayoutsBefore = revAudioInfo.layoutCount;
        NSUInteger audioFiresBefore = revAudioSwitch.fires;
        NSUInteger videoFiresBefore = revVideoSwitch.fires;

        // Binding becomes live FIRST (track URI is still Video's).
        revAudioSwitch.enabled = YES;
        pumpRunLoop(0.05);
        // Track URI publishes SECOND.
        fp_publishTrackURI(@"spotify:track:music-audio-rev-order");
        pumpRunLoop(0.05);

        NSArray<UIButton *> *audioBtns = titleVideoButtonsIn(revAudioRow);
        check(revAudioFloating.layoutCount == layoutsBefore
              && revAudioInfo.layoutCount == infoLayoutsBefore
              && audioBtns.count == 1
              && [[audioBtns.firstObject valueForKey:@"symbolName"] isEqualToString:@"play.rectangle"]
              && isSuppressedByMask(revAudioSwitch) && sg_emptyStripHost == npv.view,
              @"Gate 1 reversed order (binding live before URI): mounts 1 play.rectangle aux button, masks native, 0 unit layouts");
        [audioBtns.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
        check(revAudioSwitch.fires == audioFiresBefore + 1 && revVideoSwitch.fires == videoFiresBefore,
              @"Gate 1 reversed order: tap forwards once to Audio control and never Video");
    }

    // B-02: Chapters keeps previous >0.01 alpha threshold (alpha=0.3 stays live & offered in menu)
    // while Audio/Video switch continues rejecting dimmed alpha=0.3.
    {
        _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *chaptersAlphaCtrl =
            [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(164, 2, 110, 32)];
        chaptersAlphaCtrl.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
        chaptersAlphaCtrl.accessibilityLabel = @"Chapters";
        chaptersAlphaCtrl.alpha = 0.0;
        [revAudioFloating.view addSubview:chaptersAlphaCtrl];
        pumpRunLoop(0.05);
        check(sg_chaptersLiveBlock() == nil && chaptersAlphaCtrl.layer.mask == nil,
              @"B-02: Chapters control at alpha=0.0 is not live or suppressed");

        chaptersAlphaCtrl.alpha = 0.3;
        pumpRunLoop(0.05);
        check(sg_chaptersLiveBlock() == chaptersAlphaCtrl && isSuppressedByMask(chaptersAlphaCtrl)
              && fabs(chaptersAlphaCtrl.alpha - 0.3) < 0.001,
              @"B-02: Chapters control at alpha=0.3 stays live, suppressed, and offered in menu");
        check(sg_chaptersFireBlock() && chaptersAlphaCtrl.fires == 1,
              @"B-02: Chapters control at alpha=0.3 fires once through menu provider");

        // Reconciling again must not restore the alpha=0.3 Chapters pill.
        [revAudioFloating viewDidLayoutSubviews];
        check(sg_chaptersLiveBlock() == chaptersAlphaCtrl && isSuppressedByMask(chaptersAlphaCtrl),
              @"B-02: subsequent reconcile keeps alpha=0.3 Chapters suppressed and live");

        chaptersAlphaCtrl.alpha = 0.0;
        pumpRunLoop(0.05);
        check(sg_chaptersLiveBlock() == nil && chaptersAlphaCtrl.layer.mask == nil && chaptersAlphaCtrl.userInteractionEnabled,
              @"B-02: fading Chapters from 0.3 to 0.0 unmounts from menu and restores native pill");
        [chaptersAlphaCtrl removeFromSuperview];
        pumpRunLoop(0.05);
    }

    // 16. Gate 2: External Spotify userInteractionEnabled=NO write while suppressed by Retrine
    // captures latest external intent, clears stale title aux action, and restores with userInteractionEnabled=NO.
    {
        NSUInteger firesBefore = revAudioSwitch.fires;
        UIButton *staleBtn = titleVideoButtonsIn(revAudioRow).firstObject;
        // Immediate tap BEFORE coalesced run-loop drain must NOT fire and must restore with userInteractionEnabled=NO.
        revAudioSwitch.userInteractionEnabled = NO;
        [staleBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
        check(revAudioSwitch.fires == firesBefore
              && titleVideoButtonsIn(revAudioRow).count == 0
              && revAudioSwitch.layer.mask == nil && !revAudioSwitch.userInteractionEnabled
              && !revAudioSwitch.accessibilityElementsHidden,
              @"Gate 2 (sync tap): external userInteractionEnabled=NO while suppressed blocks stale tap and restores with NO");

        // Re-enable -> re-mounts cleanly.
        revAudioSwitch.userInteractionEnabled = YES;
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(revAudioRow).count == 1 && isSuppressedByMask(revAudioSwitch),
              @"Gate 2: external userInteractionEnabled=YES re-mounts and suppresses Primary switch");

        // Async coalesced path (NO tap): external userInteractionEnabled=NO unmounts and restores with NO.
        revAudioSwitch.userInteractionEnabled = NO;
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(revAudioRow).count == 0
              && revAudioSwitch.layer.mask == nil && !revAudioSwitch.userInteractionEnabled
              && !revAudioSwitch.accessibilityElementsHidden,
              @"Gate 2 (async reconcile): external userInteractionEnabled=NO unmounts aux button and restores with NO");

        // Hide policy interaction: external userInteractionEnabled=NO while hidden stays preserved on later restore.
        revAudioSwitch.userInteractionEnabled = YES;
        pumpRunLoop(0.05);
        sg_hideVideoSwitch = YES;
        [revAudioFloating viewDidLayoutSubviews];
        check(titleVideoButtonsIn(revAudioRow).count == 0 && isSuppressedByMask(revAudioSwitch),
              @"Gate 2 (Hide=YES): switch suppressed under Hide policy");
        revAudioSwitch.userInteractionEnabled = NO;
        pumpRunLoop(0.05);
        sg_hideVideoSwitch = NO;
        [revAudioFloating viewDidLayoutSubviews];
        check(titleVideoButtonsIn(revAudioRow).count == 0
              && revAudioSwitch.layer.mask == nil && !revAudioSwitch.userInteractionEnabled,
              @"Gate 2 (Hide=YES -> NO): external userInteractionEnabled=NO intent preserved on restore");

        revAudioSwitch.userInteractionEnabled = YES;
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(revAudioRow).count == 1 && isSuppressedByMask(revAudioSwitch),
              @"Gate 2 cleanup: Primary switch live and mounted again");
    }

    // 17. Lifecycle fallback (viewDidDisappear: not proof of detachment) & PlayerTitle.x undelivered readiness edge.
    {
        // Still-attached viewDidDisappear: must NOT falsely drop ownership.
        [revAudioFloating viewDidDisappear:NO];
        [revAudioInfo viewDidDisappear:NO];
        pumpRunLoop(0.05);
        check(fp_lyricsFloating() == revAudioFloating && fp_lyricsInfo() == revAudioInfo
              && titleVideoButtonsIn(revAudioRow).count == 1 && isSuppressedByMask(revAudioSwitch),
              @"Req 3: viewDidDisappear: on still-attached units does not falsely clear ownership");

        // PlayerTitle.x undelivered readiness edge inside sg_inVideoSet:
        // Hide row so sg_lastVideoSlotReady becomes NO, then unhide and call SGRPlayerTitleSetVideoSwitch(nil, NO, nil)
        // synchronously BEFORE placeSoon drains, so the NO -> YES readiness edge fires inside sg_inVideoSet == YES.
        revAudioRow.hidden = YES;
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(revAudioRow).count == 0 && isRestoredFromMask(revAudioSwitch),
              @"Req 4 setup: hiding row unmounts title button and restores switch");
        NSUInteger layoutsBeforeEdge = revAudioFloating.layoutCount;
        revAudioRow.hidden = NO;
        SGRPlayerTitleSetVideoSwitch(nil, NO, nil);
        pumpRunLoop(0.05);
        check(revAudioFloating.layoutCount == layoutsBeforeEdge
              && titleVideoButtonsIn(revAudioRow).count == 1 && isSuppressedByMask(revAudioSwitch),
              @"Req 4: readiness edge observed inside sg_inVideoSet is preserved and delivered after unwind with 0 layouts");
    }

    [revVideoSurface removeFromSuperview];
    [revAudioStack removeFromSuperview];
    fp_publishTrackURI(nil);

    // 18. Container-hierarchy covered-host lifecycle: NPVScrollViewController + headerA/headerB re-parenting
    // of the same NowPlayingViewController, genuine cover + owner-only recovery, delayed attachment fallback,
    // unknown owner fallback, and cancelled dismissal ordering.
    {
        [npv.view removeFromSuperview];
        window.hidden = YES;

        UIWindow *containerWindow = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        FPManualContainerVC *containerRoot = [FPManualContainerVC new];
        containerRoot.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        containerWindow.rootViewController = containerRoot;
        containerWindow.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
        containerWindow.hidden = NO;

        _TtC21NowPlaying_ScrollImpl23NPVScrollViewController *owner = [_TtC21NowPlaying_ScrollImpl23NPVScrollViewController new];
        owner.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        [containerRoot addChildViewController:owner];
        [containerRoot.view addSubview:owner.view];
        [owner didMoveToParentViewController:containerRoot];

        FPManualContainerVC *headerA = [FPManualContainerVC new];
        headerA.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        FPManualContainerVC *headerB = [FPManualContainerVC new];
        headerB.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        [owner addChildViewController:headerA];
        [owner.view addSubview:headerA.view];
        [headerA didMoveToParentViewController:owner];

        _TtC19NowPlaying_ViewImpl24NowPlayingViewController *containedNpv = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
        containedNpv.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        containedNpv.view.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
        [headerA addChildViewController:containedNpv];
        [headerA.view addSubview:containedNpv.view];
        [containedNpv didMoveToParentViewController:headerA];

        UIView *containedStack = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
        containedStack.accessibilityIdentifier = @"npv.bottomStackView";
        [containedNpv.view addSubview:containedStack];

        _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *containedFloating = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
        containedFloating.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
        [containedStack addSubview:containedFloating.view];

        UIStackView *containedRow = nil;
        UIView *containedElement = nil;
        UIButton *containedMore = nil;
        _TtC20NowPlaying_ModesImpl23InformationElementsUnit *containedInfo =
            makeInfoUnit(@"Contained Audio/Video Track", &containedRow, &containedElement, &containedMore);
        containedInfo.view.frame = CGRectMake(0, 40, 393, 64);
        [containedStack addSubview:containedInfo.view];

        _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *containedSwitch =
            [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
        containedSwitch.accessibilityIdentifier = SGVideoSwitchIdentifier;
        containedSwitch.accessibilityLabel = @"비디오로 전환";
        [containedFloating.view addSubview:containedSwitch];

        [containedNpv viewDidLayoutSubviews];
        [containedInfo viewDidLayoutSubviews];
        [containedFloating viewDidLayoutSubviews];
        pumpRunLoop(0.05);

        UIView *(^findLyricLine)(void) = ^UIView *{
            for (UIView *sub in containedNpv.view.subviews) {
                if ([NSStringFromClass(sub.class) isEqualToString:@"SGRLyricLineView"]) return sub;
            }
            return nil;
        };

        UIView *containedLine = findLyricLine();
        check(titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(containedSwitch)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container setup: contained NPV mounts 1 title button, masks switch, and lyric line is uncovered");

        // Unknown/unset owner visibility (before owner viewWillAppear:) falls back to cover path.
        [containedNpv viewDidDisappear:NO];
        [containedNpv viewDidLayoutSubviews];
        pumpRunLoop(0.05);
        check(isRestoredFromMask(containedSwitch) && titleVideoButtonsIn(containedRow).count == 0
              && (!wantLyricLine || [[containedLine valueForKey:@"playerCovered"] boolValue]),
              @"container unknown owner: unset owner visibility falls back to cover bookkeeping");

        // Establish positive owner visibility and recover via owner viewWillAppear: alone.
        [owner viewWillAppear:NO];
        [owner viewDidAppear:NO];
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(containedSwitch)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container owner appear: establishes positive owner visibility and recovers covered host");

        // Audio -> Music Video (headerA -> headerB) with late [containedNpv viewDidDisappear:NO] after reattachment.
        [owner addChildViewController:headerB];
        [owner.view addSubview:headerB.view];
        [headerB didMoveToParentViewController:owner];
        [containedNpv willMoveToParentViewController:nil];
        [containedNpv.view removeFromSuperview];
        [containedNpv removeFromParentViewController];
        [headerB addChildViewController:containedNpv];
        [headerB.view addSubview:containedNpv.view];
        [containedNpv didMoveToParentViewController:headerB];
        [headerA willMoveToParentViewController:nil];
        [headerA.view removeFromSuperview];
        [headerA removeFromParentViewController];
        [containedNpv viewDidDisappear:NO];
        pumpRunLoop(0.05);
        containedLine = findLyricLine();
        check(titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(containedSwitch)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container swap (headerA -> headerB): late child viewDidDisappear: under visible owner keeps button mounted, switch masked, and playerCovered=NO");

        // Music Video -> Audio (headerB -> headerA) with late [containedNpv viewDidDisappear:NO] after reattachment.
        [owner addChildViewController:headerA];
        [owner.view addSubview:headerA.view];
        [headerA didMoveToParentViewController:owner];
        [containedNpv willMoveToParentViewController:nil];
        [containedNpv.view removeFromSuperview];
        [containedNpv removeFromParentViewController];
        [headerA addChildViewController:containedNpv];
        [headerA.view addSubview:containedNpv.view];
        [containedNpv didMoveToParentViewController:headerA];
        [headerB willMoveToParentViewController:nil];
        [headerB.view removeFromSuperview];
        [headerB removeFromParentViewController];
        [containedNpv viewDidDisappear:NO];
        pumpRunLoop(0.05);
        containedLine = findLyricLine();
        check(titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(containedSwitch)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container swap (headerB -> headerA): late child viewDidDisappear: under visible owner keeps button mounted, switch masked, and playerCovered=NO");

        // Genuine cover: owner viewWillDisappear: -> child viewDidDisappear: -> intervening layout ->
        // newly attached Primary stays unmasked/unmounted, then owner viewWillAppear: alone recovers without child callback or layout.
        [containedSwitch removeFromSuperview];
        pumpRunLoop(0.05);
        [owner viewWillDisappear:NO];
        [containedNpv viewDidDisappear:NO];
        [containedNpv viewDidLayoutSubviews];
        _TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary *waitingPrimary =
            [[_TtCCO22NowPlaying_ElementsKit10NowPlaying6Button7Primary alloc] initWithFrame:CGRectMake(24, 2, 132, 32)];
        waitingPrimary.accessibilityIdentifier = SGVideoSwitchIdentifier;
        waitingPrimary.accessibilityLabel = @"오디오로 전환";
        [containedFloating.view addSubview:waitingPrimary];
        pumpRunLoop(0.05);
        check(isRestoredFromMask(waitingPrimary) && titleVideoButtonsIn(containedRow).count == 0
              && (!wantLyricLine || [[containedLine valueForKey:@"playerCovered"] boolValue]),
              @"container genuine cover: owner viewWillDisappear + child viewDidDisappear + layout leaves newly attached Primary unmasked and unmounted");

        NSUInteger layoutsBeforeOwnerReturn = containedFloating.layoutCount;
        NSUInteger childWillAppearsBeforeOwnerReturn = containedNpv.willAppearCount;
        [owner viewWillAppear:NO];
        pumpRunLoop(0.05);
        check(containedFloating.layoutCount == layoutsBeforeOwnerReturn
              && containedNpv.willAppearCount == childWillAppearsBeforeOwnerReturn
              && titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(waitingPrimary)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container genuine cover recovery: owner viewWillAppear: alone reconciles waiting Primary and clears playerCovered with 0 child viewWillAppear/layouts");

        // Delayed attachment fallback (no intervening layout, so lyricLine=0 keeps sg_host == nil):
        // owner viewWillAppear: runs before window reattachment, then viewDidAppear: recovers via sg_coveredHost/sg_host.
        [owner viewWillDisappear:NO];
        [containedNpv viewDidDisappear:NO];
        pumpRunLoop(0.05);
        check(wantLyricLine
              ? [[containedLine valueForKey:@"playerCovered"] boolValue]
              : (isRestoredFromMask(waitingPrimary) && titleVideoButtonsIn(containedRow).count == 0),
              @"container delayed-attach cover: genuine cover latches covered state");
        [owner.view removeFromSuperview];
        [owner viewWillAppear:NO];
        [containerRoot.view addSubview:owner.view];
        pumpRunLoop(0.05);
        check(isRestoredFromMask(waitingPrimary) && titleVideoButtonsIn(containedRow).count == 0
              && (!wantLyricLine || [[containedLine valueForKey:@"playerCovered"] boolValue]),
              @"container delayed-attach pre-didAppear: host stays covered across detached viewWillAppear: until viewDidAppear:");
        NSUInteger layoutsBeforeDidAppear = containedFloating.layoutCount;
        NSUInteger childWillAppearsBeforeDidAppear = containedNpv.willAppearCount;
        [owner viewDidAppear:NO];
        pumpRunLoop(0.05);
        check(containedFloating.layoutCount == layoutsBeforeDidAppear
              && containedNpv.willAppearCount == childWillAppearsBeforeDidAppear
              && titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(waitingPrimary)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container delayed-attach recovery: owner viewDidAppear: reconciles covered descendant after reattachment with 0 child viewWillAppear/layouts");

        // Detach BEFORE child viewDidDisappear: (e.g. fullscreen cover / tab switch removing host from window first):
        // owner-only return must recover the reattached host in both orderings (viewWillAppear: after attach,
        // and viewWillAppear: before attach + viewDidAppear: after attach) without child appearance or layout.
        [owner viewWillDisappear:NO];
        [owner.view removeFromSuperview];
        [containedNpv viewDidDisappear:NO];
        [containerRoot.view addSubview:owner.view];
        pumpRunLoop(0.05);
        check(isRestoredFromMask(waitingPrimary) && titleVideoButtonsIn(containedRow).count == 0
              && (!wantLyricLine || [[containedLine valueForKey:@"playerCovered"] boolValue]),
              @"container detach-before-disappear pre-return: reattached host stays uncovered-pending until owner appears");
        NSUInteger layoutsBeforeDetachedWillAppear = containedFloating.layoutCount;
        NSUInteger childWillAppearsBeforeDetachedWillAppear = containedNpv.willAppearCount;
        [owner viewWillAppear:NO];
        pumpRunLoop(0.05);
        check(containedFloating.layoutCount == layoutsBeforeDetachedWillAppear
              && containedNpv.willAppearCount == childWillAppearsBeforeDetachedWillAppear
              && titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(waitingPrimary)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container detach-before-disappear recovery (owner viewWillAppear:): mounts title button and masks Primary with 0 child viewWillAppear/layouts");

        [owner viewWillDisappear:NO];
        [owner.view removeFromSuperview];
        [containedNpv viewDidDisappear:NO];
        [owner viewWillAppear:NO];
        [containerRoot.view addSubview:owner.view];
        pumpRunLoop(0.05);
        check(isRestoredFromMask(waitingPrimary) && titleVideoButtonsIn(containedRow).count == 0
              && (!wantLyricLine || [[containedLine valueForKey:@"playerCovered"] boolValue]),
              @"container detach-before-disappear pre-didAppear: host stays unrecovered across detached viewWillAppear: until viewDidAppear:");
        NSUInteger layoutsBeforeDetachedDidAppear = containedFloating.layoutCount;
        NSUInteger childWillAppearsBeforeDetachedDidAppear = containedNpv.willAppearCount;
        [owner viewDidAppear:NO];
        pumpRunLoop(0.05);
        check(containedFloating.layoutCount == layoutsBeforeDetachedDidAppear
              && containedNpv.willAppearCount == childWillAppearsBeforeDetachedDidAppear
              && titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(waitingPrimary)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container detach-before-disappear recovery (owner viewDidAppear:): mounts title button and masks Primary with 0 child viewWillAppear/layouts");

        // Cancelled dismissal ordering: owner viewWillDisappear: -> owner viewWillAppear:/viewDidAppear:
        // without completed disappearance; subsequent stale child viewDidDisappear: while attached must NOT latch cover.
        [owner viewWillDisappear:NO];
        [owner viewWillAppear:NO];
        [owner viewDidAppear:NO];
        [containedNpv viewDidDisappear:NO];
        pumpRunLoop(0.05);
        check(titleVideoButtonsIn(containedRow).count == 1 && isSuppressedByMask(waitingPrimary)
              && (!wantLyricLine || (containedLine != nil && ![[containedLine valueForKey:@"playerCovered"] boolValue])),
              @"container cancelled dismissal: stale child viewDidDisappear: after owner return does not latch cover");

        [owner willMoveToParentViewController:nil];
        [owner.view removeFromSuperview];
        [owner removeFromParentViewController];
        containerWindow.hidden = YES;
    }

    printf("floating-pills checks (lyricLine=%d): %d of %d right -- %s\n", wantLyricLine, checked - failed, checked, failed ? "FAIL" : "PASS");
    fflush(stdout);
    exit(failed ? 1 : 0);
}

@interface FloatingCheckApp : UIResponder <UIApplicationDelegate>
@end
@implementation FloatingCheckApp
- (void)startChecks { runChecks(); }
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    [self performSelector:@selector(startChecks) withObject:nil afterDelay:0];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(FloatingCheckApp.class)); }
}
