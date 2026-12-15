// Native owns its independent switch. Exact Spotify 9.1.90 identifier/class, not arbitrary E labels.
// A transparent drawing mask keeps the badge's geometry and accessibility participation.
#import "Core/SGCore.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Appearance.h"

static NSHashTable<UIView *> *badges;
static char originalMaskKey, hiddenMaskKey;
static BOOL applying, enabled;
static Class retrieval;
static void installBadgeHooks(void);

static BOOL explicitBadge(UIView *view) {
    if ([view.accessibilityIdentifier isEqualToString:@"Components.UI.ExplicitIcon"]) return YES;
    return retrieval && [view isKindOfClass:retrieval];
}

static void applyBadge(UIView *view) {
    id original = objc_getAssociatedObject(view, &originalMaskKey);
    BOOL hide = enabled && explicitBadge(view);
    if (hide && !original) {
        original = view.layer.mask ?: NSNull.null;
        objc_setAssociatedObject(view, &originalMaskKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!original) return;
    if (hide) {
        if (!badges) badges = [NSHashTable weakObjectsHashTable];
        [badges addObject:view];
    }
    CALayer *mask = objc_getAssociatedObject(view, &hiddenMaskKey);
    if (hide && !mask) {
        mask = [CALayer layer];
        objc_setAssociatedObject(view, &hiddenMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    applying = YES;
    view.layer.mask = hide ? mask : original == NSNull.null ? nil : original;
    applying = NO;
    if (!hide) {
        [badges removeObject:view];
        objc_setAssociatedObject(view, &originalMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &hiddenMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void SGRefreshExplicitBadges(void) {
    if (!SGNativeUI()) return;
    BOOL next = SGFlag(SGKeyHideExplicit, NO);
    if (next == enabled) return;
    enabled = next;
    SGNowPlayingSetHideExplicit(enabled);
    if (!enabled) {
        for (UIView *view in badges.allObjects) applyBadge(view);
        return;
    }
    installBadgeHooks();
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class])
            for (UIWindow *window in ((UIWindowScene *)scene).windows) SGForEachView(window, ^(UIView *view) { applyBadge(view); });
}

%hook UIView
- (void)didMoveToWindow {
    %orig;
    if (enabled && self.window) applyBadge(self);
}
- (void)layoutSubviews {
    %orig;
    if (enabled) applyBadge(self);
}
- (void)setAccessibilityIdentifier:(NSString *)identifier {
    %orig;
    if (enabled) applyBadge(self);
}
%end

%hook CALayer
- (void)setMask:(CALayer *)mask {
    if (!NSThread.isMainThread) {
        %orig;
        return;
    }
    id delegate = enabled && !applying ? self.delegate : nil;
    if (delegate && [delegate isKindOfClass:UIView.class] && ((UIView *)delegate).layer == self && explicitBadge(delegate)) {
        objc_setAssociatedObject(delegate, &originalMaskKey, mask ?: NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        applyBadge(delegate);
        return;
    }
    %orig(mask);
}
%end

static void installBadgeHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        retrieval = SGFileprivateViewClass("_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge", UIView.class);
        %init;
    });
}

%ctor {
    if (!SGNativeUI()) return;
    enabled = SGFlag(SGKeyHideExplicit, NO);
    SGNowPlayingSetHideExplicit(enabled);
    if (enabled) installBadgeHooks();
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGPrefsChanged(); SGRefreshExplicitBadges(); });
    }];
}
