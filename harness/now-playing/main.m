// Checks what reaches the system's now playing through the mod's two hooks of the setter,
// Shared/Player/NowPlayingExtras.x and Shared/LockScreenLyrics/LockScreenLyrics.x, built as the tweak
// builds them. The system's setter and getter are replaced underneath both (this file links first, so its
// constructor runs before their %ctors), and Karaoke is a stub with two lines. Run with LSL=1 for lock
// screen lyrics on, without it for off; it exits non-zero on the first check that fails.
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#include <stdlib.h>
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Headers/SPTPlayer.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "artwork.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/ArtistBlock/ArtistBlock.h"

#pragma mark - the system, underneath

static NSDictionary *sg_system;   // what the system was last given
static NSUInteger sg_sets;

static void systemSet(id self, SEL _cmd, NSDictionary *info) {
    extern void harnessRecordPublished(NSDictionary *);
    harnessRecordPublished(info);
    sg_system = info;
    sg_sets++;
}

static NSDictionary *systemGet(id self, SEL _cmd) {
    return sg_system;
}

__attribute__((constructor)) static void underneath(void) {
    Class center = MPNowPlayingInfoCenter.class;
    class_replaceMethod(center, @selector(setNowPlayingInfo:), (IMP)systemSet, "v@:@");
    class_replaceMethod(center, @selector(nowPlayingInfo), (IMP)systemGet, "@@:");
}

#pragma mark - stubs

// These preference stubs read live values or fallbacks, so there is no cache to invalidate.
void SGPrefsChanged(void) {}
void SGMigrateKey(NSString *from, NSString *to) {}

BOOL harnessActivityOn;
static BOOL artistBlockOn, featured;
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGKeyArtistBlock]) return artistBlockOn;
    if ([key isEqual:SGKeyArtistBlockFeatured]) return featured;
    if ([key isEqual:SGKeyLiveActivity]) return harnessActivityOn;
    if ([key isEqual:SGKeyLiveActivityArtwork]) {
        id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
        return value ? [value boolValue] : fallback;
    }
    if ([key isEqual:SGKeyLockScreenKeepWidgetCover] || [key isEqual:SGKeyLockScreenTranslation]
        || [key isEqual:SGKeyLiveActivityTranslation] || [key isEqual:SGKeyLiveActivityExplicitBadge])
        return [NSUserDefaults.standardUserDefaults boolForKey:key];
    return [key isEqual:SGKeyLockScreenLyrics] ? getenv("LSL") != NULL : fallback;
}
BOOL SGEnabled(NSString *key) { return SGFlag(key, YES); }

@implementation SPTPlayerTrack {
@public
    NSString *_title;
    NSString *_uri;
    NSString *_uid;
    NSDictionary *_metadata;
}
- (NSString *)trackTitle { return _title; }
- (id)URI { return _uri; }
- (id)artistURI { return _metadata[@"artist_uri"]; }
- (id)UID { return _uid; }
- (NSDictionary *)metadata { return _metadata ?: @{}; }
- (NSString *)artistName { return _metadata[@"artist_name"] ?: @"Artist"; }
@end

BOOL harnessPlaying;
BOOL harnessBuffering;
BOOL harnessRepeatContext, harnessRepeatTrack;
NSArray *harnessFutureTracks;
double harnessRate = 1;
double harnessDuration;
SPTPlayerTrack *harnessTrack(NSString *uri, NSString *title) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    track->_uri = uri;
    track->_title = title;
    track->_uid = uri;
    return track;
}
@implementation SPTPlayerOptions
- (BOOL)shufflingContext { return NO; }
- (BOOL)repeatingContext { return harnessRepeatContext; }
- (BOOL)repeatingTrack { return harnessRepeatTrack; }
@end
#include "player-option-overrides.inc"
NSMutableArray<NSDictionary *> *harnessCombinedRepeatCalls;
NSMutableArray<NSString *> *harnessLegacyRepeatCalls;
static SPTPlayerOptions *harnessOptions;
@implementation SPTPlayerState {
@public
    SPTPlayerTrack *_track;
    NSString *_playback;
}
- (id)playbackId { return _playback; }
- (SPTPlayerTrack *)track { return _track; }
- (BOOL)isPaused { return !harnessPlaying; }
- (BOOL)isPlaying { return harnessPlaying; }
- (BOOL)isBuffering { return harnessBuffering; }
- (SPTPlayerOptions *)options { return harnessOptions ?: (harnessOptions = [SPTPlayerOptions new]); }
- (double)position { return SGKaraokePositionMs() / 1000.; }
- (double)positionAsOfTimestamp { return self.position; }
- (NSArray *)future { return harnessFutureTracks; }
- (double)playbackSpeed { return harnessRate; }
- (double)duration { return harnessDuration; }
@end

@interface CommandPlayer : NSObject
@property (nonatomic) SPTPlayerState *state;
@property NSUInteger reads;
@end
@implementation CommandPlayer
@synthesize state = _state;
- (SPTPlayerState *)state { self.reads++; return _state; }
@end

static NSMutableArray *commands;
static dispatch_block_t duringCommand;
static void recordCommand(id receiver, NSString *route, CommandPlayer *player) {
    SPTPlayerState *live = player.state;
    [commands addObject:@[receiver, route, live.track.URI ?: @"", (live ? live->_playback : nil) ?: @"",
                           (live.track ? live.track->_uid : nil) ?: @""]];
    if (duringCommand) duringCommand();
}
@interface SPTEsperantoPlayer : CommandPlayer @end
@implementation SPTEsperantoPlayer
- (void)skipToNextTrack { recordCommand(self, @"legacy", self); }
- (id)setOptions:(SPTPlayerOptionOverrides *)changes loggingParams:(id)logging {
    if (!harnessCombinedRepeatCalls) harnessCombinedRepeatCalls = [NSMutableArray array];
    [harnessCombinedRepeatCalls addObject:@{
        @"repeatingContext": changes.repeatingContext ?: NSNull.null,
        @"repeatingTrack": changes.repeatingTrack ?: NSNull.null,
        @"logging": logging ?: NSNull.null,
    }];
    return @"combined-repeat-task";
}
- (id)setRepeatingContext:(BOOL)on {
    if (!harnessLegacyRepeatCalls) harnessLegacyRepeatCalls = [NSMutableArray array];
    [harnessLegacyRepeatCalls addObject:[NSString stringWithFormat:@"context:%d", on]];
    return @"legacy-context-task";
}
- (id)setRepeatingTrack:(BOOL)on {
    if (!harnessLegacyRepeatCalls) harnessLegacyRepeatCalls = [NSMutableArray array];
    [harnessLegacyRepeatCalls addObject:[NSString stringWithFormat:@"track:%d", on]];
    return @"legacy-track-task";
}
@end
static SPTEsperantoPlayer *sg_player;
static NSUInteger discoveryReads;
id SGPlayerInstance(void) { discoveryReads++; return sg_player; }
@interface ModernPlayer : SPTEsperantoPlayer @end
@implementation ModernPlayer
- (id)skipToNextTrackWithOptions:(id)options { recordCommand(self, @"options", self); return nil; }
@end
@interface SPTNowPlayingPlaybackControllerImplementation : NSObject
@property BOOL canSkipNext;
@property (weak) CommandPlayer *player;
@end
@implementation SPTNowPlayingPlaybackControllerImplementation
- (instancetype)initWithPlayer:(id)p testManager:(id)m inStreamClient:(id)c {
    if ((self = [super init])) _player = p;
    return self;
}
- (void)skipToNextWhileDragging:(BOOL)dragging { recordCommand(self, @"controller", self.player); }
@end
NSTimeInterval harnessSkipUptime;
static NSArray<SGKaraokeLine *> *sg_lines;
static void (^sg_afterTickSnapshot)(void);
static NSUInteger sg_lyricReads;

id SGKaraokePlayer(void) {
    if (NSThread.isMainThread) {
        sg_lyricReads++;
        void (^gate)(void) = sg_afterTickSnapshot;
        sg_afterTickSnapshot = nil;
        if (gate) gate();
    }
    return sg_player;
}
NSString *SGKaraokePlayingTrack(void) {
    NSString *uri = sg_player.state.track.URI;
    return [uri hasPrefix:@"spotify:episode:"] ? nil : uri;
}
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return sg_lines; }
void (^harnessLyricsRequested)(NSString *);
void SGSpclientHeaders(void (^use)(NSDictionary *headers)) { use(@{}); }
BOOL harnessLookupFailed;
BOOL SGLyricsLoadFailed(NSString *track) { return harnessLookupFailed; }
void SGKaraokeRequestLyrics(NSString *trackID) {
    if (harnessLyricsRequested) harnessLyricsRequested(trackID);
}
NSNotificationName const SGKaraokeLinesKeptNotification = @"harness.karaokeLinesKept";
NSNotificationName const SGKaraokeLookupReadyNotification = @"harness.karaokeLookupReady";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"harness.offsets";
NSInteger harnessTrackOffset;
NSInteger SGKaraokeDelayMs(void) { return harnessTrackOffset + [NSUserDefaults.standardUserDefaults integerForKey:SGKeyLyricsDelay]; }
// Only the translation check selects the translated artist row.
static BOOL sg_showTranslation;
NSInteger SGInt(NSString *key, NSInteger fallback) {
    if ([key isEqual:SGKeyLiveActivityView] || [key isEqual:SGKeyLiveActivityColors]
        || [key isEqual:SGKeyLockScreenLyricsStyle] || [key isEqual:SGKeyLockScreenLyricsSize]) {
        id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
        return value ? [value integerValue] : fallback;
    }
    return [key isEqual:SGKeyLockScreenLyricsLine] && sg_showTranslation ? SGLockScreenLyricsLineTranslation : fallback;
}
NSString *harnessLanguage = @"en";
NSDictionary *harnessTranslations;
BOOL harnessHoldTranslation;
static NSMutableArray<void (^)(void)> *heldTranslations;
NSString *SGLyricsGeminiLanguage(void) { return harnessLanguage; }
void SGLyricsSyncSavedTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines) {}
void SGLyricsLoadTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines,
                             BOOL (^current)(void), void (^done)(void)) {
    NSDictionary *values = harnessTranslations[language];
    void (^deliver)(void) = ^{
        if (!current()) return;
        for (SGKaraokeLine *line in lines) {
            NSString *value = values[SGKaraokeLineText(line)];
            if (line.translationMade || (!line.translation.length && value.length)) {
                line.translation = value;
                line.translationMade = value.length > 0;
            }
        }
        done();
    };
    if (harnessHoldTranslation) {
        if (!heldTranslations) heldTranslations = [NSMutableArray array];
        [heldTranslations addObject:deliver];
    } else dispatch_async(dispatch_get_main_queue(), deliver);
}
void harnessDeliverTranslations(void) {
    NSArray *pending = [heldTranslations copy];
    [heldTranslations removeAllObjects];
    for (void (^deliver)(void) in pending.reverseObjectEnumerator) deliver();
}
NSUInteger harnessAutomaticTranslations;
void SGRAutoTranslateWithoutView(NSString *track, NSArray<SGKaraokeLine *> *lines, BOOL (^mayContinue)(void), void (^loaded)(void)) {
    harnessAutomaticTranslations++;
    SGLyricsLoadTranslation(track, SGLyricsGeminiLanguage(), lines, mayContinue, loaded);
}
// The redesign's choice of pronunciation; off unless a check sets it.
static SGRLyricsReading sg_reading;
static BOOL sg_readingLeads;
SGRLyricsReading SGRLyricsReadingShown(BOOL *leads) {
    if (leads) *leads = sg_readingLeads;
    return sg_reading;
}
void harnessReading(SGRLyricsReading reading, BOOL leads) {
    sg_reading = reading;
    sg_readingLeads = leads;
}
NSString *harnessSongLanguage;
NSString *SGLyricsTrackLanguage(NSString *trackID) { return harnessSongLanguage; }
NSString *SGLyricsDetectedLanguage(NSArray<SGKaraokeLine *> *lines) { return nil; }
NSNotificationName const SGLyricsLanguageDidChangeNotification = @"harness.lyricsLanguageChanged";
NSNotificationName const SGLyricsTranslationSavedNotification = @"spotifyglass.lyricsTranslationSaved";
NSNotificationName const SGLyricsTranslationsDidChangeNotification = @"spotifyglass.lyricsTranslationsDidChange";

SGKaraokeLine *lineOf(NSString *text, NSInteger start, NSInteger end) {
    SGKaraokeWord *word = [SGKaraokeWord new];
    word.text = text;
    word.start = start;
    word.end = end;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = @[word];
    line.start = start;
    line.end = end;
    line.timing = SGKaraokeTimingWords;
    return line;
}

#pragma mark - checks

static int failures;

void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
    if (!ok) failures++;
}

void runFor(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static SPTPlayerState *makeState(NSString *uri, NSString *title) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    track->_uri = uri;
    track->_title = title;
    SPTPlayerState *state = [SPTPlayerState new];
    state->_track = track;
    return state;
}
SPTPlayerState *harnessState(NSString *uri, NSString *title) {
    SPTPlayerState *state = makeState(uri, title);
    sg_player.state = state;
    return state;
}
void harnessLines(NSArray *lines) { sg_lines = lines; }
void harnessMetadata(NSDictionary *metadata) { sg_player.state.track->_metadata = metadata; }
NSDictionary *harnessSystem(void) { return sg_system; }
NSUInteger harnessSets(void) { return sg_sets; }

static NSDictionary *spotifyInfo(NSString *title, double elapsed, double rate) {
    return @{MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: @"Artist",
             MPNowPlayingInfoPropertyElapsedPlaybackTime: @(elapsed), MPNowPlayingInfoPropertyPlaybackRate: @(rate)};
}

static double systemElapsed(void) {
    return [sg_system[MPNowPlayingInfoPropertyElapsedPlaybackTime] doubleValue];
}

static SPTPlayerState *occurrence(NSString *uri, NSString *playback, NSString *uid) {
    SPTPlayerState *state = makeState(uri, @"Same title");
    state->_playback = playback;
    state.track->_uid = uid;
    return state;
}

static void publishLive(CommandPlayer *player, SPTPlayerState *state) {
    player.state = state;
    harnessReportState(player, state);
}

static void expectCommands(NSArray *expected, NSString *label) {
    drainMain();
    check([commands isEqual:expected], label);
    [commands removeAllObjects];
}

@interface InlineReport : NSObject <SGPlayerStateObserver>
@property (copy) dispatch_block_t next;
@end
@implementation InlineReport
- (void)playerStateDidReport:(SPTPlayerState *)state {
    dispatch_block_t next = self.next;
    self.next = nil;
    if (next) next();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
@end

static void songBlockOccurrence(void) {
    NSString *a = @"spotify:track:A", *b = @"spotify:track:B";
    ModernPlayer *p = [ModernPlayer new];
    commands = [NSMutableArray new];
    SGSetSongBlocked(b, nil, nil, YES);
    publishLive(p, occurrence(a, nil, nil));
    expectCommands(@[], @"allowed A");
    p.state = occurrence(b, nil, nil);
    NSUInteger reads = p.reads, discovery = discoveryReads;
    dispatch_semaphore_t posted = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
        center.nowPlayingInfo = spotifyInfo(@"Same title", 0, 0);
        center.nowPlayingInfo = @{MPNowPlayingInfoPropertyExternalContentIdentifier: a};
        center.nowPlayingInfo = nil;
        dispatch_semaphore_signal(posted);
    });
    check(dispatch_semaphore_wait(posted, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * (int64_t)NSEC_PER_SEC)) == 0,
          @"off-main MediaPlayer setters completed");
    expectCommands(@[], @"lock-screen reports cannot authorize B");
    check(p.reads == reads && discoveryReads == discovery, @"lock-screen setters never discover or read the command player");
    harnessReportState(p, p.state);
    expectCommands(@[@[p, @"options", b, @"", @""]], @"B's own accepted report commands B");

    harnessSkipUptime = 20;
    SGSetSongBlocked(a, nil, nil, YES);
    publishLive(p, occurrence(a, nil, nil));
    p.state = occurrence(b, @"1", nil);
    expectCommands(@[], @"queued A cannot command a live B");
    harnessReportState(p, p.state);
    expectCommands(@[@[p, @"options", b, @"1", @""]], @"replacement B is independently evaluated");
    publishLive(p, occurrence(b, @"2", nil));
    p.state = occurrence(b, @"3", nil);
    expectCommands(@[], @"same URI cannot authorize a different live playback ID");
    harnessReportState(p, p.state);
    expectCommands(@[@[p, @"options", b, @"3", @""]], @"new ID is evaluated on its own report");
    SPTPlayerState *candidate = occurrence(a, nil, @"pending");
    harnessReportState(p, candidate);
    expectCommands(@[], @"unconfirmed candidate stays unsent");
    publishLive(p, candidate);
    expectCommands(@[@[p, @"options", a, @"", @"pending"]], @"a confirming report can command the same candidate");

    harnessSkipUptime = 40;
    publishLive(p, occurrence(a, nil, @"x"));
    expectCommands(@[@[p, @"options", a, @"", @"x"]], @"first A(x)");
    publishLive(p, occurrence(b, nil, nil));
    publishLive(p, occurrence(a, nil, @"x"));
    publishLive(p, occurrence(a, nil, @"x"));
    expectCommands(@[@[p, @"options", a, @"", @"x"]], @"A(x), B, A(x) supersedes B and commands the later A once");

    for (NSNumber *useUID in @[@NO, @YES]) {
        harnessSkipUptime += 10;
        publishLive(p, [SPTPlayerState new]);
        for (NSString *identifier in @[@"1", @"2"]) {
            NSString *play = useUID.boolValue ? nil : identifier, *uid = useUID.boolValue ? identifier : nil;
            publishLive(p, occurrence(a, play, uid));
            expectCommands(@[@[p, @"options", a, play ?: @"", uid ?: @""]], @"new occurrence with known ID");
            harnessPlaying = !harnessPlaying;
            harnessPosition(9999);
            publishLive(p, occurrence(a, nil, nil));
            publishLive(p, occurrence(a, play, uid));
            publishLive(p, occurrence(a, nil, nil));
            expectCommands(@[], @"positions, pause/resume and ID gaps do not rearm a sent occurrence");
        }
    }

    harnessSkipUptime = 70;
    SGSetSongBlocked(a, nil, nil, NO);
    publishLive(p, [SPTPlayerState new]);
    publishLive(p, occurrence(a, @"edit", nil));
    expectCommands(@[], @"initially allowed song");
    SGSetSongBlocked(a, nil, nil, YES);
    expectCommands(@[@[p, @"options", a, @"edit", @""]], @"block after report works without artist blocking or a new report");
    publishLive(p, occurrence(a, @"cancel", nil));
    SGSetSongBlocked(a, nil, nil, NO);
    expectCommands(@[], @"removing a song block before the send cancels it");
    publishLive(p, [SPTPlayerState new]);
    SGSetSongBlocked(a, nil, nil, YES);
    publishLive(p, occurrence(a, nil, nil));
    publishLive(p, occurrence(a, nil, nil));
    expectCommands(@[@[p, @"options", a, @"", @""]], @"block before report and duplicate report send once");
    SGSetSongBlocked(a, nil, nil, NO);
    SGSetSongBlocked(b, nil, nil, NO);
    publishLive(p, occurrence(b, nil, nil));
    publishLive(p, occurrence(a, nil, nil));
    SGSetSongBlocked(a, nil, nil, YES);
    expectCommands(@[@[p, @"options", a, @"", @""]], @"transitions while both lists are empty still distinguish the next A");
    SGSetSongBlocked(b, nil, nil, YES);

    artistBlockOn = YES;
    NSDictionary *primary = @{SGArtistURI: @"spotify:artist:first", SGArtistName: @"First"};
    NSDictionary *guest = @{SGArtistURI: @"spotify:artist:guest", SGArtistName: @"Guest"};
    NSDictionary *other = @{SGArtistURI: @"spotify:artist:other", SGArtistName: @"Other"};
    SGBlockArtist(primary);
    NSString *duet = @"spotify:track:duet";
    SPTNowPlayingPlaybackControllerImplementation *controller =
        [[SPTNowPlayingPlaybackControllerImplementation alloc] initWithPlayer:p testManager:nil inStreamClient:nil];
    for (NSNumber *setting in @[@NO, @YES]) {
        featured = setting.boolValue;
        NSString *identifier = featured ? @"featured" : @"primary";
        controller.canSkipNext = NO;
        SPTPlayerState *s = occurrence(duet, identifier, nil);
        s.track->_metadata = @{@"artist_uri": primary[SGArtistURI], @"artist_uri:1": guest[SGArtistURI]};
        publishLive(p, s);
        expectCommands(@[], @"matching controller refusal never falls through");
        controller.canSkipNext = YES;
        harnessReportState(p, s);
        SGBlockArtist(other);
        expectCommands(@[], @"duplicate report and unrelated artist edit do not retry a refusal");
        SGBlockArtist(guest);
        expectCommands(featured ? @[@[controller, @"controller", duet, identifier, @""]] : @[],
                       @"editing a second blocked credit retries only when featured credits qualify");
        SGUnblockArtist(guest[SGArtistURI]);
        SGBlockArtist(guest);
        SGUnblockArtist(guest[SGArtistURI]);
        SGUnblockArtist(other[SGArtistURI]);
        expectCommands(@[], @"removal or re-block does not resend");
    }

    harnessSkipUptime = 100;
    controller.canSkipNext = NO;
    publishLive(p, occurrence(a, @"refused", nil));
    expectCommands(@[], @"refusal consumes no slot");
    controller.canSkipNext = YES;
    publishLive(p, occurrence(a, @"1", nil));
    expectCommands(@[@[controller, @"controller", a, @"1", @""]], @"budget: first controller skip");
    publishLive(p, occurrence(a, @"2", nil));
    expectCommands(@[@[controller, @"controller", a, @"2", @""]], @"budget: second controller skip");
    CommandPlayer *noRoute = [CommandPlayer new];
    publishLive(noRoute, occurrence(a, nil, nil));
    expectCommands(@[], @"missing command route consumes no slot");
    SPTEsperantoPlayer *legacy = [SPTEsperantoPlayer new];
    publishLive(legacy, occurrence(b, nil, nil));
    expectCommands(@[@[legacy, @"legacy", b, @"", @""]], @"budget: legacy route when options absent");
    ModernPlayer *replacement = [ModernPlayer new];
    for (NSString *identifier in @[@"3", @"4"]) {
        publishLive(replacement, occurrence(a, identifier, nil));
        expectCommands(@[@[replacement, @"options", a, identifier, @""]], @"budget: prefer options over legacy");
    }
    harnessSkipUptime = 109;
    publishLive(p, occurrence(a, @"sixth", nil));
    expectCommands(@[], @"sixth skip across routes suppressed at nine seconds");
    harnessSkipUptime = 110;
    publishLive(p, occurrence(b, @"boundary", nil));
    expectCommands(@[@[controller, @"controller", b, @"boundary", @""]], @"slots expire at ten seconds");
    SPTPlayerState *final = occurrence(b, @"boundary", nil);
    __block BOOL reentryDrained = NO;
    duringCommand = ^{
        harnessReportState(replacement, final);
        dispatch_async(dispatch_get_main_queue(), ^{ reentryDrained = YES; });
    };
    publishLive(replacement, final);
    HARNESS_AWAIT(reentryDrained);
    expectCommands(@[@[replacement, @"options", b, @"boundary", @""]], @"source switch with old controller alive and synchronous reentry sends once to new source");
    duringCommand = nil;

    harnessSkipUptime = 130;
    SPTPlayerState *p1 = occurrence(a, @"P1", nil);
    replacement.state = occurrence(a, @"P2", nil);
    harnessReportState(replacement, p1);
    expectCommands(@[], @"contradictory live P2 cannot confirm accepted P1");
    replacement.state = occurrence(a, nil, nil);
    SGSetSongBlocked(a, nil, nil, NO);
    SGSetSongBlocked(a, nil, nil, YES);
    expectCommands(@[], @"a missing live playback ID on a list edit cannot retract the P2 contradiction");
    harnessReportState(replacement, p1);
    expectCommands(@[@[replacement, @"options", a, @"", @""]], @"a fresh publication confirming P1 can reauthorize the occurrence");

    __attribute__((objc_precise_lifetime)) InlineReport *first = [InlineReport new];
    first.next = ^{ publishLive(replacement, occurrence(b, @"inline-B", nil)); };
    harnessFirstReportObserver = first;
    publishLive(p, occurrence(a, @"outer-A", nil));
    expectCommands(@[@[replacement, @"options", b, @"inline-B", @""]], @"resumed outer A fan-out cannot displace inline publication B");
    harnessFirstReportObserver = nil;

    harnessSkipUptime = 150;
    ModernPlayer *backgroundPlayer = [ModernPlayer new];
    publishLive(backgroundPlayer, occurrence(a, @"off-main", nil));
    __block SPTNowPlayingPlaybackControllerImplementation *captured;
    dispatch_semaphore_t bound = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        captured = [[SPTNowPlayingPlaybackControllerImplementation alloc] initWithPlayer:backgroundPlayer testManager:nil inStreamClient:nil];
        dispatch_semaphore_signal(bound);
    });
    check(dispatch_semaphore_wait(bound, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * (int64_t)NSEC_PER_SEC)) == 0 && captured,
          @"off-main controller initializer returns while main holds queued skip");
    expectCommands(@[], @"queued skip sees the already returned refusing controller");
    captured.canSkipNext = YES;
    publishLive(backgroundPlayer, occurrence(duet, @"late", nil));
    expectCommands(@[], @"missing credits leave the duet playing");
    SPTPlayerState *credited = occurrence(duet, @"late", nil);
    credited.track->_metadata = @{@"artist_uri": primary[SGArtistURI]};
    publishLive(backgroundPlayer, credited);
    expectCommands(@[@[captured, @"controller", duet, @"late", @""]], @"blocked artist arriving on an unsent occurrence gets one skip");
    harnessReportState(backgroundPlayer, credited);
    expectCommands(@[], @"unchanged credits on a position report cannot resend");
}

// Lock screen lyrics: once the line is let go, the artist comes back with the clock moved on, and the
// extras' clock, which records what passes, is not pulled back by it either.
extern BOOL harnessManualRow;
extern CFAbsoluteTime harnessExtrasNow;
extern int64_t harnessRowDelay;
BOOL HarnessFireRow(void);
BOOL HarnessRowArmed(void);
static void progressBar(void) {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    // Rate 4, so the 4 s break after the line's end comes in about a second of wall time.
    const double rate = 4;
    harnessManualRow = YES;
    CFAbsoluteTime setAt = harnessExtrasNow = 1000;
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, rate);
    drainMain();
    __block NSUInteger infoNotices = 0;
    id noticeToken = [NSNotificationCenter.defaultCenter addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { infoNotices++; }];
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hello"], @"the line sung shows in place of the artist");
    check(harnessRowDelay > 0 && harnessRowDelay < 1.6 * NSEC_PER_SEC, @"row armed for the line break");
    harnessExtrasNow += 1.6;
    check(HarnessFireRow(), @"armed row timer delivers the break");
    drainMain();
    double expected = rate * (harnessExtrasNow - setAt);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Artist"], @"the artist comes back in the break");
    check(infoNotices == 0, @"artist-row tick advances at MediaPlayer with zero native-change notices");
    // The line is let go 4 s past its end at 0.1 s, so the info that lets it go is from 4.1 s on.
    check(systemElapsed() > 4.1 && systemElapsed() <= expected,
          [NSString stringWithFormat:@"the break's info is at %.2f s, not Spotify's 0", systemElapsed()]);
    harnessExtrasNow += 0.25;
    SGNowPlayingSetExtras(@"haptics", @{MPNowPlayingInfoPropertyInternationalStandardRecordingCode: @"ISRC"}, @"Song");
    drainMain();
    check(infoNotices == 0, @"extras resend still emits zero native-change notices");
    expected = rate * (harnessExtrasNow - setAt);
    check(fabs(systemElapsed() - expected) < 1.5,
          [NSString stringWithFormat:@"an extra's resend is at %.2f s (expected about %.2f)", systemElapsed(), expected]);
    [NSNotificationCenter.defaultCenter removeObserver:noticeToken];
    SGNowPlayingSetExtras(@"haptics", nil, nil);
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    harnessManualRow = NO;
    harnessExtrasNow = 0;
}

// Lock screen translation: a translation longer than the row is cut by its own
// length, not the line's, and its pieces follow the line's clock.
static void translation(void) {
    sg_showTranslation = YES;
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    NSArray<SGKaraokeLine *> *was = sg_lines;
    SGKaraokeLine *line = lineOf(@"Hola", 0, 4000);
    line.translation = @"This translation runs well past what the lock screen's artist row holds";
    sg_lines = @[line];
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    NSString *first = sg_system[MPMediaItemPropertyArtist];
    check(first.length > 0 && first.length <= 30 && [line.translation hasPrefix:first],
          [NSString stringWithFormat:@"the translation's first piece shows: \"%@\"", first]);
    center.nowPlayingInfo = spotifyInfo(@"Song", 3.9, 0);
    NSString *last = sg_system[MPMediaItemPropertyArtist];
    check(last.length > 0 && last.length <= 30 && [line.translation hasSuffix:last],
          [NSString stringWithFormat:@"its last piece shows by the line's end: \"%@\"", last]);
    sg_lines = was;
    sg_showTranslation = NO;
}

// Exercise the production setter's actual dispatch deadline at exact Now Playing
// positions; no wall-clock wait or simulated audio is needed.
int64_t harnessRowDelay;
static void rowDeadlines(void) {
    NSArray *was = sg_lines;
    SGKaraokeLine *line = lineOf(@"two", 0, 20000);
    line.words = @[line.words.firstObject, lineOf(@"words", 2000, 20000).words.firstObject];
    sg_lines = @[line, lineOf(@"later", 30000, 31000)];
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 1);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"two words"] && harnessRowDelay == 24002 * NSEC_PER_MSEC,
          @"one displayed piece sleeps past interior words until the long break");
    center.nowPlayingInfo = spotifyInfo(@"Song", 25, 1);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Artist"] && harnessRowDelay == (int64_t)(1.001 * NSEC_PER_SEC),
          @"seek into a rest arms its exit, four seconds before the next lead");
    line.words = @[lineOf(@"one sufficiently long phrase", 0, 2000).words.firstObject,
                   lineOf(@"and another phrase", 2000, 20000).words.firstObject];
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 1);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"one sufficiently long phrase"] &&
          harnessRowDelay == (int64_t)(2.001 * NSEC_PER_SEC), @"a second displayed piece keeps its own word-start deadline");
    center.nowPlayingInfo = spotifyInfo(@"Song", 2, 0);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"and another phrase"], @"paused seek selects the new piece");
    sg_lines = nil;
    harnessRowDelay = -1;
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 1);
    check(harnessRowDelay == -1, @"an outstanding lyric lookup needs no periodic clock");
    sg_lines = @[line];
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:nil];
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"one sufficiently long phrase"], @"arriving lyrics replace the artist immediately");
    sg_lines = was;
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
}

// Lock screen pronunciation: the artist row has room for one line, the larger of the lyrics' two, so the source's
// pronunciation shows only where the order leads with it; a choice made while paused shows at once, and the
// translation chosen for the row keeps its place.
static void pronunciation(void) {
    NSArray<SGKaraokeLine *> *was = sg_lines;
    SGKaraokeLine *line = lineOf(@"안녕", 0, 10000);
    line.pronunciation = lineOf(@"annyeong", 0, 10000);
    sg_lines = @[line];
    sg_reading = SGRLyricsReadingSource;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"안녕"], @"the words lead the artist row by the default order");
    sg_readingLeads = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
    HARNESS_AWAIT([sg_system[MPMediaItemPropertyArtist] isEqual:@"annyeong"]);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"annyeong"], @"paused, the pronunciation takes the row once the order leads with it");
    sg_showTranslation = YES;
    line.translation = @"Hello";
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hello"], @"the row's translation keeps its place over the pronunciation");
    sg_showTranslation = NO;
    line.pronunciation = nil;
    sg_reading = SGRLyricsReadingRomanised;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"안녕"], @"uncached reading leaves the original visible until its worker completes");
    HARNESS_AWAIT([sg_system[MPMediaItemPropertyArtist] isEqual:@"annyeong"]);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"annyeong"], @"completed offline reading refreshes the paused artist row");
    sg_reading = SGRLyricsReadingNone;
    sg_readingLeads = NO;
    sg_lines = was;
}

static void pausedTrackDuringTick(void) {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    NSArray *saved = sg_lines;
    sg_lines = @[lineOf(@"A before", 0, 1000)];
    center.nowPlayingInfo = spotifyInfo(@"Song", 0, 1);
    drainMain();
    __block NSUInteger interleavedNotices = 0;
    id noticeToken = [NSNotificationCenter.defaultCenter addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { interleavedNotices++; }];
    MPMediaItemArtwork *nativeArt = [[MPMediaItemArtwork alloc] initWithBoundsSize:CGSizeMake(32, 32)
        requestHandler:^UIImage *(CGSize size) { return nil; }];
    sg_lines = @[lineOf(@"A after", 0, 1000)];
    __block BOOL gated = NO;
    sg_afterTickSnapshot = ^{
        gated = YES;
        dispatch_semaphore_t published = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableDictionary *pausedB = [spotifyInfo(@"Paused B", 7, 0) mutableCopy];
            pausedB[MPMediaItemPropertyArtwork] = nativeArt;
            center.nowPlayingInfo = pausedB;
            dispatch_semaphore_signal(published);
        });
        check(dispatch_semaphore_wait(published, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * (int64_t)NSEC_PER_SEC)) == 0,
              @"paused B publishes off-main while A's tick is held after its snapshot");
    };
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:nil];
    check(gated, @"the production lyric tick reaches the snapshot gate");
    HARNESS_AWAIT([sg_system[MPMediaItemPropertyTitle] isEqual:@"Paused B"]);
    drainMain();
    check([sg_system[MPMediaItemPropertyTitle] isEqual:@"Paused B"] && systemElapsed() == 7
          && [sg_system[MPNowPlayingInfoPropertyPlaybackRate] doubleValue] == 0
          && sg_system[MPMediaItemPropertyArtwork] == nativeArt
          && interleavedNotices == 1,
          @"interleaved genuine setter emits one coalesced notice without rewinding elapsed time or losing native art");
    [NSNotificationCenter.defaultCenter removeObserver:noticeToken];
    NSUInteger reads = sg_lyricReads;
    drainMain();
    check(!HarnessRowArmed() && sg_lyricReads == reads, @"paused B leaves no timer polling the lyric player");
    sg_lines = saved;
}

static void deletedTranslation(void) {
    sg_showTranslation = YES;
    harnessTranslations = @{@"en": @{@"Hola": @"Hello saved"}};
    sg_lines = @[lineOf(@"Hola", 0, 10000)];
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = spotifyInfo(@"Song", 0, 0);
    HARNESS_AWAIT([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hello saved"]);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hello saved"], @"paused artist row restores saved translation without a view");
    harnessTranslations = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsTranslationsDidChangeNotification object:nil];
    HARNESS_AWAIT([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hola"]);
    check([sg_system[MPMediaItemPropertyArtist] isEqual:@"Hola"], @"paused artist row removes deleted translation without a view");
    sg_showTranslation = NO;
}

// Two tracks with one title: what the first had must not stay on the second's info once it is cleared.
static void sameTitle(void) {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    NSString *key = MPNowPlayingInfoPropertyInternationalStandardRecordingCode;
    center.nowPlayingInfo = spotifyInfo(@"Intro", 50, 0);
    SGNowPlayingSetExtras(@"lyrics", @{key: @"first"}, @"Intro");
    check([sg_system[key] isEqual:@"first"], @"the extra rides on its title's info");
    center.nowPlayingInfo = spotifyInfo(@"Intro", 0, 0);   // the next track, also called Intro
    check([sg_system[key] isEqual:@"first"], @"it rides on the next track of that title until cleared");
    SGNowPlayingSetExtras(@"lyrics", nil, nil);
    check(sg_system && !sg_system[key], @"cleared, it is taken off the info at once");
    check(fabs(systemElapsed()) < 0.01, @"the paused clock is kept");

    // Spotify building its next info from the one it reads back, so the extra comes along under a new title.
    SGNowPlayingSetExtras(@"lyrics", @{key: @"second"}, @"Intro");
    NSMutableDictionary *copied = [center.nowPlayingInfo mutableCopy];
    copied[MPMediaItemPropertyTitle] = @"Outro";
    center.nowPlayingInfo = copied;
    check([sg_system[key] isEqual:@"second"], @"copied, it rides on another title's info");
    SGNowPlayingSetExtras(@"lyrics", nil, nil);
    check(!sg_system[key], @"cleared, it comes off an info it was copied onto");

    // Nothing to take off: nothing is sent.
    SGNowPlayingSetExtras(@"lyrics", @{key: @"third"}, @"Intro");
    NSUInteger sets = sg_sets;
    SGNowPlayingSetExtras(@"lyrics", nil, nil);
    check(sg_sets == sets, @"cleared for another title, the info is not sent again");

    // Another owner's extra for the same title stays.
    center.nowPlayingInfo = spotifyInfo(@"Intro", 0, 0);
    SGNowPlayingSetExtras(@"haptics", @{@"other": @"kept"}, @"Intro");
    SGNowPlayingSetExtras(@"lyrics", @{key: @"fourth"}, @"Intro");
    SGNowPlayingSetExtras(@"lyrics", nil, nil);
    check(!sg_system[key] && [sg_system[@"other"] isEqual:@"kept"], @"another owner's extra stays on");
    SGNowPlayingSetExtras(@"haptics", nil, nil);
}

static void explicitBadgeChecks(void) {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    SPTPlayerState *savedState = sg_player.state;
    NSMutableDictionary *explicit1 = [spotifyInfo(@"Explicit 1", 10, 0) mutableCopy];
    explicit1[MPMediaItemPropertyIsExplicit] = @YES;
    sg_player.state = harnessState(@"spotify:track:explicit-1", @"Explicit 1");
    sg_player.state.track->_metadata = @{@"is_explicit": @"true"};
    harnessReportState(sg_player, sg_player.state);

    // Non-Hidden leaves Spotify's explicit flag untouched; no-op call does nothing (R8).
    SGNowPlayingSetHideExplicit(NO);
    center.nowPlayingInfo = explicit1;
    NSUInteger sets = sg_sets;
    SGNowPlayingSetHideExplicit(NO);
    check(sg_sets == sets && [sg_system[MPMediaItemPropertyIsExplicit] boolValue],
          @"non-Hidden explicit setting keeps MPMediaItemPropertyIsExplicit and no-op toggle does nothing");

    // Live toggle to Hidden removes the explicit flag immediately while keeping active extras.
    SGNowPlayingSetExtras(@"haptics", @{@"extra": @"kept"}, @"Explicit 1");
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(YES);
    check(sg_sets == sets + 1 && !sg_system[MPMediaItemPropertyIsExplicit]
          && [sg_system[@"extra"] isEqual:@"kept"],
          @"toggling Hidden on immediately strips MPMediaItemPropertyIsExplicit and preserves extras");
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(YES);
    check(sg_sets == sets, @"R8: no-op Hidden=YES toggle performs zero resends");

    // Copied same-track setter while Hidden stays without MPMediaItemPropertyIsExplicit;
    // toggling Hidden off derives @YES from matching SGPlayerState metadata.
    NSMutableDictionary *copiedExplicit1 = [center.nowPlayingInfo mutableCopy];
    copiedExplicit1[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @15;
    center.nowPlayingInfo = copiedExplicit1;
    check(!sg_system[MPMediaItemPropertyIsExplicit] && [sg_system[@"extra"] isEqual:@"kept"],
          @"copied same-track setter while Hidden is on stays without MPMediaItemPropertyIsExplicit");
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(NO);
    check(sg_sets == sets + 1 && [sg_system[MPMediaItemPropertyIsExplicit] boolValue],
          @"toggling Hidden off after a copied same-track setter restores MPMediaItemPropertyIsExplicit from player state");
    SGNowPlayingSetHideExplicit(YES);

    // Track-change clear with Hidden on does not resend outgoing track; new explicit track omits E on publish.
    sets = sg_sets;
    SGNowPlayingClearExtrasForTrack(@"haptics", @"Explicit 2");
    check(sg_sets == sets && [sg_system[@"extra"] isEqual:@"kept"],
          @"track-change clear with Hidden on does not resend outgoing track");
    sg_player.state = harnessState(@"spotify:track:explicit-2", @"Explicit 2");
    sg_player.state.track->_metadata = @{@"is_19_plus": @"true"};
    harnessReportState(sg_player, sg_player.state);
    NSMutableDictionary *explicit2 = [spotifyInfo(@"Explicit 2", 0, 0) mutableCopy];
    explicit2[MPMediaItemPropertyIsExplicit] = @YES;
    center.nowPlayingInfo = explicit2;
    check([sg_system[MPMediaItemPropertyTitle] isEqual:@"Explicit 2"]
          && !sg_system[MPMediaItemPropertyIsExplicit] && !sg_system[@"extra"],
          @"Hidden omits MPMediaItemPropertyIsExplicit on newly published explicit tracks");

    // Live toggle back to non-Hidden restores @YES for is_19_plus == "true" on the matching current track.
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(NO);
    check(sg_sets == sets + 1 && [sg_system[MPMediaItemPropertyIsExplicit] boolValue],
          @"toggling Hidden off immediately restores MPMediaItemPropertyIsExplicit for is_19_plus");

    // Clean track never gets MPMediaItemPropertyIsExplicit across toggles, and mismatched player state does not inject E.
    sg_player.state = harnessState(@"spotify:track:clean", @"Clean");
    sg_player.state.track->_metadata = @{};
    harnessReportState(sg_player, sg_player.state);
    center.nowPlayingInfo = spotifyInfo(@"Clean", 0, 0);
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(YES);
    SGNowPlayingSetHideExplicit(NO);
    check(sg_sets == sets && !sg_system[MPMediaItemPropertyIsExplicit],
          @"clean track neither resends nor inherits explicit flag across toggles");

    sg_player.state = harnessState(@"spotify:track:explicit-mismatch", @"Other Explicit");
    sg_player.state.track->_metadata = @{@"is_explicit": @"true"};
    harnessReportState(sg_player, sg_player.state);
    sets = sg_sets;
    SGNowPlayingSetHideExplicit(YES);
    SGNowPlayingSetHideExplicit(NO);
    check(sg_sets == sets && !sg_system[MPMediaItemPropertyIsExplicit],
          @"explicit player state with a different title never adds E to live clean track");

    sg_player.state = savedState;
    harnessReportState(sg_player, savedState);
}

int main(void) {
    @autoreleasepool {
        SPTPlayerTrack *track = [SPTPlayerTrack new];
        track->_title = @"Song";
        track->_uri = @"track";
        SPTPlayerState *state = [SPTPlayerState new];
        state->_track = track;
        sg_player = [SPTEsperantoPlayer new];
        sg_player.state = state;
        sg_lines = @[lineOf(@"Hello", 0, 100), lineOf(@"Later", 60000, 61000)];
        BOOL lyrics = getenv("LSL") != NULL;
        printf("lock screen lyrics %s\n", lyrics ? "on" : "off");
        if (getenv("ARTIST_SKIP")) { songBlockOccurrence(); return failures != 0; }
        if (lyrics) progressBar();
        if (lyrics) translation();
        if (lyrics) rowDeadlines();
        if (lyrics) pronunciation();
        if (lyrics) pausedTrackDuringTick();
        if (lyrics) deletedTranslation();
        sameTitle();
        artworkChecks();
        explicitBadgeChecks();
        activityChecks();
        publicationChecks();
        platformChecks();
        printf(failures ? "%d failed\n" : "all passed\n", failures);
        return failures ? 1 : 0;
    }
}
