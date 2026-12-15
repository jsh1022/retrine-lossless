// The lock screen's artwork moves: the track's Canvas, else Apple Music's animated album cover, and with
// Every song chosen, failing both, the selected fallback background (SGFluidClip.h). iOS 26 takes a
// local video through MPMediaItemAnimatedArtwork under one of two now playing keys, 1:1 or 3:4, of those
// the system lists. It rides on Spotify's now playing info as an extra (Shared/Player/NowPlayingExtras.h).
//
// The system turns down a clip of another shape than its key's, and a preview still of another shape with
// it, so a clip that does not fit (a Canvas is mostly 9:16) is cut to the key's shape about its middle, and
// the still is filled to the size the system asks for. The cut, like the cover's clip, is made only when the
// lock screen asks for the video, and kept: the cut by the clip and shape, the cover's clip by the picture
// the track names, so an album's songs share one.
//
// The choice is read on every track, and a change applies at once: Off takes the clip away, Moving artwork
// and Every song look the playing track up. Lyrics is LyricsArtwork.x's, which reads it the same way, so the
// lock screen widget's star (LockScreenStar.x) can swap the two without a restart. Moving artwork with
// lyrics looks the track up too and hands its clip to LyricsArtwork.x, which draws the lines over it.
#import <MediaPlayer/MediaPlayer.h>
#import <os/lock.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "AnimatedArtwork.h"
#import "SGLockArtworkStart.h"
#import "SGFluidClip.h"
#import "SGMotionClip.h"
#import "SGAlbumCovers.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/LyricsBackground/LyricsBackground.h"

// How far a clip's width over height may be from its key's and still be taken as it is.
static const CGFloat kSameShape = 0.02;
// Speculative next-track motion prefetch runs only while the lock screen has recently asked.
static const NSTimeInterval kMotionDemandWindow = 15;

// Shared lazy backdrop state for a single Every Song offer.
@interface SGLockCoverOffer : NSObject {
@public
    os_unfair_lock lock;
    UIImage *backdrop;
    BOOL attempted;
}
@end
@implementation SGLockCoverOffer
@end

static NSString *sg_title;
static NSString *sg_trackURI;
static NSArray *sg_coverSource;
static NSUInteger sg_coverRequest;
static MPMediaItemArtwork *sg_nativeArtwork;
static BOOL sg_authoritativeCover;
static NSUInteger sg_coverRevision;
static NSString *sg_coverPublishedID;
static NSString *sg_picture;   // the picture the track names, for the cover's clip
static NSUInteger sg_walk;   // presentation generation: track, choice and plain/lyrics ownership
static _Atomic(SGLockArtwork) sg_choice; // applied on main, sampled by defaults posters
static _Atomic(CFAbsoluteTime) sg_demandAt;
static dispatch_queue_t sg_queue;   // cuts clips and makes the cover's, one at a time
static SGMotionFollower *sg_follower;
// A source is fetched once. Only its presentation waits for MediaPlayer's capabilities/cover.
static NSURL *sg_pendingFile;
static NSString *sg_pendingPicture;
static UIImage *sg_poster;
static BOOL sg_loadingPoster;
static NSString *sg_fallbackPicture;
static UIImage *sg_fallbackCover;
static BOOL sg_loadingCover, sg_settingsPending;
static NSProgress *sg_presentation;
static NSProgress *sg_offered;
static NSDictionary *sg_publishedExtras;
static SGLyricsBackgroundStyle sg_background;

static void clearLivePresentation(void) {
    [sg_offered cancel];
    sg_offered = nil;
    sg_publishedExtras = nil;
}

static void cancelPresentation(BOOL keepLive) {
    [sg_presentation cancel];
    sg_presentation = [NSProgress progressWithTotalUnitCount:1];
    sg_walk++;
    sg_pendingFile = nil;
    sg_pendingPicture = nil;
    sg_poster = nil;
    sg_loadingPoster = NO;
    sg_loadingCover = NO;
    sg_coverPublishedID = nil;
    if (!keepLive) clearLivePresentation();
}

static void publishExtras(NSDictionary *extras) {
    sg_publishedExtras = extras;
    if (extras.count && sg_title.length) SGNowPlayingSetExtras(@"motion", extras, sg_title);
}

API_AVAILABLE(ios(26.0))
static void retryPresentation(void);
API_AVAILABLE(ios(26.0))
static void showCover(NSString *picture);

// Moving artwork with lyrics walks the sources too, and hands the clip to LyricsArtwork.x.
static BOOL motionOn(SGLockArtwork choice) {
    return choice == SGLockArtworkMotion || choice == SGLockArtworkEverySong || choice == SGLockArtworkMotionLyrics;
}

void SGLockMotionNoteDemand(void) {
    if (!motionOn(atomic_load(&sg_choice))) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CFAbsoluteTime previous = atomic_exchange(&sg_demandAt, now);
    if (previous <= 0 || now - previous > kMotionDemandWindow) {
        dispatch_async(dispatch_get_main_queue(), ^{ [sg_follower refreshAhead]; });
    }
}

// The key a clip shown at `shown` goes under, and the shape it is cut to (width over height): 3:4 under
// Every song when the system lists it, otherwise 1:1 for a square clip and 3:4 for others, each where the
// system lists it, else the other. nil while it lists neither, before MediaPlayer has started: a later
// now-playing update retries the pending presentation.
API_AVAILABLE(ios(26.0))
static NSString *keyFor(CGSize shown, CGFloat *ratio) {
    NSArray<NSString *> *keys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys;
    BOOL square = shown.height > 0 && fabs(shown.width / shown.height - 1) <= kSameShape;
    BOOL tall = [keys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork];
    BOOL wantSquare = square && sg_choice != SGLockArtworkEverySong;
    if ([keys containsObject:MPNowPlayingInfoProperty1x1AnimatedArtwork] && (wantSquare || !tall)) {
        *ratio = 1;
        return MPNowPlayingInfoProperty1x1AnimatedArtwork;
    }
    *ratio = 0.75;
    return tall ? MPNowPlayingInfoProperty3x4AnimatedArtwork : nil;
}

// `image` filled into `size` about its middle, at scale 1 and opaque, as the preview the system asked for.
static UIImage *filled(UIImage *image, CGSize size) {
    size = CGSizeMake(round(size.width), round(size.height));
    if (!image || size.width < 1 || size.height < 1 || image.size.width <= 0 || image.size.height <= 0) return image;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
    CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake((size.width - drawn.width) / 2, (size.height - drawn.height) / 2, drawn.width, drawn.height)];
    }];
}

API_AVAILABLE(ios(26.0))
static void show(NSURL *file) {
    cancelPresentation(YES);
    sg_pendingFile = file;
    retryPresentation();
}

API_AVAILABLE(ios(26.0))
static void fallbackVideoToCover(NSProgress *offered, NSUInteger walk) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (offered.cancelled || walk != sg_walk) return;
        if (sg_choice == SGLockArtworkEverySong && SGLockScreenArtwork() == SGLockArtworkEverySong && sg_picture.length) {
            [offered cancel];
            clearLivePresentation();
            showCover(sg_picture);
        }
    });
}

API_AVAILABLE(ios(26.0))
static void offerVideo(void) {
    NSURL *file = sg_pendingFile;
    NSUInteger walk = sg_walk;
    if (!sg_poster) {
        if (sg_loadingPoster) return;
        sg_loadingPoster = YES;
        SGMotionPoster(file, ^(UIImage *poster) {
            if (walk != sg_walk) return;
            sg_loadingPoster = NO;
            // A bad file is not retried on every info update.
            if (!poster || poster.size.width <= 0 || poster.size.height <= 0) {
                sg_pendingFile = nil;
                if (sg_choice == SGLockArtworkEverySong && SGLockScreenArtwork() == SGLockArtworkEverySong && sg_picture.length) {
                    showCover(sg_picture);
                } else {
                    clearLivePresentation();
                    if (sg_title.length) SGNowPlayingSetExtras(@"motion", nil, sg_title);
                }
                return;
            }
            sg_poster = poster;
            retryPresentation();
        });
        return;
    }
    UIImage *poster = sg_poster;
    CGFloat ratio;
    NSString *key = keyFor(poster.size, &ratio);
    if (!key) return;
    BOOL fits = fabs(poster.size.width / poster.size.height - ratio) <= kSameShape;
    NSURL *crop = fits ? nil : SGAlbumCoverCropURL(file, ratio);
    NSURL *shaped = fits ? file : crop ?: SGMotionMadeFile([NSString stringWithFormat:@"cut\n%@\n%g", file.lastPathComponent, ratio]);
    [sg_offered cancel];
    NSProgress *offered = [NSProgress progressWithTotalUnitCount:1];
    sg_offered = offered;
    MPMediaItemAnimatedArtwork *artwork = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:shaped.lastPathComponent
        previewImageRequestHandler:^(CGSize wanted, void (^completion)(UIImage *)) {
            if (offered.cancelled) { completion(nil); return; }
            SGLockMotionNoteDemand();
            UIImage *resized = filled(poster, wanted);
            completion(offered.cancelled ? nil : resized);
        }
        videoAssetFileURLRequestHandler:^(CGSize wanted, void (^completion)(NSURL *)) {
            if (offered.cancelled) { completion(nil); return; }
            SGLockMotionNoteDemand();
            if (fits) {
                completion(file);
                return;
            }
            if (crop) {
                SGAlbumCoverMakeCrop(file, crop, ratio, ^(NSURL *made) {
                    NSURL *result = offered.cancelled ? nil : made;
                    completion(result);
                    if (!result && !offered.cancelled) fallbackVideoToCover(offered, walk);
                });
                return;
            }
            SGMotionMakeFile(shaped, ^BOOL { return !offered.cancelled && SGMotionClipShape(file, ratio, shaped); },
                            ^(BOOL ok) {
                                BOOL ready = ok && !offered.cancelled;
                                completion(ready ? shaped : nil);
                                if (!ready && !offered.cancelled) fallbackVideoToCover(offered, walk);
                            });
        }];
    publishExtras(@{key: artwork});
    sg_pendingFile = nil;
    sg_poster = nil;
    SGLog(@"lock motion: %@, %.0fx%.0f, as %@%@", file.lastPathComponent, poster.size.width, poster.size.height,
          ratio == 1 ? @"1:1" : @"3:4", fits ? @"" : @", cut to fit");
}

// Under Moving artwork with lyrics: the clip found for the track, and whether LyricsArtwork.x asked for it
// plain (the track has no synced lines) and it shows so.
static NSURL *sg_lyricsFile;
static BOOL sg_plain, sg_plainShown;

void SGLockMotionShowPlain(BOOL plain) {
    if (@available(iOS 26.0, *)) {
        sg_plain = plain;
        BOOL want = plain && sg_choice == SGLockArtworkMotionLyrics && sg_lyricsFile;
        BOOL retireRetained = !plain && sg_choice == SGLockArtworkMotionLyrics && (sg_offered || sg_publishedExtras.count);
        if (want == sg_plainShown && !retireRetained) return;
        cancelPresentation(want);
        sg_plainShown = want;
        if (want) show(sg_lyricsFile);
        else {
            SPTPlayerState *state = SGPlayerState();
            NSString *uri = SGURIString(state.track.URI);
            if (!sg_trackURI.length || [uri isEqualToString:sg_trackURI]) {
                if (sg_title.length) SGNowPlayingSetExtras(@"motion", nil, sg_title);
            } else SGNowPlayingClearExtrasForTrack(@"motion", state.track.trackTitle);
        }
        SGLog(@"lock motion: %@", want ? [NSString stringWithFormat:@"%@ shown plain, the track has no synced lines", sg_lyricsFile.lastPathComponent]
                                       : @"the plain clip taken off for the lyrics");
    }
}

// The picture the track names, so the songs of an album share a clip; the track itself when it names none.
static NSString *pictureOf(SPTPlayerTrack *track, NSDictionary *metadata) {
    for (NSString *field in @[@"image_xlarge_url", @"image_large_url", @"image_url"]) {
        id value = metadata[field];
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    return SGURIString(track.URI);
}

// The cover's clip is 3:4 (SGLyricsClipSize), so it goes only where the system lists that key.
API_AVAILABLE(ios(26.0))
static void showCover(NSString *picture) {
    cancelPresentation(YES);
    sg_fallbackPicture = picture;
    sg_pendingPicture = picture;
    retryPresentation();
}

static BOOL currentCoverRequest(NSUInteger request, SGShownTrack *track) {
    SGShownTrack *now = SGShownTrackNow();
    return request == sg_coverRequest && sg_fallbackPicture && SGLockScreenArtwork() == SGLockArtworkEverySong
        && now.current && [now.uri isEqual:sg_trackURI] && [now.uri isEqual:track.uri]
        && [(SGAlbumCoverStillURL(now.albumURI) ?: now.artworkURL).absoluteString isEqual:sg_coverSource.lastObject];
}

static void setFallbackCover(UIImage *cover) {
    if (sg_fallbackCover.CGImage != cover.CGImage) sg_coverRevision++;
    sg_fallbackCover = cover;
    sg_pendingPicture = sg_fallbackPicture;
}

// Native pixels are provisional, not proof of ownership. Keep observing new objects until
// the URI loader succeeds, including when a paused fallback has already been published.
static void refreshNativeCover(void) {
    if (sg_authoritativeCover || ![SGURIString(SGPlayerState().track.URI) isEqual:sg_trackURI]) return;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *native = info[MPMediaItemPropertyArtwork];
    if (![info[MPMediaItemPropertyTitle] isEqual:sg_title] || ![native isKindOfClass:MPMediaItemArtwork.class]
        || native == sg_nativeArtwork) return;
    sg_nativeArtwork = native;
    CGSize size = SGFluidClipSize(UIScreen.mainScreen.nativeBounds.size.width);
    UIImage *cover = [native imageWithSize:CGSizeMake(size.height, size.height)];
    if (cover.CGImage) setFallbackCover(cover);
}

// Loading is independent of native rendering. Neither missing metadata nor a failure
// removes available pixels. Install source state before the possibly synchronous cache hit.
API_AVAILABLE(ios(26.0))
static void refreshCover(void) {
    SGShownTrack *track = SGShownTrackNow();
    NSURL *url = track.current && [track.uri isEqual:sg_trackURI] ? SGAlbumCoverStillURL(track.albumURI) ?: track.artworkURL : nil;
    NSArray *source = @[sg_trackURI ?: @"", url.absoluteString ?: @""];
    if ([sg_coverSource isEqual:source]) return;
    sg_coverSource = source;
    sg_authoritativeCover = NO;
    sg_nativeArtwork = nil;
    NSUInteger request = ++sg_coverRequest;
    if (!url) return;
    SGShownTrackArtworkBounded(track, ^BOOL {
        return currentCoverRequest(request, track);
    }, ^(UIImage *cover) {
        if (!currentCoverRequest(request, track)) return;
        if (cover) {
            sg_authoritativeCover = YES;
            setFallbackCover(cover);
        }
        retryPresentation();
    });
}

// Fingerprint canonical pixels, not a native wrapper or the track that supplied it.
// The worker retains only the last revision's digest, never an encoded full-size cover.
static NSString *coverSource(CGImageRef cover, NSUInteger revision) {
    if (!cover) return @"no-cover";
    static NSUInteger lastRevision;
    static NSString *digest;
    if (digest && lastRevision == revision) return digest;
    NSString *fresh = SGLyricsBackgroundCoverDigest(cover);
    if (!fresh) return nil;
    digest = fresh;
    lastRevision = revision;
    return digest;
}

API_AVAILABLE(ios(26.0))
static void offerCover(void) {
    if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) return;
    if (sg_loadingCover) return;
    CGSize size = SGFluidClipSize(UIScreen.mainScreen.nativeBounds.size.width);
    UIImage *cover = sg_fallbackCover;
    sg_loadingCover = YES;
    NSUInteger walk = sg_walk;
    NSUInteger revision = sg_coverRevision;
    NSProgress *token = sg_presentation;
    NSString *publishedID = sg_coverPublishedID;
    SGLyricsBackgroundStyle background = sg_background;
    NSString *picture = sg_pendingPicture;
    dispatch_async(sg_queue, ^{
        if (token.cancelled) return;
        NSString *source = coverSource(cover.CGImage, revision);
        NSURL *file = source ? SGMotionMadeFile([NSString stringWithFormat:@"background\n%@\n%@\n%gx%g\n%@\n%d",
                                      picture, SGLyricsBackgroundIdentity(background), size.width, size.height, source, SGFluidClipFPS]) : nil;
        BOOL unchanged = [file.lastPathComponent isEqual:publishedID];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token.cancelled || walk != sg_walk || SGLockScreenArtwork() != sg_choice) return;
            sg_loadingCover = NO;
            if (revision != sg_coverRevision) {
                retryPresentation();
                return;
            }
            if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) return;
            if (unchanged) {
                sg_pendingPicture = nil;
                return;
            }
            if (!file) return;
            // Retire lazy work only for a different content identity, not for another
            // native wrapper of the same pixels. One worker coalesces intervening changes.
            [sg_offered cancel];
            NSProgress *offered = [NSProgress progressWithTotalUnitCount:1];
            sg_offered = offered;
            sg_coverPublishedID = file.lastPathComponent;
            sg_pendingPicture = nil;
            SGLockCoverOffer *offer = [SGLockCoverOffer new];
            offer->lock = OS_UNFAIR_LOCK_INIT;
            UIImage *(^renderBackdropOnQueue)(void) = ^UIImage *{
                if (offered.cancelled) return nil;
                os_unfair_lock_lock(&offer->lock);
                BOOL have = offer->attempted;
                UIImage *image = offer->backdrop;
                os_unfair_lock_unlock(&offer->lock);
                if (!have) {
                    CGImageRef rendered = SGLyricsBackgroundCreate(cover.CGImage, size, background);
                    image = rendered ? [UIImage imageWithCGImage:rendered] : nil;
                    CGImageRelease(rendered);
                    os_unfair_lock_lock(&offer->lock);
                    offer->backdrop = image;
                    offer->attempted = YES;
                    os_unfair_lock_unlock(&offer->lock);
                }
                return offered.cancelled ? nil : image;
            };
            UIImage *(^resolveBackdrop)(void) = ^UIImage *{
                os_unfair_lock_lock(&offer->lock);
                BOOL ready = offer->attempted;
                UIImage *cached = offer->backdrop;
                os_unfair_lock_unlock(&offer->lock);
                if (ready) return offered.cancelled ? nil : cached;
                __block UIImage *image = nil;
                dispatch_sync(sg_queue, ^{ image = renderBackdropOnQueue(); });
                return image;
            };
            MPMediaItemAnimatedArtwork *artwork = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:file.lastPathComponent
                previewImageRequestHandler:^(CGSize wanted, void (^completion)(UIImage *)) {
                    if (offered.cancelled) { completion(nil); return; }
                    SGLockMotionNoteDemand();
                    os_unfair_lock_lock(&offer->lock);
                    BOOL ready = offer->attempted;
                    UIImage *cached = offer->backdrop;
                    os_unfair_lock_unlock(&offer->lock);
                    if (ready) {
                        completion(offered.cancelled ? nil : cached);
                        return;
                    }
                    dispatch_async(sg_queue, ^{
                        // Already rendered at the clip's exact 3:4 raster; never reshape it to an arbitrary request.
                        completion(renderBackdropOnQueue());
                    });
                }
                videoAssetFileURLRequestHandler:^(CGSize wanted, void (^completion)(NSURL *)) {
                    if (offered.cancelled) { completion(nil); return; }
                    SGLockMotionNoteDemand();
                    SGMotionMakeFile(file, ^BOOL {
                        if (offered.cancelled) return NO;
                        UIImage *image = resolveBackdrop();
                        return image && !offered.cancelled && SGFluidClipWrite(file, image.CGImage, size, ^BOOL {
                            return !offered.cancelled;
                        });
                    }, ^(BOOL ok) {
                        completion(ok && !offered.cancelled ? file : nil);
                    });
                }];
            publishExtras(@{MPNowPlayingInfoProperty3x4AnimatedArtwork: artwork});
        });
    });
}

API_AVAILABLE(ios(26.0))
static void retryPresentation(void) {
    // No polling and no decoding while unsupported. Repeated native updates only check capability.
    // A queued notification from before a setting change must not revive the old presentation.
    if (sg_settingsPending || SGLockScreenArtwork() != sg_choice) return;
    if (sg_fallbackPicture) {
        if (![SGURIString(SGPlayerState().track.URI) isEqual:sg_trackURI]) return;
        refreshCover();
        if ([MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork])
            refreshNativeCover();
    }
    if (sg_pendingPicture) offerCover();
    else if (sg_pendingFile) {
        CGFloat ratio;
        if (keyFor(sg_poster ? sg_poster.size : CGSizeZero, &ratio)) offerVideo();
    }
}

@interface SGLockMotionPresentation : NSObject <SGPlayerStateObserver>
@end
@implementation SGLockMotionPresentation
- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self playerStateDidReport:state];
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (@available(iOS 26.0, *)) {
        BOOL titleChanged = NO;
        NSString *uri = SGURIString(state.track.URI);
        if (sg_trackURI.length && [uri isEqualToString:sg_trackURI]) {
            NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
            NSString *freshPicture = pictureOf(state.track, metadata);
            if ([sg_picture isEqualToString:sg_trackURI] && freshPicture.length && ![freshPicture isEqualToString:sg_trackURI]) {
                sg_picture = freshPicture;
            }
            NSString *title = state.track.trackTitle;
            if (title.length && ![title isEqualToString:sg_title]) {
                sg_title = title;
                titleChanged = YES;
                if (sg_publishedExtras.count && !sg_settingsPending && SGLockScreenArtwork() == sg_choice && motionOn(sg_choice)) {
                    SGNowPlayingSetExtras(@"motion", sg_publishedExtras, sg_title);
                }
            }
        }
        // Cover metadata or a late title can arrive on a paused report without a now-playing setter.
        if (sg_fallbackPicture || titleChanged) retryPresentation();
    }
}
@end

static void startLockMotion(void) {
    if (@available(iOS 26.0, *)) {
        sg_choice = SGLockScreenArtwork();
        if (sg_choice != SGLockArtworkOff) sg_background = SGLyricsBackgroundRead(@"spotifyglass.lockscreen.background");
        sg_queue = dispatch_queue_create("spotifyglass.lockscreen.motion", DISPATCH_QUEUE_SERIAL);
        static SGLockMotionPresentation *presentationObserver;
        presentationObserver = [SGLockMotionPresentation new];
        SGAddPlayerStateObserver(presentationObserver);
        // Turning motion off or switching modes on the same track clears in place; track changes defer
        // stripping until Spotify publishes the next track; same-track unchanged-mode re-walks keep live
        // artwork attached until the replacement publishes or clears.
        sg_follower = [[SGMotionFollower alloc] initWithBegin:^BOOL(NSString *uri, SPTPlayerState *state) {
            SGLockArtwork nextChoice = SGLockScreenArtwork();
            BOOL sameTrack = [uri isEqualToString:sg_trackURI];
            BOOL keepLive = motionOn(nextChoice) && sameTrack && nextChoice == sg_choice;
            cancelPresentation(keepLive);
            if (!motionOn(nextChoice)) SGNowPlayingSetExtras(@"motion", nil, nil);
            else if (sameTrack && nextChoice != sg_choice) SGNowPlayingSetExtras(@"motion", nil, state.track.trackTitle.length ? state.track.trackTitle : sg_title);
            else if (!keepLive) SGNowPlayingClearExtrasForTrack(@"motion", state.track.trackTitle);
            sg_lyricsFile = nil;
            sg_plainShown = NO;
            sg_fallbackPicture = nil;
            sg_fallbackCover = nil;
            sg_coverSource = nil;
            sg_coverRequest++;
            sg_nativeArtwork = nil;
            sg_authoritativeCover = NO;
            sg_settingsPending = NO;
            NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
            NSString *title = state.track.trackTitle;
            sg_title = (sameTrack && !title.length) ? sg_title : title;
            sg_trackURI = uri;
            sg_picture = pictureOf(state.track, metadata);
            sg_choice = nextChoice;
            if (!motionOn(sg_choice)) atomic_store(&sg_demandAt, 0);
            return motionOn(sg_choice);
        } found:^(NSString *uri, NSURL *file) {
            // Under the lyrics instead, and never as this file's extra too: both would fill the same 3:4 key.
            if (sg_choice == SGLockArtworkMotionLyrics) {
                if (file || sg_follower.foundChosenCover) SGLyricsArtworkSetMotion(uri, file);
                // A track with no synced lines shows it plain, as Moving artwork would; LyricsArtwork.x says which.
                sg_lyricsFile = file;
                SGLockMotionShowPlain(sg_plain);
                if (!sg_plainShown) {
                    clearLivePresentation();
                    if (sg_title.length) SGNowPlayingSetExtras(@"motion", nil, sg_title);
                }
                SGLog(@"lock motion: %@ for the lyrics of %@", file ? file.lastPathComponent : @"no clip", uri);
            } else if (file) show(file);
            else if (sg_choice == SGLockArtworkEverySong) showCover(sg_picture);
            else {
                clearLivePresentation();
                if (sg_title.length) SGNowPlayingSetExtras(@"motion", nil, sg_title);
            }
        }];
        sg_follower.allowFetchAhead = ^BOOL {
            CFAbsoluteTime asked = atomic_load(&sg_demandAt);
            return asked > 0 && CFAbsoluteTimeGetCurrent() - asked <= kMotionDemandWindow;
        };
        // Observer registration does not replay a track that was already playing.
        [sg_follower restart];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            atomic_store(&sg_demandAt, 0);
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[SGAlbumCoverChangeKindKey] isEqual:SGAlbumCoverChangeKeys]) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (sg_fallbackPicture && (!note.object || [note.object isEqual:SGShownTrackNow().albumURI])) retryPresentation();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            retryPresentation();
        }];
        // Heard on the writing thread and handed to main without waiting: a main-queue observer makes every
        // background defaults write wait for main, which deadlocks launch while main waits on Spotify's CoreThread.
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            SGPrefsChanged();
            if (SGLockScreenArtwork() == SGLockArtworkOff && atomic_load(&sg_choice) == SGLockArtworkOff) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGLockArtwork choice = SGLockScreenArtwork();
                if (choice == SGLockArtworkOff && sg_choice == SGLockArtworkOff) return;
                SGLyricsBackgroundStyle background = SGLyricsBackgroundRead(@"spotifyglass.lockscreen.background");
                BOOL changed = ![SGLyricsBackgroundIdentity(background) isEqual:SGLyricsBackgroundIdentity(sg_background)];
                sg_background = background;
                if (choice == sg_choice) {
                    if (!changed || !sg_fallbackPicture) return;
                    cancelPresentation(NO);
                    if (sg_title.length) SGNowPlayingSetExtras(@"motion", nil, sg_title);
                    sg_pendingPicture = sg_fallbackPicture;
                    sg_settingsPending = YES;
                    NSUInteger walk = sg_walk;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                        if (walk != sg_walk) return;
                        sg_settingsPending = NO;
                        retryPresentation();
                    });
                    return;
                }
                SGLog(@"lock motion: the choice changed to %ld, the playing track looked up again", (long)choice);
                [sg_follower restart];
                if (sg_choice != choice) {
                    sg_choice = choice;
                    if (!motionOn(choice)) {
                        cancelPresentation(NO);
                        atomic_store(&sg_demandAt, 0);
                        SGNowPlayingSetExtras(@"motion", nil, nil);
                    }
                }
            });
        }];
    }
}

%ctor {
    if (@available(iOS 26.0, *)) {
        SGLockArtworkStartWhen(^BOOL { return motionOn(SGLockScreenArtwork()); }, ^(BOOL replay) { startLockMotion(); });
    }
}
