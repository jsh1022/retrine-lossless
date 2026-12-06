// 9.1.90's ownership contract: one property animator, setup before start/pause, UIKit progress,
// Spotify's finish/cancel intent and its completion. No production-private geometry helpers.
static CGFloat recordedFactor;
#ifdef COVER_TRANSITION_ONLY
static dispatch_block_t atCapture;
#endif
static CGFloat originalFactor;
static id<UITimingCurveProvider> recordedTiming, originalTiming;
static NSUInteger continuations;
static void (*continueUIKit)(id, SEL, id<UITimingCurveProvider>, CGFloat);
static void recordContinue(id object, SEL selector, id<UITimingCurveProvider> timing, CGFloat factor) {
    recordedFactor = factor;
    recordedTiming = timing;
    continuations++;
    continueUIKit(object, selector, timing, factor);
}

@interface MorphUIKitBoundary : NSObject
@end
@implementation MorphUIKitBoundary
+ (void)load {
    // +load precedes Logos constructors: record what the hook hands to UIKit, not its input.
    Method method = class_getInstanceMethod(UIViewPropertyAnimator.class, @selector(continueAnimationWithTimingParameters:durationFactor:));
    continueUIKit = (void *)method_setImplementation(method, (IMP)recordContinue);
}
@end

@interface CompactContext : NSObject <UIViewControllerContextTransitioning>
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIViewController *from, *to;
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic) BOOL cancelled, completed, result;
@property (nonatomic) NSInteger completions;
@property (nonatomic) BOOL captureClaim;
@property (nonatomic) BOOL reenterOnRelease;
@property (nonatomic) BOOL missingMini, detachedMini;
@property (nonatomic, copy) dispatch_block_t atCompletion;
@end
@implementation CompactContext
- (BOOL)isAnimated { return YES; }
- (BOOL)transitionWasCancelled { return self.cancelled; }
- (UIModalPresentationStyle)presentationStyle { return UIModalPresentationFullScreen; }
- (CGAffineTransform)targetTransform { return CGAffineTransformIdentity; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqual:UITransitionContextFromViewKey] ? self.from.view : self.to.view;
}
- (CGRect)initialFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (CGRect)finalFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (void)updateInteractiveTransition:(CGFloat)p {}
- (void)finishInteractiveTransition { self.interactive = NO; }
- (void)cancelInteractiveTransition { self.cancelled = YES; self.interactive = NO; }
- (void)pauseInteractiveTransition {}
- (void)completeTransition:(BOOL)didComplete {
    self.completions++;
    self.completed = YES;
    self.result = didComplete;
    if (self.atCompletion) self.atCompletion();
    self.atCompletion = nil;
}
@end

@interface CompactPresentedController : UIViewController
@end
@implementation CompactPresentedController
- (BOOL)isBeingPresented { return YES; }
@end

// The alternate owner still performs Spotify's transition, but exposes no overlayView ivar.
// Compile the same fixture methods against its renamed storage, not a subclass inheriting the ivar.
#if MORPH_UNSUPPORTED_OWNER
#define overlayView unsupportedOverlayStorage
#endif
@interface _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition : NSObject {
@public
    UIViewPropertyAnimator *animator;
    CompactContext *transitionContext;
    UIView *overlayView, *npbSnapshotView, *tabBarSnapshotView, *blockingContentView;
    CGRect npbFrame;
}
- (void)animateTransition:(CompactContext *)context;
- (void)startInteractiveTransition:(CompactContext *)context;
- (NSTimeInterval)transitionDuration:(CompactContext *)context;
- (void)releaseCancelling:(BOOL)cancel;
@end
@implementation _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition
- (NSTimeInterval)transitionDuration:(CompactContext *)context { return 0.30; }
- (void)setup:(CompactContext *)context {
#ifdef COVER_TRANSITION_ONLY
    atCapture();
#else
    context.captureClaim = sg_claims.count > 0;
#endif
    transitionContext = context;
    BOOL presenting = context.to.isBeingPresented;
    overlayView = presenting ? context.to.view : context.from.view;
    npbFrame = CGRectMake(0, 697, 390, 64); // Device trace: same top as the card, different width/height.
    npbSnapshotView = context.missingMini ? nil : [[UIView alloc] initWithFrame:npbFrame];
    npbSnapshotView.alpha = 0;
    tabBarSnapshotView = [UIView new];
    blockingContentView = [UIView new];
    if (npbSnapshotView && !context.detachedMini) [context.containerView addSubview:npbSnapshotView];
    [context.containerView addSubview:tabBarSnapshotView];
    [context.containerView addSubview:blockingContentView];
    UIView *overlay = overlayView, *bar = npbSnapshotView;
    if (presenting) {
        overlay.frame = CGRectOffset(context.containerView.bounds, 0, 697);
        overlay.alpha = 0;
    }
    animator = [[UIViewPropertyAnimator alloc] initWithDuration:0.30 curve:UIViewAnimationCurveEaseOut animations:^{
        overlay.frame = CGRectOffset(context.containerView.bounds, 0, presenting ? 0 : 697);
        overlay.alpha = presenting ? 1 : 0;
        bar.alpha = presenting ? 0 : 1;
    }];
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        if (context.transitionWasCancelled) {
            overlay.frame = context.containerView.bounds;
            overlay.alpha = 1;
        } else if (!presenting) {
            [overlay removeFromSuperview];
            [context.containerView removeFromSuperview];
        }
        [context completeTransition:!context.transitionWasCancelled];
    }];
}
- (void)animateTransition:(CompactContext *)context {
    if (animator && transitionContext == context) return;
    [self setup:context];
    [animator startAnimation];
}
- (void)startInteractiveTransition:(CompactContext *)context { [self setup:context]; [animator pauseAnimation]; }
- (void)releaseCancelling:(BOOL)cancel {
    if (cancel) [transitionContext cancelInteractiveTransition];
    else [transitionContext finishInteractiveTransition];
    if (transitionContext.reenterOnRelease) [self animateTransition:transitionContext];
    animator.reversed = cancel;
    CGFloat fraction = animator.fractionComplete;
    originalTiming = [[UICubicTimingParameters alloc] initWithAnimationCurve:2];
    originalFactor = cancel ? fraction : 1 - fraction;
    [animator continueAnimationWithTimingParameters:originalTiming durationFactor:originalFactor];
}
@end

#if MORPH_UNSUPPORTED_OWNER
#undef overlayView
#endif

@interface CompactPan : UIPanGestureRecognizer
@property (nonatomic) CGFloat progress, velocity;
@property (nonatomic) UIGestureRecognizerState testState;
@end
@implementation CompactPan
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, self.progress * 697 + 41); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(0, self.velocity * 697); }
- (UIGestureRecognizerState)state { return self.testState; }
@end

@interface _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator : NSObject
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *transition;
@property (nonatomic) BOOL cancel;
- (void)handleDismissPan:(CompactPan *)pan;
- (void)scrollPanAction:(CompactPan *)pan;
@end
@implementation _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)handleDismissPan:(CompactPan *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.transition->animator.fractionComplete = [pan translationInView:pan.view].y / 697;
        [self.transition->transitionContext updateInteractiveTransition:pan.progress];
    } else {
        [self.transition releaseCancelling:self.cancel];
    }
}
- (void)scrollPanAction:(CompactPan *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.transition->animator.fractionComplete = pan.progress;
        [self.transition->transitionContext updateInteractiveTransition:pan.progress];
    } else [self handleDismissPan:pan];
}
@end

#ifndef COVER_TRANSITION_ONLY
static void nearValue(CGFloat actual, CGFloat expected, NSString *what) {
    if (!(fabs(actual - expected) <= 0.15))
        HARNESS_FAIL(@"%@ expected %.6f, got %.6f", what, expected, actual);
}
static void afterFrames(void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), block);
}

@interface CompactChecks : NSObject
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) CompactContext *context;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *transition;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator *coordinator;
@property (nonatomic, strong) CompactPan *pan;
@property (nonatomic) NSTimeInterval declaredDuration;
@property (nonatomic) BOOL cropCheck;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *native;
@property (nonatomic, weak) UIButton *control;
@property (nonatomic, strong) CADisplayLink *observedLink;
@property (nonatomic, strong) id observedTarget;
@property (nonatomic) SEL observedTick;
@property (nonatomic) BOOL regular;
@property (nonatomic) NSInteger variant;
@end
@implementation CompactChecks
- (void)fixtureInteractive:(BOOL)interactive opening:(BOOL)opening {
    if (self.native) { [self.native->animator stopAnimation:YES]; self.native = nil; }
    for (UIView *view in self.window.rootViewController.view.subviews) [view removeFromSuperview];
    UIView *root = self.window.rootViewController.view;
    UIButton *card = [[UIButton alloc] initWithFrame:CGRectMake(8, 697, 374, 56)];
    [root addSubview:card];
    sg_card = card;
    sg_barArt = nil;
    sg_cover = nil;
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    if (self.regular) container.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
    [root addSubview:container];
    CompactContext *context = [CompactContext new];
    context.missingMini = self.variant == 1;
    context.detachedMini = self.variant == 2;
    context.containerView = container;
    context.from = [UIViewController new];
    context.to = opening ? [CompactPresentedController new] : [UIViewController new];
    context.from.view = [[UIView alloc] initWithFrame:container.bounds];
    context.from.view.backgroundColor = UIColor.blackColor;
    if (opening) {
        context.to.view = [[UIView alloc] initWithFrame:container.bounds];
        [container addSubview:context.to.view];
    } else {
        [container addSubview:context.from.view];
    }
    UIView *player = opening ? context.to.view : context.from.view;
    UIButton *control = [[UIButton alloc] initWithFrame:CGRectMake(24, 490, 42, 44)];
    [player addSubview:control];
    self.control = control;
    sg_stage = self.variant == 4;
    if (self.cropCheck) {
        sg_art = markedCover();
        UIView *mini = [[UIView alloc] initWithFrame:CGRectMake(8,8,40,40)];
        [card addSubview:mini];
        sg_barArt = mini;
        UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(24,115,342,342)];
        [player addSubview:slot];
        sg_cover = slot;
        UIView *proxy = [[UIView alloc] initWithFrame:slot.bounds];
        [slot addSubview:proxy];
        sg_proxy = proxy;
        _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView *holder =
            [[_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView alloc] initWithFrame:slot.bounds];
        holder->image = sg_art;
        [holder addSubview:[UIImageView new]];
        [proxy addSubview:holder];
        [holder layoutIfNeeded];
        checkCoverPixels(container.layer, slot.frame, @"ordinary rest");
        switch (self.variant) {
            case 1: sg_card = nil; break;
            case 2: [card removeFromSuperview]; break;
            case 3: sg_art = nil; break;
            case 4: slot.alpha = 0; break;
            case 5: {
                AVPlayerLayer *video = [AVPlayerLayer playerLayerWithPlayer:nil];
                video.frame = slot.bounds;
                [slot.layer addSublayer:video];
                break;
            }
            case 6:
                slot.layer.cornerRadius = slot.bounds.size.width / 2;
                slot.clipsToBounds = YES;
                break;
        }
    }
    context.interactive = interactive;
    self.context = context;
    self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
    self.declaredDuration = [self.transition transitionDuration:context]; // UIKit asks before setup.
    self.coordinator = [_TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator new];
    self.coordinator.transition = self.transition;
    self.pan = [CompactPan new];
    [context.from.view addGestureRecognizer:self.pan];
    self.observedLink = nil;
    self.observedTarget = nil;
    Method factory = class_getClassMethod(CADisplayLink.class, @selector(displayLinkWithTarget:selector:));
    IMP original = method_getImplementation(factory);
    IMP capture = imp_implementationWithBlock(^CADisplayLink *(id cls, id target, SEL tick) {
        CADisplayLink *link = ((id (*)(id, SEL, id, SEL))original)(cls,
            @selector(displayLinkWithTarget:selector:), target, tick);
        if ([target isKindOfClass:NSClassFromString(@"SGRMorphFollower")]) {
            self.observedTarget = target;
            self.observedTick = tick;
            self.observedLink = link;
        }
        return link;
    });
    method_setImplementation(factory, capture);
    if (interactive) [self.transition startInteractiveTransition:context];
    else [self.transition animateTransition:context];
    method_setImplementation(factory, original);
    imp_removeBlock(capture);
    HARNESS_CHECK(context.captureClaim);
    if (interactive && !opening) {
        CompactContext *reference = [CompactContext new];
        reference.missingMini = context.missingMini;
        reference.detachedMini = context.detachedMini;
        reference.containerView = [[UIView alloc] initWithFrame:container.frame];
        [root insertSubview:reference.containerView atIndex:0];
        reference.from = [UIViewController new]; reference.to = [UIViewController new];
        reference.from.view.frame = reference.containerView.bounds;
        [reference.containerView addSubview:reference.from.view];
        self.native = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
        [self.native setup:reference];
        [self.native->animator pauseAnimation];
    }
}
- (void)drag:(CGFloat)p velocity:(CGFloat)velocity {
    self.pan.progress = p;
    self.pan.velocity = velocity;
    self.pan.testState = UIGestureRecognizerStateChanged;
    [self.coordinator scrollPanAction:self.pan];
    if (self.native) self.native->animator.fractionComplete = p;
}
- (CGRect)drawn:(UIView *)view {
    CALayer *shown = view.layer.presentationLayer;
    return shown ? [shown convertRect:shown.bounds toLayer:self.window.layer.presentationLayer] : CGRectNull;
}
- (void)rigidPlayer:(UIView *)player {
    CGRect face = [self drawn:player], art = [self drawn:sg_cover], control = [self drawn:self.control];
    nearValue(face.size.width, 390, @"rigid player width");
    nearValue(face.size.height, 844, @"rigid player height");
    nearValue(art.size.width, 342, @"rigid sleeve width");
    nearValue(art.size.height, 342, @"rigid sleeve height");
    nearValue(art.origin.x - face.origin.x, 24, @"sleeve x on player");
    nearValue(art.origin.y - face.origin.y, 115, @"sleeve y on player");
    nearValue(control.origin.x - face.origin.x, 24, @"control x on player");
    nearValue(control.origin.y - face.origin.y, 490, @"control y on player");
    nearValue(control.size.width, 42, @"rigid control width");
    nearValue(control.size.height, 44, @"rigid control height");
}
- (void)nativeFade {
    UIView *player = self.context.from.view, *bar = self.transition->npbSnapshotView;
    HARNESS_CHECK(!player.layer.mask && !bar.hidden && !sg_claims.count && !self.observedLink);
    CGFloat a = self.native->transitionContext.from.view.layer.presentationLayer.opacity;
    HARNESS_CHECK(a > 0 && a < 1);
    HARNESS_CHECK(fabs(player.layer.presentationLayer.opacity - a) < .001);
    if (self.context.missingMini || self.context.detachedMini) {
        HARNESS_CHECK(!bar.window && !self.native->npbSnapshotView.window);
    } else {
        CGFloat b = self.native->npbSnapshotView.layer.presentationLayer.opacity;
        HARNESS_CHECK(b > 0 && b < 1 && fabs(bar.layer.presentationLayer.opacity - b) < .001);
    }
}
- (void)held:(NSInteger)index {
    static const CGFloat positions[] = {.02, .23, .47};
    CGFloat p = positions[index];
    [self drag:p velocity:1];
    afterFrames(^{
        UIView *player = self.context.from.view;
        [self rigidPlayer:player];
        nearValue([self drawn:player].origin.y, 697*p, @"scroll displacement accepted by Spotify");
        [self nativeFade];
        if (!index) checkCoverPixels(self.context.containerView.layer.presentationLayer, [self drawn:sg_cover], @"native first drag frame");
        if (index < 2) [self held:index+1];
        else {
            [self drag:.53 velocity:2];
            [self release:YES then:^{
                checkCoverPixels(self.context.containerView.layer, CGRectMake(24,115,342,342), @"rest after cancellation");
                [self nearEnd:.99];
            }];
        }
    });
}
- (void)release:(BOOL)cancel then:(dispatch_block_t)next {
    __weak UIButton *control = self.control;
    __weak UIWindow *window = self.window;
    self.context.atCompletion = ^{
        UIView *target = cancel ? control : sg_card;
        CGPoint at = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:window];
        UIView *hit = [window hitTest:at withEvent:nil];
        if (!target || hit != target) HARNESS_FAIL(@"completion hit at %@: expected %@, got %@",
            NSStringFromCGPoint(at), target, hit);
    };
    self.coordinator.cancel = cancel;
    self.pan.testState = UIGestureRecognizerStateEnded;
    NSUInteger count = continuations;
    [self.coordinator handleDismissPan:self.pan];
    HARNESS_CHECK(continuations == count + 1 && recordedTiming == originalTiming && recordedFactor == originalFactor);
    HARNESS_CHECK(!self.context.from.view.layer.mask && !sg_claims.count && self.context.containerView.layer.speed != 1.5);
    HarnessWhen(@"Spotify completes its decision", ^BOOL { return self.context.completed; }, ^{
        HARNESS_CHECK(self.context.completions == 1 && self.context.result != cancel && !sg_claims.count);
        next();
    });
}
- (void)nearEnd:(CGFloat)p {
    [self fixtureInteractive:YES opening:NO];
    self.context.reenterOnRelease = YES;
    [self drag:p velocity:2];
    afterFrames(^{
        [self release:NO then:^{
            HARNESS_CHECK(fabs(recordedFactor - (1-p)) < .000001);
            if (p < 1) [self nearEnd:1]; else [self regrab:NO];
        }];
    });
}
- (void)regrab:(BOOL)cancel {
    [self fixtureInteractive:YES opening:NO];
    self.context.containerView.layer.speed = .5;
    [self drag:.25 velocity:2];
    afterFrames(^{
        [self.transition releaseCancelling:NO];
        HARNESS_CHECK(recordedTiming == originalTiming && recordedFactor == originalFactor);
        HarnessWhen(@"running forward settle", ^BOOL {
            return self.context.completed || [self drawn:self.context.from.view].origin.y > 180;
        }, ^{
            HARNESS_CHECK(!self.context.completed);
            [self.transition->animator pauseAnimation];
            self.context.interactive = YES;
            [self drag:.39 velocity:1];
            afterFrames(^{
                [self rigidPlayer:self.context.from.view];
                [self nativeFade];
                [self release:cancel then:^{
                    if (!cancel) [self regrab:YES]; else [self stopped:0 running:NO];
                }];
            });
        });
    });
}
- (void)tapCheck {
    [self fixtureInteractive:NO opening:NO];
    BOOL music = SGHidden(@"spotifyglass.redesign.player.musicClose");
    HARNESS_CHECK(self.declaredDuration == .30 && self.transition->animator.duration == self.declaredDuration);
    HARNESS_CHECK(self.context.containerView.layer.speed == (music ? 1 : 1.5));
    UIViewPropertyAnimator *running = self.transition->animator;
    __weak id owner = self.transition;
    [running pauseAnimation];
    running.fractionComplete = .55;
    afterFrames(^{
        UIView *player = self.context.from.view;
        UIImageView *flyer = self.flyer;
        HARNESS_CHECK(flyer && sg_cover.alpha == 0);
        checkCoverPixels(self.context.containerView.layer.presentationLayer, flyer.layer.presentationLayer.frame, @"tap flight crop");
        UIView *mask = player.maskView;
        if (music) {
            nearValue(mask.layer.presentationLayer.bounds.size.width, 390, @"Music tap sides");
            nearValue(mask.layer.presentationLayer.bounds.size.height, 460.65, @"Music tap foot");
        } else nearValue(player.layer.mask.presentationLayer.bounds.size.width, 381.2, @"classic tap sides");
        [running continueAnimationWithTimingParameters:nil durationFactor:1];
        self.coordinator.transition = nil;
        self.transition = nil;
        __block BOOL advancedWithoutOwner = NO;
        HarnessWhen(@"tap close releases artwork", ^BOOL {
            if (music && !owner && running.isRunning && !self.context.completed) {
                if (player.maskView != mask || self.flyer != flyer || !sg_coverHeld || sg_cover.alpha != 0 || sg_claims.count != 1)
                    HARNESS_FAIL(@"running Music tap lost its visuals when the transition owner was released");
                CALayer *shown = mask.layer.presentationLayer;
                if (shown && shown.bounds.size.height < 460) advancedWithoutOwner = YES;
            }
            return self.context.completed && !sg_claims.count;
        }, ^{
            HARNESS_CHECK(!owner && (!music || advancedWithoutOwner));
            HARNESS_CHECK(running.state == UIViewAnimatingStateInactive && self.context.result && self.context.completions == 1);
            HARNESS_CHECK(!player.layer.mask && !self.flyer && !sg_coverHeld && sg_cover.alpha == 1);
            [self protectedPathsCheck];
        });
    });
}
- (void)stopped:(NSInteger)variant running:(BOOL)running {
    self.variant = variant;
    [self fixtureInteractive:YES opening:NO];
    [self drag:.33 velocity:2];
    afterFrames(^{
        [self nativeFade];
        if (running) [self.transition releaseCancelling:NO];
        [self.transition->animator stopAnimation:YES];
        afterFrames(^{
            HARNESS_CHECK(self.context.completions == 0 && !self.context.from.view.layer.mask &&
                !self.transition->npbSnapshotView.hidden && !self.observedLink && !sg_claims.count);
            HARNESS_CHECK(sg_cover.alpha == (variant == 4 ? 0 : 1) && self.context.containerView.layer.speed == 1);
            if (!running) [self stopped:variant running:YES];
            else if (variant < 6) [self stopped:variant+1 running:NO];
            else { self.variant = 0; [self interrupted:NO]; }
        });
    });
}
- (UIImageView *)flyer {
    for (UIView *v in self.context.containerView.subviews)
        if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image == sg_art) return (id)v;
    return nil;
}
- (void)interrupted:(BOOL)reparent {
    [self fixtureInteractive:YES opening:YES];
    [self drag:.35 velocity:1];
    afterFrames(^{
        UIView *overlay = self.context.to.view;
        CALayer *mask = overlay.layer.mask.presentationLayer;
        nearValue(mask ? mask.bounds.size.width : [self drawn:overlay].size.width, 379.6, @"interactive open face");
        CGFloat artWidth = [self drawn:self.flyer].size.width;
        HARNESS_CHECK(artWidth > 40 && artWidth < 342 && sg_cover.alpha == 0);
        CAFrameRateRange range = self.observedLink.preferredFrameRateRange;
        HARNESS_CHECK(range.minimum == 80 && range.maximum == 120 && range.preferred == 120);
        [self drag:.72 velocity:1];
        afterFrames(^{
            nearValue(overlay.layer.mask.presentationLayer.bounds.size.width, 385.52, @"growing open face");
            UIImageView *oldArt = self.flyer;
            HARNESS_CHECK([self drawn:oldArt].size.width > artWidth);
            _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *openingOwner = self.transition;
            UIViewPropertyAnimator *opening = self.transition->animator;
            CompactContext *openingContext = self.context;
            CompactContext *close = [CompactContext new];
            close.from = self.context.to; close.to = [UIViewController new];
            close.interactive = YES;
            close.containerView = self.context.containerView;
            if (reparent) {
                close.containerView = [[UIView alloc] initWithFrame:self.context.containerView.frame];
                [self.context.containerView.superview addSubview:close.containerView];
                [close.containerView addSubview:overlay];
                [self.context.containerView removeFromSuperview];
            }
            self.context = close;
            self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
            self.coordinator.transition = self.transition;
            [self.transition startInteractiveTransition:close];
            HARNESS_CHECK(!oldArt.superview && !overlay.layer.mask && sg_cover.alpha == 1 && !sg_claims.count);
            SEL tick = self.observedTick, finish = NSSelectorFromString(@"finish");
            ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget,tick,self.observedLink);
            ((void (*)(id,SEL))[self.observedTarget methodForSelector:finish])(self.observedTarget,finish);
            afterFrames(^{
                // The paused native open still contributes its presentation-layer position.
                CGFloat initialY = [self drawn:overlay].origin.y;
                [self drag:.47 velocity:1];
                afterFrames(^{
                    openingContext.interactive = NO;
                    [openingOwner animateTransition:openingContext];
                    if (overlay.layer.mask || self.flyer || sg_coverHeld)
                        HARNESS_FAIL(@"superseded open reinstalled its visuals on the native close");
                    [self rigidPlayer:overlay];
                    nearValue([self drawn:overlay].origin.y - initialY, .47*697, @"single displacement during interruption");
                    HARNESS_CHECK(!overlay.layer.mask && sg_cover.alpha == 1 && !self.flyer);
                    [self drag:1 velocity:1];
                    afterFrames(^{
                        nearValue([self drawn:overlay].origin.y - initialY, 697, @"single displacement at full drag");
                        [self rigidPlayer:overlay];
                        [opening continueAnimationWithTimingParameters:nil durationFactor:1];
                        HarnessWhen(@"native opening finishes underneath the held close", ^BOOL { return openingContext.completed; }, ^{
                            afterFrames(^{
                                nearValue([self drawn:overlay].origin.y, 697, @"native close endpoint");
                                [self release:NO then:^{
                                    if (!reparent) [self interrupted:YES];
                                    else [self tapCheck];
                                }];
                            });
                        });
                    });
                });
            });
        });
    });
}
- (void)protectedPathsCheck {
    [self fixtureInteractive:NO opening:YES];
    HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
    HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
    HARNESS_CHECK(self.context.containerView.layer.speed == 1);
    HARNESS_CHECK(!self.context.to.view.maskView && self.context.to.view.layer.mask);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_CHECK(self.context.completed && !self.context.to.view.layer.mask);
        sg_card = nil;
        self.context.from = self.context.to;
        self.context.to = [UIViewController new];
        self.context.from.view.frame = self.context.containerView.bounds;
        self.context.from.view.alpha = 1;
        self.context.completed = NO;
        self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
        [self.transition animateTransition:self.context];
        HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
        HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
        HARNESS_CHECK(!self.context.from.view.layer.mask && self.context.containerView.layer.speed == 1);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            HARNESS_CHECK(self.context.completed && self.context.result);
            [self fallback:NO];
        });
    });
}
- (void)fallback:(BOOL)regular {
    self.regular = regular;
    sg_reduced = !regular;
    [self fixtureInteractive:NO opening:NO];
    HARNESS_CHECK(!self.context.from.view.layer.mask && !self.observedLink && !sg_claims.count);
    HarnessWhen(@"unmodified Spotify tap", ^BOOL { return self.context.completed; }, ^{
        HARNESS_CHECK(self.context.completions == 1 && self.context.result);
        if (!regular) [self fallback:YES];
        else { NSLog(@"[morph] PASS native drag/fade, release/cancel/re-grab/stop, interactive open, interruption, tap and fallback"); exit(0); }
    });
}
- (void)unsupportedOwnerCheck {
    [self fixtureInteractive:NO opening:NO];
    if (fabs(self.declaredDuration - 0.30) > 0.0001)
        HARNESS_FAIL(@"unsupported owner duration expected 0.30, got %.2f", self.declaredDuration);
    HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
    HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
    // The original follower, not Music-close geometry or its clock, still handles the close.
    HARNESS_CHECK(!self.context.from.view.maskView && self.context.from.view.layer.mask);
    HARNESS_CHECK(self.context.containerView.layer.speed == 1.5);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_CHECK(self.context.completed && self.context.result);
        HARNESS_CHECK(!self.context.from.view.layer.mask && self.context.containerView.layer.speed == 1);
        NSLog(@"[morph] PASS unsupported owner keeps original duration, animator and follower with switch on");
        exit(0);
    });
}
- (void)run {
    class_replaceMethod(UIScreen.class, NSSelectorFromString(@"_displayCornerRadius"),
                        imp_implementationWithBlock(^CGFloat(id screen) { return 55; }), "d@:");
#if MORPH_UNSUPPORTED_OWNER
    [self unsupportedOwnerCheck];
    return;
#endif
    self.cropCheck = YES;
    [self fixtureInteractive:YES opening:NO];
    HARNESS_CHECK(self.declaredDuration == .30 && self.transition->animator.duration == self.declaredDuration);
    [self held:0];
}
@end

static void runCompactChecks(UIWindow *window) {
    static CompactChecks *checks;
    checks = [CompactChecks new];
    checks.window = window;
    afterFrames(^{ [checks run]; });
}
#endif
