// Offline lyrics bridge (adapted from EeveeSpotifyReincarnated, GPL): which tracks a download names, and the metadata
// lookup lyrics sources search with. Built with SAP_OFFLINE_LYRICS_PATCHED=1.
#import <Foundation/Foundation.h>
#import "OfflineLyrics.h"
#import "WireProto.h"

NSString *const SAPOfflineService = @"spotify.offline_esperanto.proto.Offline";
static NSString *const track = @"spotify:track:0123456789ABCDEFGHIJKL";
static NSString *const track2 = @"spotify:track:1123456789ABCDEFGHIJKL";
static NSString *const album = @"spotify:album:0123456789ABCDEFGHIJKL";
static NSString *const playlist = @"spotify:playlist:0123456789ABCDEFGHIJKL";
static NSUInteger albums, playlists, metadataCalls, metadataMode, getItemsCalls, getItemsLagRemaining;
static BOOL getItemsError, getItemsOmit, holdPlaylist, holdGetItems;
static NSMutableDictionary<NSString *, NSNumber *> *offlineStates;
static NSMutableArray<dispatch_block_t> *heldGetItems;
static void (^albumReply)(NSArray *, NSString *);
static void (^playlistReply)(id, NSString *);

dispatch_block_t SAPCallReadOnlyServiceCancellable(NSString *service, NSString *method, NSData *payload, void (^reply)(NSData *, NSString *)) {
    if ([service isEqual:SAPOfflineService] && [method isEqual:@"GetItems"]) {
        getItemsCalls++;
        NSArray *fields = SAPProtoFields(payload);
        BOOL lag = getItemsLagRemaining > 0;
        if (lag) getItemsLagRemaining--;
        NSMutableData *response = [NSMutableData data];
        for (NSDictionary *f in fields) {
            if ([f[@"number"] unsignedIntValue] != 1) continue;
            NSString *uri = [[NSString alloc] initWithData:f[@"value"] encoding:NSUTF8StringEncoding];
            if (getItemsOmit) continue;
            uint64_t state = lag ? 3 : [offlineStates[uri] unsignedLongLongValue];
            NSMutableData *item = [SAPProtoBytes(1, [uri dataUsingEncoding:NSUTF8StringEncoding]) mutableCopy];
            if (state) [item appendData:SAPProtoInteger(2, state)];
            [response appendData:SAPProtoBytes(1, item)];
        }
        BOOL fail = getItemsError;
        dispatch_block_t deliver = ^{ reply(fail ? nil : response, fail ? @"offline" : nil); };
        if (holdGetItems) [heldGetItems addObject:[deliver copy]];
        else dispatch_async(dispatch_get_main_queue(), deliver);
        return ^{};
    }
    NSCAssert([service isEqual:@"spotify.metadata_esperanto.proto.ClassicMetadataService"] && [method isEqual:@"GetEntity"],
              @"Lyrics must use native metadata or offline GetItems service");
    NSString *uri = SAPProtoString(SAPProtoFields(payload), 1);
    metadataCalls++;
    uint8_t gid[16] = {0};
    const char *digits = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
    for (NSUInteger i = 14; i < uri.length; i++) {
        unsigned carry = (unsigned)(strchr(digits, [uri characterAtIndex:i]) - digits);
        for (NSInteger j = 15; j >= 0; j--) { unsigned v = gid[j] * 62 + carry; gid[j] = v & 255; carry = v >> 8; }
    }
    if (metadataMode == 1) gid[15] ^= 1;  // another track's answer
    NSMutableData *entity = [SAPProtoBytes(1, [NSData dataWithBytes:gid length:16]) mutableCopy];
    [entity appendData:SAPProtoBytes(2, [@"New track" dataUsingEncoding:NSUTF8StringEncoding])];
    if (metadataMode != 2) [entity appendData:SAPProtoBytes(4, SAPProtoBytes(2, [@"New artist" dataUsingEncoding:NSUTF8StringEncoding]))];
    NSMutableData *item = [SAPProtoBytes(4, entity) mutableCopy];
    if (metadataMode == 3) [item appendData:SAPProtoInteger(1, 5)];  // an error status
    NSData *response = SAPProtoBytes(1, item);
    BOOL transportError = metadataMode == 4;
    dispatch_async(dispatch_get_main_queue(), ^{ reply(transportError ? nil : response, transportError ? @"offline" : nil); });
    return ^{};
}

void SAPFetchArtistAlbumTrackURIs(NSString *uri, void (^completion)(NSArray *, NSString *)) {
    albums++;
    albumReply = [completion copy];
}

dispatch_block_t SAPPlaylistReadList(NSString *uri, void (^completion)(id, NSString *)) {
    playlists++;
    if (holdPlaylist) {
        playlistReply = [completion copy];
        return ^{};
    }
    completion(@{@"items": @[track, @"spotify:episode:0123456789ABCDEFGHIJKL"]}, nil);
    return ^{};
}

static void runUntil(BOOL (^done)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done() && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

int main(void) {
    @autoreleasepool {
        offlineStates = [NSMutableDictionary dictionary];
        heldGetItems = [NSMutableArray array];
        NSCAssert(SAPOfflineLyricsPatched(), @"The fixture is built as a patched build");
        __block NSUInteger received = 0;
        __block NSArray *lastRequested = nil;
        id requested = [NSNotificationCenter.defaultCenter addObserverForName:SAPOfflineLyricsRequestedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSCAssert(NSThread.isMainThread, @"Posted on the main queue");
            lastRequested = note.userInfo[@"tracks"];
            received++;
        }];
        SAPRequestOfflineLyrics(track, nil);
        SAPRequestOfflineLyrics(playlist, nil);
        SAPRequestOfflineLyrics(album, @[[NSURL URLWithString:track], track, @"invalid"]);
        SAPRequestOfflineLyrics(@"spotify:track:../escape/0123456789ABC", nil);
        // The native UI and the transport report one album download twice: one read serves both.
        SAPRequestOfflineLyrics(album, nil);
        SAPRequestOfflineLyrics(album, nil);
        runUntil(^BOOL { return received == 3 && albumReply != nil; });
        NSCAssert(received == 3 && playlists == 1 && albums == 1 && [lastRequested isEqual:@[track]],
                  @"Track, explicit and playlist paths deliver; one album read");
        albumReply(@[track], nil);
        albumReply = nil;
        runUntil(^BOOL { return received == 4; });
        NSCAssert(received == 4 && [lastRequested isEqual:@[track]], @"The album's tracks were not delivered");
        SAPRequestOfflineLyrics(album, nil);
        runUntil(^BOOL { return albumReply != nil; });
        NSCAssert(albums == 2, @"A finished read does not block the next download of the album");
        albumReply(nil, @"offline");
        albumReply = nil;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(received == 4, @"A failed read names no tracks");

        __block NSUInteger metadataReplies = 0;
        void (^metadataReply)(NSDictionary *) = ^(NSDictionary *row) {
            NSCAssert(NSThread.isMainThread && [row[@"name"] isEqual:@"New track"] && [row[@"artist_name"] isEqual:@"New artist"],
                      @"A downloaded track needs Spotify's title and artist");
            metadataReplies++;
        };
        SAPFetchOfflineLyricsMetadata(track, metadataReply);
        SAPFetchOfflineLyricsMetadata(track, metadataReply);
        runUntil(^BOOL { return metadataReplies == 2; });
        NSCAssert(metadataReplies == 2 && metadataCalls == 1, @"Concurrent requests share one read");
        SAPFetchOfflineLyricsMetadata(track, metadataReply);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(metadataReplies == 3 && metadataCalls == 1, @"Verified metadata is cached");
        for (metadataMode = 1; metadataMode <= 4; metadataMode++) {
            NSString *uri = [NSString stringWithFormat:@"spotify:track:%022lu", (unsigned long)metadataMode];
            NSUInteger mode = metadataMode;
            __block BOOL done = NO;
            SAPFetchOfflineLyricsMetadata(uri, ^(NSDictionary *row) {
                NSCAssert(!row[@"name"], @"Another track's, incomplete or failed metadata is not taken");
                NSCAssert(mode == 4 ? [row[@"unavailable"] boolValue] : !row, @"No answer differs from a definite miss");
                done = YES;
            });
            runUntil(^BOOL { return done; });
            NSCAssert(done, @"Metadata read never completed");
        }
        metadataMode = 0;
        __block BOOL retried = NO;
        SAPFetchOfflineLyricsMetadata(@"spotify:track:0000000000000000000001", ^(NSDictionary *row) {
            NSCAssert(row, @"A failure is not cached");
            retried = YES;
        });
        runUntil(^BOOL { return retried; });
        NSCAssert(retried, @"Metadata retry never completed");

        __block NSUInteger removed = 0, all = 0;
        __block NSArray *lastRemoved = nil;
        id removal = [NSNotificationCenter.defaultCenter addObserverForName:SAPOfflineLyricsRemovedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[@"all"] boolValue]) all++;
            else {
                lastRemoved = note.userInfo[@"tracks"];
                removed++;
            }
        }];
        offlineStates[track] = @0;
        SAPRemoveOfflineLyrics(track, nil);
        SAPRemoveOfflineLyrics(playlist, nil);
        SAPRemoveOfflineLyrics(album, nil);
        runUntil(^BOOL { return removed == 2 && albumReply != nil; });
        albumReply(@[track], nil);
        albumReply = nil;
        runUntil(^BOOL { return removed == 3; });
        NSCAssert(removed == 3 && [lastRemoved isEqual:@[track]], @"Confirmed track, playlist and album removals were not delivered");
        SAPRemoveOfflineLyrics(@"spotify:all", nil);
        runUntil(^BOOL { return all == 1; });
        NSCAssert(all == 1, @"Every-download removal was not delivered");

        // The transport hook: an added download asks at once; a removal confirms state via GetItems after Spotify ACKs.
        NSData *payload = SAPProtoBytes(2, [track dataUsingEncoding:NSUTF8StringEncoding]);
        NSUInteger before = received;
        id unchanged = ^(NSData *data) {};
        NSCAssert(SAPOfflineLyricsFollowCall(SAPOfflineService, @"AddDownload", payload, YES, unchanged) == unchanged,
                  @"An add keeps the callback");
        runUntil(^BOOL { return received == before + 1; });
        NSCAssert(received == before + 1, @"AddDownload asks for the track's lyrics");
        NSCAssert(SAPOfflineLyricsFollowCall(@"other", @"AddDownload", payload, YES, unchanged) == unchanged, @"Other services pass");
        __block BOOL forwarded = NO;
        void (^wrapped)(NSData *) = SAPOfflineLyricsFollowCall(SAPOfflineService, @"RemoveDownload", payload, YES, ^(NSData *data) { forwarded = YES; });
        wrapped(SAPProtoInteger(1, 3));
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(forwarded && removed == 3, @"A failed removal is forwarded and keeps the lyrics");

        // P1: ACK when the track is still held by a downloaded album/playlist keeps lyrics.
        offlineStates[track] = @3;
        NSUInteger callsBefore = getItemsCalls;
        wrapped(SAPProtoInteger(1, 0));
        runUntil(^BOOL { return getItemsCalls >= callsBefore + 5; });
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(removed == 3 && getItemsCalls == callsBefore + 5,
                  @"A retained track keeps its lyrics even after RemoveDownload ACKs");

        // P1: ERROR (state 1), transport failure, and omitted item fail closed.
        offlineStates[track] = @1;
        callsBefore = getItemsCalls;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return getItemsCalls >= callsBefore + 5; });
        NSCAssert(removed == 3, @"Item.ERROR state 1 is never treated as NOT_DOWNLOADED");

        offlineStates[track] = @0;
        getItemsError = YES;
        callsBefore = getItemsCalls;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return getItemsCalls >= callsBefore + 5; });
        getItemsError = NO;
        NSCAssert(removed == 3, @"Transport error on GetItems keeps lyrics");

        getItemsOmit = YES;
        callsBefore = getItemsCalls;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return getItemsCalls >= callsBefore + 5; });
        getItemsOmit = NO;
        NSCAssert(removed == 3, @"Omitted track in GetItems keeps lyrics");

        // P1: Native reset of an album removes only tracks confirmed NOT_DOWNLOADED, keeping tracks held elsewhere.
        offlineStates[track] = @0;
        offlineStates[track2] = @3;
        callsBefore = getItemsCalls;
        SAPRemoveOfflineLyrics(album, nil);
        runUntil(^BOOL { return albumReply != nil; });
        albumReply(@[track, track2], nil);
        albumReply = nil;
        runUntil(^BOOL { return removed == 4 && getItemsCalls >= callsBefore + 5; });
        NSCAssert(removed == 4 && [lastRemoved isEqual:@[track]],
                  @"Mixed album removal notifies only confirmed-removed tracks and preserves retained tracks");

        // P1: Async settling lag (first GetItems still reports 3, next reports 0) confirms on retry.
        offlineStates[track] = @0;
        getItemsLagRemaining = 1;
        wrapped(SAPProtoInteger(1, 0));
        runUntil(^BOOL { return removed == 5; });
        NSCAssert(removed == 5 && [lastRemoved isEqual:@[track]],
                  @"A removal that settles to NOT_DOWNLOADED on readback retry removes the lyrics");

        // P2: Remove-all invalidates an older in-flight playlist read without blocking a subsequent re-download.
        holdPlaylist = YES;
        playlistReply = nil;
        NSUInteger receivedBefore = received;
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^stalePlaylistReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        SAPRemoveOfflineLyrics(@"spotify:all", nil);
        runUntil(^BOOL { return all == 2; });
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^freshPlaylistReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        stalePlaylistReply(@{@"items": @[track]}, nil);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(received == receivedBefore, @"Remove-all must discard older pending playlist additions");
        freshPlaylistReply(@{@"items": @[track2]}, nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert(received == receivedBefore + 1 && [lastRequested isEqual:@[track2]],
                  @"A fresh download after remove-all must not be blocked by the stale read");
        holdPlaylist = NO;

        // P2: Confirmed targeted track removal filters that track out of an older pending album read.
        receivedBefore = received;
        albumReply = nil;
        SAPRequestOfflineLyrics(album, nil);
        runUntil(^BOOL { return albumReply != nil; });
        void (^staleAlbumReply)(NSArray *, NSString *) = albumReply;
        albumReply = nil;
        offlineStates[track] = @0;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return removed == 6; });
        staleAlbumReply(@[track, track2], nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert(received == receivedBefore + 1 && [lastRequested isEqual:@[track2]],
                  @"Older pending album read must exclude tracks confirmed removed meanwhile");

        // P2: A re-download requested while removal readback is retrying cancels the stale removal.
        offlineStates[track] = @0;
        getItemsLagRemaining = 1;
        NSUInteger removedBefore = removed;
        callsBefore = getItemsCalls;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return getItemsCalls == callsBefore + 1; });
        SAPRequestOfflineLyrics(track, nil);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.08]];
        NSCAssert(removed == removedBefore, @"A fresh download supersedes an older in-flight removal readback");

        // R1: Turning a playlist off then back on while the removal's GetItems is outstanding: if
        // the old removal confirms before the new membership read returns, it stamps its request
        // epoch so the newer playlist membership read still survives.
        holdGetItems = YES;
        holdPlaylist = YES;
        [heldGetItems removeAllObjects];
        playlistReply = nil;
        offlineStates[track] = @0;
        removedBefore = removed;
        receivedBefore = received;
        SAPRemoveOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^removeListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        removeListReply(@{@"items": @[track]}, nil);
        runUntil(^BOOL { return heldGetItems.count == 1; });
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^redownloadListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        dispatch_block_t heldRemoveGetItems = heldGetItems[0];
        [heldGetItems removeObjectAtIndex:0];
        heldRemoveGetItems();
        runUntil(^BOOL { return removed == removedBefore + 1; });
        NSCAssert(removed == removedBefore + 1 && [lastRemoved isEqual:@[track]],
                  @"Confirmed removal finishes before the new membership read returns");
        redownloadListReply(@{@"items": @[track]}, nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert(received == receivedBefore + 1 && [lastRequested isEqual:@[track]],
                  @"Pending removal completion must not discard a newer playlist re-download");

        // R3: Turning a playlist off (A, B), removing A from the playlist, and turning downloads
        // back on (B only) where the new membership read finishes before the old GetItems reply
        // must protect B while still finishing verified cleanup for former member A.
        [heldGetItems removeAllObjects];
        playlistReply = nil;
        offlineStates[track] = @0;
        offlineStates[track2] = @0;
        removedBefore = removed;
        receivedBefore = received;
        SAPRemoveOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^r3RemoveListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        r3RemoveListReply(@{@"items": @[track, track2]}, nil);
        runUntil(^BOOL { return heldGetItems.count == 1; });
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^r3RedownloadListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        r3RedownloadListReply(@{@"items": @[track2]}, nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert(received == receivedBefore + 1 && [lastRequested isEqual:@[track2]],
                  @"New playlist download requested only remaining member B");
        callsBefore = getItemsCalls;
        dispatch_block_t r3GetItems = heldGetItems[0];
        [heldGetItems removeObjectAtIndex:0];
        r3GetItems();
        runUntil(^BOOL { return removed == removedBefore + 1; });
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.04]];
        NSCAssert(removed == removedBefore + 1 && [lastRemoved isEqual:@[track]] && getItemsCalls == callsBefore,
                  @"Changed-membership re-download must protect B and still remove former member A");

        // R1 (independent track removal): confirming an older track removal while a newer playlist
        // membership read is pending stamps the removal's start epoch, not completion time. Even if
        // an even older playlist read is still in flight, the newer playlist request starts its own
        // read so it is not swallowed by the stale read's epoch.
        [heldGetItems removeAllObjects];
        playlistReply = nil;
        offlineStates[track] = @0;
        removedBefore = removed;
        receivedBefore = received;
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^olderListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        SAPRemoveOfflineLyrics(track, nil);
        runUntil(^BOOL { return heldGetItems.count == 1; });
        SAPRequestOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^newerListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        dispatch_block_t heldTrackGetItems = heldGetItems[0];
        [heldGetItems removeObjectAtIndex:0];
        heldTrackGetItems();
        runUntil(^BOOL { return removed == removedBefore + 1; });
        olderListReply(@{@"items": @[track]}, nil);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        NSCAssert(received == receivedBefore,
                  @"Playlist read started before the track removal must still be invalidated");
        newerListReply(@{@"items": @[track]}, nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert(received == receivedBefore + 1 && [lastRequested isEqual:@[track]],
                  @"Older track removal completing later must not invalidate a newer playlist request");

        // R2: Removing a >128-track playlist where a track confirmed in batch 1 is re-downloaded
        // while batch 2 is outstanding must exclude that track when publishing the removal.
        NSMutableArray<NSString *> *many = [NSMutableArray arrayWithCapacity:130];
        for (NSUInteger i = 1; i <= 130; i++) {
            NSString *u = [NSString stringWithFormat:@"spotify:track:%022lu", (unsigned long)i];
            [many addObject:u];
            offlineStates[u] = @0;
        }
        [heldGetItems removeAllObjects];
        playlistReply = nil;
        removedBefore = removed;
        receivedBefore = received;
        SAPRemoveOfflineLyrics(playlist, nil);
        runUntil(^BOOL { return playlistReply != nil; });
        void (^largeRemoveListReply)(id, NSString *) = playlistReply;
        playlistReply = nil;
        largeRemoveListReply(@{@"items": many}, nil);
        runUntil(^BOOL { return heldGetItems.count == 1; });
        dispatch_block_t batch1 = heldGetItems[0];
        [heldGetItems removeObjectAtIndex:0];
        batch1();
        runUntil(^BOOL { return heldGetItems.count == 1; });
        // Re-download batch 1's first track while batch 2 is still in flight.
        SAPRequestOfflineLyrics(many[0], nil);
        runUntil(^BOOL { return received == receivedBefore + 1; });
        NSCAssert([lastRequested isEqual:@[many[0]]], @"Fresh track re-download was requested");
        dispatch_block_t batch2 = heldGetItems[0];
        [heldGetItems removeObjectAtIndex:0];
        batch2();
        runUntil(^BOOL { return removed == removedBefore + 1; });
        NSCAssert(removed == removedBefore + 1 && lastRemoved.count == 129 &&
                  ![lastRemoved containsObject:many[0]] &&
                  [lastRemoved containsObject:many[1]] && [lastRemoved containsObject:many[129]],
                  @"Batch-1 track re-downloaded before batch 2 completes must not be removed");
        holdGetItems = NO;
        holdPlaylist = NO;

        [NSNotificationCenter.defaultCenter removeObserver:removal];
        [NSNotificationCenter.defaultCenter removeObserver:requested];
        puts("Offline lyrics bridge tests passed");
    }
}
