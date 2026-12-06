#import "Shared/Haptics/Haptics.h"
#import "Shared/Haptics/SGHapticTrack.h"
#import "SGAddons.h"
#import "SGAddonDiagnostics.h"
#import "SGAddonProtocol.h"
#import "SGHostedLossless.h"
#import "SGHostedMedia.h"
#import "SGAddonSourceRace.h"
#import "SGAddonSegments.h"
#import "SGProgressiveFLAC.h"
#import "SGSourceSecrets.h"
#import "SGWireGuard.h"
#import "Core/SGCore.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/Lossless/SGWiredOutput.h"
#import "Shared/Lossless/SGSourceFileFormat.h"
#import "Shared/Lossless/SGSegmentedDecode.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/PlayerState.h"
#import <AudioToolbox/AudioToolbox.h>
#import <Network/Network.h>
#import <stdatomic.h>
#import <math.h>

static _Atomic uint64_t sg_generation;
static NSString *sg_diagnosticPlaybackTrack; // main: the song whose preparation status is shown
static NSString *sg_status = @"대기 중";
static SGAddonPreparationState sg_preparation;
static NSDictionary *sg_media;
// The ordinary worker retains its state; concurrent source lookups each install a separate state.
// URLSession delegates never read these properties, so request stages/deadlines cannot cross sources.
@interface SGAddonWorkerState : NSObject
@property(nonatomic,copy) NSString *failure, *requestStage, *lastURL, *lastETag, *progressiveName;
@property(nonatomic) BOOL manualCheck, background, prefix, progressiveOffered, comparingQuality;
@property(nonatomic) uint64_t activePlan;
@property(nonatomic) double deadline, progressiveDuration;
@property(nonatomic,copy) void (^progressiveReady)(NSString *,NSDictionary *);
@property(nonatomic,copy) dispatch_block_t receivedMedia;
@property(nonatomic,copy) NSString *(^spotifyISRC)(void);
@property(nonatomic,copy) BOOL (^cancelled)(void);
@property(nonatomic,copy) NSDictionary *mediaTransform, *spotifyMetadata;
@end
@implementation SGAddonWorkerState
@end
// A candidate keeps the original HTTP request alive while the caller compares its probe.
// The request worker pauses at the probe; only the selected candidate is handed to playback.
@interface SGAddonQualityTransfer : NSObject
@property(nonatomic) dispatch_semaphore_t available, decision, finished;
@property(atomic) BOOL rejected;
@property(nonatomic,copy) NSDictionary *candidate, *result;
@property(nonatomic,copy) NSString *failure;
@end
@implementation SGAddonQualityTransfer
- (instancetype)init {
    if ((self=[super init])) {
        _available=dispatch_semaphore_create(0); _decision=dispatch_semaphore_create(0);
        _finished=dispatch_semaphore_create(0);
    }
    return self;
}
@end
static NSString *const sourceWorkerKey=@"spotifyglass.addons.workerState";
static SGAddonWorkerState *workerState(void) {
    SGAddonWorkerState *local=NSThread.currentThread.threadDictionary[sourceWorkerKey];
    if(local)return local;
    static SGAddonWorkerState *serial; static dispatch_once_t once;
    dispatch_once(&once, ^{serial=[SGAddonWorkerState new];}); return serial;
}
#define sg_failure workerState().failure
#define sg_requestStage workerState().requestStage
#define sg_manualSourceCheck workerState().manualCheck
#define sg_activePlan workerState().activePlan
#define sg_lastMediaURL workerState().lastURL
#define sg_lastMediaETag workerState().lastETag
#define sg_background workerState().background
#define sg_prefix workerState().prefix
#define sg_requestDeadline workerState().deadline
#define sg_progressiveReady workerState().progressiveReady
#define sg_progressiveDuration workerState().progressiveDuration
#define sg_progressiveOffered workerState().progressiveOffered
#define sg_progressiveName workerState().progressiveName
// Serial-worker owned cache; never contains playable partial files.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_prepared;
static NSArray *sg_upcomingPlan;
static _Atomic uint64_t sg_prefetchGeneration;
static _Atomic NSUInteger sg_foregroundPending;
static NSString *sg_progressivePath; // main only
// Cross-thread handoff identity. The serial worker still owns all transfer/file state.
static NSObject *handoffLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock=[NSObject new]; }); return lock;
}
static NSString *sg_inflightURI;
static NSMutableSet<NSString *> *sg_blockedSources, *sg_removedSources;
static uint64_t sg_inflightGeneration, sg_inflightSerial;
static BOOL sg_inflightPromoted, sg_inflightPending;
static void (^sg_inflightReady)(NSString *,NSDictionary *);
static BOOL keepingInflight(uint64_t generation) {
    @synchronized(handoffLock()) {
        return sg_inflightURI.length && sg_inflightGeneration==generation &&
            (sg_inflightPromoted || sg_inflightPending);
    }
}
static void discard(NSDictionary *entry);
static void clearLookupCache(void);
static dispatch_queue_t worker(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("spotifyglass.addons", DISPATCH_QUEUE_SERIAL); });
    return q;
}
NSArray<NSDictionary *> *SGAddonSources(void) {
    NSData *data = [SGSourceSecret(@"addons") dataUsingEncoding:NSUTF8StringEncoding];
    id result = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![result isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *sources=[NSMutableArray array]; BOOL removed=NO;
    for (NSDictionary *source in result) {
        if ([source[@"builtin"] isEqual:@"amazon"] && ![source[@"id"] isEqual:@"builtin-amazon"]) {removed=YES;continue;}
        [sources addObject:source];
    }
    if (removed) {
        NSData *filtered=[NSJSONSerialization dataWithJSONObject:sources options:0 error:NULL];
        if (filtered) SGSaveSourceSecret(@"addons",[[NSString alloc] initWithData:filtered encoding:NSUTF8StringEncoding]);
        if ([sources indexOfObjectPassingTest:^BOOL(NSDictionary *source, __unused NSUInteger index, __unused BOOL *stop) {
            return [source[@"builtin"] isEqual:@"amazon"];
        }] == NSNotFound) SGSaveSourceSecret(@"hosted-lossless.amazon",nil);
    }
    return sources;
}
NSArray<NSString *> *SGAddonExpiredSourceNames(void) {
    if (!SGFlag(SGKeyAddons,NO)) return @[];
    NSMutableArray *names=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for (NSDictionary *source in SGAddonSources()) {
        NSString *provider=source[@"builtin"];
        if ([source[@"enabled"] isEqual:@NO] || !SGHostedProvider(provider) || [seen containsObject:provider]) continue;
        [seen addObject:provider];
        if (SGHostedAuthenticationExpired(provider)) [names addObject:SGHostedProviderName(provider)];
    }
    return names;
}
static BOOL save(NSArray *sources) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:sources options:0 error:NULL];
    return data && SGSaveSourceSecret(@"addons", [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]);
}
NSArray<NSDictionary *> *SGAddonEnabledSources(void) {
    return [SGAddonSources() filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *source, NSDictionary *bindings) {
        return ![source[@"enabled"] isEqual:@NO];
    }]];
}
static BOOL sourcePermitted(NSString *identifier) {
    @synchronized(handoffLock()) {
        return ![sg_removedSources containsObject:identifier] &&
            (sg_manualSourceCheck || ![sg_blockedSources containsObject:identifier]);
    }
}
static void sourceListChanged(NSString *identifier, BOOL allowed) {
    @synchronized(handoffLock()) {
        if (!sg_blockedSources) sg_blockedSources=[NSMutableSet set];
        if (allowed) [sg_blockedSources removeObject:identifier]; else [sg_blockedSources addObject:identifier];
    }
    SGAddonDiagnostic(identifier,@"설정",allowed ? @"이후 조회에 반영 · 현재 음원 유지" : @"해당 소스의 진행 중 요청만 중단 · 준비된 음원 유지",nil);
}
BOOL SGAddonSetSourceEnabled(NSString *identifier, BOOL enabled) {
    NSMutableArray *sources = [SGAddonSources() mutableCopy];
    NSUInteger index = [sources indexOfObjectPassingTest:^BOOL(NSDictionary *source, NSUInteger i, BOOL *stop) { return [source[@"id"] isEqual:identifier]; }];
    if (index == NSNotFound) return NO;
    if (enabled && SGHostedProvider(sources[index][@"builtin"]) && !SGHostedVerified(sources[index][@"builtin"])) return NO;
    if ((![sources[index][@"enabled"] isEqual:@NO])==enabled) return YES;
    NSMutableDictionary *source = [sources[index] mutableCopy]; source[@"enabled"] = @(enabled); sources[index] = source;
    BOOL ok = save(sources); if (ok) sourceListChanged(identifier,enabled); return ok;
}
BOOL SGAddonMoveSource(NSString *identifier, NSUInteger index) {
    NSMutableArray *sources = [SGAddonSources() mutableCopy];
    NSUInteger old = [sources indexOfObjectPassingTest:^BOOL(NSDictionary *source, NSUInteger i, BOOL *stop) { return [source[@"id"] isEqual:identifier]; }];
    if (old == NSNotFound || index >= sources.count) return NO;
    if (old==index) return YES;
    id source = sources[old]; [sources removeObjectAtIndex:old]; [sources insertObject:source atIndex:index];
    BOOL ok = save(sources); if (ok) SGAddonDiagnostic(identifier,@"설정",@"소스 순서 저장 · 현재 작업과 준비된 음원 유지",nil); return ok;
}
BOOL SGAddonAddSource(NSString *input) {
    NSURL *url = SGAddonBaseURL(input);
    if (!url) return NO;
    NSMutableArray *sources = [SGAddonSources() mutableCopy];
    if (sources.count >= 8) return NO;
    for (NSDictionary *source in sources) if ([source[@"url"] isEqual:url.absoluteString]) return YES;
    [sources addObject:@{@"id": NSUUID.UUID.UUIDString, @"url": url.absoluteString, @"enabled": @YES}];
    BOOL ok = save(sources);
    if (ok) SGAddonDiagnostic(nil,@"설정",@"소스 추가 · 현재 작업과 준비된 음원 유지",nil);
    return ok;
}
BOOL SGAddonAddHostedSource(NSString *provider) {
    if (!SGHostedProvider(provider)) return NO;
    NSMutableArray *sources=[SGAddonSources() mutableCopy];
    for (NSDictionary *source in sources) if ([source[@"builtin"] isEqual:provider]) return YES;
    if (sources.count>=8) return NO;
    NSString *name=SGHostedProviderName(provider);
    [sources addObject:@{@"id":[@"builtin-" stringByAppendingString:provider],@"builtin":provider,
        @"url":[@"https://api.zarz.moe/providers/" stringByAppendingString:provider],@"name":name,
        @"description":@"내장 무손실 소스 · 웹 인증 필요 · 서버 제공 여부에 따라 이용할 수 있습니다.",@"enabled":@NO}];
    BOOL ok=save(sources);
    if (ok) { @synchronized(handoffLock()) { [sg_removedSources removeObject:[@"builtin-" stringByAppendingString:provider]]; } }
    return ok;
}
BOOL SGAddonRemoveSource(NSString *identifier) {
    NSMutableArray *sources = [SGAddonSources() mutableCopy];
    NSIndexSet *indices = [sources indexesOfObjectsPassingTest:^BOOL(NSDictionary *s, NSUInteger i, BOOL *stop) { return [s[@"id"] isEqual:identifier]; }];
    if (!indices.count) return YES;
    for (NSDictionary *source in [sources objectsAtIndexes:indices])
        SGAddonDiagnosticsNameSource(source[@"id"],source[@"name"]);
    for (NSDictionary *source in [sources objectsAtIndexes:indices]) if (SGHostedProvider(source[@"builtin"])) SGHostedForget(source[@"builtin"]);
    [sources removeObjectsAtIndexes:indices];
    BOOL ok = save(sources);
    if (ok) {
        @synchronized(handoffLock()) {
            if (!sg_removedSources) sg_removedSources=[NSMutableSet set];
            [sg_removedSources addObject:identifier];
        }
        sourceListChanged(identifier,NO);
    }
    return ok;
}
NSString *SGAddonStatus(void) { return sg_status; }
NSString *SGAddonStatusSummaryForTrack(NSString *track) {
    return track.length && [sg_diagnosticPlaybackTrack isEqualToString:track] ? SGAddonStatusSummary() : nil;
}
NSString *SGAddonStatusSummary(void) {
    if (SGLosslessRendering()) return @"재생 중";
    switch (sg_preparation) {
        case SGAddonPreparationSearching: return @"조회 중";
        case SGAddonPreparationDownloading: return @"다운로드 중";
        case SGAddonPreparationDecoding: return @"디코딩 중";
        case SGAddonPreparationAligning: return @"정렬 중";
        case SGAddonPreparationAligned: return @"정렬됨";
        case SGAddonPreparationUnavailable: return @"사용 불가";
        default: return @"대기 중";
    }
}
SGAddonPreparationState SGAddonPreparation(void) { return sg_preparation; }
void SGAddonSetPlaybackUnavailable(void) { sg_preparation = SGAddonPreparationUnavailable; }
void SGAddonSetPreparationStage(SGAddonPreparationState stage, NSString *status) {
    sg_status=status; sg_preparation=stage;
    SGAddonTrackDiagnostic(sg_diagnosticPlaybackTrack, sg_media[@"sourceID"], @"준비 상태", status, nil);
}
void SGAddonSetPlaybackStatus(NSString *status, BOOL aligned) {
    sg_status = status;
    sg_preparation = aligned ? SGAddonPreparationAligned : SGAddonPreparationAligning;
    SGAddonTrackDiagnostic(sg_diagnosticPlaybackTrack, sg_media[@"sourceID"], @"정렬", aligned ? @"소리 비교 성공" : status, nil);
}
NSDictionary *SGAddonMediaInfo(void) { return sg_media ?: @{}; }
void SGAddonInvalidateRequests(void) {
    @synchronized(handoffLock()) {
        atomic_fetch_add(&sg_generation, 1);
        atomic_fetch_add(&sg_prefetchGeneration, 1);
        sg_inflightPromoted=NO; sg_inflightPending=NO; sg_inflightReady=nil;
    }
}
void SGAddonWillChangeTrack(void) {
    // Skip targets may be absent from command arguments. Keep just the active candidate
    // until the next state report identifies the new track; stop/settings always revoke.
    __block uint64_t serial=0;
    @synchronized(handoffLock()) {
        if (sg_inflightURI.length && sg_inflightGeneration==atomic_load(&sg_generation)) {
            sg_inflightPending=YES; serial=sg_inflightSerial;
        }
    }
    if (!serial) { SGAddonInvalidateRequests(); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        @synchronized(handoffLock()) {
            if (serial==sg_inflightSerial && sg_inflightPending) {
                sg_inflightPending=NO;
                SGAddonInvalidateRequests();
            }
        }
    });
}
void SGAddonTrackChanged(NSString *uri) {
    sg_diagnosticPlaybackTrack = [uri copy];
    BOOL retained=NO;
    @synchronized(handoffLock()) {
        retained=uri.length && [uri isEqual:sg_inflightURI] &&
            sg_inflightGeneration==atomic_load(&sg_generation) && SGFlag(SGKeyAddons,NO) &&
            SGAddonPlaybackMode()==SGAddonPlaybackContinuous;
        if (retained) { sg_inflightPromoted=YES; sg_inflightPending=NO; }
    }
    if (!retained) { SGAddonCancel(); return; }
    // The old current-track file is released by the coordinator. Keep this candidate's
    // HTTP task, generation and received bytes, while cancelling the rest of its plan.
    atomic_fetch_add(&sg_prefetchGeneration,1);
    // No progressive callback has been attached to this background candidate yet.
    SGProgressiveFLACForgetAll();
    sg_upcomingPlan=nil; sg_progressivePath=nil; sg_media=nil;
    sg_status=@"사전 준비 중인 음원을 이어받는 중";
    sg_preparation=SGAddonPreparationDownloading;
}
void SGAddonCancel(void) {
    SGAddonInvalidateRequests();
    SGProgressiveFLACForgetAll();
    sg_progressivePath=nil;
    sg_upcomingPlan = nil;
    sg_media = nil;
    sg_status = @"대기 중";
    sg_preparation = SGAddonPreparationIdle;
}
static NSDictionary *settingsSnapshot(void) {
    return @{SGKeyWiredSourceOutput:@(SGFlag(SGKeyWiredSourceOutput,NO)), SGKeyAddons:@(SGFlag(SGKeyAddons,NO)), SGKeyAddonCellular:@(SGFlag(SGKeyAddonCellular,NO)),
        SGKeyAddonPlaybackMode:@(SGAddonPlaybackMode()), SGKeyAddonAutoSwitch:@(SGFlag(SGKeyAddonAutoSwitch,YES)),
        SGKeyAddonPrefetchEnabled:@(SGFlag(SGKeyAddonPrefetchEnabled,YES)),
        SGKeyAddonParallelQuality:@(SGFlag(SGKeyAddonParallelQuality,NO)),
        SGKeyAddonPrefetchCellular:@(SGFlag(SGKeyAddonPrefetchCellular,NO)),
        SGKeyAddonWaitSeconds:@(SGInt(SGKeyAddonWaitSeconds,10)), SGKeySourceWireGuard:@(SGFlag(SGKeySourceWireGuard,NO))};
}
void SGAddonSettingsChanged(NSString *key) {
    static NSDictionary *previous;
    NSDictionary *current=settingsSnapshot(), *old=previous;
    previous=current;
    if (!key) for (NSDictionary *source in SGAddonSources()) SGAddonDiagnosticsNameSource(source[@"id"],source[@"name"]);
    if (!key || (![key isEqual:@"transport"] && old && [old[key] isEqual:current[key]])) return;
    if ([key isEqual:SGKeyWiredSourceOutput]) {
        SGAddonDiagnostic(sg_media[@"sourceID"],@"설정",@"유선 출력만 변경 · 음원 파일과 조회 결과 유지",nil);
        SGWiredOutputSettingsChanged(); return;
    }
    BOOL disabling=[key isEqual:SGKeyAddons] && ![current[key] boolValue];
    BOOL transport=[key isEqual:SGKeySourceWireGuard] || [key isEqual:@"transport"];
    if (disabling || transport) SGAddonInvalidateRequests(); // Ready files and server cooldowns survive.
    if (disabling) { sg_status=@"애드온 꺼짐 · 준비된 파일은 유지합니다"; sg_preparation=SGAddonPreparationIdle; }
    if ([key isEqual:SGKeyAddonPlaybackMode] || disabling) SGAddonFinishPlaybackWait();
    SGAddonDiagnostic(nil,@"설정",@"변경된 정책 적용 · 현재 준비 파일과 조회 캐시 유지",nil);
    [NSNotificationCenter.defaultCenter postNotificationName:SGAddonSettingsNotification object:nil
        userInfo:@{@"key":key,@"disabled":@(disabling),@"transport":@(transport)}];
}
void SGAddonRetryCurrentTrack(void) {
    SGAddonDiagnostic(nil,@"요청",@"사용자가 현재 곡 다시 찾기를 요청함",nil);
    SGLosslessPrepareNext(nil,0);
    SGAddonFinishPlaybackWait();
    SGAddonCancel();
    // A source/transport/policy edit invalidates cached authorizations and renditions too.
    dispatch_async(worker(), ^{
        clearLookupCache();
        for (NSDictionary *entry in sg_prepared.allValues) discard(entry);
        [sg_prepared removeAllObjects];
    });
    [NSNotificationCenter.defaultCenter postNotificationName:SGAddonRetryNotification object:nil];
}

// A bounded request. The worker can cancel while URLSession's delegate writes a file on its own
// serial queue. URLs, HTTP error bodies and provider error strings never reach diagnostics.
@interface SGAddonTransfer : NSObject <NSURLSessionDataDelegate>
@property(nonatomic) NSUInteger limit, received;
@property(atomic) BOOL meteredNetwork;
@property(nonatomic) BOOL fileWriteFailed;
@property(nonatomic) NSInteger errorCode;
@property(nonatomic,copy) NSString *errorDomain;
@property(nonatomic) BOOL failed, prefix, prefixSatisfied;
@property(nonatomic) NSInteger status;
@property(nonatomic) NSUInteger offset;
@property(nonatomic) NSUInteger expectedBytes;
@property(nonatomic, strong) NSValue *boundedRange;
@property(nonatomic) BOOL mediaRequest;
@property(nonatomic) BOOL collectErrorJSON;
@property(nonatomic, strong) NSURL *responseURL;
@property(nonatomic, strong) SGProgressiveFLAC *progressive;
@property(nonatomic, strong) SGHostedDeezerDecoder *deezer;
@property(nonatomic) NSUInteger written;
@property(nonatomic, copy) NSString *entityTag;
@property(nonatomic, copy) NSString *retryAfter;
@property(nonatomic, strong) NSMutableData *body;
@property(nonatomic, strong) NSFileHandle *file;
@property(nonatomic, strong) dispatch_semaphore_t done;
@property(nonatomic, copy) dispatch_block_t receivedMedia;
@end
@implementation SGAddonTransfer
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    self.status = [(NSHTTPURLResponse *)response statusCode];
    self.responseURL = response.URL;
    self.retryAfter = [(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"Retry-After"];
    self.entityTag = [(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"ETag"];
    self.failed = self.boundedRange ? self.status != 206 : self.status != 200 && !((self.prefix || self.offset) && self.status == 206);
    if (self.status == 206) {
        NSString *range = [(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"Content-Range"];
        unsigned long long start = 0, end = 0, total = 0;
        if (self.boundedRange) {
            NSRange requested = self.boundedRange.rangeValue;
            if (sscanf(range.UTF8String ?: "", "bytes %llu-%llu/%llu", &start, &end, &total) != 3 ||
                start != requested.location || end < start || end >= total || end-start+1 != requested.length) self.failed = YES;
            self.expectedBytes = requested.length;
        } else {
        if (sscanf(range.UTF8String ?: "", "bytes %llu-%llu/%llu", &start, &end, &total) != 3 ||
            start != self.offset || end < start || end >= total || (!self.prefix && (total > self.limit || end != total - 1)) ||
            (self.prefix && end != MIN(total, self.limit) - 1)) self.failed = YES;
        self.expectedBytes = self.prefix ? MIN(total, self.limit) : total;
        }
    } else if (self.status == 200 && self.offset) {
        // If-Range mismatch or a server ignoring Range: replace the prefix, never append it twice.
        [self.file truncateAtOffset:0 error:NULL]; [self.file seekToOffset:0 error:NULL];
        self.received = self.offset = self.written = 0;
    }
    if (!self.prefix && response.expectedContentLength > (int64_t)(self.limit - self.received)) self.failed = YES;
    if (self.status == 200 && response.expectedContentLength > 0)
        self.expectedBytes = self.prefix ? MIN((NSUInteger)response.expectedContentLength, self.limit) : (NSUInteger)response.expectedContentLength;
    BOOL boundedError=self.collectErrorJSON && self.status>=400 && response.expectedContentLength<=1024*1024;
    completion(self.failed && !boundedError ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.failed && !self.collectErrorJSON) return;
    if (data.length > self.limit - self.received) {
        if (!self.prefix) { self.failed = YES; [task cancel]; return; }
        data = [data subdataWithRange:NSMakeRange(0, self.limit - self.received)];
    }
    self.received += data.length;
    if (self.file) {
        if (self.deezer) data=[self.deezer appendData:data final:NO];
        NSError *error=nil;
        if (!data || ![self.file writeData:data error:&error]) {
            self.fileWriteFailed=YES; self.errorCode=error.code; self.errorDomain=error.domain; self.failed = YES; [task cancel];
        } else {
            self.written+=data.length;
            if (!self.failed && self.received>self.offset && self.receivedMedia) {
                self.receivedMedia();
                self.receivedMedia=nil;
            }
        }
    } else [self.body appendData:data];
    if (!self.failed) [self.progressive publishBytes:self.written total:self.expectedBytes];
    if (self.prefix && self.received == self.limit) { self.prefixSatisfied = YES; [task cancel]; }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error && !self.fileWriteFailed) { self.errorCode=error.code; self.errorDomain=error.domain; }
    if (error && !(self.prefixSatisfied && error.code == NSURLErrorCancelled && [error.domain isEqual:NSURLErrorDomain])) self.failed = YES;
    if (self.expectedBytes && self.received != self.expectedBytes) self.failed = YES;
    if (self.deezer && !self.failed) {
        NSData *tail=[self.deezer appendData:NSData.data final:YES]; NSError *writeError=nil;
        if (!tail || ![self.file writeData:tail error:&writeError]) {
            self.failed=YES;self.fileWriteFailed=YES;self.errorCode=writeError.code;self.errorDomain=writeError.domain;
        } else {self.written+=tail.length;[self.progressive publishBytes:self.written total:self.expectedBytes];}
    }
    [self.file closeFile];
    [self.progressive finish:!self.failed && self.received>0];
    dispatch_semaphore_signal(self.done);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
 newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    // Preserve secrets on addon API calls: no JSON redirects, even to another HTTPS host.
    // Media redirects carry no application auth header; refuse every downgrade.
    BOOL allowed = self.mediaRequest && [request.URL.scheme.lowercaseString isEqualToString:@"https"] && !request.URL.user && !request.URL.password && !request.URL.fragment;
    if (!allowed) self.failed = YES;
    completion(allowed ? request : nil);
}
@end

// Worker-confined server cooldowns and bounded in-memory lookup cache. There is
// no fixed requests/minute quota. Source changes never clear server cooldowns.
static NSMutableDictionary *sg_quiet, *sg_manifests, *sg_jsonCache;
static NSObject *cacheLock(void) { static NSObject *lock; static dispatch_once_t once; dispatch_once(&once, ^{lock=[NSObject new];});return lock; }
static void initialize(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        sg_quiet = [NSMutableDictionary dictionary];
        sg_manifests = [NSMutableDictionary dictionary]; sg_jsonCache = [NSMutableDictionary dictionary];
    });
}
static void clearLookupCache(void) {
    initialize(); @synchronized(cacheLock()) { [sg_manifests removeAllObjects]; [sg_jsonCache removeAllObjects]; }
}
static void invalidateSourceLookups(NSString *identifier) {
    initialize();
    @synchronized(cacheLock()) {
    [sg_manifests removeObjectForKey:identifier];
    NSString *prefix = [identifier stringByAppendingString:@"|"];
    for (NSString *key in sg_jsonCache.allKeys) if ([key hasPrefix:prefix]) [sg_jsonCache removeObjectForKey:key];
    }
}
static BOOL sourceReady(NSString *identifier) {
    initialize();
    @synchronized(cacheLock()) { return [sg_quiet[identifier] doubleValue] <= NSDate.date.timeIntervalSince1970; }
}
static BOOL superseded(uint64_t generation) {
    return (workerState().cancelled && workerState().cancelled()) || generation != atomic_load(&sg_generation) ||
        (sg_background && !keepingInflight(generation) && (sg_activePlan != atomic_load(&sg_prefetchGeneration) || atomic_load(&sg_foregroundPending) > 0));
}
static void foregroundFinished(void) {
    atomic_fetch_sub(&sg_foregroundPending, 1);
    dispatch_async(dispatch_get_main_queue(), ^{
        // Re-submit only the current plan once foreground work has drained. No
        // polling timer or old captured queue is allowed to restart prefetch.
        if (atomic_load(&sg_foregroundPending) || !sg_upcomingPlan.count) return;
        NSArray *latest = sg_upcomingPlan;
        sg_upcomingPlan = nil;
        SGAddonUpdateUpcoming(latest);
    });
}
static BOOL networkAllowed(BOOL *unmetered) {
    // Check the current network before every request, including the media download.
    nw_path_monitor_t monitor = nw_path_monitor_create();
    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    __block BOOL allowed = NO;
    __block BOOL received = NO;
    __block BOOL wifi = NO;
    nw_path_monitor_set_queue(monitor, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        if (received) return;
        received = YES;
        wifi = nw_path_uses_interface_type(path, nw_interface_type_wifi) && !nw_path_is_expensive(path) && !nw_path_is_constrained(path);
        allowed = nw_path_get_status(path) == nw_path_status_satisfied && !nw_path_is_constrained(path) &&
            (SGFlag(SGKeyAddonCellular, NO) || (!nw_path_is_expensive(path) && !nw_path_uses_interface_type(path, nw_interface_type_cellular)));
        dispatch_semaphore_signal(ready);
    });
    nw_path_monitor_start(monitor);
    dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
    nw_path_monitor_cancel(monitor);
    if (unmetered) *unmetered = wifi;
    return allowed;
}
static SGAddonTransfer *fetchRequest(NSURL *url, NSString *path, NSString *identifier, uint64_t generation, NSDictionary *resume, NSValue *range, NSUInteger limit, NSString *accept, BOOL progressive, NSURLRequest *apiRequest, NSString *hostedProvider) {
    NSString *stage=sg_requestStage ?: @"소스 요청";
    BOOL hostedBroker=hostedProvider && [url.host.lowercaseString isEqual:@"api.zarz.moe"];
    if (superseded(generation) || !sourcePermitted(identifier)) {
        SGAddonDiagnostic(identifier,stage,@"설정 또는 곡 변경으로 요청 중단",@{@"cancelled":@YES}); return nil;
    }
    if (!networkAllowed(NULL)) {
        sg_failure = @"네트워크 정책: 비과금 Wi-Fi를 사용하거나 셀룰러 다운로드를 허용하세요";
        SGAddonDiagnostic(identifier,stage,@"네트워크 정책으로 요청 차단",nil); return nil;
    }
    if (!sourceReady(identifier) || (hostedBroker && SGHostedServerWaiting(hostedProvider))) {
        sg_failure = @"서버 재시도 대기 중입니다. 잠시 후 다시 시도하세요";
        SGAddonDiagnostic(identifier,stage,@"서버가 지정한 재시도 대기 시간 적용 중",nil); return nil;
    }
    NSString *reason;
    NSURLSessionConfiguration *config = [identifier isEqual:@"builtin-amazon"]
        ? SGAmazonSourceSessionConfiguration(&reason) : SGSourceSessionConfiguration(&reason);
    if (!config) { sg_failure = reason ?: @"WireGuard를 사용할 수 없어 애드온 요청을 차단했습니다";
        SGAddonDiagnostic(identifier,stage,@"WireGuard 연결 준비 실패 · 직접 연결 차단",nil); return nil; } // enabled WireGuard never falls back to a direct session
    BOOL cellular = SGFlag(SGKeyAddonCellular, NO) &&
        (!sg_background || !path || sg_prefix || SGFlag(SGKeyAddonPrefetchCellular, NO));
    config.allowsCellularAccess = cellular;
    config.allowsExpensiveNetworkAccess = cellular;
    config.allowsConstrainedNetworkAccess = NO;
    SGAddonTransfer *transfer = [SGAddonTransfer new];
    transfer.prefix = path && sg_prefix;
    transfer.limit = limit;
    transfer.boundedRange = range;
    transfer.mediaRequest = path != nil || ![accept isEqual:@"application/json"];
    transfer.collectErrorJSON=apiRequest!=nil;
    transfer.done = dispatch_semaphore_create(0);
    if (path) {
        transfer.receivedMedia=workerState().receivedMedia;
        [NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:@{NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication}];
        if ([resume[@"url"] isEqual:url.absoluteString] && [resume[@"etag"] length] && ![resume[@"etag"] hasPrefix:@"W/"]) {
            if ([NSFileManager.defaultManager copyItemAtPath:resume[@"path"] toPath:[path stringByAppendingString:@".prefix"] error:NULL]) {
                [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
                [NSFileManager.defaultManager moveItemAtPath:[path stringByAppendingString:@".prefix"] toPath:path error:NULL];
                transfer.offset = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL].fileSize;
                if (transfer.offset >= transfer.limit) transfer.offset = 0;
                transfer.received = transfer.offset;
            }
        }
        transfer.file = [NSFileHandle fileHandleForWritingAtPath:path];
        if (transfer.offset) [transfer.file seekToEndReturningOffset:NULL error:NULL];
        if (!transfer.file) return nil;
        transfer.written=transfer.offset;
        if ([workerState().mediaTransform[@"hostedTransform"] isEqual:@"deezer"]) {
            transfer.deezer=[[SGHostedDeezerDecoder alloc] initWithTrackID:workerState().mediaTransform[@"mediaTrackID"]];
            if (!transfer.deezer || transfer.offset) {[transfer.file closeFile];return nil;}
        }
        if (progressive) transfer.progressive=[[SGProgressiveFLAC alloc] initWithPath:path cancelled:^BOOL { return generation!=atomic_load(&sg_generation); }];
    } else transfer.body = [NSMutableData data];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:transfer delegateQueue:nil];
    NSMutableURLRequest *request = apiRequest ? [apiRequest mutableCopy] : [NSMutableURLRequest requestWithURL:url];
    if (range) {
        NSRange r = range.rangeValue;
        if (!r.length || r.location > NSUIntegerMax-r.length || r.length>limit) { [transfer.file closeFile]; [session invalidateAndCancel]; return nil; }
        [request setValue:[NSString stringWithFormat:@"bytes=%lu-%lu",(unsigned long)r.location,(unsigned long)NSMaxRange(r)-1] forHTTPHeaderField:@"Range"];
    } else if (transfer.prefix) [request setValue:@"bytes=0-2097151" forHTTPHeaderField:@"Range"];
    else if (transfer.offset) {
        [request setValue:[NSString stringWithFormat:@"bytes=%lu-", (unsigned long)transfer.offset] forHTTPHeaderField:@"Range"];
        [request setValue:resume[@"etag"] forHTTPHeaderField:@"If-Range"];
    }
    [request setValue:accept forHTTPHeaderField:@"Accept"];
    // Match BitChord iOS's addon compatibility header; this is not app proof.
    if (!apiRequest) [request setValue:@"BitChord/v1.8" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request];
    nw_path_monitor_t monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t network) {
        transfer.meteredNetwork=nw_path_is_expensive(network) || nw_path_uses_interface_type(network,nw_interface_type_cellular);
        if (nw_path_is_constrained(network) || (!cellular && (nw_path_is_expensive(network) || nw_path_uses_interface_type(network, nw_interface_type_cellular)))) [task cancel];
    });
    nw_path_monitor_start(monitor);
    SGAddonDiagnostic(identifier,stage,@"요청 시작",nil);
    [task resume];
    double fullDeadline = CFAbsoluteTimeGetCurrent() + (path ? 120 : 20);
    double deadline = fullDeadline;
    if (sg_requestDeadline > 0) deadline = MIN(deadline, sg_requestDeadline);
    BOOL deadlineExpired = NO, policyCancelled=NO;
    BOOL offered = NO;
    double nextProbe=0;
    while (dispatch_semaphore_wait(transfer.done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10))) {
        void (^ready)(NSString *,NSDictionary *)=sg_progressiveReady;
        if (!ready && sg_background && keepingInflight(generation)) {
            @synchronized(handoffLock()) { ready=[sg_inflightReady copy]; }
        }
        if (!offered && transfer.progressive && ready && CFAbsoluteTimeGetCurrent()>=nextProbe && CFAbsoluteTimeGetCurrent()<deadline && !superseded(generation)) {
            nextProbe=CFAbsoluteTimeGetCurrent()+1;
            NSDictionary *info=[transfer.progressive probeDuration:sg_progressiveDuration];
            if (info && CFAbsoluteTimeGetCurrent()<deadline && !superseded(generation)) {
                offered=YES;
                sg_progressiveOffered=YES;
                // The preparation wait ends once handed off; the bounded HTTP download continues.
                deadline=fullDeadline; sg_requestDeadline=0;
                ready(path,info);
            }
        }
        deadlineExpired = CFAbsoluteTimeGetCurrent() > deadline;
        BOOL allowedNow=SGFlag(SGKeyAddonCellular,NO) && (!sg_background || keepingInflight(generation) || !path || sg_prefix || SGFlag(SGKeyAddonPrefetchCellular,NO));
        policyCancelled |= !allowedNow && transfer.meteredNetwork;
        if (superseded(generation) || !sourcePermitted(identifier) || (sg_background && !SGFlag(SGKeyAddons, NO)) || deadlineExpired ||
            (!allowedNow && transfer.meteredNetwork)) [task cancel];
    }
    [session finishTasksAndInvalidate];
    nw_path_monitor_cancel(monitor);
    // Only a server-specified delay blocks subsequent requests. Transport errors
    // and timeouts fail this attempt without inventing a source-wide cooldown.
    BOOL interrupted = superseded(generation) || !sourcePermitted(identifier);
    NSMutableDictionary *requestDetails=[@{@"httpStatus":@(transfer.status),@"receivedBytes":@(transfer.received),
        @"expectedBytes":@(transfer.expectedBytes),@"timeout":@(deadlineExpired || transfer.errorCode==NSURLErrorTimedOut),
        @"cancelled":@(interrupted || policyCancelled || (!transfer.prefixSatisfied && transfer.errorCode==NSURLErrorCancelled)),
        @"generationChanged":@(generation!=atomic_load(&sg_generation))} mutableCopy];
    if (transfer.errorCode) { requestDetails[@"errorCode"]=@(transfer.errorCode); requestDetails[@"errorDomain"]=transfer.errorDomain ?: NSURLErrorDomain; }
    SGAddonDiagnostic(identifier,stage,interrupted ? @"변경된 정책에 따라 요청 취소" :
        (policyCancelled ? @"네트워크 정책 변경으로 요청 중단" : transfer.fileWriteFailed ? @"받은 데이터를 파일에 저장하지 못함" :
         transfer.failed || !transfer.received ? @"요청 실패" : @"응답 수신 완료"),requestDetails);
    double serverDelay = SGAddonRetryAfterSeconds(transfer.retryAfter);
    if (hostedBroker) SGHostedServerResponse(hostedProvider,transfer.status,transfer.retryAfter);
    if ((transfer.status == 429 || transfer.status >= 500) && serverDelay > 0) {
        @synchronized(cacheLock()) {
        sg_quiet[identifier] = @(MAX([sg_quiet[identifier] doubleValue], NSDate.date.timeIntervalSince1970 + serverDelay));
        }
    }
    if (interrupted) return nil;
    if (transfer.failed || !transfer.received) {
        if (transfer.status == 401 || transfer.status == 403) sg_failure = @"소스 접근이 거부되었습니다(401/403). 개인 링크의 만료·권한을 확인하세요. 공식 앱 증명이 필요한 서비스는 지원하지 않습니다.";
        else if (transfer.status == 429) sg_failure = serverDelay > 0
            ? @"소스 요청이 제한되었습니다(429). 서버가 지정한 Retry-After 대기 중"
            : @"소스 요청이 제한되었습니다(429). 서버가 대기 시간을 지정하지 않았습니다";
        else if (transfer.status) sg_failure = [NSString stringWithFormat:@"소스 HTTP %ld 또는 불완전하거나 너무 큰 응답", (long)transfer.status];
        else sg_failure = @"소스 연결 실패 또는 시간 초과";
    }
    return generation == atomic_load(&sg_generation) && ((!transfer.failed && transfer.received) || apiRequest) ? transfer : nil;
}
static SGAddonTransfer *fetchBounded(NSURL *url, NSString *path, NSString *identifier, uint64_t generation, NSDictionary *resume, NSValue *range, NSUInteger limit, NSString *accept, BOOL progressive) {
    return fetchRequest(url,path,identifier,generation,resume,range,limit,accept,progressive,nil,nil);
}
static SGHostedRequest hostedRequest(NSString *identifier, NSString *provider, uint64_t generation) {
    return ^NSDictionary *(NSURLRequest *request) {
        BOOL amazonCatalog=[provider isEqual:@"amazon"] && [request.URL.host isEqual:@"na.mesk.skill.music.a2z.com"] &&
            ([request.URL.path isEqual:@"/api/showSearch"] || [request.URL.path isEqual:@"/api/showHome"]);
        // Amazon returns complete UI templates rather than a page of compact track objects.
        NSUInteger limit=amazonCatalog ? 4*1024*1024 : 1024*1024;
        SGAddonTransfer *response=fetchRequest(request.URL,nil,identifier,generation,nil,nil,limit,@"application/json",NO,request,provider);
        if (!response) return nil;
        id result=[NSJSONSerialization JSONObjectWithData:response.body options:0 error:NULL];
        if (response.failed || response.status!=200) {
            NSMutableDictionary *error=[@{@"_http":@(response.status ?: 599)} mutableCopy];
            // Only protocol enum values leave the private response; no provider error body/logging.
            if ([result isKindOfClass:NSDictionary.class]) for (NSString *key in @[@"code",@"origin"])
                if ([result[key] isKindOfClass:NSString.class] && [result[key] length]<80) error[key]=result[key];
            return error;
        }
        if ([result isKindOfClass:NSArray.class]) {
            if ([provider isEqual:@"tidal"] && [request.URL.path isEqual:@"/v1/tracks"]) return @{@"items":result};
            if ([provider isEqual:@"amazon"] && [request.URL.path isEqual:@"/v2/dl/amazeamazeamaze"])
                return @{@"_amazonAudioResults":result};
            if ([identifier isEqual:@"builtin-amazon"]) result=[result firstObject];
        }
        return [result isKindOfClass:NSDictionary.class] ? result : nil;
    };
}
static SGAddonTransfer *fetch(NSURL *url, NSString *path, NSString *identifier, uint64_t generation, NSDictionary *resume) {
    return fetchBounded(url,path,identifier,generation,resume,nil,path ? (sg_prefix ? 2*1024*1024 : 128*1024*1024) : 1024*1024,
                        path ? @"audio/*,application/octet-stream" : @"application/json",
                        path && !sg_prefix && (sg_background || sg_progressiveReady!=nil));
}

// Called by the serial addon worker. Old requests and background preparation must
// never replace the foreground track's display or its post-download alignment stage.
static void reportPreparation(uint64_t generation, SGAddonPreparationState stage, NSString *status) {
    if (sg_background || sg_progressiveOffered || workerState().comparingQuality) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation==atomic_load(&sg_generation)) SGAddonSetPreparationStage(stage,status);
    });
}
static BOOL prepareSegmentsWithinDeadline(NSDictionary *stream, NSString *path, NSString *identifier, uint64_t generation) {
    if (sg_prefix) { sg_failure=@"분할 스트림은 Wi-Fi 또는 전체 사전 준비가 허용된 연결에서 준비합니다"; return NO; }
    NSString *transport=SGAddonStreamTransport(stream);
    NSURL *url=[NSURL URLWithString:stream[@"url"]];
    CFAbsoluteTime deadline=CFAbsoluteTimeGetCurrent()+120;
    BOOL (^cancelled)(void)=^BOOL { return superseded(generation) || CFAbsoluteTimeGetCurrent()>deadline ||
        (sg_requestDeadline>0 && CFAbsoluteTimeGetCurrent()>sg_requestDeadline); };
    NSDictionary *plan=nil;
    if ([stream[@"manifestText"] isKindOfClass:NSString.class])
        plan=SGAddonSegmentPlan([stream[@"manifestText"] dataUsingEncoding:NSUTF8StringEncoding],url,transport);
    NSMutableSet *visited=[NSMutableSet set];
    for (NSUInteger depth=0;!stream[@"manifestText"] && depth<4 && !cancelled();depth++) {
        if ([visited containsObject:url]) break; [visited addObject:url];
        sg_requestStage=@"분할 음원 목록 조회";
        SGAddonTransfer *response=fetchBounded(url,nil,identifier,generation,nil,nil,1024*1024,
            @"application/vnd.apple.mpegurl,application/x-mpegURL,application/dash+xml",NO);
        if (!response) return NO;
        plan=SGAddonSegmentPlan(response.body,response.responseURL ?: url,transport);
        if (!plan[@"playlist"]) break;
        url=plan[@"playlist"]; plan=nil;
    }
    NSArray *parts=plan[@"parts"];
    if (!parts.count || cancelled()) { sg_failure=sg_failure ?: @"지원하지 않는 HLS/DASH 목록입니다. 완성된 비암호화 오디오 목록이 필요합니다"; return NO; }
    NSString *assembled=[path stringByAppendingString:@".segments.mp4"], *piece=[path stringByAppendingString:@".part"];
    NSFileManager *files=NSFileManager.defaultManager;
    [files createFileAtPath:assembled contents:nil attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication}];
    NSFileHandle *writer=[NSFileHandle fileHandleForWritingAtPath:assembled];
    BOOL ok=writer!=nil;
    NSUInteger bytes=0;
    for (NSDictionary *p in parts) {
        if (!ok || cancelled() || bytes>=128*1024*1024) { ok=NO; break; }
        sg_requestStage=@"분할 음원 데이터 다운로드";
        SGAddonTransfer *download=fetchBounded(p[@"url"],piece,identifier,generation,nil,p[@"range"],128*1024*1024-bytes,@"audio/*,video/mp4,application/octet-stream",NO);
        if (!download) { ok=NO; break; }
        NSFileHandle *reader=[NSFileHandle fileHandleForReadingAtPath:piece];
        if (!reader) { ok=NO; break; }
        NSUInteger copied=0;
        while (!cancelled()) {
            NSError *error=nil;
            NSData *data=[reader readDataUpToLength:64*1024 error:&error];
            if (error) { ok=NO; break; }
            if (!data.length) break;
            if (![writer writeData:data error:&error]) { ok=NO; break; }
            copied+=data.length;
        }
        [reader closeFile];
        if (copied!=download.received || cancelled()) ok=NO;
        bytes+=copied;
        [files removeItemAtPath:piece error:NULL];
    }
    [writer closeFile];
    if (ok && !cancelled()) {
        reportPreparation(generation,SGAddonPreparationDecoding,@"분할 음원 디코딩 및 파일 형식 확인 중");
        // Prefer the ordinary decoder when it understands the complete assembled file.
        if (parts.count==1 && SGMeasureLosslessFile(assembled,[plan[@"duration"] doubleValue])) {
            [files removeItemAtPath:path error:NULL]; ok=[files moveItemAtPath:assembled toPath:path error:NULL];
        } else ok=SGDecodeSegmentedLossless(assembled,path,cancelled);
    } else ok=NO;
    [files removeItemAtPath:piece error:NULL]; [files removeItemAtPath:assembled error:NULL];
    if (!ok) { [files removeItemAtPath:path error:NULL]; sg_failure=sg_failure ?: @"분할 음원이 지원되는 스테레오 무손실 코덱이 아니거나 완전히 준비되지 않았습니다"; }
    return ok;
}
static BOOL prepareSegments(NSDictionary *stream, NSString *path, NSString *identifier, uint64_t generation) {
    double previous=sg_requestDeadline;
    sg_requestDeadline=previous>0 ? MIN(previous,CFAbsoluteTimeGetCurrent()+120) : CFAbsoluteTimeGetCurrent()+120;
    @try { return prepareSegmentsWithinDeadline(stream,path,identifier,generation); }
    @finally { sg_requestDeadline=previous; }
}
static NSDictionary *json(NSURL *url, NSString *identifier, uint64_t generation) {
    if (!url || superseded(generation)) return nil;
    initialize();
    // URLs can contain private source parameters: memory only, never diagnostics.
    NSString *key = [identifier stringByAppendingFormat:@"|%@", url.absoluteString];
    NSDictionary *cached; @synchronized(cacheLock()) { cached=sg_jsonCache[key]; }
    double now = NSDate.date.timeIntervalSince1970;
    if ([cached[@"until"] doubleValue] > now) {
        SGAddonDiagnostic(identifier,sg_requestStage ?: @"소스 요청",@"유효한 메모리 응답 재사용",nil); return cached[@"value"];
    }
    @synchronized(cacheLock()) { [sg_jsonCache removeObjectForKey:key]; }
    SGAddonTransfer *response = fetch(url, nil, identifier, generation, nil);
    id value = response ? [NSJSONSerialization JSONObjectWithData:response.body options:0 error:NULL] : nil;
    if (![value isKindOfClass:NSDictionary.class]) {
        if (response) SGAddonDiagnostic(identifier,sg_requestStage ?: @"소스 요청",@"서버 응답이 지원되는 JSON 객체가 아님",nil);
        return nil;
    }
    double until = now + 30;
    if ([value[@"expiresAt"] respondsToSelector:@selector(doubleValue)]) until = MIN(until, [value[@"expiresAt"] doubleValue] - 1);
    if (until > NSDate.date.timeIntervalSince1970) {
        @synchronized(cacheLock()) {
        for (NSString *old in sg_jsonCache.allKeys) if ([sg_jsonCache[old][@"until"] doubleValue] <= now) [sg_jsonCache removeObjectForKey:old];
        if (sg_jsonCache.count >= 64) [sg_jsonCache removeAllObjects];
        sg_jsonCache[key] = @{@"value":value, @"until":@(until)};
        }
    }
    return value;
}
typedef NS_ENUM(NSUInteger, SGHostedLookupKind) {
    SGHostedLookupSearch, SGHostedLookupISRC, SGHostedLookupStream, SGHostedLookupAlbum,
};
static NSDictionary *hostedLookup(NSDictionary *source, NSString *value, SGHostedLookupKind kind, uint64_t generation) {
    initialize();
    if (superseded(generation) || !sourcePermitted(source[@"id"]) || !SGHostedVerified(source[@"builtin"])) return nil;
    NSString *key=[NSString stringWithFormat:@"%@|hosted-%lu|%@",source[@"id"],(unsigned long)kind,value];
    NSDictionary *cached; @synchronized(cacheLock()) {cached=sg_jsonCache[key];} double now=NSDate.date.timeIntervalSince1970;
    if ([cached[@"until"] doubleValue]>now) return cached[@"value"];
    NSString *provider=source[@"builtin"];
    if (SGHostedServerWaiting(provider)) {
        sg_failure=@"내장 소스 서버가 지정한 재시도 대기 중입니다.";
        return nil;
    }
    NSString *error=nil;
    SGHostedRequest request=hostedRequest(source[@"id"],provider,generation);
    NSDictionary *result=nil;
    switch (kind) {
        case SGHostedLookupSearch: result=SGHostedSearch(provider,value,request,&error); break;
        case SGHostedLookupISRC: result=SGHostedSearchByISRC(provider,value,request,&error); break;
        case SGHostedLookupStream: result=SGHostedStream(provider,value,request,&error); break;
        case SGHostedLookupAlbum: result=SGHostedAmazonAlbum(value,request,&error); break;
    }
    if (error) {
        sg_failure=error;
        if (kind==SGHostedLookupStream && [provider isEqual:@"amazon"] && !superseded(generation))
            SGAddonDiagnostic(source[@"id"],@"음원 주소 조회",error,nil);
    }
    if (result && !superseded(generation)) {
        @synchronized(cacheLock()) {
        if (sg_jsonCache.count>=64) [sg_jsonCache removeAllObjects];
        sg_jsonCache[key]=@{@"value":result,@"until":@(now+30)};
        }
    }
    return result;
}
static void rememberSourceInfo(NSDictionary *source, NSDictionary *manifest) {
    if ([manifest[@"name"] isKindOfClass:NSString.class]) SGAddonDiagnosticsNameSource(source[@"id"],manifest[@"name"]);
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"name", @"description", @"version"]) {
        id value = manifest[key];
        if ([value isKindOfClass:NSString.class]) info[key] = [value substringToIndex:MIN([value length], [key isEqual:@"description"] ? 1000 : 160)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray *sources = [SGAddonSources() mutableCopy];
        for (NSUInteger i = 0; i < sources.count; i++) {
            NSDictionary *current = sources[i];
            if (![current[@"id"] isEqual:source[@"id"]] || ![current[@"url"] isEqual:source[@"url"]]) continue;
            NSMutableDictionary *updated = [current mutableCopy]; [updated addEntriesFromDictionary:info];
            if (![updated isEqual:current]) { sources[i] = updated; save(sources); }
            break;
        }
    });
}
static NSDictionary *manifest(NSDictionary *source, uint64_t generation) {
    initialize();
    if (SGHostedProvider(source[@"builtin"])) {
        if (!SGHostedVerified(source[@"builtin"])) { sg_failure=@"내장 소스 웹 인증이 필요하거나 만료되었습니다. 소스 목록에서 인증하세요."; return nil; }
        return @{@"name":source[@"name"] ?: source[@"builtin"]};
    }
    NSString *identifier = source[@"id"];
    NSDictionary *cached; @synchronized(cacheLock()) {cached=sg_manifests[identifier];}
    if ([cached[@"until"] doubleValue] > NSDate.date.timeIntervalSince1970) return cached[@"value"];
    sg_requestStage=@"소스 정보 조회";
    NSDictionary *value = json(SGAddonEndpoint(SGAddonBaseURL(source[@"url"]), @[@"manifest.json"], @{}), identifier, generation);
    if (!value) return nil;
    rememberSourceInfo(source, value);
    if (!SGAddonManifestSupported(value)) {
        SGAddonDiagnostic(identifier,@"소스 정보 조회",@"지원하지 않는 소스 정보",nil);
        sg_failure = @"지원하지 않는 manifest입니다.";
        return nil;
    }
    double now = NSDate.date.timeIntervalSince1970, until = now + 600;
    if ([value[@"expiresAt"] respondsToSelector:@selector(doubleValue)]) until = MIN(until, [value[@"expiresAt"] doubleValue] - 1);
    if (until <= now) { sg_failure = @"소스 정보가 만료되었습니다. 개인 manifest 링크를 갱신해 주세요"; return nil; }
    @synchronized(cacheLock()) {sg_manifests[identifier] = @{@"value": value, @"until": @(until)};}
    return value;
}
void SGAddonRefreshSourceInfo(NSString *identifier, void (^completion)(NSString *)) {
    NSDictionary *selected = nil;
    for (NSDictionary *source in SGAddonSources()) if ([source[@"id"] isEqual:identifier]) { selected = source; break; }
    if (!selected) { if (completion) completion(@"소스를 찾을 수 없습니다."); return; }
    uint64_t generation = atomic_load(&sg_generation);
    dispatch_async(worker(), ^{
        sg_manualSourceCheck=YES;
        @try {
        sg_failure = nil;
        invalidateSourceLookups(identifier);
        NSDictionary *value = manifest(selected, generation);
        NSString *error = value ? nil : (sg_failure ?: @"소스 정보를 불러오지 못했습니다.");
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(error); });
        } @finally { sg_manualSourceCheck=NO; }
    });
}
void SGAddonTestSource(NSString *identifier, void (^completion)(NSString *)) {
    NSArray *sources = SGAddonSources();
    uint64_t generation = atomic_load(&sg_generation);
    dispatch_async(worker(), ^{
        sg_manualSourceCheck=YES;
        @try {
        initialize();
        invalidateSourceLookups(identifier);
        sg_failure = nil;
        BOOL ok = NO;
        for (NSDictionary *source in sources) if ([source[@"id"] isEqual:identifier]) {
            NSDictionary *m = manifest(source, generation);
            if (m) {
                sg_requestStage=@"연결 검사 검색";
                NSMutableDictionary *params = [SGAddonParameters(m) mutableCopy]; params[@"q"] = @"music";
                NSDictionary *response = SGHostedProvider(source[@"builtin"]) ? hostedLookup(source,@"music",SGHostedLookupSearch,generation) : json(SGAddonEndpoint(SGAddonBaseURL(source[@"url"]), @[@"search"], params), identifier, generation);
                ok = [response[@"tracks"] isKindOfClass:NSArray.class];
            }
            break;
        }
        NSString *failure = sg_failure ?: @"지원하지 않는 manifest 또는 검색 응답";
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ok ? @"manifest 및 검색 요청에 성공했습니다. 실제 재생에는 음원 매칭, 디코딩, 정렬도 성공해야 합니다." : failure); });
        } @finally { sg_manualSourceCheck=NO; }
    });
}
NSDictionary *SGMeasureLosslessFile(NSString *path, double expected) {
    ExtAudioFileRef file = NULL;
    OSStatus opening=ExtAudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], &file);
    if (opening) {
        NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
        SGAddonDiagnostic(SGAddonDiagnosticSourceForFile(path),@"다운로드 파일 검사",@"디코더가 받은 파일을 열지 못함",
            @{@"errorCode":@(opening),@"errorDomain":NSOSStatusErrorDomain,@"fileExists":@(attributes!=nil),
              @"fileBytes":@(attributes.fileSize)});
        return nil;
    }
    AudioStreamBasicDescription format = {0};
    UInt32 size = sizeof format;
    OSStatus status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &format);
    SInt64 frames = 0;
    size = sizeof frames;
    status |= ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileLengthFrames, &size, &frames);
    BOOL supported = SGSourceFileSupported(file, format);
    ExtAudioFileDispose(file);
    BOOL flac = format.mFormatID == kAudioFormatFLAC, alac = format.mFormatID == kAudioFormatAppleLossless;
    double seconds = format.mSampleRate > 0 ? frames / format.mSampleRate : 0;
    if (status || !supported || !isfinite(seconds) || seconds <= 0 || (expected > 0 && fabs(seconds - expected) > 30)) {
        SGAddonDiagnostic(SGAddonDiagnosticSourceForFile(path),@"다운로드 파일 검사",@"형식·채널·재생 길이 검사 실패",
            @{@"errorCode":@(status),@"errorDomain":NSOSStatusErrorDomain}); return nil;
    }
    SGAddonDiagnostic(SGAddonDiagnosticSourceForFile(path),@"다운로드 파일 검사",@"무손실 파일 형식 확인 완료",nil);
    UInt32 bits = format.mBitsPerChannel;
    if (!bits && alac && format.mFormatFlags >= 1 && format.mFormatFlags <= 4) {
        const UInt32 depths[] = {0, 16, 20, 24, 32}; bits = depths[format.mFormatFlags];
    }
    if (flac && !bits) {
        NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
        NSData *header = [handle readDataOfLength:42]; [handle closeFile];
        const uint8_t *b = header.bytes;
        if (header.length >= 42 && !memcmp(b, "fLaC", 4) && (b[4] & 0x7f) == 0) {
            uint64_t fields = 0; for (int i = 18; i < 26; i++) fields = (fields << 8) | b[i];
            bits = (UInt32)((fields >> 36) & 31) + 1;
        }
    }
    return @{@"codec": SGSourceFileCodec(format), @"rate": @(format.mSampleRate), @"bits": @(bits),
             @"channels": @(format.mChannelsPerFrame), @"duration": @(seconds),
             @"averageKbps": @([NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL].fileSize * 8.0 / seconds / 1000)};
}
static NSDictionary *resolveSource(NSDictionary *source, NSString *title, NSString *artist, double duration, uint64_t generation) {
    if (superseded(generation) || !sourcePermitted(source[@"id"])) return nil;
    NSDictionary *m = manifest(source, generation);
    if (!m) return nil;
    SGAddonDiagnostic(source[@"id"],sg_background ? @"사전 준비" : @"현재 곡 준비",@"일치하는 녹음 검색 시작",nil);
    NSURL *base = SGAddonBaseURL(source[@"url"]);
    NSString *provider=source[@"builtin"];
    BOOL builtin=SGHostedProvider(provider);
    NSDictionary *candidate=nil;
    if ([provider isEqual:@"amazon"]) {
        NSString *previousFailure=sg_failure;
        sg_failure=nil;
        candidate=SGHostedAmazonCandidate(title,artist,duration,workerState().spotifyMetadata,
            ^NSDictionary *(NSString *value, BOOL albumDetails) {
                return hostedLookup(source,value,albumDetails ? SGHostedLookupAlbum : SGHostedLookupSearch,generation);
            },^(NSString *stage) {
                sg_requestStage=stage;
                SGAddonDiagnostic(source[@"id"],stage,@"검색 시작",nil);
            });
        if (!candidate) {
            if (!superseded(generation)) {
                sg_failure=sg_failure ?: @"Amazon Music 검색에서 일치하는 녹음을 찾지 못했습니다";
                SGAddonDiagnostic(source[@"id"],sg_requestStage,sg_failure,nil);
            }
            return nil;
        }
        sg_failure=previousFailure;
    } else if (builtin) {
        sg_requestStage=@"ISRC 검색";
        NSString *(^readISRC)(void)=workerState().spotifyISRC;
        NSString *expectedISRC=readISRC ? readISRC() : nil;
        if (superseded(generation)) return nil;
        if (!expectedISRC.length) {
            sg_failure=@"Spotify 곡의 ISRC를 확인하지 못했습니다";
            SGAddonDiagnostic(source[@"id"],sg_requestStage,sg_failure,nil);
            return nil;
        }
        NSDictionary *lookup=hostedLookup(source,expectedISRC,SGHostedLookupISRC,generation);
        if (!lookup || superseded(generation)) return nil;
        for (NSDictionary *row in lookup[@"tracks"]) {
            if ([SGHapticISRC(row[@"isrc"]) isEqual:expectedISRC]) { candidate=row; break; }
        }
        if (!candidate) {
            sg_failure=@"검색 결과에 ISRC가 일치하는 녹음이 없습니다";
            SGAddonDiagnostic(source[@"id"],sg_requestStage,sg_failure,nil);
            return nil;
        }
    } else {
        sg_requestStage=@"곡 검색";
        NSMutableDictionary *params=[SGAddonParameters(m) mutableCopy];
        params[@"q"]=[NSString stringWithFormat:@"%@ %@",title,artist];
        NSDictionary *search=json(SGAddonEndpoint(base,@[@"search"],params),source[@"id"],generation);
        id rows=search[@"tracks"];
        if (![rows isKindOfClass:NSArray.class] || superseded(generation)) return nil;
        for (id row in rows) {
            if ([row isKindOfClass:NSDictionary.class] && SGAddonTrackMatches(row,title,artist,duration)) { candidate=row; break; }
        }
        if (!candidate) {
            sg_failure=@"검색에 응답했지만 제목, 아티스트, 길이가 일치하는 녹음이 없습니다";
            SGAddonDiagnostic(source[@"id"],sg_requestStage,sg_failure,nil);
            return nil;
        }
    }
    NSDictionary *stream = nil;
    sg_requestStage=@"음원 주소 조회";
    // BitChord resolves /stream first; a row URL is only a fallback.
    if ([candidate[@"id"] isKindOfClass:NSString.class] && [candidate[@"id"] length])
        stream = builtin ? hostedLookup(source,candidate[@"id"],SGHostedLookupStream,generation) : json(SGAddonEndpoint(base, @[@"stream", candidate[@"id"]], SGAddonParameters(m)), source[@"id"], generation);
    if (![stream[@"url"] isKindOfClass:NSString.class] && [candidate[@"streamURL"] isKindOfClass:NSString.class]) {
        NSMutableDictionary *fallback = [candidate mutableCopy];
        fallback[@"url"] = candidate[@"streamURL"]; stream = fallback;
    }
    if (!stream || !SGAddonStreamSupported(stream)) { if (stream) SGAddonDiagnostic(source[@"id"],@"음원 주소 조회",@"지원하지 않는 코덱·암호화·스트림 형식",nil); if (stream) sg_failure = @"지원하지 않는 스트림입니다. 비암호화 스테레오 FLAC/ALAC/PCM이 필요하며 MP3/AAC/Atmos/DRM은 지원하지 않습니다"; return nil; }
    // As in BitChord, resolved rendition metadata wins over catalogue hints.
    id expiry = stream[@"expiresAt"];
    if ([expiry respondsToSelector:@selector(doubleValue)] && [expiry doubleValue] <= NSDate.date.timeIntervalSince1970) {
        SGAddonDiagnostic(source[@"id"],@"음원 주소 조회",@"서버가 반환한 음원 주소의 유효기간이 지남",nil);
        sg_failure = @"음원 URL이 만료되었습니다. 소스를 갱신하고 다시 시도하세요"; return nil;
    }
    if (superseded(generation) || !sourcePermitted(source[@"id"])) return nil;
    return @{@"source":source,@"manifest":m,@"stream":stream};
}
static NSDictionary *prepareSequential(NSString *uri, NSString *title, NSString *artist, double duration, NSArray *sources, uint64_t generation, NSDictionary *prefixEntry, NSDictionary *provided) {
        sg_progressiveOffered=NO;
        sg_lastMediaURL = sg_lastMediaETag = nil;
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:@"vitrine-addons"];
        [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        static dispatch_once_t cleanup;
        dispatch_once(&cleanup, ^{
            for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL])
                [NSFileManager.defaultManager removeItemAtPath:[directory stringByAppendingPathComponent:name] error:NULL];
        });
        // One transient file per attempt, never an offline library or playlist prefetch.
        NSString *path = [directory stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".audio"]];
        sg_failure = nil;
        NSDictionary *measured = nil;
        for (NSDictionary *source in sources) {
            if (superseded(generation)) break;
            if (!sourcePermitted(source[@"id"])) continue;
            reportPreparation(generation,SGAddonPreparationSearching,@"애드온 소스 및 일치하는 음원 조회 중");
            NSDictionary *resolved=provided ?: resolveSource(source,title,artist,duration,generation);
            if (!resolved) continue;
            NSDictionary *m=resolved[@"manifest"], *stream=resolved[@"stream"];
            BOOL builtin=SGHostedProvider(source[@"builtin"]);
            NSString *transport=SGAddonStreamTransport(stream);
            SGAddonDiagnosticsBindFile(path,source[@"id"]);
            sg_progressiveName=[m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"Addon";
            BOOL transform=builtin && [stream[@"hostedTransform"] isKindOfClass:NSString.class];
            if (transform && sg_prefix) { sg_failure=@"이 음원은 암호화·컨테이너 처리를 위해 전체 다운로드가 필요합니다."; continue; }
            sg_requestStage=@"음원 다운로드";
            reportPreparation(generation,SGAddonPreparationDownloading,@"무손실 음원 다운로드 중");
            BOOL streamingDeezer=transform && [stream[@"hostedTransform"] isEqual:@"deezer"];
            workerState().mediaTransform=streamingDeezer ? stream : nil;
            SGAddonTransfer *download = transport ? nil : transform ? fetchBounded([NSURL URLWithString:stream[@"url"]],path,source[@"id"],generation,nil,nil,128*1024*1024,@"audio/*,application/octet-stream",streamingDeezer) : fetch([NSURL URLWithString:stream[@"url"]], path, source[@"id"], generation, sg_prefix ? nil : prefixEntry);
            workerState().mediaTransform=nil;
            if (transport && prepareSegments(stream,path,source[@"id"],generation)) measured=SGMeasureLosslessFile(path,duration);
            else if (download) {
                if (transform && !streamingDeezer) {
                    reportPreparation(generation,SGAddonPreparationDecoding,@"내장 소스의 무손실 음원 변환 및 검증 중");
                    NSString *error=nil;
                    if (!SGHostedPrepareMedia(stream,path,^BOOL { return superseded(generation) || !sourcePermitted(source[@"id"]) ||
                        (sg_requestDeadline>0 && CFAbsoluteTimeGetCurrent()>sg_requestDeadline); },&error)) {
                        sg_failure=error ?: @"내장 소스 음원 변환을 완료하지 못했습니다.";
                        [NSFileManager.defaultManager removeItemAtPath:path error:NULL]; continue;
                    }
                }
                sg_lastMediaURL = stream[@"url"]; sg_lastMediaETag = download.entityTag;
                if (sg_prefix) {
                    // Prefixes warm a bounded HTTP/file cache only. They are never submitted to the decoder.
                    measured = @{@"trackURI":uri, @"partial":@YES};
                } else {
                    reportPreparation(generation,SGAddonPreparationDecoding,@"다운로드 완료 · 디코더에서 파일 형식 확인 중");
                    measured = SGMeasureLosslessFile(path, duration);
                }
            }
            if (measured) {
                NSMutableDictionary *info = [measured mutableCopy];
                info[@"trackURI"] = uri; info[@"sourceID"]=source[@"id"]; info[@"sourceName"] = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"Addon";
                NSMutableDictionary *declared = [NSMutableDictionary dictionary];
                for (NSString *key in @[@"codec", @"sampleRate", @"bitDepth", @"bitrate"]) {
                    id value = stream[key];
                    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) {
                        if ([key isEqualToString:@"sampleRate"] && [value doubleValue]>0 && [value doubleValue]<1000) value = @([value doubleValue]*1000);
                        declared[key] = value;
                    }
                }
                info[@"declared"] = declared; measured = info; break;
            }
            sg_failure = sg_failure ?: @"받은 음원이 일치하는 스테레오 FLAC/ALAC 또는 WAV/AIFF(무압축 PCM) 파일이 아닙니다";
            [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
            // A path already owned by the coordinator cannot be replaced under its active decoder.
            if (sg_progressiveOffered) break;
        }
        if (!measured || generation != atomic_load(&sg_generation)) { [NSFileManager.defaultManager removeItemAtPath:path error:NULL]; path = nil; }
        return path ? @{@"path":path, @"info":measured, @"made":@(CFAbsoluteTimeGetCurrent()), @"url":sg_lastMediaURL ?: @"", @"etag":sg_lastMediaETag ?: @""} : nil;
}

static NSDictionary *prepareTrack(NSString *uri, NSString *title, NSString *artist, double duration, NSArray *sources, uint64_t generation, NSDictionary *prefixEntry) {
    // Prefix-only warmups retain their byte budget. They cannot measure a complete file's quality.
    if (!SGFlag(SGKeyAddonParallelQuality,NO) || sg_prefix || sources.count<2)
        return prepareSequential(uri,title,artist,duration,sources,generation,prefixEntry,nil);
    SGAddonWorkerState *parent=workerState();
    BOOL oldComparing=parent.comparingQuality;
    void (^oldReady)(NSString *,NSDictionary *)=parent.progressiveReady;
    parent.comparingQuality=YES; parent.progressiveReady=nil;
    NSMutableArray<SGAddonQualityTransfer *> *transfers=[NSMutableArray array];
    double comparisonEnd=CFAbsoluteTimeGetCurrent()+10;
    double deadline=parent.deadline>0 ? MIN(parent.deadline,comparisonEnd) : comparisonEnd;
    BOOL background=parent.background;
    uint64_t plan=parent.activePlan;
    NSString *(^readISRC)(void)=parent.spotifyISRC;
    NSDictionary *spotifyMetadata=parent.spotifyMetadata;
    NSMutableArray *failures=[NSMutableArray array];
    NSMutableArray *unique=[NSMutableArray array]; NSMutableSet *ids=[NSMutableSet set];
    for (NSDictionary *source in sources) {
        NSString *identifier=source[@"id"];
        if (!identifier.length || [ids containsObject:identifier]) continue;
        [ids addObject:identifier]; [unique addObject:source]; if(unique.count==8)break;
    }
    SGAddonDiagnostic(nil,@"동시 조회",@"활성 소스 조회 시작 · 실제 파일 검증 후 품질 선택",nil);
    reportPreparation(generation,SGAddonPreparationSearching,@"소스 동시 조회 · 검증된 고음질 음원 비교 중");
    NSDictionary *best=nil;
    @try {
        best=SGAddonRaceSources(unique,^NSDictionary *(NSDictionary *source, BOOL (^stop)(void)) {
            SGAddonWorkerState *local=[SGAddonWorkerState new];
            local.background=background; local.activePlan=plan; local.deadline=deadline;
            local.comparingQuality=YES; local.cancelled=stop; local.spotifyISRC=readISRC;
            local.spotifyMetadata=spotifyMetadata;
            NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
            id previous=thread[sourceWorkerKey]; thread[sourceWorkerKey]=local;
            NSDictionary *result=nil;
            NSString *previousTrack = SGAddonDiagnosticSetTrack(uri);
            @try { result=resolveSource(source,title,artist,duration,generation); }
            @finally {
                SGAddonDiagnosticSetTrack(previousTrack);
                if(local.failure) @synchronized(failures) {if(failures.count<8)[failures addObject:local.failure];}
                if(previous)thread[sourceWorkerKey]=previous;else[thread removeObjectForKey:sourceWorkerKey];
            }
            return result;
        },^NSDictionary *(NSDictionary *resolved, BOOL (^raceStop)(void), dispatch_block_t receivedMedia) {
            SGAddonQualityTransfer *pending=[SGAddonQualityTransfer new];
            @synchronized(transfers) {[transfers addObject:pending];}
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @autoreleasepool {
                SGAddonWorkerState *local=[SGAddonWorkerState new];
                local.background=background; local.activePlan=plan;
                local.deadline=CFAbsoluteTimeGetCurrent()+120;
                local.progressiveDuration=duration; local.comparingQuality=YES; local.receivedMedia=receivedMedia;
                __weak SGAddonWorkerState *weakLocal=local;
                // After a probe, the comparator owns the decision. Its global stop must not cancel the winner.
                local.cancelled=^BOOL { return pending.rejected || (!weakLocal.progressiveOffered && raceStop()); };
                NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
                id previous=thread[sourceWorkerKey]; thread[sourceWorkerKey]=local;
                local.progressiveReady=^(NSString *path,NSDictionary *measurement) {
                    NSMutableDictionary *info=[measurement mutableCopy];
                    info[@"trackURI"]=uri; info[@"sourceID"]=resolved[@"source"][@"id"];
                    info[@"sourceName"]=weakLocal.progressiveName ?: @"Addon";
                    pending.candidate=@{@"path":path,@"info":info,@"qualityTransfer":pending};
                    dispatch_semaphore_signal(pending.available);
                    // Keep the same URLSession/file. The delegate may keep receiving bytes here.
                    dispatch_semaphore_wait(pending.decision,DISPATCH_TIME_FOREVER);
                    // The comparison budget ends at selection, not at completion of this download.
                    weakLocal.deadline=0;
                };
                NSString *previousTrack = SGAddonDiagnosticSetTrack(uri);
                @try {
                    pending.result=prepareSequential(uri,title,artist,duration,@[resolved[@"source"]],generation,prefixEntry,resolved);
                    pending.failure=local.failure;
                    if (!pending.candidate) {
                        pending.candidate=pending.result;
                        dispatch_semaphore_signal(pending.available);
                    }
                    if (pending.rejected) discard(pending.result);
                } @finally {
                    SGAddonDiagnosticSetTrack(previousTrack);
                    // Break the worker-state/block retain cycle before returning this pool thread.
                    local.progressiveReady=nil; local.cancelled=nil;
                    if(previous)thread[sourceWorkerKey]=previous;else[thread removeObjectForKey:sourceWorkerKey];
                    dispatch_semaphore_signal(pending.finished);
                }
            }});
            dispatch_semaphore_wait(pending.available,DISPATCH_TIME_FOREVER);
            return pending.candidate;
        },deadline,^BOOL {
            // Explicit parent snapshots: a child invoking stop() must not recursively read its own stop block.
            return generation!=atomic_load(&sg_generation) ||
                (background && !keepingInflight(generation) && (plan!=atomic_load(&sg_prefetchGeneration) || atomic_load(&sg_foregroundPending)>0));
        },^(NSDictionary *entry){
            SGAddonQualityTransfer *pending=entry[@"qualityTransfer"];
            if (pending) { pending.rejected=YES; dispatch_semaphore_signal(pending.decision); }
            else discard(entry);
        });
        if (generation!=atomic_load(&sg_generation) ||
            (background && !keepingInflight(generation) && (plan!=atomic_load(&sg_prefetchGeneration) || atomic_load(&sg_foregroundPending)>0))) {
            SGAddonQualityTransfer *pending=best[@"qualityTransfer"];
            if(pending) {pending.rejected=YES;dispatch_semaphore_signal(pending.decision);}
            else discard(best);
            best=nil;
        }
        SGAddonQualityTransfer *selected=best[@"qualityTransfer"];
        if (selected) {
            void (^publish)(NSString *,NSDictionary *)=oldReady;
            if (!publish && background && keepingInflight(generation)) {
                @synchronized(handoffLock()) {publish=[sg_inflightReady copy];}
            }
            parent.progressiveName=best[@"info"][@"sourceName"];
            if (publish) publish(best[@"path"],best[@"info"]);
            SGAddonDiagnostic(best[@"info"][@"sourceID"],@"동시 조회",@"부분 파일의 디코더 형식 확인 · 선택한 다운로드 계속",nil);
            dispatch_semaphore_signal(selected.decision);
        }
        // All candidates are either complete or explicitly cancelled; no worker/file may outlive its owner.
        for (SGAddonQualityTransfer *pending in transfers) {
            dispatch_semaphore_wait(pending.finished,DISPATCH_TIME_FOREVER);
            if(pending.failure) @synchronized(failures) {if(failures.count<8)[failures addObject:pending.failure];}
        }
        if (selected) {best=selected.result;parent.progressiveOffered=oldReady!=nil;}
        // Probe entries retain their transfer only while comparison is in progress.
        for (SGAddonQualityTransfer *pending in transfers) pending.candidate=nil;
        if(best) {
            SGAddonDiagnostic(best[@"info"][@"sourceID"],@"동시 조회",SGAddonMeasuredHiRes(best[@"info"]) ? @"고해상도 무손실 실측 확인 · 선택 완료" : @"검증된 후보 중 최고 품질 선택 완료",nil);
        } else if(!parent.failure) @synchronized(failures) { parent.failure=failures.firstObject ?: @"동시 조회에서 검증된 무손실 파일을 준비하지 못했습니다."; }
    } @finally {
        parent.comparingQuality=oldComparing; parent.progressiveReady=oldReady;
    }
    return best;
}

static NSDictionary *prepare(NSString *uri, NSString *title, NSString *artist, double duration, NSDictionary *spotifyMetadata,
                             NSArray *sources, uint64_t generation, NSDictionary *prefixEntry) {
    NSString *previous = SGAddonDiagnosticSetTrack(uri);
    SGAddonWorkerState *state=workerState();
    state.spotifyMetadata=spotifyMetadata;
    __block dispatch_block_t cancelISRC;
    __block NSString *isrc;
    BOOL lookupISRC=NO;
    for (NSDictionary *source in sources) {
        NSString *provider=source[@"builtin"];
        if (SGHostedProvider(provider) && ![provider isEqual:@"amazon"]) { lookupISRC=YES; break; }
    }
    if (lookupISRC && SGHapticIsTrackURI(uri) && !superseded(generation)) {
        dispatch_group_t metadata=dispatch_group_create();
        dispatch_group_enter(metadata);
        dispatch_time_t deadline=dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation!=atomic_load(&sg_generation)) { dispatch_group_leave(metadata); return; }
            cancelISRC=SGSpotifyISRCAllowConstrained(uri,1,NO,^(NSString *code, __unused BOOL answered) {
                isrc=code;
                dispatch_group_leave(metadata);
            });
        });
        state.spotifyISRC=^NSString *{
            return dispatch_group_wait(metadata,deadline)==0 ? isrc : nil;
        };
    }
    @try { return prepareTrack(uri, title, artist, duration, sources, generation, prefixEntry); }
    @finally {
        state.spotifyISRC=nil;
        state.spotifyMetadata=nil;
        if (lookupISRC) dispatch_async(dispatch_get_main_queue(), ^{ if (cancelISRC) cancelISRC(); });
        SGAddonDiagnosticSetTrack(previous);
    }
}

static void discard(NSDictionary *entry) {
    if (entry[@"path"]) [NSFileManager.defaultManager removeItemAtPath:entry[@"path"] error:NULL];
}
void SGAddonPrepare(NSString *uri, NSString *title, NSString *artist, double duration, NSDictionary *spotifyMetadata,
                    void (^completion)(NSString *)) {
    if (!SGFlag(SGKeyAddons, NO) || SGAddonPlaybackMode() == SGAddonPlaybackFast || !SGAddonEnabledSources().count) { completion(nil); return; }
    uint64_t generation = atomic_load(&sg_generation);
    NSArray *sources = SGAddonEnabledSources();
    BOOL lookup = SGAddonAllowsCurrentLookup();
    double wait = SGAddonPlaybackMode() == SGAddonPlaybackPrefer ? MAX(5, MIN(30, SGInt(SGKeyAddonWaitSeconds, 10))) : 0;
    atomic_fetch_add(&sg_foregroundPending, 1);
    sg_diagnosticPlaybackTrack = [uri copy];
    sg_status = @"일치하는 녹음 검색 중";
    sg_preparation = SGAddonPreparationSearching;
    __block BOOL delivered=NO;
    __block NSString *earlyPath=nil;
    void (^ready)(NSString *,NSDictionary *)=^(NSString *path, NSDictionary *measured) {
        if (delivered) return;
        delivered=YES; earlyPath=path;
        NSMutableDictionary *info=[measured mutableCopy]; info[@"trackURI"]=uri; info[@"sourceID"]=SGAddonDiagnosticSourceForFile(path) ?: @""; info[@"sourceName"]=sg_progressiveName ?: @"Addon";
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation!=atomic_load(&sg_generation)) { completion(nil); return; }
            sg_progressivePath=path; sg_media=info;
            sg_status=@"FLAC 다운로드 진행 중 · 받은 구간 디코딩 대기 중";
            sg_preparation=SGAddonPreparationDecoding;
            completion(path);
        });
    };
    @synchronized(handoffLock()) {
        if (lookup && sg_inflightPromoted && [sg_inflightURI isEqual:uri] && sg_inflightGeneration==generation)
            sg_inflightReady=[ready copy];
    }
    dispatch_async(worker(), ^{
        if (generation != atomic_load(&sg_generation)) { foregroundFinished(); dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); }); return; }
        NSDictionary *entry = sg_prepared[uri];
        sg_failure = nil;
        [sg_prepared removeObjectForKey:uri];
        NSDictionary *prefixEntry = [entry[@"info"][@"partial"] boolValue] ? entry : nil;
        if (prefixEntry) entry = nil;
        if (entry && CFAbsoluteTimeGetCurrent() - [entry[@"made"] doubleValue] > 600) {
            discard(entry); entry = nil;
        }
        sg_background = NO; sg_prefix = NO;
        sg_requestDeadline = wait > 0 ? CFAbsoluteTimeGetCurrent() + wait : 0;
        sg_progressiveDuration=duration;
        sg_progressiveReady=ready;
        if (!entry && lookup && !delivered) entry = prepare(uri, title, artist, duration, spotifyMetadata, sources, generation, prefixEntry);
        sg_progressiveReady=nil; sg_progressiveName=nil;
        discard(prefixEntry);
        sg_requestDeadline = 0;
        NSString *failure = sg_failure ?: (lookup ? @"검증된 파일이 없어 Spotify 오디오를 유지합니다" : @"재생 중 자동 전환이 꺼져 있습니다. 다음 곡을 계속 준비합니다");
        NSDictionary *result = entry;
        foregroundFinished();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (delivered) {
                if (generation==atomic_load(&sg_generation) && [sg_progressivePath isEqual:earlyPath]) {
                    if (result) {
                        sg_media=result[@"info"];
                        [NSNotificationCenter.defaultCenter postNotificationName:SGAddonDownloadFinishedNotification object:result[@"path"]];
                    }
                    else {
                        SGPlayerInvalidateSource(); SGLosslessStop(NO);
                        SGAddonFileDiagnostic(earlyPath,@"음원 다운로드",@"부분 파일의 후속 다운로드 실패 · 해당 파일 정렬 중단",nil);
                        [NSNotificationCenter.defaultCenter postNotificationName:SGAddonDownloadFailedNotification object:earlyPath];
                        sg_preparation=SGAddonPreparationUnavailable; sg_status=failure;
                    }
                } else if (result) discard(result);
                return;
            }
            if (generation == atomic_load(&sg_generation)) {
                sg_media = result[@"info"];
                sg_status = result ? @"파일 검증 완료 · 디코딩 대기 중" : failure;
                sg_preparation = result ? SGAddonPreparationDecoding : SGAddonPreparationUnavailable;
                SGAddonTrackDiagnostic(uri, result[@"info"][@"sourceID"], @"준비 결과", sg_status, nil);
                completion(result[@"path"]);
            } else { discard(result); completion(nil); }
        });
    });
}
void SGAddonUpdateUpcoming(NSArray<NSDictionary *> *tracks) {
    BOOL enabled=SGRedesignedUI() && SGFlag(SGKeyAddons,NO) && SGAddonPlaybackMode()==SGAddonPlaybackContinuous && SGFlag(SGKeyAddonPrefetchEnabled,YES);
    if (!enabled) tracks=@[];
    if (tracks.count > SGAddonPrefetchMaxTracks) tracks = [tracks subarrayWithRange:NSMakeRange(0, SGAddonPrefetchMaxTracks)];
    if ([tracks isEqual:sg_upcomingPlan]) return;
    if (!enabled) SGLosslessPrepareNext(nil,0);
    sg_upcomingPlan = [tracks copy];
    uint64_t plan = atomic_fetch_add(&sg_prefetchGeneration, 1) + 1;
    uint64_t generation = atomic_load(&sg_generation);
    NSArray *sources = SGAddonEnabledSources(), *upcoming = [tracks copy];
    NSString *currentURI=SGURIString(SGPlayerState().track.URI);
    AudioStreamBasicDescription client={0};
    double predecodeRate=SGPlayerMusicClientFormat(&client) ? client.mSampleRate : 0;
    dispatch_async(worker(), ^{
        if (plan != atomic_load(&sg_prefetchGeneration) || generation != atomic_load(&sg_generation) || atomic_load(&sg_foregroundPending)) return;
        if (!sg_prepared) sg_prepared = [NSMutableDictionary dictionary];
        if (!enabled) return;
        NSMutableSet *wanted = [NSMutableSet setWithArray:[upcoming valueForKey:@"uri"]];
        if (currentURI.length) [wanted addObject:currentURI];
        for (NSString *uri in sg_prepared.allKeys) if (![wanted containsObject:uri]) {
            discard(sg_prepared[uri]); [sg_prepared removeObjectForKey:uri];
        }
        BOOL wifi = NO;
        if (!upcoming.count || !networkAllowed(&wifi)) return;
        sg_background = YES; sg_activePlan = plan;
        NSUInteger index = 0;
        for (NSDictionary *track in upcoming) {
            if (plan != atomic_load(&sg_prefetchGeneration) || generation != atomic_load(&sg_generation) || atomic_load(&sg_foregroundPending)) break;
            BOOL whole = index++ == 0 && (wifi || SGFlag(SGKeyAddonPrefetchCellular, NO));
            NSString *uri = track[@"uri"];
            NSDictionary *cached = sg_prepared[uri];
            if (cached && CFAbsoluteTimeGetCurrent() - [cached[@"made"] doubleValue] < 600 && (!whole || ![cached[@"info"][@"partial"] boolValue])) {
                if (index==1 && ![cached[@"info"][@"partial"] boolValue])
                    SGLosslessPrepareNext(cached[@"path"],predecodeRate>0 ? predecodeRate : [cached[@"info"][@"rate"] doubleValue]);
                continue;
            }
            [sg_prepared removeObjectForKey:uri];
            if (index>1) {
                // Stagger farther source warm-ups; current playback always preempts.
                double readyAt=CFAbsoluteTimeGetCurrent()+.5;
                while (CFAbsoluteTimeGetCurrent()<readyAt && !superseded(generation)) [NSThread sleepForTimeInterval:.02];
                if (superseded(generation)) break;
            }
            sg_prefix = !whole;
            sg_requestDeadline = CFAbsoluteTimeGetCurrent() + 120;
            @synchronized(handoffLock()) {
                // Do not expose a job already invalidated before it starts.
                if (generation!=atomic_load(&sg_generation) || plan!=atomic_load(&sg_prefetchGeneration)) break;
                sg_inflightURI=[uri copy]; sg_inflightGeneration=generation;
                ++sg_inflightSerial; sg_inflightPromoted=NO; sg_inflightPending=NO; sg_inflightReady=nil;
            }
            sg_progressiveDuration=[track[@"duration"] doubleValue];
            NSDictionary *entry = prepare(uri, track[@"title"], track[@"artist"], [track[@"duration"] doubleValue], track[@"spotifyMetadata"], sources, generation, cached);
            discard(cached);
            BOOL promoted=NO;
            @synchronized(handoffLock()) {
                promoted=sg_inflightPromoted || sg_inflightPending;
                sg_inflightURI=nil; sg_inflightPromoted=NO; sg_inflightPending=NO; sg_inflightReady=nil;
            }
            if ((promoted || plan == atomic_load(&sg_prefetchGeneration)) && generation == atomic_load(&sg_generation) && entry) {
                sg_prepared[uri] = entry;
                if (!promoted && index==1 && ![entry[@"info"][@"partial"] boolValue])
                    SGLosslessPrepareNext(entry[@"path"],predecodeRate>0 ? predecodeRate : [entry[@"info"][@"rate"] doubleValue]);
            }
            else discard(entry);
            if (promoted) break;
        }
        sg_background = NO; sg_prefix = NO; sg_requestDeadline = 0;
        // Retry only a failed plan with a real cooldown. A successful/unchanged
        // queue does not repeatedly resolve and download every 60 seconds.
        double nextRetry = 0, now = NSDate.date.timeIntervalSince1970;
        for (NSDictionary *source in sources) {
            double until; @synchronized(cacheLock()) {until=[sg_quiet[source[@"id"]] doubleValue];}
            if (until > now && (!nextRetry || until < nextRetry)) nextRetry = until;
        }
        BOOL missing = NO;
        for (NSDictionary *track in upcoming) if (!sg_prepared[track[@"uri"]]) missing = YES;
        if (missing && nextRetry > now && !atomic_load(&sg_foregroundPending)) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MIN(3600, MAX(1, nextRetry - now)) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (plan != atomic_load(&sg_prefetchGeneration) || generation != atomic_load(&sg_generation) || atomic_load(&sg_foregroundPending)) return;
                sg_upcomingPlan = nil;
                SGAddonUpdateUpcoming(upcoming);
            });
        }
    });
}
