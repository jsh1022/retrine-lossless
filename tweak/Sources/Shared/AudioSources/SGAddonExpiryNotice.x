// Authenticate expired enabled built-ins in source order when the app becomes active.
// Successful renewals are silent; only a real interaction-required signal opens WebKit.
#import "SGAddons.h"
#import "SGAudioPresentation.h"
#import "SGHostedLossless.h"
#import "SGHostedLosslessPage.h"
#import "SGHostedAuthPolicy.h"
#import "Core/SGPrefs.h"
#import "Settings/SGPageStyle.h"
#import <UIKit/UIKit.h>

static BOOL SGAddonAuthHandledActivation;
static NSUInteger SGAddonAuthGeneration;
static __weak UIViewController *SGAddonAuthStableOwner;
static __weak UIWindow *SGAddonAuthStableWindow;
static CFAbsoluteTime SGAddonAuthStableSince;
static void SGAddonAuthActivation(void);

static BOOL SGAddonAuthPresenterReady(UIViewController **result) {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    UIViewController *top=SGTopController();
    if (!top || !top.viewIfLoaded.window) return NO;
    UIViewController *visible=[top isKindOfClass:UINavigationController.class] ? ((UINavigationController *)top).visibleViewController : top;
    if ([visible isKindOfClass:UIAlertController.class] || [NSStringFromClass(visible.class) isEqual:@"SGHostedAuthController"]) return NO;
    for (UIViewController *controller=top; controller; controller=controller.parentViewController) {
        if (controller.isBeingPresented || controller.isBeingDismissed || controller.transitionCoordinator ||
            controller.presentedViewController) return NO;
    }
    *result=top;
    return YES;
}

static NSArray<NSString *> *SGAddonAuthExpiredProviders(void) {
    if (!SGFlag(SGKeyAddons,NO)) return @[];
    return SGHostedAutomaticProviders(SGAddonSources(),SGHostedProviderIdentifiers(),^BOOL(NSString *provider) {
        return SGHostedAuthenticationExpired(provider);
    });
}

static void SGAddonAuthNext(NSArray<NSString *> *providers, NSUInteger index, NSUInteger generation, NSUInteger wait) {
    if (generation != SGAddonAuthGeneration || index >= providers.count ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *provider=providers[index];
    NSString *lastKey=[@"spotifyglass.sources.auto-auth.lastAttempt." stringByAppendingString:provider];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    NSTimeInterval previous=[NSUserDefaults.standardUserDefaults doubleForKey:lastKey];
    // Re-read enabled/expired state: a user can switch off or manually authenticate a source mid-batch.
    if (SGHostedServerWaiting(provider) || ![SGAddonAuthExpiredProviders() containsObject:provider] ||
        (previous > 0 && now >= previous && now-previous < 300)) {
        SGAddonAuthNext(providers,index+1,generation,0);
        return;
    }
    UIViewController *owner=nil;
    if (!SGAddonAuthPresenterReady(&owner)) {
        if (wait < 40) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            SGAddonAuthNext(providers,index,generation,wait+1);
        });
        return;
    }
    BOOL started=SGHostedStartAutomaticAuthentication(owner,provider,^(SGHostedAutomaticAuthResult result) {
        // Cancellation is not a failed server attempt. Resume may try this source again.
        if (result != SGHostedAutomaticAuthFailed && [NSUserDefaults.standardUserDefaults doubleForKey:lastKey] == now)
            [NSUserDefaults.standardUserDefaults removeObjectForKey:lastKey];
        if (generation != SGAddonAuthGeneration || result == SGHostedAutomaticAuthCancelled) return;
        // Failures stay visible as 'authentication needed' in Sources, not as surprise dialogs.
        dispatch_async(dispatch_get_main_queue(), ^{ SGAddonAuthNext(providers,index+1,generation,0); });
    });
    if (started) [NSUserDefaults.standardUserDefaults setDouble:now forKey:lastKey];
    else if (SGHostedServerWaiting(provider)) SGAddonAuthNext(providers,index+1,generation,0);
}

static void SGAddonAuthTryStart(NSUInteger attempt, NSUInteger generation) {
    if (generation != SGAddonAuthGeneration || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIViewController *owner=nil;
    if (!SGAddonAuthPresenterReady(&owner)) {
        SGAddonAuthStableOwner=nil; SGAddonAuthStableWindow=nil;
    } else {
        UIWindow *window=owner.viewIfLoaded.window;
        if (SGAddonAuthStableOwner != owner || SGAddonAuthStableWindow != window) {
            SGAddonAuthStableOwner=owner; SGAddonAuthStableWindow=window;
            SGAddonAuthStableSince=CFAbsoluteTimeGetCurrent();
        }
        if (CFAbsoluteTimeGetCurrent()-SGAddonAuthStableSince >= 2) {
            SGAddonAuthNext(SGAddonAuthExpiredProviders(),0,generation,0);
            return;
        }
    }
    if (attempt < 40) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        SGAddonAuthTryStart(attempt+1,generation);
    });
}

static void SGAddonAuthActivation(void) {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || SGAddonAuthHandledActivation) return;
    SGAddonAuthHandledActivation=YES;
    SGAddonAuthTryStart(0,++SGAddonAuthGeneration);
}

%ctor {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGAddonAuthActivation(); });
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGAddonAuthGeneration++;
            SGAddonAuthHandledActivation=NO;
            SGAddonAuthStableOwner=nil; SGAddonAuthStableWindow=nil;
        });
    }];
    dispatch_async(dispatch_get_main_queue(), ^{ SGAddonAuthActivation(); });
}
