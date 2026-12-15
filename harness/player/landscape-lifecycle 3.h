#import <UIKit/UIKit.h>

@interface LandscapeDevice : NSObject
+ (instancetype)currentDevice;
@property(nonatomic, readonly) UIUserInterfaceIdiom userInterfaceIdiom;
@property(nonatomic) UIDeviceOrientation orientation;
- (void)beginGeneratingDeviceOrientationNotifications;
- (void)endGeneratingDeviceOrientationNotifications;
@end

void checkLandscapeLifecycle(UIWindowScene *scene);
