#import "../harness-fail.h"
#import "SGRGlass.h"
#import "SGRSheetPopups.m"
#import "ProfilePlaylists.m"

@interface HarnessShareMenu : UIViewController @end
@implementation HarnessShareMenu @end
@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell : UIView @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell @end

@interface _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar @end

@interface BackPaneObserver : NSObject @end
@implementation BackPaneObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    HARNESS_CHECK(CGPointEqualToPoint([(UIView *)object center], CGPointMake(32, 37)));
}
@end

void HarnessCheckBackButton(UIView *host) {
    UIView *bar = [[_TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar alloc] initWithFrame:host.bounds];
    bar.accessibilityIdentifier = @"PremiumDestinationPage.HeaderNavigationBar";
    UIView *button = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 64)];
    button.accessibilityIdentifier = @"Components.Header.UI.BackButton";
    button.backgroundColor = UIColor.grayColor;
    button.clipsToBounds = YES;
    [bar addSubview:button];
    UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(16, 21, 32, 32)];
    disc.layer.cornerRadius = 16;
    disc.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    [button addSubview:disc];
    UIImage *image = [UIImage systemImageNamed:@"chevron.left"];
    UIImageView *icon = [[UIImageView alloc] initWithImage:image];
    icon.frame = CGRectMake(8, 8, 16, 16);
    [disc addSubview:icon];
    [host addSubview:bar];
    [bar layoutIfNeeded];
    UIView *pane = button.subviews.firstObject;
    HARNESS_CHECK(SGRIsGlassShape(pane) && CGSizeEqualToSize(pane.bounds.size, CGSizeMake(44, 44)));
    HARNESS_CHECK(CGPointEqualToPoint(pane.center, CGPointMake(32, 37)));
    HARNESS_CHECK([pane isKindOfClass:SGLegacyGlassView.class]);
    SGLegacyGlassView *glass = (id)pane;
    HARNESS_CHECK(glass.capsule && glass.cornerRadius == 22);
    HARNESS_CHECK(!button.clipsToBounds && !button.opaque && !disc.opaque);
    HARNESS_CHECK(!button.layer.backgroundColor || CGColorGetAlpha(button.layer.backgroundColor) == 0);
    HARNESS_CHECK(!disc.layer.backgroundColor || CGColorGetAlpha(disc.layer.backgroundColor) == 0);
    UIView *film = [UIView new];
    film.backgroundColor = UIColor.whiteColor;
    [glass.contentView addSubview:film];
    [button insertSubview:disc atIndex:0];
    BackPaneObserver *observer = [BackPaneObserver new];
    [pane addObserver:observer forKeyPath:@"center" options:0 context:NULL];
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
    [pane removeObserver:observer forKeyPath:@"center"];
    HARNESS_CHECK(button.subviews.firstObject == pane && CGPointEqualToPoint(pane.center, CGPointMake(32, 37)));
    HARNESS_CHECK([film.backgroundColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(icon.image == image && !icon.hidden && icon.alpha == 1 && icon.window == host.window);
    [bar removeFromSuperview];
}

void HarnessSecondarySurfaces(UINavigationController *nav, UIViewController *visibility) {
    UIView *host = visibility.view;
    CGRect bounds = host.bounds;
    extern BOOL harnessSolidGlass;
    harnessSolidGlass = YES;
    HARNESS_CHECK(SGGlassPaneKind() == SGPaneSystem);
    UIView *add = [[_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell alloc] initWithFrame:bounds];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    holder.accessibilityIdentifier = @"PlaylistCuration.AddButton";
    UIView *box = [[UIView alloc] initWithFrame:holder.bounds];
    box.backgroundColor = UIColor.grayColor;
    [holder addSubview:box];
    [add addSubview:holder];
    [host addSubview:add];
    [add setNeedsLayout];
    [add layoutIfNeeded];
    HARNESS_CHECK(box.subviews.count == 1 && [box.subviews.firstObject isMemberOfClass:UIView.class] &&
        box.subviews.firstObject.backgroundColor && !box.subviews.firstObject.subviews.count);
    [add removeFromSuperview];
    harnessSolidGlass = NO;
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetMaxY(bounds) - 94, bounds.size.width, 94)];
    plate.backgroundColor = UIColor.blackColor;
    [host addSubview:plate];
    UIButton *action = [[UIButton alloc] initWithFrame:CGRectInset(plate.frame, 32, 0)];
    action.frame = CGRectMake(32, plate.frame.origin.y + 8, action.bounds.size.width, 48);
    [host addSubview:action];
    selectionPlate(plate);
    HARNESS_CHECK(!plate.layer.backgroundColor || CGColorGetAlpha(plate.layer.backgroundColor) == 0);
    CGPoint center = CGPointMake(CGRectGetMidX(action.frame), CGRectGetMidY(action.frame));
    HARNESS_CHECK([host hitTest:center withEvent:nil] == action);
    UIView *painted = nil;
    for (UIView *view in host.subviews) {
        if (view.userInteractionEnabled || view == plate || view.frame.size.width != bounds.size.width) continue;
        if (CGRectGetMinY(view.frame) == CGRectGetMinY(plate.frame) - 30 &&
            CGRectGetMaxY(view.frame) == CGRectGetMaxY(plate.frame)) painted = view;
    }
    if (!painted || painted.window != host.window)
        HARNESS_FAIL(@"profile selection %@ button %@ backings %@", NSStringFromCGRect(plate.frame), NSStringFromCGRect(action.frame), host.subviews);
    [painted updateTraitsIfNeeded];
    HARNESS_CHECK(painted.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    [plate removeFromSuperview];
    selectionPlate(plate);
    HARNESS_CHECK(!painted.superview && CGColorEqualToColor(plate.layer.backgroundColor, UIColor.blackColor.CGColor));

    HarnessShareMenu *share = [HarnessShareMenu new];
    [nav pushViewController:share animated:NO];
    [nav.view layoutIfNeeded];
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 120, 328, 110)];
    [share.view addSubview:scroll];
    UIButton *row = [[UIButton alloc] initWithFrame:scroll.bounds];
    [scroll addSubview:row];
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectMake(256, 8, 56, 56)];
    [row addSubview:glyph];
    shareAction(glyph, HarnessShareMenu.class);
    UIView *backing = nil;
    for (UIView *view in scroll.subviews) {
        if (!view.userInteractionEnabled && CGRectEqualToRect(view.frame, glyph.frame)) backing = view;
    }
    HARNESS_CHECK(backing && backing.window == scroll.window);
    [backing updateTraitsIfNeeded];
    HARNESS_CHECK(backing.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK([scroll hitTest:CGPointMake(284, 36) withEvent:nil] == row);
    [glyph removeFromSuperview];
    shareAction(glyph, HarnessShareMenu.class);
    HARNESS_CHECK(!backing.superview);
}
