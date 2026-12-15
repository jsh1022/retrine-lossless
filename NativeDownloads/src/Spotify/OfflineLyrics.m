// Which tracks a download adds or removes, for Vitrine's offline lyrics (from EeveeSpotifyReincarnated, GPL).
#import "OfflineLyrics.h"
#import "ArtistMetadata.h"
#import "SpotifyTransport.h"
#import "TrackDownload.h"
#import "WireProto.h"
#import "../Playlists/PlaylistDownloadsInternal.h"

NSNotificationName const SAPOfflineLyricsRequestedNotification = @"SAPOfflineLyricsRequested";
NSNotificationName const SAPOfflineLyricsRemovedNotification = @"SAPOfflineLyricsRemoved";

__attribute__((visibility("default"))) BOOL SAPOfflineLyricsPatched(void) { return SAP_OFFLINE_LYRICS_PATCHED; }

// spotify:<kind>:<22 base62 characters>, nothing else: the URI ends up in a SQLite key and a provider query.
static BOOL entityURI(NSString *uri, NSString *kind) {
    NSString *prefix = [NSString stringWithFormat:@"spotify:%@:", kind];
    if (![uri isKindOfClass:NSString.class] || ![uri hasPrefix:prefix] || uri.length != prefix.length + 22) return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        @"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"].invertedSet;
    return [[uri substringFromIndex:prefix.length] rangeOfCharacterFromSet:invalid].location == NSNotFound;
}

static NSArray<NSString *> *tracksIn(NSArray *values) {
    NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
    for (id value in values) {
        NSString *text = [value respondsToSelector:@selector(absoluteString)] ? [value absoluteString] : value;
        if (entityURI(text, @"track")) [tracks addObject:text];
    }
    return tracks.array;
}

static const NSUInteger kGetItemsBatchLimit = 128;
static const NSUInteger kVerifyMaxAttempts = 5;
#ifdef SAP_TESTING
static const double kVerifyRetrySeconds = 0.02;
#else
static const double kVerifyRetrySeconds = 0.25;
#endif

// Main queue: monotonic request/removal epochs so a completed removal invalidates older in-flight
// collection reads without blocking or discarding newer requests.
static uint64_t sg_nextEpoch;
static uint64_t sg_allRemovedEpoch;
static uint64_t sg_lastRemovalEpoch;
static NSMutableDictionary<NSString *, NSNumber *> *sg_entityRemovedEpoch;
static NSMutableDictionary<NSString *, NSNumber *> *sg_trackRemovedEpoch;
static NSMutableDictionary<NSString *, NSNumber *> *sg_trackRequestedEpoch;
static NSMutableDictionary<NSString *, NSNumber *> *sg_readingAdd;

static void ensureState(void) {
    if (sg_readingAdd) return;
    sg_entityRemovedEpoch = [NSMutableDictionary dictionary];
    sg_trackRemovedEpoch = [NSMutableDictionary dictionary];
    sg_trackRequestedEpoch = [NSMutableDictionary dictionary];
    sg_readingAdd = [NSMutableDictionary dictionary];
}

static void recordRemovalEpoch(NSMutableDictionary<NSString *, NSNumber *> *table, NSString *key, uint64_t epoch) {
    if ([table[key] unsignedLongLongValue] < epoch) table[key] = @(epoch);
}

static id strictScalar(NSArray *fields, unsigned number, unsigned wire, id fallback) {
    if (!fields) return nil;
    id result = nil;
    NSUInteger count = 0;
    for (NSDictionary *field in fields) {
        if ([field[@"number"] unsignedIntValue] != number) continue;
        if (++count > 1 || [field[@"wire"] unsignedIntValue] != wire) return nil;
        result = field[@"value"];
    }
    return result ?: fallback;
}

static NSDictionary<NSString *, NSNumber *> *parseOfflineItems(NSData *data, NSArray<NSString *> *wanted) {
    NSArray *fields = SAPProtoFields(data);
    if (!fields) return nil;
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *field in fields) {
        if ([field[@"number"] unsignedIntValue] != 1) continue;
        if ([field[@"wire"] unsignedIntValue] != 2) return nil;
        NSArray *item = SAPProtoFields(field[@"value"]);
        if (!item) return nil;
        [items addObject:item];
    }
    NSSet *scope = [NSSet setWithArray:wanted];
    NSMutableDictionary<NSString *, NSNumber *> *out = [NSMutableDictionary dictionary];
    for (NSArray *item in items) {
        NSData *uriData = strictScalar(item, 1, 2, nil);
        NSString *uri = uriData ? [[NSString alloc] initWithData:uriData encoding:NSUTF8StringEncoding] : nil;
        NSNumber *state = strictScalar(item, 2, 0, @0);
        if (!uri || ![scope containsObject:uri] || out[uri] || !state || state.unsignedLongLongValue > 7) return nil;
        out[uri] = state;
    }
    return out.count == wanted.count ? out : nil;
}

// An album's or playlist's tracks, read from Spotify; nil for any other URI. Main queue.
static void readTracks(NSString *uri, void (^done)(NSArray *tracks)) {
    void (^finish)(NSArray *) = ^(NSArray *tracks) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(tracks); });
    };
    if (entityURI(uri, @"album")) SAPFetchArtistAlbumTrackURIs(uri, ^(NSArray *tracks, NSString *error) { finish(tracks); });
    else if (entityURI(uri, @"playlist")) SAPPlaylistReadList(uri, ^(id contents, NSString *error) {
        finish([contents isKindOfClass:NSDictionary.class] ? contents[@"items"] : nil);
    });
}

static void post(NSNotificationName name, NSArray *values) {
    NSArray *tracks = tracksIn(values);
    if (tracks.count) [NSNotificationCenter.defaultCenter postNotificationName:name object:nil userInfo:@{@"tracks": tracks}];
}

static void verifyRemovedBatch(NSArray<NSString *> *tracks, NSUInteger offset, uint64_t removeStartEpoch,
                               NSString *entity, NSUInteger attempt, BOOL anyConfirmed,
                               NSMutableArray<NSString *> *confirmed, NSMutableArray<NSString *> *remaining);

static void verifyRemovedTracks(NSArray<NSString *> *tracks, uint64_t removeStartEpoch, NSString *entity,
                                NSUInteger attempt, BOOL anyConfirmed) {
    ensureState();
    if (sg_allRemovedEpoch > removeStartEpoch) return;
    NSMutableArray<NSString *> *active = [NSMutableArray array];
    for (NSString *track in tracks) {
        if ([sg_trackRequestedEpoch[track] unsignedLongLongValue] <= removeStartEpoch) [active addObject:track];
    }
    if (!active.count) return;
    verifyRemovedBatch(active, 0, removeStartEpoch, entity, attempt, anyConfirmed,
                       [NSMutableArray array], [NSMutableArray array]);
}

static void verifyRemovedBatch(NSArray<NSString *> *tracks, NSUInteger offset, uint64_t removeStartEpoch,
                               NSString *entity, NSUInteger attempt, BOOL anyConfirmed,
                               NSMutableArray<NSString *> *confirmed, NSMutableArray<NSString *> *remaining) {
    if (sg_allRemovedEpoch > removeStartEpoch) return;
    if (offset >= tracks.count) {
        // Re-check request epochs at publish time: a track confirmed in an earlier batch may have
        // been re-downloaded while a later batch was in flight. Record removeStartEpoch (not a
        // completion-time epoch) so only additions older than the removal request are invalidated.
        NSMutableArray<NSString *> *publishable = [NSMutableArray array];
        for (NSString *track in confirmed) {
            if ([sg_trackRequestedEpoch[track] unsignedLongLongValue] <= removeStartEpoch) {
                recordRemovalEpoch(sg_trackRemovedEpoch, track, removeStartEpoch);
                [publishable addObject:track];
            }
        }
        if (publishable.count) {
            post(SAPOfflineLyricsRemovedNotification, publishable);
            anyConfirmed = YES;
        }
        NSMutableArray<NSString *> *stillRemaining = [NSMutableArray array];
        for (NSString *track in remaining) {
            if ([sg_trackRequestedEpoch[track] unsignedLongLongValue] <= removeStartEpoch) [stillRemaining addObject:track];
        }
        if (!stillRemaining.count) {
            if (entity && anyConfirmed) recordRemovalEpoch(sg_entityRemovedEpoch, entity, removeStartEpoch);
            return;
        }
        if (attempt + 1 >= kVerifyMaxAttempts) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kVerifyRetrySeconds * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            verifyRemovedTracks(stillRemaining, removeStartEpoch, entity, attempt + 1, anyConfirmed);
        });
        return;
    }
    NSUInteger count = MIN(kGetItemsBatchLimit, tracks.count - offset);
    NSArray<NSString *> *batch = [tracks subarrayWithRange:NSMakeRange(offset, count)];
    NSMutableData *request = [NSMutableData data];
    for (NSString *track in batch) [request appendData:SAPProtoBytes(1, [track dataUsingEncoding:NSUTF8StringEncoding])];
    SAPCallReadOnlyServiceCancellable(SAPOfflineService, @"GetItems", request, ^(NSData *data, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (sg_allRemovedEpoch > removeStartEpoch) return;
            NSDictionary<NSString *, NSNumber *> *states = error ? nil : parseOfflineItems(data, batch);
            for (NSString *track in batch) {
                if ([sg_trackRequestedEpoch[track] unsignedLongLongValue] > removeStartEpoch) continue;
                NSNumber *state = states[track];
                if (state && state.unsignedLongLongValue == 0) [confirmed addObject:track];
                else [remaining addObject:track];
            }
            verifyRemovedBatch(tracks, offset + count, removeStartEpoch, entity, attempt, anyConfirmed,
                               confirmed, remaining);
        });
    });
}

void SAPRequestOfflineLyrics(NSString *uri, NSArray *trackURLs) {
    if (!SAP_OFFLINE_LYRICS_PATCHED) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        ensureState();
        uint64_t epoch = ++sg_nextEpoch;
        if (trackURLs.count) {
            NSArray<NSString *> *tracks = tracksIn(trackURLs);
            for (NSString *track in tracks) sg_trackRequestedEpoch[track] = @(epoch);
            post(SAPOfflineLyricsRequestedNotification, tracks);
        } else if (entityURI(uri, @"track")) {
            sg_trackRequestedEpoch[uri] = @(epoch);
            post(SAPOfflineLyricsRequestedNotification, @[uri]);
        } else if (entityURI(uri, @"album") || entityURI(uri, @"playlist")) {
            // The native UI and the transport both report one album download: read its tracks once
            // unless a removal occurred after that read began.
            if (sg_readingAdd[uri] && [sg_readingAdd[uri] unsignedLongLongValue] > sg_lastRemovalEpoch) return;
            sg_readingAdd[uri] = @(epoch);
            readTracks(uri, ^(NSArray *tracks) {
                if ([sg_readingAdd[uri] unsignedLongLongValue] == epoch) [sg_readingAdd removeObjectForKey:uri];
                if (sg_allRemovedEpoch >= epoch || [sg_entityRemovedEpoch[uri] unsignedLongLongValue] >= epoch) return;
                NSMutableArray<NSString *> *valid = [NSMutableArray array];
                for (NSString *track in tracksIn(tracks)) {
                    if ([sg_trackRemovedEpoch[track] unsignedLongLongValue] >= epoch) continue;
                    if ([sg_trackRequestedEpoch[track] unsignedLongLongValue] < epoch)
                        sg_trackRequestedEpoch[track] = @(epoch);
                    [valid addObject:track];
                }
                post(SAPOfflineLyricsRequestedNotification, valid);
            });
        }
    });
}

void SAPRemoveOfflineLyrics(NSString *uri, NSArray *trackURLs) {
    if (!SAP_OFFLINE_LYRICS_PATCHED) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        ensureState();
        uint64_t removeStartEpoch = ++sg_nextEpoch;
        if ([uri isEqual:@"spotify:all"]) {
            sg_allRemovedEpoch = removeStartEpoch;
            sg_lastRemovalEpoch = removeStartEpoch;
            [sg_readingAdd removeAllObjects];
            [NSNotificationCenter.defaultCenter postNotificationName:SAPOfflineLyricsRemovedNotification object:nil
                                                            userInfo:@{@"all": @YES}];
        } else if (trackURLs.count) {
            NSArray<NSString *> *tracks = tracksIn(trackURLs);
            if (!tracks.count) return;
            sg_lastRemovalEpoch = removeStartEpoch;
            verifyRemovedTracks(tracks, removeStartEpoch, nil, 0, NO);
        } else if (entityURI(uri, @"track")) {
            sg_lastRemovalEpoch = removeStartEpoch;
            verifyRemovedTracks(@[uri], removeStartEpoch, nil, 0, NO);
        } else if (entityURI(uri, @"album") || entityURI(uri, @"playlist")) {
            sg_lastRemovalEpoch = removeStartEpoch;
            readTracks(uri, ^(NSArray *tracks) {
                verifyRemovedTracks(tracksIn(tracks), removeStartEpoch, uri, 0, NO);
            });
        }
    });
}

id SAPOfflineLyricsFollowCall(id service, id method, id payload, BOOL single, id callback) {
    if (!SAP_OFFLINE_LYRICS_PATCHED || ![payload isKindOfClass:NSData.class]) return callback;
    BOOL offline = [service isEqual:SAPOfflineService];
    BOOL playlist = [service isEqual:@"spotify.playlist_esperanto.proto.PlaylistService"] && [method isEqual:@"SetOfflineState"];
    BOOL add = offline && [method isEqual:@"AddDownload"];
    BOOL remove = offline && ([method isEqual:@"RemoveDownload"] || [method isEqual:@"RemoveAllDownloads"]);
    if (!add && !playlist && !remove) return callback;
    NSArray *fields = SAPProtoFields(payload);
    // Playlist offline state, field 3: 1 adds the download, 2 removes it.
    uint64_t state = playlist ? SAPProtoNumber(fields, 3, 0) : 0;
    if (add || state == 1) {
        SAPRequestOfflineLyrics(SAPProtoString(fields, add ? 2 : 1), nil);
        return callback;
    }
    if (!single || !callback || !(remove || state == 2)) return callback;
    NSString *uri = [method isEqual:@"RemoveAllDownloads"] ? @"spotify:all" : SAPProtoString(fields, remove ? 2 : 1);
    void (^next)(NSData *) = callback;
    return ^(NSData *data) {
        NSArray *reply = [data isKindOfClass:NSData.class] ? SAPProtoFields(data) : nil;
        uint64_t code = remove ? SAPProtoNumber(reply, 1, 0) : SAPProtoNumber(SAPProtoFields(SAPProtoData(reply, 1)), 1, 0);
        if (reply && (remove ? code == 0 : (code >= 200 && code < 300))) SAPRemoveOfflineLyrics(uri, nil);
        next(data);
    };
}

void SAPFetchOfflineLyricsMetadata(NSString *trackURI, void (^completion)(NSDictionary *)) {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!entityURI(trackURI, @"track")) { completion(nil); return; }
        static NSCache *cache;
        static NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
        if (!cache) { cache = [NSCache new]; cache.countLimit = 512; waiting = [NSMutableDictionary dictionary]; }
        NSDictionary *known = [cache objectForKey:trackURI];
        if (known) { completion(known); return; }
        if (waiting[trackURI]) { [waiting[trackURI] addObject:[completion copy]]; return; }
        waiting[trackURI] = [NSMutableArray arrayWithObject:[completion copy]];
        SAPCallReadOnlyServiceCancellable(@"spotify.metadata_esperanto.proto.ClassicMetadataService", @"GetEntity",
            SAPProtoBytes(1, [trackURI dataUsingEncoding:NSUTF8StringEncoding]), ^(NSData *data, NSString *error) {
                NSArray *item = SAPProtoFields(SAPProtoData(SAPProtoFields(data), 1));
                NSArray *track = SAPProtoFields(SAPProtoData(item, 4));
                // GetEntity.item.track.gid is the 16-byte id. An answer for a relinked or another track must not
                // name this one.
                NSData *gid = SAPProtoData(track, 1);
                NSString *identity = nil;
                if (gid.length == 16) {
                    uint8_t bytes[16];
                    memcpy(bytes, gid.bytes, 16);
                    const char *digits = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
                    char id[23] = {0};
                    for (NSInteger i = 21; i >= 0; i--) {
                        unsigned rest = 0;
                        for (unsigned j = 0; j < 16; j++) {
                            unsigned value = (rest << 8) | bytes[j];
                            bytes[j] = value / 62;
                            rest = value % 62;
                        }
                        id[i] = digits[rest];
                    }
                    identity = [@"spotify:track:" stringByAppendingString:@(id)];
                }
                NSString *title = SAPProtoString(track, 2), *artist = nil;
                for (NSDictionary *field in track)
                    if ([field[@"number"] unsignedIntValue] == 4 && [field[@"wire"] unsignedIntValue] == 2) {
                        artist = SAPProtoString(SAPProtoFields(field[@"value"]), 2);
                        if (artist.length) break;
                    }
                NSDictionary *result = nil;
                if (error || !item) result = @{@"unavailable": @YES};
                else if (!SAPProtoNumber(item, 1, 0) && [identity isEqual:trackURI] && title.length && artist.length) {
                    result = @{@"uri": trackURI, @"name": title, @"artist_name": artist};
                    [cache setObject:result forKey:trackURI];
                }
                NSArray *callbacks = [waiting[trackURI] copy];
                [waiting removeObjectForKey:trackURI];
                for (void (^callback)(NSDictionary *) in callbacks) callback(result);
            });
    });
}
