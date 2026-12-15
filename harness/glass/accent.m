#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:@"legacy"]; }
BOOL SGRReduceTransparency(void) { return [NSUserDefaults.standardUserDefaults boolForKey:@"solid"]; }
BOOL SGRReduceMotion(void) { return NO; }
UIColor *SGRSolidGlassFill(void) { return [UIColor colorWithWhite:1 alpha:0.16]; }
UIColor *SGRAccent(void) { return [UIColor colorWithRed:0.25 green:0.5 blue:0.75 alpha:1]; }

@interface FallbackGlassPane : UIView
@end
@implementation FallbackGlassPane
- (BOOL)respondsToSelector:(SEL)selector {
    if (selector == @selector(setCornerConfiguration:)) return NO;
    return [super respondsToSelector:selector];
}
@end

int main(void) {
    @autoreleasepool {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        NSInteger raw = [store integerForKey:@"spotifyglass.redesign.glass.tint"];
        UIView *button = [UIButton buttonWithType:UIButtonTypeSystem];
        static char key;
        UIView *pane = SGRGlassInside(button, &key, 44);
        if ([store boolForKey:@"legacy"]) {
            HARNESS_CHECK(SGRStoredGlassTint() == SGRGlassTintNone);
            HARNESS_CHECK([pane isKindOfClass:SGLegacyGlassView.class]);
            HARNESS_CHECK(CGColorGetAlpha(((SGLegacyGlassView *)pane).contentView.backgroundColor.CGColor) == 0);
        } else if ([store boolForKey:@"solid"]) {
            HARNESS_CHECK(![pane isKindOfClass:UIVisualEffectView.class]);
            HARNESS_CHECK([pane.backgroundColor isEqual:SGRSolidGlassFill()]);
        } else {
            HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class]);
            UIGlassEffect *effect = (id)((UIVisualEffectView *)pane).effect;
            HARNESS_CHECK([effect isKindOfClass:UIGlassEffect.class]);
            UIColor *color = effect.tintColor;
            switch (raw) {
                case 0: HARNESS_CHECK(!color); break;
                case 1: HARNESS_CHECK(([color isEqual:[UIColor colorWithWhite:1 alpha:0.30]])); break;
                case 2: HARNESS_CHECK(([color isEqual:[UIColor colorWithWhite:0 alpha:0.45]])); break;
                case 3: HARNESS_CHECK(([color isEqual:[UIColor colorWithRed:0.25 green:0.5 blue:0.75 alpha:0.20]])); break;
                default: HARNESS_FAIL(@"Unexpected fixture %ld", (long)raw);
            }
            // Pane-level shape cache: transitions update cornerConfiguration, replacing a pane on the same
            // host still shapes the new pane with identical arguments, and fallback capsule panes continue
            // tracking current bounds height.
            UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 120, 44)];
            UIView *nativeA = [[UIVisualEffectView alloc] initWithEffect:nil];
            nativeA.frame = host.bounds;
            [host addSubview:nativeA];
            SGShapeGlass(nativeA, 22, YES);
            id capsuleCfg = [(id)nativeA cornerConfiguration];
            HARNESS_CHECK(capsuleCfg != nil && !nativeA.clipsToBounds);
            SGShapeGlass(nativeA, 8, NO);
            id fixed8Cfg = [(id)nativeA cornerConfiguration];
            HARNESS_CHECK(fixed8Cfg != nil && ![fixed8Cfg isEqual:capsuleCfg]);
            SGShapeGlass(nativeA, 22, YES);
            HARNESS_CHECK([[(id)nativeA cornerConfiguration] isEqual:capsuleCfg]);
            SGShapeGlass(nativeA, 14, NO);
            id fixed14Cfg = [(id)nativeA cornerConfiguration];
            HARNESS_CHECK(fixed14Cfg != nil && ![fixed14Cfg isEqual:capsuleCfg] && ![fixed14Cfg isEqual:fixed8Cfg]);

            [nativeA removeFromSuperview];
            UIView *nativeB = [[UIVisualEffectView alloc] initWithEffect:nil];
            nativeB.frame = host.bounds;
            [host addSubview:nativeB];
            HARNESS_CHECK(![[(id)nativeB cornerConfiguration] isEqual:fixed14Cfg]);
            SGShapeGlass(nativeB, 14, NO);
            HARNESS_CHECK([[(id)nativeB cornerConfiguration] isEqual:fixed14Cfg] && !nativeB.clipsToBounds);

            FallbackGlassPane *fallback = [[FallbackGlassPane alloc] initWithFrame:CGRectMake(0, 0, 120, 40)];
            SGShapeGlass(fallback, 20, YES);
            HARNESS_CHECK(fallback.layer.cornerRadius == 20 && fallback.clipsToBounds);
            fallback.bounds = CGRectMake(0, 0, 120, 60);
            SGShapeGlass(fallback, 20, YES);
            HARNESS_CHECK(fallback.layer.cornerRadius == 30 && fallback.clipsToBounds);
            SGShapeGlass(fallback, 12, NO);
            HARNESS_CHECK(fallback.layer.cornerRadius == 12 && fallback.clipsToBounds);
        }
    }
    return 0;
}
