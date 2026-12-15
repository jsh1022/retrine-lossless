// Music Haptics > In the Background: iOS's own Music Haptics for Spotify. The system plays Apple Music's haptic track
// for a recording, in the background and on the lock screen too, for an app that declares
// MusicHapticsSupported (plist/liquid-glass.plist) and names the recording in its now playing info. Spotify
// names none, so the mod adds one to Spotify's info (Shared/Player/NowPlayingExtras.h), exactly one:
//
//   1. The track's ISRC, from Spotify's own metadata (SGHapticTrack.h), asked with the headers of Spotify's
//      own spclient requests. No search by name: a live take or a remaster has a name of the same song.
//   2. Apple Music's song for that ISRC, asked of its catalog by ISRC and taken only when it is the same
//      length within 2 s and has a haptic track. Its catalog id goes under MediaPlayer's iTunes Store
//      identifier key, the name MediaPlayer exports for it, resolved at runtime and skipped when missing.
//      The ISRC is left off then: MediaRemoteUI asks for the ISRC first when both are there, and an ISRC it
//      cannot find showed "Music Haptics unavailable" over the matched song playing (iOS 27.2).
//   3. Failing a song, the ISRC itself, and iOS asked whether it has a haptic track for it.
//
// A new track or a flipped switch takes the old identifier off at once, before anything is asked, and every
// answer carries the revision it was asked under, so one for an earlier track is dropped. Nothing is
// published while Music Haptics is off in Settings > Accessibility, or with In the Background off.
// iOS repeats its notifications as the now playing info changes; only a change in whether it is on or
// paused is acted on, since sending the info again on each would feed back into the system service.
//
// The handover to the mod's own (MusicHaptics.x): iOS plays the haptic track of the now playing song
// whether the app is in front or not (MAMusicHapticsManager reports its status per now playing song, with no
// foreground or background to it), so the mod's own stands down while iOS's status observer reports the named
// song playing. Before that report it stands down only for a while: while the track is asked about
// (Checking, at most kCheckingFor) and for kReadyGrace after an identifier with a haptic track is named
// (Ready), so the two do not play at once as iOS starts. With no report by then it plays again: a named song
// is no proof that iOS plays it (issue #22, where neither played). It also plays when iOS has none
// (Unavailable), with nothing asked (Waiting), while iOS's is paused from Control Center, and in an install
// that iOS does not list for Music Haptics.
//
// ponytail: the identifier rides on Spotify's info by title, as NowPlayingExtras matches it, so a next track
// with the same title can carry the last one's for the moment before the player reports it. Matching by the
// info's external content identifier would close that, in NowPlayingExtras for every owner.
#import <MediaAccessibility/MediaAccessibility.h>
#import <MediaPlayer/MediaPlayer.h>
#import <dlfcn.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerState.h"
#import "Haptics.h"
#import "SGHapticTrack.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

// A request that got no answer is sent this many times in all, this far apart.
static const NSUInteger kSpotifyTries = 3;
static const NSTimeInterval kSpotifyRetryAfter = 4;
static const NSUInteger kKeptISRCs = 100;
// How long a track may stay Checking, and how long Ready waits for iOS to report the song playing, before the
// mod's own plays again.
static const NSTimeInterval kCheckingFor = 10;
static const NSTimeInterval kReadyGrace = 3;

#pragma mark - Spotify's ISRC

// By track URI; NSNull for a track Spotify answered for with no ISRC.
static NSCache<NSString *, id> *sg_isrcs;

// `done` gets the ISRC, or nil, on the main queue. The headers are read again for every try: a refused one
// may have expired, and Spotify's next request of its own brings a fresh one. They are never logged.
typedef void (^ISRCReply)(NSString *isrc, BOOL answered, BOOL failed);
static dispatch_block_t askSpotify(NSString *uri, NSUInteger triesLeft, BOOL failed, BOOL allowConstrained, ISRCReply done) {
    __block BOOL cancelled = NO;
    __block dispatch_block_t cancelChild;
    cancelChild = SGSpotifyMetadataRequestAllowConstrained(SGSpotifyExtendedMetadataPath, SGHapticTrackRequest(uri), allowConstrained, ^(NSData *data, NSInteger status, NSError *error) {
            BOOL answered = NO;
            NSString *isrc = status == 200 ? SGHapticISRCInReply(data, uri, &answered) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                cancelChild = nil;
                if (cancelled) return;
                if (answered) {
                    [sg_isrcs setObject:isrc ?: (id)NSNull.null forKey:uri];
                    done(isrc, YES, failed);
                    return;
                }
                SGLog(@"isrc: Spotify's metadata for %@ not answered (%ld, %@), %lu tries left", uri, (long)status,
                      error.localizedDescription, (unsigned long)triesLeft - 1);
                if (triesLeft <= 1) {
                    done(nil, NO, failed || error != nil || status == 429 || status >= 500);
                    return;
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSpotifyRetryAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (!cancelled) cancelChild = askSpotify(uri, triesLeft - 1,
                        failed || error != nil || status == 429 || status >= 500, allowConstrained, done);
                });
            });
    });
    return ^{
        void (^cancel)(void) = ^{
            cancelled = YES;
            if (cancelChild) cancelChild();
            cancelChild = nil;
        };
        if (NSThread.isMainThread) cancel();
        else dispatch_async(dispatch_get_main_queue(), cancel);
    };
}

void SGSpotifyISRC(NSString *uri, NSUInteger tries, void (^done)(NSString *isrc)) {
    SGSpotifyISRCWithOutcome(uri, tries, ^(NSString *isrc, BOOL failed) { done(isrc); });
}

static dispatch_block_t readISRC(NSString *uri, NSUInteger tries, BOOL allowConstrained, ISRCReply done) {
    id kept = [sg_isrcs objectForKey:uri];
    if (kept) {
        done(kept == NSNull.null ? nil : kept, YES, NO);
        return ^{};
    }
    return askSpotify(uri, MAX(tries, 1), NO, allowConstrained, done);
}

dispatch_block_t SGSpotifyISRCWithOutcome(NSString *uri, NSUInteger tries, void (^done)(NSString *isrc, BOOL failed)) {
    return readISRC(uri, tries, YES, ^(NSString *isrc, BOOL answered, BOOL failed) { done(isrc, failed); });
}

dispatch_block_t SGSpotifyISRCAllowConstrained(NSString *uri, NSUInteger tries, BOOL allowConstrained, void (^done)(NSString *isrc, BOOL answered)) {
    return readISRC(uri, tries, allowConstrained, ^(NSString *isrc, BOOL answered, BOOL failed) { done(isrc, answered); });
}

#pragma mark - iOS

// MediaPlayer's iTunes Store identifier key: exported as _MPNowPlayingInfoPropertyiTunesStoreIdentifier
// (the iOS 27 SDK's MediaPlayer.tbd lists __MPNowPlayingInfoPropertyiTunesStoreIdentifier), not in its headers.
static NSString *storeIDKey(void) {
    static NSString *key;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *slot = dlsym(RTLD_DEFAULT, "_MPNowPlayingInfoPropertyiTunesStoreIdentifier");
        id value = slot ? (__bridge id)*(void **)slot : nil;
        key = [value isKindOfClass:NSString.class] ? value : nil;
        if (!key) SGLog(@"music haptics: MediaPlayer has no iTunes Store identifier key, the ISRC is named instead");
    });
    return key;
}

// Whether Music Haptics is on in Settings > Accessibility. On iOS 27 isActive follows Control Center's pause
// instead and stays YES with the switch off; the read-only musicHapticsEnabled tells them apart where it is.
API_AVAILABLE(ios(18.0))
static BOOL systemEnabled(MAMusicHapticsManager *manager) {
    SEL enabled = NSSelectorFromString(@"musicHapticsEnabled");
    if ([manager respondsToSelector:enabled]) return ((BOOL (*)(id, SEL))objc_msgSend)(manager, enabled);
    return manager.isActive;
}

#pragma mark - following the player

typedef NS_ENUM(NSInteger, SGNativePhase) {
    SGNativeWaiting,       // nothing to look up yet
    SGNativeChecking,      // asking Spotify, Apple or iOS
    SGNativeReady,         // an identifier with a haptic track is named
    SGNativeUnavailable,   // nothing named, or iOS has no haptic track for it
};

API_AVAILABLE(ios(18.0))
@interface SGNativeMusicHaptics : NSObject <SGPlayerStateObserver>
- (void)follow:(SPTPlayerState *)state again:(BOOL)again;
- (void)refreshSystemFollowingTrack:(BOOL)force;
@end

@implementation SGNativeMusicHaptics {
    NSString *_track;
    NSUInteger _revision;
    SGNativePhase _phase;
    NSString *_isrc, *_songID;   // what the track is known by, and Apple's song when one matched
    BOOL _known, _enabled, _active, _listed;
    id _observer;
    NSString *_observedCode;
    BOOL _observedActive;
    BOOL _graceOver;   // Ready for kReadyGrace with no report that iOS plays the song
    dispatch_block_t _cancelISRC;
}

- (BOOL)eligible {
    return SGMusicHapticsInBackground() && SGMusicHapticsListedByInstall() && _enabled && _active;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!SGMusicHapticsInBackground()) return;
    [self follow:state again:NO];
}

- (void)setPhase:(SGNativePhase)phase {
    _phase = phase;
    NSUInteger revision = _revision;
    if (phase == SGNativeChecking) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kCheckingFor * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (revision != self->_revision || self->_phase != SGNativeChecking) return;
            // Answers still to come for this track are dropped, so a late one cannot undo this.
            self->_revision++;
            if (self->_cancelISRC) { self->_cancelISRC(); self->_cancelISRC = nil; }
            SGLog(@"music haptics: no answer for %@ in %.0f s, unavailable", self->_track, kCheckingFor);
            self.phase = SGNativeUnavailable;
        });
    } else if (phase == SGNativeReady) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kReadyGrace * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (revision != self->_revision || self->_phase != SGNativeReady || [self iOSPlays]) return;
            self->_graceOver = YES;
            SGLog(@"music haptics: iOS has not reported %@ playing in %.0f s, the mod's own plays", self->_track, kReadyGrace);
            [self showStatus];
        });
    }
    [self showStatus];
}

// A status callback alone is not proof: it has to be for the identifier named, and iOS active for it.
- (BOOL)iOSPlays {
    return _observedActive && ([_observedCode isEqualToString:_isrc] || [_observedCode isEqualToString:_songID]);
}

// Every change ends here: the status, and whether the mod's own stands down.
- (void)showStatus {
    // follow: leaves Waiting only with In the Background on, iOS's switch on and a track playing.
    BOOL starting = _phase == SGNativeChecking || (_phase == SGNativeReady && !_graceOver);
    SGMusicHapticsSetSystemCovers(SGMusicHapticsListedByInstall() && _enabled && _active && ([self iOSPlays] || starting));
    NSString *status;
    if (!_enabled) status = @"Off in iOS";
    else if (!_active) status = @"Paused in Control Center";
    else if (_phase == SGNativeChecking) status = @"Checking";
    else if (_phase == SGNativeUnavailable) status = @"Unavailable";
    else if (_phase == SGNativeWaiting) status = @"Waiting";
    else status = [self iOSPlays] ? @"Playing" : @"Sent, iOS not playing yet";
    SGSetMusicHapticsStatus(status);
}

- (void)publish:(NSDictionary *)extras title:(NSString *)title {
    SGNowPlayingSetExtras(@"haptics", extras, title);
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"music haptics: %@ named for iOS's Music Haptics", extras.allValues.firstObject);
}

// `again` follows the same track anew: a switch, or iOS's, changed.
- (void)follow:(SPTPlayerState *)state again:(BOOL)again {
    NSString *track = SGURIString(state.track.URI);
    if (!again && (track == _track || [track isEqualToString:_track])) return;
    _track = track;
    NSUInteger revision = ++_revision;
    if (_cancelISRC) { _cancelISRC(); _cancelISRC = nil; }
    _isrc = _songID = nil;
    _observedCode = nil;
    _observedActive = NO;
    _graceOver = NO;
    // Off before anything is asked, so no answer can arrive while the last track's is still named.
    SGNowPlayingSetExtras(@"haptics", nil, nil);
    if (![self eligible] || !track) {
        self.phase = SGNativeWaiting;
        return;
    }
    // Episodes, ads and local files have no ISRC of Spotify's.
    if (!SGHapticIsTrackURI(track)) {
        self.phase = SGNativeUnavailable;
        return;
    }
    NSString *title = state.track.trackTitle;
    id length = state.track.metadata[@"duration"];
    double ms = [length respondsToSelector:@selector(doubleValue)] && [length doubleValue] > 0 ? [length doubleValue] : state.duration * 1000;
    self.phase = SGNativeChecking;
    __weak SGNativeMusicHaptics *weakSelf = self;
    dispatch_block_t cancel = SGSpotifyISRCWithOutcome(track, kSpotifyTries, ^(NSString *isrc, BOOL failed) {
        SGNativeMusicHaptics *strongSelf = weakSelf;
        if (!strongSelf || revision != strongSelf->_revision || ![strongSelf eligible]) return;
        strongSelf->_cancelISRC = nil;
        if (!isrc) {
            strongSelf.phase = SGNativeUnavailable;
            return;
        }
        strongSelf->_isrc = isrc;
        SGMotionSongsWithISRC(isrc, ^(NSArray *songs) {
            SGNativeMusicHaptics *inner = weakSelf;
            if (!inner || revision != inner->_revision || ![inner eligible]) return;
            NSString *song = SGHapticSongIn(songs, isrc, ms), *key = storeIDKey();
            if (song && key) {
                inner->_songID = song;
                [inner publish:@{key: @(song.longLongValue)} title:title];
                inner.phase = SGNativeReady;
                return;
            }
            [inner publish:@{MPNowPlayingInfoPropertyInternationalStandardRecordingCode: isrc} title:title];
            [MAMusicHapticsManager.sharedManager checkHapticTrackAvailabilityForMediaMatchingCode:isrc completionHandler:^(BOOL available) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGNativeMusicHaptics *checked = weakSelf;
                    if (checked && revision == checked->_revision && [checked eligible])
                        checked.phase = available ? SGNativeReady : SGNativeUnavailable;
                });
            }];
        });
    });
    if (revision == _revision && _phase == SGNativeChecking && !_isrc) _cancelISRC = cancel;
}

// addStatusObserver: can answer nil while the switch in Accessibility is off, so it is asked again whenever
// iOS's state or the app's comes back.
- (void)observe {
    if (_observer || !_enabled) return;
    __weak SGNativeMusicHaptics *weakSelf = self;
    _observer = [MAMusicHapticsManager.sharedManager addStatusObserver:^(NSString *code, BOOL active) {
        if (!SGMusicHapticsInBackground()) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGNativeMusicHaptics *strongSelf = weakSelf;
            if (!strongSelf || !SGMusicHapticsInBackground()) return;
            strongSelf->_observedCode = code;
            strongSelf->_observedActive = active;
            static NSUInteger logged;
            if (logged++ < 6) SGLog(@"music haptics: iOS reports %@ %@", code, active ? @"playing" : @"not playing");
            [strongSelf showStatus];
        });
    }];
}

- (void)refreshSystemFollowingTrack:(BOOL)force {
    if (!SGMusicHapticsInBackground()) return;
    MAMusicHapticsManager *manager = MAMusicHapticsManager.sharedManager;
    BOOL enabled = systemEnabled(manager), active = manager.isActive, listed = SGMusicHapticsListedByInstall();
    BOOL first = !_known;
    if (!first && enabled == _enabled && active == _active && listed == _listed) {
        [self observe];
        if (force) [self follow:SGPlayerState() again:YES];
        return;
    }
    _known = YES;
    _enabled = enabled;
    _active = active;
    _listed = listed;
    SGSetSystemMusicHapticsOn(enabled);
    SGLog(@"music haptics: iOS's Music Haptics %@, %@", enabled ? @"on" : @"off", active ? @"active" : @"paused");
    [self observe];
    [self follow:SGPlayerState() again:YES];
}

@end

API_AVAILABLE(ios(18.0))
static SGNativeMusicHaptics *systemHaptics(void) {
    static SGNativeMusicHaptics *native;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        native = [SGNativeMusicHaptics new];
        SGAddPlayerStateObserver(native);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        void (^changed)(NSNotification *) = ^(NSNotification *note) { [native refreshSystemFollowingTrack:NO]; };
        // iOS's own may come from any thread: heard there and handed to main without waiting (AGENTS.md).
        void (^changedFromAnywhere)(NSNotification *) = ^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ [native refreshSystemFollowingTrack:NO]; });
        };
        [center addObserverForName:MAMusicHapticsManagerActiveStatusDidChangeNotification object:nil queue:nil usingBlock:changedFromAnywhere];
        // Not in the SDK's headers, though MediaAccessibility exports it: posted as the switch in Accessibility moves.
        void *enabledName = dlsym(RTLD_DEFAULT, "MAMusicHapticsEnabledStatusDidChangeNotification");
        id name = enabledName ? (__bridge id)*(void **)enabledName : nil;
        if ([name isKindOfClass:NSString.class]) [center addObserverForName:name object:nil queue:nil usingBlock:changedFromAnywhere];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:changed];
    });
    return native;
}

%ctor {
    SGMigrateMusicHaptics();
    // ISRC lookups also serve animated artwork, independent of the haptics switches.
    sg_isrcs = [NSCache new];
    sg_isrcs.countLimit = kKeptISRCs;
    if (@available(iOS 18.0, *)) {
        __block BOOL background = SGMusicHapticsInBackground();
        if (background) dispatch_async(dispatch_get_main_queue(), ^{ [systemHaptics() refreshSystemFollowingTrack:NO]; });
        [NSNotificationCenter.defaultCenter addObserverForName:SGMusicHapticsSwitchesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (SGMusicHapticsInBackground() == background) return;
            background = !background;
            SGNativeMusicHaptics *native = systemHaptics();
            if (background) [native refreshSystemFollowingTrack:YES];
            else [native follow:SGPlayerState() again:YES];
        }];
    } else {
        SGSetMusicHapticsStatus(@"Needs iOS 18");
    }
}
