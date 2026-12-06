#import <UIKit/UIKit.h>
UIViewController *SGHostedLosslessAuthPage(NSString *provider, void (^completion)(BOOL verified));
typedef NS_ENUM(NSInteger, SGHostedAutomaticAuthResult) {
    SGHostedAutomaticAuthSuccess,
    SGHostedAutomaticAuthFailed,
    SGHostedAutomaticAuthCancelled,
};
// One normal authentication at a time; UI appears only on an interaction-required signal.
BOOL SGHostedStartAutomaticAuthentication(UIViewController *owner, NSString *provider,
                                         void (^completion)(SGHostedAutomaticAuthResult result));
