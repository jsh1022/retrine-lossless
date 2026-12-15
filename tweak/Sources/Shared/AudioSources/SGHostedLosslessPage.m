#import "Core/SGLocalize.h"
#import "SGHostedLosslessPage.h"
#import "SGHostedLossless.h"
#import "SGHostedAuthPolicy.h"
#import "SGWireGuard.h"
#import "Core/SGPrefs.h"
#import <WebKit/WebKit.h>

// WKUserContentController retains its handler; the proxy prevents a controller/WebView retain cycle.
@interface SGHostedGrantBridge : NSObject <WKScriptMessageHandler>
@property(nonatomic,weak) id<WKScriptMessageHandler> owner;
@end
@implementation SGHostedGrantBridge
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.owner userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface SGHostedAuthController : UIViewController <WKNavigationDelegate, WKScriptMessageHandler>
@property(nonatomic,copy) NSString *provider;
@property(nonatomic,copy) void (^finished)(BOOL);
@property(nonatomic) WKWebView *web;
@property(nonatomic) UILabel *status;
@property(nonatomic) BOOL exchanging, completed, challengeLoaded;
@property(nonatomic) NSUInteger attempt;
@property(nonatomic) UIWindow *automaticWindow;
@property(nonatomic,weak) UIWindow *previousKeyWindow;
@property(nonatomic) BOOL interactionShown;
@property(nonatomic) id backgroundObserver;
@property(nonatomic,copy) void (^automaticFinished)(SGHostedAutomaticAuthResult);
- (void)showInteraction;
- (void)finishAutomatic:(SGHostedAutomaticAuthResult)result;
@end
static SGHostedAuthController *SGHostedAutomaticAuth;
@implementation SGHostedAuthController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=[NSString stringWithFormat:@"%@ 인증", SGHostedProviderName(self.provider)];
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark; self.view.backgroundColor=UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"닫기" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"다시 시도" style:UIBarButtonItemStylePlain target:self action:@selector(startAttempt)];
    self.status=[UILabel new]; self.status.numberOfLines=0; self.status.textColor=UIColor.secondaryLabelColor;
    self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.status.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:self.status];
    [NSLayoutConstraint activateConstraints:@[[self.status.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [self.status.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16], [self.status.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16]]];
    [self startAttempt];
}
- (void)stopWeb {
    [self.web stopLoading]; self.web.navigationDelegate=nil;
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"mornyeGrant"];
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"mornyeInteraction"];
    [self.web removeFromSuperview]; self.web=nil;
}
- (void)startAttempt {
    if (self.completed || self.exchanging) return;
    SGHostedCancelAuthentication(self.provider);
    NSUInteger attempt=++self.attempt;
    [self stopWeb]; self.challengeLoaded=NO;
    self.status.text=SGL(@"settings.audio_sources.auth.connecting", @"Connecting to the authentication server. Credentials are stored in this device's Keychain.");
    // WebKit does not inherit URLSession's app-local tunnel. Do not silently go direct.
    BOOL amazon = [self.provider isEqual:@"amazon"];
    if (!amazon && (SGFlag(SGKeySourceWireGuard,NO) || SGWireGuardAppProxyActive())) {
        self.status.text=SGL(@"settings.audio_sources.auth.wireguard_unavailable", @"The web authentication screen does not support app-local WireGuard. Turn WireGuard off and reopen this page to authenticate. Source requests continue to follow the current network policy."); return;
    }
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];
    config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    if (amazon) {
        NSString *reason;
        NSArray *proxies = SGAmazonSourceProxyConfigurations(&reason);
        if (!proxies) {
            self.status.text = reason;
            [self finishAutomatic:SGHostedAutomaticAuthFailed];
            return;
        }
        if (@available(iOS 17.0, *)) {
            config.websiteDataStore.proxyConfigurations = proxies;
        } else {
<<<<<<< HEAD
            self.status.text=@"이 iOS 버전에서는 Amazon Music 전용 웹 인증을 사용할 수 없습니다.";
=======
            self.status.text=SGL(@"settings.audio_sources.amazon_proxy.unsupported", @"Amazon Music-only web authentication is unavailable on this iOS version.");
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
            [self finishAutomatic:SGHostedAutomaticAuthFailed];
            return;
        }
    }
    config.defaultWebpagePreferences.allowsContentJavaScript=YES;
    SGHostedGrantBridge *bridge=[SGHostedGrantBridge new]; bridge.owner=self;
    [config.userContentController addScriptMessageHandler:bridge name:@"mornyeGrant"];
    [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:SGHostedAuthBridgeScript()
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    if (self.automaticWindow) {
        [config.userContentController addScriptMessageHandler:bridge name:@"mornyeInteraction"];
        [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:SGHostedAuthInteractionScript()
            injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    }
    self.web=[[WKWebView alloc] initWithFrame:CGRectZero configuration:config]; self.web.navigationDelegate=self;
    // Keep WebKit's actual default user agent stable throughout the challenge.
    self.web.overrideUserInterfaceStyle=UIUserInterfaceStyleDark; self.web.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:self.web];
    [NSLayoutConstraint activateConstraints:@[[self.web.topAnchor constraintEqualToAnchor:self.status.bottomAnchor constant:12],
        [self.web.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [self.web.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor]]];
    __weak SGHostedAuthController *weak=self;
    SGHostedBeginAuthentication(self.provider, ^(NSURL *challenge, NSString *error) {
        SGHostedAuthController *owner=weak; if (!owner || owner.completed || owner.attempt!=attempt) return;
        if (error) {
            owner.status.text=error;
            [owner finishAutomatic:SGHostedAutomaticAuthFailed];
            return;
        }
        if (!challenge) { [owner succeed]; return; }
        owner.status.text=@"웹 인증을 완료해 주세요. 확인이 계속되면 ‘다시 시도’로 새 인증을 시작할 수 있습니다.";
        [owner.web loadRequest:[NSURLRequest requestWithURL:challenge]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,60*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            SGHostedAuthController *current=weak;
            if (current && !current.completed && !current.exchanging && current.attempt==attempt)
                current.status.text=@"웹 인증이 오래 걸리고 있습니다. ‘다시 시도’로 새 인증을 시작하세요. 계속되면 네트워크를 바꿔 확인해 주세요.";
        });
    });
}
- (void)succeed {
    if (self.completed) return;
    if (self.automaticWindow) { [self finishAutomatic:SGHostedAutomaticAuthSuccess]; return; }
    self.completed=YES;
    void (^done)(BOOL)=self.finished; self.finished=nil;
    [self stopWeb];
    [self dismissViewControllerAnimated:YES completion:^{ if(done)done(YES); }];
}
- (void)close {
    if (self.automaticWindow) { [self finishAutomatic:SGHostedAutomaticAuthCancelled]; return; }
    SGHostedCancelAuthentication(self.provider);
    self.completed=YES; self.finished=nil; ++self.attempt; [self stopWeb];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.view.window) { SGHostedCancelAuthentication(self.provider); self.completed=YES; self.finished=nil; ++self.attempt; [self stopWeb]; }
}
- (void)webView:(WKWebView *)web didCommitNavigation:(WKNavigation *)navigation {
    if (web==self.web && SGHostedAuthBrokerURL(web.URL)) self.challengeLoaded=YES;
}
- (void)acceptGrantValue:(NSString *)value {
    if (!self.challengeLoaded || self.exchanging || self.completed || !SGHostedAuthBrokerURL(self.web.URL)) return;
    NSString *grant=SGHostedAuthGrant(value);
    if (!grant.length) return;
    self.exchanging=YES; self.navigationItem.rightBarButtonItem.enabled=NO;
    self.status.text=@"인증 결과를 확인하고 세션을 저장하는 중입니다.";
    NSUInteger attempt=self.attempt;
    __weak SGHostedAuthController *weak=self;
    SGHostedCompleteAuthentication(self.provider,grant,^(NSString *error) {
        SGHostedAuthController *owner=weak; if (!owner || owner.completed || owner.attempt!=attempt) return;
        owner.exchanging=NO; owner.navigationItem.rightBarButtonItem.enabled=YES;
        if (error) {
            owner.status.text=error;
            [owner finishAutomatic:SGHostedAutomaticAuthFailed];
        } else [owner succeed];
    });
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    WKSecurityOrigin *origin=message.frameInfo.securityOrigin;
    if (message.webView!=self.web || !message.frameInfo.isMainFrame ||
        ![origin.protocol isEqual:@"https"] || ![origin.host.lowercaseString isEqual:@"api.zarz.moe"] ||
        (origin.port!=0 && origin.port!=443) || ![message.body isKindOfClass:NSString.class]) return;
    if ([message.name isEqual:@"mornyeInteraction"]) {
        if (self.challengeLoaded && SGHostedAuthBrokerURL(self.web.URL) && [message.body isEqual:@"interaction_required"]) [self showInteraction];
    } else if ([message.name isEqual:@"mornyeGrant"]) [self acceptGrantValue:message.body];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    if (web!=self.web || self.completed) { decision(WKNavigationActionPolicyCancel); return; }
    NSURL *url=action.request.URL;
    if (SGHostedAuthGrant(url.absoluteString)) {
        decision(WKNavigationActionPolicyCancel);
        if (action.targetFrame.isMainFrame) [self acceptGrantValue:url.absoluteString];
        return;
    }
    decision(SGHostedAuthNavigationAllowed(url,action.targetFrame.isMainFrame) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (web!=self.web || self.completed) return;
    // Unsupported app-scheme redirects may surface only as failed loads in WebKit.
    NSString *failing=error.userInfo[NSURLErrorFailingURLStringErrorKey];
    if ([failing isKindOfClass:NSString.class] && SGHostedAuthGrant(failing)) [self acceptGrantValue:failing];
    else if (error.code!=NSURLErrorCancelled) {
        self.status.text=@"인증 웹 페이지를 열지 못했습니다. ‘다시 시도’로 새 인증을 시작하세요.";
        [self finishAutomatic:SGHostedAutomaticAuthFailed];
    }
}
- (void)showInteraction {
    if (!self.automaticWindow || self.completed || self.interactionShown) return;
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) { [self finishAutomatic:SGHostedAutomaticAuthCancelled]; return; }
    self.interactionShown=YES;
    self.automaticWindow.alpha=1;
    self.automaticWindow.userInteractionEnabled=YES;
    [self.automaticWindow makeKeyAndVisible];
}
- (void)finishAutomatic:(SGHostedAutomaticAuthResult)result {
    SGHostedAuthController *page=SGHostedAutomaticAuth;
    if (page!=self || self.completed) return;
    page.completed=YES;
    SGHostedCancelAuthentication(page.provider);
    ++page.attempt;
    [page stopWeb];
    if (page.backgroundObserver) [NSNotificationCenter.defaultCenter removeObserver:page.backgroundObserver];
    page.backgroundObserver=nil;
    BOOL wasKey=page.automaticWindow.isKeyWindow;
    void (^done)(SGHostedAutomaticAuthResult)=page.automaticFinished; page.automaticFinished=nil;
    page.automaticWindow.hidden=YES;
    page.automaticWindow.rootViewController=nil;
    page.automaticWindow=nil;
    if (wasKey) [page.previousKeyWindow makeKeyWindow];
    SGHostedAutomaticAuth=nil;
    if (done) done(result);
}
@end
UIViewController *SGHostedLosslessAuthPage(NSString *provider, void (^completion)(BOOL)) {
    // A deliberate manual authentication cancels the automatic batch first.
    if (SGHostedAutomaticAuth) {
        [SGHostedAutomaticAuth finishAutomatic:SGHostedAutomaticAuthCancelled];
    }
    SGHostedAuthController *page=[SGHostedAuthController new]; page.provider=provider; page.finished=completion;
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:page];
    nav.overrideUserInterfaceStyle=UIUserInterfaceStyleDark; return nav;
}

BOOL SGHostedStartAutomaticAuthentication(UIViewController *owner, NSString *provider, void (^completion)(SGHostedAutomaticAuthResult)) {
    if (!NSThread.isMainThread || SGHostedAutomaticAuth || !SGHostedProvider(provider) ||
        !owner.viewIfLoaded.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        SGFlag(SGKeySourceWireGuard,NO) || SGWireGuardAppProxyActive() || SGHostedServerWaiting(provider)) return NO;
    SGHostedAuthController *page=[SGHostedAuthController new];
    page.provider=provider; page.automaticFinished=completion;
    page.previousKeyWindow=owner.view.window;
    UIWindowScene *scene=owner.view.window.windowScene;
    if (!scene) return NO;
    UIWindow *window=[[UIWindow alloc] initWithWindowScene:scene];
    window.frame=owner.view.window.bounds;
    window.windowLevel=UIWindowLevelNormal+1;
    window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    window.alpha=0; window.userInteractionEnabled=NO;
    page.automaticWindow=window; SGHostedAutomaticAuth=page;
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:page];
    nav.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    window.rootViewController=nav; window.hidden=NO;
    [nav loadViewIfNeeded]; [page loadViewIfNeeded];
    [window layoutIfNeeded];
    __weak SGHostedAuthController *weak=page;
    page.backgroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weak finishAutomatic:SGHostedAutomaticAuthCancelled]; });
    }];
    // Bound silent work without interrupting a visible challenge the user is answering.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,90*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        SGHostedAuthController *current=weak;
        if (!current.interactionShown) [current finishAutomatic:SGHostedAutomaticAuthFailed];
    });
    return YES;
}
