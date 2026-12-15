#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Sing/Sing.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "SGRSingButton.h"

static const CGFloat kGlyph = 17, kRingWidth = 2.5, kRingInset = 1.5;
// The slider's capsule over the button, and the gap between them: wider than the 16pt merging distance, so the
// two glass shapes stay apart rather than sampling each other.
static const CGFloat kPanelHeight = 168, kPanelGap = 24, kLevelWidth = 120, kLevelHeight = 20;
// The capsule opens from just under full size at the mic, the way a popover grows out of what opened it.
static const CGFloat kPanelEnterScale = 0.95;
static const NSTimeInterval kPanelStays = 2.5;
static const float kLevelStep = 0.05f;
// As sung (1) holds the thumb this close either side, 4% of the slider's travel: a detent caught with a tick, as the
// Sing page's tall slider ticks there.
static const float kAsSungCatch = 0.08f;
static const CGFloat kMarkWidth = 14;
static char kButtonGlassKey, kPanelGlassKey;
// A tap that turns Sing on turns the ring at least this long, so a start the engine makes at once still reads as one.
static const NSTimeInterval kActivationSpin = 0.45;
// A vertical swipe on the mic picks a mode once it went this far, or was let go this fast the same way.
static const CGFloat kSwipeDistance = 24;   // pt
static const CGFloat kSwipeSpeed = 450;     // pt/s
// The glyph follows the finger on a rubber band that never gives more than this, and pops this much on a pick.
static const CGFloat kFollowLimit = 6;      // pt
static const CGFloat kPickPop = 1.12;
static const float kVocalsOnly = 2, kVocalsGone = 0;
// A level this close to either end shows that end's mode.
static const float kModeEdge = 0.01f;

#pragma mark - the Sing glyph

// Apple Music Sing's mark, drawn: SF Symbols has the mic but not the mic with its sparkles. Made in a square of side
// 1 scaled onto the glyph's square, a template the button tints. The mic is laid out upright about its collar and
// turned toward the top trailing corner; the sparkles stand clear of it in the corner across.
typedef NS_ENUM(NSInteger, SGRSingGlyph) {
    SGRSingGlyphIdle,          // off: the mic's head open, the sparkles solid
    SGRSingGlyphGuide,         // on, the vocals turned down: all of it solid
    SGRSingGlyphVocalsOnly,    // on, the vocals alone: the sparkles grown
    SGRSingGlyphVocalsGone,    // on, the vocals gone: the sparkles faint
};
// The glyph's square, of the circle's side, rounded to an even number of points so it sits on whole points: 24pt in
// the 44pt circle, 20pt in a 38pt one.
static const CGFloat kGlyphShare = 0.545;
static const CGFloat kMicTilt = M_PI_4;                  // clockwise from upright
static const CGPoint kMicCollar = {0.63, 0.525};         // where the upright mic's origin lands
static const CGFloat kHeadRadius = 0.19, kHeadY = -0.2;  // the head, above the collar
static const CGFloat kHeadRim = 0.075;                   // the open head's ring, a semibold symbol's line at 24pt
static const CGRect kCollar = {{-0.15, 0.03}, {0.30, 0.07}};
static const CGFloat kCollarRadius = 0.025;
// The handle tapers from under the collar to a round end.
static const CGFloat kHandleTop = 0.14, kHandleTopHalf = 0.11, kHandleEnd = 0.47, kHandleEndHalf = 0.065;
typedef struct { CGFloat x, y, radius; } SGRSparkle;
static const SGRSparkle kSparkles[] = {{0.26, 0.28, 0.17}, {0.53, 0.135, 0.095}, {0.10, 0.58, 0.07}};
static const CGFloat kSparklePinch = 0.22;               // how far in a sparkle's sides bow, of its radius
static const CGFloat kVocalsOnlyGrowth = 1.3;            // as far as they grow and stay clear of each other and the mic
static const CGFloat kVocalsGoneSparkles = 0.35;         // the faint sparkles' alpha

static SGRSingGlyph singGlyphForLevel(float level) {
    if (level <= kVocalsGone + kModeEdge) return SGRSingGlyphVocalsGone;
    if (level >= kVocalsOnly - kModeEdge) return SGRSingGlyphVocalsOnly;
    return SGRSingGlyphGuide;
}

static CGFloat singGlyphSide(CGSize bounds) {
    return 2 * round(kGlyphShare * MIN(bounds.width, bounds.height) / 2);
}

// Four points joined by sides bowed in toward the middle.
static UIBezierPath *sparklePath(SGRSparkle sparkle, CGFloat growth) {
    CGFloat r = sparkle.radius * growth, k = r * kSparklePinch, x = sparkle.x, y = sparkle.y;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(x, y - r)];
    [path addQuadCurveToPoint:CGPointMake(x + r, y) controlPoint:CGPointMake(x + k, y - k)];
    [path addQuadCurveToPoint:CGPointMake(x, y + r) controlPoint:CGPointMake(x + k, y + k)];
    [path addQuadCurveToPoint:CGPointMake(x - r, y) controlPoint:CGPointMake(x - k, y + k)];
    [path addQuadCurveToPoint:CGPointMake(x, y - r) controlPoint:CGPointMake(x - k, y - k)];
    [path closePath];
    return path;
}

static UIImage *singGlyphImage(SGRSingGlyph glyph, CGFloat side, UITraitCollection *traits) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat formatForTraitCollection:traits];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef cg = context.CGContext;
        CGContextScaleCTM(cg, side, side);
        CGContextSaveGState(cg);
        CGContextTranslateCTM(cg, kMicCollar.x, kMicCollar.y);
        CGContextRotateCTM(cg, kMicTilt);
        [UIColor.blackColor set];
        if (glyph == SGRSingGlyphIdle) {
            // The ring inside the solid head's edge, so off and on keep one outline.
            UIBezierPath *rim = [UIBezierPath bezierPathWithArcCenter:CGPointMake(0, kHeadY) radius:kHeadRadius - kHeadRim / 2
                                                           startAngle:0 endAngle:2 * M_PI clockwise:YES];
            rim.lineWidth = kHeadRim;
            [rim stroke];
        } else {
            [[UIBezierPath bezierPathWithArcCenter:CGPointMake(0, kHeadY) radius:kHeadRadius startAngle:0 endAngle:2 * M_PI clockwise:YES] fill];
        }
        [[UIBezierPath bezierPathWithRoundedRect:kCollar cornerRadius:kCollarRadius] fill];
        UIBezierPath *handle = [UIBezierPath bezierPath];
        [handle moveToPoint:CGPointMake(-kHandleTopHalf, kHandleTop)];
        [handle addLineToPoint:CGPointMake(kHandleTopHalf, kHandleTop)];
        [handle addLineToPoint:CGPointMake(kHandleEndHalf, kHandleEnd)];
        [handle addArcWithCenter:CGPointMake(0, kHandleEnd) radius:kHandleEndHalf startAngle:0 endAngle:M_PI clockwise:YES];
        [handle closePath];
        [handle fill];
        CGContextRestoreGState(cg);
        [[UIColor colorWithWhite:0 alpha:glyph == SGRSingGlyphVocalsGone ? kVocalsGoneSparkles : 1] setFill];
        CGFloat growth = glyph == SGRSingGlyphVocalsOnly ? kVocalsOnlyGrowth : 1;
        for (size_t i = 0; i < sizeof kSparkles / sizeof kSparkles[0]; i++) [sparklePath(kSparkles[i], growth) fill];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static BOOL sg_singInactive;
static NSHashTable<SGRSingButton *> *sg_singButtons;
static NSHashTable *sg_singBackgroundedScenes;

static id singWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL singViewIsActive(UIView *view) {
    UIApplication *app = UIApplication.sharedApplication;
    if (sg_singInactive || (app && app.applicationState != UIApplicationStateActive)) return NO;
    id scene = singWindowScene(view.window);
    if (!scene) return YES;
    if ([sg_singBackgroundedScenes containsObject:scene]) return NO;
    return !([scene respondsToSelector:@selector(activationState)] &&
             [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground);
}

@interface SGRSingButton () <UIGestureRecognizerDelegate>
@end

@implementation SGRSingButton {
    UIButton *_button;   // holds no glass, so its alpha is free to fade
    CAShapeLayer *_ring;
    BOOL _ringShown;
    BOOL _turning;
    BOOL _paused;
    BOOL _on;            // SGSingOn() as the last refresh saw it
    NSString *_symbol;   // a status symbol in the Sing glyph's place; nil for the Sing glyph
    SGRSingGlyph _sing;
    NSString *_glyphKey; // what the button shows, so it is drawn again only on a change
    NSTimer *_activation;   // the tap's turn of the ring, while it holds
    UIPanGestureRecognizer *_swipe;
    CGFloat _swipeFrom;  // where the swipe's finger came down, in the mic
    UIImpactFeedbackGenerator *_impact;
    float _shownLevel;
    UIView *_panel;
    UISlider *_slider;
    UIView *_mark;       // across the track at As sung
    UISelectionFeedbackGenerator *_feedback;
    BOOL _caught;        // the thumb is held at As sung
    UILabel *_level;
    NSTimer *_hide;
    BOOL _panelShown;
}

static void ensureSingActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_singBackgroundedScenes = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqualToString:UIApplicationDidBecomeActiveNotification];
                dispatch_block_t apply = ^{
                    sg_singInactive = !active;
                    for (SGRSingButton *button in [sg_singButtons allObjects]) {
                        if (active) [button resumeActivity];
                        else [button pauseActivity];
                    }
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
        for (NSString *name in @[UISceneDidEnterBackgroundNotification, UISceneWillEnterForegroundNotification, UISceneDidActivateNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                id scene = note.object;
                if (!scene) return;
                BOOL backgrounded = [note.name isEqualToString:UISceneDidEnterBackgroundNotification];
                dispatch_block_t apply = ^{
                    if (backgrounded) [sg_singBackgroundedScenes addObject:scene];
                    else [sg_singBackgroundedScenes removeObject:scene];
                    for (SGRSingButton *button in [sg_singButtons allObjects]) {
                        if (singWindowScene(button.window) != scene) continue;
                        if (backgrounded) [button pauseActivity];
                        else [button resumeActivity];
                    }
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
    });
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    ensureSingActivityObserver();
    if (!sg_singButtons) sg_singButtons = [NSHashTable weakObjectsHashTable];
    [sg_singButtons addObject:self];
    // The Kit's glass behind a plain button (layoutSubviews), the same material as the pronunciation and
    // translation button across from it, so the glass can be faded by its effect when the controls go.
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:kGlyph weight:UIImageSymbolWeightSemibold];
    _button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    _button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _button.tintColor = UIColor.whiteColor;
    _button.isAccessibilityElement = NO;
    [_button addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [_button addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
    // On the button, not on the mic: a touch on the open slider above never reaches it.
    _swipe = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
    _swipe.maximumNumberOfTouches = 1;
    _swipe.delegate = self;
    [_button addGestureRecognizer:_swipe];
    _impact = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [self addSubview:_button];
    _shownLevel = SGSingLevel();

    // VoiceOver has the mic itself as one adjustable button: the slider shows only for a held finger and
    // goes again on a timer, which a swipe up or down never holds open.
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"settings.karaoke.title", @"Karaoke");
    self.accessibilityHint = SGL(@"settings.sing.button.hint", @"Turns the vocals down");
    self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitAdjustable;

    _ring = [CAShapeLayer layer];
    _ring.fillColor = UIColor.clearColor.CGColor;
    _ring.strokeColor = UIColor.whiteColor.CGColor;
    _ring.lineWidth = kRingWidth;
    _ring.lineCap = kCALineCapRound;
    _ring.opacity = 0;
    [self.layer addSublayer:_ring];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SGSingChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    // The level lives in the defaults: the Sing page and its card move it too.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged) name:NSUserDefaultsDidChangeNotification object:nil];
    [self refresh];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_hide invalidate];
    [_activation invalidate];
}

- (void)updateButtonGlass {
    UIView *shape = SGRGlassInside(self, &kButtonGlassKey, MIN(self.bounds.size.width, self.bounds.size.height));
    SGRGlassBacks(shape, _button);
    SGRShowGlass(shape, !_tucked);
}

- (void)refreshGlass {
    if (_tucked) return;
    SGRRefreshGlass(objc_getAssociatedObject(self, &kButtonGlassKey));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _button.frame = bounds;
    [self updateButtonGlass];
    _ring.frame = bounds;
    // Starting at the top and running clockwise, as a download ring does.
    CGFloat radius = MIN(bounds.size.width, bounds.size.height) / 2 - kRingInset - kRingWidth / 2;
    _ring.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)) radius:radius
                                            startAngle:-M_PI_2 endAngle:3 * M_PI_2 clockwise:YES].CGPath;
    // The Sing glyph is drawn for the circle's size, which the first layout gives.
    [self showSymbol:_symbol sing:_sing animated:NO];
    if (_panel) SGRShowGlass([self placePanel], _panelShown);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && singViewIsActive(self)) [self refreshAnimated:NO];
    else [self pauseActivity];
}

static void removeAnimations(CALayer *layer) {
    [layer removeAllAnimations];
    for (CALayer *sublayer in layer.sublayers) removeAnimations(sublayer);
}

// Unseen, nothing moves: the start's turn is over, what was animating is where it was going, the slider goes.
- (void)pauseActivity {
    _paused = YES;
    [self stopActivation];
    [_ring removeAllAnimations];
    removeAnimations(_button.layer);
    _button.transform = CGAffineTransformIdentity;
    [_level.layer removeAllAnimations];
    if (_hide || _panelShown) [self panelGone];
    removeAnimations(_panel.layer);
}

- (void)resumeActivity {
    if (!singViewIsActive(self)) return;
    [self refreshAnimated:NO];
}

- (void)installTurn {
    if ([_ring animationForKey:@"turn"]) return;
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.fromValue = @0;
    turn.toValue = @(2 * M_PI);
    turn.duration = 1;
    turn.repeatCount = HUGE_VALF;
    turn.removedOnCompletion = NO;
    [_ring addAnimation:turn forKey:@"turn"];
}

// Goes with the host's controls, in the host's animation: the glass dematerializes, the glyph and the ring
// fade, and an open slider goes with them.
- (void)setTucked:(BOOL)tucked {
    _tucked = tucked;
    if (tucked) {
        if (_activation) {
            [self stopActivation];
            [self refreshAnimated:NO];
        }
        [_ring removeAnimationForKey:@"turn"];
        removeAnimations(_button.layer);
        _button.transform = CGAffineTransformIdentity;
    }
    [self updateButtonGlass];
    _button.alpha = tucked ? 0 : 1;
    if (!tucked && _turning && _ringShown && self.window && singViewIsActive(self)) [self installTurn];
    [self showRingAnimated:singViewIsActive(self)];
    self.userInteractionEnabled = !tucked;
    if (tucked && _panelShown) [self panelGone];
}

#pragma mark - what Sing is doing

- (void)refresh {
    [self refreshAnimated:!_paused];
}

- (void)refreshAnimated:(BOOL)animated {
    // Sing just turned off, by the tap, an alert or the Sing page: its slider goes with it. Only on the turn, so a
    // hold while Sing is off still opens the slider.
    BOOL on = SGSingOn(), turnedOff = _on && !on;
    _on = on;
    if (!singViewIsActive(self)) {
        [self pauseActivity];
        return;
    }
    BOOL animate = animated && !_paused && self.window != nil;
    _paused = NO;
    if (turnedOff && _panelShown) {
        if (animate) [self hidePanel];
        else [self panelGone];
    }
    SGSingState state = SGSingCurrentState();
    // The tap's turn of the ring holds over a start that is quick or still preparing; anything else ends it.
    BOOL starting = state == SGSingStatePreparing || state == SGSingStateBuffering || state == SGSingStateWaiting || state == SGSingStateSinging;
    if (_activation && !starting) [self stopActivation];
    if (_activation) state = SGSingStatePreparing;
    NSString *symbol = nil;
    SGRSingGlyph sing = singGlyphForLevel(SGSingLevel());
    UIColor *tint = UIColor.whiteColor;
    CGFloat alpha = 1;
    double progress = -1;   // a ring at a fraction; 2 for a turning one, -1 for none
    switch (state) {
        case SGSingStateUnavailable: symbol = @"mic.slash"; alpha = 0.5; break;
        case SGSingStateNoModel: sing = SGRSingGlyphIdle; alpha = 0.7; break;
        case SGSingStateDownloading:
            // Offline, the ring stays where the download stopped and the glyph says why, dimmed like the other
            // states that wait.
            if (SGSingModelWaitingForNetwork()) {
                symbol = @"wifi.slash";
                alpha = 0.7;
            } else {
                symbol = @"arrow.down";
            }
            progress = SGSingModelProgress();
            break;
        case SGSingStateOff: sing = SGRSingGlyphIdle; break;
        case SGSingStatePreparing:
        case SGSingStateBuffering: progress = 2; break;
        case SGSingStateWaiting: alpha = 0.7; break;
        case SGSingStateSinging: tint = SGRAccentColor() ?: UIColor.systemGreenColor; break;
        case SGSingStateBehind: symbol = @"tortoise.fill"; break;
        case SGSingStateHot: symbol = @"thermometer.high"; tint = UIColor.systemOrangeColor; break;
        case SGSingStateFailed: symbol = @"exclamationmark.triangle.fill"; tint = UIColor.systemYellowColor; break;
    }
    [self showSymbol:symbol sing:sing animated:animate];
    UIColor *color = [tint colorWithAlphaComponent:alpha];
    if (![color isEqual:_button.tintColor]) {
        if (animate) SGRAnimate(SGRMotionFade, ^{ self->_button.tintColor = color; }, nil);
        else _button.tintColor = color;
    }

    // A turning ring under Reduce Motion is a quarter of one standing still: repetitive motion is what it asks
    // to be left out.
    _ringShown = progress >= 0;
    BOOL turns = progress > 1 && !SGRReduceMotion();
    _turning = turns;
    if (progress > 1) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _ring.strokeEnd = 0.25;
        [CATransaction commit];
    } else if (progress >= 0) {
        [CATransaction begin];
        if (!animate) [CATransaction setDisableActions:YES];
        _ring.strokeEnd = progress;
        [CATransaction commit];
    }
    // A ring going because Sing started keeps turning as it fades; turned off, it stops at once.
    if (turns && !_tucked && self.window) {
        [self installTurn];
    } else if (!animate || (!turns && progress >= 0) || _tucked || !self.window || !SGSingOn()) {
        [_ring removeAnimationForKey:@"turn"];
    }
    [self showRingAnimated:animate];
}

// The ring fades rather than popping in and out; a turning one keeps turning until it is gone.
- (void)showRingAnimated:(BOOL)animated {
    float opacity = _ringShown && !_tucked ? 1 : 0;
    if (_ring.opacity == opacity) {
        if (opacity == 0) [_ring removeAnimationForKey:@"turn"];
        return;
    }
    [CATransaction begin];
    if (!animated || !singViewIsActive(self)) {
        [CATransaction setDisableActions:YES];
        [_ring removeAnimationForKey:@"opacity"];
    } else {
        [CATransaction setAnimationDuration:SGRCrossfade];
    }
    [CATransaction setCompletionBlock:^{
        if (self->_ring.opacity == 0) [self->_ring removeAnimationForKey:@"turn"];
    }];
    _ring.opacity = opacity;
    [CATransaction commit];
}

// One status symbol replaces another in place, as the Kit's download glyph does (none under Reduce Motion); the Sing
// glyph's modes and anything to or from it crossfade, a fade being kept under Reduce Motion. Drawn only on a change:
// the download's progress refreshes many times a second.
- (void)showSymbol:(NSString *)symbol sing:(SGRSingGlyph)sing animated:(BOOL)animate {
    CGFloat side = singGlyphSide(self.bounds.size), scale = self.traitCollection.displayScale;
    NSString *key = symbol ?: [NSString stringWithFormat:@"sing %ld %g@%g", (long)sing, side, scale];
    BOOL symbolToSymbol = symbol && _symbol;
    _symbol = symbol;
    _sing = sing;
    if ([key isEqualToString:_glyphKey]) return;
    _glyphKey = key;
    UIButtonConfiguration *config = _button.configuration;
    BOOL replaces = NO;
    if (@available(iOS 26.0, *)) {
        replaces = animate && symbolToSymbol && !SGRReduceMotion();
        config.symbolContentTransition = replaces
            ? [UISymbolContentTransition transitionWithContentTransition:[NSSymbolReplaceContentTransition replaceDownUpTransition]] : nil;
    }
    config.image = symbol ? [UIImage systemImageNamed:symbol] : side > 0 && scale > 0 ? singGlyphImage(sing, side, self.traitCollection) : nil;
    if (!animate || replaces) {
        _button.configuration = config;
        return;
    }
    [UIView transitionWithView:_button duration:SGRCrossfade
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{ self->_button.configuration = config; } completion:nil];
}

#pragma mark - turning on

// The ring turns at once for a tap that starts Sing, and goes on turning if the engine is still preparing when the
// time is up; turning Sing off, going unseen or tucked ends it early.
- (void)turnOn {
    [self stopActivation];
    if (self.window && !_tucked && singViewIsActive(self)) {
        __weak SGRSingButton *weakSelf = self;
        _activation = [NSTimer timerWithTimeInterval:kActivationSpin repeats:NO block:^(NSTimer *timer) { [weakSelf activationSpun]; }];
        [NSRunLoop.mainRunLoop addTimer:_activation forMode:NSRunLoopCommonModes];
    }
    SGSetSingOn(YES);
}

- (void)activationSpun {
    _activation = nil;
    [self refresh];
}

- (void)stopActivation {
    [_activation invalidate];
    _activation = nil;
}

#pragma mark - the level

- (void)defaultsChanged {
    if (NSThread.isMainThread) [self levelChanged];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self levelChanged]; });
}

// The level moved, here or anywhere else (the Sing page, VoiceOver): the glyph shows its mode and an open slider
// slides there. Only on a real move: the defaults change for much else.
- (void)levelChanged {
    float level = SGSingLevel();
    if (level == _shownLevel) return;
    _shownLevel = level;
    if (SGSingOn()) [self refresh];
    if (_panelShown && !_slider.tracking && _slider.value != level) {
        BOOL animate = !_paused && singViewIsActive(self);
        if (animate) SGRAnimate(SGRMotionLayout, ^{ [self->_slider setValue:level animated:YES]; }, nil);
        else _slider.value = level;
        [self showLevelAnimated:animate];
    }
}

#pragma mark - VoiceOver

- (NSString *)accessibilityValue {
    return [NSString stringWithFormat:@"%@. Vocals level: %@", SGSingStatusText(), SGSingLevelText(SGSingLevel())];
}

- (BOOL)accessibilityActivate {
    [self tapped];
    return YES;
}

// Two of the slider's steps at a time, so the whole range is twenty swipes.
- (void)accessibilityIncrement {
    [self stepLevel:1];
}

- (void)accessibilityDecrement {
    [self stepLevel:-1];
}

- (void)stepLevel:(int)direction {
    SGSetSingLevel(roundf((SGSingLevel() + direction * 2 * kLevelStep) / kLevelStep) * kLevelStep);
    [self levelChanged];
}

#pragma mark - the tap

static void tell(NSString *message, NSString *action, void (^then)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.karaoke.title", @"Karaoke") message:message preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    if (action) [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { then(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:action ? SGL(@"common.cancel", @"Cancel") : SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

- (void)tapped {
    if ([self toldWhatIsMissing]) return;
    if (!SGSingOn()) {
        [self turnOn];
        return;
    }
    SGSetSingOn(NO);
}

// What keeps Sing from running, said with what would let it: NO when nothing does.
- (BOOL)toldWhatIsMissing {
    switch (SGSingCurrentState()) {
        case SGSingStateUnavailable:
            tell(SGSingMissing(), nil, nil);
            return YES;
        case SGSingStateNoModel:
            tell([NSString stringWithFormat:SGL(@"settings.sing.button.nomodel_format", @"Karaoke turns the vocals down with a voice model that runs on this iPhone. Download it now (%@)? It is best over Wi-Fi.%@"),
                  SGSingModelSizeText(), SGSingModelError() ? [NSString stringWithFormat:SGL(@"settings.sing.button.lasterror_format", @"\n\nThe last try failed: %@"), SGSingModelError()] : @""],
                 SGL(@"settings.karaoke.model.action.download", @"Download"), ^{
                     SGSingDownloadModel();
                     // Downloaded for the mic, so the mic is on once it is in.
                     SGSetSingOn(YES);
                 });
            return YES;
        case SGSingStateDownloading:
            tell(SGSingStatusDetail(), SGL(@"settings.sing.button.stop_download", @"Stop the download"), ^{ SGSingCancelModelDownload(); });
            return YES;
        case SGSingStateFailed:
            tell(SGSingStatusDetail(), SGL(@"settings.sing.button.turn_off", @"Turn Karaoke off"), ^{ SGSetSingOn(NO); });
            return YES;
        default:
            return NO;
    }
}

#pragma mark - the swipes

// Vertical only: a sideways drag is left to the tap and the views around.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (recognizer != _swipe) return [super gestureRecognizerShouldBegin:recognizer];
    CGPoint speed = [_swipe velocityInView:self];
    return fabs(speed.y) > fabs(speed.x);
}

// A vertical swipe on the mic is the mic's: the lyrics' and the player's recognizers around it wait for it to fail.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return recognizer == _swipe && other.view && other.view != _button && [_button isDescendantOfView:other.view];
}

// From where the finger came down, since a pan's translation leaves out the way it went before it began.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (recognizer == _swipe) _swipeFrom = [touch locationInView:self].y;
    return YES;
}

// Measured in the mic, which stays put, not in the button the glyph moves with.
- (void)swiped:(UIPanGestureRecognizer *)swipe {
    CGFloat distance = [swipe locationInView:self].y - _swipeFrom;
    switch (swipe.state) {
        case UIGestureRecognizerStateBegan:
            [_impact prepare];
            [self follow:distance];
            break;
        case UIGestureRecognizerStateChanged:
            [self follow:distance];
            break;
        case UIGestureRecognizerStateEnded: {
            CGFloat speed = [swipe velocityInView:self].y;
            BOOL up = distance <= -kSwipeDistance || (distance < 0 && speed <= -kSwipeSpeed);
            BOOL down = distance >= kSwipeDistance || (distance > 0 && speed >= kSwipeSpeed);
            [self settle:up || down];
            if (up || down) [self pickLevel:up ? kVocalsOnly : kVocalsGone];
            break;
        }
        default:
            [self settle:NO];
    }
}

// The glyph goes a little way with the finger, the band giving less the further it is pulled.
- (void)follow:(CGFloat)distance {
    if (SGRReduceMotion()) return;
    _button.transform = CGAffineTransformMakeTranslation(0, kFollowLimit * distance / (fabs(distance) + kSwipeDistance));
}

// Back from where the finger took it, with a pop for a swipe that picked a mode.
- (void)settle:(BOOL)picked {
    if (SGRReduceMotion() || !singViewIsActive(self)) {
        _button.transform = CGAffineTransformIdentity;
        return;
    }
    if (picked) _button.transform = CGAffineTransformScale(_button.transform, kPickPop, kPickPop);
    SGRAnimate(SGRMotionPress, ^{ self->_button.transform = CGAffineTransformIdentity; }, nil);
}

// The slider opens where the level was and slides to the pick, which turns Sing on if it is off.
- (void)pickLevel:(float)level {
    if ([self toldWhatIsMissing]) return;
    [_impact impactOccurred];
    [self showPanel];
    SGSetSingLevel(level);
    [self levelChanged];
    if (!SGSingOn()) [self turnOn];
}

#pragma mark - the slider

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    [self showPanel];
}

- (void)showPanel {
    if (!_panel) {
        _panel = [UIView new];
        _panel.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _panel.layer.anchorPoint = CGPointMake(0.5, 1);   // its bottom edge, over the mic
        _slider = [UISlider new];
        _slider.minimumValue = 0;
        _slider.maximumValue = 2;
        _slider.transform = CGAffineTransformMakeRotation(-M_PI_2);
        // Turned upright it has no reading direction: right to left it would start at the top.
        _slider.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        _slider.accessibilityLabel = SGL(@"settings.karaoke.card.vocals.a11y", @"Vocals");
        [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(holdPanel) forControlEvents:UIControlEventTouchDown];
        [_slider addTarget:self action:@selector(letPanelGo) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_panel addSubview:_slider];
        _mark = [UIView new];
        _mark.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
        _mark.userInteractionEnabled = NO;
        [_panel insertSubview:_mark belowSubview:_slider];
        _feedback = [UISelectionFeedbackGenerator new];
        _level = [UILabel new];
        _level.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _level.textColor = [UIColor colorWithWhite:1 alpha:0.8];
        _level.textAlignment = NSTextAlignmentRight;
        _level.isAccessibilityElement = NO;
        [self addSubview:_panel];
        [self addSubview:_level];
        _slider.alpha = _mark.alpha = _level.alpha = 0;
        SGRShowGlass([self placePanel], NO);
        if (!SGRReduceMotion()) _panel.transform = CGAffineTransformMakeScale(kPanelEnterScale, kPanelEnterScale);
    }
    _slider.minimumTrackTintColor = SGRAccentColor() ?: UIColor.systemGreenColor;
    _slider.value = SGSingLevel();
    [self showLevelAnimated:NO];
    UIView *glass = [self placePanel];
    _panelShown = YES;
    // The fade answers the hold at once; the growth is motion, which Reduce Motion leaves out.
    SGRAnimate(SGRMotionRespond, ^{
        SGRShowGlass(glass, YES);
        self->_slider.alpha = self->_mark.alpha = self->_level.alpha = 1;
    }, nil);
    SGRAnimateLayout(self, ^{ self->_panel.transform = CGAffineTransformIdentity; }, nil);
    [self letPanelGo];
}

// Bounds and a center rather than a frame, since the capsule can be under its entering scale.
- (UIView *)placePanel {
    CGFloat width = self.bounds.size.width, top = -kPanelGap - kPanelHeight;
    _panel.bounds = CGRectMake(0, 0, width, kPanelHeight);
    _panel.center = CGPointMake(width / 2, -kPanelGap);
    UIView *glass = SGRGlassCapsuleInside(_panel, &kPanelGlassKey, _panel.bounds.size, NO);
    _slider.bounds = CGRectMake(0, 0, kPanelHeight - 24, 31);
    _slider.center = CGPointMake(width / 2, kPanelHeight / 2);
    // The slider is centered, so As sung, the middle of its range, is the capsule's middle.
    _mark.frame = CGRectMake((width - kMarkWidth) / 2, kPanelHeight / 2 - 0.5, kMarkWidth, 1);
    _level.frame = CGRectMake(width - kLevelWidth, top - kLevelHeight - 4, kLevelWidth, kLevelHeight);
    return glass;
}

// The words crossfade when the level jumps; under the finger they keep up with it.
- (void)showLevelAnimated:(BOOL)animated {
    NSString *text = SGSingLevelText(_slider.value);
    _slider.accessibilityValue = text;
    if ([text isEqualToString:_level.text]) return;
    if (!animated) {
        _level.text = text;
        return;
    }
    [UIView transitionWithView:_level duration:SGRCrossfade
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{ self->_level.text = text; } completion:nil];
}

// Near As sung the thumb holds there, with a tick as it catches; the finger drags it on out of the band.
- (void)slid {
    BOOL caught = fabsf(_slider.value - 1) <= kAsSungCatch;
    if (caught) _slider.value = 1;
    if (caught && !_caught) [_feedback selectionChanged];
    _caught = caught;
    SGSetSingLevel(roundf(_slider.value / kLevelStep) * kLevelStep);
    [self showLevelAnimated:NO];
    [self levelChanged];
}

- (void)holdPanel {
    [_hide invalidate];
    _hide = nil;
    _caught = fabsf(_slider.value - 1) <= kAsSungCatch;
    [_feedback prepare];
}

- (void)letPanelGo {
    [_hide invalidate];
    _hide = nil;
    if (!_panelShown || !singViewIsActive(self)) return;
    __weak SGRSingButton *weakSelf = self;
    _hide = [NSTimer scheduledTimerWithTimeInterval:kPanelStays repeats:NO block:^(NSTimer *timer) { [weakSelf hidePanel]; }];
}

// Out faster than it came, and without shrinking: nothing is watched on its way out.
- (void)hidePanel {
    if (!_panelShown) return;
    SGRAnimate(SGRMotionRespond, ^{ [self panelGone]; }, ^(BOOL finished) {
        if (!self->_panelShown && !SGRReduceMotion()) self->_panel.transform = CGAffineTransformMakeScale(kPanelEnterScale, kPanelEnterScale);
    });
}

// The capsule's glass and the slider gone, in whatever animation the caller has open.
- (void)panelGone {
    _panelShown = NO;
    [_hide invalidate];
    _hide = nil;
    SGRShowGlass(SGRGlassCapsuleInside(_panel, &kPanelGlassKey, _panel.bounds.size, NO), NO);
    _slider.alpha = _mark.alpha = _level.alpha = 0;
}

// The slider sits outside the button's bounds, above it, and takes touches while it shows.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (_panelShown && CGRectContainsPoint(_panel.frame, point)) return YES;
    return [super pointInside:point withEvent:event];
}

@end
