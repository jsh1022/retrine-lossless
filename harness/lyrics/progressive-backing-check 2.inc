@interface SGRKaraokeView (BackingCheck)
- (void)arrangeAt:(double)ms glide:(BOOL)glide;
- (void)followSong;
@end

static BOOL backingVisible(UIView *child) {
    return fabs(child.alpha - 0.8) < 0.000001;
}

static UIView *asideChild(UIView *row, NSString *text) {
    UIView *child = extrasLabel(row, text);
    while (child && child.superview != row) child = child.superview;
    return child;
}

static void progressiveBackingChecks(UIWindow *window) {
    extern id SGPlayerState(void);
    extern void SGHarnessPause(BOOL);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyLyricsProgressiveBacking, SGRKeyLyricsTextOrder, SGRKeyLyricsTranslation,
        SGRKeyLyricsPronunciation, SGKeyLyricsRomanised, SGKeyLyricsCulturalNotes, SGKeyLyricsCredit,
        SGKeyLyricsDelay, SGRKeyLyricsAutoTranslation, SGRKeyLyricsLook];
    NSDictionary *saved = [defaults dictionaryWithValuesForKeys:keys];
    for (NSString *key in keys) [defaults removeObjectForKey:key];
    for (NSString *key in @[SGRKeyLyricsTranslation, SGRKeyLyricsPronunciation, SGKeyLyricsCulturalNotes, SGKeyLyricsCredit])
        [defaults setBool:YES forKey:key];
    [defaults setObject:@[@"lyrics", @"translation", @"pronunciation"] forKey:SGRKeyLyricsTextOrder];
    [defaults setObject:@{@"spacing": @12} forKey:SGRKeyLyricsLook];
    SGHarnessPlayingTrack = @"backing-geometry";
    SGKaraokeLine *lead = sungLine(0, @"Lead");
    lead.backing = sungLine(5000, @"Echo");
    lead.backing.end = 8000;
    lead.pronunciation = sungLine(0, @"Reading");
    lead.translation = @"Translated";
    SGLyricsSaveAI(@"notes", SGHarnessPlayingTrack, SGLyricsGeminiLanguage(), @{@"Lead": @"Note"});
    SGKaraokeLine *next = sungLine(7500, @"Response");
    next.end = 11000;
    next.backing = sungLine(0, @"Untimed");
    next.backing.end = 0;
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:lead, next, nil];
    for (NSInteger i = 2; i <= 40; ++i) [lines addObject:sungLine(10000 + i * 1000, @"Verse")];
    SGKaraokeLine *together = lines[2];
    together.backing = sungLine(together.start, @"Together");
    together.pronunciation = sungLine(together.start, @"Unison");
    together.translation = @"In unison";
    SGKaraokeLine *last = lines.lastObject;
    last.backing = sungLine(last.start + 1000, @"Last echo");
    SGKaraokeKeepLines(SGHarnessPlayingTrack, lines);
    SGHarnessStartClock(1000, 0, -1, 0);
    SGHarnessPause(YES);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 420, 320)];
    [root.view addSubview:view];
    autoTick(view);
    UIView *(^row)(NSUInteger) = ^UIView *(NSUInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    UIView *(^child)(NSUInteger) = ^UIView *(NSUInteger i) { return [row(i) valueForKey:@"backing"]; };
    HARNESS_AWAIT(row(1) && extrasLabel(row(0), @"Note") && extrasLabel(row(0), @"Reading"));
    [view arrangeAt:1000 glide:NO];
    CGFloat full = row(0).bounds.size.height, room = child(0).bounds.size.height + 4;
    CGFloat nextTop = CGRectGetMinY(row(1).frame), pinned = CGRectGetMinY(row(0).frame);
    CGFloat invalidHeight = row(1).bounds.size.height;
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    UILabel *credit = [view valueForKey:@"credit"];
    NSArray *asides = @[@"Translated", @"Reading", @"Note"];
    CGFloat asideY[3];
    for (NSUInteger i = 0; i < asides.count; ++i) {
        UIView *aside = asideChild(row(0), asides[i]);
        check(aside != nil, [NSString stringWithFormat:@"%@ exists before collapse", asides[i]]);
        asideY[i] = aside.center.y;
    }
    check(backingVisible(child(0)) && [row(0).accessibilityValue containsString:@"Echo"],
          @"unset preference shows the full backing before its cue");
    void (^scrub)(NSInteger) = ^(NSInteger ms) {
        SGHarnessStartClock(ms, 0, -1, 0);
        [SGPlayerState() setValue:@(ms / 1000.) forKey:@"positionAsOfTimestamp"];
        [view playerStateDidReport:SGPlayerState()];
        [view tick];
    };
    scrub(7850);
    scrub(8050);
    check((row(0).accessibilityTraits & UIAccessibilityTraitSelected) && (row(1).accessibilityTraits & UIAccessibilityTraitSelected),
          @"unset preference keeps the overlap selected on the first tick of a small paused scrub past the lead's end");
    scrub(1000);
    void (^toggle)(BOOL) = ^(BOOL on) {
        UIView *old = row(0);
        [defaults setBool:on forKey:SGRKeyLyricsProgressiveBacking];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsTextDidChangeNotification object:nil];
        HARNESS_AWAIT(row(0) && row(0) != old);
    };
    toggle(YES);
    [view arrangeAt:4699 glide:NO];
    CGFloat creditTop = CGRectGetMinY(credit.frame), inset = scroll.contentInset.bottom;
    check(child(0).alpha == 0 && !row(0).clipsToBounds && row(0).bounds.size.height == full - room &&
          fabs(CGRectGetMinY(row(1).frame) - (nextTop - room)) < 0.01 && ![row(0).accessibilityValue containsString:@"Echo"],
          [NSString stringWithFormat:@"before onset no space is reserved inside or after the lead row (height %.3f / %.3f, next %.3f / %.3f)",
           row(0).bounds.size.height, full - room, CGRectGetMinY(row(1).frame), nextTop - room]);
    for (NSUInteger i = 0; i < asides.count; ++i) {
        UIView *aside = asideChild(row(0), asides[i]);
        check(aside && fabs(aside.center.y - (asideY[i] - room)) < 0.01,
              [NSString stringWithFormat:@"%@ shifts into the collapsed backing space", asides[i]]);
    }
    check(backingVisible(child(1)) && row(1).bounds.size.height == invalidHeight,
          @"a child without timing keeps its full row on a timed sheet");
    [view arrangeAt:4700 glide:NO];
    check(credit.text.length && fabs(CGRectGetMinY(credit.frame) - (creditTop + room)) < 0.01 &&
          fabs(scroll.contentInset.bottom - (inset + room)) < 0.01, @"the credit and scroll extent gain exactly the revealed room");
    check(backingVisible(child(0)) && row(0).bounds.size.height == full &&
          CGRectGetMinY(row(0).frame) == pinned && CGRectGetMinY(row(1).frame) == nextTop,
          @"on the first reveal millisecond the lead stays pinned and the next row moves by exactly the child and its gap");
    [view arrangeAt:8499 glide:NO];
    CGFloat nextFocus = CGRectGetMinY(row(1).frame), lower = CGRectGetMinY(row(2).frame);
    [view arrangeAt:8500 glide:NO];
    check(nextFocus == pinned && CGRectGetMinY(row(1).frame) == nextFocus && CGRectGetMinY(row(2).frame) == lower &&
          row(0).bounds.size.height == full - room && child(0).alpha == 0,
          @"at the exclusive collapse boundary the previous row shrinks without moving the focus or lower rows");
    scrub(6000);
    check(backingVisible(child(0)) && row(0).bounds.size.height == full, @"paused backward scrub reopens the backing");
    scrub(4699);
    scrub(4700);
    check(backingVisible(child(0)), @"the first tick of a paused forward scrub lands exactly on the cue");
    scrub(4699);
    check(child(0).alpha == 0, @"the first tick of a paused backward scrub lands just before the cue");
    scrub(4700);
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    scrub(1000);
    check(backingVisible(child(0)) && CGRectGetMinY(row(1).frame) == nextTop, @"hand browsing freezes the open backing and its row spacing");
    [view followSong];
    check(child(0).alpha == 0 && fabs(CGRectGetMinY(row(1).frame) - (nextTop - room)) < 0.01, @"following playback reconciles the frozen layout");
    check(!row(40), @"the distant verse starts outside the materialized viewport");
    scrub(51000);
    check(row(40) && backingVisible(child(40)) && [row(40).accessibilityValue containsString:@"Last echo"],
          @"a row virtualized into an active cue is already expanded");
    scrub(1000);
    toggle(NO);
    check(backingVisible(child(0)) && row(0).bounds.size.height == full && CGRectGetMinY(row(1).frame) == nextTop,
          @"switching off live restores the original row and spacing");
    toggle(YES);
    SGRLyricsLook look = SGRLyricsLookNow();
    look.spacing = 40;
    SGRSetLyricsLook(look, nil);
    // Publication is dispatched to main. This cue is on the still-displayed 12 pt stack.
    scrub(4700);
    check(backingVisible(child(0)) && CGRectGetMinY(row(0).frame) == pinned && CGRectGetMinY(row(1).frame) == nextTop,
          @"the focused top stays pinned during a cue while the new spacing is being measured");
    HARNESS_AWAIT(fabs(CGRectGetMinY(row(1).frame) - (nextTop + 28)) < 0.01);

    scrub(together.start - 301);
    UIView *duet = row(2);
    UIView *word = asideChild(duet, @"Unison");
    CGFloat tuckedY = word.center.y;
    CFTimeInterval held = [duet.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    duet.layer.speed = 0;
    duet.layer.timeOffset = held;
    scrub(together.start - 300);
    [CATransaction flush];
    duet.layer.timeOffset = held + 0.3;
    [CATransaction flush];
    CALayer *shown = word.layer.presentationLayer;
    CGFloat singingY = shown.position.y;
    BOOL moving = shown && fabs(singingY - tuckedY) > 0.01 && fabs(singingY - word.center.y) > 0.01;
    scrub(together.start);
    [CATransaction flush];
    shown = word.layer.presentationLayer;
    check(moving && (duet.accessibilityTraits & UIAccessibilityTraitSelected) && shown && fabs(shown.position.y - singingY) < 0.01,
          @"activating a co-starting lead preserves the pronunciation's in-flight reveal position");
    duet.layer.speed = 1;
    duet.layer.timeOffset = 0;
    SGHarnessPlayingTrack = @"backing-plain";
    SGKaraokeLine *plain = sungLine(0, @"Plain");
    plain.timing = SGKaraokeTimingNone;
    plain.backing = sungLine(20000, @"Unscheduled");
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[plain]);
    autoTick(view);
    HARNESS_AWAIT([row(0).accessibilityLabel isEqual:@"Plain"]);
    check(view.untimed && backingVisible(child(0)) && CGRectGetMaxY(child(0).frame) == row(0).bounds.size.height,
          @"replacement with untimed lyrics always keeps the entire backing visible");

    SGHarnessPlayingTrack = @"backing-deadlines";
    lead = sungLine(0, @"Long lead");
    lead.end = 50000;
    lead.backing = sungLine(20000, @"Harmony");
    lead.backing.end = 35000;
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[lead]);
    SGHarnessPause(NO);
    for (NSNumber *boundary in @[@19700, @35500]) {
        SGHarnessStartClock(boundary.integerValue - 5000, 1, -1, 0);
        [view playerStateDidReport:SGPlayerState()];
        autoTick(view);
        HARNESS_AWAIT([row(0).accessibilityLabel isEqual:@"Long lead"] && [[view valueForKey:@"boundaryWake"] isValid]);
        NSTimer *wake = [view valueForKey:@"boundaryWake"];
        CADisplayLink *link = [view valueForKey:@"link"];
        double scheduled = SGKaraokePositionMs() + wake.fireDate.timeIntervalSinceNow * 1000;
        check(link.paused && fabs(scheduled - boundary.doubleValue) <= (link.targetTimestamp - link.timestamp) * 1000 + 5,
              [NSString stringWithFormat:@"parked sheet schedules its next display frame for backing boundary %@", boundary]);
    }
    [view removeFromSuperview];
    for (NSString *key in keys) {
        if (saved[key] == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:saved[key] forKey:key];
    }
}
