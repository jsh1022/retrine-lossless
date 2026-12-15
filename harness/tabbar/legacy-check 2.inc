static void checkUnsizedPlatter(void) {
    UITabBar *bar = [UITabBar new];
    bar.items = @[[[UITabBarItem alloc] initWithTitle:@"Home" image:[UIImage systemImageNamed:@"house"] tag:0]];
    SGRLegacyPlatterView *platter = [SGRLegacyPlatterView new];
    [bar addSubview:platter];
    for (NSNumber *width in @[@0,@8,@320]) {
        bar.bounds = CGRectMake(0,0,width.doubleValue,62);
        [platter layoutForBar:bar];
        if (width.intValue <= 8) HARNESS_CHECK(platter.hidden);
        else {
            HARNESS_CHECK(!platter.hidden);
            UIView *hit = [platter hitTest:CGPointMake(CGRectGetMidX(platter.bounds),31) withEvent:nil];
            HARNESS_CHECK([hit isKindOfClass:UIButton.class] || [hit.superview isKindOfClass:UIButton.class]);
        }
    }
}

static void checkRoll(UIView *host, BOOL minimize) {
    SGRSetTabBarMinimized(minimize,YES);
    HARNESS_AWAIT(SGRTabBarMinimized()==minimize);
    UIView *ink = nil;
    for (UIView *view in host.subviews) if (view.maskView) ink=view;
    HARNESS_CHECK(ink && ink.subviews.count>1);
    HARNESS_AWAIT((^BOOL{
        BOOL fading = NO, flying = NO;
        for (UIView *part in ink.subviews) {
            CALayer *shown = part.layer.presentationLayer;
            if (!shown || ![part isKindOfClass:UIImageView.class]) continue;
            fading |= shown.opacity>.03 && shown.opacity<.97;
            flying |= shown.opacity>.99 && part.alpha==1 &&
                hypot(shown.position.x-part.center.x,shown.position.y-part.center.y)>.25;
        }
        if (!ink.superview) HARNESS_FAIL(@"roll completed without moving and fading the row's ink");
        CALayer *clip=ink.maskView.layer.presentationLayer;
        return fading && flying && clip.bounds.size.width>62 && fabs(clip.bounds.size.width-ink.maskView.bounds.size.width)>.1;
    })());
    HARNESS_AWAIT(!ink.superview);
}

static void runLegacy(UIWindow *window) {
    checkUnsizedPlatter();
    NSArray *args = NSProcessInfo.processInfo.arguments;
    BOOL one = [args containsObject:@"single"], three = [args containsObject:@"trio"];
    BOOL regular = [args containsObject:@"regular"];
    NSArray *split = one ? @[] : @[@{@"id":@"Search"},@{@"id":@"Create"}];
    SGSetEnabled(SGRKeyNavbar,YES);
    SGSetEnabled(SGRKeyNavbarSymbols,YES);
    SGSetEnabled(SGRKeyNavbarHideLabels,NO);
    SGRSetNavbarLayout(one ? @[@{@"id":@"Search",@"hidden":@YES},@{@"id":@"Create",@"hidden":@YES},@{@"id":@"Your Library",@"hidden":@YES}]
                           : three ? @[@{@"id":@"Your Library",@"hidden":@YES}] : @[]);
    SGRSetNavbarSplit(split);
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    SGHarnessChrome *chrome = [SGHarnessChrome new];
    window.rootViewController = chrome;
    [window makeKeyAndVisible];
    // Leave scene connection before sending a touch; its delayed up and the roll completion need the main queue.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
    [chrome.view layoutIfNeeded];
    NSArray *platters = viewsNamed(chrome.tabs.bar,@"SGRLegacyPlatterView");
    HARNESS_CHECK(platters.count == (one ? 1 : 2));
    UITabBar *main = (UITabBar *)[platters.firstObject superview], *apart = (UITabBar *)[platters.lastObject superview];
    HARNESS_CHECK(main.items.count == (one ? 1 : three ? 2 : 4));
    HARNESS_CHECK([SGRNavbarSplit() isEqual:split]);
    for (UIView *platter in platters) {
        HARNESS_CHECK(platter.window == window && platter.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        HARNESS_CHECK(CGRectGetHeight(platter.bounds) == 62);
        BOOL live = NO;
        if ([args containsObject:@"opaque"]) {
            UIView *pane=platter.subviews.firstObject;
            HARNESS_CHECK(pane.window && !pane.hidden && CGColorGetAlpha(pane.backgroundColor.CGColor)==1);
            HARNESS_CHECK(CGRectEqualToRect(pane.frame,platter.bounds));
            continue;
        }
        for (UIView *pane in platter.subviews) if (SGIsGlassSurface(pane)) {
            HARNESS_CHECK(!pane.hidden && pane.window == window && CGRectEqualToRect(pane.frame,platter.bounds));
            HARNESS_CHECK([args containsObject:@"material"] == [pane conformsToProtocol:@protocol(SGAdaptiveGlass)]);
            live = YES;
        }
        HARNESS_CHECK(live);
    }
    if (!one) {
        HARNESS_CHECK(apart.items.count == 1 && [apart.items.firstObject.accessibilityLabel isEqual:@"Create"]);
        UIView *source = stockItem(chrome,@"Create");
        UITapGestureRecognizer *navigation = (id)source.gestureRecognizers.firstObject;
        [source removeGestureRecognizer:navigation];
        [source addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:UnrelatedTabGesture.class action:@selector(handleTap)]];
        [source addGestureRecognizer:navigation];
        UIView *circle = platters.lastObject;
        CGPoint p = [circle convertPoint:CGPointMake(2,31) toView:window];
        UIView *hit = [window hitTest:p withEvent:nil];
        HARNESS_CHECK([hit isKindOfClass:UIButton.class] && [hit isDescendantOfView:circle]);
        UITouch *edgeTouch = SGHarnessTouchDown(window,p);
        SGHarnessTouchUp(edgeTouch,p);
        HARNESS_AWAIT(navigationTaps || unrelatedTaps);
        HARNESS_CHECK(navigationTaps == 1 && unrelatedTaps == 0);
        if ([args containsObject:@"material"] && ![args containsObject:@"opaque"] && !regular) {
            UIView *platter = platters.firstObject;
            CGPoint at = [platter convertPoint:CGPointMake(30,31) toView:window];
            UIButton *button = (id)[window hitTest:at withEvent:nil];
            HARNESS_CHECK([button isKindOfClass:UIButton.class]);
            UITouch *touch = SGHarnessTouchDown(window,at);
            at.x += 27;
            SGHarnessTouchMove(touch,at);
            CALayer *normal = button.superview.layer;
            HARNESS_AWAIT(normal.mask);
            CAShapeLayer *cutout = (id)normal.mask;
            HARNESS_CHECK([cutout isKindOfClass:CAShapeLayer.class] && [cutout.fillRule isEqual:kCAFillRuleEvenOdd]);
            HARNESS_CHECK(!CGPathContainsPoint(cutout.path,NULL,[platter convertPoint:at fromView:window],YES));
            UIView *artwork = nil;
            for (UIView *group in platter.subviews) if (group.layer.mask && group != button.superview) artwork=group.subviews.firstObject;
            HARNESS_CHECK(artwork && artwork.layer.shouldRasterize && [artwork.layer valueForKey:@"meshTransform"]);
            CGPoint other = [platter convertPoint:CGPointMake(CGRectGetWidth(platter.bounds)-30,31) toView:window];
            NSUInteger before = navigationTaps;
            UITabBarItem *selection = main.selectedItem;
            UITouch *second = SGHarnessTouchDown(window,other);
            SGHarnessTouchUp(second,other);
            HARNESS_CHECK(navigationTaps == before && main.selectedItem == selection && normal.mask == cutout);
            SGHarnessTouchUp(touch,at);
            HARNESS_AWAIT(!normal.mask);
            HARNESS_CHECK(navigationTaps == before+1 && main.selectedItem == main.items.firstObject);
            HARNESS_CHECK(!artwork.layer.shouldRasterize && ![artwork.layer valueForKey:@"meshTransform"]);
            checkRoll(main.superview,YES);
            checkRoll(main.superview,NO);
            UIView *pane = platter.subviews.firstObject;
            CGRect expanded = pane.frame;
            SGRSetTabBarMinimized(YES,YES);
            HARNESS_AWAIT([pane.layer animationForKey:@"roll"] != nil);
            SGRSetTabBarMinimized(NO,NO);
            HARNESS_CHECK(![pane.layer animationForKey:@"roll"] && !SGRTabBarMinimized());
            [CATransaction flush];
            HARNESS_AWAIT(CGRectEqualToRect(pane.layer.presentationLayer.frame,expanded) &&
                          CGRectEqualToRect(normal.presentationLayer.frame,expanded) && normal.presentationLayer.opacity==1);
        }
    }
    SGRSetTabBarMinimized(YES,NO);
    BOOL minimized = !regular && !one;
    HARNESS_CHECK(SGRTabBarMinimized() == minimized);
    if (minimized) {
        CGRect slot = SGRTabBarInlineSlot(window,56);
        HARNESS_CHECK(!CGRectIsNull(slot));
        HARNESS_AWAIT(fabs(CGRectGetMidY(SGRNowPlayingCardFrameIn(window,NULL)) - CGRectGetMidY(slot)) < .5);
        CGPoint p = CGPointMake(CGRectGetMidX(slot),CGRectGetMidY(slot));
        HARNESS_CHECK([[window hitTest:p withEvent:nil] isDescendantOfView:chrome.npb]);
    }
    HARNESS_CHECK([SGRNavbarSplit() isEqual:split]);
    puts("[harness] PASS forced Legacy");
    exit(0);
    }];
}
