// Adapter to Retrine's sole app-local transport. Never start a second VPN engine.
#import "SGWireGuard.h"
#import "Core/SGPrefs.h"
#import <objc/message.h>

BOOL SGWireGuardHasProfile(void) {
#if SG_WIREGUARD
    return SGWGHasProfile();
#else
    return NO;
#endif
}
BOOL SGWireGuardImport(NSString *text, NSString **reason) {
#if SG_WIREGUARD
    return SGWGImportProfile(text, reason);
#else
    if (reason) *reason = @"이 빌드에는 WireGuard가 없습니다.";
    return NO;
#endif
}
BOOL SGWireGuardDelete(void) {
#if SG_WIREGUARD
    return SGWGDeleteProfile(NULL);
#else
    return NO;
#endif
}
BOOL SGWireGuardAppProxyActive(void) {
#if SG_WIREGUARD
    return SGWGActiveThisLaunch();
#else
    return NO;
#endif
}
void SGWireGuardSetAppProxyActive(BOOL active) {
#if SG_WIREGUARD
    SGWGSetSettingEnabled(active); // Existing transport applies on next launch.
#endif
}
BOOL SGWireGuardApplyToConfiguration(NSURLSessionConfiguration *configuration) {
#if SG_WIREGUARD
    // Retrine's guarded configuration factory already applied its proxy. Do not replace policies.
    return configuration && SGWGActiveThisLaunch() && SGWGReady() && SGWGGuardsInstalled();
#else
    return NO;
#endif
}
NSDictionary *SGWireGuardStatus(void) {
#if SG_WIREGUARD
    return @{@"state": SGWGStateDescription(SGWGCurrentState()), @"engine": SGWGEngineStatus() ?: @{},
             @"appActive": @(SGWGActiveThisLaunch())};
#else
    return @{@"state": @"이 빌드에는 WireGuard가 없습니다", @"appActive": @NO};
#endif
}
NSDictionary *SGWireGuardProxyCounters(void) {
#if SG_WIREGUARD
    return SGWGProxyCounters();
#else
    return @{};
#endif
}
static NSURLSessionConfiguration *sourceConfiguration(void) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil; config.HTTPCookieStorage = nil; config.URLCredentialStorage = nil;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.timeoutIntervalForRequest = 20; config.timeoutIntervalForResource = 120;
    return config;
}
NSURLSessionConfiguration *SGSourceSessionConfiguration(NSString **reason) {
    NSURLSessionConfiguration *config=sourceConfiguration();
#if SG_WIREGUARD
    if (SGWGAmazonOnlyThisLaunch()) return config;
#endif
    if (!SGFlag(SGKeySourceWireGuard, NO) && !SGWireGuardAppProxyActive()) return config;
    if (SGWireGuardApplyToConfiguration(config)) return config;
    if (reason) *reason = @"Retrine의 네트워크 설정에서 WireGuard를 활성화하고 앱을 재시작하세요. 직접 연결로 우회하지 않습니다.";
    return nil;
}
NSArray *SGAmazonSourceProxyConfigurations(NSString **reason) {
#if SG_WIREGUARD
    id proxy = SGWGCreateAmazonProxyConfig();
    if (proxy) return @[proxy];
    if (reason) *reason = @"네트워크 설정에서 ‘Amazon Music만 WireGuard 사용’을 켜고 프로필을 확인한 뒤 앱을 다시 실행해 주세요.";
#else
    if (reason) *reason = @"이 빌드에는 WireGuard가 없습니다.";
#endif
    return nil;
}
NSURLSessionConfiguration *SGAmazonSourceSessionConfiguration(NSString **reason) {
    NSArray *proxies = SGAmazonSourceProxyConfigurations(reason);
    if (!proxies) return nil;
    NSURLSessionConfiguration *config=sourceConfiguration();
    SEL setter=NSSelectorFromString(@"setProxyConfigurations:");
    if ([config respondsToSelector:setter]) {
        ((void (*)(id, SEL, id))objc_msgSend)(config,setter,proxies);
        return config;
    }
    if (reason) *reason=@"이 iOS 버전에서는 Amazon Music 전용 연결을 사용할 수 없습니다.";
    return nil;
}

void SGWireGuardTestDNS(void (^completion)(NSString *)) {
#if SG_WIREGUARD
    if (SGWGReady()) { SGWGLookupInTunnel(@"api.spotify.com", ^(NSDictionary *result) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion([result[@"ok"] boolValue] ? @"터널 DNS 검사에 성공했습니다." : @"터널 DNS 검사에 실패했습니다."); });
    }); return; }
#endif
    dispatch_async(dispatch_get_main_queue(), ^{ completion(@"사용 가능한 터널이 없습니다."); });
}
void SGWireGuardTestHTTPS(void (^completion)(NSString *)) {
#if SG_WIREGUARD
    NSURLSession *session = SGWGTunnelSession(nil);
    if (session) {
        [[session dataTaskWithURL:[NSURL URLWithString:@"https://api.spotify.com/"] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            [session finishTasksAndInvalidate];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(!error && [response isKindOfClass:NSHTTPURLResponse.class] ? @"터널 HTTPS 연결을 확인했습니다." : @"터널 HTTPS 연결에 실패했습니다."); });
        }] resume]; return;
    }
#endif
    dispatch_async(dispatch_get_main_queue(), ^{ completion(@"사용 가능한 터널이 없습니다."); });
}
