#import "../harness-wait.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import <AVFoundation/AVFoundation.h>
#import "graph-meter.h"
#import <stdatomic.h>
#undef AVQueuePlayer

@interface CoverPipeline : NSObject
@property(nonatomic, weak) AVQueuePlayer *player;
@property(nonatomic, weak) AVPlayerLayer *layer;
@property(nonatomic, weak) UIView *host;
@property(atomic) BOOL paused, emptied, stoppedLooping;
@end
@implementation CoverPipeline
@end
@interface MeasuredCoverPlayer ()
@property(nonatomic, strong) CoverPipeline *pipeline;
@end
static CoverPipeline *latest;
static _Atomic NSUInteger allocatedGraphs;
static NSUInteger peakAllocated;
static BOOL reduced, autoplay = YES;
BOOL CoverFixtureReduced(void) { return reduced; }
BOOL CoverFixtureAutoplay(void) { return autoplay; }
@implementation MeasuredCoverPlayer
- (instancetype)init {
    if ((self = [super init])) {
        NSUInteger live = ++allocatedGraphs;
        peakAllocated = MAX(peakAllocated, live);
        HARNESS_CHECK(peakAllocated <= 1);
        latest = self.pipeline = [CoverPipeline new];
        latest.player = self;
    }
    return self;
}
- (void)pause { [super pause]; self.pipeline.paused = YES; }
- (void)removeAllItems { [super removeAllItems]; self.pipeline.emptied = YES; }
- (void)dealloc { allocatedGraphs--; }
@end
@implementation MeasuredCoverLooper {
    CoverPipeline *_pipeline;
}
- (instancetype)initWithPlayer:(AVQueuePlayer *)player templateItem:(AVPlayerItem *)item timeRange:(CMTimeRange)range {
    if ((self = [super initWithPlayer:player templateItem:item timeRange:range])) _pipeline = ((MeasuredCoverPlayer *)player).pipeline;
    return self;
}
- (void)disableLooping { [super disableLooping]; _pipeline.stoppedLooping = YES; }
@end
static NSString *activeGraphField(void) {
    @autoreleasepool {
        SGRAnimatedCovers *arbiter = SGRExtraCovers();
        for (NSString *key in @[@"player", @"loop", @"layer", @"lease"])
            if ([arbiter valueForKey:key]) return key;
        if (!latest) return nil;
        if (!latest.paused) return @"!latest.paused";
        if (!latest.emptied) return @"!latest.emptied";
        if (!latest.stoppedLooping) return @"!latest.stoppedLooping";
        if (latest.player.rate != 0) return @"latest.player.rate";
        if (latest.player.items.count) return @"latest.player.items.count";
        if (latest.layer.player) return @"latest.layer.player";
        if (latest.layer.superlayer) return @"latest.layer.superlayer";
        return nil;
    }
}
static AVPlayerLayer *video(UIView *host);
static void assertInactiveAt(UIView *host, const char *file, int line) {
    NSString *field = activeGraphField();
    if (field) HarnessFail(file, line, @"active cover graph: %@", field);
    if (video(host)) HarnessFail(file, line, @"!video(host)");
}
#define assertInactive(host) assertInactiveAt(host, __FILE__, __LINE__)
void CoverFixtureAwaitRelease(void) { HARNESS_AWAIT(allocatedGraphs == 0); }
@interface MeasuredHeroPlayer : AVQueuePlayer
@end
@implementation MeasuredHeroPlayer
- (instancetype)init { assertInactive(latest.host); return [super init]; }
@end

static NSString *const albumA = @"spotify:album:0000000000000000000001";
static NSString *const albumB = @"spotify:album:0000000000000000000002";
const CGFloat SGRRadiusArtwork = 12, SGRRadiusCover = 8;
UIColor *SGRHairline(void) { return UIColor.separatorColor; }
UIView *SGRGlassInside(UIView *control, const void *key, CGFloat side) {
    HARNESS_FAIL(@"ordinary Library artwork unexpectedly requested an action pane");
}
void SGShapeGlass(UIView *pane, CGFloat radius, BOOL capsule) {
    HARNESS_FAIL(@"ordinary Library artwork unexpectedly shaped an action pane");
}
static NSUInteger reads, matches, deliveries;
static BOOL holdRead;
void CoverFixtureBarLayout(UIView *, BOOL);
void CoverFixtureClose(UIView *, BOOL, BOOL, BOOL (^)(void), AVPlayer *(^)(void));
void CoverFixtureAppearance(UIView *, BOOL, BOOL (^)(void));
void CoverFixtureAttachedClose(UIView *, dispatch_block_t, BOOL (^)(void));
void CoverFixtureArtist(UICollectionViewCell *);
unsigned CoverFixtureGreen(UIView *);
extern NSString *const fixtureDigest;
NSURL *fixtureAddress(BOOL);
static dispatch_block_t heldRead;
static NSURL *clip(void) { return [NSBundle.mainBundle URLForResource:@"cover" withExtension:@"mp4"]; }
NSArray *SGMotionSourceOrder(void) { return @[@"track"]; }
NSString *fixtureUnique(NSString *key) {
    matches++;
    return SGAlbumCoverUniqueAlbum(key);
}
SGMotionTicket *fixturePeek(NSString *album, NSURL *trackAddress, void (^done)(SGLocalCoverResult, NSURL *)) {
    reads++;
    BOOL hold = holdRead;
    holdRead = NO;
    return SGAlbumCoverPeek(album, trackAddress, ^(SGLocalCoverResult result, NSURL *file) {
        dispatch_block_t deliver = ^{ @autoreleasepool { deliveries++; done(result, file); } };
        if (hold) heldRead = deliver; else deliver();
    });
}
@interface _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer : UICollectionViewCell
@end
@implementation _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
@end

static AVPlayerLayer *video(UIView *host) {
    for (CALayer *layer in host.layer.sublayers) if ([layer isKindOfClass:AVPlayerLayer.class]) {
        @autoreleasepool {
            AVPlayerLayer *videoLayer = (id)layer;
            MeasuredCoverPlayer *extra = (id)videoLayer.player;
            if ([extra isKindOfClass:MeasuredCoverPlayer.class]) {
                extra.pipeline.host = host;
                extra.pipeline.layer = videoLayer;
            }
        }
        return (id)layer;
    }
    for (UIView *sub in host.subviews) { AVPlayerLayer *layer = video(sub); if (layer) return layer; }
    return nil;
}
static void setting(BOOL on) {
    extras = on;
    @autoreleasepool { [NSNotificationCenter.defaultCenter postNotificationName:SGRExtraCoverPreferencesChanged object:nil]; }
    if (!on) { assertInactive(latest.host); CoverFixtureAwaitRelease(); }
}
static void turn(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    HARNESS_AWAIT(done);
}
void CoverFixtureAssertVeto(UIView *unit) {
    UIView *art = [[UIImageView alloc] initWithFrame:CGRectMake(30,80,48,48)];
    [unit addSubview:art];
    NSUInteger before = reads;
    [SGRExtraCovers() bind:art parent:art frame:art.bounds radius:0 album:albumA occurrence:albumA bar:NO valid:^BOOL { return YES; }];
    turn();
    HARNESS_CHECK(reads == before && !video(art));
    [SGRExtraCovers() forget:art]; [art removeFromSuperview];
}
@interface CoverScrollWitness : NSObject <UIScrollViewDelegate>
@property(nonatomic) BOOL lifted, coast, ended;
@end
@implementation CoverScrollWitness
- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate { _lifted = YES; _coast = decelerate; }
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll { _ended = YES; }
@end
@interface UIScrollView (CoverFixtureDrive)
- (void)_simulateScrollWithTranslation:(CGPoint)translation duration:(NSTimeInterval)duration
    willBeginDragging:(dispatch_block_t)begin didEndDragging:(dispatch_block_t)lift
    willBeginDecelerating:(dispatch_block_t)coast didEndDecelerating:(dispatch_block_t)end;
@end
@interface UITableView (CoverFixtureReorder)
- (BOOL)_beginReorderingForCell:(UITableViewCell *)cell touch:(UITouch *)touch;
- (void)_draggingReorderingCell:(UITableViewCell *)cell yDelta:(CGFloat)delta touch:(UITouch *)touch;
- (void)_endReorderingForCell:(UITableViewCell *)cell wasCancelled:(BOOL)cancelled animated:(BOOL)animated;
@end
@interface UITouch (CoverFixtureLocation)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)_setLocationInWindow:(CGPoint)point resetPrevious:(BOOL)reset;
@end
static void fling(UIScrollView *scroll, BOOL (^gate)(void)) {
    CoverScrollWitness *witness = [CoverScrollWitness new];
    scroll.delegate = witness;
    __block BOOL dragged = NO, coasting = NO;
    [scroll _simulateScrollWithTranslation:CGPointMake(0,-160) duration:.18 willBeginDragging:^{ dragged = scroll.dragging; }
        didEndDragging:^{} willBeginDecelerating:^{ coasting = YES; } didEndDecelerating:^{}];
    HARNESS_AWAIT(dragged);
    HARNESS_AWAIT(gate());
    HARNESS_AWAIT(witness.lifted);
    HARNESS_CHECK(witness.coast);
    HARNESS_AWAIT(coasting);
    HARNESS_CHECK(gate());
    HARNESS_AWAIT(witness.ended);
    HARNESS_CHECK(scroll.delegate == witness);
    scroll.delegate = nil;
}
static void checkSheet(void) {
    player = [QueuePlayer new];
    player.currentQueue = [QueueSnapshot new];
    QueueTrack *first = song(@"first", @"First"), *second = song(@"second", @"Second");
    [first setValue:@{@"album_uri":albumB} forKey:@"metadata"];
    [second setValue:@{@"album_uri":albumA} forKey:@"metadata"];
    player.currentQueue.nextTracks = @[first, second];
    state = [QueueState new]; state.playbackId = @"one"; state.queueRevision = @"1";
    player.currentQueue.track = song(@"playing", @"Playing");
    [state setValue:player.currentQueue.track forKey:@"track"];
    setting(NO);
    SGRPlayerShowQueue(window.rootViewController.view, YES);
    HARNESS_AWAIT(window.rootViewController.presentedViewController != nil);
    SGRPlayerQueueController *list = (id)((UINavigationController *)window.rootViewController.presentedViewController).topViewController;
    UITableView *table = list.tableView;
    HARNESS_AWAIT(table.numberOfSections && [table numberOfRowsInSection:table.numberOfSections-1] == 2);
    NSInteger section = table.numberOfSections - 1;
    NSIndexPath *a = row(section,0), *b = row(section,1);
    HARNESS_CHECK(!table.editing && ![table.dataSource tableView:table canMoveRowAtIndexPath:b] && !video(table));
    setting(YES);
    HARNESS_AWAIT(video([table cellForRowAtIndexPath:b].contentView).readyForDisplay);
    HARNESS_CHECK(!table.editing && !findReorderControl([table cellForRowAtIndexPath:b]));
    HARNESS_CHECK(!video([table cellForRowAtIndexPath:a].contentView));
    @autoreleasepool { table.hidden = YES; [CATransaction flush]; }
    assertInactive(table);
    CoverFixtureAwaitRelease();
    table.hidden = NO;
    HARNESS_AWAIT(video([table cellForRowAtIndexPath:b].contentView).readyForDisplay);
    @autoreleasepool { [list.navigationController pushViewController:[UIViewController new] animated:NO]; [CATransaction flush]; }
    HARNESS_AWAIT(!list.view.window);
    assertInactive(table);
    CoverFixtureAwaitRelease();
    [list.navigationController popViewControllerAnimated:NO];
    HARNESS_AWAIT(video([table cellForRowAtIndexPath:b].contentView).readyForDisplay);
    HARNESS_AWAIT(!list.navigationController.transitionCoordinator && !list.transitionCoordinator);
    player.currentQueue.nextTracks = @[second, first];
    report(@"2");
    HARNESS_AWAIT([list trackAt:a] == second && video([table cellForRowAtIndexPath:a].contentView).readyForDisplay);
    HARNESS_CHECK(!video([table cellForRowAtIndexPath:b].contentView));
    [window.rootViewController dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!window.rootViewController.presentedViewController);
    assertInactive(table); CoverFixtureAwaitRelease();
    list = [[SGRPlayerQueueController alloc] initMusicStyle];
    window.rootViewController = list;
    table = list.tableView;
    HARNESS_AWAIT(table.numberOfSections && [table numberOfRowsInSection:table.numberOfSections-1] == 2);
    section = table.numberOfSections - 1;
    a = row(section,0); b = row(section,1);
    HARNESS_CHECK(!video(table));
    HARNESS_CHECK(table.editing && [table.dataSource tableView:table canMoveRowAtIndexPath:b]);
    UIView *grip = findReorderControl([table cellForRowAtIndexPath:b]);
    HARNESS_CHECK(grip.window && !grip.hidden);
    UIWindow *sheetWindow = grip.window;
    CGPoint handle = [grip convertPoint:CGPointMake(CGRectGetMidX(grip.bounds),CGRectGetMidY(grip.bounds)) toView:sheetWindow];
    HARNESS_CHECK([[sheetWindow hitTest:handle withEvent:nil] isDescendantOfView:grip]);
#if !TARGET_OS_MACCATALYST
    CGFloat distance = CGRectGetMidY([table rectForRowAtIndexPath:b]) - CGRectGetMidY([table rectForRowAtIndexPath:a]);
    UITableViewCell *dragged = [table cellForRowAtIndexPath:b];
    UITouch *touch = [UITouch new];
    [touch setWindow:sheetWindow]; [touch setView:grip];
    [touch _setLocationInWindow:handle resetPrevious:YES];
    HARNESS_CHECK([table _beginReorderingForCell:dragged touch:touch]);
    HARNESS_CHECK([[list valueForKey:@"reordering"] boolValue]);
    HARNESS_CHECK(!video(table));
    [touch _setLocationInWindow:CGPointMake(handle.x,handle.y-distance) resetPrevious:NO];
    [table _draggingReorderingCell:dragged yDelta:-distance touch:touch];
    [table _endReorderingForCell:dragged wasCancelled:NO animated:NO];
    HARNESS_AWAIT(player.moves == 1);
    HARNESS_CHECK(( [player.sentNextTracks isEqual:@[first, second]] ));
    player.currentQueue.nextTracks = player.sentNextTracks;
    report(@"3");
    HARNESS_AWAIT([list trackAt:a] == first && ![[list valueForKey:@"reordering"] boolValue]);
    HARNESS_CHECK(!video(table));
#endif
    SGRPlayerShowQueue(window.rootViewController.view, YES);
    HARNESS_AWAIT(window.rootViewController.presentedViewController != nil);
    list = (id)((UINavigationController *)window.rootViewController.presentedViewController).topViewController;
    table = list.tableView;
    HARNESS_AWAIT(video(table).readyForDisplay);
    NSIndexPath *playing = row(table.numberOfSections - 1, [player.currentQueue.nextTracks indexOfObject:second]);
    HARNESS_CHECK(video([table cellForRowAtIndexPath:playing].contentView).readyForDisplay && !table.editing);
    [list dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!window.rootViewController.presentedViewController);
    assertInactive(table); CoverFixtureAwaitRelease();
    UITableViewController *embedded = (id)SGRPlayerQueueList();
    window.rootViewController = embedded;
    [embedded.tableView layoutIfNeeded];
    HARNESS_AWAIT(embedded.tableView.visibleCells.count > 0);
    turn();
    for (UITableViewCell *cell in embedded.tableView.visibleCells) HARNESS_CHECK(!video(cell.contentView));
    setting(NO);
}
static UIImageView *rowImage(UIView *parent, CGFloat y, NSString *kind) {
    UICollectionViewCell *cell = [[_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer alloc]
        initWithFrame:CGRectMake(0,y,320,56)];
    cell.accessibilityIdentifier = kind;
    UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(0,0,48,48)];
    art.image = [UIImage systemImageNamed:@"square.fill"];
    SGFixtureTag(art.image, fixtureDigest);
    art.accessibilityIdentifier = @"Artwork.Row.Library";
    [cell.contentView addSubview:art];
    [parent addSubview:cell];
    [cell layoutIfNeeded];
    return art;
}
static void diffableLibrary(BOOL card) {
    UICollectionViewFlowLayout *flow = [UICollectionViewFlowLayout new];
    flow.itemSize = CGSizeMake(140,160);
    UICollectionView *grid = [[UICollectionView alloc] initWithFrame:CGRectMake(20,60,180,190) collectionViewLayout:flow];
    [window.rootViewController.view addSubview:grid];
    [grid registerClass:_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer.class forCellWithReuseIdentifier:@"card"];
    UICollectionViewDiffableDataSource *source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:grid
        cellProvider:^UICollectionViewCell *(UICollectionView *list, NSIndexPath *path, id item) {
            UICollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:path];
            UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(0,0,100,100)];
            cell.accessibilityIdentifier = card ? nil : @"Album.Row.Library";
            art.accessibilityIdentifier = card ? @"Components.UI.CardLibrary.Artwork" : @"Artwork.Row.Library";
            art.image = [UIImage systemImageNamed:@"square.fill"];
            SGFixtureTag(art.image, fixtureDigest);
            [cell.contentView addSubview:art];
            return cell;
        }];
    NSDiffableDataSourceSnapshot *snapshot = [NSDiffableDataSourceSnapshot new];
    [snapshot appendSectionsWithIdentifiers:@[@0]]; [snapshot appendItemsWithIdentifiers:@[card ? albumA : @"opaque-row"]];
    [source applySnapshot:snapshot animatingDifferences:NO];
    [grid layoutIfNeeded];
    HARNESS_AWAIT(grid.visibleCells.count == 1);
    NSUInteger before = reads;
    setting(YES); [grid.visibleCells.firstObject layoutSubviews]; turn();
    HARNESS_CHECK([source itemIdentifierForIndexPath:[grid indexPathForCell:grid.visibleCells.firstObject]]);
    if (card) HARNESS_CHECK(reads == before && !video(grid));
    else {
        HARNESS_AWAIT(video(grid).readyForDisplay);
        NSString *playlist = @"spotify:playlist:0000000000000000000001";
        before = reads;
        [snapshot deleteItemsWithIdentifiers:@[@"opaque-row"]];
        [snapshot appendItemsWithIdentifiers:@[playlist]];
        [source applySnapshot:snapshot animatingDifferences:NO];
        [grid layoutIfNeeded];
        HARNESS_AWAIT([[source itemIdentifierForIndexPath:[grid indexPathForCell:grid.visibleCells.firstObject]] isEqual:playlist]);
        [grid.visibleCells.firstObject layoutSubviews]; turn();
        HARNESS_CHECK(reads == before && !video(grid));
    }
    setting(NO); [grid removeFromSuperview];
}

static UIView *partView(UIView *parent, UIView *child, NSString *identifier) {
    child.frame = CGRectMake(0,0,48,48); child.accessibilityIdentifier = identifier;
    [parent addSubview:child]; return child;
}
static void artistAndRevision(void) {
    window.rootViewController = [UIViewController new];
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(20,70,240,64)];
    [window.rootViewController.view addSubview:cell];
    UIView *loaded = partView(cell.contentView, [UIView new], @"Components.UI.RetrievalRowElementUI_Loaded");
    UIView *row = partView(loaded, [UIView new], @"Encore.ListRow");
    UIView *leading = partView(row, [UIView new], @"track.LeadingView");
    UILabel *rank = (id)partView(leading, [UILabel new], nil); rank.text = @"1";
    UIImageView *art = (id)partView(row, [UIImageView new], @"Encore.ImageView");
    NSString *menuA = @"Components.UI.ContextMenuButton-0000000000000000000001";
    UIView *menu = partView(row, [UIView new], menuA);
    partView(row, [UIView new], @"Components.UI.PlayIndicator");
    [state.track setValue:@"spotify:track:0000000000000000000001" forKey:@"URI"];
    [state.track setValue:@{@"album_uri":albumA} forKey:@"metadata"];
    playingBars = @NO; setting(YES); holdRead = YES;
    CoverFixtureArtist(cell);
    HARNESS_AWAIT(heldRead != nil);
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    heldRead(); heldRead = nil;
    HARNESS_CHECK(!video(art));
    menu.accessibilityIdentifier = menuA;
    CoverFixtureArtist(cell);
    HARNESS_AWAIT(video(art).readyForDisplay);
    setting(NO); holdRead = YES; setting(YES); CoverFixtureArtist(cell);
    HARNESS_AWAIT(heldRead != nil);
    NSNumber *revision = SGAlbumCoverGeneration(albumA);
    HARNESS_CHECK(revision && SGAlbumCoverPeekRecord(albumA) && SGAlbumCoverRemove(albumA,nil));
    HARNESS_CHECK(![revision isEqual:SGAlbumCoverGeneration(albumA)] && !SGAlbumCoverPeekRecord(albumA));
    heldRead(); heldRead = nil;
    HARNESS_CHECK(!video(art));
    setting(NO);
}

static void missedRowScroll(void) {
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:window.bounds];
    scroll.contentSize = CGSizeMake(window.bounds.size.width, window.bounds.size.height * 3);
    scroll.decelerationRate = UIScrollViewDecelerationRateFast;
    [window.rootViewController.view addSubview:scroll];
    UIView *row = [[UIImageView alloc] initWithFrame:CGRectMake(0,80,48,48)];
    [scroll addSubview:row];
    setting(YES);
    NSUInteger before = deliveries;
    [SGRExtraCovers() bind:row parent:row frame:row.bounds radius:0 album:albumB occurrence:@"miss" bar:NO valid:^BOOL { return YES; }];
    HARNESS_AWAIT(deliveries > before);
    before = reads;
    fling(scroll, ^BOOL { return !video(row); });
    scroll.contentOffset = CGPointZero;
    turn();
    HARNESS_CHECK(reads == before);
    setting(NO);
    [scroll removeFromSuperview];
}

static void attachedClose(void) {
    UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(0,80,48,48)];
    UIView *root = window.rootViewController.view;
    [root addSubview:art];
    setting(YES);
    NSUInteger before = reads;
    CoverFixtureAttachedClose(root, ^{
        [SGRExtraCovers() bind:art parent:art frame:art.bounds radius:0 album:albumA occurrence:albumA bar:NO valid:^BOOL { return YES; }];
        turn(); HARNESS_CHECK(reads == before);
    }, ^BOOL { return video(art).readyForDisplay; });
    setting(NO); [art removeFromSuperview];
}

static void checkRowsAndBar(void) {
    HARNESS_AWAIT(UIApplication.sharedApplication.applicationState == UIApplicationStateActive && window.isKeyWindow);
    HARNESS_CHECK(clip());
    SGRAnimatedCovers *arbiter = SGRExtraCovers();
    diffableLibrary(YES);
    UIScrollView *outer = [[UIScrollView alloc] initWithFrame:window.bounds];
    outer.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    outer.contentSize = CGSizeMake(window.bounds.size.width,window.bounds.size.height * 3);
    outer.decelerationRate = UIScrollViewDecelerationRateFast;
    [window.rootViewController.view addSubview:outer];
    UIScrollView *inner = [[UIScrollView alloc] initWithFrame:outer.bounds];
    inner.scrollEnabled = NO;
    [outer addSubview:inner];
    // Keep the sampled rows below the simulator's top notification banner area.
    UIImageView *lower = rowImage(inner, 350, @"Album.Row.Library");
    UIImageView *top = rowImage(inner, 280, @"Album.Row.Library");
    UIImageView *mosaic = rowImage(inner, 210, @"Playlist.Row.Library");
    turn();
    HARNESS_CHECK(reads == 0 && matches == 0);
    setting(YES);
    [window layoutIfNeeded];
    HARNESS_AWAIT(video(top).readyForDisplay && CMTimeGetSeconds(video(top).player.currentTime) > 0);
    HARNESS_CHECK(!video(lower) && !video(mosaic));
    UIView *ancestor = top;
    while (ancestor && ![ancestor isKindOfClass:UICollectionViewCell.class]) ancestor = ancestor.superview;
    UICollectionViewCell *reused = (id)ancestor;
    [reused prepareForReuse];
    reused.accessibilityIdentifier = @"Playlist.Row.Library";
    [reused layoutSubviews];
    HARNESS_CHECK(!video(top));
    HARNESS_AWAIT(video(lower).readyForDisplay);
    reused.accessibilityIdentifier = @"Album.Row.Library";
    [reused layoutSubviews]; turn();
    HARNESS_CHECK(video(lower) && !video(top));
    lower.hidden = YES;
    HARNESS_CHECK(!video(lower));
    HARNESS_AWAIT(video(top).readyForDisplay);
    lower.hidden = NO;
    UIImageView *bar = [[UIImageView alloc] initWithImage:top.image];
    bar.frame = CGRectMake(0,500,48,48);
    bar.layer.cornerRadius = 24;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0,500,360,64)];
    [window.rootViewController.view addSubview:card];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(8,8,48,48)];
    holder.layer.cornerRadius = 4;
    bar.frame = holder.bounds;
    [card addSubview:holder]; [holder addSubview:bar];
    CoverFixtureBarLayout(card, NO);
    NSUInteger before = deliveries;
    [arbiter barImage:bar track:@"one" album:albumB keys:[NSSet setWithObject:fixtureDigest]];
    __weak AVPlayer *incumbent;
    @autoreleasepool { incumbent = video(top).player; }
    HARNESS_AWAIT(deliveries > before); turn();
    @autoreleasepool { HARNESS_CHECK(video(top).player == incumbent); }
    before = reads;
    [window layoutIfNeeded]; [arbiter changed]; turn();
    HARNESS_CHECK(before == reads);
    before = deliveries;
    [arbiter barImage:bar track:@"damaged" album:@"spotify:album:0000000000000000000004" keys:[NSSet setWithObject:fixtureDigest]];
    HARNESS_AWAIT(deliveries > before);
    @autoreleasepool { HARNESS_CHECK(incumbent && video(top).player == incumbent && !video(bar)); }
    before = deliveries;
    [arbiter barImage:bar track:@"cold" album:@"spotify:album:0000000000000000000003" keys:[NSSet setWithObject:fixtureDigest]];
    HARNESS_AWAIT(deliveries > before);
    @autoreleasepool { HARNESS_CHECK(video(top).player == incumbent); }
    [arbiter barImage:bar track:@"one" album:albumB keys:[NSSet setWithObject:fixtureDigest]];
    __block NSURL *handoff;
    SGMotionPeekFile(fixtureAddress(YES), ^(NSURL *url) { handoff = url; });
    HARNESS_AWAIT(handoff);
    __attribute__((objc_precise_lifetime)) AVPlayer *heldPlayer;
    @autoreleasepool { heldPlayer = video(top).player; }
    HARNESS_CHECK(heldPlayer);
    [arbiter resolved:handoff source:@"track" track:@"one" album:albumB];
    handoff = nil;
    HARNESS_AWAIT(!video(top));
    turn();
    assertInactive(bar);
    HARNESS_CHECK(allocatedGraphs == 1);
    heldPlayer = nil;
    HARNESS_AWAIT(video(bar).readyForDisplay);
    setting(NO);
    before = reads; turn(); HARNESS_CHECK(!video(bar) && reads == before);
    setting(YES);
    HARNESS_AWAIT(video(bar).readyForDisplay);
    [arbiter barImage:bar track:@"other" album:albumB keys:[NSSet setWithObject:fixtureDigest]];
    HARNESS_CHECK(!video(bar));
    HARNESS_AWAIT(video(top).readyForDisplay);
    [arbiter barImage:bar track:@"two" album:albumA keys:[NSSet setWithObject:fixtureDigest]];
    HARNESS_AWAIT(video(bar).readyForDisplay);
    @autoreleasepool { HARNESS_CHECK(video(bar).cornerRadius == 24 && !video(top) && video(bar).player.muted); }
    shape = SGRBarArtworkShapeRoundedSquare;
    CoverFixtureBarLayout(card, YES);
    HARNESS_CHECK(video(bar).cornerRadius == 8 && holder.clipsToBounds && !holder.layer.mask);
    shape = SGRBarArtworkShapeCircle;
    CoverFixtureBarLayout(card, NO);
    __weak AVPlayer *barPlayer;
    @autoreleasepool { barPlayer = video(bar).player; }
    @autoreleasepool { fling(outer, ^BOOL { return video(bar).player == barPlayer && barPlayer.rate > 0; }); }
    @autoreleasepool { HARNESS_CHECK(video(bar).player == barPlayer); }
    AVPlayer *(^playing)(void) = ^AVPlayer *{
        AVPlayerLayer *layer = video(bar);
        return layer.readyForDisplay && layer.player.rate > 0 ? layer.player : nil;
    };
    void (^close)(BOOL, BOOL) = ^(BOOL interactive, BOOL cancel) {
        HARNESS_AWAIT(playing());
        CoverPipeline *beforeCapture = latest;
        @autoreleasepool {
            CoverFixtureClose(window.rootViewController.view, interactive, cancel,
                              ^BOOL { return !video(bar) && !activeGraphField(); }, playing);
        }
        // The bar can own a new graph already; the graph revoked at capture must be gone.
        HARNESS_AWAIT(!beforeCapture.player && !beforeCapture.layer && playing());
    };
    close(NO, NO);
    for (NSNumber *cancel in @[@YES, @NO]) {
        close(YES, cancel.boolValue);
        @autoreleasepool { CoverFixtureAppearance(window.rootViewController.view, cancel.boolValue, ^BOOL { return !video(bar) && !activeGraphField(); }); }
        HARNESS_AWAIT(video(bar).readyForDisplay);
    }
    UIView *native = [[UIView alloc] initWithFrame:CGRectMake(8,8,71,40)];
    native.hidden = YES;
    [card addSubview:native];
    HARNESS_CHECK(video(bar));
    native.hidden = NO;
    HARNESS_CHECK(!video(bar));
    HARNESS_AWAIT(video(top).readyForDisplay);
    native.hidden = YES;
    HARNESS_AWAIT(video(bar).readyForDisplay);
    AVPlayerLayer *sibling = [AVPlayerLayer layer];
    @autoreleasepool { [card.layer addSublayer:sibling]; [CATransaction flush]; }
    HARNESS_CHECK(!video(bar));
    @autoreleasepool { native.hidden = NO; [sibling removeFromSuperlayer]; [CATransaction flush]; }
    HARNESS_AWAIT(video(top).readyForDisplay);
    SGAlbumCoverBindHost(top, nil, nil);
    SGAlbumCoverBindHost(top, @"row", albumA);
    HARNESS_AWAIT(SGAlbumCoverShowsSelection(top, @"row", albumA));
    unsigned plain = CoverFixtureGreen(top);
    UIView *rowView = top.superview;
    UIView *indicator = [[UIView alloc] initWithFrame:top.frame];
    [rowView addSubview:indicator];
    playingBars = @YES;
    SGRArtworkBars(reused, rowView, top, indicator);
    unsigned dimmed = CoverFixtureGreen(top);
    HARNESS_CHECK(dimmed + 10 < plain);
    SGRWithdrawBars(reused);
    HARNESS_CHECK(CoverFixtureGreen(top) > dimmed + 10);
    @autoreleasepool { fling(outer, ^BOOL { return !video(top) && !video(lower) && !activeGraphField() && allocatedGraphs == 0 && top.image; }); }
    HARNESS_AWAIT(video(top).readyForDisplay);
    SGRHeaderClip *hero = [[SGRHeaderClip alloc] initWithFile:clip() appearance:^(BOOL shown, BOOL entrance) {}];
    @autoreleasepool { [hero updateVisible:YES active:YES mayPlay:NO]; }
    assertInactive(top);
    CoverFixtureAwaitRelease();
    turn(); HARNESS_CHECK(!video(lower));
    [hero invalidate];
    HARNESS_AWAIT(video(top).readyForDisplay);
    @autoreleasepool {
        __attribute__((objc_precise_lifetime)) NSObject *owner = [NSObject new];
        @autoreleasepool { [arbiter claim:owner active:YES]; }
        assertInactive(top);
        CoverFixtureAwaitRelease(); turn();
        owner = nil;
    }
    HARNESS_AWAIT(video(top).readyForDisplay);
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
            UIAccessibilityReduceMotionStatusDidChangeNotification, UIAccessibilityVideoAutoplayStatusDidChangeNotification,
            NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification]) {
        reduced = [name isEqual:UIAccessibilityReduceMotionStatusDidChangeNotification];
        autoplay = ![name isEqual:UIAccessibilityVideoAutoplayStatusDidChangeNotification];
        Method method = NULL;
        IMP previous = NULL, injected = NULL;
        if ([name isEqual:NSProcessInfoPowerStateDidChangeNotification]) {
            method = class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo), @selector(isLowPowerModeEnabled));
            injected = imp_implementationWithBlock(^BOOL(id obj) { return YES; });
        } else if ([name isEqual:NSProcessInfoThermalStateDidChangeNotification]) {
            method = class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo), @selector(thermalState));
            injected = imp_implementationWithBlock(^NSProcessInfoThermalState(id obj) { return NSProcessInfoThermalStateSerious; });
        }
        if (method) previous = method_setImplementation(method, injected);
        @autoreleasepool { [NSNotificationCenter.defaultCenter postNotificationName:name object:nil]; [CATransaction flush]; }
        assertInactive(top);
        CoverFixtureAwaitRelease();
        reduced = NO; autoplay = YES;
        if (method) { method_setImplementation(method, previous); imp_removeBlock(injected); }
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        HARNESS_AWAIT(video(top).readyForDisplay);
    }
    setting(NO);
    HARNESS_CHECK(!video(top));
    holdRead = YES; setting(YES); [window layoutIfNeeded];
    HARNESS_AWAIT(heldRead != nil);
    [native removeFromSuperview]; CoverFixtureBarLayout(card, YES);
    [arbiter barImage:bar track:@"three" album:albumA keys:[NSSet setWithObject:fixtureDigest]];
    HARNESS_AWAIT(video(bar).readyForDisplay);
    [card addSubview:native]; CoverFixtureBarLayout(card, YES);
    holdRead = YES;
    dispatch_block_t stale = heldRead;
    heldRead = nil;
    HARNESS_AWAIT(heldRead != nil);
    stale();
    HARNESS_CHECK(!video(top));
    heldRead(); heldRead = nil;
    HARNESS_AWAIT(video(top).readyForDisplay);
    @autoreleasepool { outer.hidden = YES; }
    assertInactive(top);
    CoverFixtureAwaitRelease();
    setting(NO);
    [outer removeFromSuperview]; [bar removeFromSuperview];
}
static void checkExtraCovers(void) {
    @autoreleasepool { checkRowsAndBar(); }
    @autoreleasepool { diffableLibrary(NO); }
    @autoreleasepool { missedRowScroll(); }
    @autoreleasepool { attachedClose(); }
    @autoreleasepool { checkSheet(); }
    @autoreleasepool { artistAndRevision(); }
    CoverFixtureAwaitRelease();
    HARNESS_CHECK(peakAllocated == 1);
    puts("PASS local cover election, row, hero, nested scroll, reuse and layer order");
    exit(0);
}
