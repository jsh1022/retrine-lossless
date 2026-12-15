extern dispatch_block_t artistEditReadAdmitted;
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UIButton *logoButton(UIView *parent, NSString *title) {
    if ([parent isKindOfClass:UIButton.class] && [[(UIButton *)parent configuration].title isEqual:title]) return (UIButton *)parent;
    for (UIView *v in parent.subviews) { UIButton *button = logoButton(v, title); if (button) return button; }
    return nil;
}
static NSData *logoRegion(UIView *view, CGRect rect) {
    size_t w = ceil(rect.size.width), h = ceil(rect.size.height);
    NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes,w,h,8,w*4,space,kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    HARNESS_CHECK(ctx);
    CGContextTranslateCTM(ctx,0,h); CGContextScaleCTM(ctx,1,-1);
    CGContextTranslateCTM(ctx,-rect.origin.x,-rect.origin.y);
    [view.layer renderInContext:ctx];
    CGContextRelease(ctx); CGColorSpaceRelease(space);
    return pixels;
}
static NSData *logoDrawing(UIView *view) { return logoRegion(view,view.bounds); }
static BOOL hasPaint(NSData *rgba) {
    const uint8_t *p = rgba.bytes;
    for (NSUInteger i = 3; i < rgba.length; i += 4) if (p[i]) return YES;
    return NO;
}
static UIView *logoContainerOf(UIView *header) {
    for (UIView *v = header.superview; v; v = v.superview) {
        if ([NSStringFromClass(v.class) containsString:@"HeaderContainer"]) return v;
    }
    return nil;
}
static UIView *logoTabsOf(UIView *stack) {
    for (UIView *v in stack.subviews) {
        if ([v.accessibilityIdentifier isEqualToString:@"PCFFTabLayoutViewController.tabsViewAccessibilityID"]) return v;
    }
    return nil;
}
static void verifyUnoccludedMidScroll(UIView *stack, UIView *container, UIView *hero, UIView *subject,
                                      CGFloat collapseY, NSString *label) {
    CGFloat savedZ = container.layer.zPosition;
    container.layer.zPosition = 1;
    CGRect heroInStack = [stack convertRect:hero.bounds fromView:hero];
    CGRect subjectInStack = [stack convertRect:subject.bounds fromView:subject];
    if (CGRectGetMaxY(heroInStack) > CGRectGetMinY(subjectInStack) - 7.5)
        HARNESS_FAIL(@"%@: hero bottom %.1f overlapped subject top %.1f at +%.0f",
                     label, CGRectGetMaxY(heroInStack), CGRectGetMinY(subjectInStack), collapseY);
    NSData *withHero = logoRegion(stack, subjectInStack);
    hero.hidden = YES;
    NSData *withoutHero = logoRegion(stack, subjectInStack);
    hero.hidden = NO;
    container.layer.zPosition = savedZ;
    HARNESS_CHECK(hasPaint(withoutHero));
    if (![withHero isEqual:withoutHero])
        HARNESS_FAIL(@"%@: visible pixels occluded by hero at +%.0f (hero %@, subject %@)",
                     label, collapseY, NSStringFromCGRect(heroInStack), NSStringFromCGRect(subjectInStack));
}

static void verifyLogoHero(UIView *header, SGRHeaderInfo *info, UIScrollView *scroll) {
    UIView *container = logoContainerOf(header);
    UIView *element = header.superview;
    UIView *stack = container.superview;
    UIView *tabs = logoTabsOf(stack);
    HARNESS_CHECK(container && element && stack && tabs && info.superview == stack);
    CGFloat width = container.bounds.size.width;
    CGRect savedContainer = container.frame, savedElement = element.frame, savedHeader = header.frame, savedTabs = tabs.frame;
    void (^setTabsNativeY)(CGFloat, CGFloat) = ^(CGFloat w, CGFloat y) {
        tabs.bounds = CGRectMake(0, 0, w, savedTabs.size.height);
        tabs.center = CGPointMake(w / 2, y + savedTabs.size.height / 2);
    };
    void (^place)(CGFloat,CGFloat,CGFloat) = ^(CGFloat w, CGFloat h, CGFloat collapseY){
        container.frame = CGRectMake(0,0,w,h);
        CGFloat eh = MAX(100, h - collapseY);
        element.frame = CGRectMake(0, h - eh, w, eh);
        header.frame = element.bounds;
        setTabsNativeY(w, h);
        [header setNeedsLayout]; [header layoutIfNeeded];
    };
    HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));
    place(0,568,0); HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));
    scroll.contentOffset = CGPointMake(0,-40);
    place(width,568,0); HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));

    // Realistic 9.2.2 JAY-Z nativeH=432 rest, partial/full collapse, restore, hit-testing, and pull.
    CGFloat nativeH = 432;
    scroll.contentOffset = CGPointZero;
    place(width, nativeH, 0);
    [info layoutIfNeeded];
    UIView *hero = veilFind(container,@"SGRArtistHero");
    HARNESS_CHECK(hero);
    CGFloat overhang = MIN(36, MAX(0, container.window.safeAreaInsets.top));
    CGFloat expectedArt = round(width);
    CGFloat contentH = [info contentHeightForWidth:width];
    CGFloat expectedTotal = expectedArt + 8 + contentH + SGRHeaderInfoBottom;
    CGFloat expectedExtra = MAX(0, round(expectedTotal - nativeH));
    if (CGRectGetMaxY(hero.frame) != expectedArt || CGRectGetMinY(hero.frame) != -overhang)
        HARNESS_FAIL(@"resting hero missed %.0f (frame %@)", expectedArt, NSStringFromCGRect(hero.frame));
    if ([[hero valueForKey:@"dissolveHeight"] doubleValue] > 32.5)
        HARNESS_FAIL(@"hero dissolve exceeded 32 (%.1f)", [[hero valueForKey:@"dissolveHeight"] doubleValue]);
    if (fabs(tabs.transform.ty - expectedExtra) > 0.5)
        HARNESS_FAIL(@"tabs shift missed %.0f (got %.1f)", expectedExtra, tabs.transform.ty);
    HARNESS_CHECK(fabs(CGRectGetMaxY(info.frame) - CGRectGetMinY(tabs.frame)) < 0.5);
    UIView *play = [info valueForKey:@"play"];
    CGPoint playInStack = [stack convertPoint:CGPointMake(CGRectGetMidX(play.frame), CGRectGetMidY(play.frame)) fromView:info];
    HARNESS_CHECK(playInStack.y > nativeH && playInStack.y < CGRectGetMinY(tabs.frame));
    UIView *hit = [stack hitTest:playInStack withEvent:nil];
    HARNESS_CHECK(hit == play || [hit isDescendantOfView:play]);

    // Partial (+100/+200/+260) and full (+332) collapse keep hero clear of text and restore tabs smoothly; repeated passes do not drift.
    UIView *titleLabel = [info valueForKey:@"title"];
    CGRect restHero = hero.frame, restInfo = info.frame, restTabs = tabs.frame;
    for (int i = 0; i < 2; i++) {
        for (NSNumber *step in @[@100, @200, @260]) {
            CGFloat collapseY = step.doubleValue;
            scroll.contentOffset = CGPointMake(0, collapseY);
            place(width, nativeH, collapseY);
            [info layoutIfNeeded];
            CGFloat midShift = round(expectedExtra * (1.0 - collapseY / (nativeH - 100.0)));
            HARNESS_CHECK(fabs(tabs.transform.ty - midShift) < 0.5 && fabs(CGRectGetMaxY(info.frame) - CGRectGetMinY(tabs.frame)) < 0.5);
            verifyUnoccludedMidScroll(stack, container, hero, titleLabel, collapseY, @"text");
        }
        scroll.contentOffset = CGPointMake(0, nativeH - 100);
        place(width, nativeH, nativeH - 100);
        HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && fabs(CGRectGetMinY(tabs.frame) - nativeH) < 0.5 && info.alpha == 0);
        scroll.contentOffset = CGPointZero;
        place(width, nativeH, 0);
        [info layoutIfNeeded];
        HARNESS_CHECK(CGRectEqualToRect(hero.frame, restHero) && CGRectEqualToRect(info.frame, restInfo) &&
                      CGRectEqualToRect(tabs.frame, restTabs) && fabs(tabs.transform.ty - expectedExtra) < 0.5 && info.alpha == 1);
    }

    // Pull past the top stretches the hero without altering its resting height.
    scroll.contentOffset = CGPointMake(0,-40);
    place(width, nativeH + 120, 0);
    HARNESS_CHECK(CGRectGetMaxY(veilFind(container,@"SGRArtistHero").frame) == expectedArt);
    scroll.contentOffset = CGPointZero;
    container.frame = CGRectMake(0,0,width,568);
    element.frame = savedElement;
    header.frame = savedHeader;
    setTabsNativeY(width, savedTabs.origin.y);
    [header setNeedsLayout]; [header layoutIfNeeded];
    (void)savedContainer;
}

typedef NS_ENUM(NSUInteger, LogoFixture) { TopStrip, SparseStrips, FaintPixel };
static UIImage *faintLogo(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL,1200,400,8,4800,rgb,kCGBitmapByteOrder32Big|(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    HARNESS_CHECK(ctx);
    CGContextClearRect(ctx,CGRectMake(0,0,1200,400));
    ((uint8_t *)CGBitmapContextGetData(ctx))[4*(200*1200+600)+3] = 1;
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg); CGContextRelease(ctx); CGColorSpaceRelease(rgb);
    return image;
}
static void verifyInvisibleDraft(UIViewController *root, SGRHeaderInfo *info, NSString *uri, LogoFixture fixture) {
    UILabel *title = [info valueForKey:@"title"];
    [info layoutIfNeeded];
    CGRect ordinary = title.frame;
    NSData *namePixels = logoRegion(info,ordinary);
    HARNESS_CHECK(hasPaint(namePixels));
    UIImage *edge = fixture == FaintPixel ? faintLogo() : [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,100)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0,0,200,10));
        if (fixture == SparseStrips) UIRectFill(CGRectMake(0,90,200,10));
    }];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    HARNESS_CHECK([UIImagePNGRepresentation(edge) writeToURL:file atomically:YES]);
    __block BOOL saved = NO;
    SGArtistLogoAdjustments draft = {NO,fixture == FaintPixel ? 0.5 : 2,0,SGArtistLogoTintOriginal};
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file adjustments:draft progress:nil done:^(NSError *error){ HARNESS_CHECK(!error); saved = YES; }];
    HARNESS_AWAIT(saved && [info valueForKey:@"titleImage"]);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    [info layoutIfNeeded];
    if (![logoRegion(info,ordinary) isEqual:namePixels]) {
        if (fixture == FaintPixel) HARNESS_FAIL(@"subpixel alpha replaced the visible artist name");
        HARNESS_FAIL(@"clipped artwork replaced visible artist name");
    }
    UIView *slot = [info valueForKey:@"logo"], *play = [info valueForKey:@"play"];
    HARNESS_CHECK(CGRectEqualToRect(title.frame,ordinary) && title.isAccessibilityElement && !slot.isAccessibilityElement &&
        [title.text isEqual:(NSProcessInfo.processInfo.environment[@"HARNESS_ARTIST"] ?: @"Shawn Mendes")] && title.accessibilityCustomActions.count == 1);
    CGRect wide = info.bounds;
    info.bounds = CGRectMake(0,0,100,wide.size.height);
    [info layoutIfNeeded];
    if (fixture == FaintPixel) HARNESS_CHECK(slot.hidden && title.isAccessibilityElement);
    else HARNESS_CHECK(!slot.hidden && hasPaint(logoDrawing(slot)));
    info.bounds = wide; [info layoutIfNeeded]; HARNESS_CHECK([logoRegion(info,ordinary) isEqual:namePixels]);
    UIView *top = [info hitTest:CGPointMake(CGRectGetMidX(play.frame),CGRectGetMinY(play.frame)+1) withEvent:nil];
    HARNESS_CHECK(top == play || [top isDescendantOfView:play]);
    UILongPressGestureRecognizer *hold = (id)[info hitTest:title.center withEvent:nil].gestureRecognizers.firstObject;
    HARNESS_CHECK([hold isKindOfClass:UILongPressGestureRecognizer.class]);
    hold.state = UIGestureRecognizerStateBegan;
    HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    hold.state = UIGestureRecognizerStateEnded;
    UIViewController *sheet = [(UINavigationController *)root.presentedViewController topViewController];
    [logoButton(sheet.view,@"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    SGRHeaderInfo *preview = (id)veilFind(sheet.view,@"SGRHeaderInfo");
    [sheet.view layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
    UILabel *previewTitle = [preview valueForKey:@"title"];
    HARNESS_CHECK([logoRegion(preview,previewTitle.frame) isEqual:namePixels]);
    [sheet.view layoutIfNeeded];
    CGRect shown = [previewTitle convertRect:previewTitle.bounds toView:preview.superview];
    HARNESS_CHECK(CGRectGetMinY(shown) >= 0 && CGRectGetMaxY(shown) <= preview.superview.bounds.size.height);
    if (fixture == FaintPixel) {
        SGArtistLogoEdit *stored = [SGArtistLogoEdit beginForArtist:uri error:nil];
        HARNESS_CHECK(stored.adjustments.scale == 0.5 && fabs(stored.trimRect.size.width * 1200 - 1) < 0.001);
        [root dismissViewControllerAnimated:NO completion:nil];
        HARNESS_AWAIT(!root.presentedViewController);
        HARNESS_CHECK([stored remove:nil]);
        HARNESS_AWAIT(![info valueForKey:@"titleImage"]);
        return;
    }
    UISlider *slider = [sheet valueForKey:@"scale"];
    UIImage *master = [info valueForKey:@"titleImage"];
    CGRect ink = [SGArtistLogoEdit beginForArtist:uri error:nil].trimRect;
    slider.value = draft.scale = 0.5; [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [info showTitleImage:master trimRect:ink adjustments:draft];
    [info layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
    UIView *previewSlot = [preview valueForKey:@"logo"];
    HARNESS_CHECK(!slot.hidden && !previewSlot.hidden && !CGRectIsEmpty(slot.bounds) && hasPaint(logoDrawing(slot)) &&
        CGSizeEqualToSize(slot.bounds.size,previewSlot.bounds.size) && [logoDrawing(slot) isEqual:logoDrawing(previewSlot)]);
    slider.value = 2; [slider sendActionsForControlEvents:UIControlEventValueChanged];
    UIBarButtonItem *save = sheet.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:save.action to:save.target from:save forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController && title.isAccessibilityElement);
    SGArtistLogoEdit *stored = [SGArtistLogoEdit beginForArtist:uri error:nil];
    HARNESS_CHECK(stored.revisionID && stored.adjustments.scale == 2 && [stored remove:nil]);
    HARNESS_AWAIT(![info valueForKey:@"titleImage"]);
}
static void verifyLogos(MockArtistPageController *root, UIView *header, UIScrollView *scroll) {
    SGRHeaderInfo *info = (id)veilFind(root.view, @"SGRHeaderInfo");
    UILabel *title = [info valueForKey:@"title"];
    verifyLogoHero(header,info,scroll);
    static char key;
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &key);
    NSString *identifier = more.accessibilityIdentifier;
    HARNESS_CHECK(more && info.chooseLogo);
    HARNESS_CHECK((info.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) ==
        [NSProcessInfo.processInfo.arguments containsObject:@"rtl"]);
    root.fixtureURI = [NSURL URLWithString:@"spotify:home"];
    HARNESS_CHECK([SGRArtistURI(info, identifier) isEqual:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr"]);
    for (NSString *bad in @[@"spotify:artist:", @"spotify:artist:7n2wHs1TKAczGzO7Dd2rGé", @"spotify:artist:0000000000000000000001"]) {
        root.fixtureURI = [NSURL URLWithString:bad];
        [header setNeedsLayout]; [header layoutIfNeeded];
        HARNESS_CHECK(!info.chooseLogo);
    }
    root.fixtureURI = nil;
    for (NSString *bad in @[@"Components.UI.ContextMenuButton-", @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGé"]) {
        more.accessibilityIdentifier = bad;
        [header setNeedsLayout]; [header layoutIfNeeded];
        HARNESS_CHECK(!info.chooseLogo);
    }
    more.accessibilityIdentifier = identifier;
    [header setNeedsLayout]; [header layoutIfNeeded]; [info layoutIfNeeded];
    CGPoint middle = title.center;
    UIView *hit = [info hitTest:middle withEvent:nil];
    HARNESS_CHECK(hit && ![info hitTest:CGPointMake(3,middle.y) withEvent:nil]);
    HARNESS_CHECK([hit isDescendantOfView:scroll]);
    HARNESS_CHECK(title.isAccessibilityElement);
    HARNESS_CHECK(title.accessibilityCustomActions.count == 1);
    UIGestureRecognizer *hold = hit.gestureRecognizers.firstObject;
    HARNESS_CHECK([hold isKindOfClass:UILongPressGestureRecognizer.class] &&
        [hold.delegate gestureRecognizer:hold shouldRecognizeSimultaneouslyWithGestureRecognizer:scroll.panGestureRecognizer]);
    SGRHeaderInfo *plain = [[SGRHeaderInfo alloc] initWithFrame:info.bounds];
    [plain showTitle:@"Record" creator:nil length:@"12 songs" about:nil]; [plain layoutIfNeeded];
    UILabel *plainTitle = [plain valueForKey:@"title"];
    HARNESS_CHECK(![plain hitTest:plainTitle.center withEvent:nil] && !plainTitle.accessibilityCustomActions.count);
    [UIView performWithoutAnimation:^{
        UIImage *thin = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,1)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0,0,200,1));
        }];
        [info showTitle:title.text creator:nil length:nil about:nil];
        [info showTitleImage:thin];
        [info layoutIfNeeded];
        UIView *play = [info valueForKey:@"play"];
        UIView *top = [info hitTest:CGPointMake(CGRectGetMidX(play.frame), CGRectGetMinY(play.frame)+0.5) withEvent:nil];
        HARNESS_CHECK(top == play || [top isDescendantOfView:play]);
        [info showTitleImage:nil];
        [header setNeedsLayout]; [header layoutIfNeeded];
    }];
    NSString *uri = SGRArtistURI(info, identifier);
    [UIView setAnimationsEnabled:NO];
    verifyInvisibleDraft(root,info,uri,TopStrip);
    verifyInvisibleDraft(root,info,uri,SparseStrips);
    verifyInvisibleDraft(root,info,uri,FaintPixel);
    UIImage *red = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,100)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(50,25,100,50));
    }];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
    __block BOOL imported = NO;
    [edit importFile:file progress:nil done:^(NSError *error) { HARNESS_CHECK(!error); imported = YES; }];
    HARNESS_AWAIT(imported && [info valueForKey:@"titleImage"]);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    UIView *picture = [info valueForKey:@"logo"];
    HARNESS_CHECK(picture.isAccessibilityElement && !title.isAccessibilityElement && [picture.accessibilityLabel isEqual:title.text] &&
        [picture.accessibilityCustomActions.firstObject.name isEqual:@"Choose Logo"] && !title.accessibilityCustomActions.count);
    [UIView setAnimationsEnabled:NO];
    UIAccessibilityCustomAction *choose = picture.accessibilityCustomActions.firstObject;
    HARNESS_CHECK([UIApplication.sharedApplication sendAction:choose.selector to:choose.target from:choose forEvent:nil]);
    HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    UINavigationController *nav = (id)root.presentedViewController;
    UIViewController *sheet = nav.topViewController;
    HARNESS_CHECK(logoButton(sheet.view, @"Edit Logo"));
    HARNESS_CHECK(!(logoButton(sheet.view, @"Use Automatic").accessibilityTraits & UIAccessibilityTraitSelected));
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    SGRHeaderInfo *preview = (id)veilFind(sheet.view, @"SGRHeaderInfo");
    UIImage *master = [info valueForKey:@"titleImage"];
    SGArtistLogoEdit *saved = [SGArtistLogoEdit beginForArtist:uri error:nil];
    UISwitch *trim = [sheet valueForKey:@"trim"];
    UISlider *scale = [sheet valueForKey:@"scale"], *offset = [sheet valueForKey:@"offset"];
    UISegmentedControl *tint = [sheet valueForKey:@"tint"];
    [sheet.view layoutIfNeeded];
    for (NSNumber *crop in @[@NO,@YES]) for (NSNumber *zoom in @[@0.5,@2]) for (NSNumber *y in @[@-32,@32]) {
        for (NSInteger color = 0; color < 3; color++) {
            trim.on = crop.boolValue; scale.value = zoom.floatValue; offset.value = y.floatValue; tint.selectedSegmentIndex = color;
            [tint sendActionsForControlEvents:UIControlEventValueChanged];
            [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){trim.on,scale.value,offset.value,color}];
            [info layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
            UIView *drawing = [preview valueForKey:@"logo"];
            if (!CGSizeEqualToSize(picture.bounds.size,drawing.bounds.size))
                HARNESS_FAIL(@"header %@ preview %@ stage %@ header widths %.1f/%.1f", NSStringFromCGRect(picture.frame),
                    NSStringFromCGRect(drawing.frame), NSStringFromCGRect(preview.superview.frame), info.bounds.size.width, preview.bounds.size.width);
            HARNESS_CHECK(picture.frame.size.height <= 64);
            HARNESS_CHECK(CGRectGetMaxY(picture.frame) <= CGRectGetMinY([[info valueForKey:@"length"] frame]));
            NSData *pixels = logoDrawing(drawing);
            NSData *live = logoDrawing(picture);
            size_t w = drawing.bounds.size.width, h = drawing.bounds.size.height;
            HARNESS_CHECK(w == (zoom.floatValue < 1 ? 64 : 256) && h == 64);
            NSUInteger row = y.floatValue < 0 ? 1 : h-2;
            CGPoint marked = CGPointMake(CGRectGetMidX(picture.frame), CGRectGetMinY(picture.frame) + row);
            HARNESS_CHECK([info hitTest:marked withEvent:nil]);
            if (zoom.intValue == 2 && !crop.boolValue) {
                HARNESS_CHECK(![info hitTest:CGPointMake(CGRectGetMinX(picture.frame)+2,marked.y) withEvent:nil]);
            }
            const uint8_t *px = pixels.bytes, *paint = px + 4*(w*row + w/2);
            if (![pixels isEqual:live]) {
                const uint8_t *other = (const uint8_t *)live.bytes + 4*(w*row + w/2);
                HARNESS_FAIL(@"trim %@ zoom %@ y %@ tint %ld preview %d/%d/%d/%d header %d/%d/%d/%d", crop,zoom,y,(long)color,
                    paint[0],paint[1],paint[2],paint[3],other[0],other[1],other[2],other[3]);
            }
            HARNESS_CHECK(paint[3] == 255 && px[4*(w*row+w/8)+3] == (crop.boolValue ? 255 : 0));
            if (color == SGArtistLogoTintOriginal) HARNESS_CHECK(paint[0] == 255 && !paint[1] && !paint[2]);
            if (color == SGArtistLogoTintWhite) HARNESS_CHECK(paint[0] == 255 && paint[1] == 255 && paint[2] == 255);
            if (color == SGArtistLogoTintAccent) HARNESS_CHECK(paint[1] > paint[0] && paint[1] > paint[2]);
        }
    }
    UIView *hero = veilFind(root.view, @"SGRArtistHero");
    UIView *container = logoContainerOf(header);
    UIView *element = header.superview;
    UIView *tabs = logoTabsOf(container.superview);
    CGRect rest = container.frame, restElement = element.frame;
    CGSize restTabsSize = tabs.bounds.size;
    CGPoint restTabsCenter = tabs.center;
    container.frame = CGRectMake(rest.origin.x, rest.origin.y, rest.size.width, 432);
    element.frame = container.bounds;
    header.frame = element.bounds;
    tabs.center = CGPointMake(restTabsCenter.x, 432 + restTabsSize.height / 2);
    [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){YES,0.5,0,0}];
    [header setNeedsLayout]; [header layoutIfNeeded];
    CGFloat shortHero = [[hero valueForKey:@"restHeight"] doubleValue];
    CGFloat shortShift = tabs.transform.ty;
    [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){YES,2,0,0}];
    [header layoutIfNeeded];
    [info layoutIfNeeded];
    HARNESS_CHECK([[hero valueForKey:@"restHeight"] doubleValue] == shortHero);
    HARNESS_CHECK(fabs((tabs.transform.ty - shortShift) - 32) < 0.5);
    CGFloat tallShift = tabs.transform.ty;
    // With a tall logo shown at nativeH=432, partial collapse (+100/+200/+260) must keep hero clear of logo pixels,
    // full collapse must restore tabs to native y, and return to rest must restore exact geometry.
    UIView *stack = container.superview;
    CGRect logoRestHero = hero.frame, logoRestInfo = info.frame, logoRestTabs = tabs.frame;
    for (NSNumber *step in @[@100, @200, @260]) {
        CGFloat collapseY = step.doubleValue;
        CGFloat eh = 432 - collapseY;
        scroll.contentOffset = CGPointMake(0, collapseY);
        element.frame = CGRectMake(0, 432 - eh, rest.size.width, eh);
        header.frame = element.bounds;
        [header setNeedsLayout]; [header layoutIfNeeded];
        [info layoutIfNeeded];
        verifyUnoccludedMidScroll(stack, container, hero, picture, collapseY, @"logo");
    }
    scroll.contentOffset = CGPointMake(0, 332);
    element.frame = CGRectMake(0, 332, rest.size.width, 100);
    header.frame = element.bounds;
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && fabs(CGRectGetMinY(tabs.frame) - 432) < 0.5 && info.alpha == 0);
    scroll.contentOffset = CGPointZero;
    element.frame = container.bounds;
    header.frame = element.bounds;
    [header setNeedsLayout]; [header layoutIfNeeded];
    [info layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(hero.frame, logoRestHero) && CGRectEqualToRect(info.frame, logoRestInfo) &&
                  CGRectEqualToRect(tabs.frame, logoRestTabs) && fabs(tabs.transform.ty - tallShift) < 0.5 && info.alpha == 1);

    container.frame = CGRectMake(rest.origin.x, rest.origin.y, rest.size.width, 432 - 60);
    element.frame = container.bounds;
    header.frame = element.bounds;
    tabs.center = CGPointMake(restTabsCenter.x, 432 - 60 + restTabsSize.height / 2);
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK([[hero valueForKey:@"restHeight"] doubleValue] == shortHero);
    HARNESS_CHECK(fabs((tabs.transform.ty - tallShift) - 60) < 0.5);
    container.frame = rest;
    element.frame = restElement;
    header.frame = element.bounds;
    tabs.center = restTabsCenter;
    [header setNeedsLayout]; [header layoutIfNeeded];
    NSData *chosenPixels = logoDrawing([preview valueForKey:@"logo"]);
    HARNESS_CHECK(![logoDrawing(picture) isEqual:chosenPixels]);
    UIBarButtonItem *save = sheet.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:save.action to:save.target from:save forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    SGArtistLogoEdit *committed = [SGArtistLogoEdit beginForArtist:uri error:nil];
    HARNESS_CHECK([saved.revisionID isEqual:committed.revisionID] && committed.adjustments.trim &&
        committed.adjustments.scale == 2 && committed.adjustments.offsetY == 32 && committed.adjustments.tint == SGArtistLogoTintAccent);
    HARNESS_AWAIT(([info layoutIfNeeded], !picture.hidden && [logoDrawing(picture) isEqual:chosenPixels]));
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    [logoButton(sheet.view, @"Reset") sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIBarButtonItem *cancel = sheet.navigationItem.leftBarButtonItem;
    [UIApplication.sharedApplication sendAction:cancel.action to:cancel.target from:cancel forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    HARNESS_CHECK([SGArtistLogoEdit beginForArtist:uri error:nil].adjustments.tint == SGArtistLogoTintAccent);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIView *parent = header.superview;
    [header removeFromSuperview];
    HARNESS_CHECK(!info.chooseLogo);
    [parent addSubview:header]; [header layoutIfNeeded];
    HARNESS_CHECK(info.chooseLogo);
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    HARNESS_CHECK(!root.presentedViewController);
    NSString *other = @"spotify:artist:0000000000000000000001";
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    artistEditReadAdmitted = ^{ HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:other error:nil] remove:nil]); };
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    if (!sheet.navigationItem.rightBarButtonItem.enabled) HARNESS_FAIL(@"unrelated edit blocked the draft");
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    artistEditReadAdmitted = ^{
        SGArtistLogoAdjustments replacement = {NO,1,0,SGArtistLogoTintWhite};
        HARNESS_CHECK([committed saveAdjustments:replacement error:nil]);
    };
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window || sheet.navigationItem.rightBarButtonItem.enabled);
    if (sheet.navigationItem.rightBarButtonItem.enabled) HARNESS_FAIL(@"metadata-retired draft opened");
    HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
        [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    for (NSNumber *beforeRead in @[@YES,@NO]) {
        info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
        nav = (id)root.presentedViewController; sheet = nav.topViewController;
        if (beforeRead.boolValue) {
            SGArtistLogoEdit *latest = [SGArtistLogoEdit beginForArtist:uri error:nil];
            HARNESS_CHECK([latest saveAdjustments:latest.adjustments error:nil]);
        } else artistEditReadAdmitted = ^{ HARNESS_CHECK(SGArtistLogosRemoveAll(nil) == SGArtistLogoClearComplete); };
        [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
        HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
            [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
        [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    }
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage]];
    [(id<UIDocumentPickerDelegate>)sheet documentPicker:picker didPickDocumentsAtURLs:@[file]];
    HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:uri error:nil] remove:nil]);
    HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
        [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    imported = NO;
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file progress:nil done:^(NSError *e){ HARNESS_CHECK(!e); imported = YES; }];
    HARNESS_AWAIT(imported && [info valueForKey:@"titleImage"]);
    __block NSUInteger changes = 0;
    id observed = [NSNotificationCenter.defaultCenter addObserverForName:SGArtistLogosDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note){ changes++; }];
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    uint64_t clock = SGArtistLogoChoiceGeneration(nil);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController && title.isAccessibilityElement && !picture.isAccessibilityElement && ![info valueForKey:@"titleImage"]);
    HARNESS_CHECK(changes == 1 && SGArtistLogoChoiceGeneration(nil) == clock+1);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:other error:nil] remove:nil]);
    HARNESS_AWAIT(changes == 2);
    clock = SGArtistLogoChoiceGeneration(nil);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController || sheet.presentedViewController);
    HARNESS_CHECK(!root.presentedViewController);
    if (changes != 2 || SGArtistLogoChoiceGeneration(nil) != clock) HARNESS_FAIL(@"current Automatic wrote a new choice");
    [NSNotificationCenter.defaultCenter removeObserver:observed];
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    HARNESS_CHECK(logoButton(sheet.view, @"Use Automatic").accessibilityTraits & UIAccessibilityTraitSelected);
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    imported = NO;
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file progress:nil done:^(NSError *error) {
        HARNESS_CHECK(!error); imported = YES;
    }];
    HARNESS_AWAIT(imported);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window || !root.presentedViewController);
    if (!root.presentedViewController) HARNESS_FAIL(@"stale Automatic silently closed");
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."] &&
        [SGArtistLogoEdit beginForArtist:uri error:nil].revisionID);
    [root dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    NSURL *manifest = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"ArtistLogos/choices.plist"];
    HARNESS_CHECK([@"damaged" writeToURL:manifest atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window);
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"Couldn’t update the saved logo choice."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIButton *automatic = logoButton(sheet.view, @"Use Automatic");
    HARNESS_CHECK(automatic && !(automatic.accessibilityTraits & UIAccessibilityTraitSelected));
    [automatic sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window);
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message isEqual:@"Custom logo storage is unavailable."]);
    NSLog(@"[harness] PASS artist logos");
    exit(0);
}
