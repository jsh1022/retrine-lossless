static SGRPlayerCoverCDView *discIn(UIView *view) {
    return (id)firstOfClass(view, @"SGRPlayerCoverCDView");
}

static CALayer *rotor(SGRPlayerCoverCDView *cd) {
    return cd.subviews.firstObject.layer;
}

static void checkSpindlePixels(UIWindow *window, CGFloat slotSide) {
    UIView *paper = [[UIView alloc] initWithFrame:CGRectMake(0, 0, slotSide + 24, slotSide + 24)];
    paper.backgroundColor = UIColor.whiteColor;
    [window addSubview:paper];
    UIView *sleeve = [UIView new];
    [paper addSubview:sleeve];
    SGRPlayerCoverCDView *cd = [SGRPlayerCoverCDView new];
    [paper insertSubview:cd belowSubview:sleeve];
    [cd placeBehindSleeve:sleeve inSlot:CGRectInset(paper.bounds, 12, 12)];
    cd.artwork = solid(UIColor.blackColor);
    [paper layoutIfNeeded];
    CGPoint center = cd.center;
    CGPoint inner = CGPointMake(center.x + cd.bounds.size.width * 0.025, center.y);
    CGPoint print = CGPointMake(center.x + cd.bounds.size.width / 4, center.y);
    CGPoint rim = CGPointMake(center.x, CGRectGetMaxY(cd.frame) + 1);
    cd.hidden = YES;
    NSString *hole = pixelAtPoint(paper, center), *edge = pixelAtPoint(paper, inner);
    NSInteger barePrint = pixelAtPoint(paper, print).integerValue, bareRim = pixelAtPoint(paper, rim).integerValue;
    cd.hidden = NO;
    HARNESS_CHECK([pixelAtPoint(paper, center) isEqual:hole] && [pixelAtPoint(paper, inner) isEqual:edge]);
    HARNESS_CHECK(pixelAtPoint(paper, print).integerValue < barePrint);
    HARNESS_CHECK(pixelAtPoint(paper, rim).integerValue < bareRim);
    [paper removeFromSuperview];
}

extern dispatch_block_t SGRHarnessBeginCDMix(UIImage *);
extern void SGRHarnessAdvanceCDMix(double);
extern void SGRHarnessReport(SPTPlayerState *);
extern void SGRHarnessSetTransition(SGTransitionFacts *);

- (void)runCoverCDChecks {
    __block SGRPlayerCoverCDView *disc, *neighbor;
    __block UIView *nextTilt, *nextSleeve;
    __block UIView *cell, *next;
    __block UIImageView *nextHost;
    __block dispatch_block_t finishMix;
    __block UIView *stage;
    __block UICollectionView *mapped;
    __block SPTPlayerState *aState;
    __block SGTransitionFacts *plan;
    __block UIView *liveSleeve;
    __block SGRPlayerCoverCDView *liveDisc, *fixedDisc;
    __block CGRect fixedFrame;
    __block CGFloat blend;
    __block CGRect slot;
    __block CFTimeInterval paused;
    UIView *tilt = _tilt;
    UIImageView *bitmap = _cover;
    UIView *holder = bitmap.superview, *sleeve = holder.superview.superview;
    UICollectionView *pager = _covers;
    void (^layoutPager)(void) = ^{ [pager setNeedsLayout]; [pager layoutIfNeeded]; };
    void (^style)(BOOL) = ^(BOOL on) {
        SGSetEnabled(SGRKeyPlayerCoverCD, on);
        SGRPlayerCoverStyleChanged();
        [tilt layoutIfNeeded];
    };
    UIImage *red = solid(UIColor.redColor), *green = solid(UIColor.greenColor);
    UIView *(^fixedStage)(void) = ^{ return firstOfClass(mapped.superview, @"SGRMixStageView"); };
    BOOL (^centered)(NSInteger) = ^BOOL(NSInteger item) {
        return [SGRPlayerObservePage(mapped).item isEqual:[NSIndexPath indexPathForItem:item inSection:0]];
    };
    void (^scrollTo)(CGFloat) = ^(CGFloat page) {
        mapped.contentOffset = CGPointMake(page * mapped.bounds.size.width, 0);
        [mapped layoutIfNeeded];
    };
    void (^prepareMix)(void) = ^{
        SGRHarnessSetTransition(nil);
        SGRHarnessSetTrack(@"spotify:track:beforeCDMix", nil, NO);
        mapped = SGRHarnessNewMixPager(mapped ?: pager);
        SGRHarnessAdvanceCDMix(8 - aState.position);
        SGRHarnessReport(aState);
    };
    void (^enterLead)(void) = ^{
        SGRHarnessSetTransition(plan);
        SGRHarnessAdvanceCDMix(14.2 - aState.position);
        SGRHarnessReport(aState);
    };
    void (^captureLease)(void) = ^{
        stage = fixedStage();
        liveSleeve = SGRPlayerObservePage(mapped).cover;
        liveDisc = discIn(liveSleeve.superview);
        fixedDisc = nil;
        for (UIView *view in mapped.superview.subviews)
            if ([view isKindOfClass:SGRPlayerCoverCDView.class]) fixedDisc = (id)view;
        HARNESS_CHECK(stage.superview.superview == mapped.superview && !stage.userInteractionEnabled);
        HARNESS_CHECK(liveSleeve.hidden && liveDisc.hidden && fixedDisc.artwork == red && rotor(fixedDisc).mask);
        fixedFrame = [stage convertRect:stage.bounds toView:mapped.superview];
    };
    void (^expectStationary)(void) = ^{
        HARNESS_CHECK(fixedStage() == stage && CGRectEqualToRect(fixedFrame, [stage convertRect:stage.bounds toView:mapped.superview]));
        HARNESS_CHECK(fixedDisc.window && !fixedDisc.hidden && rotor(fixedDisc).speed == 1);
    };
    NSMutableArray *steps = [NSMutableArray arrayWithArray:@[
        @[PLAYER_GATE(tilt.window && bitmap.image && SGPlayerState().isPlaying && self.window.isKeyWindow &&
                      UIApplication.sharedApplication.applicationState == UIApplicationStateActive), ^{
            HARNESS_CHECK(!discAllocations && !discIn(tilt) && CGSizeEqualToSize(sleeve.bounds.size, tilt.bounds.size));
            slot = sleeve.frame;
            CGRect compact = CGRectMake(12, 9, 65.4, 65.4);
            SGRPlayerCoverCDGeometry compactCD = SGRPlayerCoverCDInSlot(compact, UIUserInterfaceLayoutDirectionLeftToRight);
            HARNESS_CHECK(CGRectContainsRect(compact, CGRectUnion(compactCD.sleeve, compactCD.disc)));
            style(YES);
            disc = discIn(tilt);
            HARNESS_CHECK(discAllocations && disc && !disc.userInteractionEnabled && disc.artwork == bitmap.image);
            checkSpindlePixels(tilt.window, 64);
            checkSpindlePixels(tilt.window, slot.size.width);
            SGSetEnabled(SGRKeyPlayerCoverCD, NO);
            SGRPlayerCoverStyleChanged();
            SGSetEnabled(SGRKeyPlayerCoverCD, YES);
            SGRPlayerCoverStyleChanged();
            bitmap.image = solid(UIColor.blueColor);
            HARNESS_CHECK(disc.artwork == bitmap.image);
            for (NSNumber *rtl in @[@NO, @YES]) {
                sleeve.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
                [tilt setNeedsLayout]; [tilt layoutIfNeeded]; [disc layoutIfNeeded];
                HARNESS_CHECK(CGRectContainsRect(slot, sleeve.frame) && CGRectContainsRect(slot, disc.frame));
                CGFloat hole = disc.bounds.size.width * 0.065;
                HARNESS_CHECK(rtl.boolValue ? disc.center.x + hole < CGRectGetMinX(sleeve.frame) :
                                              disc.center.x - hole > CGRectGetMaxX(sleeve.frame));
                CAShapeLayer *mask = (id)rotor(disc).mask;
                CGPoint middle = CGPointMake(CGRectGetMidX(mask.bounds), CGRectGetMidY(mask.bounds));
                HARNESS_CHECK(mask && !CGPathContainsPoint(mask.path, NULL, middle, [mask.fillRule isEqual:kCAFillRuleEvenOdd]));
                HARNESS_CHECK(CGPathContainsPoint(mask.path, NULL, CGPointMake(middle.x * 1.5, middle.y), YES));
            }
            bitmap.frame = tilt.bounds;
            HARNESS_CHECK(CGRectEqualToRect(bitmap.frame, sleeve.bounds));
            [UIView performWithoutAnimation:^{ SGRPlayerReserveCover(tilt, 200); }];
            HARNESS_CHECK(sleeve.bounds.size.width == 130 && CGRectGetMaxY(disc.frame) <= CGRectGetMinY(slot) + 200);
            [UIView performWithoutAnimation:^{ SGRPlayerReserveCover(nil, 0); }];
            cell = firstOfClass(pager, @"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl");
            next = box(pager, cell.class, CGRectOffset(cell.frame, cell.bounds.size.width, 0), nil);
            nextTilt = box(((UICollectionViewCell *)next).contentView, tilt.class, tilt.frame, nil);
            nextSleeve = box(nextTilt, sleeve.class, nextTilt.bounds, nil);
            nextHost = (id)box(nextSleeve, UIImageView.class, nextSleeve.bounds, @"Encore.ImageView");
            nextHost.image = solid(UIColor.greenColor);
            [nextTilt setNeedsLayout]; [nextTilt layoutIfNeeded];
            neighbor = discIn(nextTilt);
            HARNESS_CHECK(neighbor.artwork == nextHost.image && neighbor.artwork != disc.artwork && rotor(neighbor).speed == 0);
            testCoverDrag = YES;
            pager.contentOffset = CGPointMake(32, 0);
            layoutPager();
            HARNESS_CHECK(rotor(disc).speed == 0 && rotor(neighbor).speed == 0);
            nextHost.image = solid(UIColor.yellowColor);
            HARNESS_CHECK(neighbor.artwork == nextHost.image && disc.artwork == bitmap.image);
            pager.contentOffset = CGPointZero;
            testCoverDrag = NO;
            testProgrammaticScroll = YES;
            layoutPager();
            HARNESS_CHECK(rotor(disc).speed == 0);
            testProgrammaticScroll = NO;
            layoutPager();
            HARNESS_CHECK(rotor(disc).speed == 1 && rotor(neighbor).speed == 0);
            testCoverTracking = YES;
            SGRHarnessReport(SGPlayerState());
            HARNESS_CHECK(pager.tracking && !pager.dragging && !pager.decelerating && rotor(disc).speed == 1);
            testCoverDeceleration = YES;
            SGRHarnessReport(SGPlayerState());
            HARNESS_CHECK(rotor(disc).speed == 0);
            testCoverDeceleration = NO;
            testCoverTracking = NO;
            finishMix = SGRHarnessBeginCDMix(green);
            aState = SGPlayerState();
            plan = SGAutoMixCurrentTransition();
            mixPages = [SGRHarnessMixPages new];
            mixPages.count = 2;
            mixPages.configure = ^(UICollectionViewCell *item, NSInteger index) {
                UIView *pageTilt = firstOfClass(item, NSStringFromClass(tilt.class));
                if (!pageTilt) {
                    pageTilt = box(item.contentView, tilt.class, [tilt convertRect:tilt.bounds toView:cell], nil);
                    UIView *pageSleeve = box(pageTilt, sleeve.class, pageTilt.bounds, nil);
                    box(pageSleeve, UIImageView.class, pageSleeve.bounds, @"Encore.ImageView");
                }
                ((UIImageView *)SGRFindByIdentifier(pageTilt, @"Encore.ImageView", NULL)).image = index ? green : red;
                [pageTilt setNeedsLayout];
            };
            prepareMix();
        }],
        @[PLAYER_GATE(centered(0)), enterLead],
        @[PLAYER_GATE(fixedStage()), ^{
            captureLease();
            ((UIImageView *)firstOfClass(liveSleeve, @"UIImageView")).image = solid(UIColor.magentaColor);
            HARNESS_CHECK(fixedDisc.artwork == red && liveDisc.artwork != red);
            testProgrammaticScroll = YES;
            scrollTo(0.5);
            blend = stage.subviews.lastObject.alpha;
            SGRHarnessAdvanceCDMix(0.6);
        }],
        @[PLAYER_GATE(!stage.window || stage.subviews.lastObject.alpha > blend), ^{
            expectStationary();
            HARNESS_CHECK(fixedDisc.artwork == red && liveDisc.hidden);
            finishMix();
        }],
        @[PLAYER_GATE(!stage.window || stage.subviews.lastObject.alpha == 1), ^{
            expectStationary();
            UIImage *incoming = ((UIImageView *)stage.subviews.lastObject).image;
            HARNESS_CHECK(incoming && fixedDisc.artwork == incoming && fixedDisc.artwork != red);
            scrollTo(1);
            testProgrammaticScroll = NO;
            SGRHarnessReport(SGPlayerState());
        }],
        @[PLAYER_GATE(centered(1) && !stage.window), ^{
            UIView *landed = SGRPlayerObservePage(mapped).cover;
            SGRPlayerCoverCDView *cd = discIn(landed.superview);
            HARNESS_CHECK(!fixedDisc.window && !liveSleeve.hidden && !liveDisc.hidden);
            HARNESS_CHECK(!landed.hidden && !cd.hidden && cd.artwork == green && rotor(cd).mask && rotor(cd).speed == 1);
        }]
    ]];
    for (NSString *reason in @[@"drag", @"deceleration", @"partial drag", @"partial deceleration", @"offscreen pager", @"unrelated track", @"reused sleeve", @"hidden pager", @"style off"]) {
        [steps addObjectsFromArray:@[
            @[PLAYER_GATE(!fixedStage()), prepareMix],
            @[PLAYER_GATE(centered(0)), enterLead],
            @[PLAYER_GATE(fixedStage()), ^{
                captureLease();
                testProgrammaticScroll = YES;
                scrollTo([reason hasPrefix:@"partial "] ? 0.5 : 1);
                blend = stage.subviews.lastObject.alpha;
                SGRHarnessAdvanceCDMix(0.4);
            }],
            @[PLAYER_GATE(!stage.window || stage.subviews.lastObject.alpha > blend), ^{
                expectStationary();
                if ([reason hasSuffix:@"drag"]) testCoverDrag = YES;
                else if ([reason hasSuffix:@"deceleration"]) testCoverDeceleration = YES;
                else if ([reason isEqual:@"hidden pager"]) mapped.hidden = YES;
                else if ([reason isEqual:@"offscreen pager"]) mapped.transform = CGAffineTransformMakeTranslation(2 * mapped.bounds.size.width, 0);
                else if ([reason isEqual:@"style off"]) style(NO);
                else if ([reason isEqual:@"reused sleeve"]) {
                    [mapped reloadData];
                    [mapped layoutIfNeeded];
                    expectStationary();
                    SGRHarnessSkipCommand();
                }
                else SGRHarnessSetTrack(@"spotify:track:unrelated", nil, NO);
            }],
            @[PLAYER_GATE(!stage.window), ^{
                HARNESS_CHECK(!fixedDisc.window && !liveDisc.hidden && !liveSleeve.hidden);
                SGRHarnessSetTrack(@"spotify:track:unrelated", nil, NO);
                testProgrammaticScroll = testCoverDrag = testCoverDeceleration = NO;
                mapped.transform = CGAffineTransformIdentity;
                mapped.hidden = NO;
            }]
        ]];
    }
    [steps addObjectsFromArray:@[
        @[PLAYER_GATE(!fixedStage()), ^{
            [mapped.superview insertSubview:pager belowSubview:mapped];
            [mapped removeFromSuperview];
            mapped = nil;
            mixPages = nil;
            SGRHarnessSetTransition(nil);
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), NO);
            pager.contentOffset = CGPointZero;
            style(YES);
            layoutPager();
            disc = discIn(tilt);
            [self->_background viewWillDisappear:NO];
            [self->_background viewDidDisappear:NO];
            HARNESS_CHECK(!SGRPlayerIsVisible() && tilt.window && rotor(disc).speed == 0);
            [self->_background viewWillAppear:NO];
            [self->_background viewDidAppear:NO];
            HARNESS_CHECK(SGRPlayerIsVisible() && rotor(disc).speed == 1);
        }],
        @[PLAYER_GATE(rotor(disc).presentationLayer && fabs(rotor(disc).presentationLayer.transform.m12) > 0.01), ^{
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), YES);
            HARNESS_CHECK(rotor(disc).speed == 0);
            paused = rotor(disc).timeOffset;
            CGRect group = CGRectUnion(disc.frame, sleeve.frame);
            HARNESS_CHECK(fabs(CGRectGetMidX(group) - CGRectGetMidX(slot)) < 0.01);
            CGPoint edge = CGPointMake(sleeve.center.x, sleeve.center.y - sleeve.bounds.size.height / 2 + 1);
            HARNESS_CHECK(!CGRectContainsPoint(sleeve.frame, edge) && [tilt pointInside:edge withEvent:nil]);
        }],
        @[PLAYER_GATE(rotor(disc).presentationLayer != nil), ^{
            HARNESS_CHECK([rotor(disc) convertTime:CACurrentMediaTime() fromLayer:nil] == paused);
            HARNESS_CHECK(fabs(sleeve.transform.a - 0.73) < 0.001 && disc.transform.a == sleeve.transform.a && sleeve.alpha == 1 && disc.alpha == 1);
            SGRHarnessSetReduceMotion(YES);
        }],
        @[PLAYER_GATE(sleeve.transform.a == 1 && disc.transform.a == 1), ^{
            HARNESS_CHECK(sleeve.alpha == 0.75 && disc.alpha == 0.75 && rotor(disc).speed == 0);
            SGRHarnessSetReduceMotion(NO);
        }],
        @[PLAYER_GATE(fabs(sleeve.transform.a - 0.73) < 0.001 && disc.transform.a == sleeve.transform.a), ^{
            HARNESS_CHECK(sleeve.alpha == 1 && disc.alpha == 1 && rotor(disc).speed == 0);
            SGRPlayerSetCoverHidden(YES);
            SGRHarnessSetReduceMotion(YES);
        }],
        @[PLAYER_GATE(sleeve.transform.a == 1 && disc.transform.a == 1), ^{
            HARNESS_CHECK(sleeve.alpha == 0 && disc.alpha == 0 && rotor(disc).speed == 0);
            SGRHarnessSetReduceMotion(NO);
        }],
        @[PLAYER_GATE(fabs(sleeve.transform.a - 0.73) < 0.001), ^{
            HARNESS_CHECK(sleeve.alpha == 0 && disc.alpha == 0);
            SGRPlayerSetCoverHidden(NO);
            CFTimeInterval before = CACurrentMediaTime();
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), NO);
            CFTimeInterval now = CACurrentMediaTime(), phase = [rotor(disc) convertTime:now fromLayer:nil];
            HARNESS_CHECK(rotor(disc).speed == 1 && phase >= paused && phase - paused <= now - before);
            SGRPlayerSetCoverHidden(YES);
            HARNESS_CHECK(disc.alpha == 0 && rotor(disc).speed == 0);
            SGRPlayerSetCoverHidden(NO);
            HARNESS_CHECK(disc.alpha == 1 && rotor(disc).speed == 1);
            SGRPlayerLyricStageTakesCover(YES);
            HARNESS_CHECK(disc.alpha == 1 && rotor(disc).speed == 0);
            SGRPlayerLyricStageTakesCover(NO);
            HARNESS_CHECK(rotor(disc).speed == 1);
            SGRHarnessSetReduceMotion(YES);
        }],
        @[PLAYER_GATE(rotor(disc).speed == 0), ^{
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), YES);
            HARNESS_CHECK(sleeve.alpha == 0.75 && disc.alpha == sleeve.alpha);
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), NO);
            SGRHarnessSetReduceMotion(NO);
        }],
        @[PLAYER_GATE(rotor(disc).speed == 1), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        }],
        @[PLAYER_GATE(rotor(disc).speed == 0), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        }],
        @[PLAYER_GATE(rotor(disc).speed == 1 && SGRPlayerLyricsAvailable()), ^{ SGRPlayerToggleLyrics(); }],
        @[PLAYER_GATE(pager.alpha == 0 && SGRPlayerLyricsOpen()), ^{
            HARNESS_CHECK(rotor(disc).speed == 0);
            SGRPlayerToggleLyrics();
        }],
        @[PLAYER_GATE(pager.alpha == 1 && !SGRPlayerIsTransitioning() && !SGRPlayerLyricsOpen()), ^{
            HARNESS_CHECK(rotor(disc).speed == 1);
            SGRPlayerToggleQueuePage();
        }],
        @[PLAYER_GATE(pager.alpha == 0 && SGRPlayerPageOpen()), ^{
            HARNESS_CHECK(rotor(disc).speed == 0);
            SGRPlayerToggleQueuePage();
        }],
        @[PLAYER_GATE(pager.alpha == 1 && !SGRPlayerIsTransitioning() && !SGRPlayerPageOpen()), ^{
            HARNESS_CHECK(rotor(disc).speed == 1);
            SGRPlayerShowLandscape(YES);
        }],
        @[PLAYER_GATE(SGRPlayerLandscapeCovers(self.window)), ^{
            UIViewController *wide = landscapeScreen();
            UIView *wideSleeve = [wide valueForKey:@"cover"];
            UILabel *title = (id)firstOfClass([wide valueForKey:@"_title"], @"UILabel");
            CGRect text = [title convertRect:title.bounds toView:wide.view];
            HARNESS_CHECK(title.window == wide.view.window && title.text.length && !CGRectIsEmpty(text));
            SGRPlayerCoverCDView *bare = discIn(wide.view);
            HARNESS_CHECK(rotor(disc).speed == 0 && bare && rotor(bare).speed == 1);
            style(NO);
            HARNESS_CHECK(!bare.superview && rotor(bare).speed == 0 && CGRectEqualToRect([title convertRect:title.bounds toView:wide.view], text));
            CGRect anchor = wideSleeve.frame;
            style(YES);
            HARNESS_CHECK(discIn(wide.view) && CGRectContainsRect(anchor, discIn(wide.view).frame) && CGRectContainsRect(anchor, wideSleeve.frame));
            SGRPlayerShowLandscape(NO);
        }],
        @[PLAYER_GATE(!landscapeScreen() && !SGRPlayerLyricsOpen() && rotor(discIn(tilt)).speed == 1), ^{
            pager.contentOffset = CGPointMake(pager.bounds.size.width, 0);
            layoutPager();
            [nextTilt layoutIfNeeded];
            HARNESS_CHECK(nextTilt.bounds.size.width >= 200 && discIn(nextTilt));
            SGRPlayerCoverCDView *removed = discIn(nextTilt);
            UIImage *print = removed.artwork;
            CGRect full = nextTilt.frame;
            nextTilt.frame = CGRectMake(0, 240, 180, 180);
            style(NO);
            [nextTilt layoutIfNeeded];
            HARNESS_CHECK(!stage.superview && !firstOfClass(nextTilt, @"SGRMixStageView") && nextSleeve.alpha == 1);
            HARNESS_CHECK(!discIn(nextTilt) && CGRectEqualToRect(nextSleeve.frame, nextTilt.bounds));
            HARNESS_CHECK(!discIn(tilt) && CGRectEqualToRect(sleeve.frame, slot));
            nextHost.image = solid(UIColor.redColor);
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), YES);
            HARNESS_CHECK(removed.artwork == print && CGRectEqualToRect(nextSleeve.frame, nextTilt.bounds));
            pager.contentOffset = CGPointZero;
            nextTilt.frame = full;
            SGRHarnessSetReduceMotion(YES);
            style(YES);
            [nextTilt layoutIfNeeded];
        }],
        @[PLAYER_GATE(discIn(nextTilt) && nextSleeve.alpha == 0.75 && sleeve.alpha == 0.75), ^{
            SGRPlayerSetCoverHidden(YES);
            HARNESS_CHECK(sleeve.alpha == 0 && nextSleeve.alpha == 0);
            tilt.bounds = CGRectMake(0, 0, 180, 180);
            nextTilt.frame = CGRectMake(0, 240, 180, 180);
            style(NO);
            [nextTilt layoutIfNeeded];
            HARNESS_CHECK(!discIn(nextTilt) && CGRectEqualToRect(nextSleeve.frame, nextTilt.bounds) && nextSleeve.alpha == 0);
            HARNESS_CHECK(!discIn(tilt) && sleeve.alpha == 0);
            SGRPlayerSetCoverHidden(NO);
            SGRHarnessSetTrack(@"spotify:track:harnessA", imageURI(@"aaaa"), NO);
            HARNESS_CHECK(nextSleeve.alpha == 1 && sleeve.alpha == 1);
            NSLog(@"[harness] cd checks: 1 of 1 right -- PASS");
            exit(0);
        }]
    ]];
    runScript(steps, 0);
}
