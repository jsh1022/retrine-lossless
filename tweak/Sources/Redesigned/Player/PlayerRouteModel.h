#import <Foundation/Foundation.h>

// Main thread: only the selected local Bluetooth output may own a read.
// Invalidate on the notification's posting thread, before handing route selection to main.
void SGRAppleProductsInvalidate(void);
NSUInteger SGRAppleProductsEpoch(void);
void SGRAppleProductsSelect(NSString *name, NSString *uid, NSUInteger epoch, BOOL visible);
void SGRAppleProductsStop(void);
// Cache only; safe on lookup workers.
NSString *SGRAppleProductSymbolForUID(NSString *uid);
// On main: the resolved symbol, or nil when Bluetooth power loss requires fallback without another lookup.
extern NSNotificationName const SGRAppleProductChangedNotification;
