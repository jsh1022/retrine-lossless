// NowPlayingExtras.h says what this is and why it stores nothing of Spotify's.
#import <MediaPlayer/MediaPlayer.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"

// Read on whatever thread Spotify sets the info from, written on the main one.
static NSObject *sg_lock;
static NSMutableDictionary<NSString *, NSDictionary *> *sg_extras;         // by owner
static NSMutableDictionary<NSString *, NSString *> *sg_titles;             // by owner
static NSMutableDictionary<NSString *, NSDictionary *> *sg_cleared;        // deferred strip by owner
static NSMutableDictionary<NSString *, NSString *> *sg_clearedTitles;      // outgoing title by owner
static double sg_elapsed, sg_rate;
static CFAbsoluteTime sg_clockAt;
NSNotificationName const SGNowPlayingInfoDidChangeNotification = @"spotifyglass.nowPlayingInfoDidChange";
static BOOL sg_notificationPending;   // under sg_lock
static _Thread_local BOOL sg_resendingExtras;
static _Thread_local NSUInteger sg_suppressInfoChange;
// A newer player clock wins over the last MediaPlayer setter. Read its live position
// only on an actual resend, not on every report when nobody needs metadata.
static atomic_bool sg_playerClockNewer;
static atomic_bool sg_hideExplicit;

static void ensureInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_lock = [NSObject new];
        sg_extras = [NSMutableDictionary dictionary];
        sg_titles = [NSMutableDictionary dictionary];
        sg_cleared = [NSMutableDictionary dictionary];
        sg_clearedTitles = [NSMutableDictionary dictionary];
    });
}

void SGNowPlayingSuppressInfoChange(void (^work)(void)) {
    if (!work) return;
    sg_suppressInfoChange++;
    @try {
        work();
    } @finally {
        sg_suppressInfoChange--;
    }
}

@interface SGExtrasClockObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGExtrasClockObserver
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state { atomic_store(&sg_playerClockNewer, true); }
@end

static void infoChanged(void) {
    if (sg_resendingExtras || sg_suppressInfoChange > 0) return;
    @synchronized (sg_lock) {
        if (sg_notificationPending) return;
        sg_notificationPending = YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        @synchronized (sg_lock) { sg_notificationPending = NO; }
        [NSNotificationCenter.defaultCenter postNotificationName:SGNowPlayingInfoDidChangeNotification object:nil];
    });
}

static BOOL infoCarriesAny(NSDictionary *info, NSDictionary *values) {
    for (id key in values) {
        if ([info[key] isEqual:values[key]]) return YES;
    }
    return NO;
}

static BOOL trackIsExplicit(SPTPlayerTrack *track) {
    NSDictionary *meta = track.metadata;
    return [meta isKindOfClass:NSDictionary.class]
        && ([@"true" isEqual:meta[@"is_explicit"]] || [@"true" isEqual:meta[@"is_19_plus"]]);
}

// `stale` are an owner's old keys: the info the getter gives back can still carry them, and the hook puts
// back only the extras that are current.
static void resend(NSArray *stale, NSDictionary *overrides) {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    NSMutableDictionary *info = [center.nowPlayingInfo mutableCopy];
    if (!info) return;
    if (stale.count) [info removeObjectsForKeys:stale];
    if (overrides.count) [info addEntriesFromDictionary:overrides];
    @synchronized (sg_lock) {
        if (sg_clockAt > 0) {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(sg_elapsed + sg_rate * (CFAbsoluteTimeGetCurrent() - sg_clockAt));
            info[MPNowPlayingInfoPropertyPlaybackRate] = @(sg_rate);
        }
    }
    if (atomic_load(&sg_playerClockNewer) && info[MPNowPlayingInfoPropertyElapsedPlaybackTime]) {
        SPTPlayerState *state = SGPlayerState();
        if ([state.track.trackTitle isEqual:info[MPMediaItemPropertyTitle]]) {
            BOOL paused = state.isPaused;
            double rate = paused ? 0 : state.playbackSpeed;
            // position already runs forward at the effective speed, including the mod's.
            double seconds = paused ? state.positionAsOfTimestamp : state.position;
            if (isfinite(rate) && rate >= 0 && isfinite(seconds) && seconds >= 0) {
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(seconds);
                info[MPNowPlayingInfoPropertyPlaybackRate] = @(rate);
            }
        }
    }
    BOOL resending = sg_resendingExtras;
    sg_resendingExtras = YES;
    center.nowPlayingInfo = info;
    sg_resendingExtras = resending;
}

void SGNowPlayingSetExtras(NSString *owner, NSDictionary *extras, NSString *title) {
    ensureInit();
    NSDictionary *old, *cleared;
    NSString *clearedTitle;
    BOOL clearDeferred = NO;
    @synchronized (sg_lock) {
        old = sg_extras[owner];
        cleared = sg_cleared[owner];
        clearedTitle = sg_clearedTitles[owner];
        sg_extras[owner] = extras.count ? extras : nil;
        sg_titles[owner] = extras.count ? title : nil;
        clearDeferred = !extras.count ? (!title || [title isEqual:clearedTitle]) : (title && [title isEqual:clearedTitle]);
        if (clearDeferred) {
            sg_cleared[owner] = nil;
            sg_clearedTitles[owner] = nil;
        }
    }
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    if (extras.count) {
        if (title && [info[MPMediaItemPropertyTitle] isEqual:title]) {
            NSMutableArray *stale = [NSMutableArray array];
            if (old.count) [stale addObjectsFromArray:old.allKeys];
            if (clearDeferred && cleared.count) [stale addObjectsFromArray:cleared.allKeys];
            resend(stale, nil);
        }
        return;
    }
    // Cleared, they are taken off if they are still on: the next track can have the same title, and then
    // the last track's artwork or ISRC rode on its info. A title-scoped clear only drops the current
    // track's extras, leaving a previous track's deferred clear intact until Off or the next setter.
    NSMutableArray *stale = [NSMutableArray array];
    if (infoCarriesAny(info, old)) [stale addObjectsFromArray:old.allKeys];
    if (clearDeferred && infoCarriesAny(info, cleared)) [stale addObjectsFromArray:cleared.allKeys];
    if (stale.count) resend(stale, nil);
}

void SGNowPlayingClearExtrasForTrack(NSString *owner, NSString *nextTitle) {
    ensureInit();
    NSDictionary *old;
    @synchronized (sg_lock) {
        old = sg_extras[owner];
        NSString *oldTitle = sg_titles[owner];
        sg_extras[owner] = nil;
        sg_titles[owner] = nil;
        if (old.count && oldTitle && !sg_cleared[owner]) {
            sg_cleared[owner] = old;
            sg_clearedTitles[owner] = oldTitle;
        }
    }
    if (!old.count) return;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    if (!nextTitle || ![info[MPMediaItemPropertyTitle] isEqual:nextTitle] || !infoCarriesAny(info, old)) return;
    @synchronized (sg_lock) {
        if (sg_cleared[owner] == old) {
            sg_cleared[owner] = nil;
            sg_clearedTitles[owner] = nil;
        }
    }
    resend(old.allKeys, nil);
}

void SGNowPlayingSetHideExplicit(BOOL hide) {
    ensureInit();
    if (atomic_exchange(&sg_hideExplicit, hide) == hide) return;
    dispatch_block_t apply = ^{
        BOOL current = atomic_load(&sg_hideExplicit);
        NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
        if (!info) return;
        if (current) {
            if (info[MPMediaItemPropertyIsExplicit]) resend(@[MPMediaItemPropertyIsExplicit], nil);
            return;
        }
        if ([info[MPMediaItemPropertyIsExplicit] boolValue]) return;
        SPTPlayerState *state = SGPlayerState();
        if (![state.track.trackTitle isEqual:info[MPMediaItemPropertyTitle]]) return;
        if (trackIsExplicit(state.track)) resend(@[], @{MPMediaItemPropertyIsExplicit: @YES});
    };
    if (NSThread.isMainThread) apply();
    else dispatch_async(dispatch_get_main_queue(), apply);
}

%hook MPNowPlayingInfoCenter
- (void)setNowPlayingInfo:(NSDictionary *)info {
    ensureInit();
    NSMutableDictionary *added = nil;
    NSMutableArray *removed = nil;
    BOOL hideExplicit = atomic_load(&sg_hideExplicit);
    if (info) {
        id title = info[MPMediaItemPropertyTitle];
        @synchronized (sg_lock) {
            if (info[MPNowPlayingInfoPropertyElapsedPlaybackTime]) {
                if (!sg_resendingExtras && !sg_suppressInfoChange) atomic_store(&sg_playerClockNewer, false);
                sg_elapsed = [info[MPNowPlayingInfoPropertyElapsedPlaybackTime] doubleValue];
                // A rate left out runs at 1, as LockScreenLyrics.x reads it.
                NSNumber *rate = info[MPNowPlayingInfoPropertyPlaybackRate];
                sg_rate = rate ? rate.doubleValue : 1;
                sg_clockAt = CFAbsoluteTimeGetCurrent();
            }
            if (title && sg_cleared.count) {
                for (NSString *owner in sg_cleared.allKeys) {
                    if ([title isEqual:sg_clearedTitles[owner]]) continue;
                    NSDictionary *stale = sg_cleared[owner];
                    for (id key in stale) {
                        if (![info[key] isEqual:stale[key]]) continue;
                        if (!removed) removed = [NSMutableArray array];
                        [removed addObject:key];
                    }
                    sg_cleared[owner] = nil;
                    sg_clearedTitles[owner] = nil;
                }
            }
            for (NSString *owner in sg_extras) {
                if (![title isEqual:sg_titles[owner]]) continue;
                if (!added) added = [NSMutableDictionary dictionary];
                [added addEntriesFromDictionary:sg_extras[owner]];
            }
        }
        if (hideExplicit && info[MPMediaItemPropertyIsExplicit]) {
            if (!removed) removed = [NSMutableArray array];
            [removed addObject:MPMediaItemPropertyIsExplicit];
        }
    }
    if (!added && !removed) {
        %orig;
        infoChanged();
        return;
    }
    NSMutableDictionary *withExtras = [info mutableCopy];
    if (removed) [withExtras removeObjectsForKeys:removed];
    if (added) [withExtras addEntriesFromDictionary:added];
    %orig(withExtras);
    infoChanged();
}
%end

%ctor {
    ensureInit();
    static SGExtrasClockObserver *observer;
    observer = [SGExtrasClockObserver new];
    SGAddPlayerStateObserver(observer);
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerSpeedDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        atomic_store(&sg_playerClockNewer, true);
    }];
    %init;
}
