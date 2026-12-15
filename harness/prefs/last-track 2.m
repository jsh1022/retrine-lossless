// Verifies SGLastTrack persistence, legacy compatibility, and isolation from NSUserDefaults
// observer fan-out / SGPrefs cache invalidation across real process restarts.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <unistd.h>
#import "Core/SGPrefs.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGLastTrack.h"
#import "../harness-fail.h"

@interface HarnessTrack : NSObject
@property (nonatomic, strong) id URI;
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@implementation HarnessTrack
@end

@interface HarnessPlayerState : NSObject
@property (nonatomic, strong) HarnessTrack *track;
@end
@implementation HarnessPlayerState
@end

static id<SGPlayerStateObserver> gRecorder;
static SPTPlayerState *gCurrentState;
static NSUInteger gObservedMetadataCount;
static NSString *gObservedAlbum;
static NSDictionary *gObservedMetadata;

NSString *SGURIString(id uri) {
    if ([uri isKindOfClass:NSString.class]) return uri;
    if ([uri isKindOfClass:NSURL.class]) return [uri absoluteString];
    return nil;
}

SPTPlayerState *SGPlayerState(void) { return gCurrentState; }

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { gRecorder = observer; }

NSString *SGLocalFileCoverInURL(NSString *url) { return nil; }

NSURL *SGMotionCanvasIn(NSDictionary *metadata) {
    NSString *raw = [metadata[@"canvas.url"] isKindOfClass:NSString.class] ? metadata[@"canvas.url"] : nil;
    return raw.length ? [NSURL URLWithString:raw] : nil;
}

void SGAlbumCoverObserveMetadata(NSString *albumURI, NSDictionary *metadata) {
    gObservedMetadataCount++;
    gObservedAlbum = [albumURI copy];
    gObservedMetadata = [metadata copy];
}

NSURL *SGAlbumCoverStillURL(NSString *albumURI) { return nil; }

static NSString *const kUnrelatedKey = @"spotifyglass.test.lastTrack.unrelated";
static NSString *const kControlKey = @"spotifyglass.test.lastTrack.control";
static NSUInteger gUnrelatedDefaultsReads;
static id (*gOrigObjectForKey)(id, SEL, NSString *);

static id countingObjectForKey(id self, SEL _cmd, NSString *key) {
    if ([key isEqualToString:kUnrelatedKey]) gUnrelatedDefaultsReads++;
    return gOrigObjectForKey(self, _cmd, key);
}

static SPTPlayerState *makeState(NSString *uri, NSString *title, NSString *artist, NSDictionary *metadata) {
    HarnessTrack *track = [HarnessTrack new];
    track.URI = uri;
    track.trackTitle = title;
    track.artistName = artist;
    track.metadata = metadata;
    HarnessPlayerState *state = [HarnessPlayerState new];
    state.track = track;
    return (SPTPlayerState *)state;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        NSString *phase = @(argv[1]);
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
        HARNESS_CHECK(bundleID.length > 0);

        if ([phase isEqualToString:@"seed-legacy"]) {
            [defaults removePersistentDomainForName:bundleID];
            [defaults setObject:@{
                @"uri": @"spotify:track:legacy1",
                @"title": @"Legacy Song",
                @"artist": @"Legacy Artist",
                @"album": @"Legacy Album",
                @"albumURI": @"spotify:album:legacy1",
            } forKey:SGKeyLastTrack];
            [defaults synchronize];
            return 0;
        }

        if ([phase isEqualToString:@"write-and-die"]) {
            HARNESS_CHECK(gRecorder != nil);
            // Existing stored value written by standard NSUserDefaults remains readable on cold launch.
            SGShownTrack *legacy = SGShownTrackNow();
            HARNESS_CHECK(legacy != nil && !legacy.current);
            HARNESS_CHECK([legacy.uri isEqualToString:@"spotify:track:legacy1"]);
            HARNESS_CHECK([legacy.title isEqualToString:@"Legacy Song"]);
            HARNESS_CHECK([legacy.artist isEqualToString:@"Legacy Artist"]);
            HARNESS_CHECK([legacy.album isEqualToString:@"Legacy Album"]);
            HARNESS_CHECK([legacy.albumURI isEqualToString:@"spotify:album:legacy1"]);

            Method objForKey = class_getInstanceMethod(NSUserDefaults.class, @selector(objectForKey:));
            gOrigObjectForKey = (void *)method_setImplementation(objForKey, (IMP)countingObjectForKey);

            __block NSUInteger observerCount = 0;
            id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
                                                                          object:nil
                                                                           queue:nil
                                                                      usingBlock:^(NSNotification *note) {
                observerCount++;
            }];

            // Warm unrelated SGPrefs key and prove a standard defaults write does fan out and invalidate SGPrefs.
            [defaults removeObjectForKey:kUnrelatedKey];
            [defaults removeObjectForKey:kControlKey];
            SGPrefsChanged();
            gUnrelatedDefaultsReads = 0;
            observerCount = 0;
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 1);
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 1);

            [defaults setBool:NO forKey:kControlKey];
            HARNESS_CHECK(observerCount >= 1);
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 2);

            // Reset counts with kUnrelatedKey warm in SGPrefs' memo.
            observerCount = 0;
            gUnrelatedDefaultsReads = 0;
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 0);

            // Write new track + late metadata through the real SGLastTrackRecorder.
            SPTPlayerState *track1 = makeState(@"spotify:track:new1", @"Track One", @"Artist One", @{
                @"album_title": @"Album One",
            });
            gCurrentState = track1;
            [gRecorder playerStateDidReport:track1];
            [gRecorder playerStateDidChange:track1];

            SPTPlayerState *track1Late = makeState(@"spotify:track:new1", @"Track One", @"Artist One", @{
                @"album_title": @"Album One",
                @"album_uri": @"spotify:album:late1",
                @"canvas.url": @"https://canvas.example/late1.mp4",
            });
            gCurrentState = track1Late;
            [gRecorder playerStateDidReport:track1Late];
            HARNESS_CHECK(gObservedMetadataCount >= 2);
            HARNESS_CHECK([gObservedAlbum isEqualToString:@"spotify:album:late1"]);
            HARNESS_CHECK([gObservedMetadata[@"album_uri"] isEqualToString:@"spotify:album:late1"]);

            SPTPlayerState *track2 = makeState(@"spotify:track:new2", @"Track Two", @"Artist Two", @{
                @"album_title": @"Album Two",
                @"album_uri": @"spotify:album:two",
                @"image_url": @"https://i.scdn.co/image/abc123",
                @"canvas.url": @"https://canvas.example/two.mp4",
            });
            gCurrentState = track2;
            [gRecorder playerStateDidReport:track2];
            [gRecorder playerStateDidChange:track2];

            // Spin the run loop briefly to ensure no delayed NSUserDefaultsDidChangeNotification arrives.
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

            // Unrelated observer and SGPrefs memo must remain completely untouched.
            HARNESS_CHECK(observerCount == 0);
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 0);

            // Same-process read after playback stops reflects track 2.
            gCurrentState = nil;
            SGShownTrack *sameProc = SGShownTrackNow();
            HARNESS_CHECK(sameProc != nil && !sameProc.current);
            HARNESS_CHECK([sameProc.uri isEqualToString:@"spotify:track:new2"]);
            HARNESS_CHECK([sameProc.title isEqualToString:@"Track Two"]);
            HARNESS_CHECK([sameProc.albumURI isEqualToString:@"spotify:album:two"]);

            // Write a distinct final track and terminate immediately with no run loop spin.
            SPTPlayerState *track3 = makeState(@"spotify:track:final3", @"Final Track Three", @"Final Artist", @{
                @"album_title": @"Final Album",
                @"album_uri": @"spotify:album:final3",
                @"image_url": @"https://i.scdn.co/image/def456",
                @"canvas.url": @"https://canvas.example/final3.mp4",
            });
            gCurrentState = track3;
            [gRecorder playerStateDidChange:track3];
            HARNESS_CHECK(observerCount == 0);
            HARNESS_CHECK(SGEnabled(kUnrelatedKey));
            HARNESS_CHECK(gUnrelatedDefaultsReads == 0);

            [NSNotificationCenter.defaultCenter removeObserver:observer];
            method_setImplementation(objForKey, (IMP)gOrigObjectForKey);

            // Simulate sudden process death immediately after the final write.
            _exit(0);
        }

        if ([phase isEqualToString:@"verify-cold-launch"]) {
            gCurrentState = nil;
            SGShownTrack *cold = SGShownTrackNow();
            HARNESS_CHECK(cold != nil && !cold.current);
            HARNESS_CHECK([cold.uri isEqualToString:@"spotify:track:final3"]);
            HARNESS_CHECK([cold.title isEqualToString:@"Final Track Three"]);
            HARNESS_CHECK([cold.artist isEqualToString:@"Final Artist"]);
            HARNESS_CHECK([cold.album isEqualToString:@"Final Album"]);
            HARNESS_CHECK([cold.albumURI isEqualToString:@"spotify:album:final3"]);
            HARNESS_CHECK([cold.artworkURL.absoluteString isEqualToString:@"https://i.scdn.co/image/def456"]);
            HARNESS_CHECK([cold.canvasURL.absoluteString isEqualToString:@"https://canvas.example/final3.mp4"]);
            return 0;
        }

        if ([phase isEqualToString:@"cleanup"]) {
            [defaults removePersistentDomainForName:bundleID];
            [defaults synchronize];
            return 0;
        }

        HARNESS_FAIL(@"unknown phase %@", phase);
    }
    return 0;
}
