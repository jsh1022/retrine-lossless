static BOOL betweenPoses(CGFloat value, CGFloat a, CGFloat b) {
    return value > MIN(a, b) && value < MAX(a, b);
}

static void commitLyricsToggle(void) {
    SGRPlayerToggleLyrics();
    [CATransaction flush];
}

static void resumeLyricsClock(CALayer *clock) {
    CFTimeInterval sample = clock.timeOffset;
    clock.speed = 1;
    clock.timeOffset = 0;
    clock.beginTime = 0;
    clock.beginTime = [clock convertTime:CACurrentMediaTime() fromLayer:nil] - sample;
    [CATransaction flush];
}

static void checkLyricsSpring(UIView *thumb, UIView *info, CGFloat fromScale, CGFloat fromY, UIView *openingStage) {
    CALayer *clock = thumb.window.layer;
    const CFTimeInterval lyricsDelay = 0.120;
    CAAnimation *flying = [thumb.layer animationForKey:@"transform"], *lifting = [info.layer animationForKey:@"transform"];
    if (!flying || !lifting)
        HARNESS_FAIL(@"lyrics spring: thumb transform %@, title transform %@", thumb.layer.animationKeys, info.layer.animationKeys);
    CAAnimation *fade = [openingStage.layer animationForKey:@"opacity"];
    CFTimeInterval now = [clock convertTime:CACurrentMediaTime() fromLayer:nil];
    // The delayed animation needs a running parent at commit. Sample from the spring's committed start, not wall time.
    clock.speed = 0;
    clock.timeOffset = now;
    CFTimeInterval start = MAX(flying.beginTime, lifting.beginTime);
    clock.timeOffset = start + lyricsDelay / 2;
    [CATransaction flush];
    HARNESS_AWAIT(({
        CALayer *cover = thumb.layer.presentationLayer, *row = info.layer.presentationLayer;
        cover && row && betweenPoses(cover.transform.m11, fromScale, thumb.transform.a) &&
            betweenPoses(row.transform.m42, fromY, info.transform.ty);
    }));
    if (openingStage) {
        if (!fade || fade.beginTime <= clock.timeOffset || !openingStage.layer.presentationLayer ||
            openingStage.layer.presentationLayer.opacity != 0)
            HARNESS_FAIL(@"lyrics not held before fade: opacity %g at %.4f, fade %@ begins %.4f (offset %.4f, duration %.4f), spring start %.4f, freeze %.4f",
                         openingStage.layer.presentationLayer.opacity, clock.timeOffset - start, fade.class,
                         fade.beginTime - start, fade.timeOffset, fade.duration, start, now - start);
        clock.timeOffset = start + 2 * lyricsDelay;
        [CATransaction flush];
        HARNESS_AWAIT(betweenPoses(openingStage.layer.presentationLayer.opacity, 0, 1));
    }
}

static BOOL lyricsRelayout(UIViewController *info, BOOL open) {
    UIView *row = info.viewIfLoaded;
    row.transform = CGAffineTransformMakeTranslation(0, 12);
    [info viewDidLayoutSubviews];
    return open ? row.transform.ty < 0 : CGAffineTransformIsIdentity(row.transform);
}

- (void)checkLyricsOpen:(_TtC19NowPlaying_ViewImpl24NowPlayingViewController *)player info:(UIViewController *)info {
    extern dispatch_block_t SGRHarnessTitleRestyle;
    harnessMotion = allowMotion;
    UIView *host = player.viewIfLoaded, *row = info.viewIfLoaded;
    CALayer *clock = host.window.layer;
    __block BOOL restyled = NO, laidOutLines = NO;
    SGRHarnessTitleRestyle = ^{
        [info viewDidLayoutSubviews];
        restyled = YES;
    };
    Method layout = class_getInstanceMethod(SGRKaraokeView.class, @selector(layoutSubviews));
    void (*original)(id, SEL) = (void *)method_getImplementation(layout);
    IMP duringFill = imp_implementationWithBlock(^(UIView *lines) {
        original(lines, @selector(layoutSubviews));
        if (!laidOutLines && lines.window && [lines isDescendantOfView:lyricsOverlay(host)]) {
            laidOutLines = YES;
            [player viewDidLayoutSubviews];
        }
    });
    method_setImplementation(layout, duringFill);
    commitLyricsToggle();
    method_setImplementation(layout, (IMP)original);
    imp_removeBlock(duringFill);
    HARNESS_CHECK(restyled && laidOutLines);

    UIView *overlay = lyricsOverlay(host), *thumb = [overlay valueForKey:@"thumb"], *stage = [overlay valueForKey:@"stage"];
    for (int cycle = 0; cycle < 2; ++cycle) {
        if (cycle) commitLyricsToggle();
        HARNESS_CHECK(SGRPlayerLyricsOpen() && thumb.window && stage.window);
        checkLyricsSpring(thumb, row, 1, 0, stage);
        resumeLyricsClock(clock);
        HARNESS_AWAIT(!thumb.layer.animationKeys.count && !row.layer.animationKeys.count && stage.layer.presentationLayer.opacity == 1);
        HARNESS_AWAIT(lyricsRelayout(info, YES));
        CGFloat scale = thumb.transform.a, y = row.transform.ty;
        HARNESS_CHECK(scale < 1 && y < 0);
        commitLyricsToggle();
        checkLyricsSpring(thumb, row, scale, y, nil);
        resumeLyricsClock(clock);
        HARNESS_AWAIT(!overlay.superview);
        HARNESS_CHECK(!SGRPlayerLyricsOpen() && row.transform.ty == 0);
        HARNESS_CHECK(lyricsRelayout(info, NO));
    }

    SGRPlayerToggleLyrics();
    [CATransaction flush];
    HARNESS_AWAIT(stage.layer.presentationLayer.opacity == 1 && !row.layer.animationKeys.count);
    CGFloat scale = thumb.transform.a, y = row.transform.ty;
    commitLyricsToggle();
    checkLyricsSpring(thumb, row, scale, y, nil);
    resumeLyricsClock(clock);
    commitLyricsToggle();
    HARNESS_CHECK([row.layer animationForKey:@"transform"]);
    // A stale close completion must not reposition the title for a changed native row during the new spring.
    CGPoint center = row.center;
    CGFloat reopeningY = row.transform.ty;
    row.center = CGPointMake(center.x, center.y + 12);
    HARNESS_AWAIT(({
        BOOL moving = [row.layer animationForKey:@"transform"] != nil;
        if (moving) {
            [info viewDidLayoutSubviews];
            HARNESS_CHECK(overlay.window && row.transform.ty == reopeningY);
        }
        !moving;
    }));
    row.center = center;
    [info viewDidLayoutSubviews];
    HarnessDismissal *dismissal = [HarnessDismissal new];
    dismissal.cancelled = YES;
    player.dismissal = dismissal;
    [player viewWillDisappear:YES];
    HARNESS_CHECK(!SGRPlayerLyricsOpen() && overlay.hidden && row.transform.ty == 0);
    HARNESS_CHECK(lyricsRelayout(info, NO));
    HARNESS_CHECK(dismissal.finish);
    dismissal.finish((id)dismissal);
    HARNESS_CHECK(SGRPlayerLyricsOpen() && thumb.window && !overlay.hidden && row.transform.ty < 0);
    HARNESS_CHECK(lyricsRelayout(info, YES));
    NSLog(@"[harness] lyrics-open checks: 1 of 1 right -- PASS");
    exit(0);
}
