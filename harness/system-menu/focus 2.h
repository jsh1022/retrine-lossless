#import <UIKit/UIKit.h>

extern __weak UIView *HarnessFocus;
void HarnessPost(UIAccessibilityNotifications note, id target);
#define UIAccessibilityPostNotification HarnessPost
