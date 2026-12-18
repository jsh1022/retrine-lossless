#import "SGPortLockQuality.h"
// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/ShaderPort/SGPortCards.h"
#import <CommonCrypto/CommonDigest.h>
#import <MediaPlayer/MediaPlayer.h>

static NSString *const owner = @"clover";
static SGPortShader *selected;
static NSString *trackURI, *published, *pendingCard;
static NSData *desiredCard;
static NSArray *titleLines;
static UIImage *fallbackCover;
static SGShaderPortFeed *movieFeed;
static BOOL waitingForMovie, resigned;
static NSUInteger generation;
static NSUInteger artworkChecks;
static dispatch_source_t cue;
static NSProgress *cardWork;

static void update(void) API_AVAILABLE(ios(26.0));

static void stopCue(void) {
    if (cue) dispatch_source_cancel(cue);
    cue = nil;
}

static void wakeAfter(NSTimeInterval seconds) API_AVAILABLE(ios(26.0)) {
    if (!cue) {
        cue = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(cue, ^{ update(); });
        dispatch_activate(cue);
    }
    dispatch_source_set_timer(cue, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, NSEC_PER_MSEC * 25);
}

static void clearOffer(void) {
    SGNowPlayingSetExtras(owner, nil, nil);
#if SG_DRIVER
    if (published) SGLog(@"shader port: cleared 3:4 artwork offer");
#endif
    published = nil;
    SGShaderPortSetLockOverride(NO);
}

static UIImage *previewImage(UIImage *image, CGSize size) {
    if (size.width < 1 || size.height < 1 || size.width > 2048 || size.height > 2048 ||
        CGSizeEqualToSize(image.size, size)) return image;
    CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
    CGSize filled = CGSizeMake(image.size.width * scale, image.size.height * scale);
    CGRect rect = CGRectMake((size.width - filled.width) * .5, (size.height - filled.height) * .5, filled.width, filled.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [image drawInRect:rect]; }];
}

static void offer(NSURL *file, UIImage *image, NSString *identifier, NSUInteger round) API_AVAILABLE(ios(26.0)) {
    if (!file || !image || round != generation || selected != SGShaderPortLockPick() ||
        [published isEqualToString:identifier] || ![trackURI isEqual:SGURIString(SGPlayerState().track.URI)]) return;
    NSString *title = SGPlayerState().track.trackTitle;
    if (!title.length) return;
    SGShaderPortSetLockOverride(YES);
    MPMediaItemAnimatedArtwork *art = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:identifier
        previewImageRequestHandler:^(CGSize size, void (^done)(UIImage *)) {
            done(previewImage(image, size));
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^done)(NSURL *)) {
            done(file);
        }];
    SGNowPlayingSetExtras(owner, @{MPNowPlayingInfoProperty3x4AnimatedArtwork: art}, title);
    published = identifier;
#if SG_DRIVER
    SGLog(@"shader port: offered 3:4 artwork for %@", selected.identifier);
#endif
    selected.clipStatus = selected.lockStyle ? SGL(@"clover.lock.card", @"Card ready") : SGL(@"clover.lock.clip", @"Clip ready");
}

static void cancelWork(void) {
    generation++;
    stopCue();
    SGShaderPortCancelLockClip();
    [cardWork cancel];
    cardWork = nil;
    pendingCard = nil;
    desiredCard = nil;
    SGPortCardsReset();
    if (waitingForMovie) movieFeed = nil;
    waitingForMovie = NO;
}

static void resetTrack(SGPortShader *pick, NSString *uri) {
    cancelWork();
    if (pick && SGShaderPortLockOverride()) {
        SGNowPlayingClearExtrasForTrack(owner, SGPlayerState().track.trackTitle);
        published = nil;
    } else clearOffer();
    selected.clipStatus = nil;
    selected = pick;
    trackURI = uri;
    artworkChecks = 0;
    titleLines = nil;
    fallbackCover = nil;
    movieFeed = nil;
}

static void updateMovie(SPTPlayerTrack *track) API_AVAILABLE(ios(26.0)) {
    SGShaderPortFeed *snapshot = [SGShaderPortCurrentFeed() movieSnapshotForURI:trackURI
        labels:[SGShaderPortFeed labelsForTrack:track] replacing:movieFeed];
    if (!snapshot) return;
    movieFeed = snapshot;
    waitingForMovie = YES;
    NSUInteger round = ++generation;
    SGShaderPortLockClip(selected, snapshot, ^(NSURL *file) {
        if (round != generation) return;
        if (!file) {
            waitingForMovie = NO;
            clearOffer();
            return;
        }
        selected.clipStatus = SGL(@"clover.lock.preview", @"Preparing preview…");
        SGMotionPoster(file, ^(UIImage *image) {
            if (round != generation) return;
            waitingForMovie = NO;
            if (!image) {
                selected.clipStatus = SGL(@"clover.lock.preview_failed", @"Preview failed");
                clearOffer();
                return;
            }
            offer(file, image, [@"shaders-" stringByAppendingString:file.lastPathComponent], round);
        });
    });
}

static UIImage *coverFor(SPTPlayerTrack *track) {
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    UIImage *cover = [trackURI isEqual:feed.trackURI] ? feed.artwork : nil;
    if (cover) return cover;
    if (fallbackCover) return fallbackCover;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *art = info[MPMediaItemPropertyArtwork];
    if ([track.trackTitle isEqual:info[MPMediaItemPropertyTitle]] &&
        [track.artistName isEqual:info[MPMediaItemPropertyArtist]] && [art isKindOfClass:MPMediaItemArtwork.class])
        fallbackCover = [art imageWithSize:CGSizeMake(SGPortLockVideoHeight, SGPortLockVideoHeight)];
    return fallbackCover;
}

static void updateCard(SPTPlayerState *state, BOOL foreground) API_AVAILABLE(ios(26.0)) {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (foreground && track && !lines && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
    BOOL titleOnly = SGKaraokePublishedTiming(lines) == SGKaraokeTimingNone;
    if (titleOnly) {
        if (!titleLines) {
            SGKaraokeWord *word = [SGKaraokeWord new];
            SGKaraokeLine *line = [SGKaraokeLine new];
            word.text = state.track.trackTitle ?: @"";
            line.words = @[word];
            titleLines = @[line];
        }
        lines = titleLines;
    }
    NSInteger position = SGKaraokePositionMs() - SGKaraokeDelayMs();
    NSInteger next = -1;
    NSInteger index = titleOnly ? 0 : SGKaraokePublishedLead(lines, position, &next);
    BOOL far = index + 1 >= (NSInteger)lines.count || lines[index + 1].start - position > SGKaraokeBreakMs;
    BOOL resting = !titleOnly && (index < 0 || (far && position > SGKaraokeSungEnd(lines[index]) + SGKaraokeBreakMs));
    if (!titleOnly && state.isPlaying && !state.isPaused) {
        if (next > 0) wakeAfter(MAX(.05, (next + 5) / (1000. * (state.playbackSpeed > 0 ? state.playbackSpeed : 1))));
        else stopCue();
    } else stopCue();
    NSData *jpeg = foreground ? SGPortCardFor(selected, lines, coverFor(state.track), index, resting, ^(BOOL available) {
        if (available) update();
        else {
            [cardWork cancel];
            cardWork = nil;
            pendingCard = nil;
            clearOffer();
        }
    }) : SGPortCardCached(selected, lines, index, resting);
    desiredCard = jpeg;
    if (!jpeg) {
        // An unprepared cue must not keep displaying the previous lyric while locked.
        if (!foreground && published) clearOffer();
        return;
    }
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(jpeg.bytes, (CC_LONG)jpeg.length, digest);
    NSMutableString *identifier = [NSMutableString stringWithString:[NSString stringWithFormat:@"shaders-card-still-%dx%d-", SGPortLockVideoWidth, SGPortLockVideoHeight]];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [identifier appendFormat:@"%02x", digest[i]];
    if ([published isEqual:identifier] || pendingCard) return;
    pendingCard = identifier;
    NSUInteger round = generation;
    NSProgress *work = cardWork = [NSProgress discreteProgressWithTotalUnitCount:1];
    NSURL *file = SGMotionMadeFile(identifier);
    UIImage *image = [UIImage imageWithData:jpeg];
    SGMotionMakeFile(file, ^BOOL {
        return !work.cancelled && SGLyricsClipWriteStillBackdrop(file, image.CGImage,
            CGSizeMake(SGPortLockVideoWidth, SGPortLockVideoHeight), SGPortLockVideoFPS, SGPortLockMovieBitRate,
                                                           ^BOOL { return !work.cancelled; });
    }, ^(BOOL ready) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (round != generation || cardWork != work) return;
            cardWork = nil;
            pendingCard = nil;
            if (![desiredCard isEqual:jpeg]) { update(); return; }
            if (ready && image) offer(file, image, identifier, round);
            else {
                selected.clipStatus = SGL(@"clover.lock.encoding", @"Card encoding failed");
                clearOffer();
            }
        });
    });
}

static void update(void) {
    SGPortShader *pick = SGShaderPortLockPick();
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    if (!pick || NSProcessInfo.processInfo.lowPowerModeEnabled || !uri.length || !state.track.trackTitle.length) {
        if (selected) resetTrack(nil, nil);
        return;
    }
    if (pick != selected || ![uri isEqual:trackURI]) resetTrack(pick, uri);
    BOOL foreground = !resigned && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    // A cached CSS card can advance with playback while locked. Metal and
    // WebKit generation are still foreground only.
    if (!foreground && !pick.lockStyle) {
        if (!published) clearOffer();
        return;
    }
    if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) {
        if (waitingForMovie || cardWork || published || SGShaderPortLockOverride()) {
            cancelWork();
            movieFeed = nil;
            clearOffer();
        }
        pick.clipStatus = SGL(@"clover.lock.support", @"Waiting for 3:4 artwork support");
        if (foreground && artworkChecks++ < 6) wakeAfter(1);
        else stopCue();
        return;
    }
    if (pick.lockStyle) updateCard(state, foreground);
    else {
        stopCue();
        updateMovie(state.track);
    }
}

API_AVAILABLE(ios(26.0))
@interface SGShaderLockObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGShaderLockObserver {
    NSString *_track;
    NSTimeInterval _position, _reported;
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!selected.lockStyle) return;
    NSString *uri = SGURIString(state.track.URI);
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval position = state.position;
    BOOL seek = [uri isEqual:_track] && fabs(position - _position) > (now - _reported) * MAX(1, state.playbackSpeed) + .5;
    _track = uri;
    _position = position;
    _reported = now;
    if (seek) update();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (selected || SGShaderPortOn()) {
        update();
    }
}
@end


__attribute__((constructor)) static void installLockScreen(void) {
    if (@available(iOS 26.0, *)) {
        static SGShaderLockObserver *observer;
        observer = [SGShaderLockObserver new];
        SGAddPlayerStateObserver(observer);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
            [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                resigned = YES;
                SGPortCardsSetSuspended(YES);
                if (!selected) return;
                // Keep the CSS cue timer and snapshots of the current track.
                // SGPortCards still creates snapshots only in the foreground.
                if (selected.lockStyle) return;
                cancelWork();
                if (!published) {
                    clearOffer();
                    selected.clipStatus = SGL(@"clover.lock.foreground", @"Waiting for foreground");
                }
            }];
        }
        for (NSString *name in @[SGShaderPortDidChangeNotification, SGShaderPortPaletteReadyNotification,
                                 SGKaraokeLinesKeptNotification, SGPlayerSpeedDidChangeNotification, UIApplicationDidBecomeActiveNotification,
                                 NSProcessInfoPowerStateDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if ([name isEqual:UIApplicationDidBecomeActiveNotification]) {
                    resigned = NO;
                    SGPortCardsSetSuspended(NO);
                }
                if (NSThread.isMainThread && !SGShaderPortOn()) {
                    if (selected) resetTrack(nil, nil);
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([name isEqual:UIApplicationDidBecomeActiveNotification] ||
                        ([name isEqual:SGShaderPortDidChangeNotification] &&
                         [note.object isEqual:@(SGShaderPortSpotLockScreen)])) {
                        artworkChecks = 0;
                        if (!waitingForMovie && !published) movieFeed = nil;
                    }
                    update();
                });
            }];
        }
        [center addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (!SGShaderPortOn()) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (SGShaderPortLockPick()) update();
            });
        }];
        if (SGShaderPortOn()) dispatch_async(dispatch_get_main_queue(), ^{ update(); });
    }
}
