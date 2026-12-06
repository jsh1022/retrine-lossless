#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-wait.h"
#define COVER_TRANSITION_ONLY
#import "../morph/compact.inc"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"

@interface _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController : UIViewController
@property(nonatomic) NSUInteger appearances, departures;
@end
@implementation _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; self.appearances++; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; self.departures++; }
@end

@interface AppearanceDriver : NSObject <UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
@property(nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
@property(nonatomic) BOOL opening;
@end
@implementation AppearanceDriver
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented
    presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source { _opening = YES; return self; }
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    _opening = NO; return self;
}
- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForPresentation:(id)animator { return _interaction; }
- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:(id)animator { return _interaction; }
- (NSTimeInterval)transitionDuration:(id)context { return .2; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)ctx {
    UIView *from = [ctx viewForKey:UITransitionContextFromViewKey];
    UIView *to = [ctx viewForKey:UITransitionContextToViewKey];
    if (_opening) { [ctx.containerView addSubview:to]; to.alpha = 0; }
    else if (to) [ctx.containerView insertSubview:to belowSubview:from];
    UIView *moving = _opening ? to : from;
    [UIView animateWithDuration:[self transitionDuration:ctx] animations:^{ moving.alpha = self.opening ? 1 : 0; }
        completion:^(BOOL finished) { [ctx completeTransition:!ctx.transitionWasCancelled]; moving.alpha = 1; }];
}
@end

CGRect SGRPlayerCoverFrameIn(UIView *host) { return CGRectMake(20,80,260,260); }
void SGRPlayerSetCoverHidden(BOOL hidden) {}
CGFloat SGRPlayerCoverScale(void) { return 1; }
BOOL SGRPlayerCoverHidden(void) { return NO; }
SGRArtworkField *SGRPlayerField(void) { return nil; }
BOOL SGRPlayerBackdropShowing(void) { return NO; }
UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) { return [UIImage systemImageNamed:@"square.fill"]; }
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"fixture.picture";

void CoverFixtureAwaitRelease(void);
@class AVPlayer;
void CoverFixtureClose(UIView *root, BOOL interactive, BOOL cancel, BOOL (^noGraph)(void), AVPlayer *(^playing)(void)) {
    CompactContext *ctx = [CompactContext new];
    ctx.interactive = interactive;
    ctx.reenterOnRelease = interactive;
    ctx.containerView = [[UIView alloc] initWithFrame:root.bounds];
    ctx.containerView.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
    [root addSubview:ctx.containerView];
    ctx.from = [UIViewController new]; ctx.to = [UIViewController new];
    ctx.from.view.frame = ctx.containerView.bounds;
    [ctx.containerView addSubview:ctx.from.view];
    _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
    atCapture = ^{ HARNESS_CHECK(noGraph()); };
    @autoreleasepool {
        if (interactive) [transition startInteractiveTransition:ctx];
        else [transition animateTransition:ctx];
    }
    atCapture = nil;
    __weak AVPlayer *held = nil;
    if (interactive) {
        transition->animator.fractionComplete = .4;
        CFTimeInterval pastEnd = CACurrentMediaTime() + [transition transitionDuration:ctx] * 2;
        HARNESS_AWAIT(CACurrentMediaTime() >= pastEnd && playing());
        HARNESS_CHECK(ctx.interactive && !ctx.completed);
        held = playing();
        [transition releaseCancelling:cancel];
        HARNESS_CHECK(held && playing() == held);
    }
    HARNESS_AWAIT(ctx.completed);
    HARNESS_CHECK(ctx.result == !cancel && ctx.completions == 1);
    if (interactive) HARNESS_CHECK(held && playing() == held);
    [ctx.containerView removeFromSuperview];
}
void CoverFixtureAssertVeto(UIView *);
@interface AttachedClose : _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController
@property(nonatomic, copy) void (^finish)(id);
@end
@implementation AttachedClose
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return (id)self; }
- (BOOL)animateAlongsideTransition:(id)animation completion:(void (^)(id))completion { self.finish = completion; return YES; }
- (BOOL)isCancelled { return NO; }
@end

@interface ManualAppearanceParent : UIViewController
@end
@implementation ManualAppearanceParent
- (BOOL)shouldAutomaticallyForwardAppearanceMethods { return NO; }
@end

void CoverFixtureAttachedClose(UIView *root, dispatch_block_t requestCover, BOOL (^playing)(void)) {
    UIViewController *presenter = root.window.rootViewController;
    ManualAppearanceParent *parent = [ManualAppearanceParent new];
    [presenter addChildViewController:parent];
    [root addSubview:parent.view];
    [parent didMoveToParentViewController:presenter];
    AttachedClose *unit = [AttachedClose new];
    [parent addChildViewController:unit];
    @autoreleasepool {
        [unit beginAppearanceTransition:YES animated:NO];
        [parent.view addSubview:unit.view];
        [unit didMoveToParentViewController:parent];
        [unit endAppearanceTransition];
        requestCover();
        [unit beginAppearanceTransition:NO animated:YES];
        HARNESS_CHECK(unit.finish && unit.view.window && !playing());
        unit.finish(unit); unit.finish = nil;
        [unit endAppearanceTransition];
    }
    HARNESS_AWAIT(playing());
    [unit willMoveToParentViewController:nil];
    [unit.view removeFromSuperview];
    [unit removeFromParentViewController];
    [parent willMoveToParentViewController:nil];
    [parent.view removeFromSuperview];
    [parent removeFromParentViewController];
}

void CoverFixtureAppearance(UIView *root, BOOL cancel, BOOL (^noGraph)(void)) {
    _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController *unit = [_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController new];
    unit.view.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
    unit.modalPresentationStyle = UIModalPresentationFullScreen;
    AppearanceDriver *driver = [AppearanceDriver new];
    unit.transitioningDelegate = driver;
    UIViewController *presenter = root.window.rootViewController;
    if (cancel) driver.interaction = [UIPercentDrivenInteractiveTransition new];
    @autoreleasepool { [presenter presentViewController:unit animated:cancel completion:nil]; }
    if (cancel) {
        HARNESS_AWAIT(unit.transitionCoordinator.isInteractive && unit.view.window);
        [driver.interaction updateInteractiveTransition:.45];
        HARNESS_CHECK(noGraph());
        CoverFixtureAwaitRelease();
        [driver.interaction cancelInteractiveTransition];
    } else {
        HARNESS_AWAIT(unit.appearances == 1);
        HARNESS_CHECK(noGraph());
        CoverFixtureAwaitRelease();
        CoverFixtureAssertVeto(unit.view);
        driver.interaction = [UIPercentDrivenInteractiveTransition new];
        [unit dismissViewControllerAnimated:YES completion:nil];
        HARNESS_AWAIT(unit.transitionCoordinator.isInteractive);
        [driver.interaction updateInteractiveTransition:.45];
        HARNESS_CHECK(noGraph());
        [driver.interaction cancelInteractiveTransition];
        HARNESS_AWAIT(unit.appearances == 2 && !unit.transitionCoordinator);
        CoverFixtureAssertVeto(unit.view);
        driver.interaction = nil;
        [unit dismissViewControllerAnimated:YES completion:nil];
    }
    HARNESS_AWAIT(unit.departures && !presenter.presentedViewController);
}
