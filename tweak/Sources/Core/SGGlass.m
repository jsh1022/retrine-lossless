#import "SGGlass.h"
#import "SGRuntime.h"

// +effectWithStyle: is the only initializer UIGlassEffect has; a bare -init leaves the material
// unresolved and the pane renders as a plain blur, while the capsule shape, which is the view's
// own property, still comes out right. Spotify's own Reprise glass builds its effect the same way.
UIVisualEffect *SGGlassEffect(void) {
    Class glass = NSClassFromString(@"UIGlassEffect");
    if ([glass respondsToSelector:@selector(effectWithStyle:)]) return [glass effectWithStyle:0];
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
}

static UIVisualEffectView *newPane(void) {
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    glass.userInteractionEnabled = NO;
    // A pane goes in at index 0, but a host that rebuilds its content puts that in at index 0 too
    // and the pane would end up over it. Depth keeps a pane behind whatever the host draws.
    glass.layer.zPosition = -1;
    return glass;
}

UIVisualEffectView *SGGlassFor(UIView *host, const void *key) {
    UIVisualEffectView *glass = objc_getAssociatedObject(host, key);
    if (!glass) {
        glass = newPane();
        objc_setAssociatedObject(host, key, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != host) [host insertSubview:glass atIndex:0];
    return glass;
}

static char kPanesKey;

UIVisualEffectView *SGGlassAt(UIView *host, NSUInteger index) {
    NSMutableArray<UIVisualEffectView *> *panes = objc_getAssociatedObject(host, &kPanesKey);
    if (!panes) {
        panes = [NSMutableArray array];
        objc_setAssociatedObject(host, &kPanesKey, panes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    while (panes.count <= index) [panes addObject:newPane()];
    UIVisualEffectView *glass = panes[index];
    glass.hidden = NO;
    if (glass.superview != host) [host insertSubview:glass atIndex:0];
    return glass;
}

void SGHideGlassFrom(UIView *host, NSUInteger count) {
    NSArray<UIVisualEffectView *> *panes = objc_getAssociatedObject(host, &kPanesKey);
    for (NSUInteger i = count; i < panes.count; i++) panes[i].hidden = YES;
}

@interface SGGlassShape : NSObject {
@public
    BOOL capsule;
    CGFloat radius;
}
@end
@implementation SGGlassShape
@end

static char kNativeShape;

void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) {
<<<<<<< HEAD
    Class config = NSClassFromString(@"UICornerConfiguration");
    Class cornerRadius = NSClassFromString(@"UICornerRadius");
=======
    if (!glass) return;
    if ([glass isKindOfClass:SGLegacyGlassView.class]) {
        SGLegacyGlassView *legacy = (SGLegacyGlassView *)glass;
        legacy.capsule = capsule;
        legacy.cornerRadius = radius;
        return;
    }
    static Class configClass, cornerRadiusClass;
    static BOOL canCapsule, canUniform;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        configClass = NSClassFromString(@"UICornerConfiguration");
        cornerRadiusClass = NSClassFromString(@"UICornerRadius");
        canCapsule = [configClass respondsToSelector:@selector(capsuleConfiguration)];
        canUniform = [configClass respondsToSelector:@selector(configurationWithUniformRadius:)]
            && [cornerRadiusClass respondsToSelector:@selector(fixedRadius:)];
    });
    BOOL wantCapsule = capsule && canCapsule;
    SGGlassShape *cached = objc_getAssociatedObject(glass, &kNativeShape);
    if (cached && cached->capsule == wantCapsule && (wantCapsule || cached->radius == radius)) return;

>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    id shape = nil;
    if (configClass && [glass respondsToSelector:@selector(setCornerConfiguration:)]) {
        if (wantCapsule) {
            shape = [configClass capsuleConfiguration];
        } else if (canUniform) {
            shape = [configClass configurationWithUniformRadius:[cornerRadiusClass fixedRadius:radius]];
        }
    }
    if (shape) {
        [glass setCornerConfiguration:shape];
        glass.clipsToBounds = NO;
        if (!cached) {
            cached = [SGGlassShape new];
            objc_setAssociatedObject(glass, &kNativeShape, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        cached->capsule = wantCapsule;
        cached->radius = radius;
    } else {
        if (cached) objc_setAssociatedObject(glass, &kNativeShape, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass.layer.cornerRadius = capsule ? glass.bounds.size.height / 2 : radius;
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.clipsToBounds = YES;
    }
}

void SGPresentDark(UIViewController *controller) {
    controller.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    controller.presentationController.overrideTraitCollection = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
}
