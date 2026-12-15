#import <objc/runtime.h>
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "../shared/bars-player.h"
#import "../harness-fail.h"

NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"FixtureArtwork";
static NSString *owner;
static UIImage *image;
static NSMutableArray *pending;

UIImage *SGRNowPlayingArtwork(NSString **track, NSString **identity) {
    if (track) *track = owner;
    if (identity) *identity = owner;
    return image;
}

static void deliver(NSString *uri) {
    owner = uri;
    image = [UIImage new];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
}

static void capture(id self, SEL cmd, UIImage *art, UIColor *surface, BOOL strong, void (^callback)(UIColor *)) {
    [pending addObject:[callback copy]];
}

void CheckPlayingColour(void (^expect)(UIColor *), void (^scroll)(void)) {
    pending = [NSMutableArray array];
    method_setImplementation(class_getClassMethod(SGRPalette.class, @selector(tintForImage:surface:strong:completion:)), (IMP)capture);
    expect(nil);
    SGRFixturePlayingTrack(@"a");
    expect(nil);
    [SGPlayerState() setValue:@YES forKey:@"isPaused"];
    [SGPlayerState() setValue:@NO forKey:@"isPlaying"];
    deliver(@"a");
    HARNESS_CHECK(pending.count == 1);
    ((void (^)(UIColor *))pending[0])(UIColor.redColor);
    expect(UIColor.redColor);
    deliver(@"a");
    HARNESS_CHECK(pending.count == 2);
    SGRFixturePlayingTrack(@"b");
    expect(nil);
    deliver(@"b");
    HARNESS_CHECK(pending.count == 3);
    ((void (^)(UIColor *))pending[2])(UIColor.blueColor);
    ((void (^)(UIColor *))pending[1])(UIColor.redColor);
    expect(UIColor.blueColor);
    for (int i = 0; i < 10; i++) scroll();
    HARNESS_CHECK(pending.count == 3);
    deliver(@"b");
    HARNESS_CHECK(pending.count == 4);
    ((void (^)(UIColor *))pending[3])(nil);
    expect(nil);
    deliver(@"b");
    HARNESS_CHECK(pending.count == 5);
    ((void (^)(UIColor *))pending[4])(UIColor.greenColor);
    expect(UIColor.greenColor);
    SGRFixturePlayingTrack(nil);
    expect(nil);
}

void CheckRetainedHomeColour(void (^show)(BOOL second), void (^expect)(UIColor *)) {
    NSUInteger before = pending.count;
    show(NO);
    SGRFixturePlayingTrack(@"return");
    deliver(@"return");
    HARNESS_CHECK(pending.count == before + 1);
    ((void (^)(UIColor *))pending.lastObject)(UIColor.redColor);
    expect(UIColor.redColor);
    show(YES);
    expect(UIColor.redColor);
    deliver(@"return");
    HARNESS_CHECK(pending.count == before + 2);
    ((void (^)(UIColor *))pending.lastObject)(UIColor.blueColor);
    expect(UIColor.blueColor);
    show(NO);
    expect(UIColor.blueColor);
    SGRFixturePlayingTrack(nil);
    expect(nil);
    HARNESS_CHECK(pending.count == before + 2);
}
