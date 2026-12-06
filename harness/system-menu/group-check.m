// A header's controls on one glass capsule and the menu one of them opens (Kit/SGRGlass.m, SGRGlassGroupPill and its
// menu transitions), the real Kit in a Mac Catalyst window: Home's Filter menu and the Library's + (whose menu comes
// from ContextMenu.x's anchor inside it) take the capsule and the other controls away while they are up, and give each
// control back the exact alpha it had, or was given meanwhile (Home's avatar fading as the page scrolls), whatever
// ended the menu. group-check.sh builds and runs it; exits nonzero on the first failure (../harness-fail.h).
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "Redesigned/Kit/SGRGlass.h"

// The accent hook (SGRAccent.x) is not built: Spotify's green.
UIColor *SGRAccentColor(void) { return nil; }

static char kPillKey, kRowKey;

static UIView *control(UIView *host, CGFloat x) {
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(x, 0, 48, 48)];
    [host addSubview:view];
    return view;
}

static void expect(BOOL ok, NSString *what) {
    if (!ok) HARNESS_FAIL(@"%@", what);
    NSLog(@"[harness] PASS %@", what);
}

static void runCheck(UIWindow *window) {
    // Home: the holder the header places, the Filter button and the avatar on it, the avatar half faded by the scroll.
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 60, 390, 60)];
    [window addSubview:header];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(250, 8, 120, 44)];
    [header addSubview:holder];
    UIView *filter = control(header, 256), *face = control(header, 310);
    face.alpha = 0.4;
    UIView *pane = SGRGlassGroupPillInside(holder, @[filter, face], &kPillKey, holder.bounds.size);
    expect(pane && !holder.hidden, @"the pill's capsule is made");

    SGRGlassGroupMenuOpened(filter, nil);
    expect(holder.hidden && face.alpha == 0 && filter.alpha == 1, @"the Filter menu up: the capsule and the avatar go, the Filter button stays");
    SGRGlassGroupSetAlpha(face, 0.2);
    expect(face.alpha == 0, @"the page scrolling while the menu is up leaves the avatar out");
    expect(SGRGlassGroupPillInside(holder, @[filter], &kPillKey, holder.bounds.size) == pane && holder.hidden,
           @"a layout pass while the menu is up leaves the group as the menu holds it");
    UIView *other = control(window, 0);
    SGRGlassGroupMenuClosed(other);
    expect(holder.hidden && face.alpha == 0, @"a menu from no control of the group ends nothing of it");
    SGRGlassGroupMenuClosed(filter);
    expect(!holder.hidden && fabs(face.alpha - 0.2) < 0.001,
           [NSString stringWithFormat:@"the menu ended: the capsule back, the avatar at the alpha the scroll gave it (%.2f)", face.alpha]);
    SGRGlassGroupSetAlpha(face, 0.7);
    expect(fabs(face.alpha - 0.7) < 0.001, @"with no menu up the scroll fades the avatar itself");

    // The Library: Search, + and the avatar in Spotify's row, the menu from an anchor inside the +.
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(200, 200, 144, 48)];
    [window addSubview:row];
    UIView *search = control(row, 0), *plus = control(row, 48), *avatar = control(row, 96);
    UIView *capsule = SGRGlassGroupPill(row, @[search, plus, avatar], &kRowKey, 44, -2);
    UIView *rowHolder = capsule.superview;
    expect(capsule && CGRectEqualToRect(rowHolder.frame, CGRectMake(2, 2, 140, 44)) && row.subviews.firstObject == rowHolder,
           [NSString stringWithFormat:@"one capsule behind the row's three controls (%@)", NSStringFromCGRect(rowHolder.frame)]);
    UIButton *anchor = [[UIButton alloc] initWithFrame:plus.bounds];
    [plus addSubview:anchor];
    SGRGlassGroupMenuOpened(anchor, nil);
    expect(rowHolder.hidden && search.alpha == 0 && avatar.alpha == 0 && plus.alpha == 1,
           @"the +'s menu up: the capsule, Search and the avatar go, the + stays");
    SGRGlassGroupMenuClosed(anchor);
    expect(!rowHolder.hidden && search.alpha == 1 && avatar.alpha == 1, @"the +'s menu ended: all back");

    UIView *loose = control(window, 100);
    SGRGlassGroupMenuOpened(loose, nil);
    expect(!rowHolder.hidden && !holder.hidden && search.alpha == 1, @"a menu from a control in no group touches no group");

    printf("[harness] PASS header group\n");
    fflush(stdout);
    exit(0);
}

@interface GroupCheckApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation GroupCheckApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    self.window.rootViewController = [UIViewController new];
    __block id key = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:key];
        dispatch_async(dispatch_get_main_queue(), ^{ runCheck(self.window); });
    }];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ HARNESS_FAIL(@"timed out"); });
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(GroupCheckApp.class));
    }
}
