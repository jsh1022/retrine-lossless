#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <stdatomic.h>
#import <stdbool.h>
#import <stdio.h>
#import <string.h>

#import "AdBlock.h"
#import "OfflineCompanion.h"

static unsigned checks = 0;
static unsigned failures = 0;

static void check(BOOL condition, NSString *message) {
    checks++;
    if (!condition) {
        failures++;
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
    }
}

#ifdef SG_TEST_SHIM_DYLD

typedef void (*SGImageCallback)(const struct mach_header *, intptr_t);

static _Atomic uint32_t imageCountCalls = 0;
static _Atomic uint32_t callbackViolations = 0;
static _Atomic uint32_t registrationCount = 0;
static _Atomic uint32_t removeRegistrationCount = 0;
static _Atomic uint32_t syntheticReplayCount = 0;
static __thread bool inAddImageCallback = false;
static SGImageCallback registeredAddImageCallback = NULL;
static SGImageCallback registeredRemoveImageCallback = NULL;

static void recordViolation(const char *what) {
    if (inAddImageCallback) {
        atomic_fetch_add(&callbackViolations, 1);
        fprintf(stderr, "FAIL: forbidden call on dyld image callback stack: %s\n", what);
    }
}

static void providerCallGuard(const char *symbol) {
    recordViolation(symbol);
}

static void shimAddImageForwarder(const struct mach_header *header, intptr_t slide) {
    SGImageCallback cb = registeredAddImageCallback;
    if (!cb) return;
    bool previous = inAddImageCallback;
    inAddImageCallback = true;
    cb(header, slide);
    inAddImageCallback = previous;
}

static void shimRemoveImageForwarder(const struct mach_header *header, intptr_t slide) {
    SGImageCallback cb = registeredRemoveImageCallback;
    if (!cb) return;
    bool previous = inAddImageCallback;
    inAddImageCallback = true;
    cb(header, slide);
    inAddImageCallback = previous;
}

static const char *midScanLoadPath = NULL;
static _Atomic bool midScanTriggered = false;
static uint32_t activeScanCount = 0;

static void *midScanUnloadHandle = NULL;
static const char *midScanUnloadBasename = NULL;
static _Atomic bool midScanUnloadTriggered = false;
static char savedUnloadedName[4096];

static dispatch_semaphore_t concurrentScanEntered = nil;
static dispatch_semaphore_t concurrentCallbackDone = nil;
static _Atomic bool concurrentPauseTriggered = false;

static void shim_dyld_register_func_for_add_image(SGImageCallback cb) {
    atomic_fetch_add(&registrationCount, 1);
    registeredAddImageCallback = cb;
    // Mirror real dyld: invoke synchronously for already-loaded images before returning.
    uint32_t existing = _dyld_image_count();
    uint32_t replay = existing < 4 ? existing : 4;
    bool previous = inAddImageCallback;
    inAddImageCallback = true;
    for (uint32_t i = 0; i < replay; i++) {
        cb(_dyld_get_image_header(i), 0);
        atomic_fetch_add(&syntheticReplayCount, 1);
    }
    inAddImageCallback = previous;
    _dyld_register_func_for_add_image(shimAddImageForwarder);
}

static void shim_dyld_register_func_for_remove_image(SGImageCallback cb) {
    atomic_fetch_add(&removeRegistrationCount, 1);
    registeredRemoveImageCallback = cb;
    _dyld_register_func_for_remove_image(shimRemoveImageForwarder);
}

static uint32_t shim_dyld_image_count(void) {
    recordViolation("_dyld_image_count");
    atomic_fetch_add(&imageCountCalls, 1);
    uint32_t count = _dyld_image_count();
    activeScanCount = count;
    return count;
}

static const char *shim_dyld_get_image_name(uint32_t index) {
    recordViolation("_dyld_get_image_name");
    const char *name = _dyld_get_image_name(index);

    if (concurrentScanEntered && index == 0 && !atomic_exchange(&concurrentPauseTriggered, true)) {
        dispatch_semaphore_signal(concurrentScanEntered);
        if (dispatch_semaphore_wait(concurrentCallbackDone, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
            check(NO, @"concurrent add-image delivery timed out (possible loader-lock deadlock)");
        }
    }

    if (midScanUnloadHandle && midScanUnloadBasename && name) {
        const char *base = strrchr(name, '/') ? strrchr(name, '/') + 1 : name;
        if (!strcmp(base, midScanUnloadBasename) && !atomic_exchange(&midScanUnloadTriggered, true)) {
            // Preserve the name string before dlclose unmaps the image and compacts later indices down.
            strlcpy(savedUnloadedName, name, sizeof(savedUnloadedName));
            void *handle = midScanUnloadHandle;
            dispatch_semaphore_t unloaded = dispatch_semaphore_create(0);
            __block int closeResult = -1;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                closeResult = dlclose(handle);
                dispatch_semaphore_signal(unloaded);
            });
            if (dispatch_semaphore_wait(unloaded, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
                check(NO, @"mid-scan image dlclose timed out");
            }
            check(closeResult == 0, @"mid-scan unrelated image dlclose succeeded");
            return savedUnloadedName;
        }
    }

    if (midScanLoadPath && activeScanCount > 0 && index + 1 == activeScanCount &&
        !atomic_exchange(&midScanTriggered, true)) {
        // Load companion after the scan has inspected its last image, before recording inspectedGeneration.
        const char *path = midScanLoadPath;
        dispatch_semaphore_t loaded = dispatch_semaphore_create(0);
        __block void *opened = NULL;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            opened = dlopen(path, RTLD_NOW | RTLD_LOCAL);
            if (opened) {
                void (*setAdmitted)(bool) = dlsym(opened, "SGTestSetAdmitted");
                if (setAdmitted) setAdmitted(true);
            }
            dispatch_semaphore_signal(loaded);
        });
        if (dispatch_semaphore_wait(loaded, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
            check(NO, @"mid-scan companion dlopen timed out");
        }
        check(opened != NULL, @"mid-scan companion dlopen succeeded");
    }

    return name;
}

static const struct mach_header *shim_dyld_get_image_header(uint32_t index) {
    recordViolation("_dyld_get_image_header");
    return _dyld_get_image_header(index);
}

static void *shim_dlopen(const char *path, int mode) {
    recordViolation("dlopen");
    return dlopen(path, mode);
}

static void *shim_dlsym(void *handle, const char *symbol) {
    recordViolation("dlsym");
    return dlsym(handle, symbol);
}

static int shim_dladdr(const void *addr, Dl_info *info) {
    recordViolation("dladdr");
    return dladdr(addr, info);
}

static int shim_dlclose(void *handle) {
    recordViolation("dlclose");
    return dlclose(handle);
}

#define _dyld_register_func_for_add_image shim_dyld_register_func_for_add_image
#define _dyld_register_func_for_remove_image shim_dyld_register_func_for_remove_image
#define _dyld_image_count shim_dyld_image_count
#define _dyld_get_image_name shim_dyld_get_image_name
#define _dyld_get_image_header shim_dyld_get_image_header
#define dlopen shim_dlopen
#define dlsym shim_dlsym
#define dladdr shim_dladdr
#define dlclose shim_dlclose
#include "OfflineCompanion.m"
#undef _dyld_register_func_for_add_image
#undef _dyld_register_func_for_remove_image
#undef _dyld_image_count
#undef _dyld_get_image_name
#undef _dyld_get_image_header
#undef dlopen
#undef dlsym
#undef dladdr
#undef dlclose

static int runStartupAbsent(void) {
    NSData *input = [@"raw-input" dataUsingEncoding:NSUTF8StringEncoding];
    BOOL recognized = YES;
    check(!SGOfflineCompanionLoaded(), @"absent companion reports not loaded on first query");
    uint32_t afterFirst = atomic_load(&imageCountCalls);
    check(afterFirst >= 1, @"initial absent query scanned dyld images");

    for (int i = 0; i < 50; i++) {
        check(!SGOfflineCompanionLoaded(), @"repeated absent SGOfflineCompanionLoaded stays NO");
        recognized = YES;
        NSData *out = SGPatchOfflineAccountAttributes(input, &recognized);
        check(out == input && !recognized, @"repeated absent SGPatchOfflineAccountAttributes is no-op");
    }
    uint32_t rescans = atomic_load(&imageCountCalls) - afterFirst;
    printf("startup-absent: initial_scans=%u repeat_rescans=%u\n", afterFirst, rescans);
    check(rescans == 0, @"repeated absent queries perform zero rescans on unchanged image set");
    return failures ? 1 : 0;
}

static int runStartupPreloaded(const char *statusPath) {
    void *handle = dlopen(statusPath, RTLD_NOW | RTLD_LOCAL);
    check(handle != NULL, @"preloaded companion dlopen succeeded");
    if (!handle) return 1;
    void (*setAdmitted)(bool) = dlsym(handle, "SGTestSetAdmitted");
    void (*setGuard)(void (*)(const char *)) = dlsym(handle, "SGTestSetOnProviderCall");
    check(setAdmitted != NULL && setGuard != NULL, @"preloaded companion fixture exports found");
    if (setGuard) setGuard(providerCallGuard);
    if (setAdmitted) setAdmitted(true);

    check(SGOfflineCompanionLoaded(), @"preloaded companion discovered before any further image loads");
    uint32_t afterFirst = atomic_load(&imageCountCalls);
    for (int i = 0; i < 20; i++) {
        check(SGOfflineCompanionLoaded(), @"repeated preloaded query stays YES");
    }
    uint32_t rescans = atomic_load(&imageCountCalls) - afterFirst;
    check(rescans == 0, @"cached preloaded discovery performs zero rescans");
    check(atomic_load(&callbackViolations) == 0, @"no loader or provider work on add-image callback stack");
    check(atomic_load(&registrationCount) == 1, @"add-image observer registered once");
    check(atomic_load(&syntheticReplayCount) > 0, @"already-loaded images replayed synchronously during registration");
    printf("startup-preloaded: initial_scans=%u repeat_rescans=%u replay=%u violations=%u\n",
           afterFirst, rescans, atomic_load(&syntheticReplayCount), atomic_load(&callbackViolations));
    return failures ? 1 : 0;
}

static int runArrivalDuringMiss(const char *statusPath) {
    midScanLoadPath = statusPath;
    BOOL first = SGOfflineCompanionLoaded();
    check(!first, @"first query misses before mid-scan arrival is visible to the in-flight scan");
    check(atomic_load(&midScanTriggered), @"mid-scan arrival ran after last inspected image");
    // No intervening image loads: next query must still discover the companion.
    BOOL second = SGOfflineCompanionLoaded();
    check(second, @"next query with no intervening load discovers companion that arrived mid-scan");
    printf("arrival-during-miss: first=%d second=%d scans=%u\n", first, second, atomic_load(&imageCountCalls));
    return failures ? 1 : 0;
}

static int runLoaderLockConcurrent(const char *dummyPath) {
    concurrentScanEntered = dispatch_semaphore_create(0);
    concurrentCallbackDone = dispatch_semaphore_create(0);

    dispatch_semaphore_t scanFinished = dispatch_semaphore_create(0);
    __block BOOL scanResult = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        scanResult = SGOfflineCompanionLoaded();
        dispatch_semaphore_signal(scanFinished);
    });

    if (dispatch_semaphore_wait(concurrentScanEntered, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
        check(NO, @"scanning thread did not enter dyld scan");
        return 1;
    }

    // Deliver both a direct add-image callback (simulating loader-lock re-entry) and a real dlopen concurrently.
    check(registeredAddImageCallback != NULL, @"add-image callback registered before scan");
    if (registeredAddImageCallback) {
        bool previous = inAddImageCallback;
        inAddImageCallback = true;
        registeredAddImageCallback(_dyld_get_image_header(0), 0);
        inAddImageCallback = previous;
    }
    void *dummy = dlopen(dummyPath, RTLD_NOW | RTLD_LOCAL);
    check(dummy != NULL, @"concurrent real dlopen succeeded while another thread was scanning");
    dispatch_semaphore_signal(concurrentCallbackDone);

    if (dispatch_semaphore_wait(scanFinished, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
        check(NO, @"scanning thread did not finish after concurrent add-image delivery");
        return 1;
    }
    check(!scanResult, @"absent scan returned NO cleanly");
    check(atomic_load(&callbackViolations) == 0, @"zero symbol/provider calls on concurrent add-image callback stack");
    check(atomic_load(&registrationCount) == 1, @"add-image observer registered once");
    printf("loader-lock-concurrent: violations=%u registrations=%u\n",
           atomic_load(&callbackViolations), atomic_load(&registrationCount));
    return failures ? 1 : 0;
}

static int runRemovalDuringScan(const char *dummyPath, const char *statusPath) {
    void *dummy = dlopen(dummyPath, RTLD_NOW | RTLD_LOCAL);
    check(dummy != NULL, @"unrelated image loaded before provider");
    void *provider = dlopen(statusPath, RTLD_NOW | RTLD_LOCAL);
    check(provider != NULL, @"genuine provider loaded right after unrelated image");
    if (!dummy || !provider) return 1;
    void (*setAdmitted)(bool) = dlsym(provider, "SGTestSetAdmitted");
    void (*setGuard)(void (*)(const char *)) = dlsym(provider, "SGTestSetOnProviderCall");
    check(setAdmitted != NULL && setGuard != NULL, @"provider controls found");
    if (setGuard) setGuard(providerCallGuard);
    if (setAdmitted) setAdmitted(true);

    midScanUnloadHandle = dummy;
    midScanUnloadBasename = "Unrelated.dylib";

    BOOL first = SGOfflineCompanionLoaded();
    check(atomic_load(&midScanUnloadTriggered), @"unrelated image was unloaded mid-scan");
    check(!first, @"first scan missed provider shifted down into already-visited index by image compaction");
    check(dlopen(dummyPath, RTLD_LAZY | RTLD_NOLOAD) == NULL, @"unrelated image actually unloaded from dyld");

    // No further image loads or unloads: next query must rescan and discover the shifted provider.
    BOOL second = SGOfflineCompanionLoaded();
    check(second, @"next query with no further image loads discovers provider shifted by mid-scan removal");
    check(atomic_load(&callbackViolations) == 0, @"zero symbol/provider work on remove-image callback stack");
    check(atomic_load(&removeRegistrationCount) == 1, @"remove-image observer registered once");
    printf("removal-during-scan: first=%d second=%d scans=%u violations=%u\n",
           first, second, atomic_load(&imageCountCalls), atomic_load(&callbackViolations));
    return failures ? 1 : 0;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: %s <scenario> [path]\n", argv[0]);
            return 2;
        }
        const char *scenario = argv[1];
        if (!strcmp(scenario, "startup-absent")) return runStartupAbsent();
        if (!strcmp(scenario, "startup-preloaded") && argc == 3) return runStartupPreloaded(argv[2]);
        if (!strcmp(scenario, "arrival-during-miss") && argc == 3) return runArrivalDuringMiss(argv[2]);
        if (!strcmp(scenario, "removal-during-scan") && argc == 4) return runRemovalDuringScan(argv[2], argv[3]);
        if (!strcmp(scenario, "loader-lock-concurrent") && argc == 3) return runLoaderLockConcurrent(argv[2]);
        fprintf(stderr, "unknown shim scenario: %s\n", scenario);
        return 2;
    }
}

#else

static int runRealPreloaded(const char *statusPath) {
    void *handle = dlopen(statusPath, RTLD_NOW | RTLD_LOCAL);
    check(handle != NULL, @"real preloaded dlopen succeeded");
    if (!handle) return 1;
    void (*setAdmitted)(bool) = dlsym(handle, "SGTestSetAdmitted");
    check(setAdmitted != NULL, @"real preloaded admission setter found");
    if (setAdmitted) setAdmitted(true);
    check(SGOfflineCompanionLoaded(), @"real dyld discovers preloaded companion without further loads");
    printf("real-preloaded: checks=%u failures=%u\n", checks, failures);
    return failures ? 1 : 0;
}

static int runIdentityAndLifetime(const char *decoyPath, const char *statusPath) {
    NSData *input = [@"raw-input" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *expectedStatus = [@"status-rewritten" dataUsingEncoding:NSUTF8StringEncoding];

    void *decoy = dlopen(decoyPath, RTLD_NOW | RTLD_LOCAL);
    check(decoy != NULL, @"decoy image loaded");
    if (!decoy) return 1;
    // Confirm the fixture actually resolves admission locally and rewrite through its dependency.
    check(dlsym(decoy, "SAPRuntimeProfileAdmitted") != NULL, @"decoy has own admission export");
    check(dlsym(decoy, "SAPRewriteOfflineAccountAttributes") != NULL, @"decoy exposes dependency legacy export");
    check(dlsym(decoy, "SAPRewriteOfflineAccountAttributesWithStatus") != NULL, @"decoy exposes dependency status export");

    check(!SGOfflineCompanionLoaded(), @"decoy with dependency-only rewrite export is rejected");
    BOOL recognized = YES;
    NSData *decoyOut = SGPatchOfflineAccountAttributes(input, &recognized);
    check(decoyOut == input && !recognized, @"rejected decoy does not rewrite or claim recognition");

    void *genuine = dlopen(statusPath, RTLD_NOW | RTLD_LOCAL);
    check(genuine != NULL, @"genuine provider loaded after decoy");
    if (!genuine) return 1;
    void (*setAdmitted)(bool) = dlsym(genuine, "SGTestSetAdmitted");
    void (*setFlags)(bool, bool) = dlsym(genuine, "SGTestSetStatusFlags");
    check(setAdmitted != NULL && setFlags != NULL, @"genuine provider controls found");
    if (setAdmitted) setAdmitted(true);
    if (setFlags) setFlags(true, true);

    check(SGOfflineCompanionLoaded(), @"genuine provider discovered after decoy rejection");
    recognized = NO;
    NSData *genuineOut = SGPatchOfflineAccountAttributes(input, &recognized);
    check([genuineOut isEqual:expectedStatus] && recognized, @"genuine provider rewrites and sets recognized");

    // Release caller handles; pinned provider must remain mapped and callable.
    check(dlclose(genuine) == 0, @"caller released genuine handle");
    dlclose(decoy);
    void *stillLoaded = dlopen(statusPath, RTLD_LAZY | RTLD_NOLOAD);
    check(stillLoaded != NULL, @"verified genuine provider stays pinned after caller dlclose");
    if (stillLoaded) dlclose(stillLoaded);

    check(SGOfflineCompanionLoaded(), @"SGOfflineCompanionLoaded succeeds after caller dlclose");
    recognized = NO;
    NSData *afterClose = SGPatchOfflineAccountAttributes(input, &recognized);
    check([afterClose isEqual:expectedStatus] && recognized, @"SGPatchOfflineAccountAttributes succeeds after caller dlclose");
    printf("identity-and-lifetime: checks=%u failures=%u\n", checks, failures);
    return failures ? 1 : 0;
}

static int runStatusProvider(const char *statusPath) {
    NSData *input = [@"raw-input" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *expectedStatus = [@"status-rewritten" dataUsingEncoding:NSUTF8StringEncoding];

    void *handle = dlopen(statusPath, RTLD_NOW | RTLD_LOCAL);
    check(handle != NULL, @"status provider loaded");
    if (!handle) return 1;
    void (*setAdmitted)(bool) = dlsym(handle, "SGTestSetAdmitted");
    void (*setFlags)(bool, bool) = dlsym(handle, "SGTestSetStatusFlags");
    check(setAdmitted != NULL && setFlags != NULL, @"status provider setters found");
    if (!setAdmitted || !setFlags) return 1;

    setAdmitted(false);
    check(!SGOfflineCompanionLoaded(), @"SGOfflineCompanionLoaded is NO when admitted() is false");
    setAdmitted(true);
    check(SGOfflineCompanionLoaded(), @"SGOfflineCompanionLoaded flips YES when admitted() becomes true");
    setAdmitted(false);
    check(!SGOfflineCompanionLoaded(), @"SGOfflineCompanionLoaded flips back NO when admitted() becomes false");
    setAdmitted(true);
    check(SGOfflineCompanionLoaded(), @"SGOfflineCompanionLoaded tracks live admitted() again");

    struct { bool admitted; bool recognized; BOOL expected; NSString *label; } cases[] = {
        { false, false, NO, @"neither status bit set" },
        { true,  false, NO, @"only status.admitted set" },
        { false, true,  NO, @"only status.recognized set" },
        { true,  true,  YES, @"both status.admitted and status.recognized set" },
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        setFlags(cases[i].recognized, cases[i].admitted);
        BOOL recognized = YES;
        NSData *out = SGPatchOfflineAccountAttributes(input, &recognized);
        check([out isEqual:expectedStatus],
              [NSString stringWithFormat:@"status rewrite body returned (%@)", cases[i].label]);
        check(recognized == cases[i].expected,
              [NSString stringWithFormat:@"recognized=%d matches expected=%d (%@)",
               recognized, cases[i].expected, cases[i].label]);
    }
    NSData *nullOut = SGPatchOfflineAccountAttributes(input, NULL);
    check([nullOut isEqual:expectedStatus], @"status rewrite works when recognized out-param is NULL");
    printf("status-provider: checks=%u failures=%u\n", checks, failures);
    return failures ? 1 : 0;
}

static int runLegacyOnlyProvider(const char *legacyPath) {
    NSData *input = [@"raw-input" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *expectedLegacy = [@"legacy-rewritten" dataUsingEncoding:NSUTF8StringEncoding];

    void *handle = dlopen(legacyPath, RTLD_NOW | RTLD_LOCAL);
    check(handle != NULL, @"legacy-only provider loaded");
    if (!handle) return 1;
    check(dlsym(handle, "SAPRewriteOfflineAccountAttributesWithStatus") == NULL,
          @"legacy-only provider exports no status transformer");
    void (*setAdmitted)(bool) = dlsym(handle, "SGTestSetAdmitted");
    check(setAdmitted != NULL, @"legacy-only provider admission setter found");
    if (!setAdmitted) return 1;

    setAdmitted(false);
    check(!SGOfflineCompanionLoaded(), @"legacy-only provider reports NO when denied");
    BOOL recognized = YES;
    NSData *deniedOut = SGPatchOfflineAccountAttributes(input, &recognized);
    check(deniedOut == input, @"legacy-only provider does not rewrite when denied");
    check(!recognized, @"legacy-only denied clears pre-initialized recognized=YES to NO");

    setAdmitted(true);
    check(SGOfflineCompanionLoaded(), @"legacy-only provider reports YES when admitted");
    recognized = YES;
    NSData *admittedOut = SGPatchOfflineAccountAttributes(input, &recognized);
    check([admittedOut isEqual:expectedLegacy], @"legacy-only provider returns legacy rewrite body when admitted");
    check(!recognized, @"legacy-only admitted clears pre-initialized recognized=YES to NO");

    setAdmitted(false);
    check(!SGOfflineCompanionLoaded(), @"legacy-only provider reflects admitted() flipping back to false");
    recognized = YES;
    NSData *deniedAgain = SGPatchOfflineAccountAttributes(input, &recognized);
    check(deniedAgain == input && !recognized, @"legacy-only provider stops rewriting after admitted() flips false");
    printf("legacy-only-provider: checks=%u failures=%u\n", checks, failures);
    return failures ? 1 : 0;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: %s <scenario> [paths...]\n", argv[0]);
            return 2;
        }
        const char *scenario = argv[1];
        if (!strcmp(scenario, "real-preloaded") && argc == 3) return runRealPreloaded(argv[2]);
        if (!strcmp(scenario, "identity-and-lifetime") && argc == 4) return runIdentityAndLifetime(argv[2], argv[3]);
        if (!strcmp(scenario, "status-provider") && argc == 3) return runStatusProvider(argv[2]);
        if (!strcmp(scenario, "legacy-only-provider") && argc == 3) return runLegacyOnlyProvider(argv[2]);
        fprintf(stderr, "unknown real scenario: %s\n", scenario);
        return 2;
    }
}

#endif
