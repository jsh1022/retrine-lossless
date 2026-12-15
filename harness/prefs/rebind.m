// Run the production installer against dyld and hooker boundaries, without patching host code.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import "Core/SGAudioInline.h"
#import "../harness-fail.h"

static const char *hookerPath;
static int refused;
static SGInlineHook *activeHooks, *enteringHook;
static NSString *bundlePath;
static NSString *bundleExecutableOverride;
static void targetStop(void) {}
static void targetDispose(void) {}
static void targetStart(void) {}
static OSStatus replacement(void) {
    typedef OSStatus (*Original)(void);
    SG_AUDIO_INLINE_ORIGINAL(original, enteringHook, Original);
    return original();
}
static OSStatus trampoline(void) { return 73; }
static void *targets[] = {(void *)targetStop, (void *)targetDispose, (void *)targetStart};
static struct {
    struct mach_header_64 header;
    struct segment_command_64 text;
} spotify = {
    .header = {.magic = MH_MAGIC_64, .ncmds = 1},
    .text = {.cmd = LC_SEGMENT_64, .cmdsize = sizeof(struct segment_command_64), .segname = SEG_TEXT},
}, container = {
    .header = {.magic = MH_MAGIC_64, .ncmds = 1},
    .text = {.cmd = LC_SEGMENT_64, .cmdsize = sizeof(struct segment_command_64), .segname = SEG_TEXT},
};

static BOOL useCustomDyld;
static uint32_t customDyldCount;
static const char *customDyldNames[4];
static const struct mach_header *customDyldHeaders[4];
static intptr_t customDyldSlides[4];
static NSUInteger dyldCountCalls;
static BOOL shiftIndex0AfterHeader;
static const struct mach_header *shiftTargetHeader;
static intptr_t shiftTargetSlide;
static const struct mach_header *fakeDladdrHeader;
static const char *fakeDladdrName;
static BOOL shiftIndex0AfterDladdrMismatch;

static void fakeHook(void *function, void *replace, void **original) {
    for (int i = 0; i < 3; i++) {
        if (function != targets[i] || refused == i) continue;
        enteringHook = &activeHooks[i];
        // A framework thread reaches patched code before ElleKit publishes its out parameter.
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            HARNESS_CHECK(((OSStatus (*)(void))replace)() == kAudioUnitErr_CannotDoInCurrentContext);
            dispatch_semaphore_signal(finished);
        });
        HARNESS_CHECK(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
        *original = (void *)trampoline;
        // Even the hooker's private write is not a publication to callers until installation returns.
        HARNESS_CHECK(((OSStatus (*)(void))replace)() == kAudioUnitErr_CannotDoInCurrentContext);
    }
}
static void *fakeOpen(const char *path, int flags) { return NULL; }
static void *fakeSymbol(void *handle, const char *name) {
    return hookerPath ? (void *)fakeHook : NULL;
}
static int fakeAddress(const void *address, Dl_info *info) {
    if (address == (const void *)fakeHook) {
        info->dli_fbase = NULL;
        info->dli_fname = hookerPath;
        return 1;
    }
    if (fakeDladdrHeader && address == (const void *)fakeDladdrHeader) {
        info->dli_fbase = (void *)fakeDladdrHeader;
        info->dli_fname = fakeDladdrName;
        if (shiftIndex0AfterDladdrMismatch) {
            shiftIndex0AfterDladdrMismatch = NO;
            customDyldHeaders[0] = shiftTargetHeader;
            customDyldSlides[0] = shiftTargetSlide;
            fakeDladdrHeader = shiftTargetHeader;
            fakeDladdrName = "/var/mobile/Containers/Spotify";
        }
        return 1;
    }
    return 0;
}
static uint32_t fakeCount(void) {
    dyldCountCalls++;
    return useCustomDyld ? customDyldCount : 2;
}
static const char *fakeName(uint32_t index) {
    if (useCustomDyld) return customDyldNames[index];
    return index == 0 ? "/Applications/LiveContainer" : "/var/mobile/Containers/Spotify";
}
static const struct mach_header *fakeHeader(uint32_t index) {
    if (useCustomDyld) {
        const struct mach_header *header = customDyldHeaders[index];
        if (shiftIndex0AfterHeader && index == 0) {
            // Simulate an image unload shifting Spotify into index 0 right after reading header.
            shiftIndex0AfterHeader = NO;
            customDyldNames[0] = "/var/mobile/Containers/Spotify";
            customDyldHeaders[0] = shiftTargetHeader;
            customDyldSlides[0] = shiftTargetSlide;
            customDyldCount = 1;
        }
        return header;
    }
    return (const struct mach_header *)(index == 0 ? &container.header : &spotify.header);
}
static intptr_t fakeSlide(uint32_t index) {
    if (useCustomDyld) return customDyldSlides[index];
    return (intptr_t)(index == 0 ? &container.header : &spotify.header);
}
static uint8_t *fakeSegment(const struct mach_header_64 *header, const char *name, unsigned long *size) {
    *size = 0x100;
    return (uint8_t *)(uintptr_t)(header == &spotify.header ? 0x2000 : 0x1000);
}
@interface RebindBundle : NSObject
+ (instancetype)mainBundle;
@property(nonatomic, readonly) NSString *bundlePath;
@property(nonatomic, readonly) NSDictionary *infoDictionary;
@end
@implementation RebindBundle
+ (instancetype)mainBundle { static RebindBundle *bundle; if (!bundle) bundle = [self new]; return bundle; }
- (NSString *)bundlePath { return bundlePath ?: NSBundle.mainBundle.bundlePath; }
- (NSDictionary *)infoDictionary {
    if (bundleExecutableOverride) return @{@"CFBundleExecutable": bundleExecutableOverride};
    return NSBundle.mainBundle.infoDictionary;
}
@end
// Exercise a protection refusal without writing to an inaccessible page in the test.
static BOOL refuseProtection;
static vm_address_t refuseProtectionPage;
static NSUInteger protectionAttempts;
static kern_return_t checkProtect(vm_map_t task, vm_address_t address, vm_size_t size, boolean_t maximum, vm_prot_t protection) {
    protectionAttempts++;
    if (refuseProtection || (refuseProtectionPage && address == refuseProtectionPage)) return KERN_PROTECTION_FAILURE;
    return vm_protect(task, address, size, maximum, protection);
}
#define vm_protect checkProtect
#define NSBundle RebindBundle
#define dlopen fakeOpen
#define dlsym fakeSymbol
#define dladdr fakeAddress
#define _dyld_image_count fakeCount
#define _dyld_get_image_name fakeName
#define _dyld_get_image_header fakeHeader
#define _dyld_get_image_vmaddr_slide fakeSlide
#define getsegmentdata fakeSegment
#import "../../tweak/Sources/Core/SGRebind.m"

// A chained __got has no name in the indirect symbol table. Only the resolved export in
// an explicitly stripped slot may be selected, and the old name-only installer stays inert.
static void checkStrippedImport(void) {
    typedef struct {
        struct mach_header_64 header;
        struct segment_command_64 linkedit, data;
        struct section_64 got;
        struct symtab_command symbols;
        struct dysymtab_command dysym;
        uint32_t indices[3];
        void *pointers[3];
    } Image;
    vm_address_t page = 0;
    HARNESS_CHECK(vm_allocate(mach_task_self(), &page, vm_page_size, VM_FLAGS_ANYWHERE) == KERN_SUCCESS);
    Image *image = (Image *)page;
    image->header.ncmds = 4;
    image->header.cputype = CPU_TYPE_ARM64;
    image->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    image->linkedit = (struct segment_command_64){.cmd=LC_SEGMENT_64, .cmdsize=sizeof(image->linkedit), .segname=SEG_LINKEDIT};
    image->data = (struct segment_command_64){.cmd=LC_SEGMENT_64, .cmdsize=sizeof(image->data)+sizeof(image->got),
        .segname=SEG_DATA, .nsects=1};
    image->got = (struct section_64){.sectname="__got", .flags=S_NON_LAZY_SYMBOL_POINTERS,
        .addr=offsetof(Image,pointers), .size=sizeof(image->pointers)};
    image->symbols = (struct symtab_command){.cmd=LC_SYMTAB,.cmdsize=sizeof(image->symbols)};
    image->dysym = (struct dysymtab_command){.cmd=LC_DYSYMTAB,.cmdsize=sizeof(image->dysym),
        .indirectsymoff=offsetof(Image,indices),.nindirectsyms=3};
    image->indices[0] = image->indices[1] = INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS;
    image->indices[2] = INDIRECT_SYMBOL_LOCAL;
    image->pointers[0] = image->pointers[2] = targetStart;
    image->pointers[1] = targetStop;
    void *previous = NULL;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, NULL));
    image->header.cpusubtype = CPU_SUBTYPE_ARM64E;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    image->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    strcpy(image->got.sectname, "__auth_got");
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    strcpy(image->got.sectname, "__got");
    strcpy(image->data.segname, "__AUTH_CONST");
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    strcpy(image->data.segname, "__DATA_CONST");
    // An unresolved chained bind must never be read as the call-through or written over.
    image->pointers[0] = (void *)(UINT64_C(1) << 63 | 17);
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(!previous && !protectionAttempts);
    image->pointers[0] = targetStart;
    refuseProtection = YES;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(!previous && image->pointers[0] == targetStart && protectionAttempts > 0);
    refuseProtection = NO;
    HARNESS_CHECK(rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(previous == targetStart && image->pointers[0] == replacement);
    HARNESS_CHECK(image->pointers[1] == targetStop && image->pointers[2] == targetStart);
    vm_address_t region = page;
    vm_size_t length = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    HARNESS_CHECK(vm_region_64(mach_task_self(), &region, &length, VM_REGION_BASIC_INFO_64,
                              (vm_region_info_t)&info, &infoCount, &object) == KERN_SUCCESS);
    if (object != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), object);
    HARNESS_CHECK(region <= page && page < region + length && info.protection == VM_PROT_READ);
    HARNESS_CHECK(vm_deallocate(mach_task_self(), page, vm_page_size) == KERN_SUCCESS);
}

typedef struct {
    struct mach_header_64 header;
    struct segment_command_64 text, linkedit, data;
    struct section_64 got;
    struct symtab_command symbols;
    struct dysymtab_command dysym;
    struct nlist_64 nlists[6];
    char strings[128];
    uint32_t indirect[6];
    void *slots[6];
} NamedImage;

static NamedImage *allocateNamedImage(uint64_t vmaddr, const char *segname,
                                      const char *const *symNames, uint32_t symCount,
                                      const uint32_t *slotSymIndices, void *const *slotValues, uint32_t slotCount) {
    vm_address_t page = 0;
    HARNESS_CHECK(vm_allocate(mach_task_self(), &page, vm_page_size, VM_FLAGS_ANYWHERE) == KERN_SUCCESS);
    NamedImage *image = (NamedImage *)page;
    image->header.magic = MH_MAGIC_64;
    image->header.cputype = CPU_TYPE_ARM64;
    image->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    image->header.ncmds = 5;
    image->text = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(image->text), .segname = SEG_TEXT, .vmaddr = vmaddr,
    };
    image->linkedit = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(image->linkedit), .segname = SEG_LINKEDIT, .vmaddr = vmaddr, .fileoff = 0,
    };
    image->data = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(image->data) + sizeof(image->got), .nsects = 1,
    };
    strlcpy(image->data.segname, segname, sizeof(image->data.segname));
    image->got = (struct section_64){
        .sectname = "__got", .flags = S_NON_LAZY_SYMBOL_POINTERS,
        .addr = vmaddr + offsetof(NamedImage, slots), .size = (uint64_t)slotCount * sizeof(void *),
    };
    strlcpy(image->got.segname, segname, sizeof(image->got.segname));
    image->symbols = (struct symtab_command){
        .cmd = LC_SYMTAB, .cmdsize = sizeof(image->symbols),
        .symoff = (uint32_t)offsetof(NamedImage, nlists), .nsyms = symCount,
        .stroff = (uint32_t)offsetof(NamedImage, strings), .strsize = sizeof(image->strings),
    };
    image->dysym = (struct dysymtab_command){
        .cmd = LC_DYSYMTAB, .cmdsize = sizeof(image->dysym),
        .iundefsym = 0, .nundefsym = symCount,
        .indirectsymoff = (uint32_t)offsetof(NamedImage, indirect), .nindirectsyms = slotCount,
    };
    uint32_t pos = 1;
    for (uint32_t i = 0; i < symCount; i++) {
        image->nlists[i].n_un.n_strx = pos;
        image->strings[pos++] = '_';
        size_t len = strlen(symNames[i]) + 1;
        memcpy(image->strings + pos, symNames[i], len);
        pos += (uint32_t)len;
    }
    for (uint32_t i = 0; i < slotCount; i++) {
        image->indirect[i] = slotSymIndices[i];
        image->slots[i] = slotValues[i];
    }
    return image;
}

static vm_prot_t pageProtection(vm_address_t address) {
    vm_address_t region = address;
    vm_size_t length = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    HARNESS_CHECK(vm_region_64(mach_task_self(), &region, &length, VM_REGION_BASIC_INFO_64,
                              (vm_region_info_t)&info, &infoCount, &object) == KERN_SUCCESS);
    if (object != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), object);
    HARNESS_CHECK(region <= address && address < region + length);
    return info.protection;
}

static int fnOriginalA(void) { return 101; }
static int fnOriginalB(void) { return 202; }
static int fnOriginalC(void) { return 303; }
static int fnReplA(void) { return 401; }
static int fnReplB(void) { return 402; }
static int fnReplC(void) { return 403; }
static int fnReplOuter(void) { return 404; }

// Scenario 1: Miss or early host-executable fallback must never freeze before Spotify loads
// at its own (header, slide); once Spotify matches, subsequent lookups use the cached pair.
static void checkSpotifyImageIdentity(BOOL withHostFallback) {
    bundleExecutableOverride = @"LiveContainer";
    useCustomDyld = YES;

    const char *hostSyms[] = {"hostOnly"};
    uint32_t hostIdx[] = {0};
    void *hostVals[] = {(void *)fnOriginalC};
    NamedImage *host = allocateNamedImage(0x10000, SEG_DATA, hostSyms, 1, hostIdx, hostVals, 1);

    const char *spotifySyms[] = {"spotifyAlpha", "spotifyBeta"};
    uint32_t spotifyIdx[] = {0, 1};
    void *spotifyVals[] = {(void *)fnOriginalA, (void *)fnOriginalB};
    NamedImage *spot = allocateNamedImage(0x30000, "__DATA_CONST", spotifySyms, 2, spotifyIdx, spotifyVals, 2);

    if (withHostFallback) {
        customDyldCount = 1;
        customDyldNames[0] = "/Applications/LiveContainer";
        customDyldHeaders[0] = (const struct mach_header *)&host->header;
        customDyldSlides[0] = (intptr_t)host - 0x10000;
        void *origHost = NULL;
        HARNESS_CHECK(SGRebindImport("hostOnly", (void *)fnReplC, &origHost));
        HARNESS_CHECK(origHost == (void *)fnOriginalC && host->slots[0] == (void *)fnReplC);
    } else {
        customDyldCount = 1;
        customDyldNames[0] = "/usr/lib/libSystem.B.dylib";
        customDyldHeaders[0] = (const struct mach_header *)&host->header;
        customDyldSlides[0] = (intptr_t)host - 0x10000;
    }

    void *origAlpha = NULL;
    HARNESS_CHECK(!SGRebindImport("spotifyAlpha", (void *)fnReplA, &origAlpha));
    HARNESS_CHECK(origAlpha == NULL && spot->slots[0] == (void *)fnOriginalA);

    // Load Spotify at a different address and vmaddr (distinct slide from host).
    customDyldNames[customDyldCount] = "/var/mobile/Containers/Spotify";
    customDyldHeaders[customDyldCount] = (const struct mach_header *)&spot->header;
    customDyldSlides[customDyldCount] = (intptr_t)spot - 0x30000;
    customDyldCount++;

    HARNESS_CHECK(SGRebindImport("spotifyAlpha", (void *)fnReplA, &origAlpha));
    HARNESS_CHECK(origAlpha == (void *)fnOriginalA && spot->slots[0] == (void *)fnReplA);
    HARNESS_CHECK(pageProtection((vm_address_t)spot) == VM_PROT_READ);

    // Definitive Spotify match is now cached: next lookup uses cached (header, slide) without rescanning dyld.
    NSUInteger countBefore = dyldCountCalls;
    void *origBeta = NULL;
    HARNESS_CHECK(SGRebindImport("spotifyBeta", (void *)fnReplB, &origBeta));
    HARNESS_CHECK(origBeta == (void *)fnOriginalB && spot->slots[1] == (void *)fnReplB);
    HARNESS_CHECK(dyldCountCalls == countBefore);

    // Repeating SGRebindImport on an already-installed symbol returns NO (nothing newly written).
    HARNESS_CHECK(!SGRebindImport("spotifyAlpha", (void *)fnReplA, &origAlpha));

    useCustomDyld = NO;
    bundleExecutableOverride = nil;
    // Keep spot mapped until process exit so spotifyImage's process-lifetime cache never dangles.
    HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)host, vm_page_size) == KERN_SUCCESS);
}

// Gate 1 regression: an index shift between _dyld_get_image_header(i) (returning another image's
// header) and _dyld_get_image_name(i) (returning ".../Spotify") must never accept or cache the
// mismatched header; spotifyImage must retry and resolve/cache the real Spotify image.
static void checkSpotifyImageIndexShift(void) {
    bundleExecutableOverride = @"LiveContainer";
    useCustomDyld = YES;

    const char *decoySyms[] = {"spotifyAlpha"};
    uint32_t decoyIdx[] = {0};
    void *decoyVals[] = {(void *)fnOriginalC};
    NamedImage *decoy = allocateNamedImage(0x10000, "__DATA_CONST", decoySyms, 1, decoyIdx, decoyVals, 1);

    const char *spotifySyms[] = {"spotifyAlpha", "spotifyBeta"};
    uint32_t spotifyIdx[] = {0, 1};
    void *spotifyVals[] = {(void *)fnOriginalA, (void *)fnOriginalB};
    NamedImage *spot = allocateNamedImage(0x30000, "__DATA_CONST", spotifySyms, 2, spotifyIdx, spotifyVals, 2);

    customDyldCount = 2;
    customDyldNames[0] = "/usr/lib/libDecoy.dylib";
    customDyldHeaders[0] = (const struct mach_header *)&decoy->header;
    customDyldSlides[0] = (intptr_t)decoy - 0x10000;
    customDyldNames[1] = "/var/mobile/Containers/Spotify";
    customDyldHeaders[1] = (const struct mach_header *)&spot->header;
    customDyldSlides[1] = (intptr_t)spot - 0x30000;

    shiftTargetHeader = (const struct mach_header *)&spot->header;
    shiftTargetSlide = (intptr_t)spot - 0x30000;
    shiftIndex0AfterHeader = YES;

    void *origAlpha = NULL;
    HARNESS_CHECK(SGRebindImport("spotifyAlpha", (void *)fnReplA, &origAlpha));
    HARNESS_CHECK(origAlpha == (void *)fnOriginalA && spot->slots[0] == (void *)fnReplA);
    HARNESS_CHECK(decoy->slots[0] == (void *)fnOriginalC);

    // Real Spotify header/slide is now cached; subsequent lookup succeeds without rescanning dyld.
    NSUInteger countBefore = dyldCountCalls;
    void *origBeta = NULL;
    HARNESS_CHECK(SGRebindImport("spotifyBeta", (void *)fnReplB, &origBeta));
    HARNESS_CHECK(origBeta == (void *)fnOriginalB && spot->slots[1] == (void *)fnReplB);
    HARNESS_CHECK(dyldCountCalls == countBefore);

    useCustomDyld = NO;
    bundleExecutableOverride = nil;
    // Keep spot mapped until process exit; decoy was never cached and can be unmapped.
    HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)decoy, vm_page_size) == KERN_SUCCESS);
}

// Gate 1 regression: when dladdr proves a candidate header belongs to another image, spotifyImage
// must refuse to accept or cache it and resolve the real Spotify image on retry.
static void checkSpotifyImageDladdrMismatch(void) {
    bundleExecutableOverride = @"LiveContainer";
    useCustomDyld = YES;

    const char *decoySyms[] = {"spotifyAlpha"};
    uint32_t decoyIdx[] = {0};
    void *decoyVals[] = {(void *)fnOriginalC};
    NamedImage *decoy = allocateNamedImage(0x10000, "__DATA_CONST", decoySyms, 1, decoyIdx, decoyVals, 1);

    const char *spotifySyms[] = {"spotifyAlpha", "spotifyBeta"};
    uint32_t spotifyIdx[] = {0, 1};
    void *spotifyVals[] = {(void *)fnOriginalA, (void *)fnOriginalB};
    NamedImage *spot = allocateNamedImage(0x30000, "__DATA_CONST", spotifySyms, 2, spotifyIdx, spotifyVals, 2);

    customDyldCount = 1;
    customDyldNames[0] = "/var/mobile/Containers/Spotify";
    customDyldHeaders[0] = (const struct mach_header *)&decoy->header;
    customDyldSlides[0] = (intptr_t)decoy - 0x10000;

    fakeDladdrHeader = (const struct mach_header *)&decoy->header;
    fakeDladdrName = "/usr/lib/libDecoy.dylib";
    shiftTargetHeader = (const struct mach_header *)&spot->header;
    shiftTargetSlide = (intptr_t)spot - 0x30000;
    shiftIndex0AfterDladdrMismatch = YES;

    void *origAlpha = NULL;
    HARNESS_CHECK(SGRebindImport("spotifyAlpha", (void *)fnReplA, &origAlpha));
    HARNESS_CHECK(origAlpha == (void *)fnOriginalA && spot->slots[0] == (void *)fnReplA);
    HARNESS_CHECK(decoy->slots[0] == (void *)fnOriginalC);

    NSUInteger countBefore = dyldCountCalls;
    void *origBeta = NULL;
    HARNESS_CHECK(SGRebindImport("spotifyBeta", (void *)fnReplB, &origBeta));
    HARNESS_CHECK(origBeta == (void *)fnOriginalB && spot->slots[1] == (void *)fnReplB);
    HARNESS_CHECK(dyldCountCalls == countBefore);

    fakeDladdrHeader = NULL;
    fakeDladdrName = NULL;
    useCustomDyld = NO;
    bundleExecutableOverride = nil;
    HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)decoy, vm_page_size) == KERN_SUCCESS);
}

// Scenario 2: Already-in-chain via importSuccessors, fresh write, absent symbol, and legacy NO return.
static void checkBatchPerSymbolAccounting(void) {
    const char *syms[] = {"symChain", "symFresh"};
    uint32_t idx[] = {0, 1};
    void *vals[] = {(void *)fnOriginalA, (void *)fnOriginalB};
    NamedImage *image = allocateNamedImage(0x20000, "__DATA_CONST", syms, 2, idx, vals, 2);
    intptr_t slide = (intptr_t)image - 0x20000;

    void *origChain = NULL;
    void *origOuter = NULL;
    SGImportSlots s1 = SGRebindImageImport(&image->header, slide, "symChain", (void *)fnReplA, &origChain);
    HARNESS_CHECK(s1.inspected && s1.expected == 1 && s1.installed == 1 && origChain == (void *)fnOriginalA);
    SGImportSlots s2 = SGRebindImageImport(&image->header, slide, "symChain", (void *)fnReplOuter, &origOuter);
    HARNESS_CHECK(s2.inspected && s2.expected == 1 && s2.installed == 1 && origOuter == (void *)fnReplA);
    HARNESS_CHECK(image->slots[0] == (void *)fnReplOuter);

    void *origFresh = NULL;
    void *origAbsent = NULL;
    protectionAttempts = 0;
    SGImportRebind batch[] = {
        {.symbol = "symChain", .replacement = (void *)fnReplA, .original = &origChain},
        {.symbol = "symFresh", .replacement = (void *)fnReplB, .original = &origFresh},
        {.symbol = "symAbsent", .replacement = (void *)fnReplC, .original = &origAbsent},
    };
    SGRebindImageImports(&image->header, slide, batch, 3);
    HARNESS_CHECK(batch[0].slots.inspected && batch[0].slots.expected == 1 &&
                  batch[0].slots.installed == 1 && batch[0].slots.deferred == 0);
    HARNESS_CHECK(image->slots[0] == (void *)fnReplOuter);
    HARNESS_CHECK(batch[1].slots.inspected && batch[1].slots.expected == 1 &&
                  batch[1].slots.installed == 1 && batch[1].slots.deferred == 0);
    HARNESS_CHECK(image->slots[1] == (void *)fnReplB && origFresh == (void *)fnOriginalB);
    HARNESS_CHECK(batch[2].slots.inspected && batch[2].slots.expected == 0 &&
                  batch[2].slots.installed == 0 && batch[2].slots.deferred == 0);
    HARNESS_CHECK(origAbsent == NULL);
    HARNESS_CHECK(protectionAttempts == 2); // 1 write + 1 read-only restore for symFresh only

    // Legacy single-symbol call on already-installed chain must return NO and perform no write.
    protectionAttempts = 0;
    HARNESS_CHECK(!rebindImage(&image->header, slide, "symChain", (void *)fnReplA, &origChain, NULL, NULL));
    HARNESS_CHECK(image->slots[0] == (void *)fnReplOuter && protectionAttempts == 0);
    HARNESS_CHECK(pageProtection((vm_address_t)image) == VM_PROT_READ);
    HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)image, vm_page_size) == KERN_SUCCESS);
}

// Scenario 3: Refused write rolls back captured original; subsequent slot succeeds on __DATA_CONST;
// third slot with conflicting original is rejected; __DATA_CONST page is restored VM_PROT_READ.
static void checkRollbackConflictProtection(void) {
    typedef struct {
        struct mach_header_64 header;
        struct segment_command_64 text, linkedit, data;
        struct section_64 gotRefused, gotAllowed;
        struct symtab_command symbols;
        struct dysymtab_command dysym;
        struct nlist_64 nlists[2];
        char strings[64];
        uint32_t indirect[6];
        void *refusedSlots[2];
    } TwoPageHead;

    vm_address_t region = 0;
    HARNESS_CHECK(vm_allocate(mach_task_self(), &region, vm_page_size * 2, VM_FLAGS_ANYWHERE) == KERN_SUCCESS);
    TwoPageHead *head = (TwoPageHead *)region;
    void **allowedSlots = (void **)(region + vm_page_size);
    const uint64_t vmaddr = 0x40000;
    intptr_t slide = (intptr_t)region - (intptr_t)vmaddr;

    head->header.magic = MH_MAGIC_64;
    head->header.cputype = CPU_TYPE_ARM64;
    head->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    head->header.ncmds = 5;
    head->text = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(head->text), .segname = SEG_TEXT, .vmaddr = vmaddr,
    };
    head->linkedit = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(head->linkedit), .segname = SEG_LINKEDIT, .vmaddr = vmaddr, .fileoff = 0,
    };
    head->data = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(head->data) + sizeof(head->gotRefused) + sizeof(head->gotAllowed),
        .segname = "__DATA_CONST", .nsects = 2,
    };
    head->gotRefused = (struct section_64){
        .sectname = "__got", .segname = "__DATA_CONST", .flags = S_NON_LAZY_SYMBOL_POINTERS,
        .addr = vmaddr + offsetof(TwoPageHead, refusedSlots), .size = sizeof(head->refusedSlots), .reserved1 = 0,
    };
    head->gotAllowed = (struct section_64){
        .sectname = "__got", .segname = "__DATA_CONST", .flags = S_NON_LAZY_SYMBOL_POINTERS,
        .addr = vmaddr + vm_page_size, .size = 4 * sizeof(void *), .reserved1 = 2,
    };
    head->symbols = (struct symtab_command){
        .cmd = LC_SYMTAB, .cmdsize = sizeof(head->symbols),
        .symoff = (uint32_t)offsetof(TwoPageHead, nlists), .nsyms = 2,
        .stroff = (uint32_t)offsetof(TwoPageHead, strings), .strsize = sizeof(head->strings),
    };
    head->dysym = (struct dysymtab_command){
        .cmd = LC_DYSYMTAB, .cmdsize = sizeof(head->dysym),
        .iundefsym = 0, .nundefsym = 2,
        .indirectsymoff = (uint32_t)offsetof(TwoPageHead, indirect), .nindirectsyms = 6,
    };
    memcpy(head->strings + 1, "_sendto\0_sendmsg", 17);
    head->nlists[0].n_un.n_strx = 1;
    head->nlists[1].n_un.n_strx = 9;
    // Page 0 (refused): slot 0 = sendto(A), slot 1 = sendmsg(A)
    head->indirect[0] = 0; head->refusedSlots[0] = (void *)fnOriginalA;
    head->indirect[1] = 1; head->refusedSlots[1] = (void *)fnOriginalA;
    // Page 1 (allowed): sendto(B) succeeds, sendto(C) conflicts; sendmsg(B) succeeds, sendmsg(C) conflicts
    head->indirect[2] = 0; allowedSlots[0] = (void *)fnOriginalB;
    head->indirect[3] = 0; allowedSlots[1] = (void *)fnOriginalC;
    head->indirect[4] = 1; allowedSlots[2] = (void *)fnOriginalB;
    head->indirect[5] = 1; allowedSlots[3] = (void *)fnOriginalC;

    void *origSendto = NULL;
    void *origSendmsg = NULL;
    SGImportRebind batch[] = {
        {.symbol = "sendto", .replacement = (void *)fnReplA, .original = &origSendto},
        {.symbol = "sendmsg", .replacement = (void *)fnReplB, .original = &origSendmsg},
    };
    refuseProtectionPage = region;
    SGRebindImageImports(&head->header, slide, batch, 2);
    refuseProtectionPage = 0;

    HARNESS_CHECK(batch[0].slots.inspected && batch[0].slots.expected == 3 &&
                  batch[0].slots.installed == 1 && batch[0].slots.deferred == 0);
    HARNESS_CHECK(batch[1].slots.inspected && batch[1].slots.expected == 3 &&
                  batch[1].slots.installed == 1 && batch[1].slots.deferred == 0);
    HARNESS_CHECK(head->refusedSlots[0] == (void *)fnOriginalA && head->refusedSlots[1] == (void *)fnOriginalA);
    HARNESS_CHECK(allowedSlots[0] == (void *)fnReplA && allowedSlots[1] == (void *)fnOriginalC);
    HARNESS_CHECK(allowedSlots[2] == (void *)fnReplB && allowedSlots[3] == (void *)fnOriginalC);
    HARNESS_CHECK(origSendto == (void *)fnOriginalB && ((int (*)(void))origSendto)() == 202);
    HARNESS_CHECK(origSendmsg == (void *)fnOriginalB && ((int (*)(void))origSendmsg)() == 202);
    HARNESS_CHECK(pageProtection(region + vm_page_size) == VM_PROT_READ);
    HARNESS_CHECK(vm_deallocate(mach_task_self(), region, vm_page_size * 2) == KERN_SUCCESS);
}

// Scenario 4: Deferred bit-63 fixup alongside a bound sibling across two batch passes.
static void checkDeferredFixupAndRebind(void) {
    const char *syms[] = {"symDeferred", "symSibling"};
    uint32_t idx[] = {0, 1};
    void *encodedFixup = (void *)((UINT64_C(1) << 63) | 0x55);
    void *vals[] = {encodedFixup, (void *)fnOriginalB};
    NamedImage *image = allocateNamedImage(0x50000, "__DATA_CONST", syms, 2, idx, vals, 2);
    intptr_t slide = (intptr_t)image - 0x50000;

    void *origDeferred = NULL;
    void *origSibling = NULL;
    SGImportRebind batch[] = {
        {.symbol = "symDeferred", .replacement = (void *)fnReplA, .original = &origDeferred},
        {.symbol = "symSibling", .replacement = (void *)fnReplB, .original = &origSibling},
    };
    protectionAttempts = 0;
    SGRebindImageImports(&image->header, slide, batch, 2);
    HARNESS_CHECK(batch[0].slots.inspected && batch[0].slots.expected == 1 &&
                  batch[0].slots.installed == 0 && batch[0].slots.deferred == 1);
    HARNESS_CHECK(origDeferred == NULL && image->slots[0] == encodedFixup);
    HARNESS_CHECK(batch[1].slots.inspected && batch[1].slots.expected == 1 &&
                  batch[1].slots.installed == 1 && batch[1].slots.deferred == 0);
    HARNESS_CHECK(origSibling == (void *)fnOriginalB && image->slots[1] == (void *)fnReplB);
    HARNESS_CHECK(protectionAttempts == 2); // sibling write + read-only restore only
    HARNESS_CHECK(pageProtection((vm_address_t)image) == VM_PROT_READ);

    // Let dyld bind the deferred slot.
    HARNESS_CHECK(vm_protect(mach_task_self(), (vm_address_t)image, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_WRITE) == KERN_SUCCESS);
    image->slots[0] = (void *)fnOriginalA;
    HARNESS_CHECK(vm_protect(mach_task_self(), (vm_address_t)image, vm_page_size, FALSE, VM_PROT_READ) == KERN_SUCCESS);

    // Pass 2: binds formerly deferred slot, does NOT rewrite already-bound sibling.
    protectionAttempts = 0;
    SGRebindImageImports(&image->header, slide, batch, 2);
    HARNESS_CHECK(batch[0].slots.inspected && batch[0].slots.expected == 1 &&
                  batch[0].slots.installed == 1 && batch[0].slots.deferred == 0);
    HARNESS_CHECK(origDeferred == (void *)fnOriginalA && image->slots[0] == (void *)fnReplA);
    HARNESS_CHECK(batch[1].slots.inspected && batch[1].slots.expected == 1 &&
                  batch[1].slots.installed == 1 && batch[1].slots.deferred == 0);
    HARNESS_CHECK(image->slots[1] == (void *)fnReplB);
    HARNESS_CHECK(protectionAttempts == 2); // deferred slot write + read-only restore only
    HARNESS_CHECK(!rebindImage(&image->header, slide, "symSibling", (void *)fnReplB, &origSibling, NULL, NULL));
    HARNESS_CHECK(pageProtection((vm_address_t)image) == VM_PROT_READ);
    HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)image, vm_page_size) == KERN_SUCCESS);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        checkStrippedImport();
        checkBatchPerSymbolAccounting();
        checkRollbackConflictProtection();
        checkDeferredFixupAndRebind();
        NSString *kind = @(argv[1]);
        refused = atoi(argv[2]);
        BOOL alias = [kind isEqualToString:@"bundle-alias"];
        if (alias) bundlePath = @"/private/var/containers/Bundle/Application/app/Spotify.app";
        NSString *path = [kind isEqualToString:@"bundle"]
            ? [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/CydiaSubstrate.framework/CydiaSubstrate"]
            : alias ? @"/var/containers/Bundle/Application/app/Spotify.app/Frameworks/CydiaSubstrate.framework/CydiaSubstrate"
            : [kind isEqualToString:@"container"] ? @"/private/var/mobile/Containers/Data/Application/app/libsubstrate.dylib"
            : [kind isEqualToString:@"roothide"] ? @"/var/containers/Bundle/Application/.jbroot-test/usr/lib/libellekit.dylib"
            : @"/var/jb/usr/lib/libellekit.dylib";
        hookerPath = [kind isEqualToString:@"none"] ? NULL : path.UTF8String;
        BOOL jailbroken = [kind isEqualToString:@"jailbreak"] || [kind isEqualToString:@"roothide"];
        HARNESS_CHECK(SGJailbroken() == jailbroken);
        void *originals[3] = {NULL, NULL, NULL};
        SGInlineHook hooks[] = {
            {.function = targets[0], .replacement = (void *)replacement, .original = &originals[0]},
            {.function = targets[1], .replacement = (void *)replacement, .original = &originals[1]},
            {.function = targets[2], .replacement = (void *)replacement, .original = &originals[2]},
        };
        activeHooks = hooks;
        BOOL installed = SGHookFunctionsInline(hooks, 3);
        HARNESS_CHECK(installed == (jailbroken && refused == -1));
        if (installed) {
            HARNESS_CHECK(replacement() == 73);
            HARNESS_CHECK(originals[0] && originals[1] && originals[2]);
            HARNESS_CHECK(SGCalledFromMainExecutable((void *)0x2000));
            HARNESS_CHECK(SGCalledFromMainExecutable((void *)0x20ff));
            HARNESS_CHECK(!SGCalledFromMainExecutable((void *)0x2100));
            HARNESS_CHECK(!SGCalledFromMainExecutable((void *)0x1000));
        } else if (!jailbroken) {
            HARNESS_CHECK(!originals[0] && !originals[1] && !originals[2]);
        } else {
            // No later lifecycle entry can be installed after one was refused.
            for (int i = refused; i < 3; i++) HARNESS_CHECK(!originals[i]);
        }
        if ([kind isEqualToString:@"none"]) checkSpotifyImageIdentity(NO);
        if ([kind isEqualToString:@"bundle"]) checkSpotifyImageIdentity(YES);
        if ([kind isEqualToString:@"bundle-alias"]) checkSpotifyImageIndexShift();
        if ([kind isEqualToString:@"container"]) checkSpotifyImageDladdrMismatch();
        puts("inline hook selection: ok");
    }
    return 0;
}
