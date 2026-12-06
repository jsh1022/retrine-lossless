#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "Shared/Navigation/TabIcons.h"

@interface FixturePrivateImage : UIImage
@end
@implementation FixturePrivateImage
- (UIImage *)imageByApplyingSymbolConfiguration:(UIImageSymbolConfiguration *)configuration { return nil; }
- (UIImage *)imageWithRenderingMode:(UIImageRenderingMode)mode {
    return [[UIImage systemImageNamed:@"headphones"] imageWithRenderingMode:mode];
}
@end
static UIImage *fixtureImage(NSString *name) {
    return [name isEqual:@"fixture.private.device"] ? [FixturePrivateImage new] : SGSymbolImage(name);
}

static NSMutableArray<void (^)(id)> *replies;
static NSString *port;
@interface FixtureSession : NSObject
@end
@implementation FixtureSession
+ (instancetype)sharedInstance { return [self new]; }
- (instancetype)currentRoute { return self; }
- (NSArray<AVAudioSessionPortDescription *> *)outputs { return @[(id)self]; }
- (NSString *)portType { return port; }
- (NSString *)UID { return port; }
@end
@interface FixtureRouting : NSObject
@end
@implementation FixtureRouting
+ (void)getActiveRouteWithCompletion:(void (^)(id))reply { [replies addObject:[reply copy]]; }
+ (NSString *)_symbolNameForRoute:(NSString *)route { return route; }
@end
static Class fixtureClass(NSString *name) {
    return [name isEqual:@"MPAVRoutingController"] ? FixtureRouting.class : NSClassFromString(name);
}
#define AVAudioSession FixtureSession
#define NSClassFromString fixtureClass
#define SGSymbolImage fixtureImage
#import "PlayerFooter.gen.m"
#undef SGSymbolImage
#undef NSClassFromString
#undef AVAudioSession
#define SGR_ROUTE_CHECK 1
#import "footer-disc-check.m"

@interface FixtureService : NSObject
@property BOOL remote;
@property NSUInteger deviceType;
@end
@implementation FixtureService
- (BOOL)isPlayingRemotely { return self.remote; }
- (id)activeConnectEntity { return self; }
@end
@interface _TtC22Connect_AggregatorImpl24ConnectAggregatorService : NSObject
@property id service;
@property (copy) dispatch_block_t insideLookup;
@end
@implementation _TtC22Connect_AggregatorImpl24ConnectAggregatorService
- (id)provideConnectAggregatorLegacyAPI {
    id service = self.service;
    if (self.insideLookup) self.insideLookup();
    return service;
}
@end
@interface _TtC18Connect_VolumeImpl21AggregatorEventSource : NSObject
@end
@implementation _TtC18Connect_VolumeImpl21AggregatorEventSource
- (void)aggregator:(id)aggregator didUpdateActiveConnectEntity:(id)entity {}
@end

static void drain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done && end.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:end];
    HARNESS_CHECK(done);
}
static void changed(NSString *notification) {
    [NSNotificationCenter.defaultCenter postNotificationName:notification object:nil];
    drain();
}

static void runChecks(UIWindow *window) {
    @autoreleasepool {
        replies = [NSMutableArray array];
        FixtureService *service = [FixtureService new];
        service.deviceType = 1;
        _TtC22Connect_AggregatorImpl24ConnectAggregatorService *provider = [_TtC22Connect_AggregatorImpl24ConnectAggregatorService new];
        provider.service = service;
        [provider provideConnectAggregatorLegacyAPI];
        _TtC18Connect_VolumeImpl21AggregatorEventSource *events = [_TtC18Connect_VolumeImpl21AggregatorEventSource new];
        UIView *routeHost = [UIView new];
        SGRPlayerLyricsGlyphIn(routeHost);
        port = AVAudioSessionPortAirPlay;
        [window addSubview:routeHost];
        drain();
        HARNESS_CHECK(replies.count == 1);
        UIImageView *source = [[UIImageView alloc] initWithFrame:CGRectMake(0,0,19,19)];
        source.tintColor = UIColor.greenColor;
        source.image = [[UIImage systemImageNamed:@"speaker.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIView *host = [UIView new];
        [window addSubview:host];
        [host addSubview:source];
        for (int i = 0; i < 4; ++i) SGRPlayerConnectGlyphIn(host, host);
        drain();
        HARNESS_CHECK(replies.count == 1);
        SGRGlyphView *glyph = shownStandIn(source);
        HARNESS_CHECK([glyph.symbol isEqual:@"airplayaudio"] && glyph.image);
        changed(AVAudioSessionRouteChangeNotification);
        HARNESS_CHECK(replies.count == 2);
        replies[1](@"homepod.fill");
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        replies[0](@"headphones");
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        [routeHost removeFromSuperview];
        [window addSubview:routeHost];
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        service.remote = YES;
        changed(SGPlayerPlaybackLocationDidChangeNotification);
        HARNESS_CHECK([glyph.symbol isEqual:@"laptopcomputer"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        service.deviceType = 5;
        [events aggregator:service didUpdateActiveConnectEntity:service];
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"]);
        source.tintColor = UIColor.whiteColor;
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate);
        source.tintColor = UIColor.greenColor;
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        sg_litDevice = NO;
        SGRPlayerRefreshConnect();
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate &&
                      [glyph.tintColor isEqual:footerRest(glyph)]);
        sg_litDevice = YES;
        SGRPlayerRefreshConnect();
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        dispatch_group_t posted = dispatch_group_create();
        dispatch_semaphore_t entered = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
        provider.insideLookup = ^{
            if (NSThread.isMainThread) return;
            dispatch_semaphore_signal(entered);
            HARNESS_CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        };
        dispatch_group_async(posted, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            [provider provideConnectAggregatorLegacyAPI];
            [events aggregator:service didUpdateActiveConnectEntity:service];
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        FixtureService *replacement = [FixtureService new];
        replacement.remote = YES;
        replacement.deviceType = 2;
        provider.service = replacement;
        [provider provideConnectAggregatorLegacyAPI];
        dispatch_semaphore_signal(release);
        HARNESS_CHECK(!dispatch_group_wait(posted, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        drain();
        HARNESS_CHECK(SGRRemoteConnectEntity() == replacement && [glyph.symbol isEqual:@"ipad"]);
        [routeHost removeFromSuperview];
        replacement.remote = NO;
        port = AVAudioSessionPortBuiltInSpeaker;
        [window addSubview:routeHost];
        drain();
        replies[2](@"headphones");
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"airplayaudio"] && glyph.image);
        port = AVAudioSessionPortHeadphones;
        changed(AVAudioSessionRouteChangeNotification);
        replies.lastObject(@"no.such.route.symbol");
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"headphones"] && glyph.image);
        changed(AVAudioSessionRouteChangeNotification);
        replies.lastObject(@"fixture.private.device");
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"fixture.private.device"] && glyph.image);

        sg_musicIcons = NO;
        SGRGlyphButton *lyrics = SGRPlayerLyricsGlyphIn(host);
        SGRPlayerLyricsChanged();
        SPTEncoreIconView *encore = (id)lyrics.subviews.lastObject;
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quote"]);
        sg_lyricsOpen = YES;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quoteActive"]);
        UIView *djHost = [UIView new];
        [window addSubview:djHost];
        SGRGlyphButton *dj = SGRPlayerLyricsGlyphIn(djHost);
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[dj.subviews.lastObject valueForKey:@"icon"] isEqual:@"quoteActive"]);
        [djHost removeFromSuperview];
        sg_lyricsOpen = NO;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quote"]);
        HARNESS_CHECK(lyrics.subviews.firstObject.alpha == 0);
        sg_quoteAvailable = NO;
        UIView *missingHost = [UIView new];
        [window addSubview:missingHost];
        SGRGlyphButton *missing = SGRPlayerLyricsGlyphIn(missingHost);
        HARNESS_CHECK(!missing.glyph.hidden && [missing.glyph.symbol isEqual:@"quote.bubble"]);
        sg_lyricsOpen = YES;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK(!lyrics.glyph.hidden && [lyrics.glyph.symbol isEqual:@"quote.bubble.fill"] && !encore.superview);
        sg_lyricsOpen = NO;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK(!lyrics.glyph.hidden && [lyrics.glyph.symbol isEqual:@"quote.bubble"]);
        puts("PASS route ordering, close/reopen, display color, Encore states, DJ handoff and missing icon");
        exit(0);
    }
}

@interface RouteApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation RouteApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0,0,200,200)];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { runChecks(self.window); }];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(RouteApp.class)); }
}
