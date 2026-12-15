// Connect receivers found with Bonjour for the relay (Connect.h), and Spotify's imports of sendto,
// sendmsg and recvfrom rebound to it. The browse runs on main while foregrounded or playing remotely;
// each receiver found is resolved to its addresses, kept with the mDNS
// port in place of the service's own, and forgotten when Bonjour says it went.
#import <arpa/inet.h>
#import <netinet/in.h>
#import "Core/SGLog.h"
#import "Core/SGRebind.h"
#import "Shared/Player/PlayerState.h"
#import <Network/Network.h>
#import <dns_sd.h>
#import "Connect.h"

// A resolve that fails or finds nothing to send to is tried again kFirstRetry later, doubling up to
// kLastRetry; a browse that fails starts again after kBrowseRetry, doubling up to kLastBrowseRetry.
static const NSTimeInterval kResolveTimeout = 5, kFirstRetry = 2, kLastRetry = 30, kBrowseRetry = 3, kLastBrowseRetry = 60;
static NSHashTable *sg_pickers;
static NSNotificationName const SGConnectPickerDemandChanged = @"SGConnectPickerDemandChanged";

static void pickerVisible(id picker, BOOL visible) {
    if (!sg_pickers) sg_pickers = [NSHashTable weakObjectsHashTable];
    if (visible) [sg_pickers addObject:picker];
    else [sg_pickers removeObject:picker];
    [NSNotificationCenter.defaultCenter postNotificationName:SGConnectPickerDemandChanged object:nil];
}

%group PickerDemand
// Verified in Spotify 9.1.90's class metadata; UIKit's lifecycle remains the authority for dismissal.
%hook _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    pickerVisible(self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    pickerVisible(self, NO);
}
- (void)dealloc {
    if (NSThread.isMainThread) pickerVisible(self, NO);
    else dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGConnectPickerDemandChanged object:nil];
    });
    %orig;
}
%end
%end

// The address with the mDNS port, or nil for one no query can go to: unspecified, loopback, multicast.
static NSData *queryAddress(NSData *data) {
    if (data.length >= sizeof(struct sockaddr_in) && ((const struct sockaddr *)data.bytes)->sa_family == AF_INET) {
        struct sockaddr_in v4;
        memcpy(&v4, data.bytes, sizeof v4);
        uint32_t ip = ntohl(v4.sin_addr.s_addr);
        if (ip == INADDR_ANY || ip >> 24 == IN_LOOPBACKNET || IN_MULTICAST(ip)) return nil;
        v4.sin_len = sizeof v4;
        v4.sin_port = htons(SGMDNSPort);
        return [NSData dataWithBytes:&v4 length:sizeof v4];
    }
    if (data.length >= sizeof(struct sockaddr_in6) && ((const struct sockaddr *)data.bytes)->sa_family == AF_INET6) {
        struct sockaddr_in6 v6;
        memcpy(&v6, data.bytes, sizeof v6);
        if (IN6_IS_ADDR_UNSPECIFIED(&v6.sin6_addr) || IN6_IS_ADDR_LOOPBACK(&v6.sin6_addr) || IN6_IS_ADDR_MULTICAST(&v6.sin6_addr)) return nil;
        v6.sin6_len = sizeof v6;
        v6.sin6_port = htons(SGMDNSPort);
        return [NSData dataWithBytes:&v6 length:sizeof v6];
    }
    return nil;
}

@interface SGConnectBrowser : NSObject <NSNetServiceBrowserDelegate, NSNetServiceDelegate, SGPlayerStateObserver>
- (void)start;
@end

@implementation SGConnectBrowser {
    NSNetServiceBrowser *_browser;
    NSMutableDictionary<NSString *, NSNetService *> *_services;
    NSMutableDictionary<NSString *, NSTimer *> *_retries;
    NSMutableDictionary<NSString *, NSNumber *> *_resolveDelays;
    BOOL _foreground, _denied;
    nw_path_monitor_t _path;
    NSTimer *_browseRetry;
    NSTimeInterval _browseDelay;
}

- (void)start {
    _foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(background) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(foreground) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(update) name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(pickerChanged) name:SGConnectPickerDemandChanged object:nil];
    SGAddPlayerStateObserver(self);
    _path = nw_path_monitor_create();
    nw_path_monitor_set_queue(_path, dispatch_get_main_queue());
    __weak SGConnectBrowser *weakSelf = self;
    nw_path_monitor_set_update_handler(_path, ^(nw_path_t path) {
        [weakSelf pathChanged];
    });
    nw_path_monitor_start(_path);
    [self update];
}

- (void)background { _foreground = NO; [self update]; }
- (void)foreground { _foreground = YES; [self pathChanged]; }
- (void)pathChanged {
    _denied = NO;
    _browseDelay = 0;
    if (_browseRetry) {
        [_browseRetry invalidate];
        _browseRetry = nil;
    }
    [self update];
}
- (void)pickerChanged {
    if (_foreground && _browseRetry && sg_pickers.allObjects.count != 0) {
        _browseDelay = 0;
        [_browseRetry invalidate];
        _browseRetry = nil;
    }
    [self update];
}
- (void)playerStateDidChange:(SPTPlayerState *)state { [self update]; }
- (BOOL)needed { return _foreground || SGPlayerPlaybackIsRemote(); }
- (void)stop {
    [_browseRetry invalidate];
    _browseRetry = nil;
    _browser.delegate = nil;
    [_browser stop];
    _browser = nil;
    for (NSString *name in _services.allKeys) [self forget:name];
}
- (void)update {
    BOOL active = [self needed] && !_denied;
    SGConnectSetDiscoveryActive(active);
    if (!active) { _browseDelay = 0; [self stop]; return; }
    if (!_browser && !_browseRetry) [self browse];
}
- (void)browse {
    _services = [NSMutableDictionary dictionary];
    _retries = [NSMutableDictionary dictionary];
    _resolveDelays = [NSMutableDictionary dictionary];
    _browser = [NSNetServiceBrowser new];
    _browser.delegate = self;
    [_browser searchForServicesOfType:@"_spotify-connect._tcp." inDomain:@"local."];
}

- (void)forget:(NSString *)name {
    NSNetService *service = _services[name];
    service.delegate = nil;
    [service stop];
    [_services removeObjectForKey:name];
    [self cancelRetry:name];
    SGConnectSetReceiver(name, nil);
}

- (void)cancelRetry:(NSString *)name {
    [_retries[name] invalidate];
    [_retries removeObjectForKey:name];
    [_resolveDelays removeObjectForKey:name];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)moreComing {
    if (browser != _browser) return;
    _browseDelay = 0;
    if (_services[service.name] == service) return;
    [self forget:service.name];
    _services[service.name] = service;
    service.delegate = self;
    [service resolveWithTimeout:kResolveTimeout];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)moreComing {
    [self forget:service.name];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didNotSearch:(NSDictionary<NSString *, NSNumber *> *)error {
    if (browser != _browser) return;
    NSInteger code = [error[NSNetServicesErrorCode] integerValue];
    _denied = code == kDNSServiceErr_PolicyDenied || code == NSNetServicesMissingRequiredConfigurationError;
    [self stop];
    if (_denied || ![self needed]) { [self update]; return; }
    BOOL capped = _browseDelay >= kLastBrowseRetry;
    NSTimeInterval delay = _browseDelay > 0 ? MIN(_browseDelay * 2, kLastBrowseRetry) : kBrowseRetry;
    _browseDelay = delay;
    if (!capped) SGLog(@"connect: Bonjour browse failed (%@), again in %.0f s", error[NSNetServicesErrorCode], delay);
    __weak SGConnectBrowser *weakSelf = self;
    _browseRetry = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        SGConnectBrowser *browser = weakSelf;
        if (!browser) return;
        browser->_browseRetry = nil;
        [browser update];
    }];
}

// Called again as more of a receiver's addresses come in, each time with all of them.
- (void)netServiceDidResolveAddress:(NSNetService *)service {
    if (_services[service.name] != service) return;
    NSMutableArray<NSData *> *addresses = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSData *data in service.addresses) {
        NSData *address = queryAddress(data);
        if (!address || [addresses containsObject:address]) continue;
        [addresses addObject:address];
        [texts addObject:SGConnectAddressText(address.bytes)];
    }
    if (!addresses.count) {
        [self retry:service];
        return;
    }
    [self cancelRetry:service.name];
    SGConnectSetReceiver(service.name, addresses);
    SGLog(@"connect: %@ at %@", service.name, [texts componentsJoinedByString:@", "]);
}

- (void)netService:(NSNetService *)service didNotResolve:(NSDictionary<NSString *, NSNumber *> *)error {
    NSInteger code = [error[NSNetServicesErrorCode] integerValue];
    if (code == kDNSServiceErr_PolicyDenied || code == NSNetServicesMissingRequiredConfigurationError) {
        _denied = YES;
        [self update];
        return;
    }
    if (_services[service.name] == service) [self retry:service];
}

- (void)retry:(NSNetService *)service {
    NSString *name = service.name;
    NSNumber *last = _resolveDelays[name];
    NSTimeInterval delay = last ? MIN(last.doubleValue * 2, kLastRetry) : kFirstRetry;
    _resolveDelays[name] = @(delay);
    [_retries[name] invalidate];
    _retries[name] = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        [service stop];
        [service resolveWithTimeout:kResolveTimeout];
    }];
}

@end

static SGConnectBrowser *sg_browser;

%ctor {
    // recvfrom first: without it the receivers' answers would reach Spotify from loopback, so nothing
    // is relayed at all.
    if (!SGRebindImport("recvfrom", SGConnectRecvfrom, (void **)&SGConnectRealRecvfrom) || !SGConnectRealRecvfrom) {
        SGLog(@"connect: Spotify does not import recvfrom, Connect discovery is Spotify's own");
        return;
    }
    BOOL sends = SGRebindImport("sendto", SGConnectSendto, (void **)&SGConnectRealSendto);
    BOOL messages = SGRebindImport("sendmsg", SGConnectSendmsg, (void **)&SGConnectRealSendmsg);
    if (!sends && !messages) {
        SGLog(@"connect: Spotify imports neither sendto nor sendmsg, Connect discovery is Spotify's own");
        return;
    }
    Class picker = NSClassFromString(@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController");
    if ([picker isSubclassOfClass:UIViewController.class]) { %init(PickerDemand); }
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_browser = [SGConnectBrowser new];
        [sg_browser start];
    });
}
