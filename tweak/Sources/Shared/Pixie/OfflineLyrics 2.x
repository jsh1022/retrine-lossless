// Lyrics for Pixie's downloads, offline. When Spotify is asked to download a track, album or playlist, Pixie names its
// tracks (NativeDownloads/src/Spotify/OfflineLyrics.m); the sources are asked for each one in
// turn, and the lines go into Spotify's own offline lyrics table (OfflineLyricsStore.swift). A removed download puts
// back what was there. Runs only in builds where Pixie patched Spotify to read that table (SAPOfflineLyricsPatched);
// new fetches require an enabled lyrics source and active admission, while removal always restores previously
// injected rows.
#import <dlfcn.h>
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/LyricsSources/LyricsSources.h"

@interface SGOfflineLyricsStore : NSObject
+ (void)save:(NSString *)trackID texts:(NSArray<NSString *> *)texts starts:(NSArray<NSNumber *> *)starts synced:(BOOL)synced
    provider:(NSString *)provider done:(void (^)(NSString *error))done;
+ (void)remove:(NSArray<NSString *> *)trackIDs done:(void (^)(NSString *error))done;
@end

typedef void (*SGPixieMetadata)(NSString *, void (^)(NSDictionary *));

static NSString *const kTrackPrefix = @"spotify:track:";
// Pixie's exports, looked up on the first notification: Pixie's dylib may load after this one.
static SGPixieMetadata sg_metadata;
static BOOL patched(void) {
    static BOOL patched;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BOOL (*exported)(void) = dlsym(RTLD_DEFAULT, "SAPOfflineLyricsPatched");
        patched = exported && exported();
        sg_metadata = dlsym(RTLD_DEFAULT, "SAPFetchOfflineLyricsMetadata");
    });
    return patched;
}
// Main queue: the tracks still to ask for, in order, and whether one is being asked for now.
static NSMutableOrderedSet<NSString *> *sg_pending;
static NSString *sg_asking;
// The download of the track being asked for was removed meanwhile: its answer is not saved.
static BOOL sg_askingRemoved;
// Bounds an immediate active retry after retirement (e.g. unlock or source change) to one pass per track.
static NSString *sg_activeRetried;

static NSArray<NSString *> *trackIDs(NSArray *uris) {
    NSMutableArray *ids = [NSMutableArray array];
    for (NSString *uri in uris)
        if ([uri isKindOfClass:NSString.class] && [uri hasPrefix:kTrackPrefix]) [ids addObject:[uri substringFromIndex:kTrackPrefix.length]];
    return ids;
}

static void requeueFront(NSString *trackID) {
    if (!trackID.length) return;
    [sg_pending removeObject:trackID];
    [sg_pending insertObject:trackID atIndex:0];
}

// One track at a time, so a playlist does not ask every source for every song at once.
static void askNext(void) {
    if (sg_asking || !sg_pending.count) return;
    if (!SGLyricsEnabled()) {
        [sg_pending removeAllObjects];
        sg_activeRetried = nil;
        return;
    }
    if (!SGLyricsMayStartRequest()) return;
    NSString *trackID = sg_pending.firstObject;
    [sg_pending removeObjectAtIndex:0];
    sg_asking = trackID;
    sg_askingRemoved = NO;
    void (^next)(void) = ^{
        sg_asking = nil;
        askNext();
    };
    void (^fetch)(NSDictionary *) = ^(NSDictionary *metadata) {
        if (sg_askingRemoved) {
            sg_activeRetried = nil;
            next();
            return;
        }
        if (!SGLyricsEnabled()) {
            sg_asking = nil;
            sg_activeRetried = nil;
            [sg_pending removeAllObjects];
            return;
        }
        if (!SGLyricsMayStartRequest()) {
            requeueFront(trackID);
            sg_asking = nil;
            return;
        }
        // Most sources search by name, and the player names only what it plays.
        SGLyricsNoteTrackNames(trackID, metadata[@"name"], metadata[@"artist_name"]);
        SGLyricsFetchWithStatus(trackID, ^(SGLyricsResult *result, BOOL retired) {
            if (sg_askingRemoved) {
                sg_activeRetried = nil;
                next();
                return;
            }
            if (retired && !result.texts.count) {
                sg_asking = nil;
                if (!SGLyricsEnabled()) {
                    [sg_pending removeAllObjects];
                    sg_activeRetried = nil;
                    return;
                }
                if (!SGLyricsMayStartRequest()) {
                    requeueFront(trackID);
                    return;
                }
                if (![sg_activeRetried isEqualToString:trackID]) {
                    sg_activeRetried = trackID;
                    requeueFront(trackID);
                    askNext();
                    return;
                }
                sg_activeRetried = nil;
                askNext();
                return;
            }
            sg_activeRetried = nil;
            if (!result.texts.count) {
                SGLog(@"offline lyrics: no lyrics for %@", trackID);
                next();
                return;
            }
            [SGOfflineLyricsStore save:trackID texts:result.texts starts:result.starts synced:result.synced
                              provider:result.provider ?: @"Vitrine" done:^(NSString *error) {
                if (error) SGLog(@"offline lyrics: %@ not saved: %@", trackID, error);
                else SGLog(@"offline lyrics: %@ saved, %lu lines from %@", trackID, (unsigned long)result.texts.count, result.provider);
                dispatch_async(dispatch_get_main_queue(), next);
            }];
        });
    };
    if (sg_metadata) sg_metadata([kTrackPrefix stringByAppendingString:trackID], fetch);
    else fetch(nil);
}

%ctor {
    sg_pending = [NSMutableOrderedSet orderedSet];
    // Pixie posts on the main queue; queue:nil runs the blocks there without waiting on it.
    [NSNotificationCenter.defaultCenter addObserverForName:@"SAPOfflineLyricsRequested" object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        if (!patched() || !SGLyricsEnabled()) return;
        for (NSString *trackID in trackIDs(note.userInfo[@"tracks"])) {
            if (sg_asking && !sg_askingRemoved && [sg_asking isEqualToString:trackID]) continue;
            [sg_pending addObject:trackID];
        }
        askNext();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:@"SAPOfflineLyricsRemoved" object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        if (!patched()) return;
        BOOL all = [note.userInfo[@"all"] boolValue];
        NSArray<NSString *> *ids = all ? nil : trackIDs(note.userInfo[@"tracks"]);
        if (all) {
            [sg_pending removeAllObjects];
            sg_activeRetried = nil;
        } else {
            [sg_pending removeObjectsInArray:ids];
            if (sg_activeRetried && [ids containsObject:sg_activeRetried]) sg_activeRetried = nil;
        }
        if (sg_asking && (all || [ids containsObject:sg_asking])) sg_askingRemoved = YES;
        [SGOfflineLyricsStore remove:ids done:^(NSString *error) {
            if (error) SGLog(@"offline lyrics: removing %@ failed: %@", all ? @"every download" : ids, error);
        }];
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        if (!patched()) return;
        if (sg_asking) SGLyricsResumeDeferred();
        askNext();
    }];
}
