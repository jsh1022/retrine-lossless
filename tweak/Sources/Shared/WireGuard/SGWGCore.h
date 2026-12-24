#import <Foundation/Foundation.h>

// App-local WireGuard for Spotify.
//
// No system VPN, Network Extension, TUN interface or route change is used.
// wireguard-go + gVisor netstack run inside this process; an authenticated
// SOCKS5 server on 127.0.0.1 is applied to every NSURLSession configuration via
// nw_proxy_config (iOS 17+) with failover to direct connections disabled.
// User-selected exact HTTPS lyrics hosts use a separate guarded direct path.

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SGWGState) {
    SGWGStateOff = 0,          // disabled in settings for this launch
    SGWGStateUnsupported,      // iOS < 17 or proxy API missing
    SGWGStateWaitingProfile,   // enabled; profile not readable yet (Keychain locked)
    SGWGStateStarting,
    SGWGStateRunning,
    SGWGStateFailed,           // engine failed; traffic is blocked, not sent direct
    SGWGStateExternalProxy,    // HTTP / HTTPS / SOCKS5 proxy server applied
    SGWGStateBlocked,          // enabled but the configuration is unusable: traffic blocked
    SGWGStatePaused,           // enabled; tunnel paused while device is offline
};

// Connection kinds. WireGuard runs in-app; the others use an external proxy server.
FOUNDATION_EXPORT NSString *const SGWGKindWireGuard; // "wireguard"
FOUNDATION_EXPORT NSString *const SGWGKindHTTP;      // "http"   HTTP CONNECT
FOUNDATION_EXPORT NSString *const SGWGKindHTTPS;     // "https"  HTTP CONNECT over TLS to the proxy
FOUNDATION_EXPORT NSString *const SGWGKindSOCKS5;    // "socks5"

FOUNDATION_EXPORT NSString *const SGWGVersion;

// Settings (take effect on next launch).
BOOL SGWGSettingEnabled(void);
void SGWGSetSettingEnabled(BOOL enabled);
typedef NS_ENUM(NSInteger, SGWGLyricsRoute) {
    SGWGLyricsThroughTunnel = 0,
    SGWGLyricsBlockedDirect = 1,
    SGWGLyricsAllDirect = 2,
};
// Read for each new request, including requests on already-created sessions.
SGWGLyricsRoute SGWGSettingLyricsRoute(void);
void SGWGSetSettingLyricsRoute(SGWGLyricsRoute route);
BOOL SGWGLyricsRequestIsDirect(NSURLRequest *request);
NSString *SGWGSettingKind(void);
NSDictionary *SGWGSettingExternalProxy(void); // host, port, username (no password)
BOOL SGWGHasStoredProxyPassword(void);
// Validates and saves the connection kind (and server fields for external
// kinds). password == nil keeps the stored password.
BOOL SGWGSaveConnection(NSString *kind, NSString *_Nullable host, NSString *_Nullable port,
                          NSString *_Nullable username, NSString *_Nullable password, NSString *_Nullable *_Nullable reason);
NSString *SGWGActiveKind(void); // kind applied in this launch, or @"" when inactive

typedef NS_ENUM(NSInteger, SGWGAdmissionStatus) {
    SGWGAdmissionOK = 0,
    SGWGAdmissionMissingRecord,
    SGWGAdmissionVersionMismatch,
    SGWGAdmissionPendingImages,
    SGWGAdmissionImageUUIDMismatch,
};

typedef NS_ENUM(NSInteger, SGWGEngineLoadStatus) {
    SGWGEngineLoadNotAttempted = 0,
    SGWGEngineLoadOK,
    SGWGEngineLoadProcessOverride,
    SGWGEngineLoadHostOverride,
    SGWGEngineLoadMissingLibrary,
    SGWGEngineLoadDlopenFailed,
    SGWGEngineLoadIncompatibleABI,
};

typedef NS_ENUM(NSInteger, SGWGFailureReason) {
    SGWGFailureNone = 0,
    SGWGFailureUnsupportedOS,
    SGWGFailureMissingBuildRecord,
    SGWGFailureVersionMismatch,
    SGWGFailureImagesPending,
    SGWGFailureImageUUIDMismatch,
    SGWGFailureLoaderProcessOverride,
    SGWGFailureLoaderHostOverride,
    SGWGFailureEngineMissing,
    SGWGFailureEngineLoadFailed,
    SGWGFailureEngineIncompatible,
    SGWGFailureKeychainLocked,
    SGWGFailureKeychainMissingEntitlement,
    SGWGFailureKeychainError,
    SGWGFailureProfileMissing,
    SGWGFailureProxyConfigInvalid,
    SGWGFailureProxyPasswordMissing,
    SGWGFailureKindChangedRestartRequired,
    SGWGFailureListenerReserveFailed,
    SGWGFailureGuardsIncomplete,
    SGWGFailureEngineStartNetwork,
    SGWGFailureEngineStartRefused,
    SGWGFailureEngineRuntimeUnavailable,
};

BOOL SGWGIsSupportedOS(void);
// Info.plist key the IPA build writes after its transport preflight (scripts/pipeline.sh): version, build,
// and the main and SpotifyShared UUIDs, lowercase hex, of the Spotify it checked.
#define SGWGBuildTargetEntry @"RetrineWireGuardTarget"
// Complete, well-formed build record matching this bundle. Admission also checks loaded images.
BOOL SGWGIsSupportedVersion(void);
SGWGAdmissionStatus SGWGInspectAdmission(void);
SGWGEngineLoadStatus SGWGPreflightEngineLoad(void);
SGWGState SGWGCurrentState(void);
SGWGFailureReason SGWGCurrentFailureReason(void);
SGWGFailureReason SGWGPreflightFailureReason(NSString *kind, OSStatus * _Nullable outCredentialStatus);
OSStatus SGWGFailedCredentialStatus(void);
BOOL SGWGActiveThisLaunch(void);
#define SGWGKeyAmazonOnly @"spotifyglass.sources.wireguard.amazonOnly"
BOOL SGWGAmazonOnlyThisLaunch(void);
id _Nullable SGWGCreateAmazonProxyConfig(void);
BOOL SGWGReady(void);
BOOL SGWGGuardsInstalled(void);
BOOL SGWGAdmissionReady(void);
BOOL SGWGCheckAdmission(BOOL * _Nullable pendingImages);
void SGWGRefreshReadiness(void);
void SGWGNotifyRecovery(void);
NSString *SGWGStateDescription(SGWGState state);

// Profile (Keychain, this device only). Summaries never contain keys.
BOOL SGWGHasProfile(void);
BOOL SGWGCheckProfile(OSStatus * _Nullable outStatus);
BOOL SGWGCheckProxyPassword(OSStatus * _Nullable outStatus);
NSDictionary *_Nullable SGWGInspectProfile(NSString *text, NSString *_Nullable *_Nullable reason);
BOOL SGWGImportProfile(NSString *text, NSString *_Nullable *_Nullable reason);
BOOL SGWGDeleteProfile(NSString *_Nullable *_Nullable reason);
NSDictionary *_Nullable SGWGStoredProfileSummary(void);

// Engine.
NSDictionary *SGWGEngineStatus(void);
void SGWGLookupInTunnel(NSString *host, void (^completion)(NSDictionary *result));
void SGWGRequestRebind(NSString *reason);

// A session that goes through the tunnel (used by diagnostics). Returns nil
// when the tunnel is not active in this launch.
NSURLSession *_Nullable SGWGTunnelSession(id<NSURLSessionDelegate> _Nullable delegate);

// Counters of proxy application, for diagnostics.
NSDictionary *SGWGProxyCounters(void);

// Text helpers. Diagnostics are always passed through SGWGRedact.
NSString *SGWGRedactText(NSString *text);
NSString *SGWGDiagnosticsReport(NSDictionary<NSString *, NSString *> *_Nullable checks);

// Implemented in SGWGTransport.m.
void SGWGInstallTransportPatches(void);
NSArray<NSString *> *SGWGTransportReportLines(void);
NSArray<NSString *> *SGWGScanTransportClasses(void);

// Native Network.framework and BSD socket paths imported by Spotify's image.
BOOL SGWGInstallNativePatches(void);
NSArray<NSString *> *SGWGNativeReportLines(void);
id _Nullable SGWGCreateNativeProxyConfig(void);

// Implemented in SGWGCore.m; used by SGWGTransport.m.
NSString *SGWGAppVersion(void);
NSString *SGWGHostCategory(NSString *_Nullable host);

NS_ASSUME_NONNULL_END
