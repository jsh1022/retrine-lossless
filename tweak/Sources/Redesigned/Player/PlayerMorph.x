// Player redesign: the player grows out of the now playing bar's card and the cover flies out of the
// card's artwork, the way the Music app opens its player, instead of Spotify's slide up and fade.
//
// CompactOverlayTransition owns the player's frame, the bar crossfade and completion. The morph
// follows the presented layer on open and classic tap close. Music tap close adds keyframes to
// Spotify's animator. A dragged close, including its release or reversal, is entirely Spotify's.
//
// Skipped on a regular width (Spotify's iPad branch), with Reduce Motion on, or while the bar has no
// card (hidden, not styled yet): Spotify's own transition then runs untouched.
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Player.h"

static const CGFloat kScreenRadiusFallback = 55;
// Exported here so the settings row and the transition use the same preference.
NSString *const SGRKeyPlayerMusicClose = @"spotifyglass.redesign.player.musicClose";
static const NSInteger kMusicCloseSteps = 20;
static BOOL sMusicCloseEnabled;
static char kMorphOwner, kEnteredTransitions;

static CGFloat lerp(CGFloat a, CGFloat b, CGFloat t) {
    return a + (b - a) * t;
}

static CGRect lerpRect(CGRect a, CGRect b, CGFloat t) {
    return CGRectMake(lerp(a.origin.x, b.origin.x, t), lerp(a.origin.y, b.origin.y, t),
                      lerp(a.size.width, b.size.width, t), lerp(a.size.height, b.size.height, t));
}

// 0 until `from`, 1 from `to`, eased between.
static CGFloat ramp(CGFloat from, CGFloat to, CGFloat t) {
    CGFloat x = MIN(1, MAX(0, (t - from) / (to - from)));
    return x * x * (3 - 2 * x);
}

static CGFloat screenRadius(void) {
    static CGFloat radius;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        radius = kScreenRadiusFallback;
        @try {
            id value = [UIScreen.mainScreen valueForKey:@"_displayCornerRadius"];
            if ([value respondsToSelector:@selector(doubleValue)] && [value doubleValue] > 0) radius = [value doubleValue];
        } @catch (__unused NSException *e) {}
    });
    return radius;
}

@protocol SGRMorphEnding <NSObject>
- (void)finish;
@end

@interface SGRMorphRoute : NSObject
@property (nonatomic, weak) id<SGRMorphEnding> visual;
@end
@implementation SGRMorphRoute
@end

@interface SGRPlayerMorph : NSObject <SGRMorphEnding>
@property (nonatomic, readonly) CGFloat restY;
- (void)beginMusicClose;
- (void)addMusicCloseKeyframes:(NSTimeInterval)duration;
@end

@implementation SGRPlayerMorph {
    __weak UIView *_container, *_overlay;
    UIView *_sheet;
    UIImageView *_cover;
    CALayer *_mask, *_previousMask;
    CATransform3D _previousContents, _placedContents;
    BOOL _placed, _retired;
    CGRect _card, _barArtwork;
    CGFloat _cardRadius, _barArtworkRadius;
    id _overlayColor; // ARC owns the layer's original CGColor even if the transition is abandoned
    BOOL _coverHidden;
    UIView *_musicMask, *_dim;
    CGRect _musicOpenFrame, _musicCoverFrame;
    CGAffineTransform _musicOpenTransform;
    CGFloat _musicOpenAlpha;
}

// Where the player's top edge rests when it has become the bar: 9.1.90's CompactOverlayTransition slides it down only
// that far (y 727 of 874), not off the screen.
- (CGFloat)restY {
    return CGRectGetMinY(_card);
}

- (instancetype)initWithContainer:(UIView *)container overlay:(UIView *)overlay bar:(UIView *)bar {
    CGFloat radius = 0;
    CGRect card = SGRNowPlayingCardFrameIn(container, &radius);
    if (CGRectIsNull(card) || CGRectIsEmpty(card)) return nil;
    if (!(self = [super init])) return nil;
    [SGRExtraCovers() claim:self active:YES];
    _container = container;
    _overlay = overlay;
    _card = card;
    _cardRadius = radius;
    _barArtwork = SGRNowPlayingArtworkFrameIn(container, &_barArtworkRadius);

    _sheet = [[UIView alloc] initWithFrame:card];
    _sheet.userInteractionEnabled = NO;
    _sheet.backgroundColor = SGRPlayerBackdropShowing() ? UIColor.blackColor : SGRPlayerField().fieldColor ?: UIColor.blackColor;
    _sheet.layer.cornerCurve = kCACornerCurveContinuous;
    _sheet.clipsToBounds = YES;
    [container insertSubview:_sheet belowSubview:overlay];

    // The player's own paint is not a sublayer, so the content's transform would leave it where Spotify
    // put the player, a band below the sheet's top edge; the sheet paints instead.
    _overlayColor = (__bridge id)overlay.layer.backgroundColor;
    overlay.layer.backgroundColor = NULL;

    _mask = [CALayer layer];
    _mask.backgroundColor = UIColor.blackColor.CGColor;
    _mask.cornerCurve = kCACornerCurveContinuous;
    _previousMask = overlay.layer.mask;
    _previousContents = overlay.layer.sublayerTransform;
    overlay.layer.mask = _mask;

    if (bar.superview == container) [container bringSubviewToFront:bar];

    UIImage *artwork = SGRNowPlayingArtwork(NULL, NULL);
    if (artwork && !CGRectIsNull(_barArtwork)) {
        _cover = [UIImageView new];
        SGAlbumCoverMarkOwnedImageView(_cover);
        _cover.image = artwork;
        _cover.userInteractionEnabled = NO;
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        _cover.layer.cornerCurve = kCACornerCurveContinuous;
        [container addSubview:_cover];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshFlyingCover) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    }

    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: card %@ r=%.0f, artwork %@, cover %@, screen r=%.0f", NSStringFromCGRect(card), radius,
                            NSStringFromCGRect(_barArtwork), _cover ? @"flown" : @"not flown", screenRadius());
    return self;
}

- (void)refreshFlyingCover { _cover.image = SGRNowPlayingArtwork(NULL, NULL); }

- (void)apply:(CGFloat)t {
    UIView *container = _container, *overlay = _overlay;
    if (!container || !overlay) return;
    t = MIN(1, MAX(0, t));
    // The model frame is already at the end. Before the first drawn frame the player is at the bar and transparent.
    CALayer *drawn = overlay.layer.presentationLayer;
    CGPoint origin = drawn ? drawn.frame.origin : CGPointMake(overlay.frame.origin.x, self.restY);
    CGFloat opacity = drawn ? drawn.opacity : 0;
    CGRect full = container.bounds;
    CGRect sheet = lerpRect(_card, full, t);
    CGFloat radius = lerp(_cardRadius, screenRadius(), t);
    CGFloat scale = full.size.width > 0 ? sheet.size.width / full.size.width : 1;
    CGSize size = overlay.bounds.size;
    CGPoint middle = CGPointMake(size.width / 2, size.height / 2);
    CGPoint target = CGPointMake(sheet.origin.x - origin.x, sheet.origin.y - origin.y);
    // A point q of the player lands at middle + scale * (q - middle) + shift; the top left at target.
    CGPoint shift = CGPointMake(target.x - middle.x + scale * middle.x, target.y - middle.y + scale * middle.y);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [UIView performWithoutAnimation:^{
        overlay.layer.sublayerTransform = CATransform3DIdentity;
        CGRect coverInPlayer = SGRPlayerCoverFrameIn(overlay);

        self->_placedContents = CATransform3DScale(CATransform3DMakeTranslation(shift.x, shift.y, 0), scale, scale, 1);
        overlay.layer.sublayerTransform = self->_placedContents;
        self->_placed = YES;
        self->_mask.frame = CGRectMake(target.x, target.y, sheet.size.width, sheet.size.height);
        self->_mask.cornerRadius = radius;

        self->_sheet.frame = sheet;
        self->_sheet.layer.cornerRadius = radius;
        // The sheet is the player's own paint, so it fades with the player Spotify fades against its bar stand-in.
        self->_sheet.alpha = opacity;

        if (self->_cover) {
            // Worked out relative to the sheet, so the cover stays on it the whole way rather than
            // heading for where the player's cover is while that is still below the screen.
            CGRect from = CGRectOffset(self->_barArtwork, -self->_card.origin.x, -self->_card.origin.y);
            // The player's cover is held hidden from the first frame, laid out or not: the first open lays it out
            // between two frames of the morph, and it is hidden in that layout pass (PlayerArtwork.x).
            if (!self->_coverHidden) {
                SGRPlayerSetCoverHidden(YES);
                self->_coverHidden = YES;
            }
            if (CGRectIsNull(coverInPlayer)) {
                self->_cover.hidden = YES;
            } else {
                CGRect to = CGRectMake(middle.x + scale * (coverInPlayer.origin.x - middle.x) + shift.x + origin.x,
                                       middle.y + scale * (coverInPlayer.origin.y - middle.y) + shift.y + origin.y,
                                       coverInPlayer.size.width * scale, coverInPlayer.size.height * scale);
                self->_cover.hidden = NO;
                to = CGRectOffset(to, -sheet.origin.x, -sheet.origin.y);
                self->_cover.frame = CGRectOffset(lerpRect(from, to, t), sheet.origin.x, sheet.origin.y);
                // The cover's corners are drawn under its paused shrink too.
                self->_cover.layer.cornerRadius = lerp(self->_barArtworkRadius, SGRRadiusArtwork * SGRPlayerCoverScale() * scale, t);
                // Over a clip or lyric stage the player's cover is hidden: the flown one fades out on the
                // way there instead of landing on an empty slot.
                self->_cover.alpha = SGRPlayerCoverHidden() ? 1 - ramp(0.6, 1, t) : 1;
            }
        }
    }];
    [CATransaction commit];
}

// Unlike the follower, these views belong to Spotify's property animator. The overlay keeps its
// full-size bounds (and hence its layout); its view transform and a UIView mask supply the clipping.
// No display link writes over the render server, including while the animator is paused/reversed.
- (void)beginMusicClose {
    UIView *overlay = _overlay;
    _musicOpenFrame = overlay.frame;
    _musicOpenTransform = overlay.transform;
    _musicOpenAlpha = overlay.alpha;
    _musicCoverFrame = SGRPlayerCoverFrameIn(_container);
    _musicMask = [UIView new];
    _musicMask.backgroundColor = UIColor.blackColor;
    _musicMask.layer.cornerCurve = kCACornerCurveContinuous;
    overlay.layer.mask = nil;
    overlay.maskView = _musicMask;
    _dim = [[UIView alloc] initWithFrame:_container.bounds];
    _dim.backgroundColor = UIColor.blackColor;
    _dim.userInteractionEnabled = NO;
    [_container insertSubview:_dim belowSubview:_sheet];
    if (_cover && !CGRectIsNull(_musicCoverFrame)) {
        SGRPlayerSetCoverHidden(YES);
        _coverHidden = YES;
    } else {
        [_cover removeFromSuperview];
        _cover = nil;
    }
    [self applyMusicClose:0];
}

- (void)applyMusicClose:(CGFloat)p {
    CGRect full = _container.bounds;
    CGFloat side = ramp(0.70, 1, p), bottom = ramp(0.80, 1, p);
    CGFloat left = lerp(CGRectGetMinX(full), CGRectGetMinX(_card), side);
    CGFloat right = lerp(CGRectGetMaxX(full), CGRectGetMaxX(_card), side);
    CGFloat top = lerp(CGRectGetMinY(full), CGRectGetMinY(_card), p);
    CGFloat foot = lerp(CGRectGetMaxY(full), CGRectGetMaxY(_card), bottom);
    CGRect sheet = CGRectMake(left, top, right - left, foot - top);
    CGFloat radius = MIN(lerp(screenRadius(), _cardRadius, ramp(0.55, 1, p)), sheet.size.height / 2);
    CGFloat scale = sheet.size.width / _overlay.bounds.size.width;
    _sheet.frame = sheet;
    _sheet.layer.cornerRadius = radius;
    _sheet.alpha = 1;
    _overlay.transform = CGAffineTransformMakeScale(scale, scale);
    _overlay.center = CGPointMake(CGRectGetMidX(sheet), top + _overlay.bounds.size.height * scale / 2);
    _musicMask.frame = CGRectMake(0, 0, sheet.size.width / scale, sheet.size.height / scale);
    _musicMask.layer.cornerRadius = radius / scale;
    _overlay.alpha = 1 - ramp(0.80, 1, p);
    _dim.alpha = 0.30 * (1 - p);
    _cover.frame = lerpRect(_musicCoverFrame, _barArtwork, p);
    _cover.layer.cornerRadius = lerp(SGRRadiusArtwork * SGRPlayerCoverScale(), _barArtworkRadius, p);
    _cover.alpha = SGRPlayerCoverHidden() ? ramp(0, 0.4, p) : 1;
}

- (void)addMusicCloseKeyframes:(NSTimeInterval)duration {
    [UIView animateKeyframesWithDuration:duration delay:0
                                options:UIViewKeyframeAnimationOptionCalculationModeLinear animations:^{
        for (NSInteger step = 1; step <= kMusicCloseSteps; step++) {
            [UIView addKeyframeWithRelativeStartTime:(CGFloat)(step - 1) / kMusicCloseSteps
                                   relativeDuration:1.0 / kMusicCloseSteps animations:^{
                [self applyMusicClose:(CGFloat)step / kMusicCloseSteps];
            }];
        }
    } completion:nil];
}

- (void)finish {
    if (_retired) return;
    _retired = YES;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    UIView *overlay = _overlay;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_musicMask) {
        if (overlay.maskView == _musicMask) {
            overlay.maskView = nil;
            overlay.layer.mask = _previousMask;
        }
        overlay.transform = _musicOpenTransform;
        overlay.frame = _musicOpenFrame;
        overlay.alpha = _musicOpenAlpha;
        [_dim removeFromSuperview];
        _dim = nil;
        _musicMask = nil;
    }
    if (_placed && CATransform3DEqualToTransform(overlay.layer.sublayerTransform, _placedContents))
        overlay.layer.sublayerTransform = _previousContents;
    if (overlay.layer.mask == _mask) overlay.layer.mask = _previousMask;
    if (!overlay.layer.backgroundColor) overlay.layer.backgroundColor = (__bridge CGColorRef)_overlayColor;
    _overlayColor = nil;
    [_sheet removeFromSuperview];
    [_cover removeFromSuperview];
    _sheet = nil;
    _mask = _previousMask = nil;
    [CATransaction commit];
    if (_coverHidden) SGRPlayerSetCoverHidden(NO);
    _coverHidden = NO;
    _cover = nil;
    [SGRExtraCovers() claim:self active:NO];
}

@end

#pragma mark - Compact overlay transition

// 9.1.90 presents the player with MainUI_TabBarUIImpl.CompactOverlayTransition, a UIKit animator that moves the
// player up from below the screen (animateTransition:, and startInteractiveTransition: for a drag) with its own
// stand-ins (npbSnapshotView, tabBarSnapshotView; BarTransition.x). A display link reads how far up Spotify's animation
// has the player and morphs to match, so Spotify's frame, alpha and completion stay its own. It is let go once the
// transition is no longer interactive and the player has no animation left and holds still a few frames.
static const CFTimeInterval kGiveUp = 0.9;   // ticking with no move this long; UIKit's whole presentation runs about 0.5 s
static const float kCloseSpeed = 1.5;         // how much faster than Spotify's a close it runs on its own plays
static const CGFloat kDepartedProgress = 0.05; // the player has left the bar once this far up
static const CGFloat kAtRestPt = 1.5;          // the player is back at the bar within this of its rest

@interface SGRMorphFollower : NSObject <SGRMorphEnding>
@property (nonatomic, strong) SGRPlayerMorph *morph;
@property (nonatomic, weak) UIView *container, *overlay;
@property (nonatomic, weak) id<UIViewControllerContextTransitioning> context;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic) NSInteger still;
@property (nonatomic) CGFloat lastY;
@property (nonatomic) CFTimeInterval settledSince;   // when it last moved or was driven by a finger, or began
@property (nonatomic) CFTimeInterval lastTick;
@property (nonatomic) BOOL sped;                     // the container's layer runs at kCloseSpeed until let go
@property (nonatomic) BOOL departed;                 // the player has been seen away from the bar
@end

// The container's clock runs at `speed` from now on, continuing from where its animations are.
static void runAtSpeed(CALayer *layer, float speed) {
    CFTimeInterval now = CACurrentMediaTime(), local = [layer convertTime:now fromLayer:nil];
    layer.speed = speed;
    layer.beginTime = layer.superlayer ? [layer.superlayer convertTime:now fromLayer:nil] : now;
    layer.timeOffset = local;
}

@implementation SGRMorphFollower
- (void)tick:(CADisplayLink *)link {
    if (!self.link) return;
    UIView *container = self.container, *overlay = self.overlay;
    if (!container || !overlay || !overlay.window) {
        [self finish];
        return;
    }
    CALayer *drawn = overlay.layer.presentationLayer;
    CGFloat rest = self.morph.restY > 0 ? self.morph.restY : container.bounds.size.height;
    // An open's first frame has no presentation layer yet and its model already holds the end; Spotify starts it at the bar.
    CGFloat y = drawn ? drawn.frame.origin.y : rest;
    CGFloat t = rest > 0 ? MIN(1, MAX(0, 1 - y / rest)) : 1;
    [self.morph apply:t];
    BOOL interactive = self.context.isInteractive;
    BOOL moved = fabs(y - self.lastY) > 0.5;
    // A cancelled interactive open can leave a completed UIKit animation key on the player after it is back at the bar,
    // which is not motion. Only once the player has left the bar: an open's first frames sit there too, easing out.
    if (t > kDepartedProgress) self.departed = YES;
    BOOL atRest = self.departed && !interactive && fabs(y - rest) < kAtRestPt;
    BOOL moving = moved || interactive || (!atRest && overlay.layer.animationKeys.count > 0);
    self.lastY = y;
    self.still = moving ? 0 : self.still + 1;
    // Let go once still, or kGiveUp after it last moved whatever the layer holds: a mask and a transform left on the player
    // would keep its glass buttons from drawing. Counted from the last move and over ticks only, so a stall of the main
    // thread before the slide (a cold open's first layout) does not use it up.
    CFTimeInterval now = CACurrentMediaTime();
    if (interactive || moved || !self.settledSince || now - self.lastTick > kGiveUp / 4) self.settledSince = now;
    self.lastTick = now;
    if (self.still >= 3 || now - self.settledSince > kGiveUp) [self finish];
}
- (void)finish {
    if (!self.link) return;
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationWillResignActiveNotification object:nil];
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: let go after %.2f s still, %@", CACurrentMediaTime() - self.settledSince, self.still >= 3 ? @"settled" : @"given up");
    [self.link invalidate];
    self.link = nil;
    // Back to 1 from where its animations are, so a close Spotify has not finished does not jump back.
    if (self.sped) runAtSpeed(self.container.layer, 1);
    [self.morph finish];
    self.morph = nil;
}
@end

@interface SGStoredField : NSObject
+ (BOOL)supportsField:(NSString *)name on:(id)object ofClass:(Class)cls;
+ (id)field:(NSString *)name on:(id)object ofClass:(Class)cls;
@end

static UIView *ivarOf(id object, const char *name) {
    return [SGStoredField field:@(name) on:object ofClass:UIView.class];
}

static BOOL hasSnapshotFields(id transition) {
    return [SGStoredField supportsField:@"npbSnapshotView" on:transition ofClass:UIView.class] &&
           [SGStoredField supportsField:@"tabBarSnapshotView" on:transition ofClass:UIView.class];
}

// Only the stored animator started synchronously by an eligible tap close gets keyframes.
static id sMusicTransition;
static id<UIViewControllerContextTransitioning> sMusicContext;
static SGRMorphRoute *sMusicRoute;
static BOOL sMusicClaimed;

static void followTransition(id transition, id<UIViewControllerContextTransitioning> context, SGRMorphRoute *route) {
    if (SGRReduceMotion() || !context || !hasSnapshotFields(transition)) return;
    UIView *container = context.containerView;
    if (container.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *overlay = to.isBeingPresented ? [context viewForKey:UITransitionContextToViewKey] : [context viewForKey:UITransitionContextFromViewKey];
    if (!overlay || overlay.superview != container) return;
    SGRPlayerMorph *morph = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:ivarOf(transition, "npbSnapshotView")];
    if (!morph) return;
    ((UIView *)ivarOf(transition, "tabBarSnapshotView")).alpha = 0;
    SGRMorphFollower *follower = [SGRMorphFollower new];
    follower.morph = morph;
    follower.container = container;
    follower.overlay = overlay;
    follower.context = context;
    follower.lastY = CGFLOAT_MAX;
    if (!to.isBeingPresented) {
        runAtSpeed(container.layer, kCloseSpeed);
        follower.sped = YES;
    }
    follower.link = [CADisplayLink displayLinkWithTarget:follower selector:@selector(tick:)];
    [NSNotificationCenter.defaultCenter addObserver:follower selector:@selector(finish)
                                               name:UIApplicationWillResignActiveNotification object:nil];
    follower.link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    [follower.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    route.visual = follower;
    [follower tick:follower.link];
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: follows CompactOverlayTransition (%@)", to.isBeingPresented ? @"open" : @"close");
}

static BOOL musicCloseSupportedOwner(id transition, id<UIViewControllerContextTransitioning> context) {
    if (!sMusicCloseEnabled || !context ||
        [context viewControllerForKey:UITransitionContextToViewControllerKey].isBeingPresented || SGRReduceMotion() ||
        context.containerView.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return NO;
    if (!hasSnapshotFields(transition) ||
        ![SGStoredField supportsField:@"overlayView" on:transition ofClass:UIView.class]) return NO;
    CGRect card = SGRNowPlayingCardFrameIn(context.containerView, NULL);
    return !CGRectIsNull(card) && !CGRectIsEmpty(card);
}

static void compactTransition(id transition, id<UIViewControllerContextTransitioning> context, BOOL interactive, void (^original)(void)) {
    if (!context) { original(); return; }
    // Re-entry is Spotify continuing the same transition, not another snapshot or visual owner.
    NSHashTable *entered = objc_getAssociatedObject(context, &kEnteredTransitions);
    if ([entered containsObject:transition]) {
        original();
        return;
    }
    if (!entered) {
        entered = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
        objc_setAssociatedObject(context, &kEnteredTransitions, entered, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [entered addObject:transition];
    BOOL opening = [context viewControllerForKey:UITransitionContextToViewControllerKey].isBeingPresented;
    UIView *overlay = [context viewForKey:opening ? UITransitionContextToViewKey : UITransitionContextFromViewKey];
    SGRMorphRoute *previous = objc_getAssociatedObject(overlay, &kMorphOwner);
    [previous.visual finish];
    SGRMorphRoute *route = [SGRMorphRoute new];
    if (overlay) objc_setAssociatedObject(overlay, &kMorphOwner, route, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL nativeClose = !opening && interactive;
    NSObject *setup = [NSObject new];
    [SGRExtraCovers() claim:setup active:YES];
    id previousTransition = sMusicTransition;
    id<UIViewControllerContextTransitioning> previousContext = sMusicContext;
    SGRMorphRoute *previousRoute = sMusicRoute;
    BOOL previousClaimed = sMusicClaimed;
    sMusicTransition = !opening && !nativeClose && musicCloseSupportedOwner(transition, context) ? transition : nil;
    sMusicContext = sMusicTransition ? context : nil;
    sMusicRoute = sMusicTransition ? route : nil;
    sMusicClaimed = NO;
    @try {
        original();
        if (objc_getAssociatedObject(overlay, &kMorphOwner) == route) {
            if (opening) followTransition(transition, context, route);
            else if (!nativeClose && !sMusicClaimed) followTransition(transition, context, route);
        }
    } @finally {
        sMusicTransition = previousTransition;
        sMusicContext = previousContext;
        sMusicRoute = previousRoute;
        sMusicClaimed = previousClaimed;
        [SGRExtraCovers() claim:setup active:NO];
    }
}

%group SGRCompactMorph
%hook _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    compactTransition(self, context, context.isInteractive, ^{
        %orig;
    });
}
- (void)startInteractiveTransition:(id<UIViewControllerContextTransitioning>)context {
    compactTransition(self, context, YES, ^{
        %orig;
    });
}
%end

%end
%group SGRMusicCloseHooks
%hook UIViewPropertyAnimator
- (void)startAnimation {
    if (!NSThread.isMainThread || !sMusicTransition || sMusicClaimed ||
        self != [SGStoredField field:@"animator" on:sMusicTransition ofClass:UIViewPropertyAnimator.class]) {
        %orig;
        return;
    }
    UIView *overlay = ivarOf(sMusicTransition, "overlayView");
    UIView *container = sMusicContext.containerView;
    if (!overlay || overlay != [sMusicContext viewForKey:UITransitionContextFromViewKey] || overlay.superview != container ||
        CGRectIsEmpty(overlay.bounds) || objc_getAssociatedObject(overlay, &kMorphOwner) != sMusicRoute) {
        %orig;
        return;
    }
    SGRPlayerMorph *morph = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay
        bar:ivarOf(sMusicTransition, "npbSnapshotView")];
    if (!morph) {
        %orig;
        return;
    }
    sMusicClaimed = YES;
    sMusicRoute.visual = morph;
    [morph beginMusicClose];
    ((UIView *)ivarOf(sMusicTransition, "tabBarSnapshotView")).alpha = 0;
    NSTimeInterval duration = self.duration;
    [self addAnimations:^{ [morph addMusicCloseKeyframes:duration]; }];
    [self addCompletion:^(__unused UIViewAnimatingPosition position) { [morph finish]; }];
    %orig;
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class compact = NSClassFromString(@"_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition");
    BOOL supported = SGWGMethodMatches(class_getInstanceMethod(compact, @selector(animateTransition:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(compact, @selector(startInteractiveTransition:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(compact, @selector(transitionDuration:)), "d", @[@"@"]);
    sMusicCloseEnabled = supported && SGHidden(SGRKeyPlayerMusicClose);
    if (supported) {
        %init(SGRCompactMorph);
    } else {
        SGLog(@"player morph: compact animator API unavailable");
    }
    if (sMusicCloseEnabled) {
        %init(SGRMusicCloseHooks);
    }
}
