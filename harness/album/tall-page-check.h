#import "Redesigned/Kit/SGRStretchHero.h"
#import "Redesigned/Album/SGRCoverBeside.h"
#import "Core/SGPrefs.h"
#import <objc/runtime.h>

@interface PageHeader : UIView
@property (nonatomic) BOOL regularPad;
@end
@implementation PageHeader
- (UITraitCollection *)traitCollection {
    if (!self.regularPad) return super.traitCollection;
    return [UITraitCollection traitCollectionWithTraitsFromCollections:@[super.traitCollection,
        [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPad],
        [UITraitCollection traitCollectionWithHorizontalSizeClass:UIUserInterfaceSizeClassRegular]]];
}
@end

static NSLayoutConstraint *pinEdges(UIView *child, UIView *parent, CGFloat top, CGFloat foot, UILayoutPriority priority) {
    child.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *bottom = [parent.bottomAnchor constraintEqualToAnchor:child.bottomAnchor constant:foot];
    bottom.priority = priority;
    [NSLayoutConstraint activateConstraints:@[
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor],
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:top],
        bottom]];
    return bottom;
}

static void checkTallPage(UIWindow *window, BOOL nested) {
    UIView *page = [[_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIView *element = [UIView new], *tabs = [UIView new];
    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[element, tabs]];
    outer.axis = UILayoutConstraintAxisVertical;
    [page addSubview:outer];
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[[outer.topAnchor constraintEqualToAnchor:page.topAnchor],
        [outer.leadingAnchor constraintEqualToAnchor:page.leadingAnchor], [outer.widthAnchor constraintEqualToAnchor:page.widthAnchor],
        [tabs.heightAnchor constraintEqualToConstant:100]]];
    PageHeader *header = [PageHeader new];
    header.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.CreativeWorkHeader";
    [element addSubview:header];
    pinEdges(header, element, 0, 0, UILayoutPriorityRequired);
    UIView *art = [UIView new], *anchor = [UIView new], *group = [UIView new];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 300, 32)];
    title.text = @"Native album title";
    title.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.TitleRow";
    [group addSubview:title];
    UILabel *creator = [[UILabel alloc] initWithFrame:CGRectMake(0, 32, 300, 28)];
    creator.text = @"Native artist";
    creator.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.ParentRow";
    [group addSubview:creator];
    UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(71, nested ? 0 : 70, 248, 248)];
    cover.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.ArtWorkElement.WithCoverArt";
    cover.image = solidDarkCover();
    [art addSubview:cover];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[art, anchor, group]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    UIView *container = stack;
    if (nested) {
        UIView *topGroup = [UIView new], *metadata = [UIView new], *action = [UIView new];
        UIStackView *bottomGroup = [[UIStackView alloc] initWithArrangedSubviews:@[metadata, action]];
        bottomGroup.axis = UILayoutConstraintAxisVertical;
        bottomGroup.spacing = 2;
        [NSLayoutConstraint activateConstraints:@[[metadata.heightAnchor constraintEqualToConstant:16],
                                                  [action.heightAnchor constraintEqualToConstant:48]]];
        UIStackView *contentStack = [[UIStackView alloc] initWithArrangedSubviews:@[topGroup, bottomGroup]];
        contentStack.axis = UILayoutConstraintAxisVertical;
        [contentStack setCustomSpacing:9 afterView:topGroup];
        container = [UIView new];
        [container addSubview:contentStack];
        pinEdges(contentStack, container, 0, 0, UILayoutPriorityRequired);
        [topGroup addSubview:stack];
        pinEdges(stack, topGroup, 0, 0, UILayoutPriorityRequired);
        stack.layoutMarginsRelativeArrangement = YES;
        stack.layoutMargins = UIEdgeInsetsMake(9, 0, 0, 0);
    }
    [header addSubview:container];
    NSLayoutConstraint *fitStack = pinEdges(container, header, nested ? 61 : 0, nested ? 8 : 0, UILayoutPriorityDefaultHigh);
    NSLayoutConstraint *groupHeight = [group.heightAnchor constraintEqualToConstant:nested ? 84 : 167];
    NSLayoutConstraint *artHeight = [art.heightAnchor constraintEqualToConstant:nested ? 248 : 318];
    [NSLayoutConstraint activateConstraints:@[artHeight,
        [anchor.heightAnchor constraintEqualToConstant:0], groupHeight]];
    void (^layout)(void) = ^{
        [page setNeedsLayout];
        [page layoutIfNeeded];
        [header layoutIfNeeded];
    };
    layout();
    layout();
    SGRHeaderInfo *info = nil;
    SGRStretchHero *hero = nil;
    for (UIView *v in header.subviews) {
        if ([v isKindOfClass:SGRHeaderInfo.class]) info = (id)v;
        if ([v isKindOfClass:SGRStretchHero.class]) hero = (id)v;
    }
    HARNESS_CHECK(info && hero);
    UIView *play = [info valueForKey:@"play"], *name = [info valueForKey:@"title"];
    CGFloat nativeHero = hero.restHeight;
    NSURL *dir = [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"page-movies" isDirectory:YES];
    NSURL *tall = [dir URLByAppendingPathComponent:@"tall.mp4"];
    if (window) {
        // Pin the native title to the bottom-aligned title's initial position, so both placements start at Play = 439.
        title.frame = CGRectOffset(title.frame, 0, name.frame.origin.y - CGRectGetMinY([group convertRect:group.bounds toView:header]));
        [window addSubview:page];
        layout(); layout();
        HARNESS_CHECK(title.window == window && info.pinnedTop == name.frame.origin.y);
        HARNESS_CHECK(header.bounds.size.height == 501 && play.frame.origin.y == 439);
        nativeHero = hero.restHeight;
        NSLayoutConstraint *held = [header.heightAnchor constraintEqualToConstant:501];
        held.active = YES;
        [hero showMotion:tall];
        layout(); layout();
        if ([stack customSpacingAfterView:anchor] != 75)
            HARNESS_FAIL(@"inner stack outran outer reflow: reserved %.0f instead of 67",
                         [stack customSpacingAfterView:anchor] - 8);
        HARNESS_CHECK(CGRectGetMinY([group convertRect:group.bounds toView:header]) == 401 && header.bounds.size.height == 501);
        HARNESS_CHECK(info.pinnedTop > name.frame.origin.y && play.frame.origin.y == 439);
        held.active = NO;
        layout(); layout();
        HARNESS_CHECK(header.bounds.size.height == 568 && play.frame.origin.y == 506);

        for (NSNumber *width in @[@390, @400]) {
            held.constant = 568;
            held.active = YES;
            [cover removeFromSuperview];
            page.frame = CGRectMake(0, 0, width.doubleValue, 844);
            layout();
            HARNESS_CHECK(CGSizeEqualToSize(header.bounds.size, CGSizeMake(width.doubleValue, 568)) &&
                          [stack customSpacingAfterView:anchor] == UIStackViewSpacingUseDefault);
            [art addSubview:cover];
            [hero sgr_dropMotion];
            held.active = NO;
            layout(); layout();
            HARNESS_CHECK(CGSizeEqualToSize(header.bounds.size, CGSizeMake(width.doubleValue, 501)));
            if (hero.restHeight != nativeHero)
                HARNESS_FAIL(@"cover absent at %@pt cached the expanded header: static hero %.0f instead of %.0f",
                             width, hero.restHeight, nativeHero);
            page.frame = CGRectMake(0, 0, 390, 844);
            [hero showMotion:tall];
            layout(); layout();
        }

        held.constant = 570;
        held.active = YES;
        groupHeight.constant += 2;
        page.frame = CGRectMake(0, 0, 400, 844);
        [hero sgr_dropMotion];
        layout(); layout();
        HARNESS_CHECK([stack customSpacingAfterView:anchor] == UIStackViewSpacingUseDefault && tabs.frame.origin.y == 570);
        if (hero.restHeight != nativeHero + 2)
            HARNESS_FAIL(@"static hero used stale outer 570pt instead of native 503pt: %.0f, expected %.0f", hero.restHeight, nativeHero + 2);
        held.active = NO;
        layout(); layout();
        HARNESS_CHECK(tabs.frame.origin.y == 503 && hero.restHeight == nativeHero + 2);
        page.frame = CGRectMake(0, 0, 390, 844);
        artHeight.constant += 64;
        layout(); layout();
        HARNESS_CHECK(header.bounds.size.height == 567 && play.frame.origin.y == 503);
        [hero showMotion:tall];
        layout(); layout();
        HARNESS_CHECK([stack customSpacingAfterView:anchor] == 11 && tabs.frame.origin.y == 570);
        groupHeight.constant += 2;
        [hero sgr_dropMotion];
        layout(); layout();
        HARNESS_CHECK([stack customSpacingAfterView:anchor] == UIStackViewSpacingUseDefault && tabs.frame.origin.y == 569);
        HARNESS_CHECK(hero.restHeight == nativeHero + 68);
        [hero showMotion:tall];
        layout(); layout();
        HARNESS_CHECK([stack customSpacingAfterView:anchor] == 11 && tabs.frame.origin.y == 572 && play.frame.origin.y == 506);
        held.constant = [info contentHeightForWidth:390] + SGRHeaderInfoBottom;
        held.active = YES;
        layout(); layout();
        HARNESS_CHECK(name.frame.origin.y == 0 && CGRectGetHeight(hero.bounds) > 56);
        HARNESS_CHECK(CGRectGetMaxY([hero sgr_coverArea]) == 0);
        fitStack.active = NO;
        layout(); layout();
        HARNESS_CHECK([stack customSpacingAfterView:anchor] == UIStackViewSpacingUseDefault && hero.restHeight == nativeHero + 68);
        [page removeFromSuperview];
        printf("[harness] PASS %s native column: outer lag, +2pt resize, 3pt reservation, zero title and unpinned fallback\n",
               nested ? "nested" : "simple");
        return;
    }
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
    writeBandedMovie(tall, 96, 128, CGAffineTransformIdentity, NO);
    NSURL *square = writeBandedMovie([dir URLByAppendingPathComponent:@"square.mp4"], 96, 96, CGAffineTransformIdentity, NO);
    for (NSNumber *original in @[@(UIStackViewSpacingUseDefault), @(UIStackViewSpacingUseSystem), @13]) {
        [stack setCustomSpacing:original.doubleValue afterView:anchor];
        layout(); layout();
        CGFloat nativeTitle = group.frame.origin.y, nativeName = name.frame.origin.y, nativePlay = play.frame.origin.y;
        CGFloat nativeHeight = header.bounds.size.height, nativeTabs = tabs.frame.origin.y;
        CGFloat shift = 506 - nativePlay;
        HARNESS_CHECK(shift > 0 && nativeTabs == nativeHeight);
        // Custom native gaps can grow the native high-water mark.
        nativeHero = MAX(nativeHero, hero.restHeight);
        void (^checkRestored)(void) = ^{
            layout(); layout();
            HARNESS_CHECK([stack customSpacingAfterView:anchor] == original.doubleValue);
            HARNESS_CHECK(group.frame.origin.y == nativeTitle && name.frame.origin.y == nativeName && play.frame.origin.y == nativePlay);
            HARNESS_CHECK(header.bounds.size.height == nativeHeight && tabs.frame.origin.y == nativeTabs && hero.restHeight == nativeHero);
        };
        void (^checkExpanded)(void) = ^{
            layout(); layout();
            if (fabs(group.frame.origin.y - nativeTitle - shift) > 0.5)
                HARNESS_FAIL(@"tall artwork: native TitleRow moved %.1f, expected %.1f", group.frame.origin.y - nativeTitle, shift);
            HARNESS_CHECK(fabs(name.frame.origin.y - nativeName - shift) <= 0.5 && play.frame.origin.y == 506);
            HARNESS_CHECK(header.bounds.size.height == nativeHeight + shift && tabs.frame.origin.y == nativeTabs + shift);
            HARNESS_CHECK(CGSizeEqualToSize(cover.bounds.size, CGSizeMake(248, 248)));
        };
        for (id replacement in @[NSNull.null, square]) {
            [hero showMotion:tall];
            checkRestored();
            PageClip *clip = [hero valueForKey:@"clip"];
            [clip playInFixture];
            checkExpanded();
            CGFloat top = name.frame.origin.y;
            HARNESS_CHECK(hero.restHeight == 506 && hero.dissolveHeight == 506 - (top - 28));
            HARNESS_CHECK(CGRectGetMaxY([hero sgr_coverArea]) == top);
            CGRect rest = hero.frame;
            hero.frame = CGRectMake(0, -40, 390, 546);
            HARNESS_CHECK(CGRectGetMaxY([hero sgr_coverArea]) == top + 40);
            hero.frame = rest;
            if ([NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.redesign.album.adaptiveCover"]) {
                Page p = {.page = page, .hero = hero};
                HARNESS_AWAIT(fieldIsRed(p));
                HARNESS_CHECK(hero.dissolveHeight == 506 - (top - 28));
            }
            [clip pauseInFixture];
            checkExpanded();
            AVPlayer *player = [clip valueForKey:@"player"];
            AVPlayerItemVideoOutput *output = [clip valueForKey:@"output"];
            HARNESS_AWAIT([output hasNewPixelBufferForItemTime:player.currentItem.currentTime]);
            [clip leaveFixture];
            HARNESS_CHECK(clip.layer.contents);
            checkExpanded();
            NSInteger y = 496;
            HARNESS_CHECK(y > top + 56);
            NSData *band = pixels(390, 506, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
            const uint8_t *pixel = (const uint8_t *)band.bytes + (390 * y + 195) * 4;
            HARNESS_CHECK(pixel[2] > pixel[0] && pixel[2] > 0);
            [clip playInFixture];
            Method copy = class_getInstanceMethod(AVPlayerItemVideoOutput.class, @selector(copyPixelBufferForItemTime:itemTimeForDisplay:));
            IMP failed = imp_implementationWithBlock(^CVPixelBufferRef(id output, CMTime time, CMTime *pts) { return NULL; });
            IMP real = method_setImplementation(copy, failed);
            [clip leaveFixture];
            method_setImplementation(copy, real);
            imp_removeBlock(failed);
            HARNESS_CHECK(!clip.layer.contents && clip.layer.opacity == 0);
            checkExpanded();
            HARNESS_CHECK(hero.restHeight == nativeHero);
            [clip playInFixture];
            checkExpanded();
            if (replacement == NSNull.null) {
                // PCFF may still report the expanded height on the first pass with the inner gap restored.
                NSLayoutConstraint *held = [header.heightAnchor constraintEqualToConstant:header.bounds.size.height];
                held.active = YES;
                [hero sgr_dropMotion];
                layout(); layout();
                HARNESS_CHECK(group.frame.origin.y == nativeTitle && tabs.frame.origin.y == nativeTabs + shift);
                if (hero.restHeight != nativeHero)
                    HARNESS_FAIL(@"restored token %@: held outer %.0f gave static hero %.0f instead of %.0f",
                                 original, header.bounds.size.height, hero.restHeight, nativeHero);
                held.active = NO;
            }
            else {
                [hero showMotion:replacement];
                [(PageClip *)[hero valueForKey:@"clip"] playInFixture];
            }
            checkRestored();
        }
    }
    [hero showMotion:tall];
    [(PageClip *)[hero valueForKey:@"clip"] playInFixture];
    page.frame = CGRectMake(0, 0, 820, 1000);
    layout(); layout();
    groupHeight.constant = 48;
    header.regularPad = YES;
    layout(); layout();
    HARNESS_CHECK(CGRectIsEmpty([[hero valueForKey:@"besideFrame"] CGRectValue]));
    groupHeight.constant = 167;
    layout(); layout();
    HARNESS_CHECK(!CGRectIsEmpty([[hero valueForKey:@"besideFrame"] CGRectValue]));
    HARNESS_CHECK([stack customSpacingAfterView:anchor] == 13 && header.bounds.size.height == 506 && tabs.frame.origin.y == 506);
    header.regularPad = NO;
    page.frame = CGRectMake(0, 0, 390, 844);
    layout(); layout();
    HARNESS_CHECK(play.frame.origin.y == 506 && hero.restHeight == 506);
    [hero sgr_dropMotion];
    layout(); layout();
    HARNESS_CHECK(hero.restHeight == nativeHero && header.bounds.size.height == 506);
    groupHeight.constant = 320;
    layout(); layout();
    [hero showMotion:tall];
    [(PageClip *)[hero valueForKey:@"clip"] playInFixture];
    layout(); layout();
    HARNESS_CHECK(play.frame.origin.y > 520 && hero.restHeight == 520 && [stack customSpacingAfterView:anchor] == 13);
    [hero sgr_dropMotion];
    UILabel *drawnTitle = (UILabel *)name;
    CGFloat glyphWidth = [@"W" sizeWithAttributes:@{NSFontAttributeName:drawnTitle.font}].width;
    title.text = [@"" stringByPaddingToLength:(NSUInteger)floor(815 / glyphWidth) withString:@"W" startingAtIndex:0];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *arguments = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy];
    void (^coverBeside)(BOOL) = ^(BOOL on) {
        arguments[SGRKeyCoverBeside] = @(on);
        [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
        SGPrefsChanged();
    };
    header.regularPad = YES;
    coverBeside(NO);
    page.frame = CGRectMake(0, 0, 820, 1000);
    layout(); layout();
    CGFloat singleLine = [drawnTitle sizeThatFits:CGSizeMake(820, CGFLOAT_MAX)].height;
    CGFloat wrapped = [drawnTitle sizeThatFits:CGSizeMake(780, CGFLOAT_MAX)].height;
    HARNESS_CHECK(singleLine <= ceil(drawnTitle.font.lineHeight) && wrapped > singleLine && drawnTitle.bounds.size.height == ceil(wrapped));
    CGFloat stackedHero = hero.restHeight;
    HARNESS_CHECK(CGRectIsEmpty([[hero valueForKey:@"besideFrame"] CGRectValue]) && header.bounds.size.width == 820);
    coverBeside(YES);
    layout(); layout();
    HARNESS_CHECK(!CGRectIsEmpty([[hero valueForKey:@"besideFrame"] CGRectValue]));
    coverBeside(NO);
    layout(); layout();
    HARNESS_CHECK(CGRectIsEmpty([[hero valueForKey:@"besideFrame"] CGRectValue]) && header.bounds.size.width == 820);
    if (hero.restHeight != stackedHero)
        HARNESS_FAIL(@"same-width CoverBeside toggle raised two-line static hero from %.0f to %.0f", stackedHero, hero.restHeight);
    puts("[harness] PASS tall artwork reflows the album and restores native spacing and geometry");
}

@interface TallPageHost : UIResponder <UIApplicationDelegate>
@end
@implementation TallPageHost
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        checkTallPage(window, NO);
        checkTallPage(window, YES);
        exit(0);
    });
    return YES;
}
@end
