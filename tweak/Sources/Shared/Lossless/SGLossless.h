// Lossless: a local FLAC, ALAC or WAV/AIFF PCM file of the same recording replaces Spotify's sound.
//
//     SGLosslessEngine.m   finds where Spotify plays in the file by matching its sound, and swaps the file in
//     SGLosslessStore.m    which file belongs to which Spotify track
//     Lossless.x           anchors again at each track start, seek or resume (the switch below)
//     SGSourceEvents.x     drops the anchor at a seek, skip, pause or route change
#import <Foundation/Foundation.h>
#import "Shared/Player/SpeedPitch.h"

#define SGKeyLossless @"spotifyglass.lossless"   // off unless set

NS_ASSUME_NONNULL_BEGIN
// Install original-audio capture before addon download finishes; no I/O or wait.
void SGLosslessBeginCapture(void);
// Asynchronous bounded prefix predecode of one complete, immutable upcoming file.
void SGLosslessPrepareNext(NSString *_Nullable path, double rate);
// Off main/render: bounded source-rate stereo predecode, before changing the wired output.
BOOL SGLosslessPrepareOutputBuffer(NSString *path, double rate, double hintSeconds, uint64_t expectedEpoch);
// Off main/render. Reuses recent uninterrupted original audio, collecting only the missing part of 3 s.
// Decodes the hint's +/-2 s neighborhood first; failure widens to +/-8 s, then the existing broad search. Complete files may
// search globally; growing FLAC expands only to +/-32 s. Retains the decoded window until another path or Stop(YES). Nil with *error when Spotify's sound does not match the file or the source changed.
NSDictionary *_Nullable SGLosslessAnchor(NSString *path, double hintSeconds, NSString *_Nullable *_Nonnull error);
typedef NS_ENUM(NSInteger, SGLosslessPreparationPhase) {
    SGLosslessPhaseCapture, SGLosslessPhaseDecode, SGLosslessPhaseMatch, SGLosslessPhaseReconnect,
};
// Progress runs on the serial anchor worker, never on render. The original API remains available.
NSDictionary *_Nullable SGLosslessAnchorWithProgress(NSString *path, double hintSeconds,
    void (^_Nullable progress)(SGLosslessPreparationPhase phase), NSString *_Nullable *_Nonnull error);
// Same-recording reconnect: reports are only a search hint; fresh audio must validate the mapping.
NSDictionary *_Nullable SGLosslessAnchorForTrack(NSString *path, NSString *trackIdentity,
    double hintSeconds, uint64_t hintHostTime, void (^_Nullable progress)(SGLosslessPreparationPhase phase),
    NSString *_Nullable *_Nonnull error);
// Any thread. A hard recording/file/route change immediately revokes cached proof.
void SGLosslessForgetAlignment(void);
<<<<<<< HEAD
=======
// Arms observation before reading source state. On Unknown, retains onFirstSounding for a single
// Unknown -> Sounding wake of that lifetime; the callback returns YES if it takes over the observer.
SGPlayerSourceState SGLosslessObserveSource(uint64_t *_Nullable lifetime, BOOL (^_Nullable onFirstSounding)(uint64_t lifetime));
void SGLosslessStopObservingSource(void);
// Installs the selector before returning the token and its source epoch.
uint64_t SGLosslessReserve(uint64_t *epoch);
BOOL SGLosslessCurrent(uint64_t token, uint64_t epoch);
// A zero token with release drops the retained search only if no attempt owns it.
void SGLosslessCancel(uint64_t token, BOOL release);
NSDictionary *_Nullable SGLosslessAnchorReserved(uint64_t token, uint64_t epoch, NSString *path, double hintSeconds,
                                                 NSString *_Nullable *_Nonnull error);
// Off-render discontinuity. Wakes only an attempt from an earlier source epoch.
void SGLosslessSourceChanged(void);
FOUNDATION_EXPORT NSNotificationName const SGLosslessWriterFailed; // main, object: retired token
FOUNDATION_EXPORT NSNotificationName const SGLosslessSourceDidChange;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
// Off the main thread: the offset in frames between Spotify's sound and the file where the anchor puts it.
NSDictionary *_Nullable SGLosslessCheck(NSString *_Nullable *_Nonnull error);
// Spotify's own sound again; `release` also frees the decoded file.
void SGLosslessStop(BOOL release);
// Whether the file plays now: anchored, and nothing has changed the source since.
BOOL SGLosslessPlaying(void);
// Immutable decoder measurements (not provider hints); safe on main, no audio capture or I/O.
NSDictionary *SGLosslessSourceInfo(void);
// Whether this output actually received external frames within the last half second.
BOOL SGLosslessRendering(void);
NS_ASSUME_NONNULL_END
