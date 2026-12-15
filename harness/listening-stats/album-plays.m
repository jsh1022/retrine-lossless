// Offline integration of the public log cursor with the album's asynchronous aggregation.
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Redesigned/Album/Album.h"
#import "../harness-fail.h"

static BOOL forbidProjection, holdNext;
static dispatch_block_t held;

@interface CountLog : SGPlayLog @end
@implementation CountLog
- (void)loadWithCompletion:(dispatch_block_t)completion {
    HARNESS_CHECK(!forbidProjection);
    [super loadWithCompletion:completion];
}
- (NSArray<SGPlay *> *)playsFromIndex:(NSUInteger)index {
    HARNESS_CHECK(!forbidProjection);
    return [super playsFromIndex:index];
}
@end

void SGRDeliverAlbumCount(dispatch_block_t completion) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (holdNext) {
            holdNext = NO;
            held = completion;
        } else completion();
    });
}

static CountLog *history;
SGPlayLog *SGListeningLog(void) { return history; }

static void waitFor(BOOL (^condition)(void), NSString *what) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!condition() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    if (!condition()) HARNESS_FAIL(@"Timed out: %@", what);
}

static void drainMain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    waitFor(^BOOL { return done; }, @"main queue barrier");
}

static void loaded(void) {
    __block BOOL done = NO;
    [history loadWithCompletion:^{ done = YES; }];
    waitFor(^BOOL { return done; }, @"history load");
    HARNESS_CHECK(!history.loadError);
}

static SGPlay *play(int64_t end, NSString *title) {
    SGPlay *value = [SGPlay new];
    value.end = end; value.ms = 30000;
    value.uri = @"spotify:track:test"; value.title = title;
    value.artist = @"Artist"; value.album = @"Album";
    return value;
}

static void recorded(SGPlay *value) {
    [history record:value];
    __block BOOL done = NO;
    [history finishPendingWritesWithCompletion:^(NSError *error) {
        HARNESS_CHECK(!error);
        done = YES;
    }];
    waitFor(^BOOL { return done; }, @"record acknowledgement");
    drainMain();
}

static void countIs(NSUInteger expected, NSString *title) {
    waitFor(^BOOL { return SGRAlbumPlayCount(@"Album", title) == expected; },
            [NSString stringWithFormat:@"%@ count = %lu", title, (unsigned long)expected]);
}

static void mergeEarlier(void) {
    __block BOOL merged = NO;
    [history merge:@[play(100, @"Imported")] completion:^(NSUInteger added, NSError *error) {
        HARNESS_CHECK(!error && added == 1);
        merged = YES;
    }];
    waitFor(^BOOL { return merged; }, @"import");
    drainMain();
}

static void headless(void) {
    HARNESS_CHECK(!UIApplication.sharedApplication);
    countIs(2, @"Track");
    NSUInteger generation = history.playsGeneration;
    recorded(play(1400, @"Track"));
    loaded();
    HARNESS_CHECK(history.playsGeneration == generation);
    NSArray<SGPlay *> *suffix = [history playsFromIndex:2];
    HARNESS_CHECK(suffix.count == 1 && suffix.firstObject.end == 1400);
    countIs(3, @"Track");
    mergeEarlier();
    HARNESS_CHECK(history.playsGeneration != generation);
    HARNESS_CHECK([history playsFromIndex:0].count == 4);
    countIs(1, @"Imported");
    countIs(3, @"Track");
    generation = history.playsGeneration;
    [history erase];
    HARNESS_CHECK(history.playsGeneration != generation);
    HARNESS_CHECK([history playsFromIndex:0].count == 0);
    countIs(0, @"Imported");
    countIs(0, @"Track");
    recorded(play(1600, @"Track"));
    countIs(1, @"Track");
}

static void activity(BOOL active) {
    forbidProjection = !active;
    [NSNotificationCenter.defaultCenter postNotificationName:active ? UIApplicationDidBecomeActiveNotification :
        UIApplicationWillResignActiveNotification object:nil];
}

static void waitForSnapshot(void) {
    waitFor(^BOOL { return held != nil; }, @"snapshot counted");
}

static void finishSnapshot(void) {
    dispatch_block_t completion = held;
    held = nil;
    completion();
    drainMain();
}

static void inFlight(NSString *change) {
    holdNext = YES;
    SGRAlbumPlayCount(@"Album", @"Track");
    waitForSnapshot();
    activity(NO);
    if ([change isEqual:@"append"]) {
        recorded(play(1400, @"Track"));
        finishSnapshot();
        activity(YES);
        countIs(3, @"Track");
        return;
    }
    BOOL merge = [change isEqual:@"merge"];
    if (merge) mergeEarlier();
    else {
        [history erase];
        recorded(play(1400, @"New"));
    }
    activity(YES);
    countIs(1, merge ? @"Imported" : @"New");
    finishSnapshot();
    HARNESS_CHECK(SGRAlbumPlayCount(@"Album", @"Track") == (merge ? 2u : 0u));
    HARNESS_CHECK(SGRAlbumPlayCount(@"Album", merge ? @"Imported" : @"New") == 1);
}

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@interface CountCell : _TtC12Element_List18CollectionViewCell @end
@implementation CountCell
- (void)setNeedsLayout {
    HARNESS_CHECK(!forbidProjection);
    [super setNeedsLayout];
}
@end

static UIView *box(UIView *parent, NSString *identifier, CGRect frame) {
    UIView *view = [[UIView alloc] initWithFrame:frame];
    view.accessibilityIdentifier = identifier;
    [parent addSubview:view];
    return view;
}

static BOOL shows(UIView *view, NSString *text) {
    if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:text]) return YES;
    for (UIView *child in view.subviews) if (shows(child, text)) return YES;
    return NO;
}

static void mounted(NSString *scenario) {
    BOOL burst = [scenario isEqual:@"burst"];
    BOOL inRow = ![scenario isEqual:@"menu"];
    HARNESS_CHECK(SGRAlbumPlayCountsWhere() == (inRow ? SGRAlbumPlayCountsInRow : SGRAlbumPlayCountsInMenu));
    UIView *page = box(nil, @"harness.albumPage", CGRectMake(0, 0, 400, 400));
    CountCell *cell = [[CountCell alloc] initWithFrame:CGRectMake(0, 0, 400, 56)];
    [page addSubview:cell];
    UIView *content = box(cell.contentView, @"harness.trackContent", cell.bounds);
    UIView *row = box(content, @"Components.UI.RetrievalRowElementUI", content.bounds);
    UIView *titleBox = box(row, @"EncoreConsumerMobile.View.Granular.Title", CGRectMake(16, 8, 300, 18));
    UILabel *title = [[UILabel alloc] initWithFrame:titleBox.bounds];
    title.text = @"Track";
    [titleBox addSubview:title];
    UIControl *more = [[UIControl alloc] initWithFrame:CGRectMake(340, 4, 48, 48)];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-track";
    [row addSubview:more];
    SGRAlbumSetTitle(page, @"Album");
    [cell layoutIfNeeded];
    countIs(1, @"Track");
    [cell layoutIfNeeded];
    HARNESS_CHECK(shows(row, @"Your plays: 1") == inRow);
    activity(NO);
    recorded(play(1200, @"Track"));
    recorded(play(1400, @"Track"));
    if (burst) recorded(play(1600, @"Track"));
    HARNESS_CHECK(history.plays.count == (burst ? 4u : 3u));
    holdNext = YES;
    activity(YES);
    waitForSnapshot();
    [cell layoutIfNeeded];
    HARNESS_CHECK(shows(row, @"Your plays: 1") == inRow);
    finishSnapshot();
    if (inRow) {
        [cell layoutIfNeeded];
        HARNESS_CHECK(shows(row, burst ? @"Your plays: 4" : @"Your plays: 3"));
    } else {
        [more sendAction:[UIAction actionWithHandler:^(__kindof UIAction *action) {}]];
        UIViewController *sheet = [NSClassFromString(@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController") new];
        sheet.view.frame = page.bounds;
        [sheet.view layoutIfNeeded];
        [sheet viewDidLayoutSubviews];
        HARNESS_CHECK(shows(sheet.view, @"Your plays: 3"));
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *scenario = argc > 1 ? @(argv[1]) : @"headless";
        char directory[] = "/tmp/retrine-album-plays.XXXXXX";
        HARNESS_CHECK(mkdtemp(directory) != NULL);
        NSString *root = [NSString stringWithUTF8String:directory];
        atexit_b(^{ HARNESS_CHECK([NSFileManager.defaultManager removeItemAtPath:root error:nil]); });
        history = [[CountLog alloc] initWithPath:[root stringByAppendingPathComponent:@"plays.tsv"]];
        loaded();
        [NSNotificationCenter.defaultCenter addObserverForName:SGRAlbumPlayCountsDidChangeNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) { HARNESS_CHECK(!forbidProjection); }];
        forbidProjection = YES;
        recorded(play(1000, @"Track"));
        BOOL mountedAlbum = [@[@"burst", @"row", @"menu"] containsObject:scenario];
        if (!mountedAlbum) recorded(play(1200, @"Track"));
        if ([scenario isEqual:@"lazy"]) {
            activity(NO);
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            drainMain();
        }
        forbidProjection = NO;
        if (mountedAlbum) mounted(scenario);
        else if ([scenario isEqual:@"lazy"]) countIs(2, @"Track");
        else if ([scenario isEqual:@"headless"]) headless();
        else if ([@[@"append", @"merge", @"erase"] containsObject:scenario]) inFlight(scenario);
        else HARNESS_FAIL(@"unknown scenario: %@", scenario);
        printf("PASS album-plays %s\n", scenario.UTF8String);
    }
    return 0;
}
