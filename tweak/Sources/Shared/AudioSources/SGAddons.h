#import <UIKit/UIKit.h>
#define SGKeyAddons @"spotifyglass.sources.addons"
#define SGKeyAddonCellular @"spotifyglass.sources.cellular"
#define SGKeyAddonParallelQuality @"spotifyglass.sources.parallelQuality"
#define SGKeyAddonPlaybackMode @"spotifyglass.redesign.sources.playbackMode"
#define SGKeyAddonAutoSwitch @"spotifyglass.redesign.sources.autoSwitch"
#define SGKeyAddonPrefetchCellular @"spotifyglass.redesign.sources.prefetchCellular"
#define SGKeyAddonPrefetchEnabled @"spotifyglass.redesign.sources.prefetchEnabled"
#define SGKeyAddonWaitSeconds @"spotifyglass.redesign.sources.waitSeconds"
typedef NS_ENUM(NSInteger, SGAddonPlaybackStrategy) {
    SGAddonPlaybackFast, SGAddonPlaybackContinuous, SGAddonPlaybackPrefer,
};
<<<<<<< HEAD
enum { SGAddonPrefetchMaxTracks = 3 };
=======
enum { SGAddonPrefetchMaxTracks = 1 };
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
SGAddonPlaybackStrategy SGAddonPlaybackMode(void);
BOOL SGAddonAllowsCurrentLookup(void);
// Main thread. Entries have uri/title/artist/duration and optional display metadata for Amazon.
void SGAddonUpdateUpcoming(NSArray<NSDictionary *> *tracks);
void SGAddonBeginPlaybackWait(NSString *uri);
void SGAddonFinishPlaybackWait(void);

// Main thread. URLs and profile text live only in Keychain.
NSArray<NSDictionary *> *SGAddonSources(void);
NSArray<NSDictionary *> *SGAddonEnabledSources(void);
// Canonical provider names only; never exposes URLs, tokens or credentials. No network request.
NSArray<NSString *> *SGAddonExpiredSourceNames(void);
BOOL SGAddonSetSourceEnabled(NSString *identifier, BOOL enabled);
BOOL SGAddonMoveSource(NSString *identifier, NSUInteger index);
void SGAddonRefreshSourceInfo(NSString *identifier, void (^completion)(NSString *error));
UIViewController *SGAddonSourcesPage(void);
BOOL SGAddonAddSource(NSString *input);
BOOL SGAddonAddHostedSource(NSString *provider);
BOOL SGAddonRemoveSource(NSString *identifier);
void SGAddonTestSource(NSString *identifier, void (^completion)(NSString *status));
void SGAddonCancel(void);
// Main: preserve only the new current track's active prefetch; otherwise cancel.
void SGAddonTrackChanged(NSString *uri);
// Any thread: bounded skip handoff until a state report identifies the target.
void SGAddonWillChangeTrack(void);
// Any thread. Revoke in-flight I/O before a skip/stop is reported on main.
void SGAddonInvalidateRequests(void);
void SGAddonRetryCurrentTrack(void);
// Main thread. Nil records a baseline; changed values only adjust the affected policy.
void SGAddonSettingsChanged(NSString *key);
#define SGAddonRetryNotification @"spotifyglass.addons.retry"
#define SGAddonDownloadFinishedNotification @"spotifyglass.addons.downloadFinished"
#define SGAddonDownloadFailedNotification @"spotifyglass.addons.downloadFailed"
#define SGAddonSettingsNotification @"spotifyglass.addons.settingsChanged"
void SGAddonPrepare(NSString *uri, NSString *title, NSString *artist, double duration, NSDictionary *spotifyMetadata,
                    void (^completion)(NSString *path));
NSString *SGAddonStatus(void);
NSString *SGAddonStatusSummary(void);
NSString *SGAddonStatusSummaryForTrack(NSString *track);
typedef NS_ENUM(NSInteger, SGAddonPreparationState) {
    SGAddonPreparationIdle, SGAddonPreparationSearching, SGAddonPreparationAligning,
    SGAddonPreparationAligned, SGAddonPreparationUnavailable,
    SGAddonPreparationDownloading, SGAddonPreparationDecoding,
};
SGAddonPreparationState SGAddonPreparation(void);
void SGAddonSetPlaybackUnavailable(void);
void SGAddonSetPlaybackStatus(NSString *status, BOOL aligned);
// Main-thread presentation only; does not change playback or network policy.
void SGAddonSetPreparationStage(SGAddonPreparationState stage, NSString *status);
NSDictionary *SGAddonMediaInfo(void);
NSDictionary *SGMeasureLosslessFile(NSString *path, double duration);
UIViewController *SGAudioSourcesPage(void);
UIViewController *SGWireGuardSettingsPage(void);
UIViewController *SGPlaybackDetailsPage(void);
void SGShowPlaybackDetails(void);
NSDictionary *SGAudioPipelineSnapshot(void);
