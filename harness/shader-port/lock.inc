#import "Shared/ShaderPort/SGPortCards.h"
#import "Shared/Player/SpeedPitch.h"

extern BOOL harnessPlaying;
extern double harnessRate;
extern int64_t cardDeadline;
extern __weak dispatch_source_t cardTimer;
extern void (^cardSnapshot)(UIImage *, NSError *);
extern NSString *cardText, *cardCSS;
extern NSBundle *cardBundle;
extern UIImage *overBudget;

static void deliverCard(UIImage *picture) {
    HARNESS_AWAIT(cardSnapshot != nil);
    void (^reply)(UIImage *, NSError *) = cardSnapshot;
    cardSnapshot = nil;
    reply(picture, picture ? nil : [NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
}

static SGShaderPortFeed *liveFeed, *encoding;
static void (^finishMovie)(NSURL *);
void checkSurfaces(void);
void SGShaderPortCancelLockClip(void) { finishMovie = nil; }
void SGShaderPortLockClip(SGPortShader *shader, SGShaderPortFeed *feed, void (^done)(NSURL *)) {
    encoding = feed;
    finishMovie = done;
}
BOOL SGKaraokeLooking(NSString *trackID) { return NO; }
BOOL SGLyricsClipWriteStillBackdrop(NSURL *file, CGImageRef backdrop, CGSize size, int32_t fps,
                                     int32_t bitRate, BOOL (^current)(void)) {
    HARNESS_CHECK(size.width == 960 && size.height == 1280 && fps == 15 && bitRate == 8000000);
    return recordClip(file, @"card", nil, current) && writeFrame(file, backdrop);
}

static void publishMovie(NSString *file) {
    HARNESS_CHECK(finishMovie);
    void (^done)(NSURL *) = finishMovie;
    finishMovie = nil;
    done([cacheRoot URLByAppendingPathComponent:file]);
    finishPoster();
    drainMain();
}

static void palette(NSString *uri) {
    liveFeed.trackURI = uri;
    liveFeed.artwork = blue;
    liveFeed.color0 = UIColor.blueColor;
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortPaletteReadyNotification object:uri];
    drainMain();
}

void cloverChecks(void) {
    supported = @[MPNowPlayingInfoProperty3x4AnimatedArtwork];
    blue = image(UIColor.blueColor);
    liveFeed = SGShaderPortCurrentFeed();
    liveFeed.trackURI = @"prior";
    liveFeed.labels = @[@"Wrong", @"Old Artist"];
    liveFeed.artwork = image(UIColor.redColor);
    track(@"current", SGLockArtworkOff, nil, @[lineOf(@"Hello", 0, 4000)]);
    nativeInfo(nil);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:YES forKey:SGKeyShaderPort];
    checkSurfaces();
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:prism");
    drainMain();
    HARNESS_CHECK([encoding.labels.firstObject isEqual:@"Song"] && [encoding.labels[1] isEqual:@"Artist"]);
    HARNESS_CHECK(!encoding.artwork && finishMovie);
    void (^stale)(NSURL *) = finishMovie;
    palette(@"current");
    HARNESS_CHECK(encoding.artwork == blue && encoding.color0);
    stale([cacheRoot URLByAppendingPathComponent:@"stale.mp4"]);
    publishMovie(@"current.mp4");
    HARNESS_CHECK(artwork() && [harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Artist"]);
    state = harnessState(@"intermediate", @"Song");
    report();
    HARNESS_CHECK(!artwork() && SGShaderPortLockOverride() && finishMovie);
    finishMovie(nil);
    HARNESS_CHECK(!SGShaderPortLockOverride());
    state = harnessState(@"current", @"Song");
    report();
    publishMovie(@"again.mp4");

    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    center.nowPlayingInfo = @{MPMediaItemPropertyTitle:@"Next", MPMediaItemPropertyArtist:@"Artist",
        MPNowPlayingInfoPropertyElapsedPlaybackTime:@0, MPNowPlayingInfoPropertyPlaybackRate:@0};
    [defaults setBool:NO forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    HARNESS_CHECK([harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Artist"] && !artwork());
    state = harnessState(@"next", @"Next");
    report();
    HARNESS_CHECK([harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Hello"]);

    [defaults setBool:YES forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    drainMain();
    HARNESS_CHECK([encoding.labels.firstObject isEqual:@"Next"] && !encoding.artwork);
    publishMovie(@"empty.mp4");
    id initial = artwork();
    HARNESS_CHECK(initial);
    palette(@"next");
    HARNESS_CHECK(encoding.artwork == blue);
    publishMovie(@"with-cover.mp4");
    HARNESS_CHECK(artwork() && artwork() != initial);
    palette(@"next");
    HARNESS_CHECK(!finishMovie);
    NSURL *bundle = [cacheRoot URLByAppendingPathComponent:@"Fonts.bundle"];
    NSURL *fonts = [bundle URLByAppendingPathComponent:@"CloverShaders/Fonts"];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:fonts withIntermediateDirectories:YES attributes:nil error:nil]);
    cardBundle = [NSBundle bundleWithURL:bundle];
    for (NSString *file in @[@"spacemono-regular.ttf", @"spacemono-bold.ttf", @"spacemono-italic.ttf"])
        HARNESS_CHECK([file writeToURL:[fonts URLByAppendingPathComponent:file] atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    SGShaderPortLockPick().lockStyle = @{@"css":@"body{color:white;}", @"fonts":@[@"Space Mono"]};
    harnessPlaying = YES;
    track(@"card", SGLockArtworkOff, nil, @[lineOf(@"First", 0, 10000), lineOf(@"Second", 10000, 20000)]);
    nativeInfo(nil);
    HARNESS_AWAIT(cardSnapshot != nil);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:400;font-style:normal"]);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:700;font-style:normal"]);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:100 900;font-style:italic"]);
    HARNESS_CHECK(SGShaderPortLockOverride());
    int64_t normal = cardDeadline;
    harnessRate = 2;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
    drainMain();
    HARNESS_CHECK(normal > 0 && cardDeadline == normal/2);
    deliverCard(blue);
    HARNESS_AWAIT(artwork());
    position = 10000;
    report();
    deliverCard(nil);
    HARNESS_CHECK(!artwork() && !SGShaderPortLockOverride() && !SGPortCardGeneration());
    report();
    deliverCard(blue);
    HARNESS_AWAIT(artwork());
    id first = artwork();
    heldClip = @"card";
    clipEntered = dispatch_semaphore_create(0);
    clipRelease = dispatch_semaphore_create(0);
    position = 0;
    report();
    HARNESS_AWAIT(cardSnapshot != nil);
    if (!cardText.length) deliverCard(blue);
    HARNESS_AWAIT(cardSnapshot != nil);
    HARNESS_CHECK([cardText isEqual:@"First"]);
    deliverCard(image(UIColor.orangeColor));
    HARNESS_AWAIT(!dispatch_semaphore_wait(clipEntered, DISPATCH_TIME_NOW));
    NSString *cueGeneration = SGPortCardGeneration();
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(cueGeneration && [SGPortCardGeneration() isEqual:cueGeneration]);
    HARNESS_CHECK(cardTimer && !dispatch_source_testcancel(cardTimer));
    dispatch_semaphore_signal(clipRelease);
    HARNESS_AWAIT(artwork() && artwork() != first);
    id locked = artwork();
    position = 10000;
    report();
    HARNESS_AWAIT(artwork() && artwork() != locked);
    HARNESS_CHECK([SGPortCardGeneration() isEqual:cueGeneration]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    SGPortCardsReset();
    position = 0;
    report();
    deliverCard(image(UIColor.orangeColor));
    HARNESS_AWAIT(artwork());
    position = 10000;
    report();
    overBudget = image(UIColor.greenColor);
    deliverCard(overBudget);
    HARNESS_AWAIT(!artwork() && !SGShaderPortLockOverride());
    position = 0;
    report();
    HARNESS_AWAIT(artwork() && SGShaderPortLockOverride());
    harnessPlaying = NO;
    harnessRate = 1;
    [defaults setBool:NO forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    HARNESS_CHECK(!artwork() && [harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"First"]);
    [NSFileManager.defaultManager removeItemAtURL:cacheRoot error:nil];
    NSLog(@"Delayed artwork during and after encoding, same-artist handoff and native lyric restoration passed");
}
