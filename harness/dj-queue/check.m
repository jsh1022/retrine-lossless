#import "../harness-fail.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/Player/DJPick.x"
static BOOL remotePlayback, localOutput;
static double clockOffset;
static CFTimeInterval fixtureNow(void) { return CACurrentMediaTime()+clockOffset; }
@interface DJHarnessApp : NSObject
@property UIApplicationState applicationState;
@end
@implementation DJHarnessApp
@end
static DJHarnessApp *djApp;
@interface UIApplication (DJFixture)
+ (id)djFixtureApplication;
@end
@implementation UIApplication (DJFixture)
+ (id)djFixtureApplication { return djApp; }
@end
#define CACurrentMediaTime fixtureNow
#define SGPlayerPlaybackIsRemote() remotePlayback
#define sharedApplication djFixtureApplication
#import "DJQueue.gen.m"
#undef sharedApplication
#undef SGPlayerPlaybackIsRemote
#undef CACurrentMediaTime
#import "Shared/Player/DJArtworkIdentity.h"

static BOOL requestMode, redesigned;
static NSUInteger notices, muteToken, activeMute;
BOOL SGEnabled(NSString *key) { return YES; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return requestMode ? 1 : fallback; }
BOOL SGRedesignedUI(void) { return redesigned; }
BOOL SGNativeUI(void) { return !redesigned; }
BOOL SGRHomeLook(void) { return NO; }
const CGFloat SGRHomeTileRadius = 14, SGRRadiusCover = 8;
NSString *SGL(NSString *key, NSString *english) { return @"한국어"; }
void SGRequireClasses(NSArray *names) {}
AudioUnit SGPlayerMusicOutput(void) { return localOutput ? (AudioUnit)1 : NULL; }
BOOL SGPlayerSpeedAllowed(void) { return localOutput; }
uint64_t SGPlayerArmDJMute(NSTimeInterval seconds) { HARNESS_CHECK(localOutput && !remotePlayback); return activeMute = ++muteToken; }
void SGPlayerEndDJMute(uint64_t token) { if (token == activeMute) activeMute = 0; }

@implementation SGAlbumQueueNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol { notices++; }
@end

@implementation SPTPlayerTrack
- (id)copyWithZone:(NSZone *)zone {
    SPTPlayerTrack *copy = [SPTPlayerTrack new];
    for (NSString *key in @[@"URI",@"UID",@"metadata",@"provider",@"trackTitle"]) [copy setValue:[self valueForKey:key] forKey:key];
    return copy;
}
@end
@interface SPTPlayerState (Fixture) <NSCopying>
@end
@implementation SPTPlayerState
- (NSArray *)signals { return @[@"prompt"]; }
@end
@implementation SPTPlayerState (Fixture)
- (id)copyWithZone:(NSZone *)zone {
    SPTPlayerState *copy = [SPTPlayerState new];
    for (NSString *key in @[@"track",@"contextURI",@"future",@"timestamp"]) [copy setValue:[self valueForKey:key] forKey:key];
    return copy;
}
@end
@interface SPTEsperantoPlayer : NSObject
- (id)skipToPreviousTrackWithOptions:(id)o track:(id)t loggingParams:(id)p;
- (id)pause:(id)options;
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params;
@end
@implementation SPTEsperantoPlayer
- (id)skipToPreviousTrackWithOptions:(id)o track:(id)t loggingParams:(id)p { return @YES; }
- (id)pause:(id)options { return @"original pause"; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params { return @"original next"; }
@end
@interface DJSource : SPTEsperantoPlayer
@property SPTPlayerState *state;
@property NSUInteger jumps, prompts, writes, pauses, reads, adds;
@property(copy) dispatch_block_t onJump;
@property BOOL rejectWrite;
@property SPTPlayerTrack *jumpTarget;
@property(copy) void (^fetch)(void (^)(id));
@property id physicalQueue;
@property SPTPlayerTrack *requested;
@end
@implementation DJSource
- (void)fetchQueue:(void (^)(id))reply on:(dispatch_queue_t)on { self.reads++; if (self.fetch) self.fetch(reply); else reply(self.physicalQueue); }
- (id)setQueue:(id)q options:(id)o loggingParams:(id)p { self.writes++; if (!self.rejectWrite) self.physicalQueue = q; return @YES; }
- (id)queueTrack:(SPTPlayerTrack *)track { self.adds++; self.requested = track; return @YES; }
- (id)signal:(NSString *)signal parameters:(NSString *)payload options:(id)options loggingParams:(id)params {
    NSArray *fields = SGPBParse([[NSData alloc] initWithBase64EncodedString:payload options:0]);
    HARNESS_CHECK([signal isEqual:@"prompt"] && [SGPBText(SGPBFirst(fields,1)) isEqual:@"Surprise me with a new mix based on my taste."] &&
                  SGPBFirst(fields,2).varint == 3);
    self.prompts++;
    return @YES;
}
- (id)pause:(id)options { self.pauses++; return [super pause:options]; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track { self.jumpTarget = track; self.jumps++; if (self.onJump) self.onJump(); return @YES; }
- (id)skipToNextTrackWithOptions:(id)options { return [self skipToNextTrackWithOptions:options track:nil]; }
@end
@interface _TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation : NSObject
@property SPTPlayerState *shown;
@property (copy) dispatch_block_t onShow;
@property NSUInteger displays;
@property BOOL storeAfterCallback;
- (void)player:(id)player stateDidChange:(SPTPlayerState *)state;
@end
@implementation _TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation
- (void)player:(id)p stateDidChange:(SPTPlayerState *)state {
    self.shown = state;
    self.displays++;
    if (self.onShow) self.onShow();
    if (self.storeAfterCallback) self.shown = state;
}
@end
static _TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation *platform;
static DJSource *source;
static SPTPlayerTrack *song(NSString *uid, NSString *uri) {
    SPTPlayerTrack *t = [SPTPlayerTrack new];
    [t setValue:uid forKey:@"UID"];
    [t setValue:uri forKey:@"URI"];
    [t setValue:@"context" forKey:@"provider"];
    [t setValue:uid forKey:@"trackTitle"];
    [t setValue:@{@"page_instance_id":@"page1"} forKey:@"metadata"];
    return t;
}
static SPTPlayerState *snapshot(NSString *context) {
    SPTPlayerState *s = [SPTPlayerState new];
    [s setValue:context forKey:@"contextURI"];
    [s setValue:song(@"cur",@"spotify:track:current") forKey:@"track"];
    [s setValue:@[song(@"a",@"spotify:track:repeat"),song(@"b",@"spotify:track:repeat"),song(@"c",@"spotify:track:third")] forKey:@"future"];
    [s setValue:NSDate.date forKey:@"timestamp"];
    return s;
}
static void send(SPTPlayerState *s) {
    source.state = s;
    [platform player:source stateDidChange:s];
}
static void drain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done && end.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.005,false);
    HARNESS_CHECK(done);
}
@interface RawObserver : NSObject <SGPlayerStateObserver>
@property SPTPlayerState *raw;
@property NSUInteger reports;
@end
@implementation RawObserver
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state { self.raw = state; self.reports++; }
@end
static void platformChecks(void) {
    RawObserver *observer = [RawObserver new];
    SGAddPlayerStateObserver(observer);
    SPTPlayerState *s = snapshot(@"spotify:playlist:regular");
    [s.track setValue:@{@"segment":@"1",@"page_instance_id":@"A"} forKey:@"metadata"];
    send(s); drain();
    HARNESS_CHECK(platform.shown != s && observer.raw == s);
    SPTPlayerState *ordinary = snapshot(@"spotify:playlist:regular");
    send(ordinary); drain();
    HARNESS_CHECK(platform.shown == ordinary && observer.reports == 2);
    DJSource *replacement = [DJSource new];
    replacement.state = snapshot(@"spotify:album:replacement");
    platform.onShow = ^{
        platform.onShow = nil;
        [platform player:replacement stateDidChange:replacement.state];
    };
    send(snapshot(@"spotify:album:outer"));
    HARNESS_CHECK(observer.raw == replacement.state && SGPublishedPlayer() == (id)replacement);
    drain();
    HARNESS_CHECK(platform.shown == replacement.state);
}

@interface DJQueueSnapshot : NSObject <NSCopying>
@property NSArray *nextTracks;
@property NSString *revision;
@property SPTPlayerTrack *track;
@end
@implementation DJQueueSnapshot
- (id)copyWithZone:(NSZone *)zone {
    DJQueueSnapshot *copy = [DJQueueSnapshot new]; copy.nextTracks = self.nextTracks; copy.track = self.track; copy.revision = self.revision; return copy;
}
@end

@interface ESPOptionalInt64 : NSObject
@property int64_t value;
@end
@implementation ESPOptionalInt64
@end
@interface ESPGetStateRequest : NSObject
@property NSString *contextURI;
@property ESPOptionalInt64 *nextTracksCap, *prevTracksCap;
@end
@implementation ESPGetStateRequest
@end
@interface ESPContextPlayerClientImpl : NSObject
- (void)getState:(ESPGetStateRequest *)request onResponse:(void (^)(ESPGetStateRequest *))response;
@end
@implementation ESPContextPlayerClientImpl
- (void)getState:(ESPGetStateRequest *)request onResponse:(void (^)(ESPGetStateRequest *))response { response(request); }
@end
@interface _TtC14Queue_ViewImpl19QueueViewController : UIViewController
@property NSUInteger nativeSwipes, nativeTargets, nativeTaps;
@property BOOL firstSelected, removedFirst;
@property NSMutableSet *nativeSelection;
@property NSString *tappedUID;
@property NSIndexPath *adjusted;
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path;
- (void)noop:(id)sender;
- (void)onSwipePanGestureWithGesture:(UIPanGestureRecognizer *)pan;
@end
@implementation _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; self.firstSelected = NO; [self.nativeSelection removeAllObjects]; }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    self.nativeTaps++; self.tappedUID = displayUID(table,path);
    if (!queueInEdit(self.view) || !self.tappedUID) return;
    if (!self.nativeSelection) self.nativeSelection = [NSMutableSet set];
    if ([self.nativeSelection containsObject:self.tappedUID]) [self.nativeSelection removeObject:self.tappedUID];
    else [self.nativeSelection addObject:self.tappedUID];
    if (!path.row) self.firstSelected = [self.nativeSelection containsObject:self.tappedUID];
}
- (void)tableView:(UITableView *)table didDeselectRowAtIndexPath:(NSIndexPath *)path {
    [self.nativeSelection removeObject:displayUID(table,path)]; if (!path.row) self.firstSelected = NO;
}
- (void)noop:(id)sender {
    self.removedFirst = self.firstSelected;
    if (!self.nativeSelection.count || ![[sender accessibilityIdentifier] isEqual:@"queue-edit-toolbar-remove"]) return;
    DJQueueSnapshot *q = [source.physicalQueue copy]; NSMutableArray *remain = [q.nextTracks mutableCopy];
    for (SPTPlayerTrack *t in q.nextTracks) if ([self.nativeSelection containsObject:t.UID]) [remain removeObject:t];
    q.nextTracks = remain; [source setQueue:q options:nil loggingParams:nil]; [self.nativeSelection removeAllObjects];
}
- (NSIndexPath *)tableView:(UITableView *)table targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { self.nativeTargets++; return self.adjusted ?: to; }
- (void)onSwipePanGestureWithGesture:(UIPanGestureRecognizer *)pan { if (pan.state == UIGestureRecognizerStateEnded) self.nativeSwipes++; }
@end
@interface _TtC14Queue_ViewImpl19QueueViewController (Lift)
- (void)tableView:(UITableView *)table didDeselectRowAtIndexPath:(NSIndexPath *)path;
- (void)tableView:(UITableView *)table willBeginReorderingRowAtIndexPath:(NSIndexPath *)path;
- (void)tableView:(UITableView *)table didCancelReorderingRowAtIndexPath:(NSIndexPath *)path;
- (void)tableView:(UITableView *)table didEndReorderingRowAtIndexPath:(NSIndexPath *)path;
@end
@protocol DJFixtureSource <UITableViewDataSource>
@property(readonly) NSUInteger nativeMoves, permissions;
@end
@interface SGDJFixture : NSObject
+ (id<DJFixtureSource>)sourceFor:(UITableView *)table;
+ (void)show:(NSArray *)ids on:(id)source;
@end
static id<DJFixtureSource> dataSource;
@interface DJReader : NSObject <SGQueueReader>
@property(copy) dispatch_block_t onRows;
@property(copy) void (^deferBuild)(dispatch_block_t);
@property NSArray *rows;
@property BOOL async;
@end
@implementation DJReader
- (void)player:(id)p queueDidChange:(DJQueueSnapshot *)q {
    deliverQueue(self,p,q,^(id receiver,id player,id shown) {
        DJReader *reader = receiver;
        id destination = dataSource;
        dispatch_block_t build = ^{
            NSArray *models = [shown nextTracks]; reader.rows = models;
            if (reader.onRows) reader.onRows();
            dispatch_block_t apply = ^{ if (destination) [SGDJFixture show:[models valueForKey:@"UID"] on:destination]; };
            if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
        };
        if (self.deferBuild) self.deferBuild(build);
        else if (self.async || !NSThread.isMainThread) dispatch_async(dispatch_get_main_queue(),build); else build();
    });
}
@end
static DJReader *reader;
static DJQueueSnapshot *queue;
static void attach(UITableView *table) {
    dataSource = [SGDJFixture sourceFor:table];
    [SGDJFixture show:[reader.rows valueForKey:@"UID"] ?: @[] on:dataSource];
}
static NSIndexPath *row(NSInteger i) { return [NSIndexPath indexPathForRow:i inSection:0]; }
static NSUInteger objcAppends;
static void countObjCAppends(void) {
    SEL append = @selector(appendItemsWithIdentifiers:), section = @selector(appendItemsWithIdentifiers:intoSectionWithIdentifier:);
    Method one = class_getInstanceMethod(NSDiffableDataSourceSnapshot.class,append);
    Method two = class_getInstanceMethod(NSDiffableDataSourceSnapshot.class,section);
    IMP orig = method_getImplementation(one), origSection = method_getImplementation(two);
    method_setImplementation(one,imp_implementationWithBlock(^(id receiver,id items){
        objcAppends++; ((void (*)(id,SEL,id))orig)(receiver,append,items);
    }));
    method_setImplementation(two,imp_implementationWithBlock(^(id receiver,id items,id key){
        objcAppends++; ((void (*)(id,SEL,id,id))origSection)(receiver,section,items,key);
    }));
}
static NSArray *rows(void) {
    [reader player:source queueDidChange:queue];
    if (reader.async) drain();
    return [reader.rows valueForKey:@"UID"];
}
static void enter(void) {
    queue.revision = @"r1";
    send(snapshot(SGDJContextURI));
    queue.track = source.state.track;
    source.physicalQueue = queue;
    (void)rows();
}

static void copyChecks(NSString *scenario) {
    enter();
    sWrapper = source;
    SPTPlayerTrack *original = source.state.future[1];
    HARNESS_CHECK(arrangeByDrag(reader.rows,1,0)); (void)rows();
    queueAhead();
    HARNESS_CHECK([source.requested.UID isEqual:original.UID]);
    SPTPlayerTrack *manual = song(@"qmanual",SGURIString(original.URI));
    SPTPlayerTrack *ours = [source.requested copy];
    [ours setValue:@"qowned" forKey:@"UID"];
    if ([scenario isEqual:@"copies-duplicate"]) {
        SPTPlayerTrack *duplicate = [ours copy]; [duplicate setValue:@"qdup" forKey:@"UID"];
        queue.nextTracks = @[ours,duplicate];
        [source.state setValue:queue.nextTracks forKey:@"future"]; send(source.state);
        HARNESS_CHECK(([rows() isEqual:@[@"qowned",@"qdup",@"b",@"a",@"c"]]));
        queue.nextTracks = @[]; [source.state setValue:@[original] forKey:@"future"]; send(source.state);
        source.requested = nil;
        HARNESS_CHECK(!advanceTo(song(@"else",@"spotify:track:else"),NO) && !source.requested && !source.writes);
        return;
    }
    if ([scenario isEqual:@"copies-stripped"]) [ours setValue:@{} forKey:@"metadata"];
    send(snapshot(@"spotify:album:outside"));
    HARNESS_CHECK(!source.writes);
    queue.track = source.state.track; queue.revision = @"r2"; queue.nextTracks = @[manual,ours];
    __block void (^pending)(id);
    source.fetch = ^(void (^reply)(id)){ pending = [reply copy]; };
    (void)rows();
    DJQueueSnapshot *stale = [queue copy];
    queue.revision = @"r3";
    SPTPlayerTrack *added = song(@"qadded",@"spotify:track:fresh");
    queue.nextTracks = @[manual,added,ours]; (void)rows();
    source.fetch = nil; pending(stale);
    NSArray *expected = [scenario isEqual:@"copies-stripped"] ? @[manual,added,ours] : @[manual,added];
    HARNESS_CHECK([[source.physicalQueue nextTracks] isEqual:expected] && source.writes == (expected.count == 2));
}

static void restoredCopy(BOOL matches) {
    NSDictionary *saved = @{@"context":SGDJContextURI,@"currentUID":@"cur",@"currentURI":@"spotify:track:current",
        @"savedAt":@(NSDate.date.timeIntervalSince1970),@"ordered":@NO,@"order":@[],@"hidden":@[],@"played":@[],@"voiced":@[],
        @"copies":@{@"qprepared":@{@"uri":@"spotify:track:expected",@"uid":@"orig"}},@"aheadUID":@"qprepared"};
    [NSUserDefaults.standardUserDefaults setObject:saved forKey:SGKeyDJQueueSession];
    SPTPlayerState *s = snapshot(SGDJContextURI);
    SPTPlayerTrack *q = song(@"qprepared",matches ? @"spotify:track:expected" : @"spotify:track:unrelated");
    queue.track = s.track; queue.nextTracks = @[q]; source.physicalQueue = queue;
    [s setValue:[@[q] arrayByAddingObjectsFromArray:s.future] forKey:@"future"];
    send(s); (void)rows(); queueAhead();
    HARNESS_CHECK([[source.physicalQueue nextTracks] isEqual:@[q]] && [rows().firstObject isEqual:@"qprepared"]);
}

static void handChecks(NSString *scenario) {
    NSString *file = [NSProcessInfo.processInfo.environment[@"CFFIXED_USER_HOME"] stringByAppendingPathComponent:@"hand.plist"];
    BOOL relaunch = [scenario isEqual:@"hand-relaunch"];
    SPTPlayerTrack *q = song(@"qmanual",@"spotify:track:repeat"), *q2 = song(@"qsecond",@"spotify:track:repeat");
    if (relaunch) {
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:file];
        [NSUserDefaults.standardUserDefaults setObject:disk[@"session"] forKey:SGKeyDJQueueSession];
        HARNESS_CHECK(([disk[@"core"] isEqual:@[@"qmanual",@"qsecond"]]));
    }
    queue.nextTracks = @[q,q2];
    enter();
    HARNESS_CHECK(([rows() isEqual:@[@"qmanual",@"qsecond",@"a",@"b",@"c"]]));
    if (relaunch) return;
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    [vc setView:table]; [vc viewDidAppear:NO];
    for (int i=0;i<2;i++) {
        NSIndexPath *from = [NSIndexPath indexPathForRow:i?2:0 inSection:0], *to = [NSIndexPath indexPathForRow:i?0:2 inSection:0];
        [vc tableView:table willBeginReorderingRowAtIndexPath:from];
        HARNESS_CHECK([[vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to] isEqual:from]);
        [dataSource tableView:table moveRowAtIndexPath:from toIndexPath:to];
    }
    HARNESS_CHECK(!source.writes && !source.jumps && !dataSource.nativeMoves && !source.requested);
    NSDictionary *disk = @{@"core":[[source.physicalQueue nextTracks] valueForKey:@"UID"],
        @"session":[NSUserDefaults.standardUserDefaults objectForKey:SGKeyDJQueueSession]};
    HARNESS_CHECK([disk writeToFile:file atomically:YES]);
    HARNESS_CHECK([[source skipToNextTrackWithOptions:nil track:nil loggingParams:nil] isEqual:@"original next"]);
    for (SPTPlayerTrack *current in @[q,q2]) {
        [source.state setValue:current forKey:@"track"]; queue.track = current;
        queue.nextTracks = current == q ? @[q2] : @[];
        send(source.state);
        HARNESS_CHECK([rows().firstObject isEqual:current == q ? @"qsecond" : @"a"] && !source.jumps && !source.writes);
    }
    queue.nextTracks = @[q,q2]; send(snapshot(@"spotify:album:ordinary"));
    HARNESS_CHECK(([[source.physicalQueue nextTracks] isEqual:@[q,q2]]));
}

static void unconfirmedTap(void) {
    enter(); sWrapper = source;
    SPTPlayerTrack *target = source.state.future[1];
    HARNESS_CHECK(arrangeByDrag(reader.rows,1,0)); (void)rows();
    [source.state setValue:@[source.state.future[0],source.state.future[2]] forKey:@"future"];
    HARNESS_CHECK(advanceTo(target,YES) && [source.requested.UID isEqual:target.UID]);
    SGDJPlaybackIntent *old = sIntent;
    expireIntent(old,old.deadline);
    queueAhead();
    HARNESS_CHECK([rows() containsObject:@"b"] && source.jumps == 0);
    HARNESS_CHECK(advanceTo(source.state.future[0],NO));
    expireIntent(old,old.deadline);
    HARNESS_CHECK(source.jumps == 1);
}

static void editLifetime(void) {
    enter();
    _TtC14Queue_ViewImpl19QueueViewController *controller = [_TtC14Queue_ViewImpl19QueueViewController new];
    UIView *page = [UIView new]; controller.view = page;
    UITableView *table = [UITableView new]; attach(table); [page addSubview:table];
    UIControl *close = [UIControl new], *remove = [UIControl new];
    close.accessibilityIdentifier = @"queue-close-edit-button";
    remove.accessibilityIdentifier = @"queue-edit-toolbar-remove";
    [page addSubview:close]; [page addSubview:remove];
    NSIndexPath *a = [NSIndexPath indexPathForRow:0 inSection:0], *b = [NSIndexPath indexPathForRow:1 inSection:0];
    [controller viewDidAppear:NO];
    for (NSUInteger i=0;i<3;i++) {
        [controller viewDidLayoutSubviews];
        [controller tableView:table didSelectRowAtIndexPath:a];
        if (i == 0) { close.alpha = 0; [controller viewDidLayoutSubviews]; close.alpha = 1; }
        if (i == 1) { [controller viewDidDisappear:NO]; [controller viewDidAppear:NO]; [controller viewDidLayoutSubviews]; }
        if (i == 2) {
            [table removeFromSuperview]; table = [UITableView new]; attach(table);
            [page addSubview:table]; [controller viewDidLayoutSubviews];
        }
        [remove sendAction:@selector(noop:) to:controller forEvent:nil];
        HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    }
    [controller tableView:table didSelectRowAtIndexPath:b];
    [remove sendAction:@selector(noop:) to:controller forEvent:nil];
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"c"]]));
}

static void remoteNext(void) {
    enter(); remotePlayback = YES;
    SPTPlayerTrack *voice = song(@"cur",@"spotify:media:outro");
    [source.state setValue:@[source.state.track,voice] forKey:@"future"];
    HARNESS_CHECK([[source skipToNextTrackWithOptions:nil track:nil loggingParams:nil] isEqual:@"original next"] && !source.jumps);
}

static void nativeSet(void) {
    enter();
    HARNESS_CHECK(arrangeByDrag(reader.rows,2,0) && ([rows() isEqual:@[@"c",@"a",@"b"]]));
    SPTPlayerState *native = snapshot(SGDJContextURI);
    SPTPlayerTrack *newSong = song(@"new",@"spotify:track:native");
    [newSong setValue:@{@"page_instance_id":@"native-page"} forKey:@"metadata"];
    [native setValue:newSong forKey:@"track"];
    [native setValue:@[song(@"fresh",@"spotify:track:fresh")] forKey:@"future"];
    queue.track = newSong; send(native);
    HARNESS_CHECK(!source.prompts && ([rows() isEqual:@[@"fresh"]]));
}
static void segmentArrival(void) {
    enter(); localOutput = YES; sWrapper = source;
    SPTPlayerTrack *target = source.state.future[1], *anchor = source.state.future.lastObject;
    HARNESS_CHECK(arrangeByDrag(reader.rows,1,0)); (void)rows();
    HARNESS_CHECK(landAtSegmentEnd(target) && source.requested && source.jumps == 1);
    NSArray *order = @[@"b",@"a",@"c"];
    HARNESS_CHECK([rows() isEqual:order]);
    for (SPTPlayerTrack *t in @[anchor,song(@"wrong",SGURIString(target.URI)),song(@"b",@"spotify:media:voice")]) {
        [source.state setValue:t forKey:@"track"]; queue.track = t; send(source.state);
        HARNESS_CHECK([rows() containsObject:@"b"]);
    }
    [source.state setValue:target forKey:@"track"]; queue.track = target; send(source.state);
    [source.state setValue:anchor forKey:@"track"]; queue.track = anchor; send(source.state);
    HARNESS_CHECK(![rows() containsObject:@"b"]);
}
static void physicalMove(void) {
    SPTPlayerTrack *a = song(@"qone",@"spotify:track:repeat"), *b = song(@"qtwo",@"spotify:track:repeat");
    queue.nextTracks = @[a,b]; enter();
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    [vc setView:table]; [vc viewDidAppear:NO];
    NSIndexPath *from = [NSIndexPath indexPathForRow:1 inSection:0], *to = [NSIndexPath indexPathForRow:0 inSection:0];
    [vc tableView:table willBeginReorderingRowAtIndexPath:from];
    [vc tableView:table didCancelReorderingRowAtIndexPath:from];
    HARNESS_CHECK(!source.writes);
    [vc tableView:table willBeginReorderingRowAtIndexPath:from];
    DJQueueSnapshot *later = [queue copy];
    [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to];
    later.revision = @"r2"; later.nextTracks = @[a,b,song(@"qadded",@"spotify:track:repeat"),source.state.future[2]];
    source.physicalQueue = later;
    [dataSource tableView:table moveRowAtIndexPath:from toIndexPath:to];
    DJQueueSnapshot *written = source.physicalQueue;
    HARNESS_CHECK(source.writes == 1 && [written.revision isEqual:@"r2"] &&
                  ([[written.nextTracks valueForKey:@"UID"] isEqual:@[@"qtwo",@"qone",@"qadded",@"c"]]));
}
static void replacements(BOOL reverse,BOOL leave) {
    enter(); requestMode = YES;
    id first = reverse ? @"B" : @"A", second = reverse ? @"A" : @"B";
    __block NSUInteger sent = 0;
    void (^ack)(NSError *) = ^(NSError *error){ HARNESS_CHECK(!error); sent++; };
    SGDJPickRequest(source,ack);
    SGDJPickWait *a = sPickWait;
    [a.timer fire];
    if (leave) { send(snapshot(@"spotify:album:away")); enter(); }
    SGDJPickRequest(source,ack);
    SGDJPickWait *b = sPickWait;
    HARNESS_CHECK(sent == 2 && source.prompts == 2);
    for (NSString *page in @[first,second]) {
        HARNESS_CHECK(arrangeByDrag(reader.rows,2,0) && ([rows() isEqual:@[@"c",@"a",@"b"]]));
        SPTPlayerTrack *new = song(page,[@"spotify:track:" stringByAppendingString:page]);
        [new setValue:@{@"page_instance_id":page} forKey:@"metadata"];
        queue.track = new; [source.state setValue:new forKey:@"track"]; send(source.state);
        HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]) && sent == 2);
    }
    [a.timer fire]; [b.timer fire];
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]) && sent == 2);
}
static void baselineChecks(void) {
    SPTPlayerState *s = snapshot(SGDJContextURI);
    SPTPlayerTrack *initial = s.track;
    [initial setValue:@{} forKey:@"metadata"]; queue.track = initial; queue.nextTracks = s.future;
    send(s); (void)rows();
    [initial setValue:@{@"page_instance_id":@"page1"} forKey:@"metadata"]; send(s);
    HARNESS_CHECK(arrangeByDrag(reader.rows,2,0) && ([rows() isEqual:@[@"c",@"a",@"b"]]));
    NSArray *edit = @[@"c",@"a",@"b"];
    [initial setValue:@{@"page_instance_id":@"page1",@"interaction_id":@"i"} forKey:@"metadata"]; send(s); send(s);
    HARNESS_CHECK([rows() isEqual:edit]);
    SPTPlayerTrack *q = song(@"qmanual",@"spotify:track:repeat");
    [q setValue:@{@"interaction_id":@"other"} forKey:@"metadata"];
    queue.track = q; [s setValue:q forKey:@"track"]; send(s);
    HARNESS_CHECK([rows() isEqual:edit]);
    SPTPlayerTrack *unknown = song(@"unknown",@"spotify:track:unknown"); [unknown setValue:@{} forKey:@"metadata"];
    queue.track = unknown; [s setValue:unknown forKey:@"track"]; send(s);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    queue.track = initial; [s setValue:initial forKey:@"track"]; send(s);
    HARNESS_CHECK([rows() isEqual:edit]);
}
static void receiptChecks(BOOL async) {
    reader.async = async; enter();
    [source.state setValue:[source.state.future arrayByAddingObject:song(@"d",@"spotify:track:four")] forKey:@"future"]; send(source.state);
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO]; (void)rows();
    void (^lift)(void) = ^{ [vc tableView:table willBeginReorderingRowAtIndexPath:row(1)]; };
    NSIndexPath *(^propose)(NSInteger) = ^(NSInteger i){ return [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(1) toProposedIndexPath:row(i)]; };
    void (^drop)(NSInteger) = ^(NSInteger i){ [dataSource tableView:table moveRowAtIndexPath:row(1) toIndexPath:row(i)]; };
    lift(); propose(3); propose(1); drop(1); drain();
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c",@"d"]]));
    lift(); propose(3); HARNESS_CHECK([propose(2) isEqual:row(2)]);
    [vc tableView:table didEndReorderingRowAtIndexPath:row(2)];
    [SGDJFixture show:@[@"a",@"c",@"b",@"d"] on:dataSource]; drop(2); drop(3);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"c",@"b",@"d"]]) && !source.writes && !dataSource.nativeMoves);
    lift(); propose(3); [vc tableView:table didCancelReorderingRowAtIndexPath:row(1)];
    send(snapshot(@"spotify:album:ordinary")); HARNESS_CHECK(!dataSource.nativeMoves);
    lift(); drop(0); HARNESS_CHECK(dataSource.nativeMoves == 1);
}
static void restoreCheck(NSString *scenario) {
    NSMutableDictionary *saved = [@{@"context":SGDJContextURI,@"currentUID":@"cur",@"currentURI":@"spotify:track:current",
        @"savedAt":@(NSDate.date.timeIntervalSince1970 - 6*3600 + 30),@"ordered":@YES,@"order":@[@"c",@"a"],
        @"hidden":@[@"b"],@"played":@[],@"voiced":@[],@"copies":@{},@"aheadUID":@""} mutableCopy];
    if ([scenario isEqual:@"expired"]) saved[@"savedAt"] = @(NSDate.date.timeIntervalSince1970 - 6*3600 - 1);
    if ([scenario isEqual:@"malformed"]) saved[@"order"] = @[@3];
    if ([scenario isEqual:@"uid"]) saved[@"currentUID"] = @"different";
    if ([scenario isEqual:@"uri"]) saved[@"currentURI"] = @"spotify:track:wrong";
    if ([scenario isEqual:@"context"]) saved[@"context"] = @"spotify:playlist:other";
    [NSUserDefaults.standardUserDefaults setObject:saved forKey:SGKeyDJQueueSession];
    enter();
    NSArray *expected = [scenario isEqual:@"valid"] ? @[@"c",@"a"] : @[@"a",@"b",@"c"];
    HARNESS_CHECK([rows() isEqual:expected]);
    id first = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDJQueueSession];
    for (NSUInteger i=1;i<=3;i++) {
        SPTPlayerState *next = snapshot(SGDJContextURI);
        [next setValue:@(i) forKey:@"positionAsOfTimestamp"];
        send(next); (void)rows(); saveSession();
    }
    HARNESS_CHECK([first isEqual:[NSUserDefaults.standardUserDefaults objectForKey:SGKeyDJQueueSession]]);
}

@interface DJPan : UIPanGestureRecognizer
@property UIGestureRecognizerState phase;
@property BOOL right;
@end
@implementation DJPan
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(self.right ? 120 : -120,0); }
@end
@interface DJTable : UITableView
@end
@implementation DJTable
- (NSIndexPath *)indexPathForRowAtPoint:(CGPoint)point { return [NSIndexPath indexPathForRow:1 inSection:0]; }
@end
@interface OtherRows : NSObject <UITableViewDataSource>
@property NSString *title;
@end
@implementation OtherRows
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 1; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"other" forIndexPath:path];
    cell.textLabel.text = self.title; return cell;
}
@end
static void reportCurrent(SPTPlayerTrack *track,NSArray *future) {
    queue.track = track; [source.state setValue:track forKey:@"track"];
    [source.state setValue:future forKey:@"future"]; send(source.state);
}
static void navigation(NSString *scenario) {
    enter();
    SPTPlayerTrack *a = source.state.future[0], *b = source.state.future[1], *c = source.state.future[2];
    if ([scenario hasSuffix:@"previous"]) {
        reportCurrent(a,@[b,c]); reportCurrent(b,@[c]);
        sWrapper = source;
        HARNESS_CHECK(advanceTo(song(@"missing",@"spotify:track:missing"),NO) && source.adds == 1);
        SPTPlayerTrack *marked = [source.requested copy]; [marked setValue:@"qmarked" forKey:@"UID"];
        [source.state setValue:@[a] forKey:@"reverse"];
        [source skipToPreviousTrackWithOptions:nil track:nil loggingParams:nil];
        reportCurrent(a,@[marked,b,c]); HARNESS_CHECK(!source.jumps);
        puts("PASS probe: Previous supersedes pending preparation");
    } else if ([scenario hasSuffix:@"voice"]) {
        SPTPlayerTrack *voice = song(b.UID,@"spotify:media:upnext"); [voice setValue:@{} forKey:@"metadata"];
        reportCurrent(a,@[voice,b,c]); hideTrack(b,@"swipe"); refreshReaders();
        reportCurrent(voice,@[b,c]); HARNESS_CHECK(source.jumps == 1 && source.jumpTarget == c);
    } else {
        HARNESS_CHECK(arrangeByDrag(reader.rows,1,0)); (void)rows();
        hideTrack(a,@"swipe"); refreshReaders(); sWrapper = source;
        reportCurrent(a,@[c]);
        HARNESS_CHECK(!source.jumps && [source.requested.UID isEqual:b.UID]);
    }
}
static void jumpDuringRedraw(BOOL manual) {
    enter(); sWrapper = source;
    SPTPlayerTrack *target = song(@"lost",@"spotify:track:lost"), *c = source.state.future[2];
    HARNESS_CHECK(advanceTo(target,NO));
    SPTPlayerTrack *copy = [source.requested copy]; [copy setValue:@"qprepared" forKey:@"UID"];
    __block BOOL redrawn = NO;
    reader.onRows = ^{
        redrawn = YES; reader.onRows = nil;
        if (manual) { queue.nextTracks = @[song(@"qmanual",@"spotify:track:manual")]; (void)rows(); }
        else [source pause:nil];
    };
    reportCurrent(source.state.track,@[copy,c]); HARNESS_CHECK(redrawn && !source.jumps);
    if (!manual) {
        reportCurrent(source.state.track,@[c]);
        HARNESS_CHECK(advanceTo(target,NO) && source.adds == 2);
        SPTPlayerTrack *marked = [source.requested copy]; [marked setValue:@"qsecond" forKey:@"UID"];
        __block BOOL nested = NO;
        reader.onRows = ^{ reader.onRows = nil; nested = YES; send(source.state); };
        reportCurrent(source.state.track,@[marked,song(@"fresh",@"spotify:track:fresh")]);
        HARNESS_CHECK(nested && source.jumps == 1 && source.jumpTarget == marked);
        send(source.state); HARNESS_CHECK(source.jumps == 1);
        puts("PASS probe: identical nested report dispatches prepared jump once");
    }
}
static void naturalArrival(BOOL prepared) {
    enter();
    NSArray *future = source.state.future;
    SPTPlayerTrack *a = future[0], *b = future[1], *c = future[2];
    if (prepared) {
        sWrapper = source;
        HARNESS_CHECK(arrangeByDrag(reader.rows,1,0)); (void)rows(); queueAhead();
        SPTPlayerTrack *copy = [source.requested copy]; [copy setValue:@"qprepared" forKey:@"UID"];
        reportCurrent(copy,future);
    } else {
        DJTable *table = [DJTable new]; attach(table);
        id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
        DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
        pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
        reportCurrent(a,@[b,c]);
    }
    reportCurrent(b,prepared ? @[a,c] : @[c]); send(source.state);
    HARNESS_CHECK(source.jumps == 1 && source.jumpTarget == (prepared ? a : c));
}
static void crossing(BOOL reenter) {
    enter(); sWrapper = source; localOutput = YES;
    NSArray *future = source.state.future; SPTPlayerTrack *target = future[1], *anchor = future[2];
    HARNESS_CHECK(landAtSegmentEnd(target) && activeMute);
    SPTPlayerTrack *copy = [source.requested copy]; [copy setValue:@"qmarked" forKey:@"UID"];
    SPTPlayerTrack *second = [copy copy]; [second setValue:@"qsecond" forKey:@"UID"];
    DJQueueSnapshot *mismatch = [queue copy]; mismatch.track = song(@"other",@"spotify:track:other"); mismatch.nextTracks = @[copy,second];
    [reader player:source queueDidChange:mismatch];
    HARNESS_CHECK(activeMute && source.jumps == 1);
    SPTPlayerState *replacement = snapshot(SGDJContextURI);
    SPTPlayerTrack *new = song(@"new",@"spotify:track:new");
    [new setValue:@{@"page_instance_id":@"replacement"} forKey:@"metadata"];
    [replacement setValue:new forKey:@"track"];
    if (reenter) source.onJump = ^{
        source.onJump = nil; queue.track = new; send(replacement);
    };
    clockOffset += 4;
    reportCurrent(anchor,@[copy,target]);
    HARNESS_CHECK(source.jumpTarget == copy && source.jumps == 2);
    if (reenter) {
        drain();
        HARNESS_CHECK(platform.shown.track == new && platform.shown != replacement && [rows() containsObject:@"b"] && !activeMute);
    } else {
        clockOffset += 5;
        send(source.state);
        HARNESS_CHECK(!activeMute && [rows() containsObject:@"b"]);
        reportCurrent(anchor,@[target]); localOutput = NO;
        HARNESS_CHECK(advanceTo(song(@"unseen",@"spotify:track:new"),NO) && source.adds == 2);
    }
}
static void retryPreparation(BOOL pause) {
    enter(); sWrapper = source;
    SPTPlayerTrack *target = song(@"lost",@"spotify:track:lost");
    HARNESS_CHECK(advanceTo(target,NO) && source.adds == 1);
    SPTPlayerTrack *copy = [source.requested copy]; [copy setValue:@"qlate" forKey:@"UID"];
    if (pause) {
        [source.state setValue:@YES forKey:@"isPaused"]; send(source.state);
        [source.state setValue:@NO forKey:@"isPaused"]; send(source.state);
    } else {
        expireIntent(sIntent,sIntent.deadline);
        HARNESS_CHECK(!advanceTo(target,NO) && source.adds == 1);
        source.rejectWrite = YES; queue.revision = @"late"; queue.nextTracks = @[copy]; (void)rows();
        HARNESS_CHECK(source.writes == 1 && [[source.physicalQueue nextTracks] isEqual:@[copy]]);
        clockOffset += 60; source.rejectWrite = NO; (void)rows();
        HARNESS_CHECK(source.writes == 1);
        queue.revision = @"advanced-with-copy"; (void)rows();
        HARNESS_CHECK(source.writes == 2 && ![[source.physicalQueue nextTracks] count]);
        queue.nextTracks = @[]; queue.revision = @"removed"; source.physicalQueue = queue; (void)rows();
        HARNESS_CHECK(!beginIntent(target,YES,NO,nil));
    }
    HARNESS_CHECK(advanceTo(target,NO) && source.adds == 2);
    if (!pause) {
        SPTPlayerTrack *marked = [source.requested copy]; [marked setValue:@"qexternal" forKey:@"UID"];
        queue.nextTracks = @[marked]; queue.revision = @"materialized";
        reportCurrent(source.state.track,@[marked]);
        HARNESS_CHECK(source.jumpTarget == marked);
        expireIntent(sIntent,sIntent.deadline);
        NSUInteger writes = source.writes;
        queue.nextTracks = @[]; queue.revision = @"externally-removed";
        reportCurrent(source.state.track,@[]); HARNESS_CHECK(!advanceTo(target,NO));
        drain();
        HARNESS_CHECK(source.writes == writes && advanceTo(target,NO) && source.adds == 3);
        puts("PASS probe: externally retired observed copy permits explicit retry");
    }
}
static void retirement(BOOL overtake) {
    enter(); sWrapper = source;
    SPTPlayerTrack *target = song(@"absent",@"spotify:track:t");
    HARNESS_CHECK(advanceTo(target,NO));
    SPTPlayerTrack *copy = [source.requested copy]; [copy setValue:@"qours" forKey:@"UID"];
    expireIntent(sIntent,sIntent.deadline);
    if (!overtake) {
        drain(); NSUInteger reads = source.reads;
        HARNESS_CHECK(reads == 1);
        (void)rows(); (void)rows(); HARNESS_CHECK(source.reads == reads);
        clockOffset += 60; queue.nextTracks = @[copy]; queue.revision = @"long-after-expiry"; (void)rows();
        HARNESS_CHECK(source.reads == reads && !source.writes);
        return;
    }
    __block void (^reply)(id);
    source.fetch = ^(void (^cb)(id)){ reply = [cb copy]; };
    queue.revision = @"late"; queue.nextTracks = @[copy]; (void)rows();
    DJQueueSnapshot *stale = [queue copy];
    SPTPlayerTrack *manual = song(@"qadded",@"spotify:track:t");
    queue.revision = @"concurrent"; queue.nextTracks = @[manual,copy];
    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        [reader player:source queueDidChange:queue]; dispatch_semaphore_signal(entered);
    });
    HARNESS_CHECK(!dispatch_semaphore_wait(entered,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
    source.fetch = nil; reply(stale);
    HARNESS_CHECK(source.writes == 1 && [[source.physicalQueue nextTracks] isEqual:@[manual]] &&
        [[source.physicalQueue revision] isEqual:@"concurrent"]);
    drain();
}
static void laterProofDuringFetch(void) {
    send(snapshot(@"spotify:album:ordinary"));
    source = [DJSource new]; queue = [DJQueueSnapshot new]; queue.nextTracks = @[];
    enter(); sWrapper = source;
    HARNESS_CHECK(advanceTo(song(@"p0",@"spotify:track:p0"),NO));
    __block void (^oldReply)(id);
    source.fetch = ^(void (^reply)(id)){ oldReply = [reply copy]; };
    expireIntent(sIntent,sIntent.deadline); drain(); HARNESS_CHECK(oldReply);
    id beforeP1 = [queue copy];
    SPTPlayerTrack *p1 = song(@"p1",@"spotify:track:p1");
    HARNESS_CHECK(advanceTo(p1,NO));
    SPTPlayerTrack *marked = [source.requested copy]; [marked setValue:@"qmarked" forKey:@"UID"];
    reportCurrent(source.state.track,@[marked]); HARNESS_CHECK(source.jumpTarget == marked);
    expireIntent(sIntent,sIntent.deadline);
    NSUInteger reads = source.reads;
    source.fetch = nil; oldReply(beforeP1);
    HARNESS_CHECK(source.reads == reads+1 && !source.writes);
    queue.revision = @"after-P1"; queue.nextTracks = @[marked]; (void)rows();
    HARNESS_CHECK(source.writes == 1 && ![[source.physicalQueue nextTracks] count]);
    queue = source.physicalQueue; queue.revision = @"retired-P1"; reportCurrent(source.state.track,@[]); (void)rows();
    HARNESS_CHECK(advanceTo(p1,NO) && source.adds == 3);
    puts("PASS probe: pre-P1 fetch cannot retire P1; its later physical revision cleans up the marked copy");
}
static void disjointIDs(BOOL prefetch) {
    enter(); HARNESS_CHECK(arrangeByDrag(reader.rows,2,0)); (void)rows();
    NSArray *native = source.state.future;
    SPTPlayerTrack *unknown = song(@"new",@"spotify:track:new");
    if (prefetch) {
        [unknown setValue:@{} forKey:@"metadata"];
        reportCurrent(source.state.track,[native arrayByAddingObject:unknown]);
    }
    [unknown setValue:@{@"interaction_id":@"X"} forKey:@"metadata"];
    queue.nextTracks = native; reportCurrent(unknown,native);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    [unknown setValue:@{@"page_instance_id":@"B",@"interaction_id":@"X"} forKey:@"metadata"];
    requestMode = YES; SGDJQueueNextSetTapped();
    reader.onRows = ^{
        reader.onRows = nil; send(source.state); SGDJQueueNextSetTapped();
    };
    send(source.state); queue.nextTracks = @[];
    HARNESS_CHECK(source.prompts == 2);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
}
static void pausedTransitions(BOOL advance) {
    enter(); requestMode = YES;
    [source.state setValue:@YES forKey:@"isPaused"]; send(source.state);
    SGDJQueueNextSetTapped(); send(source.state); SGDJQueueNextSetTapped();
    HARNESS_CHECK(source.prompts == 1);
    SGDJPickCancel(); requestMode = NO; remotePlayback = YES;
    SPTPlayerTrack *anchor = source.state.future.lastObject, *voice = song(@"close",@"spotify:media:outro");
    SGDJQueueNextSetTapped(); HARNESS_CHECK(source.jumpTarget == anchor && source.jumps == 1);
    [source.state setValue:@NO forKey:@"isPaused"]; reportCurrent(anchor,@[voice]); send(source.state);
    HARNESS_CHECK(source.jumps == 1);
    [sSkip.stall fire]; HARNESS_CHECK(source.jumps == 2 && !source.jumpTarget);
    if (advance) reportCurrent(voice,@[]);
    SPTPlayerTrack *fresh = song(@"other",@"spotify:track:new"); [fresh setValue:@{@"page_instance_id":@"other"} forKey:@"metadata"];
    reportCurrent(advance ? voice : anchor,@[fresh]); HARNESS_CHECK(source.jumpTarget == fresh && source.jumps == 3);
    reportCurrent(fresh,@[]); HARNESS_CHECK(source.pauses == 1);
    queue.nextTracks = @[song(@"qmanual",@"spotify:track:manual")]; (void)rows();
    SGDJQueueNextSetTapped(); HARNESS_CHECK(notices == 1 && source.jumps == 3);
}
static void ordinaryDelivery(NSArray *tracks);
static void forwarded(void) {
    enter(); id first = [NSObject new], second = [NSObject new];
    __block NSUInteger roots = 0, leaves = 0;
    __block dispatch_block_t delayed;
    deliverQueue(first,source,queue,^(id r,id p,id envelope){
        roots++; HARNESS_CHECK(roots == 1);
        id forwardedCopy = [envelope copy];
        id deferredReader = [NSObject new];
        delayed = ^{ deliverQueue(deferredReader,p,forwardedCopy,^(id r2,id p2,id q){ leaves++; }); };
        deliverQueue(second,p,forwardedCopy,^(id r2,id p2,id received){
            leaves++;
            HARNESS_CHECK(received == forwardedCopy && ([[received nextTracks] count] == 3));
            deliverQueue(first,p2,[received copy],^(id again,id source,id q){ HARNESS_FAIL(@"queue fanned back to origin"); });
        });
    });
    HARNESS_CHECK(roots == 1 && leaves == 1);
    ordinaryDelivery(@[song(@"qnew",@"spotify:track:new"),song(@"qkeep",@"spotify:track:keep"),song(@"qother",@"spotify:track:other")]);
    (void)rows(); delayed();
    HARNESS_CHECK(roots == 1 && leaves == 1 && ([[reader.rows valueForKey:@"UID"] isEqual:@[@"qnew",@"qkeep",@"qother"]]));
    enter(); UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
    [vc tableView:table willBeginReorderingRowAtIndexPath:row(1)];
    [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(1) toProposedIndexPath:row(0)];
    [dataSource tableView:table moveRowAtIndexPath:row(1) toIndexPath:row(0)];
    HARNESS_CHECK(source.writes == 1 && ([[[source.physicalQueue nextTracks] valueForKey:@"UID"] isEqual:@[@"qkeep",@"qnew",@"qother"]]));
}
static void replacedTable(BOOL prefix) {
    if (prefix) queue.nextTracks = @[song(@"qone",@"spotify:track:one"),song(@"qtwo",@"spotify:track:two")];
    enter(); DJTable *a = [DJTable new], *b = [DJTable new]; attach(a);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; UIView *page = [UIView new]; [vc setView:page]; [page addSubview:a];
    [vc viewDidAppear:NO];
    if (prefix) {
        __block void (^reply)(id); source.fetch = ^(void (^cb)(id)){ reply = [cb copy]; };
        NSIndexPath *from = [NSIndexPath indexPathForRow:1 inSection:0], *to = [NSIndexPath indexPathForRow:0 inSection:0];
        [vc tableView:a willBeginReorderingRowAtIndexPath:from];
        [vc tableView:a targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to];
        [dataSource tableView:a moveRowAtIndexPath:from toIndexPath:to];
        a.hidden = YES; [page addSubview:b]; attach(b); [vc viewDidLayoutSubviews]; HARNESS_CHECK(reply); reply(queue);
        HARNESS_CHECK(!source.writes);
        source.fetch = nil; [vc tableView:b willBeginReorderingRowAtIndexPath:from];
        [vc tableView:b targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to];
        [dataSource tableView:b moveRowAtIndexPath:from toIndexPath:to]; HARNESS_CHECK(source.writes == 1);
    } else {
        DJPan *pan = [DJPan new]; [a addGestureRecognizer:pan]; pan.phase = UIGestureRecognizerStateBegan;
        [vc onSwipePanGestureWithGesture:pan]; a.hidden = YES; [page addSubview:b]; attach(b); [vc viewDidLayoutSubviews]; pan.phase = UIGestureRecognizerStateEnded;
        [vc onSwipePanGestureWithGesture:pan]; HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
        [b addGestureRecognizer:pan]; pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
        HARNESS_CHECK(([rows() isEqual:@[@"a",@"c"]]));
    }
}
static void toolbar(NSString *scenario) {
    BOOL deselect = [scenario hasSuffix:@"deselect"], reject = [scenario hasSuffix:@"reject"];
    BOOL remove = ![scenario hasSuffix:@"up"];
    if (remove) queue.nextTracks = @[song(@"qone",@"spotify:track:repeat"),song(@"qtwo",@"spotify:track:repeat")];
    enter(); UITableView *table = [UITableView new]; attach(table);
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new]; vc.view = [UIView new];
    [vc.view addSubview:table]; UIControl *close = [UIControl new], *action = [UIControl new];
    close.accessibilityIdentifier = @"queue-close-edit-button";
    action.accessibilityIdentifier = remove ? @"queue-edit-toolbar-remove" : @"queue-edit-toolbar-move-up";
    [vc.view addSubview:close]; [vc.view addSubview:action]; [vc viewDidAppear:NO]; [vc viewDidLayoutSubviews];
    void (^selectRows)(NSArray *) = ^(NSArray *indices) {
        for (NSNumber *i in indices) [vc tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:i.integerValue inSection:0]];
    };
    selectRows(deselect ? @[@0,@0] : reject ? @[@0,@3] : remove ? @[@0,@1] : @[@1,@2]);
    if (remove && !deselect && !reject) {
        DJQueueSnapshot *fresh = [queue copy]; fresh.revision = @"newer";
        fresh.nextTracks = [queue.nextTracks arrayByAddingObject:song(@"qthird",@"spotify:track:added")];
        source.physicalQueue = fresh;
    }
    [action sendAction:@selector(noop:) to:vc forEvent:nil];
    if (deselect) {
        HARNESS_CHECK(!vc.firstSelected && !vc.removedFirst && !source.writes && [rows().firstObject isEqual:@"qone"]);
    } else if (reject) {
        NSArray *intact = @[@"qone",@"qtwo",@"a",@"b",@"c"];
        HARNESS_CHECK(notices == 1 && !source.writes && [[reader.rows valueForKey:@"UID"] isEqual:intact]);
        action.accessibilityIdentifier = @"queue-edit-toolbar-move-up";
        [action sendAction:@selector(noop:) to:vc forEvent:nil];
        HARNESS_CHECK(notices == 2 && !source.writes && [[reader.rows valueForKey:@"UID"] isEqual:intact]);
        action.accessibilityIdentifier = @"queue-edit-toolbar-remove"; selectRows(@[@3]);
        [action sendAction:@selector(noop:) to:vc forEvent:nil]; queue = source.physicalQueue;
        HARNESS_CHECK(source.writes == 1 && ([rows() isEqual:@[@"qtwo",@"a",@"b",@"c"]]));
        puts("PASS probe: mixed edits show a notice without writing; removing Q1 alone leaves B visible");
    } else if (remove) {
        queue = source.physicalQueue;
        HARNESS_CHECK(source.reads == 1 && source.writes == 1 && [queue.revision isEqual:@"newer"] &&
            ([rows() isEqual:@[@"qthird",@"a",@"b",@"c"]]));
    } else {
        HARNESS_CHECK(([rows() isEqual:@[@"b",@"c",@"a"]]) && !source.writes);
        action.accessibilityIdentifier = @"queue-edit-toolbar-remove";
        selectRows(@[@0,@1]); [action sendAction:@selector(noop:) to:vc forEvent:nil];
        HARNESS_CHECK(([rows() isEqual:@[@"a"]]) && !source.writes && !notices);
    }
}
static dispatch_block_t heldBuild(void) {
    __block dispatch_block_t held;
    reader.deferBuild = ^(dispatch_block_t build){ held = build; };
    [reader player:source queueDidChange:queue]; reader.deferBuild = nil; HARNESS_CHECK(held); return held;
}
static void ordinaryDelivery(NSArray *tracks) {
    send(snapshot(@"spotify:album:ordinary")); queue.track = source.state.track;
    queue.nextTracks = tracks; queue.revision = @"r1"; source.physicalQueue = queue;
}
static void ordinaryPartial(BOOL postDJ) {
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
    NSIndexPath *from = [NSIndexPath indexPathForRow:1 inSection:0], *to = [NSIndexPath indexPathForRow:0 inSection:0];
    void (^lift)(void) = ^{ [vc tableView:table willBeginReorderingRowAtIndexPath:from]; };
    void (^drop)(void) = ^{ [dataSource tableView:table moveRowAtIndexPath:from toIndexPath:to]; };
    void (^move)(BOOL) = ^(BOOL allowed){
        NSUInteger before = dataSource.nativeMoves;
        lift(); drop(); HARNESS_CHECK(dataSource.nativeMoves == before+allowed && !source.writes);
    };
    if (postDJ) {
        for (NSNumber *identical in @[@YES,@NO]) {
            NSArray *hand = @[song(@"q1",@"spotify:track:same"),song(@"q2",@"spotify:track:same")];
            queue.nextTracks = hand; enter(); reportCurrent(source.state.track,@[]);
            dispatch_block_t deferred = heldBuild(); lift();
            ordinaryDelivery(identical.boolValue ? hand : [@[song(@"q3",@"spotify:track:new")] arrayByAddingObjectsFromArray:hand]);
            (void)rows(); deferred(); NSUInteger before = dataSource.nativeMoves;
            drop(); HARNESS_CHECK(dataSource.nativeMoves == before);
            move(YES);
        }
    }
    ordinaryDelivery(@[song(@"o1",@"spotify:track:first"),song(@"",@"spotify:track:empty"),song(@"o2",@"spotify:track:last")]); (void)rows();
    {
        HARNESS_CHECK(![(id)dataSource respondsToSelector:NSSelectorFromString(@"snapshot")] &&
            ![(id)dataSource respondsToSelector:NSSelectorFromString(@"applySnapshot:animatingDifferences:completion:")]);
        HARNESS_CHECK([(id<UITableViewDataSource>)dataSource tableView:table canMoveRowAtIndexPath:from]);
        HARNESS_CHECK([[vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to] isEqual:to]);
        move(YES);
        DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
        pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
        HARNESS_CHECK([vc nativeSwipes] == 1 && [vc nativeTargets] && dataSource.permissions);
        [vc tableView:table didSelectRowAtIndexPath:from]; HARNESS_CHECK([vc nativeTaps] == 1);
        puts("PASS ordinary gestures, including empty UID, delegate without snapshot authority");
    }
}
static UIControl *installClear(_TtC14Queue_ViewImpl19QueueViewController *vc,dispatch_block_t action) {
    UIControl *clear = [UIControl new]; clear.accessibilityIdentifier = @"queue-edit-toolbar-clear-selection";
    __weak typeof(vc) owner = vc;
    [clear addAction:[UIAction actionWithHandler:^(__kindof UIAction *sender){
        [owner.nativeSelection removeAllObjects]; owner.firstSelected = NO;
        if (action) action();
    }] forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:clear]; return clear;
}
static void sheetFences(BOOL toolbarAction) {
    queue.nextTracks = @[song(@"q1",@"spotify:track:one"),song(@"q2",@"spotify:track:two")]; enter();
    UIView *page = [UIView new]; UITableView *table = [UITableView new]; attach(table);
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new]; vc.view = page;
    UIControl *close = [UIControl new], *remove = [UIControl new];
    close.accessibilityIdentifier = @"queue-close-edit-button"; remove.accessibilityIdentifier = @"queue-edit-toolbar-remove";
    [page addSubview:table]; [page addSubview:close]; [page addSubview:remove]; [vc viewDidAppear:NO]; [vc viewDidLayoutSubviews];
    installClear(vc,nil);
    NSIndexPath *one = [NSIndexPath indexPathForRow:0 inSection:0], *two = [NSIndexPath indexPathForRow:1 inSection:0];
    void (^move)(void) = ^{
        [vc tableView:table willBeginReorderingRowAtIndexPath:two];
        [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:two toProposedIndexPath:one];
        [dataSource tableView:table moveRowAtIndexPath:two toIndexPath:one];
    };
    void (^act)(void) = ^{
        if (!toolbarAction) { move(); return; }
        [vc tableView:table didSelectRowAtIndexPath:one];
        [remove sendAction:@selector(noop:) to:vc forEvent:nil];
    };
    __block void (^reply)(id);
    source.fetch = ^(void (^cb)(id)){ reply = cb; }; act(); HARNESS_CHECK(reply);
    [vc viewDidDisappear:NO]; [vc viewDidAppear:NO]; reply(queue); HARNESS_CHECK(!source.writes);
    {
        reply = nil; act(); HARNESS_CHECK(reply);
        dispatch_semaphore_t returned = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            deliverQueue(reader,source,[queue copy],^(id r,id p,id q){}); dispatch_semaphore_signal(returned);
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(returned,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
        reply(queue); HARNESS_CHECK(!source.writes);
        (void)rows(); drain();
        HARNESS_CHECK([displayUID(table,one) isEqual:@"q1"] && [dataSource tableView:table canMoveRowAtIndexPath:one]);
        puts("PASS H4: overtaken physical reply rejected before main invalidation; newer apply survives it");
    }
    if (toolbarAction) {
        [vc tableView:table didSelectRowAtIndexPath:one];
        HARNESS_CHECK(vc.firstSelected);
        ordinaryDelivery(queue.nextTracks); (void)rows();
        HARNESS_CHECK(!vc.nativeSelection.count);
        [vc noop:remove];
        HARNESS_CHECK(!vc.removedFirst && !source.writes);
        [vc tableView:table didSelectRowAtIndexPath:two];
        HARNESS_CHECK([vc.nativeSelection isEqual:[NSSet setWithObject:@"q2"]]);
        [vc noop:remove];
        HARNESS_CHECK(source.writes == 1 && ([[[source.physicalQueue nextTracks] valueForKey:@"UID"] isEqual:@[@"q1"]]));
        enter(); [vc tableView:table didSelectRowAtIndexPath:one];
        [vc tableView:table didDeselectRowAtIndexPath:one];
        [remove sendAction:@selector(noop:) to:vc forEvent:nil]; HARNESS_CHECK(source.writes == 1);
    }
    source.fetch = nil; act(); HARNESS_CHECK(source.writes == 1+toolbarAction && !dataSource.nativeMoves);
    puts("PASS H6: prior sheet's fetch cannot write after reopen; fresh edit succeeds");
}
static void nativeDJEdits(void) {
    queue.nextTracks = @[song(@"q1",@"spotify:track:same"),song(@"q2",@"spotify:track:same")]; enter();
    DJTable *table = [DJTable new]; attach(table);
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.view = [UIView new]; [vc.view addSubview:table]; [vc viewDidAppear:NO];
    NSIndexPath *(^path)(NSInteger) = ^(NSInteger row){ return [NSIndexPath indexPathForRow:row inSection:0]; };
    void (^move)(NSInteger,NSInteger) = ^(NSInteger from,NSInteger to){
        [vc tableView:table willBeginReorderingRowAtIndexPath:path(from)];
        [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:path(from) toProposedIndexPath:path(to)];
        [dataSource tableView:table moveRowAtIndexPath:path(from) toIndexPath:path(to)];
    };
    move(1,0);
    HARNESS_CHECK(source.writes == 1 && ([[[source.physicalQueue nextTracks] valueForKey:@"UID"] isEqual:@[@"q2",@"q1"]]));
    queue = source.physicalQueue; (void)rows(); move(4,2);
    HARNESS_CHECK(([rows() isEqual:@[@"q2",@"q1",@"c",@"a",@"b"]]) && source.writes == 1);
    queue.nextTracks = @[]; (void)rows(); sWrapper = source;
    [SGDJFixture show:@[@"c",@"b",@"a"] on:dataSource];
    [vc tableView:table didSelectRowAtIndexPath:path(1)];
    HARNESS_CHECK(source.jumps == 1 && [source.jumpTarget.UID isEqual:@"b"] && !vc.nativeTaps);
    DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
    void (^swipe)(BOOL) = ^(BOOL right){
        pan.right = right; pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
    };
    swipe(YES); HARNESS_CHECK(source.adds == 1 && [source.requested.UID isEqual:@"b"]);
    swipe(NO); HARNESS_CHECK(([rows() isEqual:@[@"c",@"a"]]) && !vc.nativeSwipes);
    UIControl *close = [UIControl new], *action = [UIControl new];
    close.accessibilityIdentifier = @"queue-close-edit-button"; [vc.view addSubview:close]; [vc.view addSubview:action];
    [vc tableView:table didSelectRowAtIndexPath:path(1)];
    action.accessibilityIdentifier = @"queue-edit-toolbar-move-up"; [action sendAction:@selector(noop:) to:vc forEvent:nil];
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"c"]]));
    [vc tableView:table didSelectRowAtIndexPath:path(0)];
    action.accessibilityIdentifier = @"queue-edit-toolbar-remove"; [action sendAction:@selector(noop:) to:vc forEvent:nil];
    HARNESS_CHECK(([rows() isEqual:@[@"c"]]) && source.writes == 1 && !dataSource.nativeMoves);
    [vc viewDidDisappear:NO]; send(snapshot(@"spotify:album:ordinary"));
    puts("PASS native DJ construction: prefix and suffix moves, tap, both swipes, toolbar Move Up and Remove");
}
static void sheets(void) {
    enter();
    UITableView *ta = [UITableView new]; attach(ta);
    id a = dataSource;
    _TtC14Queue_ViewImpl19QueueViewController *va = [_TtC14Queue_ViewImpl19QueueViewController new];
    va.view = ta; [va viewDidAppear:NO];
    dispatch_block_t lateBuild = heldBuild();
    [va tableView:ta willBeginReorderingRowAtIndexPath:row(1)];
    [va tableView:ta targetIndexPathForMoveFromRowAtIndexPath:row(1) toProposedIndexPath:row(0)];
    [ta reconfigureRowsAtIndexPaths:@[row(0)]];
    [va viewDidDisappear:NO];
    UITableView *tb = [UITableView new]; attach(tb);
    _TtC14Queue_ViewImpl19QueueViewController *vb = [_TtC14Queue_ViewImpl19QueueViewController new]; vb.view = tb;
    [vb viewDidAppear:NO]; (void)rows();
    lateBuild(); [a tableView:ta moveRowAtIndexPath:row(1) toIndexPath:row(0)];
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    HARNESS_CHECK(![a nativeMoves] && !source.writes && [displayUID(tb,first) isEqual:@"a"]);
    [va viewDidLayoutSubviews]; HARNESS_CHECK([(id<UITableViewDataSource>)dataSource tableView:tb canMoveRowAtIndexPath:first]);
    NSIndexPath *second = [NSIndexPath indexPathForRow:1 inSection:0];
    [vb tableView:tb willBeginReorderingRowAtIndexPath:second]; drain();
    UITableView *other = [[UITableView alloc] initWithFrame:CGRectMake(0,0,320,240)];
    OtherRows *otherRows = [OtherRows new]; otherRows.title = @"before"; other.dataSource = otherRows;
    [other registerClass:UITableViewCell.class forCellReuseIdentifier:@"other"];
    [other reloadData]; [other layoutIfNeeded];
    HARNESS_CHECK([[[other cellForRowAtIndexPath:first] textLabel].text isEqual:@"before"]);
    otherRows.title = @"after"; [other reconfigureRowsAtIndexPaths:@[first]];
    HARNESS_CHECK([[[other cellForRowAtIndexPath:first] textLabel].text isEqual:@"after"]);
    [vb tableView:tb targetIndexPathForMoveFromRowAtIndexPath:second toProposedIndexPath:first];
    [dataSource tableView:tb moveRowAtIndexPath:second toIndexPath:first];
    HARNESS_CHECK(([rows() isEqual:@[@"b",@"a",@"c"]]));
    puts("PASS H2: new sheet accepts only its own output, late A cannot alter B");
}
static void hiddenPhysical(void) {
    enter(); sWrapper = source;
    SPTPlayerTrack *target = source.state.future[1];
    HARNESS_CHECK(beginIntent(target,YES,NO,nil));
    SPTPlayerTrack *prepared = [source.requested copy]; [prepared setValue:@"qprepared" forKey:@"UID"];
    reportCurrent(source.state.track,[@[prepared] arrayByAddingObjectsFromArray:source.state.future]);
    queue.nextTracks = @[song(@"q1",@"spotify:track:one"),prepared,song(@"q2",@"spotify:track:two")];
    HARNESS_CHECK(([rows() isEqual:@[@"q1",@"q2",@"a",@"b",@"c"]]));
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; UIView *page = [UIView new];
    [vc setView:page]; [page addSubview:table];
    UIControl *close = [UIControl new], *action = [UIControl new];
    close.accessibilityIdentifier = @"queue-close-edit-button"; action.accessibilityIdentifier = @"queue-edit-toolbar-move-up";
    [page addSubview:close]; [page addSubview:action]; [vc viewDidAppear:NO];
    [vc tableView:table didSelectRowAtIndexPath:row(1)];
    DJQueueSnapshot *latest = [queue copy]; latest.revision = @"r2";
    latest.nextTracks = [queue.nextTracks arrayByAddingObject:song(@"tail",@"spotify:track:later")];
    source.physicalQueue = latest;
    [action sendAction:@selector(noop:) to:vc forEvent:nil];
    DJQueueSnapshot *written = source.physicalQueue;
    HARNESS_CHECK(source.writes == 1 && [written.revision isEqual:@"r2"] &&
        ([written.nextTracks isEqual:@[latest.nextTracks[2],latest.nextTracks[0],prepared,latest.nextTracks[3]]]));
    [vc tableView:table didSelectRowAtIndexPath:row(1)];
    latest.nextTracks = @[prepared,latest.nextTracks[3],latest.nextTracks[2]]; source.physicalQueue = latest;
    [action sendAction:@selector(noop:) to:vc forEvent:nil]; HARNESS_CHECK(source.writes == 1);
}
static void cardGesture(void) {
    enter();
    SPTPlayerTrack *voice = song(@"a",@"spotify:media:upnext");
    reportCurrent(source.state.track,[@[voice] arrayByAddingObjectsFromArray:source.state.future]);
    HARNESS_CHECK(([rows() isEqual:@[@"a-card",@"a",@"b",@"c"]]));
    DJTable *table = [DJTable new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
    [vc tableView:table willBeginReorderingRowAtIndexPath:row(3)];
    HARNESS_CHECK([[vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(3) toProposedIndexPath:row(1)] isEqual:row(3)]);
    [dataSource tableView:table moveRowAtIndexPath:row(3) toIndexPath:row(1)]; drain();
    HARNESS_CHECK(([rows() isEqual:@[@"a-card",@"a",@"b",@"c"]]));
    [SGDJFixture show:@[@"b",@"a-card",@"a",@"c"] on:dataSource];
    DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan]; sWrapper = source;
    pan.right = YES; pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
    pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
    [vc tableView:table didSelectRowAtIndexPath:row(1)];
    HARNESS_CHECK(!source.adds && !source.writes && !dataSource.nativeMoves && source.jumps == 1 && source.jumpTarget == voice);
}
static void rejection(void) {
    queue.nextTracks = @[song(@"q1",@"spotify:track:same"),song(@"q2",@"spotify:track:same")]; enter();
    UITableView *table = [UITableView new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
    [vc tableView:table willBeginReorderingRowAtIndexPath:row(2)];
    [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(2) toProposedIndexPath:row(3)];
    HARNESS_CHECK([[vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(2) toProposedIndexPath:row(1)] isEqual:row(2)]);
    [SGDJFixture show:@[@"q1",@"q2",@"b",@"a",@"c"] on:dataSource];
    [dataSource tableView:table moveRowAtIndexPath:row(2) toIndexPath:row(3)]; drain();
    HARNESS_CHECK([displayUID(table,row(2)) isEqual:@"a"] && !source.writes && !dataSource.nativeMoves);
    source.rejectWrite = YES;
    [vc tableView:table willBeginReorderingRowAtIndexPath:row(1)];
    [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(1) toProposedIndexPath:row(0)];
    [SGDJFixture show:@[@"q2",@"q1",@"a",@"b",@"c"] on:dataSource];
    [dataSource tableView:table moveRowAtIndexPath:row(1) toIndexPath:row(0)]; drain();
    [vc tableView:table didSelectRowAtIndexPath:row(1)];
    HARNESS_CHECK(source.writes == 1 && !dataSource.nativeMoves && [[vc tappedUID] isEqual:@"q2"]);
}
static void determinateGestures(void) {
    enter(); DJTable *table = [DJTable new]; attach(table);
    id vc = [_TtC14Queue_ViewImpl19QueueViewController new]; [vc setView:table]; [vc viewDidAppear:NO];
    DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
    void (^lift)(void) = ^{
        [vc tableView:table willBeginReorderingRowAtIndexPath:row(2)];
        [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(2) toProposedIndexPath:row(0)];
    };
    lift(); pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
    SPTPlayerTrack *current = source.state.track, *unknown = song(@"unknown",@"spotify:track:unknown");
    [unknown setValue:@{} forKey:@"metadata"]; reportCurrent(unknown,source.state.future);
    reportCurrent(current,source.state.future); (void)rows();
    pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
    [dataSource tableView:table moveRowAtIndexPath:row(2) toIndexPath:row(0)]; drain();
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]) && !source.writes && !dataSource.nativeMoves);
    lift(); pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
    SPTPlayerTrack *replacement = song(@"new-set",@"spotify:track:new-set");
    [replacement setValue:@{@"page_instance_id":@"page2"} forKey:@"metadata"];
    reportCurrent(replacement,source.state.future); (void)rows();
    pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
    [dataSource tableView:table moveRowAtIndexPath:row(2) toIndexPath:row(0)]; drain();
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]) && !source.writes && !dataSource.nativeMoves);
    lift(); [source.state setValue:@1 forKey:@"position"]; send(source.state);
    [dataSource tableView:table moveRowAtIndexPath:row(2) toIndexPath:row(0)];
    HARNESS_CHECK(([rows() isEqual:@[@"c",@"a",@"b"]]));
    pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
    [source.state setValue:@2 forKey:@"position"]; send(source.state);
    pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan];
    HARNESS_CHECK(([rows() isEqual:@[@"c",@"b"]]) && !source.writes);
}
static void editChecks(void) {
    ESPGetStateRequest *subscription = [ESPGetStateRequest new];
    subscription.nextTracksCap = [ESPOptionalInt64 new]; subscription.prevTracksCap = [ESPOptionalInt64 new];
    ESPContextPlayerClientImpl *client = [ESPContextPlayerClientImpl new];
    for (BOOL explicit = NO; ; explicit = YES) {
        subscription.contextURI = explicit ? @"spotify:album:ordinary" : nil;
        subscription.nextTracksCap.value = 3; subscription.prevTracksCap.value = 2;
        [client getState:subscription onResponse:^(ESPGetStateRequest *sent) {
            HARNESS_CHECK(sent.nextTracksCap.value == (explicit ? 3 : 16) && sent.prevTracksCap.value == (explicit ? 2 : 16));
        }];
        if (explicit) break;
    }
    enter();
    UITableView *table = [DJTable new];
    id delegate = [_TtC14Queue_ViewImpl19QueueViewController new];
    [delegate setView:table];
    attach(table); id<DJFixtureSource> data = dataSource; [delegate viewDidAppear:NO];
    NSIndexPath *from = [NSIndexPath indexPathForRow:1 inSection:0], *to = [NSIndexPath indexPathForRow:0 inSection:0];
    [delegate tableView:table willBeginReorderingRowAtIndexPath:from];
    send(snapshot(@"spotify:album:other")); enter();
    [data tableView:table moveRowAtIndexPath:from toIndexPath:to];
    HARNESS_CHECK(!data.nativeMoves && ([rows() isEqual:@[@"a",@"b",@"c"]]));
    DJQueueSnapshot *late = [queue copy]; late.track = song(@"other",@"spotify:track:wrong");
    [reader player:source queueDidChange:late];
    [delegate tableView:table willBeginReorderingRowAtIndexPath:from];
    [data tableView:table moveRowAtIndexPath:from toIndexPath:to];
    HARNESS_CHECK(!data.nativeMoves && ([rows() isEqual:@[@"a",@"b",@"c"]]));
    [delegate tableView:table willBeginReorderingRowAtIndexPath:from];
    [delegate tableView:table targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to];
    [data tableView:table moveRowAtIndexPath:from toIndexPath:to];
    HARNESS_CHECK(([rows() isEqual:@[@"b",@"a",@"c"]]));
    DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
    pan.phase = UIGestureRecognizerStateBegan; [delegate onSwipePanGestureWithGesture:pan];
    [SGDJFixture show:@[@"a",@"b",@"c"] on:dataSource];
    pan.phase = UIGestureRecognizerStateEnded; [delegate onSwipePanGestureWithGesture:pan];
    HARNESS_CHECK(([rows() isEqual:@[@"b",@"a",@"c"]]) && !source.writes && !data.nativeMoves && ![delegate nativeSwipes]);
    pan.phase = UIGestureRecognizerStateBegan; [delegate onSwipePanGestureWithGesture:pan];
    pan.phase = UIGestureRecognizerStateEnded; [delegate onSwipePanGestureWithGesture:pan];
    NSArray *edited = @[@"b",@"c"];
    HARNESS_CHECK([rows() isEqual:edited]);
    SGRetellPlayerState();
    HARNESS_CHECK(([[platform.shown.future valueForKey:@"UID"] isEqual:@[@"b",@"c"]]));
    SGDJQueueNextSetTapped();
    HARNESS_CHECK(source.jumps == 0 && source.prompts == 0);
    remotePlayback = YES;
    SGDJQueueNextSetTapped();
    HARNESS_CHECK(source.prompts == 0 && source.jumps == 1);
    cancelDJTransition();
    requestMode = YES;
    SGDJQueueNextSetTapped(); SGDJQueueNextSetTapped();
    HARNESS_CHECK(source.prompts == 1 && source.jumps == 1);
    SGDJPickWait *old = sPickWait;
    [old.timer fire];
    HARNESS_CHECK([rows() isEqual:edited]);
    SGDJQueueNextSetTapped();
    DJSource *foreign = [DJSource new];
    HARNESS_CHECK([[foreign pause:nil] isEqual:@"original pause"]);
    HARNESS_CHECK([[foreign skipToNextTrackWithOptions:nil track:nil loggingParams:nil] isEqual:@"original next"]);
    SGDJQueueNextSetTapped(); HARNESS_CHECK(source.prompts == 2 && !foreign.jumps);
    SPTPlayerTrack *firstLanding = song(@"setA",@"spotify:track:setA");
    [firstLanding setValue:@{@"page_instance_id":@"A"} forKey:@"metadata"];
    [source.state setValue:firstLanding forKey:@"track"]; queue.track = firstLanding;
    send(source.state);
    HARNESS_CHECK(source.prompts == 2 && ([rows() isEqual:@[@"a",@"b",@"c"]]));
    [source.state setValue:@YES forKey:@"isPaused"];
    send(source.state);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    [source.state setValue:@NO forKey:@"isPaused"];
    SPTPlayerTrack *lateB = song(@"setB",@"spotify:track:setB");
    [lateB setValue:@{@"page_instance_id":@"B"} forKey:@"metadata"];
    [source.state setValue:lateB forKey:@"track"]; queue.track = lateB;
    [source.state setValue:@[song(@"fresh",@"spotify:track:fresh")] forKey:@"future"];
    send(source.state);
    HARNESS_CHECK(([rows() isEqual:@[@"fresh"]]));
    send(snapshot(@"spotify:album:other"));
    enter();
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    [delegate tableView:table willBeginReorderingRowAtIndexPath:from];
    [delegate tableView:table targetIndexPathForMoveFromRowAtIndexPath:from toProposedIndexPath:to];
    [data tableView:table moveRowAtIndexPath:from toIndexPath:to];
    SPTPlayerTrack *previous = song(@"previous",@"spotify:track:previous");
    [previous setValue:@{@"page_instance_id":@"older"} forKey:@"metadata"];
    [source.state setValue:@[previous] forKey:@"reverse"];
    send(source.state);
    __block NSError *notReady;
    NSUInteger held = SGDJQueueBeginPick();
    SGDJPickRequest(source, ^(NSError *error) { notReady = error; });
    HARNESS_CHECK(notReady != nil);
    SGDJQueueFinishPick(held);
    SGDJQueueNextSetTapped();
    [source.state setValue:previous forKey:@"track"]; queue.track = previous; send(source.state);
    HARNESS_CHECK(([rows() isEqual:@[@"b",@"a",@"c"]]));
    SPTPlayerTrack *landed = song(@"z",@"spotify:track:new");
    [landed setValue:@{@"page_instance_id":@"page2"} forKey:@"metadata"];
    [source.state setValue:landed forKey:@"track"];
    queue.track = landed;
    send(source.state);
    HARNESS_CHECK(([rows() isEqual:@[@"a",@"b",@"c"]]));
    for (int look=0;look<2;look++) {
        redesigned = look != 0;
        _TtC14Queue_ViewImpl19QueueViewController *controller = [_TtC14Queue_ViewImpl19QueueViewController new];
        UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0,0,420,150)];
        controller.view = page;
        UIView *edit = [[UIView alloc] initWithFrame:CGRectMake(360,45,52,32)];
        edit.accessibilityIdentifier = @"queue-edit-button";
        [page addSubview:edit];
        [controller viewDidAppear:NO]; [controller viewDidLayoutSubviews];
        UIButton *button = (id)page.subviews.lastObject;
        NSDirectionalEdgeInsets insets = button.configuration.background.backgroundInsets;
        CGFloat capsule = button.bounds.size.height - insets.top - insets.bottom;
        HARNESS_CHECK(capsule == edit.bounds.size.height && button.bounds.size.height == 44 && button.configuration.background.cornerRadius == capsule/2);
        CGPoint p = button.center;
        HARNESS_CHECK(button.alpha == 1 && button.userInteractionEnabled && [page hitTest:p withEvent:nil] == button);
        send(snapshot(@"spotify:album:outside"));
        HARNESS_CHECK(!button.alpha && !button.userInteractionEnabled && [page hitTest:p withEvent:nil] != button);
        page.bounds = CGRectMake(0,0,120,60);
        enter();
        [controller viewDidLayoutSubviews];
        HARNESS_CHECK(!button.alpha && !button.userInteractionEnabled);
        page.bounds = CGRectMake(0,0,420,150);
        [controller viewDidLayoutSubviews];
        HARNESS_CHECK(button.userInteractionEnabled && [page hitTest:p withEvent:nil] == button);
        NSUInteger before = source.prompts;
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(source.prompts == before+1);
        SGDJPickCancel();
    }
}

static void lockedPickChecks(void) {
    djApp = [DJHarnessApp new];
    for (int look = 0; look < 2; look++) {
        redesigned = look != 0;
        requestMode = YES;
        djApp.applicationState = UIApplicationStateActive;
        enter();
        _TtC14Queue_ViewImpl19QueueViewController *controller = [_TtC14Queue_ViewImpl19QueueViewController new];
        UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 420, 150)];
        controller.view = page;
        UIView *edit = [[UIView alloc] initWithFrame:CGRectMake(360, 45, 52, 32)];
        edit.accessibilityIdentifier = @"queue-edit-button";
        [page addSubview:edit];
        [controller viewDidAppear:NO];
        [controller viewDidLayoutSubviews];
        UIButton *button = (id)page.subviews.lastObject;
        HARNESS_CHECK(button.enabled && button.alpha == 1 && !sButtonNeedsDraw);

        NSUInteger before = source.prompts;
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(source.prompts == before + 1 && sPickingSegment && sPickWait != nil);
        HARNESS_CHECK(!button.enabled && button.alpha == 0.5 && !sButtonNeedsDraw);

        // Lock while the queue page stays attached; completion finishes playback state without redrawing UI.
        djApp.applicationState = UIApplicationStateBackground;
        if (look == 0) {
            SPTPlayerTrack *landed = song(@"lockedSet", @"spotify:track:lockedSet");
            [landed setValue:@{@"page_instance_id": @"locked-page"} forKey:@"metadata"];
            [source.state setValue:landed forKey:@"track"];
            queue.track = landed;
            send(source.state);
        } else {
            [sPickWait.timer fire];
        }
        HARNESS_CHECK(!sPickingSegment && sPickWait == nil);
        HARNESS_CHECK(!button.enabled && button.alpha == 0.5 && sButtonNeedsDraw);

        // Becoming active performs the deferred button redraw.
        djApp.applicationState = UIApplicationStateActive;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        HARNESS_CHECK(button.enabled && button.alpha == 1 && !sButtonNeedsDraw);

        // Leaving DJ while locked also defers hiding the button until active.
        djApp.applicationState = UIApplicationStateBackground;
        send(snapshot(@"spotify:album:outside"));
        HARNESS_CHECK(!sDJActive && button.alpha == 1 && button.userInteractionEnabled && sButtonNeedsDraw);
        djApp.applicationState = UIApplicationStateActive;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        HARNESS_CHECK(!button.alpha && !button.userInteractionEnabled && !sButtonNeedsDraw);
        [controller viewDidDisappear:NO];
    }
    djApp = nil;
}

typedef void (^Reply)(NSData *,NSURLResponse *,NSError *);
@interface InertTask : NSObject
@end
@implementation InertTask
- (void)resume {}
@end
static void artworkChecks(void) {
    NSMutableArray *replies = [NSMutableArray array];
    Method task = class_getInstanceMethod(NSURLSession.sharedSession.class,@selector(dataTaskWithURL:completionHandler:));
    IMP orig = method_setImplementation(task,imp_implementationWithBlock(^id(id session, NSURL *url, Reply reply) {
        [replies addObject:[reply copy]]; return [InertTask new];
    }));
    NSMutableArray *artists = [NSMutableArray array];
    Method artistTask = class_getInstanceMethod(NSURLSession.sharedSession.class,@selector(dataTaskWithRequest:completionHandler:));
    IMP originalArtist = method_setImplementation(artistTask,imp_implementationWithBlock(^id(id session, NSURLRequest *request, Reply reply) {
        [artists addObject:[reply copy]]; return [InertTask new];
    }));
    UIView *row = [UIView new], *art = [UIView new]; [row addSubview:art];
    art.accessibilityIdentifier = @"Encore.ImageView";
    row.accessibilityLabel = @"Intro";
    enter();
    loadCardAvatar(@"https://fixture.invalid/old");
    SPTPlayerTrack *untitled = song(@"cover",@"spotify:track:cover");
    askName(SGURIString(untitled.URI));
    send(snapshot(@"spotify:album:other")); enter();
    sCardTitle = @"Intro";
    loadCardAvatar(@"https://fixture.invalid/new");
    askName(SGURIString(untitled.URI));
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2,2)];
    NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:CGRectMake(0,0,2,2)]; }];
    ((Reply)replies[0])(png,nil,nil); drain(); drawAvatarInRow(row);
    HARNESS_CHECK(!art.subviews.count);
    ((Reply)replies[1])([@"{\"title\":\"stale\"}" dataUsingEncoding:NSUTF8StringEncoding],nil,nil);
    ((Reply)artists[0])([@"<title>Song by Stale | Spotify</title>" dataUsingEncoding:NSUTF8StringEncoding],nil,nil);
    drain();
    SPTPlayerTrack *display = withoutCard(untitled);
    HARNESS_CHECK(!display.metadata[@"title"] && !display.metadata[@"artist_name"]);
    ((Reply)replies[2])(png,nil,nil);
    ((Reply)replies[3])([@"{\"title\":\"Fresh\"}" dataUsingEncoding:NSUTF8StringEncoding],nil,nil);
    ((Reply)artists[1])([@"<title>Song by Current | Spotify</title>" dataUsingEncoding:NSUTF8StringEncoding],nil,nil);
    drain(); drawAvatarInRow(row);
    display = withoutCard(untitled);
    HARNESS_CHECK([display.metadata[@"title"] isEqual:@"Fresh"] && [display.metadata[@"artist_name"] isEqual:@"Current"]);
    HARNESS_CHECK([(UIImageView *)art.subviews.firstObject image]);
    method_setImplementation(task,orig);
    method_setImplementation(artistTask,originalArtist);
    UIView *card = [UIView new]; card.accessibilityIdentifier = @"Components.UI.HomeCard";
    card.accessibilityLabel = @"DJ, Playlist, Spotify";
    UIImageView *native = [[UIImageView alloc] initWithImage:[UIImage imageWithData:png]];
    BOOL retry = NO;
    HARNESS_CHECK(!SGDJArtworkIsConfirmedCard(card) && !SGDJArtworkNeedsPlaceholder(card,native,1,&retry) && !retry);
    native.image = nil;
    HARNESS_CHECK(!SGDJArtworkNeedsPlaceholder(card,native,2,&retry) && retry);
    HARNESS_CHECK(SGDJArtworkNeedsPlaceholder(card,native,3,&retry));
    native.image = [UIImage imageWithData:png];
    HARNESS_CHECK(!SGDJArtworkNeedsPlaceholder(card,native,4,&retry));
    native.image = nil; card.accessibilityLabel = @"DJ, Playlist, Listener";
    HARNESS_CHECK(!SGDJArtworkNeedsPlaceholder(card,native,6,&retry) && !retry);
}
static void pairedReaders(BOOL tableFirst,BOOL mainWins) {
    send(snapshot(SGDJContextURI));
    queue.track = source.state.track; queue.revision = @"r2"; queue.nextTracks = @[song(@"q1",@"spotify:track:one")];
    source.physicalQueue = queue;
    UITableView *table = [UITableView new]; attach(table);
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.view = table; [vc viewDidAppear:NO];
    __block NSUInteger tableDeliveries = 0;
    reader.onRows = ^{ tableDeliveries++; };
    NSMutableArray *other = [NSMutableArray array];
    dispatch_block_t notifyOther = ^{
        deliverQueue(other,source,queue,^(id receiver,id player,id envelope){ [receiver addObject:envelope]; });
    };
    DJQueueSnapshot *first = [queue copy];
    if (mainWins) { first.revision = @"r1"; first.nextTracks = @[song(@"qold",@"spotify:track:old")]; }
    dispatch_semaphore_t sent = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        if (!tableFirst) notifyOther();
        [reader player:source queueDidChange:first];
        if (tableFirst && !mainWins) notifyOther();
        dispatch_semaphore_signal(sent);
    });
    HARNESS_CHECK(!dispatch_semaphore_wait(sent,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
    if (mainWins) notifyOther();
    drain();
    HARNESS_CHECK(tableDeliveries == 1 && [displayUID(table,row(0)) isEqual:@"q1"]);
    [vc tableView:table didSelectRowAtIndexPath:row(0)];
    HARNESS_CHECK(vc.nativeTaps == 1 && [vc.tappedUID isEqual:@"q1"]);
    HARNESS_CHECK(other.count == 1 && [[other.firstObject revision] isEqual:@"r2"] &&
        ([[[other.firstObject nextTracks] valueForKey:@"UID"] isEqual:@[@"q1",@"a",@"b",@"c"]]));
}
static void reviewGesture(NSString *name) {
    NSArray *hand = @[song(@"q1",@"spotify:track:one"),song(@"q2",@"spotify:track:two"),song(@"q3",@"spotify:track:three")];
    __block DJQueueSnapshot *held;
    if ([name isEqual:@"ordinary-forward"]) {
        ordinaryDelivery(hand); queue.revision = nil;
        deliverQueue([NSObject new],source,queue,^(id receiver,id p,id snapshot){ held = [snapshot copy]; });
    }
    BOOL prefix = [name isEqual:@"physical-generation"] || [name isEqual:@"hidden-selection"];
    if ([name isEqual:@"fresh-passage"]) {
        SPTPlayerState *state = snapshot(SGDJContextURI);
        queue.track = state.track; queue.nextTracks = hand; (void)rows();
        send(state);
        DJQueueSnapshot *fresh = [DJQueueSnapshot new]; fresh.track = state.track; fresh.revision = @"r2";
        fresh.nextTracks = @[song(@"qnew",@"spotify:track:latest")]; queue = fresh; source.physicalQueue = fresh;
    } else {
        queue.nextTracks = prefix ? hand : held ? @[song(@"qnew",@"spotify:track:latest")] : @[]; enter();
    }
    DJTable *table = [DJTable new]; attach(table); id<DJFixtureSource> ds = dataSource;
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.view = [UIView new]; [vc.view addSubview:table]; [vc viewDidAppear:NO];
    void (^lift)(NSInteger,NSInteger) = ^(NSInteger from,NSInteger to){
        [vc tableView:table willBeginReorderingRowAtIndexPath:row(from)];
        [vc tableView:table targetIndexPathForMoveFromRowAtIndexPath:row(from) toProposedIndexPath:row(to)];
    };
    void (^drop)(NSInteger,NSInteger) = ^(NSInteger from,NSInteger to){
        [ds tableView:table moveRowAtIndexPath:row(from) toIndexPath:row(to)];
    };
    if (held) {
        [reader player:source queueDidChange:held]; HARNESS_CHECK([displayUID(table,row(0)) isEqual:@"qnew"]);
    } else if ([name isEqual:@"fresh-passage"]) {
        (void)rows(); HARNESS_CHECK([displayUID(table,row(0)) isEqual:@"qnew"]);
        [vc tableView:table didSelectRowAtIndexPath:row(0)];
        HARNESS_CHECK(vc.nativeTaps == 1 && [vc.tappedUID isEqual:@"qnew"]);
    } else if ([name isEqual:@"terminal-owner"]) {
        lift(1,2); [vc tableView:table didCancelReorderingRowAtIndexPath:row(1)];
        ordinaryDelivery(hand); (void)rows(); lift(1,2); drop(1,2); HARNESS_CHECK(ds.nativeMoves == 1);
        queue.nextTracks = @[]; enter(); lift(1,2); [vc tableView:table didCancelReorderingRowAtIndexPath:row(1)];
        lift(1,2); drop(1,2); [vc tableView:table didEndReorderingRowAtIndexPath:row(2)];
        HARNESS_CHECK(([[reader.rows valueForKey:@"UID"] isEqual:@[@"a",@"c",@"b"]]) && ds.nativeMoves == 1 && !source.writes);
        ordinaryDelivery(hand); (void)rows(); drop(0,2); HARNESS_CHECK(ds.nativeMoves == 2);
    } else if ([name isEqual:@"worker-delivery"]) {
        DJQueueSnapshot *fresh = [queue copy]; fresh.nextTracks = hand; fresh.revision = @"r2"; source.physicalQueue = fresh;
        dispatch_semaphore_t delivered = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            [reader player:source queueDidChange:fresh]; dispatch_semaphore_signal(delivered);
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(delivered,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
        drain();
        [vc tableView:table didSelectRowAtIndexPath:row(0)]; HARNESS_CHECK(vc.nativeTaps == 1 && [vc.tappedUID isEqual:@"q1"]);
        lift(1,0); drop(1,0);
        DJQueueSnapshot *written = source.physicalQueue;
        HARNESS_CHECK(source.writes == 1 && [written.revision isEqual:@"r2"] &&
            ([[written.nextTracks valueForKey:@"UID"] isEqual:@[@"q2",@"q1",@"q3"]]));
        [SGDJFixture show:@[@"q2",@"b",@"q1",@"q3",@"a",@"c"] on:ds];
        DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
        pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan]; drain();
        HARNESS_CHECK(([[reader.rows valueForKey:@"UID"] isEqual:@[@"q2",@"q1",@"q3",@"a",@"c"]]) && source.writes == 1);
    } else if ([name isEqual:@"pending-player"]) {
        DJSource *replacement = [DJSource new]; replacement.state = snapshot(@"spotify:album:ordinary");
        dispatch_semaphore_t sent = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            [platform player:replacement stateDidChange:replacement.state]; dispatch_semaphore_signal(sent);
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(sent,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
        [vc tableView:table didSelectRowAtIndexPath:row(1)]; HARNESS_CHECK(!source.jumps); drain();
    } else if ([name isEqual:@"hidden-selection"] || [name isEqual:@"reentrant-clear"]) {
        UIControl *close = [UIControl new], *remove = [UIControl new];
        close.accessibilityIdentifier = @"queue-close-edit-button"; remove.accessibilityIdentifier = @"queue-edit-toolbar-remove";
        [vc.view addSubview:close]; [vc.view addSubview:remove];
        UIControl *clear = installClear(vc,prefix ? nil : ^{ ordinaryDelivery(hand); });
        [vc tableView:table didSelectRowAtIndexPath:row(0)];
        if (prefix) {
            HARNESS_CHECK([vc.nativeSelection containsObject:@"q1"]);
            [SGDJFixture show:@[@"q2",@"q3"] on:ds]; [clear removeFromSuperview];
            ordinaryDelivery(hand); (void)rows();
            [vc tableView:table didSelectRowAtIndexPath:row(1)]; [vc noop:remove];
            HARNESS_CHECK(([[[source.physicalQueue nextTracks] valueForKey:@"UID"] isEqual:@[@"q1",@"q3"]]));
        } else {
            [remove sendAction:@selector(noop:) to:vc forEvent:nil];
            HARNESS_CHECK(!source.writes && !source.jumps && [SGURIString(source.state.contextURI) isEqual:@"spotify:album:ordinary"]);
        }
    } else if ([name isEqual:@"anchor-change"]) {
        reportCurrent(source.state.track,[source.state.future arrayByAddingObject:song(@"d",@"spotify:track:four")]); (void)rows();
        lift(1,2); [SGDJFixture show:@[@"a",@"d",@"b",@"c"] on:ds]; drop(1,2); drain();
        HARNESS_CHECK(([[reader.rows valueForKey:@"UID"] isEqual:@[@"a",@"b",@"c",@"d"]]) && !ds.nativeMoves && !source.writes);
    } else if ([name isEqual:@"physical-generation"]) {
        lift(1,0);
        DJQueueSnapshot *changed = [queue copy]; changed.nextTracks = @[hand[1],hand[0],hand[2]]; changed.revision = @"r2";
        dispatch_semaphore_t delivered = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            deliverQueue(reader,source,changed,^(id r,id p,id q){}); dispatch_semaphore_signal(delivered);
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(delivered,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
        drop(1,0); HARNESS_CHECK(!source.writes);
        queue.revision = @"r3"; (void)rows(); drain();
        __block void (^reply)(id); source.fetch = ^(void (^callback)(id)){ reply = callback; };
        lift(1,0); drop(1,0); HARNESS_CHECK(reply);
        table.hidden = YES; DJTable *other = [DJTable new]; [vc.view addSubview:other]; attach(other); [vc viewDidLayoutSubviews];
        other.hidden = YES; table.hidden = NO; dataSource = ds; [vc viewDidLayoutSubviews];
        reply(queue); HARNESS_CHECK(!source.writes);
    } else if ([name isEqual:@"no-source"]) {
        DJQueueSnapshot *wrong = [queue copy]; wrong.track = song(@"other",@"spotify:track:other"); wrong.nextTracks = source.state.future;
        [reader player:source queueDidChange:wrong];
        DJPan *pan = [DJPan new]; [table addGestureRecognizer:pan];
        pan.phase = UIGestureRecognizerStateBegan; [vc onSwipePanGestureWithGesture:pan];
        pan.phase = UIGestureRecognizerStateEnded; [vc onSwipePanGestureWithGesture:pan]; drain();
        HARNESS_CHECK([displayUID(table,row(1)) isEqual:@"c"] && [table numberOfRowsInSection:0] == 2);
        SPTPlayerTrack *fresh = song(@"fresh",@"spotify:track:fresh"); [fresh setValue:@{@"page_instance_id":@"page2"} forKey:@"metadata"];
        reportCurrent(fresh,[source.state.future subarrayWithRange:NSMakeRange(0,2)]); (void)rows();
        lift(1,0); [reader player:source queueDidChange:wrong];
        [SGDJFixture show:@[@"unknown",@"b"] on:ds]; drop(1,0); drain();
        HARNESS_CHECK([displayUID(table,row(0)) isEqual:@"a"] && [displayUID(table,row(1)) isEqual:@"b"] && !source.writes);
    } else {
        vc.adjusted = row(1); lift(0,2); drop(0,1);
        HARNESS_CHECK(([[reader.rows valueForKey:@"UID"] isEqual:@[@"b",@"a",@"c"]]) && !source.writes && !ds.nativeMoves);
    }
}
int main(int argc, char **argv) {
    @autoreleasepool {
        countObjCAppends();
        platform = [_TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation new];
        source = [DJSource new]; queue = [DJQueueSnapshot new]; queue.nextTracks = @[]; reader = [DJReader new];
        NSString *scenario = @(argv[1]);
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyDJQueueSession];
        if ([scenario hasPrefix:@"paired-"]) pairedReaders(![scenario isEqual:@"paired-other-first"],[scenario isEqual:@"paired-main-wins"]);
        else if ([scenario hasPrefix:@"review-"]) reviewGesture([scenario substringFromIndex:@"review-".length]);
        else if ([scenario isEqual:@"platform"]) { nativeDJEdits(); source = [DJSource new]; platformChecks(); sheetFences(YES); }
        else if ([scenario isEqual:@"rejection"]) rejection();
        else if ([scenario isEqual:@"hidden-physical"]) hiddenPhysical();
        else if ([scenario isEqual:@"card-gesture"]) cardGesture();
        else if ([scenario isEqual:@"determinate"]) determinateGestures();
        else if ([scenario hasPrefix:@"nav-"]) navigation(scenario);
        else if ([scenario hasPrefix:@"jump-redraw-"]) jumpDuringRedraw([scenario hasSuffix:@"manual"]);
        else if ([scenario hasPrefix:@"natural-"]) naturalArrival([scenario hasSuffix:@"copy"]);
        else if ([scenario hasPrefix:@"crossing-"]) crossing([scenario hasSuffix:@"reentry"]);
        else if ([scenario hasPrefix:@"retry-"]) retryPreparation([scenario hasSuffix:@"pause"]);
        else if ([scenario hasPrefix:@"retire-"]) {
            retirement([scenario hasSuffix:@"overtake"]);
            if ([scenario hasSuffix:@"expiry"]) laterProofDuringFetch();
        }
        else if ([scenario hasPrefix:@"disjoint"]) disjointIDs([scenario hasSuffix:@"prefetch"]);
        else if ([scenario hasPrefix:@"paused-transitions"]) pausedTransitions(![scenario hasSuffix:@"stalled"]);
        else if ([scenario isEqual:@"forwarded"]) forwarded();
        else if ([scenario hasPrefix:@"replace-table-"]) replacedTable([scenario hasSuffix:@"prefix"]);
        else if ([scenario hasPrefix:@"toolbar-"]) toolbar(scenario);
        else if ([scenario hasPrefix:@"ordinary-"]) ordinaryPartial([scenario hasSuffix:@"unmapped"]);
        else if ([scenario hasPrefix:@"copies"]) copyChecks(scenario);
        else if ([scenario hasPrefix:@"hand-"]) handChecks(scenario);
        else if ([scenario hasPrefix:@"prepared-"]) restoredCopy([scenario isEqual:@"prepared-match"]);
        else if ([scenario isEqual:@"unconfirmed"]) unconfirmedTap();
        else if ([scenario isEqual:@"edit-lifetime"]) editLifetime();
        else if ([scenario isEqual:@"remote-next"]) { remoteNext(); sheetFences(NO); }
        else if ([scenario isEqual:@"native-set"]) { nativeSet(); sheets(); }
        else if ([scenario isEqual:@"locked-pick"]) lockedPickChecks();
        else if ([scenario isEqual:@"baseline"]) baselineChecks();
        else if ([scenario isEqual:@"landing"]) segmentArrival();
        else if ([scenario isEqual:@"physical-move"]) physicalMove();
        else if ([scenario hasPrefix:@"replacements"]) replacements([scenario containsString:@"reverse"],[scenario containsString:@"leave"]);
        else if ([scenario hasPrefix:@"receipt"]) receiptChecks([scenario hasSuffix:@"async"]);
        else if ([scenario hasPrefix:@"edits"]) { reader.async = [scenario hasSuffix:@"async"]; editChecks(); }
        else if ([scenario isEqual:@"artwork"]) artworkChecks();
        else restoreCheck(scenario);
        HARNESS_CHECK(!objcAppends);
        printf("PASS DJ %s\n",argv[1]); return 0;
    }
}
