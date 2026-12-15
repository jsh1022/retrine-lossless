#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGPrefs.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Appearance/Repaint.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRepaint.h"
#import "../harness-fail.h"
#include <stdlib.h>
#include <string.h>

BOOL SGRedesignedUI(void) { const char *look = getenv("LOOK"); return look && strcmp(look, "redesign") == 0; }
UIColor *SGRSecondary(void) { return UIColor.grayColor; }
BOOL SGNativeUI(void) { return !SGRedesignedUI(); }
void SGNowPlayingSetHideExplicit(BOOL hide) {}
static NSUInteger checks;
static void expect(BOOL ok, NSString *name) { checks++; if (!ok) HARNESS_FAIL(@"%@", name); }
static void refresh(void) { SGPrefsChanged(); SGNativeUI() ? SGRefreshExplicitBadges() : SGRRefreshExplicitBadges(); }
static void stored(BOOL native, BOOL redesign) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGKeyHideExplicit: @(native), SGRKeyHideExplicit: @(redesign)}
                                                 forName:NSArgumentDomain];
    refresh();
}
static void layout(UIView *view) { [view setNeedsLayout]; [view layoutIfNeeded]; }
static UIImage *drawing(UIView *view) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [view.layer renderInContext:context.CGContext];
    }];
}
static BOOL paints(UIView *view) {
    UIImage *image = drawing(view);
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0,0,1,1), image.CGImage);
    CGContextRelease(context); CGColorSpaceRelease(space);
    return pixel[3] != 0;
}
static UIView *badge(Class cls, NSString *identifier) {
    UIView *view = [[cls alloc] initWithFrame:CGRectMake(0, 0, 16, 16)];
    view.accessibilityIdentifier = identifier;
    view.accessibilityLabel = @"Explicit";
    view.isAccessibilityElement = YES;
    view.backgroundColor = UIColor.whiteColor;
    layout(view);
    return view;
}

@interface OrdinaryView : UIView
@property (nonatomic) NSUInteger reads;
@end
@implementation OrdinaryView
- (NSString *)accessibilityIdentifier { self.reads++; return super.accessibilityIdentifier; }
@end

// Same nested Spotify type after its declaring source file has moved.
@interface _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_0000000000000000000000000000000013ExplicitBadge : UIView @end
@implementation _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_0000000000000000000000000000000013ExplicitBadge @end
// A same-named type from another file that is not a view must not make the lookup ambiguous.
@interface _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_1111111111111111111111111111111113ExplicitBadge : NSObject @end
@implementation _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_1111111111111111111111111111111113ExplicitBadge @end

@interface _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge : UIView @end
@implementation _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge @end

@interface StandaloneLayer : CALayer
@end
@implementation StandaloneLayer
- (id<CALayerDelegate>)delegate {
    if (!NSThread.isMainThread) HARNESS_FAIL(@"background layer delegate inspected");
    return super.delegate;
}
@end

static void selectStyle(SGRExplicitBadgeStyle style) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyExplicitBadgeStyle: @(style), SGRKeyHideExplicit: @YES} forName:NSArgumentDomain];
    refresh();
}

static NSArray<CALayer *> *overlays(UIView *parent) {
    NSMutableArray *layers = [NSMutableArray array];
    for (CALayer *layer in parent.layer.sublayers)
        if (!layer.delegate && layer.contents) [layers addObject:layer];
    return layers;
}

// Average the actual overlay pixels in premultiplied sRGB; transparent space cancels in the channel ratios.
static BOOL overlayInk(CALayer *overlay, BOOL red) {
    CGImageRef image = (__bridge CGImageRef)overlay.contents;
    if (!image) return NO;
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    if (!pixel[3]) return NO;
    if (!red) return abs(pixel[0] - pixel[1]) <= 2 && abs(pixel[1] - pixel[2]) <= 2;
    return fabs(pixel[0] - pixel[3] * 243.0/255) <= 2 && fabs(pixel[1] - pixel[3] * 114.0/255) <= 2 &&
           fabs(pixel[2] - pixel[3] * 127.0/255) <= 2;
}

static void checkStyles(UIWindow *window) {
    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 20, 200, 16)];
    UIView *left = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 16)];
    UIView *right = [[UIView alloc] initWithFrame:left.bounds];
    UIView *e = badge(UIView.class, @"Components.UI.ExplicitIcon");
    UIView *age = badge(UIView.class, @"Components.UI.19andOverIcon");
    [left addSubview:e];
    [right addSubview:age];
    [stack addArrangedSubview:left];
    [stack addArrangedSubview:right];
    stack.spacing = 4;
    UILabel *artist = [UILabel new];
    artist.text = @"Artist";
    [stack addArrangedSubview:artist];
    for (UIView *holder in @[left, right]) {
        NSLayoutConstraint *width = [holder.widthAnchor constraintEqualToConstant:16];
        width.priority = 999;
        width.active = YES;
    }
    [window addSubview:stack];
    Class nineteen = _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class;
    UIView *privateAge = badge(nineteen, nil);
    [window addSubview:privateAge];
    CALayer *spotify = [CALayer layer];
    spotify.frame = e.bounds; spotify.backgroundColor = UIColor.whiteColor.CGColor;
    e.layer.mask = spotify;

    layout(stack);
    CGFloat bothX = CGRectGetMinX(artist.frame);
    left.hidden = YES;
    layout(stack);
    CGFloat singleX = CGRectGetMinX(artist.frame);
    left.hidden = NO;
    layout(stack);
    expect(bothX - singleX == 20, @"Spotify lays out each 16 pt badge and 4 pt gap");
    selectStyle(SGRExplicitBadgeE);
    layout(stack);
    expect(CGRectGetMinX(artist.frame) == singleX && !left.hidden && !right.hidden &&
           stack.arrangedSubviews.count == 3, @"two marked holders take exactly one slot before the artist");
    selectStyle(SGRExplicitBadgeSpotify);
    layout(stack);
    expect(CGRectGetMinX(artist.frame) == bothX, @"Spotify restores the second slot and gap");
    selectStyle(SGRExplicitBadgeE);
    expect(!paints(e) && !paints(age) && !paints(privateAge), @"both component originals and the private 19 are masked");
    expect(overlays(left).count + overlays(right).count == 1, @"both visible holders share one replacement");
    CALayer *glyph = overlays(left).firstObject ?: overlays(right).firstObject;
    expect(overlayInk(glyph, NO), @"E paints neutral gray pixels");
    id square = glyph.contents;
    selectStyle(SGRExplicitBadge19);
    expect(overlays(left).count + overlays(right).count == 1 &&
           (overlays(left).firstObject ?: overlays(right).firstObject).contents != square, @"19 redraws the existing group immediately");
    expect(overlayInk(overlays(left).firstObject ?: overlays(right).firstObject, YES), @"19 paints F3727F pixels");
    e.alpha = 0;
    layout(stack);
    expect(!left.hidden && !right.hidden && overlays(right).count == 1 && CGRectGetMinX(artist.frame) == singleX,
           @"a transparent icon in a visible holder still leaves only one slot before the artist");
    e.alpha = 1;
    left.hidden = YES;
    layout(stack);
    expect(CGRectGetMinX(artist.frame) == singleX, @"the artist stays in place when Spotify hides the first holder");
    expect(overlays(left).count == 0 && overlays(right).count == 1, @"hidden holder gives the visible sibling its badge");
    age.accessibilityIdentifier = @"Podcast.Row.MarkAsPlayed.ExplicitIcon";
    expect(paints(age) && overlays(right).count == 0, @"reuse for a podcast action restores the original drawing");
    left.hidden = NO;
    layout(stack);
    expect(CGRectGetMinX(artist.frame) == bothX, @"reusing the second badge restores its layout slot");
    expect(overlays(left).count == 1 && e.isAccessibilityElement && [e.accessibilityLabel isEqual:@"Explicit"] &&
           [e.accessibilityIdentifier isEqual:@"Components.UI.ExplicitIcon"], @"replacement retains the source semantics");
    selectStyle(SGRExplicitBadgeHidden);
    expect(!paints(e) && overlays(left).count == 0, @"Hidden removes the glyph and leaves the source masked");
    selectStyle(SGRExplicitBadgeSpotify);
    expect(e.layer.mask == spotify && paints(e) && !privateAge.layer.mask, @"Spotify restores originals despite legacy hide");
    // Constraint-based stacks keep both views visible and accessible, including during reuse.
    UIView *pair = [[UIView alloc] initWithFrame:CGRectMake(0, 45, 180, 16)];
    UIView *first = badge(UIView.class, @"Components.UI.ExplicitIcon");
    UIView *second = badge(UIView.class, @"Components.UI.19andOverIcon");
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"Artist";
    for (UIView *item in @[first, second, subtitle]) {
        item.translatesAutoresizingMaskIntoConstraints = NO;
        [pair addSubview:item];
        [item.topAnchor constraintEqualToAnchor:pair.topAnchor].active = YES;
        [item.heightAnchor constraintEqualToConstant:16].active = YES;
    }
    NSLayoutConstraint *gap = [second.leadingAnchor constraintEqualToAnchor:first.trailingAnchor constant:3];
    [NSLayoutConstraint activateConstraints:@[[first.leadingAnchor constraintEqualToAnchor:pair.leadingAnchor],
        [first.widthAnchor constraintEqualToConstant:16], [second.widthAnchor constraintEqualToConstant:16], gap,
        [subtitle.leadingAnchor constraintEqualToAnchor:second.trailingAnchor constant:3]]];
    [window addSubview:pair];
    layout(pair);
    selectStyle(SGRExplicitBadge19);
    layout(pair);
    expect(CGRectGetMinX(subtitle.frame) == 19 && !first.hidden && !second.hidden && second.isAccessibilityElement,
           @"constraint-based row overlaps both intact badges and its text follows one badge");
    second.accessibilityIdentifier = @"clean-track";
    layout(pair);
    expect(gap.constant == 3 && CGRectGetMinX(subtitle.frame) == 38, @"reuse restores Spotify's inter-item constraint");
    selectStyle(SGRExplicitBadgeSpotify);
    OrdinaryView *ordinary = [OrdinaryView new];
    ordinary.accessibilityIdentifier = @"ordinary";
    [ordinary layoutSubviews];
    expect(ordinary.reads == 0, @"hooks idle after switching back to Spotify");
}

static void check(UIWindow *window) {
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{} forName:NSArgumentDomain];
        refresh();
        Class retrieval = _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_0000000000000000000000000000000013ExplicitBadge.class;
        UIView *component = badge(UIView.class, @"Components.UI.ExplicitIcon");
        UIView *row = badge(retrieval, @"CreativeWorkPlatform_RetrievalRowKit.ExplicitBadge");
        [window addSubview:component];
        [window addSubview:row];
        UIView *page = [UIView new];
        UIView *returning = badge(UIView.class, @"Components.UI.ExplicitIcon");
        [page addSubview:returning];
        [window addSubview:page];
        [page removeFromSuperview];
        OrdinaryView *ordinary = [OrdinaryView new];
        ordinary.accessibilityIdentifier = @"ordinary";
        [ordinary layoutSubviews];
        expect(ordinary.reads == 0, @"disabled hooks must not classify an ordinary view");
        UIView *download = badge(UIView.class, @"Components.UI.DownloadBadge");
        UIView *podcast = badge(UIView.class, @"Podcast.Row.MarkAsPlayed.ExplicitIcon");
        UILabel *letter = [[UILabel alloc] initWithFrame:CGRectMake(0,0,16,16)]; letter.text = @"E";
        for (UIView *view in @[component, row]) expect(paints(view), @"default off draws explicit badge");
        stored(!SGNativeUI(), !SGRedesignedUI());
        expect(paints(component), @"inactive look's setting cannot hide a badge");
        stored(SGNativeUI(), SGRedesignedUI());
        {
            if (SGNativeUI()) sg_homeRoot = page;
            else sgr_nowPlayingRoot = page;
            CGColorRef white = UIColor.whiteColor.CGColor;
            dispatch_group_t work = dispatch_group_create();
            dispatch_semaphore_t started = dispatch_semaphore_create(0);
            dispatch_group_async(work, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                CALayer *layer = [StandaloneLayer layer];
                for (int i = 0; i < 64; ++i) {
                    CALayer *mask = [CALayer layer];
                    layer.mask = mask;
                    layer.backgroundColor = white;
                    if (layer.mask != mask || !CGColorEqualToColor(layer.backgroundColor, white))
                        HARNESS_FAIL(@"background setter did not take effect on return");
                    if (!i) dispatch_semaphore_signal(started);
                }
            });
            dispatch_semaphore_wait(started, DISPATCH_TIME_FOREVER);
            for (int i = 0; i < 8; ++i) stored(SGNativeUI() && i % 2, SGRedesignedUI() && i % 2);
            dispatch_group_wait(work, DISPATCH_TIME_FOREVER);
            if (SGNativeUI()) sg_homeRoot = nil;
            else sgr_nowPlayingRoot = nil;
        }
        [window addSubview:page];
        expect(returning.layer.mask != nil, @"badge detached at enable is masked on unchanged reattachment");
        for (UIView *view in @[component, row]) {
            expect(!paints(view), @"verified badge paints no pixels");
            expect(CGRectEqualToRect(view.frame, CGRectMake(0,0,16,16)), @"row geometry remains unchanged");
            expect(!view.hidden && view.alpha == 1 && view.isAccessibilityElement && !view.accessibilityElementsHidden &&
                   [view.accessibilityLabel isEqualToString:@"Explicit"], @"VoiceOver description and participation retained");
        }
        expect(paints(download), @"download badge is not explicit");
        expect(paints(podcast), @"unverified podcast action icon is not hidden");
        layout(letter);
        expect(letter.layer.mask == nil && [letter.text isEqualToString:@"E"], @"arbitrary E label left alone");
        component.accessibilityIdentifier = @"clean-track";
        expect(paints(component), @"reuse for clean track restores pixels immediately");
        component.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
        expect(!paints(component), @"reuse for explicit track hides badge again");
        CALayer *spotifyMask = [CALayer layer];
        spotifyMask.frame = row.bounds; spotifyMask.backgroundColor = UIColor.whiteColor.CGColor;
        row.layer.mask = spotifyMask;
        expect(!paints(row), @"Spotify mask updates cannot reveal hidden badge");
        [row removeFromSuperview];
        stored(NO, NO);
        expect(row.layer.mask == spotifyMask && paints(row), @"turning off restores latest Spotify drawing mask");
        expect(paints(component), @"turning off restores component without layout/restart");
        if (SGRedesignedUI()) checkStyles(window);
        printf("explicit badges (%s): %lu checks passed\n", SGNativeUI() ? "native" : "redesign", (unsigned long)checks);
    }
    exit(0);
}
@interface BadgeScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation BadgeScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.rootViewController = [UIViewController new];
    [window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{ check(window); });
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
