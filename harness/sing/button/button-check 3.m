// The mic button's glyph and gestures, with the fingers of ../../tabbar/touch.m: the Sing mark drawn at a pinned 2x
// display scale for each state and mode, a tap's brief turn of the ring on and its cleanup, a tap off, a swipe up to
// the vocals alone and down to the vocals gone with the slider, the hold's slider beside them, the slider closing
// when anything turns Sing off, and Reduce Motion.
#import <UIKit/UIKit.h>
#import "Redesigned/Lyrics/SGRSingButton.h"
#import "Shared/Sing/Sing.h"
#import "../../harness-wait.h"
#import "../../tabbar/touch.h"

void SGSingHarnessReduceMotion(BOOL reduce);
UIViewController *SGTopController(void);

static void setState(SGSingState state) {
    [NSUserDefaults.standardUserDefaults setInteger:state forKey:@"state"];
    [NSNotificationCenter.defaultCenter postNotificationName:SGSingChangedNotification object:nil];
}

static UIButton *glyphButton(SGRSingButton *mic) { return [mic valueForKey:@"button"]; }
static UIImage *glyphOf(SGRSingButton *mic) { return glyphButton(mic).configuration.image; }
static CAShapeLayer *ringOf(SGRSingButton *mic) { return [mic valueForKey:@"ring"]; }
static BOOL starting(SGRSingButton *mic) { return [mic valueForKey:@"activation"] != nil; }
static BOOL panelShown(SGRSingButton *mic) { return [[mic valueForKey:@"panelShown"] boolValue]; }
static UISlider *sliderOf(SGRSingButton *mic) { return [mic valueForKey:@"slider"]; }
static NSString *levelText(SGRSingButton *mic) { return [[mic valueForKey:@"level"] text]; }

static CGPoint middleOf(UIView *view) {
    return [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:nil];
}

static void idle(NSTimeInterval seconds) {
    NSTimeInterval end = NSProcessInfo.processInfo.systemUptime + seconds;
    HarnessRunUntil(^BOOL { return NSProcessInfo.processInfo.systemUptime >= end; });
}

static BOOL sameColor(UIColor *a, UIColor *b) {
    UITraitCollection *dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
    CGFloat ar, ag, ab, aa, br, bg, bb, ba;
    if (![[a resolvedColorWithTraitCollection:dark] getRed:&ar green:&ag blue:&ab alpha:&aa]) return NO;
    if (![[b resolvedColorWithTraitCollection:dark] getRed:&br green:&bg blue:&bb alpha:&ba]) return NO;
    return fabs(ar - br) < 0.01 && fabs(ag - bg) < 0.01 && fabs(ab - bb) < 0.01 && fabs(aa - ba) < 0.01;
}

static BOOL still(CALayer *layer) {
    if (layer.animationKeys.count) return NO;
    for (CALayer *sublayer in layer.sublayers) if (!still(sublayer)) return NO;
    return YES;
}

// What a glyph's alpha covers, in pixels.
typedef struct {
    double coverage;          // the sum of alpha, in whole pixels
    size_t opaque, edge;      // pixels fully covered, and partly
    size_t faint;             // pixels near 35% alpha
    CGRect ink;               // the box around every covered pixel
    size_t width, height;
    NSData *alpha;
} Ink;

static Ink inkOf(UIImage *image) {
    CGImageRef cg = image.CGImage;
    Ink ink = {.width = CGImageGetWidth(cg), .height = CGImageGetHeight(cg), .ink = CGRectNull};
    NSMutableData *alpha = [NSMutableData dataWithLength:ink.width * ink.height];
    CGContextRef context = CGBitmapContextCreate(alpha.mutableBytes, ink.width, ink.height, 8, ink.width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    CGContextDrawImage(context, CGRectMake(0, 0, ink.width, ink.height), cg);
    CGContextRelease(context);
    const uint8_t *a = alpha.bytes;
    for (size_t y = 0; y < ink.height; y++) {
        for (size_t x = 0; x < ink.width; x++) {
            uint8_t value = a[y * ink.width + x];
            if (!value) continue;
            ink.coverage += value / 255.0;
            if (value == 255) ink.opaque++;
            else ink.edge++;
            if (abs((int)value - 89) <= 20) ink.faint++;
            ink.ink = CGRectUnion(ink.ink, CGRectMake(x, y, 1, 1));
        }
    }
    ink.alpha = alpha;
    return ink;
}

static Ink sg_guide;   // the mark as sung, for the swipes' marks to be told from

// The Sing mark, not a symbol: a template, square, on whole points in the circle, its ink centered and crisp.
static Ink checkMark(SGRSingButton *mic, NSString *what) {
    UIImage *image = glyphOf(mic);
    CGFloat side = mic.bounds.size.width;
    if (!image || image.isSymbolImage) HARNESS_FAIL(@"%@: no drawn Sing mark (%@)", what, image);
    if (image.renderingMode != UIImageRenderingModeAlwaysTemplate) HARNESS_FAIL(@"%@: the mark is not a template", what);
    if (image.scale != 2) HARNESS_FAIL(@"%@: drawn at %gx, not the pinned 2x", what, image.scale);
    CGSize size = image.size;
    if (size.width != size.height || size.width < 0.4 * side || size.width > 0.65 * side)
        HARNESS_FAIL(@"%@: a %@ mark in a %g pt circle", what, NSStringFromCGSize(size), side);
    if (fmod(side - size.width, 2) != 0) HARNESS_FAIL(@"%@: a %g pt mark sits off whole points in %g pt", what, size.width, side);
    Ink ink = inkOf(image);
    CGFloat dx = CGRectGetMidX(ink.ink) - ink.width / 2.0, dy = CGRectGetMidY(ink.ink) - ink.height / 2.0;
    // A pixel at 2x is half a point: the ink's middle within a point of the mark's.
    if (fabs(dx) > 2 || fabs(dy) > 2) HARNESS_FAIL(@"%@: ink off center by %.1f, %.1f px (%@)", what, dx, dy, NSStringFromCGRect(ink.ink));
    if (CGRectGetWidth(ink.ink) < 0.8 * ink.width || CGRectGetHeight(ink.ink) < 0.8 * ink.height)
        HARNESS_FAIL(@"%@: the ink fills only %@ of %zu px", what, NSStringFromCGRect(ink.ink), ink.width);
    // Drawn at its own resolution, solid pixels outnumber the antialiased rim; a scaled-up image is mostly rim.
    if (ink.opaque < ink.edge) HARNESS_FAIL(@"%@: blurred, %zu solid pixels to %zu edge", what, ink.opaque, ink.edge);
    return ink;
}

static void show(SGRSingButton *mic, SGSingState state, float level) {
    SGSetSingLevel(level);
    setState(state);
    [mic layoutIfNeeded];
}

static void checkGlyphs(SGRSingButton *mic) {
    UIColor *accent = UIColor.systemGreenColor;
    show(mic, SGSingStateOff, 1);
    Ink off = checkMark(mic, @"off");
    if (!sameColor(glyphButton(mic).tintColor, UIColor.whiteColor)) HARNESS_FAIL(@"off: tinted %@", glyphButton(mic).tintColor);
    show(mic, SGSingStateSinging, 1);
    Ink guide = checkMark(mic, @"as sung");
    if (!sameColor(glyphButton(mic).tintColor, accent)) HARNESS_FAIL(@"singing: tinted %@, not the accent", glyphButton(mic).tintColor);
    // Off has the head open, on has it solid: the same mark with less ink.
    if (!(off.coverage < guide.coverage) || [off.alpha isEqual:guide.alpha]) HARNESS_FAIL(@"off and on read alike: %.0f and %.0f px", off.coverage, guide.coverage);
    show(mic, SGSingStateSinging, 2);
    Ink vocals = checkMark(mic, @"vocals only");
    if (!(vocals.coverage > guide.coverage)) HARNESS_FAIL(@"vocals only is not bolder than as sung: %.0f and %.0f px", vocals.coverage, guide.coverage);
    show(mic, SGSingStateSinging, 0);
    Ink gone = checkMark(mic, @"vocals gone");
    if (!(gone.coverage < guide.coverage) || gone.faint < gone.width * gone.height / 100)
        HARNESS_FAIL(@"vocals gone has no faint sparkles: %.0f px against %.0f, %zu faint", gone.coverage, guide.coverage, gone.faint);
    if (guide.faint >= gone.faint) HARNESS_FAIL(@"as sung is as faint as vocals gone");
    show(mic, SGSingStateSinging, 0.5);
    if (![inkOf(glyphOf(mic)).alpha isEqual:guide.alpha]) HARNESS_FAIL(@"the vocals at half draw another mark than as sung");

    show(mic, SGSingStateNoModel, 1);
    checkMark(mic, @"no model");
    if (!sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.7])) HARNESS_FAIL(@"no model: not dimmed");
    show(mic, SGSingStateWaiting, 1);
    checkMark(mic, @"waiting");
    if (!sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.7])) HARNESS_FAIL(@"waiting: not dimmed");
    show(mic, SGSingStatePreparing, 1);
    checkMark(mic, @"preparing");
    if (ringOf(mic).opacity != 1) HARNESS_FAIL(@"preparing: no ring");
    show(mic, SGSingStateUnavailable, 1);
    if (!glyphOf(mic).isSymbolImage || !sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.5]))
        HARNESS_FAIL(@"unavailable: not the dimmed struck-through symbol");
    show(mic, SGSingStateFailed, 1);
    if (!glyphOf(mic).isSymbolImage || !sameColor(glyphButton(mic).tintColor, UIColor.systemYellowColor)) HARNESS_FAIL(@"failed: not the yellow warning");

    // The 38 pt circle has its own mark, on whole points and centered as well.
    SGRSingButton *small = [[SGRSingButton alloc] initWithFrame:CGRectMake(20, 200, 38, 38)];
    small.traitOverrides.displayScale = 2;
    [mic.superview addSubview:small];
    [small updateTraitsIfNeeded];
    show(small, SGSingStateSinging, 1);
    checkMark(small, @"38 pt");
    [small removeFromSuperview];
    sg_guide = guide;
    puts("PASS glyphs");
}

static void tapOn(SGRSingButton *mic) {
    SGHarnessTap(mic.window, middleOf(mic));
    HARNESS_AWAIT(SGSingOn());
}

// A tap from off: the ring turns at once and briefly, white over the mark, then gives way to the lit mark.
static void checkTapOn(SGRSingButton *mic) {
    show(mic, SGSingStateOff, 1);
    NSTimeInterval tapped = NSProcessInfo.processInfo.systemUptime;
    tapOn(mic);
    HARNESS_CHECK(starting(mic) && ringOf(mic).opacity == 1);
    HARNESS_CHECK([ringOf(mic) animationForKey:@"turn"] != nil);
    HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.whiteColor));
    HARNESS_AWAIT(!starting(mic));
    NSTimeInterval spun = NSProcessInfo.processInfo.systemUptime - tapped;
    if (spun < 0.3 || spun > 1) HARNESS_FAIL(@"the start turned for %.2f s", spun);
    HARNESS_CHECK(ringOf(mic).opacity == 0 && sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    HARNESS_AWAIT(![ringOf(mic) animationForKey:@"turn"]);
    puts("PASS tap on");
}

// Each way the start can be cut short leaves no timer and nothing turning.
static void startThen(SGRSingButton *mic, NSString *what, BOOL allStill, void (^cut)(void), void (^undo)(void)) {
    show(mic, SGSingStateOff, 1);
    tapOn(mic);
    NSTimer *timer = [mic valueForKey:@"activation"];
    if (!timer.valid) HARNESS_FAIL(@"%@: no start to cut", what);
    cut();
    if (starting(mic) || timer.valid) HARNESS_FAIL(@"%@: the start's timer outlived it", what);
    if ([ringOf(mic) animationForKey:@"turn"]) HARNESS_FAIL(@"%@: the ring still turns", what);
    if (allStill && (!still(ringOf(mic)) || !still(glyphButton(mic).layer)))
        HARNESS_FAIL(@"%@: still animating: ring %@, glyph %@", what, ringOf(mic).animationKeys, glyphButton(mic).layer.animationKeys);
    undo();
}

static void checkStartEnds(SGRSingButton *mic) {
    UIView *host = mic.superview;
    startThen(mic, @"resigning active", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        // Back, the lit mark at once: no fade left over from before.
        HARNESS_CHECK(ringOf(mic).opacity == 0 && ![ringOf(mic) animationForKey:@"opacity"]);
        HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    });
    startThen(mic, @"the scene backgrounded", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:mic.window.windowScene];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:mic.window.windowScene];
        HARNESS_CHECK(ringOf(mic).opacity == 0);
    });
    startThen(mic, @"tucked", NO, ^{ mic.tucked = YES; }, ^{ mic.tucked = NO; });
    startThen(mic, @"out of the window", YES, ^{ [mic removeFromSuperview]; }, ^{ [host addSubview:mic]; });
    startThen(mic, @"tapped off", NO, ^{
        SGHarnessTap(mic.window, middleOf(mic));
        HARNESS_AWAIT(!SGSingOn());
    }, ^{
        HARNESS_CHECK(ringOf(mic).opacity == 0);
    });

    // Let go mid-start, it goes: nothing it started holds it.
    __weak SGRSingButton *gone;
    @autoreleasepool {
        SGRSingButton *other = [[SGRSingButton alloc] initWithFrame:CGRectMake(20, 300, 44, 44)];
        [host addSubview:other];
        [other layoutIfNeeded];
        setState(SGSingStateOff);
        [other performSelector:@selector(tapped)];
        HARNESS_CHECK(starting(other));
        [other removeFromSuperview];
        gone = other;
    }
    HARNESS_AWAIT(gone == nil);
    puts("PASS start cut short");
}

static void checkTapOff(SGRSingButton *mic) {
    show(mic, SGSingStateSinging, 1);
    SGHarnessTap(mic.window, middleOf(mic));
    HARNESS_AWAIT(!SGSingOn());
    HARNESS_CHECK(!starting(mic) && ringOf(mic).opacity == 0 && sameColor(glyphButton(mic).tintColor, UIColor.whiteColor));
    puts("PASS tap off");
}

static void drag(SGRSingButton *mic, CGFloat distance) {
    CGPoint from = middleOf(mic);
    SGHarnessDrag(mic.window, from, CGPointMake(from.x, from.y + distance), 0.25);
}

static void hidePanel(SGRSingButton *mic) {
    [mic performSelector:@selector(hidePanel)];
    HARNESS_AWAIT(!panelShown(mic));
}

static void checkSwipes(SGRSingButton *mic) {
    UIWindow *window = mic.window;
    // Up from off: Sing on with its start, the vocals alone, the slider there.
    show(mic, SGSingStateOff, 1);
    drag(mic, -70);
    HARNESS_AWAIT(SGSingLevel() == 2);
    HARNESS_CHECK(SGSingOn() && starting(mic) && panelShown(mic));
    HARNESS_CHECK(sliderOf(mic).value == 2 && [levelText(mic) isEqualToString:@"Vocals only"]);
    HARNESS_CHECK([[mic valueForKey:@"hide"] isValid]);
    HARNESS_AWAIT(!starting(mic) && CGAffineTransformIsIdentity(glyphButton(mic).transform));
    HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    if (!(inkOf(glyphOf(mic)).coverage > sg_guide.coverage)) HARNESS_FAIL(@"swiped up, the mark is not the vocals alone");

    // Down while on: the vocals gone, Sing left on, no start.
    drag(mic, 70);
    HARNESS_AWAIT(SGSingLevel() == 0);
    HARNESS_CHECK(SGSingOn() && !starting(mic) && panelShown(mic));
    HARNESS_CHECK(sliderOf(mic).value == 0 && [levelText(mic) isEqualToString:@"Gone"]);
    if (!(inkOf(glyphOf(mic)).coverage < sg_guide.coverage)) HARNESS_FAIL(@"swiped down, the mark is not the vocals gone");

    // The glyph follows the finger a little, then a short slow drag picks nothing and is no tap.
    hidePanel(mic);
    CGPoint from = middleOf(mic);
    UITouch *touch = SGHarnessTouchDown(window, from);
    for (CGFloat y = 6; y <= 18; y += 6) {
        idle(0.1);
        SGHarnessTouchMove(touch, CGPointMake(from.x, from.y + y));
    }
    CGFloat followed = glyphButton(mic).transform.ty;
    if (!(followed > 0 && followed < 10)) HARNESS_FAIL(@"the glyph followed the finger %.1f pt", followed);
    idle(0.3);
    SGHarnessTouchUp(touch, CGPointMake(from.x, from.y + 18));
    idle(0.3);
    HARNESS_CHECK(SGSingOn() && SGSingLevel() == 0 && !panelShown(mic));
    HARNESS_AWAIT(CGAffineTransformIsIdentity(glyphButton(mic).transform));

    // A flick of under 24 pt in two frames, fast, picks as well.
    SGHarnessDrag(window, from, CGPointMake(from.x, from.y - 22), 2 / 60.0);
    HARNESS_AWAIT(SGSingLevel() == 2);
    HARNESS_CHECK(SGSingOn());

    // Where Sing cannot run, a swipe says why as the tap does, and moves nothing.
    hidePanel(mic);
    show(mic, SGSingStateUnavailable, 1);
    drag(mic, -70);
    HARNESS_AWAIT([SGTopController() isKindOfClass:UIAlertController.class]);
    HARNESS_CHECK(SGSingLevel() == 1 && !SGSingOn() && !panelShown(mic));
    [SGTopController() dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(![SGTopController() isKindOfClass:UIAlertController.class]);
    puts("PASS swipes");
}

// The hold's slider is there beside the swipes, and a touch on it is the slider's alone.
static void checkHold(SGRSingButton *mic) {
    UIWindow *window = mic.window;
    show(mic, SGSingStateSinging, 1);
    UITouch *hold = SGHarnessTouchDown(window, middleOf(mic));
    HARNESS_AWAIT(panelShown(mic));
    SGHarnessTouchUp(hold, middleOf(mic));
    idle(0.2);
    HARNESS_CHECK(SGSingOn() && SGSingLevel() == 1);
    // The thumb dragged up moves the level into the slider's upper half, and the mic's swipe never sees it.
    UISlider *slider = sliderOf(mic);
    CGRect thumb = [slider thumbRectForBounds:slider.bounds trackRect:[slider trackRectForBounds:slider.bounds] value:slider.value];
    CGPoint onThumb = [slider convertPoint:CGPointMake(CGRectGetMidX(thumb), CGRectGetMidY(thumb)) toView:nil];
    HARNESS_CHECK([[window hitTest:onThumb withEvent:nil] isDescendantOfView:slider]);
    SGHarnessDrag(window, onThumb, CGPointMake(onThumb.x, onThumb.y - 30), 0.3);
    HARNESS_AWAIT(SGSingLevel() > 1.1f && SGSingLevel() < 1.9f && !slider.tracking);
    HARNESS_CHECK(SGSingOn() && panelShown(mic));
    HARNESS_CHECK(CGAffineTransformIsIdentity(glyphButton(mic).transform));
    UIView *panel = [mic valueForKey:@"panel"];
    CGPoint onCapsule = [panel convertPoint:CGPointMake(2, CGRectGetMidY(panel.bounds)) toView:nil];
    SGHarnessTap(window, onCapsule);
    idle(0.3);
    HARNESS_CHECK(SGSingOn() && panelShown(mic));

    // A level moved from elsewhere, the Sing page or VoiceOver, moves the open slider and the mark.
    SGSetSingLevel(0.5f);
    HARNESS_AWAIT(sliderOf(mic).value == 0.5f && [levelText(mic) isEqualToString:@"50%"]);
    SGSetSingLevel(2);
    HARNESS_AWAIT(sliderOf(mic).value == 2 && inkOf(glyphOf(mic)).coverage > sg_guide.coverage);
    [mic accessibilityDecrement];
    HARNESS_AWAIT(fabsf(sliderOf(mic).value - 1.9f) < 0.001f && [levelText(mic) isEqualToString:@"Backing 10%"]);
    HARNESS_CHECK([inkOf(glyphOf(mic)).alpha isEqual:sg_guide.alpha]);
    hidePanel(mic);
    puts("PASS hold");
}

static void checkPanelGoesOff(SGRSingButton *mic, NSString *what, void (^turnOff)(void)) {
    show(mic, SGSingStateSinging, 1);
    [mic performSelector:@selector(showPanel)];
    NSTimer *timer = [mic valueForKey:@"hide"];
    if (!panelShown(mic) || !timer.valid) HARNESS_FAIL(@"%@: no open slider to close", what);
    CGPoint onSlider = middleOf(sliderOf(mic));
    turnOff();
    if (SGSingOn() || panelShown(mic) || timer.valid || [mic valueForKey:@"hide"])
        HARNESS_FAIL(@"%@: the slider outlived Sing (shown %d, timer %d)", what, panelShown(mic), timer.valid);
    if ([[mic.window hitTest:onSlider withEvent:nil] isDescendantOfView:sliderOf(mic)]) HARNESS_FAIL(@"%@: the gone slider takes touches", what);
}

// Sing turned off by anything closes the open slider at once; once off, a hold opens it and it stays.
static void checkOffClosesPanel(SGRSingButton *mic) {
    checkPanelGoesOff(mic, @"the Sing page", ^{ SGSetSingOn(NO); });
    checkPanelGoesOff(mic, @"the failure alert", ^{
        setState(SGSingStateFailed);
        SGHarnessTap(mic.window, middleOf(mic));
        HARNESS_AWAIT([SGTopController() isKindOfClass:UIAlertController.class]);
        UIAlertController *alert = (UIAlertController *)SGTopController();
        UIAlertAction *off = alert.actions.firstObject;
        // The action's own handler, as its button runs it: UIAlertAction has no public way to run one.
        if (![off respondsToSelector:NSSelectorFromString(@"handler")]) HARNESS_FAIL(@"no handler on %@", off);
        void (^handler)(UIAlertAction *) = [off valueForKey:@"handler"];
        if (!handler) HARNESS_FAIL(@"the alert's %@ has no handler", off.title);
        handler(off);
        [alert dismissViewControllerAnimated:NO completion:nil];
        HARNESS_AWAIT(![SGTopController() isKindOfClass:UIAlertController.class]);
    });
    show(mic, SGSingStateOff, 1);
    UITouch *hold = SGHarnessTouchDown(mic.window, middleOf(mic));
    HARNESS_AWAIT(panelShown(mic));
    SGHarnessTouchUp(hold, middleOf(mic));
    [NSNotificationCenter.defaultCenter postNotificationName:SGSingChangedNotification object:nil];
    HARNESS_CHECK(panelShown(mic) && [[mic valueForKey:@"hide"] isValid] && !SGSingOn());
    hidePanel(mic);
    puts("PASS off closes the slider");
}

// Under Reduce Motion the start is a quarter ring standing still, and the glyph keeps its place under the finger.
static void checkReduceMotion(SGRSingButton *mic) {
    SGSingHarnessReduceMotion(YES);
    show(mic, SGSingStateOff, 1);
    tapOn(mic);
    CAShapeLayer *ring = ringOf(mic);
    HARNESS_CHECK(starting(mic) && ring.opacity == 1 && ring.strokeEnd == 0.25f && ![ring animationForKey:@"turn"]);
    HARNESS_AWAIT(!starting(mic));
    HARNESS_CHECK(ring.opacity == 0);
    CGPoint from = middleOf(mic);
    UITouch *touch = SGHarnessTouchDown(mic.window, from);
    for (CGFloat y = 10; y <= 40; y += 10) {
        idle(0.05);
        SGHarnessTouchMove(touch, CGPointMake(from.x, from.y - y));
    }
    HARNESS_CHECK(CGAffineTransformIsIdentity(glyphButton(mic).transform));
    SGHarnessTouchUp(touch, CGPointMake(from.x, from.y - 40));
    HARNESS_AWAIT(SGSingLevel() == 2);
    HARNESS_CHECK(CGAffineTransformIsIdentity(glyphButton(mic).transform));
    hidePanel(mic);
    SGSingHarnessReduceMotion(NO);
    puts("PASS reduce motion");
}

void SGCheckSingButton(SGRSingButton *mic) {
    SGSingHarnessReduceMotion(NO);
    mic.traitOverrides.displayScale = 2;
    [mic updateTraitsIfNeeded];
    [mic setNeedsLayout];
    checkGlyphs(mic);
    checkTapOn(mic);
    checkStartEnds(mic);
    checkTapOff(mic);
    checkSwipes(mic);
    checkHold(mic);
    checkOffClosesPanel(mic);
    checkReduceMotion(mic);
    NSLog(@"[harness] PASS sing button: glyphs, tap on and off, start cleanup, swipes, hold, Reduce Motion");
    fflush(stdout);
    exit(0);
}
