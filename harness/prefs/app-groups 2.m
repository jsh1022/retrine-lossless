// Focused cold/warm/failure/cross-process test for extension/AppGroups/AppGroups.m RedirectedContainer.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sys/stat.h>
#import "../harness-fail.h"

static NSUInteger gStatCalls;
static NSUInteger gCreateDirCalls;
static NSUInteger gOrigContainerCalls;
static NSUInteger gOrigSuiteCalls;
static NSUInteger gRedirectedSuiteCalls;
static NSURL *gLastSuiteContainer;
static BOOL gFailCreateDir;
static void (^gOnCreateDir)(NSURL *url);
static NSDictionary<NSString *, NSURL *> *gHostMap;
static NSArray<NSString *> *gEntitlementValue;

static int harness_stat(const char *path, struct stat *st) {
    gStatCalls++;
    return stat(path, st);
}

typedef struct __SecTask *HarnessSecTaskRef;
static HarnessSecTaskRef harness_SecTaskCreateFromSelf(CFAllocatorRef allocator) {
    return (HarnessSecTaskRef)(uintptr_t)0x1;
}
static CFTypeRef harness_SecTaskCopyValueForEntitlement(HarnessSecTaskRef task, CFStringRef entitlement, CFErrorRef *error) {
    if (!gEntitlementValue) return NULL;
    return (__bridge_retained CFTypeRef)[gEntitlementValue copy];
}
static void harness_CFRelease(CFTypeRef cf) {
    if (cf == (CFTypeRef)(uintptr_t)0x1) return;
    CFRelease(cf);
}

#define stat(path, st) harness_stat((path), (st))
#define SecTaskCreateFromSelf harness_SecTaskCreateFromSelf
#define SecTaskCopyValueForEntitlement harness_SecTaskCopyValueForEntitlement
#define CFRelease harness_CFRelease
#import "../../extension/AppGroups/AppGroups.m"
#undef CFRelease
#undef SecTaskCopyValueForEntitlement
#undef SecTaskCreateFromSelf
#undef stat

static BOOL (*gOrigCreateDir)(id, SEL, NSURL *, BOOL, NSDictionary *, NSError **);
static id (*gRealInitWithSuiteName)(id __attribute__((ns_consumed)), SEL, NSString *) NS_RETURNS_RETAINED;
static id (*gRealInitWithSuiteNameContainer)(id __attribute__((ns_consumed)), SEL, NSString *, NSURL *) NS_RETURNS_RETAINED;

static BOOL harness_createDirectoryAtURL(id self, SEL _cmd, NSURL *url, BOOL createIntermediates,
                                         NSDictionary *attributes, NSError **error) {
    gCreateDirCalls++;
    if (gOnCreateDir) gOnCreateDir(url);
    if (gFailCreateDir) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EACCES userInfo:nil];
        return NO;
    }
    return gOrigCreateDir(self, _cmd, url, createIntermediates, attributes, error);
}

static NSURL *harness_origContainerURL(id self, SEL _cmd, NSString *group) {
    gOrigContainerCalls++;
    return gHostMap[group];
}

static id harness_origInitWithSuiteName(NSUserDefaults *self __attribute__((ns_consumed)), SEL _cmd, NSString *suite) NS_RETURNS_RETAINED {
    gOrigSuiteCalls++;
    return gRealInitWithSuiteName(self, _cmd, suite);
}

static id harness_initWithSuiteNameContainer(NSUserDefaults *self __attribute__((ns_consumed)), SEL _cmd,
                                             NSString *suite, NSURL *container) NS_RETURNS_RETAINED {
    gRedirectedSuiteCalls++;
    gLastSuiteContainer = container;
    return gRealInitWithSuiteNameContainer(self, _cmd, suite, container);
}

static void resetCounters(void) {
    gStatCalls = 0;
    gCreateDirCalls = 0;
    gOrigContainerCalls = 0;
    gOrigSuiteCalls = 0;
    gRedirectedSuiteCalls = 0;
    gLastSuiteContainer = nil;
}

static BOOL isDir(NSURL *url) {
    struct stat st;
    return stat(url.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}

int main(void) {
    @autoreleasepool {
        NSURL *root = [NSURL fileURLWithPath:[NSTemporaryDirectory()
            stringByAppendingPathComponent:[@"retrine-appgroups-" stringByAppendingString:NSUUID.UUID.UUIDString]]
            isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        HARNESS_CHECK([fm createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:NULL]);

        NSURL *hostA = [root URLByAppendingPathComponent:@"hostA" isDirectory:YES];
        NSURL *hostB = [root URLByAppendingPathComponent:@"hostB" isDirectory:YES];
        NSURL *suffixedReal = [root URLByAppendingPathComponent:@"suffixedReal" isDirectory:YES];
        HARNESS_CHECK([fm createDirectoryAtURL:hostA withIntermediateDirectories:YES attributes:nil error:NULL]);
        HARNESS_CHECK([fm createDirectoryAtURL:hostB withIntermediateDirectories:YES attributes:nil error:NULL]);
        HARNESS_CHECK([fm createDirectoryAtURL:suffixedReal withIntermediateDirectories:YES attributes:nil error:NULL]);

        Method createDirMethod = class_getInstanceMethod(
            NSFileManager.class, @selector(createDirectoryAtURL:withIntermediateDirectories:attributes:error:));
        gOrigCreateDir = (void *)method_setImplementation(createDirMethod, (IMP)harness_createDirectoryAtURL);
        Method suiteMethod = class_getInstanceMethod(NSUserDefaults.class, @selector(initWithSuiteName:));
        gRealInitWithSuiteName = (void *)method_getImplementation(suiteMethod);
        Method containerSuiteMethod = class_getInstanceMethod(NSUserDefaults.class, @selector(_initWithSuiteName:container:));
        HARNESS_CHECK(containerSuiteMethod != NULL);
        gRealInitWithSuiteNameContainer = (void *)method_setImplementation(containerSuiteMethod, (IMP)harness_initWithSuiteNameContainer);

        sOrigContainerURL = harness_origContainerURL;
        sOrigInitWithSuiteName = harness_origInitWithSuiteName;
        sContainerCache = [NSMutableDictionary dictionary];
        sEntitled = @[@"group.host.a", @"group.host.b"];
        gHostMap = @{
            @"group.host.a": hostA,
            @"group.host.b": hostB,
            @"group.com.spotify.client.widget.TEAM123": suffixedReal,
        };

        // 1. Cold stand-in lookup prepares Library/Preferences once and caches the stand-in.
        NSString *widgetGroup = @"group.com.spotify.client.widget";
        NSURL *expectedWidget = [hostA URLByAppendingPathComponent:widgetGroup isDirectory:YES];
        resetCounters();
        NSURL *cold = nil;
        HARNESS_CHECK(RedirectedContainer(widgetGroup, &cold) == SGRedirectReady);
        HARNESS_CHECK([cold isEqual:expectedWidget]);
        HARNESS_CHECK(isDir([expectedWidget URLByAppendingPathComponent:@"Library/Preferences" isDirectory:YES]));
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);

        // 2. Warm stand-in hit does zero filesystem work and zero host container lookups.
        resetCounters();
        for (int i = 0; i < 3; i++) {
            NSURL *warm = nil;
            HARNESS_CHECK(RedirectedContainer(widgetGroup, &warm) == SGRedirectReady && [warm isEqual:expectedWidget]);
            HARNESS_CHECK([SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), widgetGroup) isEqual:expectedWidget]);
        }
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);

        // 3. Stand-in is not published in sContainerCache until EnsurePreferencesDirectory finishes.
        NSString *dataGroup = @"group.com.spotify.client.widget.data";
        __block BOOL checkedMidPrep = NO;
        gOnCreateDir = ^(NSURL *url) {
            os_unfair_lock_lock(&sContainerCacheLock);
            NSURL *inFlight = sContainerCache[dataGroup];
            os_unfair_lock_unlock(&sContainerCacheLock);
            HARNESS_CHECK(inFlight == nil);
            checkedMidPrep = YES;
        };
        resetCounters();
        NSURL *dataURL = nil;
        HARNESS_CHECK(RedirectedContainer(dataGroup, &dataURL) == SGRedirectReady);
        gOnCreateDir = nil;
        HARNESS_CHECK(checkedMidPrep);
        HARNESS_CHECK([dataURL isEqual:[hostA URLByAppendingPathComponent:dataGroup isDirectory:YES]]);
        HARNESS_CHECK([sContainerCache[dataGroup] isEqual:dataURL]);

        // 4a. Failed directory creation is NOT cached, is NOT exposed to callers, does NOT select a
        // private suite, keeps the deterministic host, and recovers later.
        NSString *lifecycleGroup = @"group.com.spotify.client.widget.lifecycle";
        NSURL *expectedLifecycle = [hostA URLByAppendingPathComponent:lifecycleGroup isDirectory:YES];
        gFailCreateDir = YES;
        resetCounters();
        NSURL *failedAttempt = nil;
        HARNESS_CHECK(RedirectedContainer(lifecycleGroup, &failedAttempt) == SGRedirectFailed);
        HARNESS_CHECK(failedAttempt == nil);
        HARNESS_CHECK(sContainerCache[lifecycleGroup] == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);

        resetCounters();
        HARNESS_CHECK(SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), lifecycleGroup) == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);

        resetCounters();
        NSUserDefaults *failedDefaults = SGInitWithSuiteName([NSUserDefaults alloc], @selector(initWithSuiteName:), lifecycleGroup);
        HARNESS_CHECK(failedDefaults == nil);
        HARNESS_CHECK(gOrigSuiteCalls == 0 && gRedirectedSuiteCalls == 0 && gLastSuiteContainer == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);
        gFailCreateDir = NO;

        resetCounters();
        NSURL *recovered = SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), lifecycleGroup);
        HARNESS_CHECK([recovered isEqual:expectedLifecycle]);
        HARNESS_CHECK([sContainerCache[lifecycleGroup] isEqual:expectedLifecycle]);
        HARNESS_CHECK(isDir([expectedLifecycle URLByAppendingPathComponent:@"Library/Preferences" isDirectory:YES]));
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);

        resetCounters();
        NSUserDefaults *recoveredDefaults = SGInitWithSuiteName([NSUserDefaults alloc], @selector(initWithSuiteName:), lifecycleGroup);
        HARNESS_CHECK(recoveredDefaults != nil);
        HARNESS_CHECK(gOrigSuiteCalls == 0 && gRedirectedSuiteCalls == 1 && [gLastSuiteContainer isEqual:expectedLifecycle]);
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);

        // 4b. Non-directory blocking Library/Preferences fails preparation without caching or publishing
        // an unusable container or private suite, and recovers on the same host once removed.
        NSString *blockedGroup = @"group.com.spotify.client.blocked";
        NSURL *blockedContainer = [hostA URLByAppendingPathComponent:blockedGroup isDirectory:YES];
        NSURL *blockedLib = [blockedContainer URLByAppendingPathComponent:@"Library" isDirectory:YES];
        NSURL *blockedPrefs = [blockedLib URLByAppendingPathComponent:@"Preferences" isDirectory:NO];
        HARNESS_CHECK([fm createDirectoryAtURL:blockedLib withIntermediateDirectories:YES attributes:nil error:NULL]);
        HARNESS_CHECK([@"blocker" writeToURL:blockedPrefs atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        resetCounters();
        NSURL *blockedURL = nil;
        HARNESS_CHECK(RedirectedContainer(blockedGroup, &blockedURL) == SGRedirectFailed && blockedURL == nil);
        HARNESS_CHECK(sContainerCache[blockedGroup] == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 0);

        resetCounters();
        HARNESS_CHECK(SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), blockedGroup) == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 0);

        resetCounters();
        NSUserDefaults *blockedDefaults = SGInitWithSuiteName([NSUserDefaults alloc], @selector(initWithSuiteName:), blockedGroup);
        HARNESS_CHECK(blockedDefaults == nil);
        HARNESS_CHECK(gOrigSuiteCalls == 0 && gRedirectedSuiteCalls == 0 && gLastSuiteContainer == nil);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 0);

        HARNESS_CHECK([fm removeItemAtURL:blockedPrefs error:NULL]);
        resetCounters();
        NSURL *unblockedURL = SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), blockedGroup);
        HARNESS_CHECK([unblockedURL isEqual:blockedContainer]);
        HARNESS_CHECK([sContainerCache[blockedGroup] isEqual:blockedContainer]);
        HARNESS_CHECK(isDir([blockedContainer URLByAppendingPathComponent:@"Library/Preferences" isDirectory:YES]));
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 1 && gCreateDirCalls == 1);

        resetCounters();
        NSUserDefaults *unblockedDefaults = SGInitWithSuiteName([NSUserDefaults alloc], @selector(initWithSuiteName:), blockedGroup);
        HARNESS_CHECK(unblockedDefaults != nil);
        HARNESS_CHECK(gOrigSuiteCalls == 0 && gRedirectedSuiteCalls == 1 && [gLastSuiteContainer isEqual:blockedContainer]);
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);

        // 5. Directly entitled real groups are untouched (SGRedirectNone -> original container & suite).
        resetCounters();
        NSURL *entitledURL = nil;
        HARNESS_CHECK(RedirectedContainer(@"group.host.a", &entitledURL) == SGRedirectNone && entitledURL == nil);
        HARNESS_CHECK(sContainerCache[@"group.host.a"] == nil);
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);
        HARNESS_CHECK([SGContainerURL(fm, @selector(containerURLForSecurityApplicationGroupIdentifier:), @"group.host.a") isEqual:hostA]);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 0 && gCreateDirCalls == 0);
        NSUserDefaults *entitledDefaults = SGInitWithSuiteName([NSUserDefaults alloc], @selector(initWithSuiteName:), @"group.host.a");
        HARNESS_CHECK(entitledDefaults != nil && gOrigSuiteCalls == 1 && gLastSuiteContainer == nil);

        // 6. Signer-suffixed real groups (AltStore/SideStore) resolve directly without creating a stand-in.
        sEntitled = @[@"group.com.spotify.client.widget.TEAM123", @"group.host.a"];
        [sContainerCache removeAllObjects];
        resetCounters();
        NSURL *suffixedURL = nil;
        HARNESS_CHECK(RedirectedContainer(widgetGroup, &suffixedURL) == SGRedirectReady && [suffixedURL isEqual:suffixedReal]);
        HARNESS_CHECK(gOrigContainerCalls == 1 && gStatCalls == 0 && gCreateDirCalls == 0);
        resetCounters();
        HARNESS_CHECK(RedirectedContainer(widgetGroup, &suffixedURL) == SGRedirectReady && [suffixedURL isEqual:suffixedReal]);
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);

        // 7. Cross-process contract: app and extensions with differently ordered entitlements pick the same container.
        NSString *sharedGroup = @"group.com.spotify.client.shared";
        gEntitlementValue = @[@"group.host.b", @"group.host.a"];
        sEntitled = EntitledGroups(CFSTR("com.apple.security.application-groups"));
        [sContainerCache removeAllObjects];
        resetCounters();
        NSURL *appContainer = nil;
        HARNESS_CHECK(RedirectedContainer(sharedGroup, &appContainer) == SGRedirectReady);
        HARNESS_CHECK([appContainer isEqual:[hostA URLByAppendingPathComponent:sharedGroup isDirectory:YES]]);
        HARNESS_CHECK(gStatCalls == 1 && gCreateDirCalls == 1);

        gEntitlementValue = @[@"group.host.a", @"group.host.b"];
        sEntitled = EntitledGroups(CFSTR("com.apple.security.application-groups"));
        [sContainerCache removeAllObjects];
        resetCounters();
        NSURL *extContainer = nil;
        HARNESS_CHECK(RedirectedContainer(sharedGroup, &extContainer) == SGRedirectReady);
        HARNESS_CHECK([extContainer isEqual:appContainer]);
        // Extension sees the already-prepared directory on cold miss without mkdir, then zero FS work on warm hit.
        HARNESS_CHECK(gStatCalls == 1 && gCreateDirCalls == 0);
        resetCounters();
        NSURL *warmExt = nil;
        HARNESS_CHECK(RedirectedContainer(sharedGroup, &warmExt) == SGRedirectReady && [warmExt isEqual:appContainer]);
        HARNESS_CHECK(gOrigContainerCalls == 0 && gStatCalls == 0 && gCreateDirCalls == 0);

        method_setImplementation(containerSuiteMethod, (IMP)gRealInitWithSuiteNameContainer);
        method_setImplementation(createDirMethod, (IMP)gOrigCreateDir);
        [fm removeItemAtURL:root error:NULL];
        puts("app groups: cold, warm, failure recovery, real groups and cross-process match passed");
    }
    return 0;
}
