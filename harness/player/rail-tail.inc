typedef _TtCO17NowPlaying_ECMKit11ProgressBar6Slider TailSlider;

// The verified receivers share this 64-byte Optional<Model> and Float? layout.
static void incoming(TailSlider *slider, double position, double duration, float speed, BOOL buffering) {
    uintptr_t segments = 1;
    memset(slider->model, 0, sizeof(slider->model));
    memcpy(slider->model+8, &position, sizeof(position));
    memcpy(slider->model+16, &duration, sizeof(duration));
    memcpy(slider->model+24, &speed, sizeof(speed));
    slider->model[49] = buffering;
    memcpy(slider->model+56, &segments, sizeof(segments));
    slider->animationSpeed.speed = speed;
    slider->animationSpeed.absent = speed == 0;
    slider.maximumValue = duration;
}

static void railTurns(NSArray<dispatch_block_t> *turns, NSUInteger i) {
    if (i == turns.count) return;
    turns[i]();
    dispatch_async(dispatch_get_main_queue(), ^{ railTurns(turns, i+1); });
}

static UIView *restingRail(UISlider *slider) {
    for (UIView *v in slider.subviews) if ([v isKindOfClass:NSClassFromString(@"SGRBarRail")]) return v;
    return nil;
}

- (void)finishRailTailChecks {
    NSLog(@"[harness] rail-tail checks: %lu of %lu right -- %@", (unsigned long)(_checks-_failures),
          (unsigned long)_checks,_failures ? @"FAIL" : @"PASS");
    exit(_failures ? 1 : 0);
}

- (void)runRailTailChecks {
    extern void SGRHarnessSetMediaTime(CFTimeInterval time);
    extern void SGRHarnessReport(SPTPlayerState *);
    SPTPlayerState *playing = SGPlayerState();
    UIView *controls = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    UIView *play = box(controls, NSClassFromString(@"_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView"),
                       controls.bounds, @"SPTNowPlayingPlayButton");
    UIButton *button = (id)box(play, UIButton.class, play.bounds, nil);
    box(button, UIImageView.class, button.bounds, nil);
    SGRPlayerPlayGlyphIn(controls);
    SGRGlyphView *glyph = (id)firstOfClass(button, @"SGRGlyphView");
    HARNESS_CHECK([glyph.symbol isEqual:@"pause.fill"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    SGRHarnessSetTrack(@"spotify:track:locked", nil, YES);
    HARNESS_CHECK([glyph.symbol isEqual:@"pause.fill"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK([glyph.symbol isEqual:@"play.fill"]);
    SGRHarnessReport(playing);
    __block CFTimeInterval now = 100;
    SGRHarnessSetMediaTime(now);
    driveTailLinks();
    UIViewController *unit = _units[2];
    __block TailSlider *slider;
    __block UIView *rail, *retired;
    __block __weak UIView *releasedRail;
    __block UIScrollView *viewport;
    __block UIViewController *newHost;
    __block NSUInteger writes, events, layouts, maxima, paints;
    __block NSString *axValue;
    RailObservation *ink = [RailObservation new];
    ink.changed = ^{ paints++; };
    TailSlider *mini = [TailSlider new];
    mini.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
    [self.window addSubview:mini];
    void (^mount)(BOOL, double) = ^(BOOL rtl, double cold) {
        NSArray *labels;
        slider = (TailSlider *)spotifyBar(unit.view,&labels);
        slider.frame = CGRectMake(10,10,306,17);
        slider.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        incoming(slider,303.9,306,1,NO);
        slider.value = 303.9;
        if (cold > 0) incoming(slider,cold,306,1,NO);
        [unit viewDidLayoutSubviews];
        rail = restingRail(slider);
        HARNESS_CHECK(rail && rail.bounds.size.width == 300);
        [slider layoutIfNeeded];
        writes = slider.valueWrites; events = slider.events;
        axValue = slider.accessibilityValue.copy;
    };
    void (^cut)(double,NSString *) = ^(double position, NSString *why) {
        double expected = position*300/306, actual = rail.layer.sublayers.firstObject.bounds.size.width;
        [self expect:fabs(expected-actual) < .001 step:why detail:[NSString stringWithFormat:@"%.6f pt vs %.6f",actual,expected]];
    };
    NSString *expectation = NSProcessInfo.processInfo.environment[@"HARNESS_RAIL_EXPECT"];
    if (expectation) {
        BOOL admit = [expectation isEqual:@"advance"];
        HARNESS_CHECK(admit || [expectation isEqual:@"native"]);
        NSBundle *app = NSBundle.mainBundle;
        NSString *step = [NSString stringWithFormat:@"%@/%@ %@",
            [app objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
            [app objectForInfoDictionaryKey:@"CFBundleVersion"], expectation];
        mount(NO,0);
        cut(303.9,@"native cut before mounted sample");
        incoming(slider,304.3,306,1,NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRHarnessSetMediaTime(now += .5);
            [tailLinks.lastObject fire];
            cut(admit ? 304.8 : 303.9,step);
            HARNESS_CHECK(admit ? tailLinks.count == 1 && !tailLinks.lastObject.invalid : tailLinks.count == 0);
            if (!admit) {
                for (NSString *name in @[@"playerStateDidReport:", @"tailVisibility:"]) {
                    Method m = class_getInstanceMethod(rail.class, NSSelectorFromString(name));
                    method_setImplementation(m, imp_implementationWithBlock(^(id target, id event) {
                        HARNESS_FAIL(@"rejected rail received %@", name);
                    }));
                }
                extern void SGRHarnessReport(SPTPlayerState *);
                SGRHarnessReport([TailItem new]);
                [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
            }
            [self finishRailTailChecks];
        });
        return;
    }
    NSMutableArray *turns = [NSMutableArray array];
    for (NSNumber *rev in @[@NO,@YES]) {
        BOOL rtl = rev.boolValue;
        [turns addObjectsFromArray:@[
            ^{
                NSUInteger outside = tailLinks.count;
                [slider removeFromSuperview]; mount(rtl,0);
                cut(303.9,@"accepted native start outside 2pt");
                HARNESS_CHECK(tailLinks.count == outside && (!outside || tailLinks.lastObject.invalid));
                NSUInteger prior = tailLinks.count;
                incoming(mini,305,306,1,NO);
                SGRPlayerHoldVolumeBar(mini,YES);
                SGRPlayerDropVolumeBar(mini);
                HARNESS_CHECK(tailLinks.count == prior);
                incoming(slider,304.3,306,1,NO);
            },
            ^{
                cut(304.3,@"first suppressed model inside 2pt");
                NSNumber *edge = drawnAlphas(rail,@[[NSValue valueWithCGPoint:
                    CGPointMake(rtl ? 5 : 894, floor(CGRectGetMidY(rail.bounds)*3))]]).firstObject;
                if (edge.intValue <= 126) HARNESS_FAIL(@"intermediate tail pixel before layout: %@", edge);
                HarnessTailLink *link = tailLinks.lastObject;
                HARNESS_CHECK(link && !link.invalid);
                SGRHarnessSetMediaTime(now += .5); [link fire];
                cut(304.8,@"first extrapolated tail pixel");
                slider.maximumValue=306;
                [slider layoutSubviews];
                cut(304.8,@"duplicate pending apply keeps the extrapolated cut before the queue turn");
            },
            ^{
                HarnessTailLink *link = tailLinks.lastObject;
                SGRHarnessSetMediaTime(now += .5); [link fire];
                cut(305.3,@"duplicate signal cannot rewind the same sample");
                SGRHarnessSetMediaTime(now += .65); [link fire];
                cut(305.95,@"not full before maximum time");
                SGRHarnessSetMediaTime(now += .05); [link fire];
                cut(306,@"full at maximum time");
                HARNESS_CHECK(link.invalid);
                SGRHarnessSetMediaTime(now += 2); [slider layoutSubviews];
                cut(306,@"elapsed past maximum stays full");
                maxima = slider.maximumWrites;
                paints = 0;
                [rail.layer.sublayers.firstObject addObserver:ink forKeyPath:@"bounds" options:0 context:NULL];
                for (NSUInteger i=0;i<3;i++) incoming(slider,305,306,1,NO);
                layouts = slider.layouts;
            },
            ^{
                NSArray *a = drawnAlphas(rail,@[
                    [NSValue valueWithCGPoint:CGPointMake(rtl ? 3 : 896, floor(CGRectGetMidY(rail.bounds)*3))],
                    [NSValue valueWithCGPoint:CGPointMake(rtl ? 1 : 898, floor(CGRectGetMidY(rail.bounds)*3))]
                ]);
                if (!([a[0] intValue]>126 && [a[1] intValue]<65))
                    HARNESS_FAIL(@"intermediate tail pixel before layout (%@): %@", rtl ? @"RTL" : @"LTR", a);
                HARNESS_CHECK(slider.layouts==layouts && slider.maximumWrites==maxima+3 && paints==1);
                incoming(slider,305.01,306,1,NO);
            },
            ^{
                HARNESS_CHECK(paints==1);
                [rail.layer.sublayers.firstObject removeObserver:ink forKeyPath:@"bounds"];
                [slider layoutSubviews]; cut(305,@"layout stays on last painted pixel");
                incoming(slider,305.99,306,1,NO);
            },
            ^{
                cut(305.99,@"not exactly full when in the last pixel");
                incoming(slider,306,306,1,NO);
            },
            ^{
                cut(306,@"authoritative endpoint");
                HARNESS_CHECK(slider.value==303.9f && slider.valueWrites==writes && slider.events==events &&
                    (slider.accessibilityValue==axValue || [slider.accessibilityValue isEqual:axValue]));
                HARNESS_CHECK(!rail.isAccessibilityElement && rail.accessibilityElementsHidden && ![rail hitTest:CGPointZero withEvent:nil]);
            }
        ]];
    }
    extern void SGRHarnessReport(SPTPlayerState *);
    TailItem *item = [TailItem new], *replay = [TailItem new], *replacement = [TailItem new];
    SPTPlayerTrack *otherTrack = [SPTPlayerTrack new];
    [otherTrack setValue:@"spotify:track:detached-replacement" forKey:@"URI"];
    for (TailItem *state in @[item,replay,replacement]) {
        [state setValue:state == replacement ? otherTrack : SGPlayerState().track forKey:@"track"];
        [state setValue:@306 forKey:@"duration"];
        state.playbackId = state == replay ? @"repeat" : @"first";
    }
    [turns addObjectsFromArray:@[
        ^{
            SGRHarnessReport(item);
            [slider removeFromSuperview]; mount(NO,0);
            incoming(slider,304.6,306,1,NO);
        },
        ^{
            HarnessTailLink *old = tailLinks.lastObject;
            HARNESS_CHECK(old && !old.invalid);
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
            NSUInteger walks = slider.ancestorQueries;
            [(id<SGPlayerStateObserver>)rail playerStateDidReport:replacement];
            [(id<SGPlayerStateObserver>)rail playerStateDidReport:item];
            HARNESS_CHECK(slider.ancestorQueries == walks);
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            cut(slider.value,@"a track change and return while locked retire the old tail");
            HARNESS_CHECK(tailLinks.lastObject.invalid);
        },
        ^{
            SGRHarnessReport([TailItem new]);
            NSUInteger issued = tailLinks.count;
            [slider removeFromSuperview];mount(NO,304.4);
            cut(303.9,@"cold open keeps the native cut until a mounted update");
            HARNESS_CHECK(tailLinks.count == issued);
            incoming(slider,304.4,306,1,NO);
        },
        ^{
            SGRHarnessSetMediaTime(now+=.5); [tailLinks.lastObject fire];
            cut(304.9,@"first mounted update starts the cold-open tail");
            SGRHarnessReport(item);
            SGRHarnessReport(replay);
            cut(slider.value,@"replay after first identity report retires cold mount");
            incoming(slider,304.8,306,1,NO);
        },
        ^{
            SGRHarnessReport([TailItem new]);
            cut(slider.value,@"cleared track report retires the tail");
            HARNESS_CHECK(tailLinks.lastObject.invalid);
        }
    ]];
    for (NSNumber *inTail in @[@YES,@NO]) {
        for (id report in @[replay, replacement, [TailItem new], NSNull.null]) {
            [turns addObjectsFromArray:@[
                ^{
                    SGRHarnessReport(item);
                    [slider removeFromSuperview]; mount(NO,0);
                    if (inTail.boolValue) incoming(slider,304.4,306,1,NO);
                    else slider.value=303.9;
                },
                ^{
                    HarnessTailLink *old = tailLinks.lastObject;
                    HARNESS_CHECK(inTail.boolValue ? old && !old.invalid : old.invalid);
                    NSUInteger issued = tailLinks.count;
                    [slider removeFromSuperview];
                    HARNESS_CHECK(old.invalid);
                    incoming(slider,304.8,306,1,NO);
                    if (report != NSNull.null) SGRHarnessReport(report);
                    SGRHarnessSetMediaTime(now+=4);
                    [unit.view addSubview:slider];
                    [slider layoutSubviews];
                    [old fire];
                    cut(303.9, [NSString stringWithFormat:@"%@ cannot start a detached sample after %@",
                        inTail.boolValue ? @"remounted tail" : @"remounted native rail",
                        report == replay ? @"replay" : report == replacement ? @"track change" :
                        report == NSNull.null ? @"no report" : @"cleared track"]);
                    HARNESS_CHECK(tailLinks.count == issued);
                    incoming(slider,304.8,306,1,NO);
                },
                ^{
                    SGRHarnessSetMediaTime(now+=.5); [tailLinks.lastObject fire];
                    cut(305.3,@"first post-mount update at the same position resumes advancing");
                }
            ]];
        }
    }
    [turns addObjectsFromArray:@[
        ^{
            SGRHarnessReport(item);
            [slider removeFromSuperview];mount(NO,0);
            incoming(slider,304.4,306,1,NO);
            incoming(mini,305.8,306,1,NO);
        },
        ^{
            cut(304.4,@"mini signal cannot paint full rail");
            HarnessTailLink *retiring = tailLinks.lastObject;
            SGRHarnessReport(replay);
            HARNESS_CHECK(retiring.invalid);
            SGRHarnessSetMediaTime(now+=4); [retiring fire];
            cut(slider.value,@"reported replay retires clock before receiver reset");
            incoming(slider,305.9,306,1,NO);
            incoming(slider,304.9,306,1,NO);
        },
        ^{
            cut(304.9,@"equal-length incoming model wins pending paint");
            HarnessTailLink *old = tailLinks.lastObject;
            HARNESS_CHECK(!old.invalid);
            incoming(slider,306,306,1,NO);
            incoming(slider,9,306,1,NO);
            if (!old.invalid) HARNESS_FAIL(@"old link survived a receiver model reset");
            slider.value = 9;
            HARNESS_CHECK(old.invalid);
            SGRHarnessSetMediaTime(now+=2); [old fire];
            cut(9,@"no outgoing endpoint at replay before next tick");
        },
        ^{
            cut(9,@"same-duration replay does not flash outgoing endpoint");
            incoming(slider,305.6,306,1,NO);
        },
        ^{
            cut(305.6,@"later suppressed update advances");
            incoming(slider,304.4,306,1,NO);
        },
        ^{
            cut(304.4,@"backward seek within tail");
            incoming(slider,306,306,1,NO);
            slider.value = 70;
            slider.maximumValue = 306;
        },
        ^{
            cut(70,@"old near-end model cannot undo ordinary write");
            incoming(slider,90,306,1,NO);slider.value = 90;
            incoming(slider,303.99,306,1,NO);
        },
        ^{
            cut(90,@"eligibility uses frame rather than track width");
            incoming(slider,305,306,0,NO);
            slider.value = 305;
        },
        ^{
            cut(305,@"paused model stays still");
            incoming(slider,305,306,1,NO);
        },
        ^{
            SGRHarnessSetMediaTime(now+=.5); [tailLinks.lastObject fire];
            cut(305.5,@"resume at the paused position advances");
            slider.value=305;
            incoming(slider,305.8,306,1,YES);
        },
        ^{
            cut(305,@"buffering model does not advance");
            incoming(slider,305.8,306,1,NO);
        },
        ^{
            cut(305.8,@"resumed model advances");
            HarnessTailLink *old = tailLinks.lastObject;
            SGRHarnessSetMediaTime(now+=.1); [old fire];
            incoming(slider,305.89,306,0,NO);
            HARNESS_CHECK(old.invalid);
        },
        ^{
            SGRHarnessSetMediaTime(now+=3); [tailLinks.lastObject fire];
            cut(305.89,@"paused tail stops at its reported position");
            incoming(slider,304.5,306,2,NO);
        },
        ^{
            HarnessTailLink *link = tailLinks.lastObject;
            SGRHarnessSetMediaTime(now+=.25); [link fire];
            cut(305,@"receiver rate applied once");
            incoming(slider,304.7,306,2,YES);
            HARNESS_CHECK(link.invalid);
        },
        ^{
            SGRHarnessSetMediaTime(now+=2); [tailLinks.lastObject fire];
            cut(304.7,@"buffering stops extrapolation even with a rate");
            viewport = [[UIScrollView alloc] initWithFrame:slider.frame];
            viewport.contentSize = CGSizeMake(viewport.bounds.size.width,viewport.bounds.size.height*3);
            [slider.superview addSubview:viewport];
            [viewport addSubview:slider];
            slider.frame=viewport.bounds;
            [unit viewDidLayoutSubviews];
            incoming(slider,304.5,306,2,NO);
        },
        ^{
            HarnessTailLink *link = tailLinks.lastObject;
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            [center postNotificationName:UIApplicationWillResignActiveNotification object:UIApplication.sharedApplication];
            HARNESS_CHECK(link.invalid);
            SGRHarnessSetMediaTime(now+=.375); [link fire];
            cut(304.5,@"inactive visible rail holds its last displayed sample");
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            link = tailLinks.lastObject; HARNESS_CHECK(!link.invalid);
            UIWindowScene *scene = slider.window.windowScene;
            [center postNotificationName:UISceneDidEnterBackgroundNotification object:scene];
            HARNESS_CHECK(link.invalid);
            SGRHarnessSetMediaTime(now+=10); [link fire];
            cut(slider.value,@"background scene stops the tail");
            [center postNotificationName:UISceneWillEnterForegroundNotification object:scene];
            cut(304.5,@"foreground scene reanchors at the receiver sample");
            link = tailLinks.lastObject; HARNESS_CHECK(!link.invalid);
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
            HARNESS_CHECK(link.invalid);
            SGRHarnessSetMediaTime(now+=10); [link fire];
            [center postNotificationName:UIApplicationWillEnterForegroundNotification object:nil];
            HARNESS_CHECK(tailLinks.lastObject.invalid);
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            cut(304.5,@"foreground reanchors without hidden time");
            link = tailLinks.lastObject; HARNESS_CHECK(!link.invalid);
            slider.hidden=YES;
            HARNESS_CHECK(link.invalid);
            SGRHarnessSetMediaTime(now+=10);
            slider.hidden=NO;
            cut(304.5,@"unhide reanchors at latest receiver sample");
            viewport.contentOffset = CGPointMake(0,viewport.bounds.size.height+1);
            HARNESS_CHECK(CGRectIsEmpty(SGRVisibleRectInWindow(slider)));
            HARNESS_CHECK(tailLinks.lastObject.invalid);
            SGRHarnessSetMediaTime(now+=10);
            viewport.contentOffset = CGPointZero;
            SGRHarnessSetMediaTime(now+=.25); [tailLinks.lastObject fire];
            cut(305,@"scrolling back resumes the tail without another layout or sample");
            link = tailLinks.lastObject;
            slider.value = 304.25;
            HARNESS_CHECK(link.invalid);
            [link fire];
            cut(304.25,@"native write immediately supersedes tail clock");
            incoming(slider,305.8,306,1,NO);
        },
        ^{
            HarnessTailLink *link = tailLinks.lastObject;
            HARNESS_CHECK(!link.invalid);
            UIGestureRecognizer *tap = onlyRecognizer(unit.view, NSClassFromString(@"SGRSeekTap"));
            CGRect track = [slider trackRectForBounds:slider.bounds];
            [tap setValue:[NSValue valueWithCGPoint:[slider convertPoint:CGPointMake(CGRectGetMidX(track),7) toView:unit.view]] forKey:@"start"];
            ((void (*)(id,SEL))objc_msgSend)(tap,NSSelectorFromString(@"sgr_seek"));
            cut(slider.value,@"direct seek retires the old sample without a slider write");
            HARNESS_CHECK(link.invalid);
            incoming(slider,306,306,1,NO);
        },
        ^{
            cut(306,@"full before external seek");
            [[SPTEsperantoPlayer new] seekTo:42 relative:0 options:nil creatorTimestampPositionMs:0];
            cut(slider.value,@"external seek retires an endpoint with no display link");
            incoming(slider,305.6,306,1,NO);
        },
        ^{
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
            [[SPTEsperantoPlayer new] seekTo:19 relative:0 options:nil creatorTimestampPositionMs:0];
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            cut(slider.value,@"foreground cannot reanchor the sample from before a hidden seek");
            HARNESS_CHECK(tailLinks.lastObject.invalid);
            incoming(slider,305.7,306,1,NO);
        },
        ^{
            HarnessTailLink *link = tailLinks.lastObject;
            HARNESS_CHECK(!link.invalid);
            retired=rail;
            slider.hidden = YES;
            HARNESS_CHECK(link.invalid);
            SGRHarnessReport(replacement);
            [slider removeFromSuperview];mount(NO,304.2);
            newHost=[unit.class new];newHost.view.frame=unit.view.bounds;
            [unit.view addSubview:newHost.view];[newHost.view addSubview:slider];
            [newHost viewDidLayoutSubviews];
            SGRHarnessSetMediaTime(now+=2); [link fire];
            cut(303.9,@"retired tick cannot repaint replacement before its first mounted sample");
            releasedRail = retired;
            retired = nil;
            incoming(slider,305,306,1,NO);
            [unit viewDidLayoutSubviews];
        },
        ^{
            cut(305,@"stale nested host cannot steal pending paint");
            HARNESS_CHECK(!releasedRail);
            HarnessTailLink *fresh = tailLinks.lastObject;
            HARNESS_CHECK(fresh && !fresh.invalid);
            SGRHarnessSetMediaTime(now+=2); [fresh fire];
            cut(306,@"replacement clock clamps an overshooting tick to the endpoint");
            HARNESS_CHECK(fresh.invalid);
            slider.value = 305;
            [slider beginTrackingWithTouch:nil withEvent:nil];
            [slider setValue:305.04 animated:YES];
            HARNESS_CHECK(fabs(slider.value-305.04)<.001);
            incoming(slider,306,306,1,NO);
            RailObservation *release = [RailObservation new];
            __block BOOL revealed = NO;
            release.changed = ^{
                if (!rail.hidden) {
                    cut(305.04,@"same-pixel release paints the exact cut at unhide");
                    revealed = YES;
                }
            };
            [rail addObserver:release forKeyPath:@"hidden" options:0 context:NULL];
            [slider endTrackingWithTouch:nil withEvent:nil];
            afterState(PLAYER_GATE(!heldRail(slider)), ^{
                [rail removeObserver:release forKeyPath:@"hidden"];
                HARNESS_CHECK(revealed);
                slider.maximumValue = 306;
                dispatch_async(dispatch_get_main_queue(), ^{
                    cut(slider.value,@"release supersedes old near-end sample");
                    [self finishRailTailChecks];
                });
            });
        }
    ]];
    railTurns(turns,0);
}
