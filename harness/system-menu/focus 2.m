#import "focus.h"
#undef UIAccessibilityPostNotification

__weak UIView *HarnessFocus;
void HarnessPost(UIAccessibilityNotifications note, id target) {
    if (note == UIAccessibilityScreenChangedNotification) HarnessFocus = target;
    UIAccessibilityPostNotification(note, target);
}
