#import <Foundation/Foundation.h>

BOOL SGRedesignedUI(void) { return NO; }
BOOL SGRedesignAvailable(void) {
    if (@available(iOS 26, *)) return YES;
    return NO;
}
