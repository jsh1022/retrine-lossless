#import "Core/SGUIMode.h"

BOOL SGRedesignAvailable(void) { return NO; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignedUIStored(void) { return YES; }
BOOL SGNativeUI(void) { return NO; }
BOOL SGHarnessReduceTransparency(void) { return [NSProcessInfo.processInfo.arguments containsObject:@"opaque"]; }
