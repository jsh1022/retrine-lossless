#import "AdBlock.h"
#import "OfflineCompanion.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <pthread.h>
#import <stdatomic.h>

typedef NSData *(*SGOfflineTransform)(NSData *);
typedef NSData *(*SGOfflineStatusTransform)(NSData *, SAPOfflineAttributesStatus *);
typedef struct { bool (*admitted)(void); SGOfflineTransform legacy; SGOfflineStatusTransform status; } SGOfflineAPI;

// Starts at 1 while inspectedGeneration starts at 0 so the first query scans already-loaded images.
static _Atomic uint64_t imageGeneration = 1;
static _Atomic uint64_t inspectedGeneration = 0;
static _Atomic bool apiReady = false;
static SGOfflineAPI publishedAPI;

static void offlineImageChanged(const struct mach_header *header, intptr_t slide) {
    (void)header;
    (void)slide;
    // Runs on dyld's loader callback stack: only bump the generation; never lock or resolve symbols.
    atomic_fetch_add_explicit(&imageGeneration, 1, memory_order_acq_rel);
}

static void registerImageObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        _dyld_register_func_for_add_image(offlineImageChanged);
        _dyld_register_func_for_remove_image(offlineImageChanged);
    });
}

static SGOfflineAPI offlineAPI(void) {
    if (atomic_load_explicit(&apiReady, memory_order_acquire)) return publishedAPI;
    registerImageObserver();
    if (atomic_load_explicit(&imageGeneration, memory_order_acquire) ==
        atomic_load_explicit(&inspectedGeneration, memory_order_acquire)) {
        return (SGOfflineAPI){0};
    }

    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    if (atomic_load_explicit(&apiReady, memory_order_relaxed)) {
        SGOfflineAPI result = publishedAPI;
        pthread_mutex_unlock(&lock);
        return result;
    }
    uint64_t scanGeneration = atomic_load_explicit(&imageGeneration, memory_order_acquire);
    if (scanGeneration == atomic_load_explicit(&inspectedGeneration, memory_order_relaxed)) {
        pthread_mutex_unlock(&lock);
        return (SGOfflineAPI){0};
    }

    SGOfflineAPI found = {0};
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *path = _dyld_get_image_name(i);
        if (!path || strcmp(strrchr(path, '/') ? strrchr(path, '/') + 1 : path, SGOfflineCompanionImageName)) continue;
        const void *image = _dyld_get_image_header(i);
        void *handle = dlopen(path, RTLD_LAZY | RTLD_NOLOAD);
        if (!handle) continue;
        void *admitted = dlsym(handle, "SAPRuntimeProfileAdmitted");
        void *legacy = dlsym(handle, "SAPRewriteOfflineAccountAttributes");
        void *status = dlsym(handle, "SAPRewriteOfflineAccountAttributesWithStatus");
        Dl_info info;
        if (admitted && (!dladdr(admitted, &info) || info.dli_fbase != image)) admitted = NULL;
        if (legacy && (!dladdr(legacy, &info) || info.dli_fbase != image)) legacy = NULL;
        if (status && (!dladdr(status, &info) || info.dli_fbase != image)) status = NULL;
        // Pin only a verified provider before publishing; cached function pointers must survive caller dlclose.
        if (admitted && (legacy || status)) {
            void *pinned = dlopen(path, RTLD_LAZY | RTLD_NOLOAD | RTLD_NODELETE);
            if (pinned) dlclose(handle);
            found = (SGOfflineAPI){admitted, legacy, status};
            break;
        }
        dlclose(handle);
    }

    if (found.admitted) {
        publishedAPI = found;
        atomic_store_explicit(&apiReady, true, memory_order_release);
    } else {
        atomic_store_explicit(&inspectedGeneration, scanGeneration, memory_order_release);
    }
    pthread_mutex_unlock(&lock);
    return found;
}

BOOL SGOfflineCompanionLoaded(void) {
    SGOfflineAPI api = offlineAPI();
    return api.admitted && api.admitted();
}

NSData *SGPatchOfflineAccountAttributes(NSData *body, BOOL *recognized) {
    SGOfflineAPI api = offlineAPI();
    SAPOfflineAttributesStatus status = {NO, NO};
    NSData *result = api.status ? api.status(body, &status) : api.admitted && api.admitted() ? api.legacy(body) : body;
    if (recognized) *recognized = status.admitted && status.recognized;
    return result;
}
