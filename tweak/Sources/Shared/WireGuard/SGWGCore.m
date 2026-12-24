#import "SGWGCore.h"
#import "SGWGSettingsState.h"
#import "SGWGBridge.h"
#import "SGWGLoaderPolicy.h"
#import <crt_externs.h>
#import "SGWGABI.h"
#import "Shared/LyricsSources/LyricsHosts.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <netinet/in.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <sys/utsname.h>
#import <unistd.h>
#import <arpa/inet.h>
#import <mach-o/dyld.h>

NSString *const SGWGVersion = @"1.0";

#import "SGWGCredentials.h"
static NSString *const kDefaultsKey = SGWGDefaultsKey;
// Stable Keychain service for existing profiles, including deletion.
static NSString *const kKeychainService = SGWGKeychainService;
static NSString *const kKeychainAccount = @"profile";
static NSString *const kKeychainProfileBackupAccount = @"profile-backup";
static NSString *const kKeychainProxyAccount = @"proxy-password";

NSString *const SGWGKindWireGuard = @"wireguard";
NSString *const SGWGKindHTTP = @"http";
NSString *const SGWGKindHTTPS = @"https";
NSString *const SGWGKindSOCKS5 = @"socks5";

#pragma mark - State

static atomic_int gState = SGWGStateOff;
static atomic_bool gAmazonOnly;
static atomic_bool gActive;       // armed before checking any capability
static atomic_bool gReady, gGuardsReady, gNativeGuardsReady, gEngineReady;
static atomic_bool gHealthyPaused;
static atomic_bool gHandedOff;
// Start ownership and retry tickets belong to gQueue.
static BOOL gStarting, gRetryStart, gProfileChangedDuringStart, gLastStartResourceFailure, gResumedDuringStart;
static BOOL gAwaitingInitialPath;
static unsigned gStartRetries;
enum { MaxStartRetries = 5 };
static uint64_t gRetryTicket;
static os_unfair_lock gReadinessLock = OS_UNFAIR_LOCK_INIT;
static os_unfair_lock gProfileStoreLock = OS_UNFAIR_LOCK_INIT; // leaf lock: profile Keychain slot + backup only
static uint64_t gReadinessGeneration;
static BOOL gImageRefreshPending; // protected by gReadinessLock
static atomic_bool gRegisteringImages;
static uint64_t gOutage = 1, gPresentedOutage; // protected by gReadinessLock
static BOOL gEngineAvailable;    // unvalidated engine event, protected by gReadinessLock
static int gEngineEvent = SGWGEngineStopped; // protected by gReadinessLock
static BOOL gPauseRequested;     // protected by gReadinessLock
static BOOL gOfflineStartDeferred; // protected by gReadinessLock
static BOOL gSessionGuards;
static int gPort = -1;            // fixed before session hooks are installed
static int gListenerFD = -1;      // process-lifetime reservation once published
static BOOL gPortPublished;       // serialized with definitive refusal
static char gUser[33], gPass[33]; // per-launch random proxy credentials
static dispatch_queue_t gQueue;
static char kQueueKey;
static dispatch_source_t gRecovery;  // timer state belongs exclusively to gQueue
static dispatch_source_t gPauseDebounce; // timer state belongs exclusively to gQueue
static BOOL gPauseDebounceArmed;
static BOOL gPathKnown, gPathSatisfied, gOfflinePaused;
static NSString *gLastSatisfiedSignature;
enum { OfflinePauseDebounceSeconds = 2 };
static BOOL gAppActive;
static dispatch_time_t gRecoveryWake, gRepairDeadline;
static unsigned gRecoveryDelay;
enum { InitialRecoverySeconds = 5, MaxRecoverySeconds = 60 };
static atomic_bool gAdmissionPending;
static void CredentialsChanged(NSString *kind);

static atomic_uint gConfigsProxied, gSessionsProxied, gBackgroundConfigs, gSharedReplaced;
static atomic_uint gProxyFailures, gBlockedRequests, gHTTP3Cleared, gDataURLFetches;
static atomic_uint gRebinds;

// External proxy mode (HTTP / HTTPS / SOCKS5) for this launch.
static NSString *gKind = @"";
static NSDictionary<NSString *, NSString *> *gExternalRoute; // immutable, published under gReadinessLock
static BOOL gBlockedProxySession, gProxyRestartPresented; // protected by gReadinessLock
static atomic_bool gBlockAll;
static atomic_int gCredentialStatus;
static atomic_int gFailureReason = SGWGFailureNone;
static atomic_int gEngineLoadStatus = SGWGEngineLoadNotAttempted;

static SGWGFailureReason FailureReasonForAdmission(SGWGAdmissionStatus status) {
    switch (status) {
        case SGWGAdmissionOK: return SGWGFailureNone;
        case SGWGAdmissionMissingRecord: return SGWGFailureMissingBuildRecord;
        case SGWGAdmissionVersionMismatch: return SGWGFailureVersionMismatch;
        case SGWGAdmissionPendingImages: return SGWGFailureImagesPending;
        case SGWGAdmissionImageUUIDMismatch: return SGWGFailureImageUUIDMismatch;
    }
    return SGWGFailureVersionMismatch;
}

static SGWGFailureReason FailureReasonForEngineLoad(SGWGEngineLoadStatus status) {
    switch (status) {
        case SGWGEngineLoadNotAttempted:
        case SGWGEngineLoadOK: return SGWGFailureNone;
        case SGWGEngineLoadProcessOverride: return SGWGFailureLoaderProcessOverride;
        case SGWGEngineLoadHostOverride: return SGWGFailureLoaderHostOverride;
        case SGWGEngineLoadMissingLibrary: return SGWGFailureEngineMissing;
        case SGWGEngineLoadDlopenFailed: return SGWGFailureEngineLoadFailed;
        case SGWGEngineLoadIncompatibleABI: return SGWGFailureEngineIncompatible;
    }
    return SGWGFailureEngineLoadFailed;
}

static SGWGFailureReason FailureReasonForKeychain(OSStatus status, BOOL isProxyPassword) {
    if (status == errSecInteractionNotAllowed || status == errSecNotAvailable)
        return SGWGFailureKeychainLocked;
    if (status == errSecMissingEntitlement)
        return SGWGFailureKeychainMissingEntitlement;
    if (status == errSecItemNotFound)
        return isProxyPassword ? SGWGFailureProxyPasswordMissing : SGWGFailureProfileMissing;
    if (status == errSecDecode && isProxyPassword)
        return SGWGFailureProxyPasswordMissing;
    return SGWGFailureKeychainError;
}

static NSString *FailureReasonLabel(SGWGFailureReason reason) {
    switch (reason) {
        case SGWGFailureNone: return @"none";
        case SGWGFailureUnsupportedOS: return @"unsupported-os";
        case SGWGFailureMissingBuildRecord: return @"missing-build-record";
        case SGWGFailureVersionMismatch: return @"version-mismatch";
        case SGWGFailureImagesPending: return @"images-pending";
        case SGWGFailureImageUUIDMismatch: return @"image-uuid-mismatch";
        case SGWGFailureLoaderProcessOverride: return @"loader-process-override";
        case SGWGFailureLoaderHostOverride: return @"loader-host-override";
        case SGWGFailureEngineMissing: return @"engine-missing";
        case SGWGFailureEngineLoadFailed: return @"engine-load-failed";
        case SGWGFailureEngineIncompatible: return @"engine-incompatible";
        case SGWGFailureKeychainLocked: return @"keychain-locked";
        case SGWGFailureKeychainMissingEntitlement: return @"keychain-missing-entitlement";
        case SGWGFailureKeychainError: return @"keychain-error";
        case SGWGFailureProfileMissing: return @"profile-missing";
        case SGWGFailureProxyConfigInvalid: return @"proxy-config-invalid";
        case SGWGFailureProxyPasswordMissing: return @"proxy-password-missing";
        case SGWGFailureKindChangedRestartRequired: return @"kind-changed-restart-required";
        case SGWGFailureListenerReserveFailed: return @"listener-reserve-failed";
        case SGWGFailureGuardsIncomplete: return @"guards-incomplete";
        case SGWGFailureEngineStartNetwork: return @"engine-start-network";
        case SGWGFailureEngineStartRefused: return @"engine-start-refused";
        case SGWGFailureEngineRuntimeUnavailable: return @"engine-runtime-unavailable";
    }
    return @"unknown";
}

SGWGState SGWGCurrentState(void) { return (SGWGState)atomic_load(&gState); }
OSStatus SGWGFailedCredentialStatus(void) { return (OSStatus)atomic_load(&gCredentialStatus); }
BOOL SGWGActiveThisLaunch(void) { return gActive; }
BOOL SGWGAmazonOnlyThisLaunch(void) { return gAmazonOnly; }
BOOL SGWGReady(void) {
    return atomic_load_explicit(&gReady, memory_order_acquire) && atomic_load(&gEngineReady);
}
static BOOL SGWGHealthy(void) {
    return SGWGReady() || atomic_load_explicit(&gHealthyPaused, memory_order_acquire);
}
BOOL SGWGGuardsInstalled(void) { return atomic_load(&gGuardsReady); }

NSString *SGWGStateDescription(SGWGState state) {
    switch (state) {
        case SGWGStateOff: return @"off";
        case SGWGStateUnsupported: return @"unsupported (iOS 17+ required)";
        case SGWGStateWaitingProfile: return @"waiting for profile (Keychain locked)";
        case SGWGStateStarting: return @"starting";
        case SGWGStateRunning: return @"running";
        case SGWGStateFailed: return @"failed (traffic blocked)";
        case SGWGStateExternalProxy: return @"external proxy applied";
        case SGWGStateBlocked: return @"configuration unusable (traffic blocked)";
        case SGWGStatePaused: return @"paused (offline)";
    }
    return @"unknown";
}

#pragma mark - Settings

#ifdef SGWG_TESTING
static NSString *TestEnv(NSString *name) { return NSProcessInfo.processInfo.environment[name]; }
#endif

static NSDictionary *SettingsDict(void) {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kDefaultsKey];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}

static void SetSetting(NSString *key, id value) {
    NSMutableDictionary *d = [SettingsDict() mutableCopy];
    d[key] = value;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:d forKey:kDefaultsKey];
    [defaults synchronize];
}

BOOL SGWGSettingEnabled(void) {
#ifdef SGWG_TESTING
    if (TestEnv(@"SGWG_TEST_ENABLED")) return [TestEnv(@"SGWG_TEST_ENABLED") boolValue];
#endif
    return [SettingsDict()[@"enabled"] boolValue];
}
void SGWGSetSettingEnabled(BOOL enabled) { SetSetting(@"enabled", @(enabled)); }

SGWGLyricsRoute SGWGSettingLyricsRoute(void) {
    NSInteger value = [SettingsDict()[@"lyricsRoute"] integerValue];
    return value == SGWGLyricsBlockedDirect || value == SGWGLyricsAllDirect ? value : SGWGLyricsThroughTunnel;
}
void SGWGSetSettingLyricsRoute(SGWGLyricsRoute route) { SetSetting(@"lyricsRoute", @(route)); }

BOOL SGWGLyricsRequestIsDirect(NSURLRequest *request) {
    if (!gActive || !SGLyricsRequestIsMarked(request)) return NO;
    NSURL *url = request.URL;
    NSSet *hosts;
    switch (SGWGSettingLyricsRoute()) {
        case SGWGLyricsBlockedDirect: hosts = SGLyricsBlockedProviderHosts(); break;
        case SGWGLyricsAllDirect: hosts = SGLyricsProviderHosts(); break;
        default: return NO;
    }
    return url.host && [hosts containsObject:url.host.lowercaseString];
}


NSString *SGWGSettingKind(void) {
#ifdef SGWG_TESTING
    if (TestEnv(@"SGWG_TEST_KIND")) return TestEnv(@"SGWG_TEST_KIND");
#endif
    NSString *kind = SettingsDict()[@"kind"];
    return [@[SGWGKindWireGuard, SGWGKindHTTP, SGWGKindHTTPS, SGWGKindSOCKS5] containsObject:kind ?: @""] ? kind : SGWGKindWireGuard;
}

NSDictionary *SGWGSettingExternalProxy(void) {
#ifdef SGWG_TESTING
    if (TestEnv(@"SGWG_TEST_HOST"))
        return @{@"host": TestEnv(@"SGWG_TEST_HOST"), @"port": TestEnv(@"SGWG_TEST_PORT") ?: @"", @"username": TestEnv(@"SGWG_TEST_USER") ?: @""};
#endif
    NSDictionary *d = SettingsDict();
    NSString *(^str)(NSString *) = ^NSString *(NSString *key) { return [d[key] isKindOfClass:NSString.class] ? d[key] : @""; };
    return @{@"host": str(@"host"), @"port": str(@"port"), @"username": str(@"username")};
}

NSString *SGWGActiveKind(void) { return gActive ? gKind : @""; }


NSString *SGWGAppVersion(void) {
#ifdef SGWG_TESTING
    if (TestEnv(@"SGWG_TEST_APP_VERSION")) return TestEnv(@"SGWG_TEST_APP_VERSION");
#endif
    id v = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return [v isKindOfClass:NSString.class] ? v : @"?";
}

#pragma mark - iOS 17 proxy API (resolved at runtime; the repo builds with the iOS 16.5 SDK)

typedef void *(*CreateSocksFn)(void *endpoint);
typedef void *(*CreateHTTPConnectFn)(void *endpoint, void *tlsOptions);
static CreateHTTPConnectFn pCreateHTTPConnect;
typedef void (*SetUserPassFn)(void *config, const char *user, const char *pass);
typedef void (*SetFailoverFn)(void *config, bool allowed);
typedef bool (*GetFailoverFn)(void *config);
static CreateSocksFn pCreateSocks;
static SetUserPassFn pSetUserPass;
static SetFailoverFn pSetFailover;
static GetFailoverFn pGetFailover;
static SEL sSetProxyConfigurations, sProxyConfigurations;

BOOL SGWGIsSupportedOS(void) {
    static BOOL supported;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#if TARGET_OS_OSX
        NSOperatingSystemVersion minimum = {14, 0, 0};
#else
        NSOperatingSystemVersion minimum = {17, 0, 0};
#endif
        // NSProcessInfo instead of @available: no compiler-rt dependency.
        if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:minimum]) {
            dlopen("/System/Library/Frameworks/Network.framework/Network", RTLD_LAZY);
            pCreateSocks = (CreateSocksFn)dlsym(RTLD_DEFAULT, "nw_proxy_config_create_socksv5");
            pCreateHTTPConnect = (CreateHTTPConnectFn)dlsym(RTLD_DEFAULT, "nw_proxy_config_create_http_connect");
            pSetUserPass = (SetUserPassFn)dlsym(RTLD_DEFAULT, "nw_proxy_config_set_username_and_password");
            pSetFailover = (SetFailoverFn)dlsym(RTLD_DEFAULT, "nw_proxy_config_set_failover_allowed");
            pGetFailover = (GetFailoverFn)dlsym(RTLD_DEFAULT, "nw_proxy_config_get_failover_allowed");
            sSetProxyConfigurations = NSSelectorFromString(@"setProxyConfigurations:");
            sProxyConfigurations = NSSelectorFromString(@"proxyConfigurations");
            supported = pCreateSocks && pCreateHTTPConnect && pSetUserPass && pSetFailover && pGetFailover &&
                [NSURLSessionConfiguration instancesRespondToSelector:sSetProxyConfigurations] &&
                [NSURLSessionConfiguration instancesRespondToSelector:sProxyConfigurations];
        }
    });
    return supported;
}

#pragma mark - Fail-closed protocol

// Used only if a configuration cannot be given the tunnel proxy. Non-exempt
// web requests fail instead of being sent directly.
@interface SGWGBlockedURLProtocol : NSURLProtocol
@end
@implementation SGWGBlockedURLProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *scheme = request.URL.scheme.lowercaseString;
    return !SGWGLyricsRequestIsDirect(request) && [@[@"http", @"https", @"ws", @"wss"] containsObject:scheme ?: @""];
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    atomic_fetch_add(&gBlockedRequests, 1);
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
}
- (void)stopLoading {}
@end

// CFNetwork can exempt local IP literals from a session proxy. Refuse literal
// addresses and local hostnames instead of silently allowing those exemptions.
@interface SGWGLocalAddressProtocol : SGWGBlockedURLProtocol
@end
@implementation SGWGLocalAddressProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *host = request.URL.host.lowercaseString;
    if (!host || ![super canInitWithRequest:request]) return NO;
    NSString *address = [host stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]"]];
    struct in_addr v4; struct in6_addr v6;
    return [host isEqualToString:@"localhost"] || [host hasSuffix:@".localhost"] || [host hasSuffix:@".local"] ||
        inet_pton(AF_INET, address.UTF8String, &v4) == 1 || inet_pton(AF_INET6, address.UTF8String, &v6) == 1;
}
@end

// Only construction of this protocol's private one-hop session skips the
// configuration hooks. No app configuration/request property can opt out.
static char kLyricsDirectConfiguration;
static NSURLSessionConfiguration *CopyRoutingConfiguration(NSURLSessionConfiguration *configuration) {
    NSURLSessionConfiguration *copy = [configuration copy];
    if (objc_getAssociatedObject(configuration, &kLyricsDirectConfiguration))
        objc_setAssociatedObject(copy, &kLyricsDirectConfiguration, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return copy;
}

static NSURLSession *LyricsDirectSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        objc_setAssociatedObject(config, &kLyricsDirectConfiguration, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        config.connectionProxyDictionary = @{};
        config.HTTPCookieStorage = nil;
        config.URLCredentialStorage = nil;
        config.URLCache = nil;
        config.HTTPShouldSetCookies = NO;
        if (sSetProxyConfigurations)
            ((void (*)(id, SEL, id))objc_msgSend)(config, sSetProxyConfigurations, @[]);
        config.protocolClasses = @[];
        session = [NSURLSession sessionWithConfiguration:config delegate:nil delegateQueue:nil];
    });
    return session;
}

@interface SGWGLyricsDirectProtocol : NSURLProtocol <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) dispatch_source_t deadline;
@property (nonatomic) BOOL stopped;
@end
@implementation SGWGLyricsDirectProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return SGWGLyricsRequestIsDirect(request); }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    @synchronized (self) {
        if (self.stopped) return;
        // A preference change between selection and start may revoke permission.
        if (!SGWGLyricsRequestIsDirect(self.request)) {
            [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
            return;
        }
        self.task = [LyricsDirectSession() dataTaskWithRequest:self.request];
        self.task.delegate = self;
        // The request carries its inactivity timeout. Preserve its former
        // resource deadline too, even if a slow origin keeps sending bytes.
        self.deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        dispatch_source_set_timer(self.deadline, dispatch_time(DISPATCH_TIME_NOW, self.request.timeoutInterval * NSEC_PER_SEC),
                                  DISPATCH_TIME_FOREVER, 0);
        dispatch_source_set_event_handler(self.deadline, ^{
            @synchronized (self) {
                if (self.stopped) return;
                [self stopLoading];
                [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
            }
        });
        dispatch_resume(self.deadline);
        [self.task resume];
    }
}
- (void)stopLoading {
    @synchronized (self) {
        self.stopped = YES;
        [self.task cancel];
        if (self.deadline) dispatch_source_cancel(self.deadline);
        self.deadline = nil;
        self.task = nil;
    }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
 didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    @synchronized (self) {
        if (!self.stopped) [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        completion(self.stopped ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
    }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    @synchronized (self) {
        if (!self.stopped) [self.client URLProtocol:self didLoadData:data];
    }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completion {
    @synchronized (self) {
        // Never follow a redirect in the direct session: the original session
        // and its delegate must decide, then guards classify the new URL again.
        completion(nil);
        NSMutableURLRequest *redirect = [request mutableCopy];
        SGLyricsMarkRequest(redirect);
        if (!self.stopped) [self.client URLProtocol:self wasRedirectedToRequest:redirect redirectResponse:response];
        [self stopLoading];
    }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    @synchronized (self) {
        if (!self.stopped) {
            if (error) [self.client URLProtocol:self didFailWithError:error];
            else [self.client URLProtocolDidFinishLoading:self];
        }
        [self stopLoading];
    }
}
@end

static void BlockConfiguration(NSURLSessionConfiguration *config) {
    atomic_fetch_add(&gProxyFailures, 1);
    NSArray *classes = config.protocolClasses ?: @[];
    if (![classes containsObject:SGWGBlockedURLProtocol.class])
        config.protocolClasses = [@[SGWGBlockedURLProtocol.class] arrayByAddingObjectsFromArray:classes];
}

static NSDictionary<NSString *, NSString *> *ExternalRoute(void) {
    os_unfair_lock_lock(&gReadinessLock);
    NSDictionary *route = gBlockAll || gAdmissionPending ? nil : gExternalRoute;
    os_unfair_lock_unlock(&gReadinessLock);
    return route;
}

BOOL SGWGExternalRoutePending(NSString *kind) {
    if (!gActive || ![kind isEqual:gKind] || [kind isEqual:SGWGKindWireGuard]) return NO;
    os_unfair_lock_lock(&gReadinessLock);
    BOOL pending = !gBlockAll && !gExternalRoute;
    os_unfair_lock_unlock(&gReadinessLock);
    return pending;
}

// One nw_proxy_config for the mode of this launch. NULL means "block".
static id CreateProxyConfig(BOOL *deferred) {
    if (!SGWGIsSupportedOS()) return nil;
    // WebSocket tasks do not use NSURLProtocol. Give an invalid configuration
    // a real, fail-closed proxy too, so those tasks cannot use a direct route.
    BOOL tunnel = [gKind isEqualToString:SGWGKindWireGuard];
    if (tunnel && !gBlockAll) {
        char port[8];
        snprintf(port, sizeof(port), "%d", gPort);
        nw_endpoint_t endpoint = nw_endpoint_create_host("127.0.0.1", port);
        id proxy = endpoint ? (__bridge_transfer id)pCreateSocks((__bridge void *)endpoint) : nil;
        if (!proxy) return nil;
        pSetUserPass((__bridge void *)proxy, gUser, gPass);
        os_unfair_lock_lock(&gReadinessLock);
        BOOL publish = !gBlockAll;
        if (publish) gPortPublished = YES;
        os_unfair_lock_unlock(&gReadinessLock);
        if (publish) return proxy;
    }
    NSDictionary<NSString *, NSString *> *route = tunnel ? nil : ExternalRoute();
    if (!route) {
        if (deferred) *deferred = !tunnel && !gBlockAll;
        nw_endpoint_t endpoint = nw_endpoint_create_host("127.0.0.1", "1");
        return endpoint ? (__bridge_transfer id)pCreateSocks((__bridge void *)endpoint) : nil;
    }
    nw_endpoint_t endpoint = nw_endpoint_create_host(route[@"host"].UTF8String, route[@"port"].UTF8String);
    if (!endpoint) return nil;
    id proxy = nil;
    if ([gKind isEqualToString:SGWGKindSOCKS5]) {
        proxy = (__bridge_transfer id)pCreateSocks((__bridge void *)endpoint);
    } else {
        // HTTPS: TLS to the proxy itself, validated against the system trust store.
        nw_protocol_options_t tls = [gKind isEqualToString:SGWGKindHTTPS] ? nw_tls_create_options() : nil;
        proxy = (__bridge_transfer id)pCreateHTTPConnect((__bridge void *)endpoint, (__bridge void *)tls);
    }
    if (proxy && route[@"username"].length)
        pSetUserPass((__bridge void *)proxy, route[@"username"].UTF8String, route[@"password"].UTF8String);
    return proxy;
}

id SGWGCreateNativeProxyConfig(void) {
    id proxy = SGWGReady() ? CreateProxyConfig(NULL) : nil;
    if (proxy) pSetFailover((__bridge void *)proxy, false);
    return proxy;
}

@interface SGWGUnavailableProtocol : SGWGBlockedURLProtocol
@end
@implementation SGWGUnavailableProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return !SGWGReady() && [super canInitWithRequest:request];
}
@end

id SGWGCreateAmazonProxyConfig(void) {
    return gAmazonOnly ? SGWGCreateNativeProxyConfig() : nil;
}

// A factory may delegate to another hooked initializer after the route recovers.
// The guard on the session's final copy identifies which route it retained.
@interface SGWGDeferredProxyProtocol : SGWGUnavailableProtocol
@end
@implementation SGWGDeferredProxyProtocol
@end

static BOOL ApplyProxy(NSURLSessionConfiguration *config) {
    if (objc_getAssociatedObject(config, &kLyricsDirectConfiguration) || !gActive || ![config isKindOfClass:NSURLSessionConfiguration.class]) return NO;
    NSArray *classes = config.protocolClasses ?: @[];
    if ([classes containsObject:SGWGDeferredProxyProtocol.class]) {
        NSMutableArray *updated = [classes mutableCopy];
        [updated removeObject:SGWGDeferredProxyProtocol.class];
        classes = updated;
    }
    if (![classes containsObject:SGWGLyricsDirectProtocol.class])
        classes = [@[SGWGLyricsDirectProtocol.class] arrayByAddingObjectsFromArray:classes];
    if (![classes containsObject:SGWGUnavailableProtocol.class])
        classes = [@[SGWGUnavailableProtocol.class] arrayByAddingObjectsFromArray:classes];
    config.protocolClasses = classes;
    if (![classes containsObject:SGWGLocalAddressProtocol.class])
        config.protocolClasses = [@[SGWGLocalAddressProtocol.class] arrayByAddingObjectsFromArray:classes];
    @try {
        BOOL deferred = NO;
        id proxy = CreateProxyConfig(&deferred);
        if (!proxy) {
            BlockConfiguration(config);
            return NO;
        }
        pSetFailover((__bridge void *)proxy, false);
        config.connectionProxyDictionary = nil;
        ((void (*)(id, SEL, id))objc_msgSend)(config, sSetProxyConfigurations, @[proxy]);
        if (deferred) {
            NSMutableArray *updated = [config.protocolClasses mutableCopy];
            updated[[updated indexOfObject:SGWGUnavailableProtocol.class]] = SGWGDeferredProxyProtocol.class;
            config.protocolClasses = updated;
        }
        atomic_fetch_add(&gConfigsProxied, 1);
        return deferred;
    } @catch (NSException *exception) {
        BlockConfiguration(config);
        return NO;
    }
}

static void UpdateRecoveryTimer(void);

static void RecordDeferredSession(NSURLSession *session) {
    if (![session.configuration.protocolClasses containsObject:SGWGDeferredProxyProtocol.class]) return;
    os_unfair_lock_lock(&gReadinessLock);
    BOOL notify = !gBlockedProxySession && SGWGReady();
    gBlockedProxySession = YES;
    os_unfair_lock_unlock(&gReadinessLock);
    if (notify) {
        SGWGNotifyRecovery();
        dispatch_async(gQueue, ^{ UpdateRecoveryTimer(); });
    }
}

#pragma mark - Hooks

static IMP ReplaceMethod(Class cls, SEL sel, IMP replacement, const char *result, NSArray<NSString *> *arguments) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!SGWGMethodMatches(method, result, arguments)) return NULL;
    IMP original = method_getImplementation(method);
    // class_addMethod first so an inherited implementation is not modified for
    // unrelated superclasses.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method)))
        original = method_setImplementation(class_getInstanceMethod(cls, sel), replacement);
    return original;
}

static id (*origDefault)(id, SEL);
static id (*origEphemeral)(id, SEL);
static id (*origBackground)(id, SEL, id);
static id (*origSession)(id, SEL, id);
static id (*origSessionDelegate)(id, SEL, id, id, id);
static id (*origShared)(id, SEL);
static void (*origSetHTTP3)(id, SEL, BOOL);
static BOOL (*origGetHTTP3)(id, SEL);
static id (*origDataURL)(id, SEL, id);
static id (*origDataURLOptions)(id, SEL, id, NSUInteger, NSError **);

static id HookDefault(id self, SEL _cmd) {
    NSURLSessionConfiguration *c = origDefault(self, _cmd);
    ApplyProxy(c);
    return c;
}
static id HookEphemeral(id self, SEL _cmd) {
    NSURLSessionConfiguration *c = origEphemeral(self, _cmd);
    ApplyProxy(c);
    return c;
}
static id HookBackground(id self, SEL _cmd, id identifier) {
    NSURLSessionConfiguration *c = origBackground(self, _cmd, identifier);
    atomic_fetch_add(&gBackgroundConfigs, 1);
    ApplyProxy(c);
    return c;
}
// The session constructors re-apply the proxy to a copy, so later changes to a
// configuration object by the app cannot remove it.
static id HookSession(id self, SEL _cmd, NSURLSessionConfiguration *config) {
    NSURLSessionConfiguration *copy = CopyRoutingConfiguration(config);
    BOOL deferred = ApplyProxy(copy);
    atomic_fetch_add(&gSessionsProxied, 1);
    NSURLSession *session = origSession(self, _cmd, copy);
    if (deferred) RecordDeferredSession(session);
    return session;
}
static id HookSessionDelegate(id self, SEL _cmd, NSURLSessionConfiguration *config, id delegate, id queue) {
    NSURLSessionConfiguration *copy = CopyRoutingConfiguration(config);
    BOOL deferred = ApplyProxy(copy);
    atomic_fetch_add(&gSessionsProxied, 1);
    NSURLSession *session = origSessionDelegate(self, _cmd, copy, delegate, queue);
    if (deferred) RecordDeferredSession(session);
    return session;
}
static id HookShared(id self, SEL _cmd) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
        atomic_fetch_add(&gSharedReplaced, 1);
    });
    return session;
}
// The local SOCKS5 proxy carries TCP only; never ask URLSession to assume QUIC.
static void HookSetHTTP3(id self, SEL _cmd, BOOL value) {
    if (value) atomic_fetch_add(&gHTTP3Cleared, 1);
    origSetHTTP3(self, _cmd, NO);
}
static BOOL HookGetHTTP3(id self, SEL _cmd) { return NO; }

static BOOL IsWebURL(id url) {
    if (![url isKindOfClass:NSURL.class]) return NO;
    NSString *scheme = [url scheme].lowercaseString;
    return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

// -[NSData dataWithContentsOfURL:] loads web URLs on a private Foundation path.
// Some callers use it for manifests and cover art, so route it through
// a tunnelled session instead.
static NSData *TunnelFetch(NSURL *url, NSError **outError) {
    // Synchronous Foundation I/O must never turn a UI caller into a tunnel
    // startup wait. Background callers have one eight-second terminal deadline.
    if (!SGWGReady() || NSThread.isMainThread) {
        if (outError) *outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
        return nil;
    }
    static const NSTimeInterval timeoutSeconds = 8;
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
        c.timeoutIntervalForRequest = timeoutSeconds;
        c.timeoutIntervalForResource = timeoutSeconds;
        NSOperationQueue *queue = [NSOperationQueue new];
        queue.maxConcurrentOperationCount = 4;
        session = [NSURLSession sessionWithConfiguration:c delegate:nil delegateQueue:queue];
    });
    atomic_fetch_add(&gDataURLFetches, 1);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSData *result;
    __block NSError *failure;
    __block BOOL terminal = NO;
    NSObject *lock = [NSObject new];
    NSURLSessionDataTask *task = [session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        @synchronized (lock) {
            if (terminal) return;
            terminal = YES;
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
            if (!error && status >= 200 && status < 300) result = data ?: [NSData data];
            else failure = error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil];
        }
        dispatch_semaphore_signal(done);
    }];
    [task resume];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeoutSeconds * NSEC_PER_SEC)))) {
        @synchronized (lock) {
            if (!terminal) {
                terminal = YES;
                failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
            }
        }
        [task cancel];
    }
    @synchronized (lock) {
        if (!result && outError) *outError = failure;
        return result;
    }
}

static id MutableIfNeeded(id cls, NSData *data) {
    if (!data) return nil;
    return [cls isSubclassOfClass:NSMutableData.class] ? [data mutableCopy] : data;
}
static id HookDataURL(id self, SEL _cmd, id url) {
    if (!IsWebURL(url)) return origDataURL(self, _cmd, url);
    return MutableIfNeeded(self, TunnelFetch(url, NULL));
}
static id HookDataURLOptions(id self, SEL _cmd, id url, NSUInteger options, NSError **error) {
    if (!IsWebURL(url)) return origDataURLOptions(self, _cmd, url, options, error);
    return MutableIfNeeded(self, TunnelFetch(url, error));
}

static BOOL InstallInitializers(void) {
    BOOL valid = YES;
    SEL sessionInit = NSSelectorFromString(@"initWithConfiguration:delegate:delegateQueue:delegateDispatchQueue:");
    for (NSString *name in @[@"NSURLSession", @"__NSURLSessionLocal"]) {
        Class cls = NSClassFromString(name);
        Method method = class_getInstanceMethod(cls, sessionInit);
        if (!SGWGMethodMatches(method, "@", @[@"@", @"@", @"@", @"@"])) { valid = NO; continue; }
        void *(*original)(void *, SEL, id, id, id, id) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^void *(void *receiver, NSURLSessionConfiguration *configuration,
                                                             id delegate, id queue, id dispatchQueue) {
            NSURLSessionConfiguration *copy = CopyRoutingConfiguration(configuration);
            BOOL deferred = ApplyProxy(copy);
            void *session = original(receiver, sessionInit, copy, delegate, queue, dispatchQueue);
            if (deferred) RecordDeferredSession((__bridge NSURLSession *)session);
            return session;
        });
        if (!ReplaceMethod(cls, sessionInit, replacement, "@", @[@"@", @"@", @"@", @"@"])) valid = NO;
    }
    const uint8_t byte = 0;
    NSArray *instances = @[[NSData alloc], [NSMutableData alloc], [NSData data],
        [NSData dataWithBytes:&byte length:1], [NSMutableData data]];
    NSMutableSet *classes = [NSMutableSet setWithObjects:NSData.class, NSMutableData.class, nil];
    for (id instance in instances) [classes addObject:object_getClass(instance)];
    for (Class cls in classes) {
        for (NSNumber *options in @[@NO, @YES]) {
            SEL selector = options.boolValue ? @selector(initWithContentsOfURL:options:error:) : @selector(initWithContentsOfURL:);
            NSArray *arguments = options.boolValue ? @[@"@", @(@encode(NSUInteger)), @"^@"] : @[@"@"];
            Method method = class_getInstanceMethod(cls, selector);
            if (!SGWGMethodMatches(method, "@", arguments)) { valid = NO; continue; }
            IMP original = method_getImplementation(method), replacement;
            if (options.boolValue) {
                replacement = imp_implementationWithBlock(^void *(void *receiver, NSURL *url, NSUInteger flags, NSError **error) {
                    if (!IsWebURL(url)) return ((void *(*)(void *, SEL, id, NSUInteger, NSError **))original)(receiver, selector, url, flags, error);
                    id consumed = CFBridgingRelease(receiver);
                    NSData *data = TunnelFetch(url, error);
                    id result = [consumed isKindOfClass:NSMutableData.class] ? [data mutableCopy] : data;
                    return (void *)CFBridgingRetain(result);
                });
            } else {
                replacement = imp_implementationWithBlock(^void *(void *receiver, NSURL *url) {
                    if (!IsWebURL(url)) return ((void *(*)(void *, SEL, id))original)(receiver, selector, url);
                    id consumed = CFBridgingRelease(receiver);
                    NSData *data = TunnelFetch(url, NULL);
                    id result = [consumed isKindOfClass:NSMutableData.class] ? [data mutableCopy] : data;
                    return (void *)CFBridgingRetain(result);
                });
            }
            if (!ReplaceMethod(cls, selector, replacement, "@", arguments)) valid = NO;
        }
    }
    return valid;
}

static BOOL InstallSessionHooks(void) {
    Class configMeta = object_getClass(NSURLSessionConfiguration.class);
    Class sessionMeta = object_getClass(NSURLSession.class);
    origDefault = (void *)ReplaceMethod(configMeta, @selector(defaultSessionConfiguration), (IMP)HookDefault, "@", @[]);
    origEphemeral = (void *)ReplaceMethod(configMeta, @selector(ephemeralSessionConfiguration), (IMP)HookEphemeral, "@", @[]);
    origBackground = (void *)ReplaceMethod(configMeta, @selector(backgroundSessionConfigurationWithIdentifier:), (IMP)HookBackground, "@", @[@"@"]);
    origSession = (void *)ReplaceMethod(sessionMeta, @selector(sessionWithConfiguration:), (IMP)HookSession, "@", @[@"@"]);
    origSessionDelegate = (void *)ReplaceMethod(sessionMeta, @selector(sessionWithConfiguration:delegate:delegateQueue:), (IMP)HookSessionDelegate, "@", @[@"@", @"@", @"@"]);
    origShared = (void *)ReplaceMethod(sessionMeta, @selector(sharedSession), (IMP)HookShared, "@", @[]);

    SEL setHTTP3 = NSSelectorFromString(@"setAssumesHTTP3Capable:");
    SEL getHTTP3 = NSSelectorFromString(@"assumesHTTP3Capable");
    Method m = class_getInstanceMethod(NSMutableURLRequest.class, setHTTP3);
    BOOL http3Valid = !m || SGWGMethodMatches(m, "v", @[@(@encode(BOOL))]);
    if (m && http3Valid)
        origSetHTTP3 = (void *)ReplaceMethod(NSMutableURLRequest.class, setHTTP3, (IMP)HookSetHTTP3, "v", @[@(@encode(BOOL))]);
    m = class_getInstanceMethod(NSURLRequest.class, getHTTP3);
    http3Valid &= !m || SGWGMethodMatches(m, @encode(BOOL), @[]);
    if (m && http3Valid)
        origGetHTTP3 = (void *)ReplaceMethod(NSURLRequest.class, getHTTP3, (IMP)HookGetHTTP3, @encode(BOOL), @[]);

    Class dataMeta = object_getClass(NSData.class);
    origDataURL = (void *)ReplaceMethod(dataMeta, @selector(dataWithContentsOfURL:), (IMP)HookDataURL, "@", @[@"@"]);
    origDataURLOptions = (void *)ReplaceMethod(dataMeta, @selector(dataWithContentsOfURL:options:error:), (IMP)HookDataURLOptions, "@", @[@"@", @(@encode(NSUInteger)), @"^@"]);
    BOOL initializers = InstallInitializers();
    return origDefault && origEphemeral && origBackground && origSession && origSessionDelegate && origShared &&
        origDataURL && origDataURLOptions && http3Valid && initializers;
}

NSDictionary *SGWGProxyCounters(void) {
    return @{
        @"configs": @(atomic_load(&gConfigsProxied)),
        @"sessions": @(atomic_load(&gSessionsProxied)),
        @"backgroundConfigs": @(atomic_load(&gBackgroundConfigs)),
        @"sharedReplaced": @(atomic_load(&gSharedReplaced)),
        @"proxyFailures": @(atomic_load(&gProxyFailures)),
        @"blockedRequests": @(atomic_load(&gBlockedRequests)),
        @"http3Cleared": @(atomic_load(&gHTTP3Cleared)),
        @"dataURLFetches": @(atomic_load(&gDataURLFetches)),
        @"rebinds": @(atomic_load(&gRebinds)),
    };
}

#pragma mark - Keychain

static NSMutableDictionary *KeychainQueryFor(NSString *account) {
    return [@{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
              (__bridge id)kSecAttrService: kKeychainService,
              (__bridge id)kSecAttrAccount: account,
              (__bridge id)kSecAttrSynchronizable: @NO} mutableCopy];
}
static NSMutableDictionary *KeychainQuery(void) { return KeychainQueryFor(kKeychainAccount); }

static OSStatus KeychainWrite(NSString *account, NSData *data) {
    if (!data.length) return errSecParam;
    NSMutableDictionary *query = KeychainQueryFor(account);
    NSDictionary *attributes = @{(__bridge id)kSecValueData: data,
                                 (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attributes);
    if (status == errSecItemNotFound) {
        [query addEntriesFromDictionary:attributes];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    return status;
}

static NSArray *ProxyIdentity(NSString *kind, NSString *host, NSString *port, NSString *user) {
    return @[kind ?: @"", host.lowercaseString ?: @"", @(port.integerValue).stringValue, user ?: @""];
}

static BOOL ValidProxyCredential(NSString *value) {
    return [value isKindOfClass:NSString.class] && [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 255 &&
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

static NSString *ReadProxyPasswordForKind(NSString *kind, NSDictionary *settings, OSStatus *outStatus) {
#ifdef SGWG_TESTING
    if (TestEnv(@"SGWG_TEST_HOST")) {
        if (outStatus) *outStatus = errSecSuccess;
        return TestEnv(@"SGWG_TEST_PASS") ?: @"";
    }
#endif
    NSMutableDictionary *query = KeychainQueryFor(kKeychainProxyAccount);
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) {
        if (result) CFRelease(result);
        if (outStatus) *outStatus = status != errSecSuccess ? status : errSecDecode;
        return nil;
    }
    id rawData = CFBridgingRelease(result);
    if (![rawData isKindOfClass:NSData.class]) {
        if (outStatus) *outStatus = errSecDecode;
        return nil;
    }
    id value = [NSJSONSerialization JSONObjectWithData:(NSData *)rawData options:0 error:nil];
    NSArray *identity = ProxyIdentity(kind, settings[@"host"], settings[@"port"], settings[@"username"]);
    if (![value isKindOfClass:NSDictionary.class] || ![value[@"identity"] isEqual:identity] ||
        !ValidProxyCredential(value[@"password"]) || ![value[@"password"] length]) {
        if (outStatus) *outStatus = errSecDecode;
        return nil;
    }
    if (outStatus) *outStatus = errSecSuccess;
    return value[@"password"];
}

static NSString *ReadProxyPassword(OSStatus *outStatus) {
    return ReadProxyPasswordForKind(SGWGSettingKind(), SGWGSettingExternalProxy(), outStatus);
}

BOOL SGWGCheckProxyPassword(OSStatus *outStatus) { return ReadProxyPassword(outStatus).length > 0; }
BOOL SGWGHasStoredProxyPassword(void) { return SGWGCheckProxyPassword(NULL); }

static NSString *ReadProfile(OSStatus *outStatus);

static BOOL ValidateExternal(NSString *kind, NSString *host, NSString *port, NSString *username, NSString **reason) {
    NSString *failure = nil;
    NSCharacterSet *hostChars = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:"];
    if (![@[SGWGKindHTTP, SGWGKindHTTPS, SGWGKindSOCKS5] containsObject:kind ?: @""])
        failure = @"unknown proxy kind";
    else if (![host isKindOfClass:NSString.class] || !host.length || host.length > 253 ||
             [host rangeOfCharacterFromSet:hostChars.invertedSet].location != NSNotFound)
        failure = @"server must be a host name or IP address only (no scheme, path or spaces)";
    else if (![port isKindOfClass:NSString.class] || !port.length || port.length > 5 ||
             [port rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
             port.integerValue < 1 || port.integerValue > 65535)
        failure = @"port must be a number from 1 to 65535";
    else if (!ValidProxyCredential(username ?: @""))
        failure = @"invalid user name";
    if (reason) *reason = failure;
    return failure == nil;
}

BOOL SGWGSaveConnection(NSString *kind, NSString *host, NSString *port, NSString *username, NSString *password, NSString **reason) {
    if ([kind isEqualToString:SGWGKindWireGuard]) {
        OSStatus profileStatus = errSecSuccess;
        NSString *profile = ReadProfile(&profileStatus);
        if (!profile.length) {
            if (reason) *reason = profileStatus == errSecItemNotFound
                ? @"import a WireGuard .conf first"
                : [NSString stringWithFormat:@"Keychain error %d", (int)profileStatus];
            return NO;
        }
        if (SGWGSettingEnabled()) {
            if (!SGWGIsSupportedOS()) {
                if (reason) *reason = @"Requires iOS 17 or later";
                return NO;
            }
            SGWGAdmissionStatus admission = SGWGInspectAdmission();
            if (admission != SGWGAdmissionOK) {
                if (reason) *reason = FailureReasonLabel(FailureReasonForAdmission(admission));
                return NO;
            }
        }
        SGWGEngineLoadStatus loadStatus = SGWGPreflightEngineLoad();
        if (loadStatus != SGWGEngineLoadOK) {
            if (reason) *reason = (loadStatus == SGWGEngineLoadProcessOverride || loadStatus == SGWGEngineLoadHostOverride)
                ? @"WireGuard engine blocked: loader path override"
                : (loadStatus == SGWGEngineLoadIncompatibleABI ? @"WireGuard engine incompatible" : @"WireGuard engine unavailable");
            return NO;
        }
        if (!SGWGInspectProfile(profile, reason)) return NO;
        if (![SGWGSettingKind() isEqualToString:kind]) {
            OSStatus status = SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProxyAccount));
            if (status != errSecSuccess && status != errSecItemNotFound) {
                if (reason) *reason = @"could not clear previous proxy credentials";
                return NO;
            }
        }
        SetSetting(@"kind", kind);
        return YES;
    }
    host = [host stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    port = [port stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    username = username ?: @"";
    if (!ValidateExternal(kind, host, port, username, reason)) return NO;
    if (password && !ValidProxyCredential(password)) {
        if (reason) *reason = @"password must fit in 255 UTF-8 bytes and contain no control characters";
        return NO;
    }
    NSDictionary *previous = SGWGSettingExternalProxy();
    NSArray *identity = ProxyIdentity(kind, host, port, username);
    BOOL identityChanged = ![identity isEqual:ProxyIdentity(SGWGSettingKind(), previous[@"host"], previous[@"port"], previous[@"username"])];
    if (username.length) {
        if (password && !password.length) {
            if (reason) *reason = @"enter a password for this proxy user name";
            return NO;
        }
        if (!password) {
            if (identityChanged) {
                if (reason) *reason = @"enter a password for this proxy user name";
                return NO;
            }
            OSStatus passStatus = errSecSuccess;
            if (!SGWGCheckProxyPassword(&passStatus)) {
                if (reason) *reason = (passStatus == errSecItemNotFound || passStatus == errSecDecode)
                    ? @"enter a password for this proxy user name"
                    : [NSString stringWithFormat:@"Keychain error %d", (int)passStatus];
                return NO;
            }
        }
    }
    if (username.length && password.length) {
        NSData *encoded = [NSJSONSerialization dataWithJSONObject:@{@"identity": identity, @"password": password} options:0 error:nil];
        OSStatus status = KeychainWrite(kKeychainProxyAccount, encoded);
        if (status != errSecSuccess) {
            if (reason) *reason = [NSString stringWithFormat:@"Keychain error %d", (int)status];
            return NO;
        }
    } else if (!username.length || identityChanged) {
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProxyAccount));
        if (status != errSecSuccess && status != errSecItemNotFound) {
            if (reason) *reason = @"could not clear previous proxy credentials";
            return NO;
        }
    }
    NSMutableDictionary *d = [SettingsDict() mutableCopy];
    [d addEntriesFromDictionary:@{@"kind": kind, @"host": host, @"port": port, @"username": username}];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:d forKey:kDefaultsKey];
    [defaults synchronize];
    CredentialsChanged(kind);
    return YES;
}

static NSString *ReadKeychainUTF8(NSString *account, OSStatus *outStatus) {
    NSMutableDictionary *query = KeychainQueryFor(account);
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) {
        if (result) CFRelease(result);
        if (outStatus) *outStatus = status != errSecSuccess ? status : errSecDecode;
        return nil;
    }
    id rawData = CFBridgingRelease(result);
    if (![rawData isKindOfClass:NSData.class]) {
        if (outStatus) *outStatus = errSecDecode;
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:(NSData *)rawData encoding:NSUTF8StringEncoding];
    if (!text.length) {
        if (outStatus) *outStatus = errSecDecode;
        return nil;
    }
    if (outStatus) *outStatus = errSecSuccess;
    return text;
}

static NSString *ReadProfileLocked(OSStatus *outStatus) {
#ifdef SGWG_TESTING
    NSString *path = TestEnv(@"SGWG_TEST_PROFILE");
    if (path) {
        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        if (outStatus) *outStatus = text.length ? errSecSuccess : errSecItemNotFound;
        return text;
    }
#endif
    // A surviving backup means a prior replacement never completed verification or rollback.
    // Recover the previous known-good profile before reading the live slot.
    OSStatus backupStatus = errSecSuccess;
    NSString *backup = ReadKeychainUTF8(kKeychainProfileBackupAccount, &backupStatus);
    if (backupStatus == errSecSuccess && backup.length) {
        NSData *backupData = [backup dataUsingEncoding:NSUTF8StringEncoding];
        if (KeychainWrite(kKeychainAccount, backupData) == errSecSuccess)
            SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
        if (outStatus) *outStatus = errSecSuccess;
        return backup;
    }
    if (backupStatus != errSecItemNotFound && backupStatus != errSecDecode) {
        if (outStatus) *outStatus = backupStatus;
        return nil;
    }
    return ReadKeychainUTF8(kKeychainAccount, outStatus);
}

static NSString *ReadProfile(OSStatus *outStatus) {
    os_unfair_lock_lock(&gProfileStoreLock);
    NSString *profile = ReadProfileLocked(outStatus);
    os_unfair_lock_unlock(&gProfileStoreLock);
    return profile;
}

BOOL SGWGCheckProfile(OSStatus *outStatus) { return ReadProfile(outStatus).length > 0; }
BOOL SGWGHasProfile(void) { return SGWGCheckProfile(NULL); }

static BOOL ValidEngineAPI(const struct SGWGAPI *api) {
    return api && api->version == SGWGEngineABIVersion && api->size >= sizeof(*api)
        && api->inspect && api->start && api->setCallback && api->status && api->rebind
        && api->lookup && api->stop && api->redact && api->freeString && api->setPaused;
}

static BOOL gEnginePathOverridesAtLaunch;
static NSString *gEngineLoadError = @"WireGuard engine unavailable";

static SGWGEngineLoadStatus ProbeEngineLoadEnvironment(NSString **outPath) {
    if (outPath) *outPath = nil;
#ifdef SGWG_TEST_STATIC_ENGINE
    return SGWGEngineLoadOK;
#else
    // dyld can override even an absolute install path. Reject before
    // dlopen, not after a substitute's initializers would have run.
    if (gEnginePathOverridesAtLaunch || SGWGProcessOverrides()) return SGWGEngineLoadProcessOverride;
    if (SGWGHostOverrides(_NSGetMachExecuteHeader())) return SGWGEngineLoadHostOverride;
    NSString *frameworks = NSBundle.mainBundle.privateFrameworksPath;
    NSString *path = [frameworks stringByAppendingPathComponent:@"libsgwg.dylib"];
    struct stat st;
    if (!path.isAbsolutePath || lstat(frameworks.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)
        || lstat(path.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode))
        return SGWGEngineLoadMissingLibrary;
    if (outPath) *outPath = path;
    return SGWGEngineLoadOK;
#endif
}

SGWGEngineLoadStatus SGWGPreflightEngineLoad(void) {
    SGWGEngineLoadStatus status = (SGWGEngineLoadStatus)atomic_load(&gEngineLoadStatus);
    if (status != SGWGEngineLoadNotAttempted) return status;
    return ProbeEngineLoadEnvironment(NULL);
}

static const struct SGWGAPI *EngineAPI(void) {
    static const struct SGWGAPI *api;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#ifdef SGWG_TEST_STATIC_ENGINE
        const struct SGWGAPI *candidate = &SGWGEngineV3;
#else
        NSString *path = nil;
        SGWGEngineLoadStatus probe = ProbeEngineLoadEnvironment(&path);
        if (probe == SGWGEngineLoadProcessOverride || probe == SGWGEngineLoadHostOverride) {
            atomic_store(&gEngineLoadStatus, probe);
            gEngineLoadError = @"WireGuard engine blocked: loader path override";
            return;
        }
        if (probe != SGWGEngineLoadOK) {
            atomic_store(&gEngineLoadStatus, probe);
            gEngineLoadError = @"WireGuard engine unavailable";
            return;
        }
        // The Go runtime is process-lifetime and cannot safely be unloaded.
        void *lib = dlopen(path.fileSystemRepresentation, RTLD_LOCAL | RTLD_NOW | RTLD_FIRST);
        if (!lib) {
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadDlopenFailed);
            gEngineLoadError = @"WireGuard engine unavailable";
            return;
        }
        const struct SGWGAPI *candidate = dlsym(lib, "SGWGEngineV3");
#endif
        if (ValidEngineAPI(candidate)) {
            api = candidate;
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadOK);
        } else {
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadIncompatibleABI);
            gEngineLoadError = @"WireGuard engine incompatible";
        }
    });
    return api;
}

static NSDictionary *JSONFromGo(char *raw) {
    if (!raw) return nil;
    NSData *data = [NSData dataWithBytes:raw length:strlen(raw)];
    EngineAPI()->freeString(raw);
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}

NSDictionary *SGWGInspectProfile(NSString *text, NSString **reason) {
    const struct SGWGAPI *api = EngineAPI();
    if (!api) {
        if (reason) *reason = gEngineLoadError;
        return nil;
    }
    NSDictionary *summary = JSONFromGo(api->inspect((char *)text.UTF8String));
    if (![summary[@"ok"] boolValue]) {
        if (reason) *reason = [summary[@"error"] isKindOfClass:NSString.class] ? summary[@"error"] : @"invalid profile";
        return nil;
    }
    return summary;
}

NSDictionary *SGWGStoredProfileSummary(void) {
    NSString *text = ReadProfile(NULL);
    return text ? SGWGInspectProfile(text, NULL) : nil;
}

BOOL SGWGImportProfile(NSString *text, NSString **reason) {
    if (!SGWGInspectProfile(text, reason)) return NO;
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    NSString *failureReason = nil;
    BOOL ok = NO;
    os_unfair_lock_lock(&gProfileStoreLock);
    do {
        OSStatus previousStatus = errSecSuccess;
        NSString *previousText = ReadProfileLocked(&previousStatus);
        if (previousStatus != errSecSuccess && previousStatus != errSecItemNotFound && previousStatus != errSecDecode) {
            failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)previousStatus];
            break;
        }
        NSData *previousData = (previousStatus == errSecSuccess && previousText.length)
            ? [previousText dataUsingEncoding:NSUTF8StringEncoding] : nil;
        // Back up the previous profile in Keychain before touching the live slot so even a
        // failed live verification + failed rollback remains recoverable once Keychain unlocks.
        if (previousData.length) {
            OSStatus backupWriteStatus = KeychainWrite(kKeychainProfileBackupAccount, previousData);
            if (backupWriteStatus != errSecSuccess) {
                failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)backupWriteStatus];
                break;
            }
            OSStatus backupVerifyStatus = errSecSuccess;
            NSString *backedUp = ReadKeychainUTF8(kKeychainProfileBackupAccount, &backupVerifyStatus);
            if (!backedUp.length || ![backedUp isEqualToString:previousText]) {
                SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
                failureReason = [NSString stringWithFormat:@"Keychain error %d",
                    (int)(backupVerifyStatus != errSecSuccess ? backupVerifyStatus : errSecDecode)];
                break;
            }
        }
        OSStatus status = KeychainWrite(kKeychainAccount, utf8);
        if (status != errSecSuccess) {
            if (previousData.length)
                SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
            failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)status];
            break;
        }
        OSStatus verifyStatus = errSecSuccess;
        NSString *stored = ReadKeychainUTF8(kKeychainAccount, &verifyStatus);
        if (!stored.length || ![stored isEqualToString:text]) {
            OSStatus rollbackStatus = errSecSuccess;
            if (previousData.length) {
                rollbackStatus = KeychainWrite(kKeychainAccount, previousData);
                if (rollbackStatus == errSecSuccess)
                    SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
            } else if (previousStatus == errSecItemNotFound) {
                rollbackStatus = SecItemDelete((__bridge CFDictionaryRef)KeychainQuery());
                if (rollbackStatus == errSecItemNotFound) rollbackStatus = errSecSuccess;
            }
            if (rollbackStatus != errSecSuccess) {
                // Keep profile-backup intact so ReadProfile restores previousData once Keychain recovers.
                failureReason = [NSString stringWithFormat:@"Keychain rollback error %d", (int)rollbackStatus];
                break;
            }
            failureReason = [NSString stringWithFormat:@"Keychain error %d",
                (int)(verifyStatus != errSecSuccess ? verifyStatus : errSecDecode)];
            break;
        }
        if (previousData.length) {
            OSStatus clearStatus = SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
            if (clearStatus != errSecSuccess && clearStatus != errSecItemNotFound) {
                failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)clearStatus];
                break;
            }
        }
        ok = YES;
    } while (0);
    os_unfair_lock_unlock(&gProfileStoreLock);
    if (!ok) {
        if (reason) *reason = failureReason;
        return NO;
    }
    CredentialsChanged(SGWGKindWireGuard);
    return YES;
}

BOOL SGWGDeleteProfile(NSString **reason) {
    NSString *failureReason = nil;
    BOOL ok = NO;
    os_unfair_lock_lock(&gProfileStoreLock);
    do {
        OSStatus backupStatus = SecItemDelete((__bridge CFDictionaryRef)KeychainQueryFor(kKeychainProfileBackupAccount));
        if (backupStatus != errSecSuccess && backupStatus != errSecItemNotFound) {
            failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)backupStatus];
            break;
        }
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)KeychainQuery());
        if (status != errSecSuccess && status != errSecItemNotFound) {
            failureReason = [NSString stringWithFormat:@"Keychain error %d", (int)status];
            break;
        }
        ok = YES;
    } while (0);
    os_unfair_lock_unlock(&gProfileStoreLock);
    if (!ok) {
        if (reason) *reason = failureReason;
        return NO;
    }
    if ([SGWGSettingKind() isEqualToString:SGWGKindWireGuard]) SGWGSetSettingEnabled(NO);
    return YES;
}

#pragma mark - Engine

NSDictionary *SGWGEngineStatus(void) {
    if ((!gActive && !gAmazonOnly) || ![gKind isEqualToString:SGWGKindWireGuard]) return @{@"running": @NO};
    const struct SGWGAPI *api = EngineAPI();
    return api ? JSONFromGo(api->status()) : @{@"running": @NO, @"error": gEngineLoadError};
}

static void RefuseListener(void);
static void CancelPauseDebounce(void);

static BOOL RestartPendingLocked(void) {
    return gBlockedProxySession && !gProxyRestartPresented && SGWGReady();
}

static uint64_t PendingRecoveryNotice(BOOL *restartRequired) {
    if (gAmazonOnly) { if (restartRequired) *restartRequired = NO; return 0; }
    os_unfair_lock_lock(&gReadinessLock);
    BOOL restart = RestartPendingLocked();
    if (restartRequired) *restartRequired = restart;
    uint64_t outage = restart || (!SGWGHealthy() && gPresentedOutage != gOutage) ? gOutage : 0;
    os_unfair_lock_unlock(&gReadinessLock);
    return outage;
}

static void EngineChanged(int state) {
    if (state == SGWGEngineDestinationFailed) return;
    BOOL available = state == SGWGEngineAvailable;
    BOOL paused = state == SGWGEnginePaused;
    BOOL failure = !available && !paused;
    os_unfair_lock_lock(&gReadinessLock);
    gReadinessGeneration++;
    gEngineEvent = state;
    gEngineAvailable = available;
    atomic_store(&gEngineReady, false);
    atomic_store_explicit(&gReady, false, memory_order_release);
    if (failure) {
        atomic_store_explicit(&gHealthyPaused, false, memory_order_release);
    }
    if (gHandedOff && !gBlockAll) {
        if (gPauseRequested && !failure) {
            atomic_store(&gState, SGWGStatePaused);
            SGWGFailureReason prev = (SGWGFailureReason)atomic_load(&gFailureReason);
            if (prev == SGWGFailureEngineRuntimeUnavailable || prev == SGWGFailureEngineStartNetwork)
                atomic_store(&gFailureReason, SGWGFailureNone);
        } else if (available) {
            atomic_store(&gState, SGWGStateRunning);
            SGWGFailureReason prev = (SGWGFailureReason)atomic_load(&gFailureReason);
            if (prev == SGWGFailureEngineRuntimeUnavailable || prev == SGWGFailureEngineStartNetwork)
                atomic_store(&gFailureReason, SGWGFailureNone);
        } else if (failure) {
            atomic_store(&gState, SGWGStateFailed);
            atomic_store(&gFailureReason, SGWGFailureEngineRuntimeUnavailable);
        }
    }
    if (state == SGWGEngineStopped) {
        gHandedOff = false;
        gPauseRequested = NO;
        gOfflineStartDeferred = NO;
    }
    os_unfair_lock_unlock(&gReadinessLock);
    if (failure && !gBlockAll && PendingRecoveryNotice(NULL)) SGWGNotifyRecovery();
    dispatch_async(gQueue, ^{
        if (state == SGWGEngineStopped && !gBlockAll && gListenerFD >= 0) RefuseListener();
        SGWGRefreshReadiness();
    });
}

// Never leave a reusable port in a configuration retained by Foundation.
// If even listen/accept is defunct, the bound descriptor still stays owned.
static void SinkListener(int fd) {
    static dispatch_source_t sink;
    if (sink || listen(fd, SOMAXCONN) || fcntl(fd, F_SETFL, O_NONBLOCK) < 0) return;
    dispatch_queue_t queue = dispatch_queue_create("retrine.wireguard.refuse", DISPATCH_QUEUE_SERIAL);
    sink = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, queue);
    dispatch_source_set_event_handler(sink, ^{
        int client = accept(fd, NULL, NULL);
        if (client >= 0) close(client);
        else if (errno == EMFILE || errno == ENFILE || errno == ENOBUFS || errno == ENOMEM) {
            dispatch_suspend(sink);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), queue, ^{ dispatch_resume(sink); });
        } else if (errno != EAGAIN && errno != EINTR && errno != ECONNABORTED) {
            dispatch_source_cancel(sink);
        }
    });
    dispatch_resume(sink);
}

static void RefuseListener(void) {
    os_unfair_lock_lock(&gReadinessLock);
    gBlockAll = YES;
    gReadinessGeneration++;
    gPauseRequested = NO;
    gOfflineStartDeferred = NO;
    atomic_store(&gEngineReady, false);
    atomic_store_explicit(&gHealthyPaused, false, memory_order_release);
    atomic_store_explicit(&gReady, false, memory_order_release);
    atomic_store(&gState, SGWGStateBlocked);
    BOOL stop = atomic_exchange(&gHandedOff, false);
    BOOL published = gPortPublished;
    os_unfair_lock_unlock(&gReadinessLock);
    if (dispatch_get_specific(&kQueueKey)) {
        CancelPauseDebounce();
        gOfflinePaused = NO;
        UpdateRecoveryTimer();
    } else if (gQueue) {
        dispatch_async(gQueue, ^{ UpdateRecoveryTimer(); });
    }
    if (stop) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ EngineAPI()->stop(); });
    if (published) SinkListener(gListenerFD);
    else if (gListenerFD >= 0) {
        close(gListenerFD);
        gListenerFD = -1;
    }
}

static int ProxyAdmitted(void) { return SGWGReady(); }
static void StartEngine(void);
static void StartExternalProxy(BOOL prepared);
static void ObservePath(void);

static BOOL PrepareStart(void) {
    if (gBlockAll) return NO;
    SGWGAdmissionStatus admission = SGWGInspectAdmission();
    if (admission != SGWGAdmissionOK) {
        atomic_store(&gFailureReason, FailureReasonForAdmission(admission));
        if (admission != SGWGAdmissionPendingImages) RefuseListener();
        atomic_store(&gState, SGWGStateBlocked);
        return NO;
    }
    SGWGFailureReason prev = (SGWGFailureReason)atomic_load(&gFailureReason);
    if (prev == SGWGFailureImagesPending || prev == SGWGFailureMissingBuildRecord ||
        prev == SGWGFailureVersionMismatch || prev == SGWGFailureImageUUIDMismatch)
        atomic_store(&gFailureReason, SGWGFailureNone);
    if (gAmazonOnly) {
        // A separate listener is used only after the normal host admission check.
        static dispatch_once_t amazonOnce;
        dispatch_once(&amazonOnce, ^{ ObservePath(); });
        return SGWGIsSupportedOS();
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGWGInstallTransportPatches();
        if ([gKind isEqualToString:SGWGKindWireGuard]) ObservePath();
    });
    return YES;
}

static void RetryBootstrap(void);

static void FinishStart(enum SGWGStartResult result) {
    BOOL profileChanged = gProfileChangedDuringStart;
    BOOL resumedDuringStart = gResumedDuringStart;
    gProfileChangedDuringStart = NO;
    gResumedDuringStart = NO;
    gStarting = NO;
    if (gBlockAll) {
        if (result == SGWGStarted) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ EngineAPI()->stop(); });
        return;
    }
    if (result == SGWGStarted) {
        gLastStartResourceFailure = NO;
        // A successful handoff follows the normal running-route import policy:
        // the importer offers a restart; never hot-swap an admitted listener.
        os_unfair_lock_lock(&gReadinessLock);
        gReadinessGeneration++;
        gHandedOff = true;
        gOfflineStartDeferred = NO;
        BOOL paused = gOfflinePaused || gPauseRequested;
        if (paused) {
            gPauseRequested = YES;
            BOOL healthy = gEngineEvent != SGWGEngineUnavailable && gEngineEvent != SGWGEngineStopped;
            atomic_store(&gState, healthy ? SGWGStatePaused : SGWGStateFailed);
            atomic_store(&gFailureReason, healthy ? SGWGFailureNone : SGWGFailureEngineRuntimeUnavailable);
        } else {
            atomic_store(&gState, gEngineAvailable ? SGWGStateRunning : SGWGStateFailed);
            if (gEngineAvailable) atomic_store(&gFailureReason, SGWGFailureNone);
            else atomic_store(&gFailureReason, SGWGFailureEngineRuntimeUnavailable);
        }
        os_unfair_lock_unlock(&gReadinessLock);
        if (paused) {
            const struct SGWGAPI *api = EngineAPI();
            if (api) api->setPaused(1);
        } else if (resumedDuringStart) {
            const struct SGWGAPI *api = EngineAPI();
            if (api) {
                api->rebind();
                atomic_fetch_add(&gRebinds, 1);
            }
        }
        SGWGRefreshReadiness();
    } else if (profileChanged || (resumedDuringStart && result == SGWGStartNetworkUnavailable)) {
        gLastStartResourceFailure = NO;
        RetryBootstrap();
    } else if (result == SGWGStartNetworkUnavailable && gOfflinePaused) {
        gLastStartResourceFailure = NO;
        gRetryStart = YES;
        ++gRetryTicket;
        os_unfair_lock_lock(&gReadinessLock);
        gReadinessGeneration++;
        gPauseRequested = YES;
        gOfflineStartDeferred = YES;
        atomic_store(&gEngineReady, false);
        atomic_store_explicit(&gReady, false, memory_order_release);
        atomic_store(&gState, SGWGStatePaused);
        atomic_store(&gFailureReason, SGWGFailureNone);
        os_unfair_lock_unlock(&gReadinessLock);
        SGWGRefreshReadiness();
    } else if (result == SGWGStartNetworkUnavailable || result == SGWGStartResourceUnavailable) {
        gLastStartResourceFailure = (result == SGWGStartResourceUnavailable);
        os_unfair_lock_lock(&gReadinessLock);
        gReadinessGeneration++;
        gOfflineStartDeferred = NO;
        atomic_store(&gEngineReady, false);
        atomic_store_explicit(&gReady, false, memory_order_release);
        atomic_store_explicit(&gHealthyPaused, false, memory_order_release);
        atomic_store(&gFailureReason, SGWGFailureEngineStartNetwork);
        atomic_store(&gState, SGWGStateFailed);
        os_unfair_lock_unlock(&gReadinessLock);
        SGWGRefreshReadiness();
        gRetryStart = YES;
        if (gStartRetries++ < MaxStartRetries) {
            int seconds = 1 << (gStartRetries - 1);
            uint64_t ticket = ++gRetryTicket;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * (int64_t)NSEC_PER_SEC), gQueue, ^{
                if (ticket == gRetryTicket && gRetryStart && !gOfflinePaused) StartEngine();
            });
        }
    } else {
        gLastStartResourceFailure = NO;
        SGWGEngineLoadStatus loadStatus = (SGWGEngineLoadStatus)atomic_load(&gEngineLoadStatus);
        SGWGFailureReason loadReason = FailureReasonForEngineLoad(loadStatus);
        atomic_store(&gFailureReason, loadReason != SGWGFailureNone ? loadReason : SGWGFailureEngineStartRefused);
        RefuseListener();
        if (PendingRecoveryNotice(NULL)) SGWGNotifyRecovery();
    }
}

// On gQueue. A failed attempt consumes only a dup, never the reservation
// that existing session configurations refer to.
static void StartEngine(void) {
    if (gStarting || gHandedOff || gListenerFD < 0 || !PrepareStart()) return;
    gRetryStart = NO;
    OSStatus status = errSecSuccess;
    NSString *profile = ReadProfile(&status);
    if (!profile.length) {
        atomic_store(&gCredentialStatus, status);
        atomic_store(&gFailureReason, FailureReasonForKeychain(status, NO));
        BOOL retryable = status == errSecInteractionNotAllowed || status == errSecNotAvailable;
        if (!retryable) RefuseListener();
        atomic_store(&gState, retryable ? SGWGStateWaitingProfile : SGWGStateBlocked);
        return;
    }
    if (gOfflinePaused && gLastStartResourceFailure) {
        gRetryStart = YES;
        return;
    }
    atomic_store(&gCredentialStatus, errSecSuccess);
    atomic_store(&gFailureReason, SGWGFailureNone);
    if (!gPathKnown) {
        gAwaitingInitialPath = YES;
        atomic_store(&gState, SGWGStateStarting);
        return;
    }
    if (gOfflinePaused) {
        gRetryStart = YES;
        os_unfair_lock_lock(&gReadinessLock);
        gReadinessGeneration++;
        gPauseRequested = YES;
        gOfflineStartDeferred = YES;
        atomic_store(&gEngineReady, false);
        atomic_store_explicit(&gReady, false, memory_order_release);
        atomic_store(&gState, SGWGStatePaused);
        os_unfair_lock_unlock(&gReadinessLock);
        SGWGRefreshReadiness();
        return;
    }
    int fd = dup(gListenerFD);
    if (fd < 0) {
        FinishStart(errno == EMFILE || errno == ENFILE ? SGWGStartResourceUnavailable : SGWGStartRefused);
        return;
    }
    gStarting = YES;
    atomic_store(&gState, SGWGStateStarting);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        const struct SGWGAPI *api = EngineAPI();
        enum SGWGStartResult result = SGWGStartRefused;
        if (api) {
            api->setCallback((uintptr_t)EngineChanged, (uintptr_t)ProxyAdmitted);
            result = api->start((char *)profile.UTF8String, gUser, gPass, fd);
        } else close(fd);
        dispatch_async(gQueue, ^{ FinishStart(result); });
    });
}

static void RetryBootstrap(void) {
    gStartRetries = 0;
    ++gRetryTicket;
    StartEngine();
}

void SGWGRequestRebind(NSString *reason) {
    if (!gActive && !gAmazonOnly) return;
    dispatch_async(gQueue, ^{
        if (gBlockAll || ![gKind isEqualToString:SGWGKindWireGuard]) return;
        if (gOfflinePaused || (gPathKnown && !gPathSatisfied)) return;
        if (gStarting) {
            // A trigger can race the final, still-offline DNS result.
            gStartRetries = 0;
        } else if (gRetryStart) {
            RetryBootstrap();
        } else if (gHandedOff && SGWGAdmissionReady()) {
            const struct SGWGAPI *api = EngineAPI();
            if (api) {
                api->rebind();
                atomic_fetch_add(&gRebinds, 1);
            }
        }
    });
}

void SGWGLookupInTunnel(NSString *host, void (^completion)(NSDictionary *)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const struct SGWGAPI *api = gActive && [gKind isEqualToString:SGWGKindWireGuard] ? EngineAPI() : NULL;
        NSDictionary *result = api ? JSONFromGo(api->lookup((char *)host.UTF8String)) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(result ?: @{@"ok": @NO, @"error": @"tunnel not active"}); });
    });
}

NSURLSession *SGWGTunnelSession(id<NSURLSessionDelegate> delegate) {
    if (!gActive) return nil;
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    c.timeoutIntervalForRequest = 15;
    c.timeoutIntervalForResource = 25;
    c.URLCache = nil;
    c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    ApplyProxy(c); // explicit, independent of the class-method hooks
    return [NSURLSession sessionWithConfiguration:c delegate:delegate delegateQueue:nil];
}

static BOOL ReserveListener(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    struct sockaddr_in addr = {0};
    addr.sin_len = sizeof(addr);
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t len = sizeof(addr);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) ||
        getsockname(fd, (struct sockaddr *)&addr, &len)) {
        close(fd);
        return NO;
    }
    gListenerFD = fd;
    gPort = ntohs(addr.sin_port);
    return YES;
}

static void RandomHex(char out[33]) {
    uint8_t bytes[16];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(bytes), bytes) != errSecSuccess) arc4random_buf(bytes, sizeof(bytes));
    for (int i = 0; i < 16; i++) snprintf(out + i * 2, 3, "%02x", bytes[i]);
}

static void CancelPauseDebounce(void) {
    if (gPauseDebounce && gPauseDebounceArmed) {
        dispatch_source_set_timer(gPauseDebounce, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
        gPauseDebounceArmed = NO;
    }
}

static void CommitOfflinePause(void) {
    CancelPauseDebounce();
    if (gBlockAll || ![gKind isEqualToString:SGWGKindWireGuard]) return;
    if (gOfflinePaused) return;
    gOfflinePaused = YES;
    ++gRetryTicket;
    os_unfair_lock_lock(&gReadinessLock);
    gReadinessGeneration++;
    gPauseRequested = YES;
    BOOL handedOff = gHandedOff;
    BOOL wasReady = atomic_load_explicit(&gReady, memory_order_relaxed);
    if (!handedOff && (gStarting || gRetryStart) && !gLastStartResourceFailure) {
        gOfflineStartDeferred = YES;
    }
    if (wasReady && handedOff) {
        atomic_store_explicit(&gHealthyPaused, true, memory_order_release);
    }
    atomic_store(&gEngineReady, false);
    atomic_store_explicit(&gReady, false, memory_order_release);
    if ((handedOff && gEngineEvent != SGWGEngineUnavailable && gEngineEvent != SGWGEngineStopped) ||
        gOfflineStartDeferred) {
        atomic_store(&gState, SGWGStatePaused);
        SGWGFailureReason prev = (SGWGFailureReason)atomic_load(&gFailureReason);
        if (prev == SGWGFailureEngineRuntimeUnavailable || prev == SGWGFailureEngineStartNetwork)
            atomic_store(&gFailureReason, SGWGFailureNone);
    }
    os_unfair_lock_unlock(&gReadinessLock);
    if (handedOff) {
        const struct SGWGAPI *api = EngineAPI();
        if (api) api->setPaused(1);
    }
    SGWGRefreshReadiness();
}

static void ArmPauseDebounce(void) {
    if (!gPauseDebounce) {
        gPauseDebounce = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
        dispatch_source_set_event_handler(gPauseDebounce, ^{
            if (!gPauseDebounceArmed) return;
            gPauseDebounceArmed = NO;
            dispatch_source_set_timer(gPauseDebounce, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
            if (gPathKnown && !gPathSatisfied) CommitOfflinePause();
        });
        dispatch_resume(gPauseDebounce);
    }
    if (gPauseDebounceArmed) return;
    gPauseDebounceArmed = YES;
    dispatch_source_set_timer(gPauseDebounce,
        dispatch_time(DISPATCH_TIME_NOW, OfflinePauseDebounceSeconds * (int64_t)NSEC_PER_SEC),
        DISPATCH_TIME_FOREVER, NSEC_PER_SEC / 4);
}

static void ResumeFromOffline(void) {
    CancelPauseDebounce();
    if (!gOfflinePaused) return;
    gOfflinePaused = NO;
    if (gBlockAll || ![gKind isEqualToString:SGWGKindWireGuard]) return;
    os_unfair_lock_lock(&gReadinessLock);
    gReadinessGeneration++;
    gPauseRequested = NO;
    BOOL deferred = gOfflineStartDeferred;
    gOfflineStartDeferred = NO;
    BOOL handedOff = gHandedOff;
    if (handedOff) {
        gEngineAvailable = NO;
        if (gEngineEvent == SGWGEngineAvailable) gEngineEvent = SGWGEnginePaused;
    }
    atomic_store(&gEngineReady, false);
    atomic_store_explicit(&gReady, false, memory_order_release);
    atomic_store_explicit(&gHealthyPaused, false, memory_order_release);
    if (handedOff && gEngineEvent != SGWGEngineUnavailable && gEngineEvent != SGWGEngineStopped) {
        atomic_store(&gState, SGWGStateStarting);
    }
    os_unfair_lock_unlock(&gReadinessLock);
    if (gStarting) {
        gStartRetries = 0;
        gResumedDuringStart = YES;
    } else if (deferred || gRetryStart) {
        RetryBootstrap();
    } else if (handedOff) {
        const struct SGWGAPI *api = EngineAPI();
        if (api) {
            api->setPaused(0);
            atomic_fetch_add(&gRebinds, 1);
        }
    }
    SGWGRefreshReadiness();
}

static void PathUpdated(NSString *signature, BOOL satisfied) {
    BOOL wasKnown = gPathKnown;
    BOOL wasSatisfied = gPathSatisfied;
    BOOL resumeInitialWait = gAwaitingInitialPath;
    gAwaitingInitialPath = NO;
    gPathKnown = YES;
    gPathSatisfied = satisfied;
    if (!satisfied) {
        if (!wasKnown) {
            CommitOfflinePause();
        } else if (wasSatisfied) {
            ArmPauseDebounce();
        }
        if (resumeInitialWait) StartEngine();
        return;
    }
    BOOL wasDebouncing = gPauseDebounceArmed;
    CancelPauseDebounce();
    BOOL wasPaused = gOfflinePaused;
    BOOL changed = gLastSatisfiedSignature && ![signature isEqualToString:gLastSatisfiedSignature];
    gLastSatisfiedSignature = [signature copy];
    if (wasPaused) {
        ResumeFromOffline();
        return;
    }
    if (resumeInitialWait) {
        StartEngine();
        return;
    }
    BOOL exhausted = gRetryStart && gStartRetries > MaxStartRetries;
    if (wasDebouncing || changed || exhausted) SGWGRequestRebind(@"path");
}

static void RetryPendingStart(BOOL credentialsChanged) {
    SGWGState state = SGWGCurrentState();
    if (state == SGWGStateFailed && gRetryStart) {
        if (credentialsChanged) RetryBootstrap();
        else if (gStartRetries > MaxStartRetries && !gOfflinePaused && gPathSatisfied)
            StartEngine();
        return;
    }
    if (state != SGWGStateWaitingProfile &&
        !(state == SGWGStateBlocked && !gBlockAll && !gEngineReady &&
          (credentialsChanged || !gCredentialStatus) && SGWGIsSupportedOS())) return;
    if ([gKind isEqualToString:SGWGKindWireGuard]) StartEngine();
    else StartExternalProxy(NO);
}

static void CredentialsChanged(NSString *kind) {
    if (!gActive && !gAmazonOnly) return;
    dispatch_async(gQueue, ^{
        // Saved settings do not hot-swap a running route or undo a refusal.
        if (gBlockAll || ![kind isEqual:gKind] || (!gAmazonOnly && ![SGWGSettingKind() isEqual:gKind])) return;
        if (gStarting) gProfileChangedDuringStart = YES;
        else RetryPendingStart(YES);
    });
}

static void ObserveLifecycle(void) {
    // UIKit notification names as strings: this file is Foundation-only so the
    // same core also runs in the macOS test harness.
    // Rebind only after real backgrounding (iOS may have defuncted the sockets),
    // not after Control Center or a notification banner, to avoid needless
    // interruptions of a playing stream.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    BOOL tunnel = [gKind isEqualToString:SGWGKindWireGuard];
    for (NSString *name in @[@"UIApplicationDidBecomeActiveNotification", @"UIApplicationWillResignActiveNotification"]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(gQueue, ^{
                gAppActive = [note.name isEqual:@"UIApplicationDidBecomeActiveNotification"];
                UpdateRecoveryTimer();
            });
        }];
    }
    [center addObserverForName:@"UIApplicationProtectedDataDidBecomeAvailable" object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(gQueue, ^{
            if (SGWGCurrentState() == SGWGStateWaitingProfile) RetryPendingStart(NO);
        });
    }];
    [center addObserverForName:@"UIApplicationWillEnterForegroundNotification" object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(gQueue, ^{
            if (SGWGCurrentState() == SGWGStateWaitingProfile || SGWGCurrentState() == SGWGStateBlocked)
                RetryPendingStart(NO);
            else if (tunnel) SGWGRequestRebind(@"foreground");
            if (!gNativeGuardsReady || gAdmissionPending) SGWGRefreshReadiness();
        });
    }];
}

static void ObservePath(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static nw_path_monitor_t monitor;
        monitor = nw_path_monitor_create();
        nw_path_monitor_set_queue(monitor, gQueue);
        nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
            nw_path_status_t status = nw_path_get_status(path);
            if (status == nw_path_status_satisfiable && gPathKnown) return;
            NSString *signature = [NSString stringWithFormat:@"%d%d%d%d", (int)status,
                nw_path_uses_interface_type(path, nw_interface_type_wifi), nw_path_uses_interface_type(path, nw_interface_type_cellular),
                nw_path_uses_interface_type(path, nw_interface_type_wired)];
            // Wi-Fi <-> cellular: reopen the WireGuard UDP socket on the new path.
            PathUpdated(signature, status == nw_path_status_satisfied || status == nw_path_status_satisfiable);
        });
        nw_path_monitor_start(monitor);
    });
}


// HTTP / HTTPS / SOCKS5 server chosen by the user. No local engine runs; the
// same URLSession hooks apply an nw_proxy_config with failover disabled.
static void PrepareExternalRoute(void) {
    NSDictionary *cfg = SGWGSettingExternalProxy();
    NSString *host = cfg[@"host"], *port = cfg[@"port"], *user = cfg[@"username"], *pass = nil;
    if (![SGWGSettingKind() isEqualToString:gKind]) {
        gBlockAll = YES;
        atomic_store(&gFailureReason, SGWGFailureKindChangedRestartRequired);
    } else if (!ValidateExternal(gKind, host, port, user, NULL)) {
        gBlockAll = YES;
        atomic_store(&gFailureReason, SGWGFailureProxyConfigInvalid);
    }
    if (gBlockAll) {
        atomic_store(&gState, SGWGStateBlocked);
        return;
    }
    if (user.length) {
        OSStatus status = errSecSuccess;
        pass = ReadProxyPasswordForKind(gKind, cfg, &status);
        atomic_store(&gCredentialStatus, status);
        if (status != errSecSuccess || !pass.length) {
            atomic_store(&gFailureReason, FailureReasonForKeychain(status, YES));
            atomic_store(&gState, (status == errSecInteractionNotAllowed || status == errSecNotAvailable)
                ? SGWGStateWaitingProfile : SGWGStateBlocked);
            return;
        }
    }
    NSDictionary *route = @{@"host": host, @"port": port, @"username": user, @"password": pass ?: @""};
    os_unfair_lock_lock(&gReadinessLock);
    if (!gBlockAll) gExternalRoute = route;
    os_unfair_lock_unlock(&gReadinessLock);
}

static void StartExternalProxy(BOOL prepared) {
    if (!PrepareStart()) return;
    if (!prepared) PrepareExternalRoute();
    os_unfair_lock_lock(&gReadinessLock);
    if (!gExternalRoute || gBlockAll) {
        os_unfair_lock_unlock(&gReadinessLock);
        return;
    }
    atomic_store(&gCredentialStatus, errSecSuccess);
    atomic_store(&gFailureReason, SGWGFailureNone);
    atomic_store(&gState, SGWGStateExternalProxy);
    gReadinessGeneration++;
    gEngineAvailable = YES;
    atomic_store(&gEngineReady, false);
    atomic_store_explicit(&gReady, false, memory_order_release);
    os_unfair_lock_unlock(&gReadinessLock);
    SGWGRefreshReadiness();
}

// A one-shot source with no deadline does not wake the queue. While unready,
// keep retrying the notice too: UIKit may not yet have an eligible presenter.
static void UpdateRecoveryTimer(void) {
    if (!gRecovery) return;
    dispatch_time_t wake = DISPATCH_TIME_FOREVER;
    if (SGWGHealthy()) {
        gRepairDeadline = 0;
        gRecoveryDelay = InitialRecoverySeconds;
    } else {
        if (!gRepairDeadline) gRepairDeadline = dispatch_time(DISPATCH_TIME_NOW, gRecoveryDelay * (int64_t)NSEC_PER_SEC);
        wake = gRepairDeadline;
    }
    if (gAppActive && !gAwaitingInitialPath && PendingRecoveryNotice(NULL)) {
        // A missing presenter needs another wake, even after the route recovered.
        dispatch_time_t notice = dispatch_time(DISPATCH_TIME_NOW, InitialRecoverySeconds * (int64_t)NSEC_PER_SEC);
        wake = MIN(wake, notice);
        if (gRecoveryWake) wake = MIN(wake, gRecoveryWake);
    }
    if (wake != (gRecoveryWake ?: DISPATCH_TIME_FOREVER)) {
        gRecoveryWake = wake == DISPATCH_TIME_FOREVER ? 0 : wake;
        dispatch_source_set_timer(gRecovery, wake, DISPATCH_TIME_FOREVER, NSEC_PER_SEC);
    }
}

// UIKit calls this block after presentation, not when presentation is requested.
dispatch_block_t SGWGRecoveryPresentationCompletion(BOOL *restartRequired) {
    BOOL restart;
    uint64_t outage = PendingRecoveryNotice(&restart);
    if (restartRequired) *restartRequired = restart;
    if (!outage) return nil;
    return ^{
        os_unfair_lock_lock(&gReadinessLock);
        BOOL current = restart ? gBlockedProxySession : outage == gOutage && !SGWGHealthy();
        if (restart) gProxyRestartPresented = YES;
        else if (current) gPresentedOutage = outage;
        os_unfair_lock_unlock(&gReadinessLock);
        if (current) dispatch_async(gQueue, ^{ UpdateRecoveryTimer(); });
    };
}

static void InstallRecoveryTimer(void) {
    gRecovery = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
    dispatch_source_set_timer(gRecovery, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(gRecovery, ^{
        if (!gRecoveryWake) return;
        BOOL repairDue = gRecoveryWake == gRepairDeadline || dispatch_time(DISPATCH_TIME_NOW, 0) >= gRepairDeadline;
        gRecoveryWake = 0;
        if (!SGWGHealthy() && repairDue) {
            gRepairDeadline = 0;
            gRecoveryDelay = MIN(2 * gRecoveryDelay, MaxRecoverySeconds);
            if (!gNativeGuardsReady || gAdmissionPending) SGWGRefreshReadiness();
            RetryPendingStart(NO);
        }
        if (!gAwaitingInitialPath && PendingRecoveryNotice(NULL)) SGWGNotifyRecovery();
        UpdateRecoveryTimer();
    });
    dispatch_resume(gRecovery);
    gRecoveryDelay = InitialRecoverySeconds;
    UpdateRecoveryTimer();
}

void SGWGRefreshReadiness(void) {
    BOOL tunnel = [gKind isEqualToString:SGWGKindWireGuard];
    os_unfair_lock_lock(&gReadinessLock);
    uint64_t generation = gReadinessGeneration;
    BOOL pauseRequested = tunnel && gPauseRequested;
    BOOL handedOff = gHandedOff;
    int engineEvent = gEngineEvent;
    BOOL available = tunnel
        ? (!pauseRequested && handedOff && engineEvent == SGWGEngineAvailable)
        : gEngineAvailable;
    BOOL pausedCandidate = pauseRequested && (handedOff
        ? (engineEvent != SGWGEngineUnavailable && engineEvent != SGWGEngineStopped)
        : gOfflineStartDeferred);
    os_unfair_lock_unlock(&gReadinessLock);
    // Patching can itself load an image. Validate outside the lock, then commit only that generation.
    BOOL native = !gAmazonOnly && SGWGInstallNativePatches();
    BOOL guards = gSessionGuards && native;
    SGWGAdmissionStatus admission = gBlockAll ? SGWGAdmissionImageUUIDMismatch : SGWGInspectAdmission();
    BOOL pending = !gBlockAll && admission == SGWGAdmissionPendingImages;
    BOOL admitted = !gBlockAll && admission == SGWGAdmissionOK;
    BOOL ready = (gAmazonOnly || guards) && SGWGIsSupportedOS() && admitted && available && !gBlockAll;
    BOOL healthyPaused = (gAmazonOnly || guards) && SGWGIsSupportedOS() && admitted && !gBlockAll && pausedCandidate;
    BOOL healthy = ready || healthyPaused;
    os_unfair_lock_lock(&gReadinessLock);
    BOOL current = generation == gReadinessGeneration;
    BOOL notifyRestart = NO;
    if (current) {
        // Completing an outage invalidates even a UIKit completion still in flight.
        BOOL wasHealthy = atomic_load_explicit(&gReady, memory_order_relaxed) ||
            atomic_load_explicit(&gHealthyPaused, memory_order_relaxed);
        if (healthy && !wasHealthy) ++gOutage;
        if (healthy) {
            atomic_store(&gFailureReason, SGWGFailureNone);
        } else if (admitted && !gBlockAll && (SGWGFailureReason)atomic_load(&gFailureReason) == SGWGFailureImagesPending) {
            atomic_store(&gFailureReason, SGWGFailureNone);
        } else if (!admitted && !pending && !gBlockAll) {
            atomic_store(&gFailureReason, FailureReasonForAdmission(admission));
        }
        gAdmissionPending = pending;
        atomic_store(&gNativeGuardsReady, native);
        atomic_store(&gGuardsReady, guards);
        atomic_store(&gEngineReady, available);
        atomic_store_explicit(&gHealthyPaused, healthyPaused, memory_order_release);
        atomic_store_explicit(&gReady, ready, memory_order_release);
        notifyRestart = !wasHealthy && RestartPendingLocked();
    }
    os_unfair_lock_unlock(&gReadinessLock);
    if (notifyRestart) SGWGNotifyRecovery();
    if (current && !admitted && !pending && !gBlockAll)
        RefuseListener();
    if (dispatch_get_specific(&kQueueKey)) UpdateRecoveryTimer();
    else dispatch_async(gQueue, ^{ UpdateRecoveryTimer(); });
}

SGWGFailureReason SGWGCurrentFailureReason(void) {
    if (!gActive || SGWGHealthy()) return SGWGFailureNone;
    if (!SGWGIsSupportedOS()) return SGWGFailureUnsupportedOS;
    SGWGFailureReason recorded = (SGWGFailureReason)atomic_load(&gFailureReason);
    if (recorded != SGWGFailureNone) return recorded;
    if (!SGWGGuardsInstalled()) return SGWGFailureGuardsIncomplete;
    if (!gBlockAll) {
        SGWGAdmissionStatus admission = SGWGInspectAdmission();
        if (admission != SGWGAdmissionOK) return FailureReasonForAdmission(admission);
    }
    return SGWGFailureNone;
}

static SGWGFailureReason PreflightEnvironment(NSString *kind) {
    if (!SGWGIsSupportedOS()) return SGWGFailureUnsupportedOS;
    SGWGAdmissionStatus admission = SGWGInspectAdmission();
    if (admission != SGWGAdmissionOK) return FailureReasonForAdmission(admission);
    if ([kind isEqualToString:SGWGKindWireGuard]) {
        SGWGEngineLoadStatus load = SGWGPreflightEngineLoad();
        if (load != SGWGEngineLoadOK) return FailureReasonForEngineLoad(load);
    }
    return SGWGFailureNone;
}

SGWGFailureReason SGWGReadSettingsSnapshot(NSString *kind, OSStatus *outCredentialStatus,
                                          BOOL *hasStoredCredential, NSDictionary **profileSummary) {
    if (outCredentialStatus) *outCredentialStatus = errSecSuccess;
    if (hasStoredCredential) *hasStoredCredential = NO;
    if (profileSummary) *profileSummary = nil;
    SGWGFailureReason environment = PreflightEnvironment(kind);
    if (environment && !hasStoredCredential) return environment;
    OSStatus status = errSecSuccess;
    BOOL tunnel = [kind isEqualToString:SGWGKindWireGuard];
    BOOL present;
    if (tunnel) {
        NSString *profile = ReadProfile(&status);
        present = profile.length > 0;
        if (present && profileSummary) {
            *profileSummary = SGWGInspectProfile(profile, NULL);
            if (!*profileSummary && !environment) {
                environment = FailureReasonForEngineLoad(SGWGPreflightEngineLoad());
                if (!environment) environment = SGWGFailureEngineStartRefused;
            }
        }
    } else {
        NSDictionary *cfg = SGWGSettingExternalProxy();
        if (!ValidateExternal(kind, cfg[@"host"], cfg[@"port"], cfg[@"username"], NULL))
            return environment ?: SGWGFailureProxyConfigInvalid;
        if (![cfg[@"username"] length]) return environment;
        present = ReadProxyPasswordForKind(kind, cfg, &status).length > 0;
    }
    if (hasStoredCredential) *hasStoredCredential = present;
    if (environment || present) return environment;
    if (outCredentialStatus) *outCredentialStatus = status;
    return FailureReasonForKeychain(status, !tunnel);
}

SGWGFailureReason SGWGPreflightFailureReason(NSString *kind, OSStatus *outCredentialStatus) {
    return SGWGReadSettingsSnapshot(kind, outCredentialStatus, NULL, NULL);
}

static void ImageChanged(const struct mach_header *header, intptr_t slide) {
    // Readiness has never been published during registration. The full
    // validation immediately afterwards covers replay and concurrent changes.
    if (!gActive || gRegisteringImages) return;
    os_unfair_lock_lock(&gReadinessLock);
    gReadinessGeneration++;
    atomic_store_explicit(&gReady, false, memory_order_release);
    atomic_store_explicit(&gHealthyPaused, false, memory_order_release);
    BOOL enqueue = !gImageRefreshPending;
    gImageRefreshPending = YES;
    os_unfair_lock_unlock(&gReadinessLock);
    if (enqueue) dispatch_async(gQueue, ^{
        // Relinquish this wake before the snapshot: changes during validation
        // invalidate its commit and can claim a successor.
        os_unfair_lock_lock(&gReadinessLock);
        gImageRefreshPending = NO;
        os_unfair_lock_unlock(&gReadinessLock);
        SGWGRefreshReadiness();
    });
}

__attribute__((constructor)) static void SGWGInit(void) {
    @autoreleasepool {
        gEnginePathOverridesAtLaunch = SGWGProcessOverrides();
        gQueue = dispatch_queue_create("retrine.wireguard", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(gQueue, &kQueueKey, &kQueueKey, NULL);
        if ([NSUserDefaults.standardUserDefaults boolForKey:SGWGKeyAmazonOnly]) {
            gAmazonOnly = true;
            gKind = SGWGKindWireGuard;
            if (!SGWGIsSupportedOS()) { atomic_store(&gState, SGWGStateUnsupported); return; }
            if (!ReserveListener()) { RefuseListener(); return; }
            RandomHex(gUser);
            RandomHex(gPass);
            ObserveLifecycle();
            atomic_store(&gState, SGWGStateStarting);
            dispatch_async(gQueue, ^{ InstallRecoveryTimer(); StartEngine(); });
            return;
        }
        if (!SGWGSettingEnabled()) return;
        atomic_store(&gActive, true);
        gKind = SGWGSettingKind();
        RandomHex(gUser);
        RandomHex(gPass);
        BOOL supported = SGWGIsSupportedOS();
        BOOL tunnel = [gKind isEqualToString:SGWGKindWireGuard];
        // A session created while SpotifyShared is still loading keeps its proxy for life.
        if (supported && tunnel && !ReserveListener()) {
            gBlockAll = YES;
            atomic_store(&gFailureReason, SGWGFailureListenerReserveFailed);
        }
        SGWGAdmissionStatus admission = supported ? SGWGInspectAdmission() : SGWGAdmissionOK;
        BOOL pending = supported && admission == SGWGAdmissionPendingImages;
        BOOL admitted = supported && admission == SGWGAdmissionOK;
        if (!supported) atomic_store(&gFailureReason, SGWGFailureUnsupportedOS);
        else if (!admitted && !gBlockAll) atomic_store(&gFailureReason, FailureReasonForAdmission(admission));
        if (!admitted && !pending) RefuseListener();
        if (admitted && !tunnel) PrepareExternalRoute();
        gSessionGuards = InstallSessionHooks();
        // Arm existing slots before dyld replays the image list. This pass
        // installs guards but must not publish readiness.
        SGWGInstallNativePatches();
        gRegisteringImages = true;
        _dyld_register_func_for_add_image(ImageChanged);
        _dyld_register_func_for_remove_image(ImageChanged);
        gRegisteringImages = false;
        SGWGRefreshReadiness();
        ObserveLifecycle();
        dispatch_async(gQueue, ^{ InstallRecoveryTimer(); });
        if (!supported) {
            atomic_store(&gState, SGWGStateUnsupported);
            return;
        }
        if (tunnel && !gBlockAll) ObservePath();
        // A saved opt-in may survive an app update. Do not start a tunnel or
        // touch Spotify's delegates on an uninspected version. The stable Apple
        // entry points still block their covered traffic, not the whole app.
        if (!admitted) {
            atomic_store(&gState, SGWGStateBlocked);
            return;
        }
        if (!tunnel) {
            StartExternalProxy(YES);
            return;
        }
        atomic_store(&gState, gBlockAll ? SGWGStateBlocked : SGWGStateStarting);
        dispatch_async(gQueue, ^{ StartEngine(); });
    }
}

#pragma mark - Diagnostics

NSString *SGWGHostCategory(NSString *host) {
    NSString *h = host.lowercaseString ?: @"";
    BOOL (^is)(NSString *) = ^BOOL(NSString *domain) { return [h isEqualToString:domain] || [h hasSuffix:[@"." stringByAppendingString:domain]]; };
    if ([h hasPrefix:@"audio"] && (is(@"scdn.co") || is(@"spotifycdn.com") || is(@"akamaized.net"))) return @"media";
    if (is(@"spotify.com") || is(@"spotify.net")) return @"api";
    return @"other";
}

NSString *SGWGRedactText(NSString *text) {
    const struct SGWGAPI *api = EngineAPI();
    if (!api) return gEngineLoadError;
    char *raw = api->redact((char *)(text ?: @"").UTF8String);
    if (!raw) return @"WireGuard redaction unavailable";
    NSString *out = [NSString stringWithUTF8String:raw] ?: @"WireGuard redaction unavailable";
    api->freeString(raw);
    return out;
}

static NSString *DeviceModel(void) {
    struct utsname u;
    uname(&u);
    return [NSString stringWithUTF8String:u.machine] ?: @"?";
}

static NSString *N(id v) { return v ? [NSString stringWithFormat:@"%@", v] : @"-"; }

NSString *SGWGDiagnosticsReport(NSDictionary<NSString *, NSString *> *checks) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSProcessInfo *info = NSProcessInfo.processInfo;
    [lines addObject:[NSString stringWithFormat:@"Retrine app-local WireGuard diagnostics v%@", SGWGVersion]];
    [lines addObject:[NSString stringWithFormat:@"app: Spotify %@ | OS %@ | %@", SGWGAppVersion(), info.operatingSystemVersionString, DeviceModel()]];
    [lines addObject:[NSString stringWithFormat:@"setting.enabled: %@ | active this launch: %@ | supported OS: %@",
        SGWGSettingEnabled() ? @"yes" : @"no", gActive ? @"yes" : @"no", SGWGIsSupportedOS() ? @"yes" : @"no"]];
    [lines addObject:[NSString stringWithFormat:@"state: %@", SGWGStateDescription(SGWGCurrentState())]];
    [lines addObject:[NSString stringWithFormat:@"failure.reason: %@", FailureReasonLabel(SGWGCurrentFailureReason())]];
    [lines addObject:[NSString stringWithFormat:@"guards: %@; ready: %@; credential-status: %d",
        SGWGGuardsInstalled() ? @"installed" : @"incomplete", SGWGReady() ? @"yes" : @"no", atomic_load(&gCredentialStatus)]];
    [lines addObject:SGWGIsSupportedVersion() ? @"transport.version: checked by the IPA build; image UUIDs must match" :
        @"transport.version: not checked by the IPA build; covered traffic blocked when enabled on a supported OS"];
    // The external proxy host is intentionally not included.
    NSString *mode = gActive ? gKind : SGWGSettingKind();
    [lines addObject:[NSString stringWithFormat:@"mode: %@%@", mode,
        [mode isEqualToString:SGWGKindWireGuard] ? @" (in-app tunnel)" :
        [NSString stringWithFormat:@" (external proxy, auth %@)", ExternalRoute()[@"username"].length ? @"yes" : @"no"]]];

    NSDictionary *st = SGWGEngineStatus();
    if ([st[@"running"] boolValue]) {
        if ([st[@"paused"] boolValue] || SGWGCurrentState() == SGWGStatePaused) {
            [lines addObject:[NSString stringWithFormat:@"wireguard.handshake: paused (offline) | wg rx %@ B tx %@ B | uptime %@ s",
                N(st[@"wgRxBytes"]), N(st[@"wgTxBytes"]), N(st[@"uptimeSec"])]];
        } else {
            long long age = [st[@"handshakeAgeSec"] longLongValue];
            [lines addObject:[NSString stringWithFormat:@"wireguard.handshake: %@ | wg rx %@ B tx %@ B | uptime %@ s",
                age < 0 ? @"none yet" : [NSString stringWithFormat:@"%lld s ago", age], N(st[@"wgRxBytes"]), N(st[@"wgTxBytes"]), N(st[@"uptimeSec"])]];
        }
        NSDictionary *c = st[@"connections"], *cat = st[@"categories"], *b = st[@"proxyBytes"], *bind = st[@"bind"];
        [lines addObject:[NSString stringWithFormat:@"tunnel.connections: total %@ (hostname %@, ip %@) active %@ failed %@ dnsFailed %@",
            N(c[@"total"]), N(c[@"domainTargets"]), N(c[@"ipTargets"]), N(c[@"active"]), N(c[@"failed"]), N(c[@"dnsFailed"])]];
        [lines addObject:[NSString stringWithFormat:@"tunnel.by-protocol: socks5 %@ | http-connect %@ | auth rejected %@ | bad requests %@",
            N(c[@"socks"]), N(c[@"httpConnect"]), N(c[@"authRejected"]), N(c[@"badRequests"])]];
        [lines addObject:[NSString stringWithFormat:@"tunnel.destinations: media-cdn %@ | spotify-api %@ | other %@",
            N(cat[@"media"]), N(cat[@"api"]), N(cat[@"other"])]];
        [lines addObject:[NSString stringWithFormat:@"tunnel.bytes: up %@ down %@ | bind updates %@ failures %@ relistens %@ | endpoint resolved by device DNS: %@",
            N(b[@"up"]), N(b[@"down"]), N(bind[@"updates"]), N(bind[@"failures"]), N(bind[@"relistens"]), [st[@"endpointResolvedLocally"] boolValue] ? @"yes" : @"no"]];
    } else if (gActive && ![gKind isEqualToString:SGWGKindWireGuard]) {
        [lines addObject:@"engine: not used (external proxy; host names are resolved by the proxy server)"];
    } else if (SGWGCurrentState() == SGWGStatePaused) {
        [lines addObject:@"engine: paused (offline; not started until network returns)"];
    } else {
        [lines addObject:[NSString stringWithFormat:@"engine: not running %@", N(st[@"error"])]];
    }
    NSDictionary *p = SGWGProxyCounters();
    [lines addObject:[NSString stringWithFormat:@"proxy.applied: configs %@ sessions %@ background %@ sharedSession %@ | failures %@ blocked %@",
        p[@"configs"], p[@"sessions"], p[@"backgroundConfigs"], p[@"sharedReplaced"], p[@"proxyFailures"], p[@"blockedRequests"]]];
    [lines addObject:[NSString stringWithFormat:@"proxy.other: http3 requests cleared %@ | NSData URL loads tunnelled %@ | rebinds %@",
        p[@"http3Cleared"], p[@"dataURLFetches"], p[@"rebinds"]]];
    [lines addObjectsFromArray:SGWGTransportReportLines()];
    [lines addObjectsFromArray:SGWGNativeReportLines()];
    for (NSString *key in [checks.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [lines addObject:[NSString stringWithFormat:@"check.%@: %@", key, checks[key]]];
    [lines addObject:@"note: a country/HTTPS check passing does not prove music playback; verify play, next track and lock-screen playback."];
    return SGWGRedactText([lines componentsJoinedByString:@"\n"]);
}
