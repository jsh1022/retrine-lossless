#import "Core/SGCore.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Album/AlbumSpotifyCounts.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Playlist.h"
#import <math.h>

@interface SGRPlaylistTrackIdentity : NSObject
+ (NSString *)uriFromCollection:(UICollectionView *)collection cell:(UICollectionViewCell *)cell controller:(UIViewController *)controller;
+ (NSArray<NSString *> *)urisFromCollection:(UICollectionView *)collection controller:(UIViewController *)controller;
@end

static SGRAlbumPlayCountsPlace sg_playlistPlace;
static BOOL sg_spotifyCounts;
static char kMenuKey, kWatchedKey, kTitleKey, kSubtitleKey, kRowKey;
static NSHashTable<UICollectionViewCell *> *sg_rows;
static NSMapTable<UICollectionView *, NSNumber *> *sg_columnWidths;
static NSHashTable<UICollectionView *> *sg_measuredColumns;

// Keep a bounded cache by track, so a song shared by playlists is only requested once.
// Collect the visible rows together, with one request in flight.
static NSCache<NSString *, NSArray *> *sg_counts;
static NSMutableOrderedSet<NSString *> *sg_waiting;
static NSSet<NSString *> *sg_inFlight;
static BOOL sg_flushScheduled;
static CFTimeInterval sg_nextRequest;

static void scheduleCounts(void);

static void fetchCounts(void) {
    sg_flushScheduled = NO;
    if (sg_inFlight || !sg_waiting.count) return;
    NSUInteger length = MIN(32, sg_waiting.count);
    NSArray<NSString *> *tracks = [sg_waiting.array subarrayWithRange:NSMakeRange(0, length)];
    [sg_waiting removeObjectsInArray:tracks];
    NSSet<NSString *> *batch = [NSSet setWithArray:tracks];
    sg_inFlight = batch;
    void (^finish)(NSDictionary<NSString *, NSNumber *> *, NSInteger, NSTimeInterval) =
        ^(NSDictionary *counts, NSInteger status, NSTimeInterval retryAfter) {
        if (sg_inFlight != batch) return;
        CFTimeInterval now = CACurrentMediaTime();
        if (counts) {
            for (NSString *uri in tracks) {
                NSNumber *count = counts[uri];
                [sg_counts setObject:@[@(now + (count ? 86400 : 300)), count ?: NSNull.null] forKey:uri];
            }
        } else {
            NSTimeInterval cooldown = 30;
            if (status == 429) cooldown = retryAfter >= 0 ? retryAfter : 60;
            sg_nextRequest = now + cooldown;
            [sg_waiting removeAllObjects];
            int64_t delay = (int64_t)MIN(ceil(cooldown), (double)(INT64_MAX / NSEC_PER_SEC)) * NSEC_PER_SEC;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
                if (!sg_spotifyCounts || sg_playlistPlace == SGRAlbumPlayCountsOff) return;
                for (UICollectionViewCell *cell in sg_rows.allObjects)
                    if (cell.window) [cell setNeedsLayout];
            });
        }
        sg_inFlight = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRAlbumPlayCountsDidChangeNotification object:nil];
        scheduleCounts();
    };
    NSData *request = SGSpotifyExtensionRequest(tracks, @[@10, @185]);
<<<<<<< HEAD
    dispatch_block_t cancel = SGSpotifyMetadataRequestWithRetryAfter(SGSpotifyExtendedMetadataPath, request,
        ^(NSData *reply, NSInteger status, NSError *error, NSTimeInterval retryAfter) {
        NSDictionary *counts = status == 200 && !error ? SGRAlbumCountsInReply(reply, tracks) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ finish(counts, status, retryAfter); });
=======
    dispatch_block_t cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, request,
        ^(NSData *reply, NSInteger status, NSError *error) {
        NSDictionary *counts = status == 200 && !error ? SGRAlbumCountsInReply(reply, tracks) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ finish(counts, status, -1); });
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    });
    // The metadata transport can wait for Spotify's headers before creating a task.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (sg_inFlight != batch) return;
        cancel();
        finish(nil, 0, -1);
    });
}

static void scheduleCounts(void) {
    if (sg_flushScheduled || sg_inFlight || !sg_waiting.count) return;
    sg_flushScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        fetchCounts();
    });
}

static NSString *textForURI(NSString *uri) {
    if (!sg_spotifyCounts) return SGRAlbumPlaysText(SGRPlayCountForTrackURI(uri));
    NSArray *entry = [sg_counts objectForKey:uri];
    CFTimeInterval now = CACurrentMediaTime();
    if (entry && [entry.firstObject doubleValue] > now)
        return entry.lastObject == NSNull.null ? nil : SGRAlbumSpotifyPlaysText(entry.lastObject);
    if (now >= sg_nextRequest && ![sg_inFlight containsObject:uri] && sg_waiting.count < 96) {
        [sg_waiting addObject:uri];
        scheduleCounts();
    }
    return nil;
}

static UICollectionView *collectionOf(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview)
        if ([v isKindOfClass:UICollectionView.class]) return (UICollectionView *)v;
    return nil;
}

static UIViewController *playlistController(UIView *view) {
    Class playlist = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController");
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:playlist]) return (UIViewController *)responder;
    }
    return nil;
}

static NSString *trackURI(UICollectionViewCell *cell, UICollectionView *collection, UIView *menu) {
    UIViewController *playlist = playlistController(cell);
    NSString *uri = collection && playlist ? [SGRPlaylistTrackIdentity uriFromCollection:collection cell:cell controller:playlist] : nil;
    if (SGSpotifyValidURI(uri, @"track")) return uri;
    return SGRAlbumTrackURIFromMenuIdentifier(menu.accessibilityIdentifier);
}

static void resetCell(UICollectionViewCell *cell) {
    SGRRestoreTrackCount(cell);
    UIControl *old = objc_getAssociatedObject(cell, &kWatchedKey);
    if (old) {
        objc_setAssociatedObject(old, &kWatchedKey, nil, OBJC_ASSOCIATION_ASSIGN);
        objc_setAssociatedObject(cell, &kWatchedKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }
}

static void applyPlaylistCount(UICollectionViewCell *cell) {
    if (!cell.window) return;
    UIViewController *controller = playlistController(cell);
    BOOL simplify = controller && SGFlag(SGRKeyPlaylistSimplifyTrackTitles, NO);
    if (!simplify) SGRRestoreListTrackTitle(cell);
    if (!controller) return;
    [sg_rows addObject:cell];
    if (!simplify && sg_playlistPlace == SGRAlbumPlayCountsOff) return;
    UICollectionView *collection = collectionOf(cell);
    if (!collection) return;
    UIView *row = SGRFindByIdentifier(cell, @"Encore.ListRow", &kRowKey)
        ?: SGRFindByIdentifier(cell, @"Track.Row", NULL);
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    UIView *titleView = SGRFindByIdentifier(row, @"Track.Row.Content.Title", &kTitleKey);
    if (!titleView && [cell.accessibilityIdentifier isEqualToString:@"Playlist.ItemCell"])
        titleView = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", NULL);
    __block UILabel *title = nil;
    SGForEachView(titleView, ^(UIView *v) {
        if (!title && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) title = (UILabel *)v;
    });
    if (simplify) SGRShowListTrackTitle(cell, title);
    if (!title || !menu || sg_playlistPlace == SGRAlbumPlayCountsOff) return;

    if (sg_playlistPlace == SGRAlbumPlayCountsInMenu) {
        if ([menu isKindOfClass:UIControl.class]) {
            objc_setAssociatedObject(menu, &kWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(cell, &kWatchedKey, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    NSString *uri = trackURI(cell, collection, menu);
    if (!uri) return;
    UIView *subtitle = SGRFindByIdentifier(row, @"Track.Row.Content.Subtitle", &kSubtitleKey)
        ?: SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle", NULL);
    NSString *text = textForURI(uri);
    CGFloat width = [[sg_columnWidths objectForKey:collection] doubleValue];
    CGFloat measured = SGRTrackCountTextWidth(text);
    // Seed the column from all local or already cached counts. Only mounted rows
    // can enqueue new Spotify metadata requests.
    if (![sg_measuredColumns containsObject:collection]) {
        [sg_measuredColumns addObject:collection];
        CFTimeInterval now = CACurrentMediaTime();
        for (NSString *id in [SGRPlaylistTrackIdentity urisFromCollection:collection controller:controller]) {
            NSString *knownText;
            if (sg_spotifyCounts) {
                NSArray *entry = [sg_counts objectForKey:id];
                if ([entry.firstObject doubleValue] <= now || entry.lastObject == NSNull.null) continue;
                knownText = SGRAlbumSpotifyPlaysText(entry.lastObject);
            } else {
                knownText = SGRAlbumPlaysText(SGRPlayCountForTrackURI(id));
            }
            measured = MAX(measured, SGRTrackCountTextWidth(knownText));
        }
    }
    if (measured > width) {
        width = measured;
        [sg_columnWidths setObject:@(width) forKey:collection];
        __weak UICollectionView *weakCollection = collection;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (UICollectionViewCell *peer in weakCollection.visibleCells) [peer setNeedsLayout];
        });
    }
    SGRDrawPlaylistTrackCount(cell, row, title, subtitle, menu, text, width);
}

static void markPlaylistMenu(UIControl *menu) {
    if (!objc_getAssociatedObject(menu, &kWatchedKey)) return;
    for (UIView *v = menu.superview; v; v = v.superview) {
        if (![v isKindOfClass:UICollectionViewCell.class]) continue;
        UICollectionViewCell *cell = (UICollectionViewCell *)v;
        if (objc_getAssociatedObject(cell, &kWatchedKey) != menu || !playlistController(cell)) return;
        NSString *uri = trackURI(cell, collectionOf(cell), menu);
        SGRTrackPlaysMarkMenu(uri ? ^NSString *{ return textForURI(uri); } : nil);
        return;
    }
}

%group SGRPlaylistCountRows
%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (sg_playlistPlace == SGRAlbumPlayCountsOff && !SGFlag(SGRKeyPlaylistSimplifyTrackTitles, NO)) return;
    UIView *page = [(UIViewController *)self viewIfLoaded];
    UICollectionView *list = (UICollectionView *)SGRFindByIdentifier(page, SGRPlaylistListIdentifier, NULL);
    if ([list isKindOfClass:UICollectionView.class])
        for (UICollectionViewCell *cell in list.visibleCells) [cell setNeedsLayout];
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    resetCell((UICollectionViewCell *)self);
    %orig;
    applyPlaylistCount((UICollectionViewCell *)self);
}
- (void)didMoveToWindow {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (cell.window) [cell setNeedsLayout];
    else [sg_rows removeObject:cell];
}
- (void)prepareForReuse {
    SGRRestoreListTrackTitle((UIView *)self);
    resetCell((UICollectionViewCell *)self);
    [sg_rows removeObject:(UICollectionViewCell *)self];
    %orig;
}
%end
%end

%group SGRPlaylistCountMenus
%hook UIControl
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    markPlaylistMenu(self);
    %orig;
}
- (void)sendAction:(UIAction *)action {
    markPlaylistMenu(self);
    %orig;
}
%end
%end

static void refreshOptions(void) {
    SGRAlbumPlayCountsPlace place = SGInt(SGRKeyPlaylistPlayCountsPlace, SGRAlbumPlayCountsOff);
    BOOL spotify = SGInt(SGRKeyPlaylistPlayCountsSource, 0) == 1;
    if (place == sg_playlistPlace && spotify == sg_spotifyCounts) return;
    if (spotify != sg_spotifyCounts || place == SGRAlbumPlayCountsOff) {
        [sg_columnWidths removeAllObjects];
        [sg_measuredColumns removeAllObjects];
    }
    sg_playlistPlace = place;
    sg_spotifyCounts = spotify;
    if (!spotify || place == SGRAlbumPlayCountsOff) [sg_waiting removeAllObjects];
    for (UICollectionViewCell *cell in sg_rows.allObjects) [cell setNeedsLayout];
}

%ctor {
    if (!SGRedesignedUI()) return;
    sg_rows = [NSHashTable weakObjectsHashTable];
    sg_columnWidths = [NSMapTable weakToStrongObjectsMapTable];
    sg_measuredColumns = [NSHashTable weakObjectsHashTable];
    sg_counts = [NSCache new];
    sg_counts.countLimit = 2048;
    sg_waiting = [NSMutableOrderedSet orderedSet];
    refreshOptions();
    %init(SGRPlaylistCountRows);
    %init(SGRPlaylistCountMenus);
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { dispatch_async(dispatch_get_main_queue(), ^{ refreshOptions(); }); }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRAlbumPlayCountsDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            if (!sg_spotifyCounts) [sg_measuredColumns removeAllObjects];
            for (UICollectionViewCell *cell in sg_rows.allObjects) [cell setNeedsLayout];
        }];
}
