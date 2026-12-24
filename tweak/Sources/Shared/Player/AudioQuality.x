// The audio quality badge and its details (AudioQuality.h). No hooks: the looks place the badge, and the player's
// reports come through PlayerState.x.
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "AudioQuality.h"
#import "PlayerEvents.h"
#import "PlayerState.h"
#import "Shared/AudioSources/SGPlaybackQuality.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/AudioSources/SGAddonDiagnostics.h"
#import "Shared/AudioSources/SGLosslessIcon.h"

// The Music app's badge: semibold caption type in a capsule, a glyph before Lossless (before every tier in the redesign).
static const CGFloat kFontSize = 11, kFontMax = 15, kPadX = 7, kPadY = 2, kGlyphGap = 3;
// The redesign's, measured on the Music app's player (iOS 26, 3x): regular type in a rounded rectangle 18.3 pt tall
// with 4.6 pt corners, lit by adding light to what is behind it: 17 of 255 for the fill, 107 more for the ink.
// Increase Contrast draws it over the backdrop in the label colors instead, as the native look's.
// The ink is lifted from 107 to 0.40 (102 of 255), the same as the times' (SGRRestyle.m), and the type from regular to
// semibold, the times' too: the two read alike. Over a light backdrop the redesign raises both again, and draws them
// plain where plusL cannot see what is behind (SGAudioQualitySetRedesignedInk).
static const CGFloat kRedesignPadY = 2.6, kRedesignCornerShare = 0.25, kRedesignFillLight = 17 / 255.0, kRedesignInkLight = 0.40;
// Kept clear between the badge and either time, and around the badge for a finger.
static const CGFloat kShineLightBackdrop = 0.50;
static const CGFloat kTimeGap = 8, kTouchOutset = 4;
static const NSTimeInterval kFade = 0.25;
static const CGFloat kPanelWidth = 280, kPanelMargin = 16, kPanelRowGap = 10;
// The redesign's summary: the glyph over the tier, its rate under it, then the sentence and the footnote.
static const CGFloat kSummaryGlyphSize = 28, kSummaryMarginX = 20, kSummaryMarginY = 18;
static const CGFloat kSummaryGlyphGap = 8, kSummaryRateGap = 2, kSummaryTextGap = 12, kSummaryFootGap = 10;
// With Clear glass and no chosen tint, the redesign's details are tinted black so their white text reads
// (issues #82, #83): more over a backdrop this light or lighter (0 black, 1 white), more again under Increase Contrast.
// The system's popover glass, tried light over a light cover, came out an opaque white card. Over a white wall (0.92)
// clear glass alone lifts it to 255 of 255 and 0.48 brings it to about 145, under which the bold white title keeps
// 3:1 and the wall still shows; over a dark one 0.22 (iOS 26.5 simulator).
static const CGFloat kPanelLightBackdrop = 0.6;
static const CGFloat kPanelTintDark = 0.22, kPanelTintLight = 0.48, kPanelTintContrast = 0.55;
static const CGFloat kPanelCorner = 26;
// With no arrow the details stand this far off the badge.
static const CGFloat kPanelSourceGap = 6;

// What the badge shows for the song playing, all zero while it shows nothing.
typedef struct {
    SGAudioTier tier;
    SGAudioSource source;
    long long playingHz, hardwareHz;
    BOOL resampled;
} SGQualityShown;

static BOOL sg_on;
static BOOL sg_inactive;
static BOOL sg_presentationDirty;
static SGQualityShown sg_shown;
// The track sg_shown is for, nil while it shows nothing.
static NSString *sg_shownTrack;
static NSDictionary *sg_measuredFacts;
// The duration units register even when there is nothing to show yet.
static NSHashTable<UIView *> *sg_units;
static NSHashTable<UIView *> *sg_badges;
static NSString *sg_loggedFacts;
static char kBadgeKey, kTakeKey, kRemainingKey, kTakeLabelKey, kRedesignedTimesDropKey;
static NSTimer *sg_renderWatch;

static void checkDetails(void);
static void placeBadge(UIView *unit, BOOL redesigned, CGFloat timesDrop);

static BOOL qualityAppIsActive(void) {
    UIApplication *app = UIApplication.sharedApplication;
    return !sg_inactive && (!app || app.applicationState == UIApplicationStateActive);
}

static void flushQualityPresentation(void) {
    if (!sg_presentationDirty || !qualityAppIsActive()) return;
    sg_presentationDirty = NO;
    checkDetails();
    for (UIView *unit in sg_units.allObjects)
        if (unit.window) [unit setNeedsLayout];
}

static void ensureQualityActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
                sg_inactive = !active;
                if (active) flushQualityPresentation();
            }];
        }
    });
}

static BOOL sameShown(SGQualityShown a, SGQualityShown b) {
    return a.tier == b.tier && a.source == b.source && a.playingHz == b.playingHz && a.hardwareHz == b.hardwareHz
        && a.resampled == b.resampled;
}

#pragma mark - Spotify's report

static long long integerIn(id object, NSString *key) {
    if (![object respondsToSelector:NSSelectorFromString(key)]) return 0;
    id value = [object valueForKey:key];
    return [value isKindOfClass:NSNumber.class] ? [value longLongValue] : 0;
}

// Every field of the report once per change, so the values a song really plays at are in the log.
static void logFacts(NSString *uri, id quality) {
    NSMutableArray<NSString *> *facts = [NSMutableArray arrayWithObject:uri ?: @"no track"];
    for (NSString *key in @[@"bitrateLevel", @"hifiStatus", @"strategy", @"fileOrigin", @"playingSampleRateHz",
                            @"hardwareSampleRateHz", @"isResampled", @"qualityRestrictionReason"]) {
        id value = [quality respondsToSelector:NSSelectorFromString(key)] ? [quality valueForKey:key] : nil;
        [facts addObject:[NSString stringWithFormat:@"%@ %@", key, value ?: @"-"]];
    }
    NSString *line = [facts componentsJoinedByString:@", "];
    if ([line isEqualToString:sg_loggedFacts]) return;
    sg_loggedFacts = line;
    SGLog(@"audio quality: %@", line);
}

static void update(SPTPlayerState *state) {
    SGQualityShown shown = {0};
    NSDictionary *facts = sg_on && state ? SGPlaybackQualityInfo() : nil;
    NSString *track = nil;
    if (sg_on && state) {
        id quality = [state respondsToSelector:NSSelectorFromString(@"playbackQuality")] ? [state valueForKey:@"playbackQuality"] : nil;
        NSString *uri = SGURIString(state.track.URI);
        logFacts(uri, quality);
        BOOL redesigned = SGRedesignedUI();
        BOOL local = SGPlayerPlaybackIsLocal() || (redesigned && !SGPlayerPlaybackIsRemote());
        shown.tier = SGAudioTierShown(YES, local, uri, integerIn(quality, @"bitrateLevel"));
        if (redesigned && local && [uri hasPrefix:@"spotify:track:"]) {
            // Only frames actually rendered by the replacement engine establish an addon tier.
            if ([facts[@"external"] boolValue]) {
                shown.tier = [facts[@"label"] isEqualToString:@"고해상도 무손실"]
                    ? SGAudioTierLossless24 : SGAudioTierLossless;
            } else if (shown.tier == SGAudioTierNone) {
                shown.tier = SGAudioTierUnreported;
            }
        }
        if (shown.tier != SGAudioTierNone) {
            track = uri;
            shown.source = SGAudioSourceForStrategy(integerIn(quality, @"strategy"));
            shown.playingHz = integerIn(quality, @"playingSampleRateHz");
            shown.hardwareHz = integerIn(quality, @"hardwareSampleRateHz");
            shown.resampled = integerIn(quality, @"isResampled") != 0;
        }
    }
    BOOL sameFacts = facts == sg_measuredFacts || [facts isEqual:sg_measuredFacts];
    sg_measuredFacts = facts;
    if (sameFacts && sameShown(shown, sg_shown) && (track == sg_shownTrack || [track isEqualToString:sg_shownTrack])) return;
    sg_shown = shown;
    sg_shownTrack = [track copy];
    sg_presentationDirty = YES;
    if (!qualityAppIsActive()) return;
    sg_presentationDirty = NO;
    checkDetails();
    for (UIView *unit in sg_units.allObjects) {
        NSNumber *drop = objc_getAssociatedObject(unit, &kRedesignedTimesDropKey);
        if (drop && unit.window) placeBadge(unit, YES, drop.doubleValue);
        else [unit setNeedsLayout];
    }
}

static void hideBadge(UIView *badge);

#import "Shared/AutoMix/SGTransitionActivity.h"
static SGAudioQualityTransitionStatus sg_status;

void SGAudioQualitySettingChanged(void) {
    BOOL on = SGFlag(SGKeyPlayerAudioQuality, SGRedesignedUI());
    if (on == sg_on) return;
    sg_on = on;
    update(SGPlayerState());
    if (!on && !sg_status)
        for (UIView *badge in sg_badges.allObjects) hideBadge(badge);
    if (!on) { [sg_renderWatch invalidate]; sg_renderWatch = nil; }
}

@interface SGAudioQualityWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGAudioQualityWatcher
- (void)playerStateDidReport:(SPTPlayerState *)state {
    update(state);
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
}
@end

#pragma mark - the details

static NSString *yesNo(BOOL yes) {
    return yes ? SGL(@"player.audio_quality.yes", @"Yes") : SGL(@"player.audio_quality.no", @"No");
}

// How dark the clear glass under the redesign's details is tinted for a backdrop `lightness` light (-1 unread).
static CGFloat panelTint(CGFloat lightness, BOOL contrast) {
    if (contrast) return kPanelTintContrast;
    return lightness >= kPanelLightBackdrop ? kPanelTintLight : kPanelTintDark;
}

// The tint for the details being presented: the popover makes its background view itself, so it is handed over here.
static CGFloat sg_panelTint = kPanelTintDark;
static UIVisualEffect *(*sg_makePanelGlass)(void);
static BOOL sg_clearMaterial;

void SGAudioQualitySetRedesignedGlass(UIVisualEffect *(*makeEffect)(void), BOOL clearMaterial) {
    sg_makePanelGlass = makeEffect;
    sg_clearMaterial = clearMaterial;
}

// The redesign's details on the listener's glass, rounded and with no arrow, dark whatever the system's style. The
// system's popover draws its chrome as a SwiftUI host (_UIPopoverGlassBackground) a background view of the
// mod's replaces. The popover's shadows, which clear glass would show as a black smudge across its middle, are taken
// off (iOS 26.5 simulator).
@interface SGAudioQualityGlassBackground : UIPopoverBackgroundView
@property (class, nonatomic, readonly) BOOL available;
@end

@implementation SGAudioQualityGlassBackground {
    UIVisualEffectView *_glass;
    CGFloat _arrowOffset;
    UIPopoverArrowDirection _arrowDirection;
}

+ (BOOL)available {
    if (@available(iOS 26.0, *)) return NSClassFromString(@"UIGlassEffect") != nil;
    return NO;
}

+ (CGFloat)arrowBase { return 0; }
+ (CGFloat)arrowHeight { return 0; }
+ (UIEdgeInsets)contentViewInsets { return UIEdgeInsetsZero; }
+ (BOOL)wantsDefaultContentAppearance { return NO; }
- (CGFloat)arrowOffset { return _arrowOffset; }
- (void)setArrowOffset:(CGFloat)arrowOffset { _arrowOffset = arrowOffset; }
- (UIPopoverArrowDirection)arrowDirection { return _arrowDirection; }
- (void)setArrowDirection:(UIPopoverArrowDirection)arrowDirection { _arrowDirection = arrowDirection; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.backgroundColor = UIColor.clearColor;
    UIVisualEffect *effect = nil;
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *glass = (UIGlassEffect *)sg_makePanelGlass();
        glass.interactive = NO;
        if (sg_clearMaterial && !glass.tintColor) glass.tintColor = [UIColor colorWithWhite:0 alpha:sg_panelTint];
        effect = glass;
    }
    _glass = [[UIVisualEffectView alloc] initWithEffect:effect];
    _glass.userInteractionEnabled = NO;
    _glass.frame = self.bounds;
    _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    SGShapeGlass(_glass, kPanelCorner, NO);
    [self addSubview:_glass];
    return self;
}

// The popover gives this view a shadow of its own as it presents and lays a rounded one beside it, both of which
// would darken the glass from behind: they are taken off on every layout.
- (void)fadeShadow {
    self.layer.shadowOpacity = 0;
    for (UIView *sibling in self.superview.subviews) {
        if (sibling != self && [NSStringFromClass(sibling.class) containsString:@"Shadow"]) sibling.alpha = 0;
    }
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    [self fadeShadow];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self fadeShadow];
}
@end

// The details follow the song they were opened for while it plays (a rate Spotify reports late fills in) and are
// dismissed once they no longer describe it (SGAudioQualityDetailsStay).
@interface SGAudioQualityPanel : UIViewController
@property (nonatomic, copy, readonly) NSString *track;
@property (nonatomic, weak, readonly) UIView *badge;
// The redesign's summary rather than the native look's rows.
- (instancetype)initWithTrack:(NSString *)track badge:(UIView *)badge redesigned:(BOOL)redesigned;
- (void)showQuality:(SGQualityShown)shown;
- (void)close;
@end

static __weak SGAudioQualityPanel *sg_panel;

@implementation SGAudioQualityPanel {
    SGQualityShown _shown;
    UIStackView *_stack;
    BOOL _redesigned;
}

- (instancetype)initWithTrack:(NSString *)track badge:(UIView *)badge redesigned:(BOOL)redesigned {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _track = [track copy];
    _badge = badge;
    _shown = sg_shown;
    _redesigned = redesigned;
    return self;
}

- (void)showQuality:(SGQualityShown)shown {
    if (!_redesigned && sameShown(shown, _shown)) return;
    _shown = shown;
    if (self.isViewLoaded) [self fill];
}

- (void)close {
    if (self.presentingViewController && !self.isBeingDismissed) [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    checkDetails();
}

// A name on the leading side and its value on the trailing one; a row whose value Spotify did not report is left out.
- (UIView *)rowNamed:(NSString *)name value:(NSString *)value {
    if (!value) return nil;
    UILabel *nameLabel = [UILabel new], *valueLabel = [UILabel new];
    nameLabel.text = name;
    nameLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    nameLabel.textColor = UIColor.secondaryLabelColor;
    valueLabel.text = value;
    valueLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
    valueLabel.textColor = UIColor.labelColor;
    valueLabel.textAlignment = NSTextAlignmentNatural;
    for (UILabel *label in @[nameLabel, valueLabel]) {
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
    }
    [valueLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [nameLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[nameLabel, valueLabel]];
    row.spacing = kPanelMargin;
    row.alignment = UIStackViewAlignmentFirstBaseline;
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", name, value];
    return row;
}

- (void)fill {
    for (UIView *row in _stack.arrangedSubviews) [row removeFromSuperview];
    if (_redesigned) {
        [self fillSummary];
    } else {
        for (UIView *row in [self rows]) [_stack addArrangedSubview:row];
        [_stack setCustomSpacing:kPanelRowGap + 4 afterView:_stack.arrangedSubviews.firstObject];
    }
    CGSize size = [_stack systemLayoutSizeFittingSize:CGSizeMake(kPanelWidth, 0)
                        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    self.preferredContentSize = CGSizeMake(kPanelWidth, ceil(size.height));
}

- (NSArray<UIView *> *)rows {
    UILabel *title = [UILabel new];
    title.text = SGL(@"player.audio_quality.title", @"Audio Quality");
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    title.textColor = UIColor.labelColor;
    title.adjustsFontForContentSizeCategory = YES;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    BOOL rates = _shown.playingHz > 0 && _shown.hardwareHz > 0;
    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithObject:title];
    for (UIView *row in @[
        [self rowNamed:SGL(@"player.audio_quality.quality", @"Quality") value:SGAudioTierName(_shown.tier)] ?: NSNull.null,
        [self rowNamed:SGL(@"player.audio_quality.playing_rate", @"Sample rate") value:SGAudioSampleRateText(_shown.playingHz)] ?: NSNull.null,
        [self rowNamed:SGL(@"player.audio_quality.hardware_rate", @"Output") value:SGAudioSampleRateText(_shown.hardwareHz)] ?: NSNull.null,
        [self rowNamed:SGL(@"player.audio_quality.resampled", @"Resampled") value:rates ? yesNo(_shown.resampled) : nil] ?: NSNull.null,
        [self rowNamed:SGL(@"player.audio_quality.source", @"Source") value:SGAudioSourceName(_shown.source)] ?: NSNull.null,
    ]) {
        if ([row isKindOfClass:UIView.class]) [rows addObject:row];
    }
    return rows;
}

static UILabel *summaryLabel(NSString *text, UIFontTextStyle style, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    UIFont *base = [UIFont systemFontOfSize:[UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:
        [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryLarge]].pointSize weight:weight];
    label.font = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

// Spotify streams use Retrine's tier summary. External lossless uses measured source and output data.
- (void)fillSummary {
    NSDictionary *info = SGPlaybackQualityInfo();
    BOOL external = [info[@"external"] boolValue];
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:kSummaryGlyphSize weight:UIImageSymbolWeightMedium];
    UIImage *image = external ? SGPlaybackLosslessIconImage() : [UIImage systemImageNamed:@"waveform" withConfiguration:size];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:image];
    glyph.tintColor = UIColor.labelColor;
    glyph.contentMode = external ? UIViewContentModeScaleAspectFit : UIViewContentModeCenter;
    if (external) [glyph.heightAnchor constraintEqualToConstant:kSummaryGlyphSize].active = YES;
    glyph.isAccessibilityElement = NO;

    SGAudioTier tier = _shown.tier;
    NSString *name = external ? info[@"label"] : SGAudioTierBadgeName(tier);
    NSString *rateText = SGAudioTierRateText(tier, _shown.playingHz);
    NSString *summaryText = SGAudioTierSummary(tier);
    NSString *footnoteText = tier == SGAudioTierUnreported ? nil : SGAudioTierFootnote(tier);
    if (external) {
        rateText = [NSString stringWithFormat:@"%@ · %@", info[@"bits"], info[@"sourceRate"]];
        NSString *conversion = [info[@"resampling"] isEqualToString:@"예"] ? @"리샘플링 중" :
            ([info[@"resampling"] isEqualToString:@"아니요"] ? @"샘플레이트 유지" : @"변환 여부 확인 불가");
        summaryText = [NSString stringWithFormat:@"원본 %@\n출력 %@ · %@", rateText, info[@"outputRate"], conversion];
        footnoteText = [NSString stringWithFormat:@"현재 재생 중인 곡 · %@", info[@"source"]];
    }

    UILabel *title = summaryLabel(name, UIFontTextStyleTitle3, UIFontWeightBold, UIColor.labelColor);
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [_stack addArrangedSubview:glyph];
    [_stack addArrangedSubview:title];
    [_stack setCustomSpacing:kSummaryGlyphGap afterView:glyph];
    if (rateText.length) {
        UILabel *rate = summaryLabel(rateText, UIFontTextStyleSubheadline, UIFontWeightMedium, UIColor.secondaryLabelColor);
        [_stack addArrangedSubview:rate];
        [_stack setCustomSpacing:kSummaryRateGap afterView:title];
        [_stack setCustomSpacing:kSummaryTextGap afterView:rate];
    }
    if (summaryText.length) {
        UILabel *summary = summaryLabel(summaryText, UIFontTextStyleSubheadline, UIFontWeightRegular, UIColor.secondaryLabelColor);
        [_stack addArrangedSubview:summary];
        [_stack setCustomSpacing:kSummaryFootGap afterView:summary];
    }
    if (footnoteText.length) {
        UILabel *footnote = summaryLabel(footnoteText, UIFontTextStyleFootnote, UIFontWeightRegular, UIColor.tertiaryLabelColor);
        [_stack addArrangedSubview:footnote];
    }

    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = SGL(@"player.audio_quality.preparation", @"View Audio Source Details");
    config.baseForegroundColor = UIColor.labelColor;
    config.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.18];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.contentInsets = NSDirectionalEdgeInsetsMake(10, 12, 10, 12);
    UIButton *details = [UIButton buttonWithType:UIButtonTypeSystem];
    details.configuration = config;
    details.accessibilityIdentifier = @"retrine.lossless.details";
    [details.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [details addTarget:self action:@selector(openCurrentPreparation) forControlEvents:UIControlEventTouchUpInside];
    [_stack addArrangedSubview:details];
}
- (void)openCurrentPreparation {
    [self dismissViewControllerAnimated:YES completion:^{ SGShowCurrentAddonPreparation(); }];
}

- (void)loadView {
    _stack = [UIStackView new];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = kPanelRowGap;
    _stack.layoutMargins = _redesigned ? UIEdgeInsetsMake(kSummaryMarginY, kSummaryMarginX, kSummaryMarginY, kSummaryMarginX)
                                       : UIEdgeInsetsMake(kPanelMargin, kPanelMargin, kPanelMargin, kPanelMargin);
    _stack.layoutMarginsRelativeArrangement = YES;
    _stack.backgroundColor = UIColor.clearColor;
    self.view = _stack;
    [self fill];
}
@end

// Whether the badge the details point at is placed and drawn (defined with the badge).
static BOOL badgeShown(UIView *badge);

static void checkDetails(void) {
    SGAudioQualityPanel *panel = sg_panel;
    if (!panel) return;
    if (!sg_status && SGAudioQualityDetailsStay(panel.track, sg_shownTrack, sg_shown.tier, badgeShown(panel.badge))) [panel showQuality:sg_shown];
    else [panel close];
}

#pragma mark - the badge

@class SGAudioQualityBadge;

// The badge's tap. The unit after the times (the controls) overlaps the bottom of their row and lies over it, so a
// touch on the badge lands in that unit's view: the tap sits on the view holding both units, which sees every touch
// in either, and takes only the ones on a badge that draws. The badge itself takes no touches, and the tap cancels
// none of the views under it.
@interface SGAudioQualityTap : UITapGestureRecognizer <UIGestureRecognizerDelegate>
@property (nonatomic, weak) SGAudioQualityBadge *badge;
@end

// Drawn rather than built of labels: a look that walks the time unit's labels (the native look's time font) leaves it be.
@interface SGAudioQualityBadge : UIView
@property (nonatomic, readonly) SGAudioTier tier;
@property (nonatomic, readonly) SGAudioQualityTransitionStatus status;
// The redesign's words and glyph (AudioQuality.h), set before the tier.
@property (nonatomic) BOOL redesigned;
// The redesign's ink, fill and whether plusL carries them, as it works them out from the backdrop behind the badge
// (SGAudioQualitySetRedesignedInk); until then the standard ones.
@property (nonatomic, strong) UIColor *inkColor, *fillColor;
@property (nonatomic) BOOL plain;
// The redesign's reading of the backdrop behind the badge, 0 (black) to 1 (white); -1 with none.
@property (nonatomic) CGFloat backdropLightness;
// Placed, faded in and fitting between the times.
@property (nonatomic) BOOL shown;
@property (nonatomic, strong) SGAudioQualityTap *tap;
@property (nonatomic, strong) UIView *shineOverlay;
@property (nonatomic, strong) CALayer *shineShape;
@property (nonatomic, copy) NSString *shineLabel;
@property (nonatomic, strong) UIFont *shineFont;
@property (nonatomic) BOOL shineUsesAddonGlyph;
@property (nonatomic) BOOL shineRightToLeft;
@property (nonatomic) CFTimeInterval shineStart;
@property (nonatomic, strong) CAGradientLayer *shineBand;
- (void)sg_open;
@end

@implementation SGAudioQualityTap
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    SGAudioQualityBadge *badge = self.badge;
    return !sg_status && !badge.status && badgeShown(badge) && [badge pointInside:[touch locationInView:badge] withEvent:nil];
}

- (void)sg_tapped {
    [self.badge sg_open];
}
@end

@implementation SGAudioQualityBadge

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    self.userInteractionEnabled = NO;
    _backdropLightness = -1;
    _shineOverlay = [UIView new];
    _shineOverlay.userInteractionEnabled = NO;
    _shineOverlay.isAccessibilityElement = NO;
    _shineOverlay.hidden = YES;
    _shineBand = [CAGradientLayer layer];
    UIColor *transparentWhite = [UIColor colorWithWhite:1 alpha:0];
    _shineBand.colors = @[(id)transparentWhite.CGColor, (id)UIColor.whiteColor.CGColor, (id)transparentWhite.CGColor];
    _shineBand.startPoint = CGPointMake(0, 0.5);
    _shineBand.endPoint = CGPointMake(1, 0.5);
    _shineShape = [CALayer layer];
    _shineOverlay.layer.mask = _shineShape;
    [_shineOverlay.layer addSublayer:_shineBand];
    [self addSubview:_shineOverlay];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _tap = [[SGAudioQualityTap alloc] initWithTarget:nil action:nil];
    [_tap addTarget:_tap action:@selector(sg_tapped)];
    _tap.delegate = _tap;
    _tap.badge = self;
    _tap.cancelsTouchesInView = NO;
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    // The player closing takes the badge out of the window, and its details with it.
    if (!self.window) { [self.shineBand removeAllAnimations]; self.shineOverlay.hidden = YES; checkDetails(); }
    [self setNeedsDisplay];
}

- (void)setShown:(BOOL)shown {
    if (shown == _shown) return;
    _shown = shown;
    self.isAccessibilityElement = shown;
    self.accessibilityElementsHidden = !shown;
    if (!shown) { [self.shineBand removeAllAnimations]; self.shineOverlay.hidden = YES; }
    [self setNeedsDisplay];
}

- (BOOL)accessibilityActivate {
    if (_status || sg_status || !_shown) return NO;
    [self sg_open];
    return YES;
}

- (void)showTier:(SGAudioTier)tier status:(SGAudioQualityTransitionStatus)status {
    if (tier == _tier && status == _status && !_redesigned) return;
    _tier = tier;
    _status = status;
    _tap.enabled = !status;
    self.accessibilityTraits = status ? UIAccessibilityTraitStaticText : UIAccessibilityTraitButton;
    self.accessibilityHint = status ? nil : SGL(@"player.audio_quality.hint", @"Shows the details");
    if (status == SGAudioQualityTransitionStatusMixing)
        self.accessibilityLabel = SGL(@"player.automix.mixing.accessibility", @"Mixing into the next song");
    else if (status == SGAudioQualityTransitionStatusCrossfading)
        self.accessibilityLabel = SGL(@"player.automix.crossfading.accessibility", @"Crossfading into the next song");
    else
        self.accessibilityLabel = [NSString stringWithFormat:SGL(@"player.audio_quality.accessibility", @"Audio quality, %@"), self.text];
    [self setNeedsDisplay];
}

- (NSString *)text {
    if (_status == SGAudioQualityTransitionStatusMixing) return SGL(@"player.automix.mixing", @"Mixing");
    if (_status == SGAudioQualityTransitionStatusCrossfading) return SGL(@"player.automix.crossfading", @"Crossfading");
    return _redesigned ? ([sg_measuredFacts[@"external"] boolValue] ? sg_measuredFacts[@"label"] : SGAudioTierBadgeName(_tier)) : SGAudioTierName(_tier);
}

- (UIFont *)font {
    UIFontWeight weight = UIFontWeightSemibold;
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption2] scaledFontForFont:[UIFont systemFontOfSize:kFontSize weight:weight]
                                                                       maximumPointSize:kFontMax compatibleWithTraitCollection:self.traitCollection];
}

// The redesign's light added to the backdrop, unless Increase Contrast asks for the label colors' more opaque look.
- (BOOL)lit {
    return _redesigned && self.traitCollection.accessibilityContrast != UIAccessibilityContrastHigh;
}

// Whether the light is added to the backdrop (plusL) rather than drawn as a plain white of the same result.
- (BOOL)adds {
    return self.lit && !_plain;
}

- (void)setInk:(UIColor *)ink fill:(UIColor *)fill plain:(BOOL)plain {
    if ((ink == _inkColor || [ink isEqual:_inkColor]) && (fill == _fillColor || [fill isEqual:_fillColor]) && plain == _plain) return;
    _inkColor = ink;
    _fillColor = fill;
    _plain = plain;
    [self updateCompositing];
    [self setNeedsDisplay];
}

- (void)setBackdropLightness:(CGFloat)lightness {
    BOOL wasLight = _backdropLightness >= kShineLightBackdrop;
    _backdropLightness = lightness;
    if (wasLight != (lightness >= kShineLightBackdrop) && _redesigned && SGAudioTierIsLossless(_tier)) {
        [self setNeedsDisplay];
    }
}

- (void)setRedesigned:(BOOL)redesigned {
    _redesigned = redesigned;
    [self updateCompositing];
}

- (void)updateCompositing {
    self.layer.compositingFilter = self.adds ? @"plusL" : nil;
}

// The redesign's before every tier, the native look's before the lossless ones only.
- (UIImage *)glyphIn:(UIFont *)font {
    if (!_status && (_tier == SGAudioTierNone || (!_redesigned && !SGAudioTierIsLossless(_tier)))) return nil;
    if (!_status && _redesigned && [sg_measuredFacts[@"external"] boolValue]) {
        UIImage *wave = SGPlaybackLosslessIconImage();
        CGSize size = CGSizeMake(font.pointSize * 1.6, font.pointSize);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        return [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [wave drawInRect:(CGRect){CGPointZero, size}]; }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    NSString *symbol = _status == SGAudioQualityTransitionStatusMixing ? @"infinity" : @"waveform";
    return [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithFont:font scale:UIImageSymbolScaleSmall]];
}

- (CGSize)sizeThatFits:(CGSize)size {
    UIFont *font = self.font;
    UIImage *glyph = [self glyphIn:font];
    CGFloat text = [self.text ?: @"" sizeWithAttributes:@{NSFontAttributeName: font}].width;
    CGFloat glyphWidth = glyph ? glyph.size.width + kGlyphGap : 0;
    if (!_redesigned) return CGSizeMake(ceil(2 * kPadX + glyphWidth + text), ceil(font.lineHeight + 2 * kPadY));
    // On the screen's pixels rather than whole points, which would add up to a point to the measured height.
    CGFloat scale = MAX(self.traitCollection.displayScale, 1);
    return CGSizeMake(ceil(2 * kPadX + glyphWidth + text), round((font.lineHeight + 2 * kRedesignPadY) * scale) / scale);
}

- (void)drawRect:(CGRect)rect {
    CGRect bounds = self.bounds;
    UITraitCollection *traits = self.traitCollection;
    BOOL lit = self.lit;
    BOOL adds = self.adds;
    UIFont *font = self.font;
    NSString *text = self.text ?: @"";
    UIImage *glyph = [self glyphIn:font];
    BOOL shine = _redesigned && self.shown && self.window && !UIAccessibilityIsReduceMotionEnabled()
                 && SGAudioTierIsLossless(_tier) && glyph && text.length;
    CGContextRef context = UIGraphicsGetCurrentContext();
    UIColor *ink = lit ? (_inkColor ?: [UIColor colorWithWhite:1 alpha:kRedesignInkLight]) : [UIColor.secondaryLabelColor resolvedColorWithTraitCollection:traits];
    UIColor *fill = lit ? (_fillColor ?: [UIColor colorWithWhite:1 alpha:kRedesignFillLight]) : [UIColor.quaternaryLabelColor resolvedColorWithTraitCollection:traits];
    [fill setFill];
    if (_redesigned) {
        // Circular corners: the Music app's edge follows a circle's, not UIBezierPath's continuous curve.
        CGFloat radius = bounds.size.height * kRedesignCornerShare;
        CGPathRef shape = CGPathCreateWithRoundedRect(bounds, radius, radius, NULL);
        CGContextAddPath(context, shape);
        CGContextFillPath(context);
        CGPathRelease(shape);
    } else {
        [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:bounds.size.height / 2] fill];
    }
    // The ink adds its light to the fill's, as the Music app's does over its own.
    CGBlendMode inkBlend = adds ? kCGBlendModePlusLighter : kCGBlendModeNormal;
    CGContextSetBlendMode(context, inkBlend);

    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: ink};
    CGSize textSize = [text sizeWithAttributes:attributes];
    CGFloat glyphWidth = glyph ? glyph.size.width + kGlyphGap : 0;
    CGFloat x = round(CGRectGetMidX(bounds) - (glyphWidth + textSize.width) / 2);
    BOOL rightToLeft = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat glyphX = rightToLeft ? x + textSize.width + kGlyphGap : x, textX = rightToLeft ? x : x + glyphWidth;
    CGRect glyphRect = CGRectMake(glyphX, CGRectGetMidY(bounds) - glyph.size.height / 2, glyph.size.width, glyph.size.height);
    if (glyph) {
        [[glyph imageWithTintColor:ink renderingMode:UIImageRenderingModeAlwaysOriginal] drawInRect:glyphRect
                                                                                          blendMode:inkBlend alpha:1];
    }
    CGPoint textOrigin = CGPointMake(textX, CGRectGetMidY(bounds) - font.lineHeight / 2);
    [text drawAtPoint:textOrigin withAttributes:attributes];

    self.shineOverlay.hidden = !shine;
    if (!shine) {
        [self.shineBand removeAnimationForKey:@"quality-shine"];
        return;
    }
    // Keep the icon and lettering in a static mask and sweep the light underneath it.
    CGRect overlay = CGRectMake(x, 0, ceil(glyphWidth + textSize.width), bounds.size.height);
    CGSize oldSize = self.shineOverlay.bounds.size;
    BOOL resized = !CGSizeEqualToSize(oldSize, overlay.size);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shineOverlay.frame = overlay;
    BOOL addonGlyph = [sg_measuredFacts[@"external"] boolValue];
    if (resized || ![self.shineLabel isEqualToString:text] || ![self.shineFont isEqual:font]
        || self.shineUsesAddonGlyph != addonGlyph || self.shineRightToLeft != rightToLeft) {
        self.shineLabel = text;
        self.shineFont = font;
        self.shineUsesAddonGlyph = addonGlyph;
        self.shineRightToLeft = rightToLeft;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:overlay.size];
        UIImage *shape = [renderer imageWithActions:^(UIGraphicsImageRendererContext *render) {
            [[glyph imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal]
                 drawInRect:CGRectOffset(glyphRect, -overlay.origin.x, -overlay.origin.y)];
            [text drawAtPoint:CGPointMake(textOrigin.x - overlay.origin.x, textOrigin.y - overlay.origin.y)
                withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.whiteColor}];
        }];
        self.shineShape.frame = self.shineOverlay.bounds;
        self.shineShape.contentsScale = shape.scale;
        self.shineShape.contents = (__bridge id)shape.CGImage;
    }
    if (resized || ![self.shineBand animationForKey:@"quality-shine"]) {
        CGFloat width = MAX(1, overlay.size.width * 0.6);
        self.shineBand.frame = CGRectMake(-width, 0, width, overlay.size.height);
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        animation.fromValue = @0;
        animation.toValue = @(overlay.size.width + width);
        animation.duration = 3;
        animation.repeatCount = HUGE_VALF;
        if (self.shineStart == 0) self.shineStart = CACurrentMediaTime();
        // Use the original clock even if layout changed the mask width.
        animation.beginTime = [self.shineBand convertTime:self.shineStart fromLayer:nil];
        animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [self.shineBand addAnimation:animation forKey:@"quality-shine"];
    }
    [CATransaction commit];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(CGRectInset(self.bounds, -kTouchOutset, -kTouchOutset), point);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.accessibilityContrast != self.traitCollection.accessibilityContrast) {
        [self updateCompositing];
        [self setNeedsDisplay];
    }
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        [self setNeedsDisplay];
        [self.superview setNeedsLayout];
    }
}

- (void)sg_open {
    if (_status || sg_status || !badgeShown(self) || sg_shown.tier == SGAudioTierNone || sg_panel) return;
    SGAudioQualityPanel *panel = [[SGAudioQualityPanel alloc] initWithTrack:sg_shownTrack badge:self redesigned:_redesigned];
    sg_panel = panel;
    SGPresentPopover(panel, self);
    // The popover is dark (SGPresentDark) and presented on the next turn, so this is in time for it. The system's
    // popover keeps its own background under Reduce Transparency.
    if (_redesigned && SGAudioQualityGlassBackground.available && !UIAccessibilityIsReduceTransparencyEnabled()) {
        sg_panelTint = panelTint(_backdropLightness, UIAccessibilityDarkerSystemColorsEnabled());
        UIPopoverPresentationController *popover = panel.popoverPresentationController;
        popover.popoverBackgroundViewClass = SGAudioQualityGlassBackground.class;
        popover.sourceRect = CGRectInset(self.bounds, 0, -kPanelSourceGap);
    }
}
@end

static BOOL badgeShown(UIView *view) {
    SGAudioQualityBadge *badge = [view isKindOfClass:SGAudioQualityBadge.class] ? (SGAudioQualityBadge *)view : nil;
    return badge.shown && badge.window && SGAudioQualityViewDrawn((id<SGAudioQualityViewChain>)badge);
}

static void hideBadge(UIView *view) {
    SGAudioQualityBadge *badge = (SGAudioQualityBadge *)view;
    badge.shown = NO;
    badge.alpha = 0;
    checkDetails();
}

void SGAudioQualitySetTransitionStatus(SGAudioQualityTransitionStatus status) {
    if (sg_status == status) return;
    sg_status = status;
    if (status) [sg_panel close];
    if (!status && !sg_on)
        for (UIView *badge in sg_badges.allObjects) hideBadge(badge);
    sg_presentationDirty = YES;
    flushQualityPresentation();
}

#pragma mark - placing it

// Where `view` stands in `unit` with its own transform left out (the redesign lowers the times while a finger scrubs).
static CGRect untransformedIn(UIView *view, UIView *unit) {
    CGSize size = view.bounds.size;
    CGRect frame = CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
    return [view.superview convertRect:frame toView:unit];
}

static BOOL timeShown(UIView *time, UIView *unit) {
    return time.window && time.alpha > 0.01 && SGShownUnder(time, unit);
}

// The scene's orientation, not the size class: a landscape window of regular height (an iPad's) is landscape too.
static BOOL landscape(UIView *view) {
    return UIInterfaceOrientationIsLandscape(view.window.windowScene.interfaceOrientation);
}

// Where `label`'s single line has its baseline, from the label's top. UILabel centers the line it lays out in its
// bounds, and a line taller than its font (Encore's labels set a line height) has the room above the glyphs.
static CGFloat baselineFromTop(UILabel *label) {
    NSAttributedString *text = label.attributedText;
    UIFont *font = text.length ? [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (![font isKindOfClass:UIFont.class]) font = label.font;
    CGFloat line = [label textRectForBounds:label.bounds limitedToNumberOfLines:1].size.height;
    return (label.bounds.size.height - line) / 2 + line + font.descender;
}

static CGFloat onPixels(CGFloat value, CGFloat scale) {
    return round(value * scale) / scale;
}

static void placeBadge(UIView *unit, BOOL redesigned, CGFloat timesDrop) {
    if (!unit) return;
    ensureQualityActivityObserver();
    if (!sg_units) sg_units = [NSHashTable weakObjectsHashTable];
    [sg_units addObject:unit];
    if (!sg_on && !sg_status) return;
    if (!qualityAppIsActive()) {
        sg_presentationDirty = YES;
        return;
    }
    SGAudioQualityBadge *badge = objc_getAssociatedObject(unit, &kBadgeKey);
    SGAudioTier tier = sg_status ? SGAudioTierNone : sg_shown.tier;
    BOOL hasText = sg_status || tier != SGAudioTierNone;
    if (!badge && !hasText) return;
    UIView *take = SGFindIdentifier(unit, @"now-playing-time-take-label", &kTakeKey);
    UIView *remaining = SGFindIdentifier(unit, @"now-playing-time-remaning-label", &kRemainingKey);
    if (!badge) {
        badge = [SGAudioQualityBadge new];
        badge.redesigned = redesigned;
        badge.alpha = 0;
        objc_setAssociatedObject(unit, &kBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sg_badges) sg_badges = [NSHashTable weakObjectsHashTable];
        [sg_badges addObject:badge];
        SGLog(@"audio quality: a badge in %@, times %@", NSStringFromClass(unit.nextResponder.class), take && remaining ? @"found" : @"not found");
    }
    if (badge.superview != unit) [unit addSubview:badge];
    else if (unit.subviews.lastObject != badge) [unit bringSubviewToFront:badge];
    UIView *units = unit.superview;
    if (badge.tap.view != units) {
        [badge.tap.view removeGestureRecognizer:badge.tap];
        [units addGestureRecognizer:badge.tap];
    }

    BOOL wasShown = badge.alpha > 0;
    BOOL retitled = sg_status != badge.status || tier != badge.tier;
    // The redesign's iPad player keeps this time row when it turns (PlayerLyrics.x's control column or the single
    // one), so there its times and their room decide; the native look and a phone's landscape screens hide it.
    BOOL rowTurns = redesigned && unit.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    BOOL shown = hasText && (rowTurns || !landscape(unit)) && timeShown(take, unit) && timeShown(remaining, unit);
    if (shown) {
        CGRect a = untransformedIn(take, unit), b = untransformedIn(remaining, unit);
        CGRect leading = CGRectGetMidX(a) <= CGRectGetMidX(b) ? a : b, trailing = CGRectGetMidX(a) <= CGRectGetMidX(b) ? b : a;
        // Under the middle of the bar, whose ends the two times line up with.
        CGFloat middle = (CGRectGetMinX(leading) + CGRectGetMaxX(trailing)) / 2;
        CGFloat room = 2 * MIN(middle - CGRectGetMaxX(leading), CGRectGetMinX(trailing) - middle) - 2 * kTimeGap;
        void (^retitle)(void) = ^{
            [badge showTier:tier status:sg_status];
            CGSize size = [badge sizeThatFits:CGSizeZero];
            badge.bounds = CGRectMake(0, 0, size.width, size.height);
        };
        if (retitled && wasShown && badge.window && !UIAccessibilityIsReduceMotionEnabled()) {
            [UIView transitionWithView:badge duration:kFade options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                            animations:retitle completion:nil];
        } else {
            retitle();
        }
        CGSize size = badge.bounds.size;
        shown = size.width <= room;
        CGPoint origin;
        UILabel *takeLabel = redesigned ? (UILabel *)SGFindIdentifier(unit, @"now-playing-time-take-label-internal", &kTakeLabelKey) : nil;
        if ([takeLabel isKindOfClass:UILabel.class] && [takeLabel isDescendantOfView:take]) {
            // The redesign's: the text's baseline on the elapsed time's, where the redesign has lowered the times, on
            // the screen's pixels.
            CGFloat scale = unit.window.screen.scale ?: UIScreen.mainScreen.scale;
            CGFloat baseline = CGRectGetMinY(a) + [takeLabel convertPoint:CGPointZero toView:take].y + baselineFromTop(takeLabel) + timesDrop;
            UIFont *font = badge.font;
            CGFloat textBaseline = size.height / 2 - font.lineHeight / 2 + font.ascender;
            origin = CGPointMake(onPixels(middle - size.width / 2, scale), onPixels(baseline - textBaseline, scale));
        } else {
            // Edges on whole points, so the text stays crisp.
            origin = CGPointMake(round(middle - size.width / 2), round(CGRectGetMidY(a) + timesDrop - size.height / 2));
        }
        badge.center = CGPointMake(origin.x + size.width / 2, origin.y + size.height / 2);
    }
    badge.shown = shown;
    if (!shown) checkDetails();
    CGFloat alpha = shown ? 1 : 0;
    if (badge.alpha == alpha) return;
    if (!badge.window || UIAccessibilityIsReduceMotionEnabled()) {
        badge.alpha = alpha;
        return;
    }
    [UIView animateWithDuration:kFade delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ badge.alpha = alpha; } completion:nil];
}

void SGAudioQualityPlaceBadge(UIView *unit) {
    placeBadge(unit, NO, 0);
}

void SGAudioQualityPlaceRedesignedBadge(UIView *unit, CGFloat timesDrop) {
    if (!unit) return;
    NSNumber *drop = objc_getAssociatedObject(unit, &kRedesignedTimesDropKey);
    if (!drop || drop.doubleValue != timesDrop)
        objc_setAssociatedObject(unit, &kRedesignedTimesDropKey, @(timesDrop), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    placeBadge(unit, YES, timesDrop);

    // The addon may start rendering between Spotify reports. Watch the render state only while the player is attached.
    if (!sg_on || !qualityAppIsActive() || !unit.window || sg_renderWatch) return;
    sg_renderWatch = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        BOOL attached = NO;
        for (UIView *host in sg_units.allObjects) {
            if (host.window) { attached = YES; break; }
        }
        if (!sg_on || !attached || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
            [timer invalidate];
            sg_renderWatch = nil;
            return;
        }
        if (SGLosslessRendering() != [sg_measuredFacts[@"external"] boolValue]) update(SGPlayerState());
    }];
    sg_renderWatch.tolerance = 0.05;
}

void SGAudioQualitySetRedesignedInk(UIView *unit, UIColor *ink, UIColor *fill, BOOL plusL) {
    [(SGAudioQualityBadge *)objc_getAssociatedObject(unit, &kBadgeKey) setInk:ink fill:fill plain:!plusL];
}

// Redesigned/Player/PlayerControls.x, with each reading of the backdrop behind the badge (SGRBackdropLightnessBehind).
void SGAudioQualitySetRedesignedBackdrop(UIView *unit, CGFloat lightness) {
    ((SGAudioQualityBadge *)objc_getAssociatedObject(unit, &kBadgeKey)).backdropLightness = lightness;
}

CGFloat SGAudioQualityStandardInk(void) {
    return kRedesignInkLight;
}

CGFloat SGAudioQualityStandardFill(void) {
    return kRedesignFillLight;
}

UIView *SGAudioQualityShownBadge(UIView *unit) {
    SGAudioQualityBadge *badge = objc_getAssociatedObject(unit, &kBadgeKey);
    return badge.superview == unit && badgeShown(badge) ? badge : nil;
}

static SGAudioQualityWatcher *sg_watcher;

%ctor {
    sg_on = SGFlag(SGKeyPlayerAudioQuality, SGRedesignedUI());
    ensureQualityActivityObserver();
    sg_watcher = [SGAudioQualityWatcher new];
    SGAddPlayerStateObserver(sg_watcher);
    [NSNotificationCenter.defaultCenter addObserverForName:SGAutoMixActivityDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        SGTransitionPhase phase = SGAutoMixCurrentActivity().phase;
        SGAudioQualitySetTransitionStatus(phase == SGTransitionMixing ? SGAudioQualityTransitionStatusMixing :
            phase == SGTransitionCrossfading ? SGAudioQualityTransitionStatusCrossfading : SGAudioQualityTransitionStatusNone);
    }];
    // Posted on main (PlayerState.x); another device taking the song over takes the badge away.
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerPlaybackLocationDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { update(SGPlayerState()); }];
    // Posted on main as the player opens or closes; the details are only up while it is open.
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { [sg_panel close]; }];
    // The unit's first layout can come before its times have theirs, and opening the player does not lay the unit
    // out again on its own (seen on an iPhone 13 Pro, 9.1.90): once the player is up, the badge is placed again.
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionEndedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        if (!sg_on && !sg_status) return;
        if (!qualityAppIsActive()) {
            sg_presentationDirty = YES;
            return;
        }
        update(SGPlayerState());
        for (UIView *unit in sg_units.allObjects) [unit setNeedsLayout];
    }];
}
