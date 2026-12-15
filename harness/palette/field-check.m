// Production field and flow layers, with palette completions delivered in a chosen order.
#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRFlow.h"
#import "Redesigned/Kit/SGRFluid.h"
#import "Redesigned/Kit/SGRPalette.h"

UIColor *SGRAccentColor(void) { return UIColor.greenColor; }
BOOL SGRPlayerIsTransitioning(void) { return NO; }
void SGRObservePlayerTransition(id owner, void (^changed)(id)) {}
UIColor *SGRFieldColorFor(UIColor *color) { return color; }

// Only Fluid's visibility/ownership is exercised, not its renderer.
@implementation SGRFluidLayer
- (void)setArtwork:(UIImage *)image animated:(BOOL)animated {}
@end

@interface SGRPalette ()
@property (nonatomic, readwrite) UIColor *fieldColor;
@property (nonatomic, readwrite) NSArray<UIColor *> *flowColors;
@property (nonatomic, readwrite) UIImage *backdrop;
@end

static NSMutableArray<void (^)(void)> *pending;
// During the inactive-track check the still field asks for a backdrop and the accent asks for flow.
static NSMutableArray<UIImage *> *fieldRequests, *accentRequests;
static BOOL active = YES;
static BOOL sg_resigned = NO;
BOOL SGRArtworkAppIsActive(void) { return active; }
static NSUInteger accents;
static BOOL SGRPlayerFollowsCover(void) { return YES; }
static void SGRPlayerSetCoverAccent(UIColor *color) { accents++; }
#include "follow-cover.inc"

@implementation SGRPalette
+ (void)paletteForImage:(UIImage *)image request:(SGRPaletteRequest)request completion:(void (^)(SGRPalette *))completion {
    if (request.flow) [accentRequests addObject:image];
    else [fieldRequests addObject:image];
    SGRPalette *palette = [SGRPalette new];
    palette.fieldColor = request.flow ? UIColor.cyanColor : UIColor.redColor;
    if (request.backdropSize.width > 0) {
        palette.backdrop = image;
        palette.fieldColor = UIColor.greenColor;
    }
    if (request.flow) palette.flowColors = @[UIColor.blueColor, UIColor.blueColor, UIColor.blueColor,
                                           UIColor.blueColor, UIColor.blueColor];
    [pending addObject:^{ completion(palette); }];
}
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong completion:(void (^)(UIColor *))completion {
    fprintf(stderr, "FAIL unexpected tint request\n");
    exit(1);
}
@end

static NSArray *takeReplies(void) {
    NSArray *replies = [pending copy];
    [pending removeAllObjects];
    return replies;
}

static void deliver(NSArray *replies) {
    for (void (^reply)(void) in replies) reply();
}

static BOOL showsFlow(SGRArtworkField *field) {
    for (CALayer *layer in field.layer.sublayers) {
        if ([layer isKindOfClass:SGRFlowLayer.class] && !layer.hidden &&
            ((SGRFlowLayer *)layer).baseColor != nil) return YES;
    }
    return NO;
}

static BOOL showsBackdrop(SGRArtworkField *field, UIImage *image) {
    for (CALayer *layer in field.layer.sublayers) {
        if (!layer.hidden && layer.contents == (__bridge id)image.CGImage) return YES;
    }
    return NO;
}

static int failures;
static void check(BOOL passed, const char *description) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", description);
    if (!passed) failures++;
}

static NSArray<CALayer *> *discsOf(SGRFlowLayer *flow) {
    NSMutableArray *discs = [NSMutableArray array];
    for (CALayer *layer in flow.sublayers) {
        if ([layer isKindOfClass:CAGradientLayer.class] && [((CAGradientLayer *)layer).type isEqual:kCAGradientLayerRadial])
            [discs addObject:layer];
    }
    return discs;
}

// How far the disc that moved most is from where `from` has it, and the discs' places now.
static CGFloat moved(SGRFlowLayer *flow, NSArray<NSValue *> *from, NSArray<NSValue *> **now) {
    NSMutableArray *places = [NSMutableArray array];
    CGFloat most = 0;
    NSArray<CALayer *> *discs = discsOf(flow);
    for (NSUInteger i = 0; i < discs.count; i++) {
        CGPoint p = discs[i].position;
        [places addObject:[NSValue valueWithCGPoint:p]];
        if (i < from.count) most = MAX(most, hypot(p.x - from[i].CGPointValue.x, p.y - from[i].CGPointValue.y));
    }
    if (now) *now = places;
    return most;
}

static void spin(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// The drift is stepped by the layer, not played by the render server: an animation there draws the whole screen
// again on every frame (21% of an iPhone 13 Pro's GPU under the player, measured). The layer is in no window here,
// so only its own steps can move the discs.
static void checkDrift(void) {
    SGRFlowLayer *flow = [SGRFlowLayer layer];
    flow.frame = CGRectMake(0, 0, 300, 500);
    [flow layoutIfNeeded];
    NSArray<NSValue *> *rest, *drifted, *held;
    moved(flow, nil, &rest);
    spin(0.4);
    check(rest.count == 5 && moved(flow, rest, NULL) == 0, "a flow that was never started stays at rest");
    flow.moving = YES;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
    while (moved(flow, rest, NULL) <= 1 && deadline.timeIntervalSinceNow > 0) spin(.02);
    check(moved(flow, rest, &drifted) > 1, "a moving flow drifts, by the layer's own steps");
    flow.moving = NO;
    moved(flow, nil, &drifted);
    spin(0.4);
    check(moved(flow, drifted, &held) == 0, "a stopped flow holds its picture");
    flow.moving = YES;
    check(moved(flow, held, NULL) < 1, "starting again carries on from the held picture");
    flow.moving = NO;
}

@interface HarnessSceneStub : NSObject
@property (nonatomic) UISceneActivationState activationState;
@end
@implementation HarnessSceneStub
@end

@interface HarnessSceneWindow : UIView
@property (nonatomic, strong) HarnessSceneStub *windowScene;
@end
@implementation HarnessSceneWindow
@end

@interface HarnessAttachedField : SGRArtworkField
@property (nonatomic) BOOL attached;
@property (nonatomic, strong) HarnessSceneWindow *hostWindow;
@end
@implementation HarnessAttachedField
- (UIWindow *)window { return _hostWindow ? (UIWindow *)_hostWindow : (self.attached ? (UIWindow *)self : nil); }
- (UIWindowScene *)windowScene { return nil; }
@end

static void checkSceneOnlyBackgroundAndMove(UIImage *image, UIImage *second) {
    active = YES;
    sg_resigned = NO;
    HarnessSceneStub *sceneA = [HarnessSceneStub new];
    sceneA.activationState = UISceneActivationStateForegroundActive;
    HarnessSceneStub *sceneB = [HarnessSceneStub new];
    sceneB.activationState = UISceneActivationStateForegroundActive;
    HarnessSceneWindow *windowA = [[HarnessSceneWindow alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    windowA.windowScene = sceneA;
    HarnessSceneWindow *windowB = [[HarnessSceneWindow alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    windowB.windowScene = sceneB;

    HarnessAttachedField *field = [[HarnessAttachedField alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    field.hostWindow = windowA;
    field.flows = YES;
    [field didMoveToWindow];
    [field setArtwork:image identity:@"scene1" animated:NO];
    deliver(takeReplies());
    check(field.artworkMoving, "active scene starts flow motion");

    __block NSUInteger backdropCalls = 0;
    field.backdropChanged = ^(NSTimeInterval duration) { backdropCalls++; };
    accentRequests = [NSMutableArray array];

    // Scene A backgrounds while app stays active (another scene such as CarPlay keeps app active).
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:sceneA];
    check(!field.artworkMoving, "scene-only background stops flow while app stays active");
    check(backdropCalls == 1, "scene-only background delivers backdropChanged(0) to stop ink sampler");

    // Track change while in backgrounded scene defers palette work.
    [field setArtwork:second identity:@"scene2" animated:NO];
    check(accentRequests.count == 0, "backgrounded scene defers field palette work");

    // Moving field to an active scene flushes deferred palette and resumes motion without app activation.
    field.hostWindow = windowB;
    [field didMoveToWindow];
    check(accentRequests.count == 1 && accentRequests.firstObject == second,
          "moving field from backgrounded scene to active scene flushes deferred palette");
    check(field.artworkMoving, "moving field to active scene resumes flow motion");
    deliver(takeReplies());

    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:sceneA];
    field.hostWindow = nil;
    [field didMoveToWindow];
}

static SGRFlowLayer *flowLayerOf(SGRArtworkField *field) {
    for (CALayer *layer in field.layer.sublayers) {
        if ([layer isKindOfClass:SGRFlowLayer.class]) return (SGRFlowLayer *)layer;
    }
    return nil;
}

static void checkResignWhileAccessorActive(UIImage *image, UIImage *second) {
    active = YES;
    sg_resigned = NO;
    HarnessAttachedField *field = [[HarnessAttachedField alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    field.attached = YES;
    field.flows = YES;
    [field setArtwork:image identity:@"flow1" animated:NO];
    deliver(takeReplies());
    [field layoutIfNeeded];
    SGRFlowLayer *flow = flowLayerOf(field);
    check(flow != nil && field.artworkMoving && flow.moving, "attached flow field starts moving while active");

    NSArray<NSValue *> *start = nil, *drifted = nil, *held = nil;
    moved(flow, nil, &start);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (moved(flow, start, NULL) <= 1 && deadline.timeIntervalSinceNow > 0) spin(.02);
    check(moved(flow, start, &drifted) > 1, "attached flow timer advances discs while active");

    // Resign while SGRArtworkAppIsActive() still reports YES: motion must stop synchronously on main and hold its frame.
    [pending removeAllObjects];
    [fieldRequests removeAllObjects];
    [accentRequests removeAllObjects];
    sg_resigned = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    check(!field.artworkMoving && !flow.moving, "resign stops flow synchronously even while accessor says active");
    moved(flow, nil, &drifted);

    // Queued power notification, layout pass, and cover accent update while resigned must not restart flow or fetch.
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    [field setNeedsLayout];
    [field layoutIfNeeded];
    [field setArtwork:second identity:@"flow2" animated:YES];
    followCover(second, @"flow2");
    spin(0.3);
    check(!field.artworkMoving && !flow.moving && moved(flow, drifted, &held) == 0 && !pending.count,
          "queued power update, layout and artwork change keep flow stopped and frame held while resigned");

    // Transitioning to background and delivering another power update keeps flow stopped.
    active = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    spin(0.25);
    check(!field.artworkMoving && !flow.moving && moved(flow, held, NULL) == 0,
          "backgrounded flow stays stopped after queued power update");

    // Reactivation resumes the real flow timer and resolves the deferred palette/accent once.
    active = YES;
    sg_resigned = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    resumeCoverAccent();
    __block BOOL resumed = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ resumed = YES; });
    while (!resumed) spin(.01);
    check(field.artworkMoving && flow.moving, "reactivation resumes eligible flow motion");
    check(accentRequests.count == 2 && accentRequests.firstObject == second && accentRequests.lastObject == second,
          "reactivation fetches deferred flow palette and cover accent once for latest cover");
    deliver(takeReplies());
    deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (moved(flow, held, NULL) <= 0.5 && deadline.timeIntervalSinceNow > 0) spin(.02);
    check(moved(flow, held, NULL) > 0.5, "resumed flow timer advances discs again after activation");
    field.attached = NO;
    [field didMoveToWindow];
}

int main(void) {
    @autoreleasepool {
        pending = [NSMutableArray array];
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
        UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blueColor setFill];
            UIRectFill(CGRectMake(0, 0, 8, 8));
        }];
        SGRArtworkField *field = [[SGRArtworkField alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
        [field setArtwork:image identity:@"cover" animated:NO];
        NSArray *oldStill = takeReplies();
        field.flows = YES;
        deliver(takeReplies());
        check(showsFlow(field), "artwork supplied before Colours configuration becomes a visible flow");
        deliver(oldStill);
        check(showsFlow(field) && ![field.fieldColor isEqual:UIColor.redColor],
              "a late still-mode palette cannot overwrite the Colours field");

        // A completed palette must not make the same artwork permanently ineligible for another mode.
        field.flows = NO;
        deliver(takeReplies());
        field.flows = YES;
        [field setArtwork:image identity:@"cover" animated:NO];
        deliver(takeReplies());
        check(showsFlow(field), "retained artwork restores Colours after a completed mode change");

        SGRArtworkField *returning = [[SGRArtworkField alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
        returning.flows = YES;
        [returning setArtwork:image identity:@"cover" animated:NO];
        NSArray *oldFlow = takeReplies();
        returning.flows = NO;
        deliver(takeReplies());
        deliver(oldFlow);
        check(!showsFlow(returning) && [returning.fieldColor isEqual:UIColor.redColor],
              "leaving Colours retires its pending palette and applies the still-mode palette");

        SGRArtworkField *fluid = [[SGRArtworkField alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
        fluid.showsBackdrop = YES;
        fluid.fluid = YES;
        [fluid setArtwork:image identity:@"cover" animated:NO];
        NSArray *oldFluid = takeReplies();
        fluid.fluid = NO;
        [fluid setArtwork:image identity:@"cover" animated:NO];
        deliver(takeReplies());
        check(showsBackdrop(fluid, image), "Fluid to Still restores the retained cover without a new track");
        deliver(oldFluid);
        check(showsBackdrop(fluid, image) && [fluid.fieldColor isEqual:UIColor.greenColor],
              "a late Fluid-mode palette cannot replace the restored still palette");

        fluid.fluid = YES;
        BOOL covered = !showsBackdrop(fluid, image);
        fluid.fluid = NO;
        deliver(takeReplies());
        check(covered && showsBackdrop(fluid, image),
              "a completed still backdrop returns after another Fluid round trip");
        // A still-only field never registered the motion observers. It must resume too.
        SGRArtworkField *still = [[SGRArtworkField alloc] initWithFrame:field.bounds];
        still.showsBackdrop = YES;
        [still setArtwork:image identity:@"first" animated:NO];
        followCover(image, @"first");
        NSArray *late = takeReplies();
        fieldRequests = [NSMutableArray array];
        accentRequests = [NSMutableArray array];
        active = NO;
        UIImage *second = [UIImage imageWithCGImage:image.CGImage];
        UIImage *latest = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill];
            UIRectFill(CGRectMake(0, 0, 8, 8));
        }];
        [still setArtwork:second identity:@"second" animated:NO];
        followCover(second, @"second");
        [still setArtwork:latest identity:@"latest" animated:NO];
        followCover(latest, @"latest");
        check(!pending.count, "inactive track changes request neither a field palette nor a cover accent");
        active = YES;
        for (int i = 0; i < 2; i++) {
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            resumeCoverAccent();
        }
        __block BOOL resumed = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ resumed = YES; });
        while (!resumed) spin(.01);
        check(fieldRequests.count == 1 && fieldRequests.firstObject == latest, "activation reads one field palette for the last cover");
        check(accentRequests.count == 1 && accentRequests.firstObject == latest, "activation reads one accent for the last cover");
        deliver(takeReplies());
        deliver(late);
        check(showsBackdrop(still, latest) && accents == 1, "late field and accent replies cannot overwrite the last cover");
        checkResignWhileAccessorActive(image, latest);
        checkSceneOnlyBackgroundAndMove(image, latest);
        checkDrift();
        printf("%d failed\n", failures);
        return failures ? 1 : 0;
    }
}
