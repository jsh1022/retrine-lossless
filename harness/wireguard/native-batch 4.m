// Production non-SGWG_TESTING tests for SGWGInstallNativePatches batched Mach-O discovery:
// Scenarios 5 & 6 (main vs shared completeness, missing/uninspectable/empty shared image)
// and 5->1 per-image Mach-O symtab/GOT traversal verification.
#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <stddef.h>
#import <string.h>
#import "Shared/WireGuard/SGWGCore.h"
#import "Shared/WireGuard/SGWGImage.h"
#import "../harness-fail.h"

BOOL SGWGReady(void) { return YES; }
NSString *SGWGAppVersion(void) { return nil; }
id SGWGCreateNativeProxyConfig(void) { return nil; }

static NSUInteger linkeditScans;
static NSUInteger gotSegmentScans;

static inline int countedStrcmp(const char *a, const char *b) {
    int r = strcmp(a, b);
    if (r == 0) {
        if (strcmp(b, SEG_LINKEDIT) == 0) linkeditScans++;
        else if (strcmp(b, "__DATA_CONST") == 0) gotSegmentScans++;
    }
    return r;
}

typedef struct {
    struct mach_header_64 header;
    struct segment_command_64 text;
    struct segment_command_64 linkedit;
    struct segment_command_64 dataConst;
    struct section_64 got;
    struct symtab_command symtab;
    struct dysymtab_command dysymtab;
    struct nlist_64 syms[5];
    char strings[128];
    uint32_t indirect[5];
    void *slots[5];
} SyntheticImage;

static const struct mach_header *gHeaders[4];
static const char *gNames[4];
static intptr_t gSlides[4];
static uint32_t gCount;

static uint32_t fakeCount(void) { return gCount; }
static const char *fakeName(uint32_t i) { return gNames[i]; }
static const struct mach_header *fakeHeader(uint32_t i) { return gHeaders[i]; }
static intptr_t fakeSlide(uint32_t i) { return gSlides[i]; }

static void dummy0(void) {}
static void dummy1(void) {}
static void dummy2(void) {}
static void dummy3(void) {}
static void dummy4(void) {}

static const char *const kAllSymbols[5] = {
    "nw_connection_create", "connect", "getaddrinfo", "sendto", "sendmsg",
};
static void *const kDummyTargets[5] = {
    (void *)dummy0, (void *)dummy1, (void *)dummy2, (void *)dummy3, (void *)dummy4,
};

// mask bits 0..4 correspond to kAllSymbols[0..4].
static SyntheticImage *allocateImage(uint32_t symbolMask, BOOL inspectable, uint32_t magic) {
    vm_address_t page = 0;
    HARNESS_CHECK(vm_allocate(mach_task_self(), &page, vm_page_size, VM_FLAGS_ANYWHERE) == KERN_SUCCESS);
    SyntheticImage *img = (SyntheticImage *)page;
    img->header.magic = magic;
    img->header.cputype = CPU_TYPE_ARM64;
    img->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    img->text = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(img->text), .segname = SEG_TEXT, .vmaddr = 0,
    };
    if (!inspectable) {
        // Valid header with SEG_TEXT only: missing __LINKEDIT, LC_SYMTAB, LC_DYSYMTAB.
        img->header.ncmds = 1;
        return img;
    }
    uint32_t count = 0;
    uint32_t pos = 1;
    for (uint32_t i = 0; i < 5; i++) {
        if (!(symbolMask & (1u << i))) continue;
        img->syms[count].n_un.n_strx = pos;
        img->strings[pos++] = '_';
        size_t len = strlen(kAllSymbols[i]) + 1;
        memcpy(img->strings + pos, kAllSymbols[i], len);
        pos += (uint32_t)len;
        img->indirect[count] = count;
        img->slots[count] = kDummyTargets[i];
        count++;
    }
    img->header.ncmds = 5;
    img->linkedit = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(img->linkedit), .segname = SEG_LINKEDIT, .vmaddr = 0, .fileoff = 0,
    };
    img->dataConst = (struct segment_command_64){
        .cmd = LC_SEGMENT_64, .cmdsize = sizeof(img->dataConst) + sizeof(img->got),
        .segname = "__DATA_CONST", .nsects = 1,
    };
    img->got = (struct section_64){
        .sectname = "__got", .segname = "__DATA_CONST", .flags = S_NON_LAZY_SYMBOL_POINTERS,
        .addr = offsetof(SyntheticImage, slots), .size = (uint64_t)count * sizeof(void *), .reserved1 = 0,
    };
    img->symtab = (struct symtab_command){
        .cmd = LC_SYMTAB, .cmdsize = sizeof(img->symtab),
        .symoff = (uint32_t)offsetof(SyntheticImage, syms), .nsyms = count,
        .stroff = (uint32_t)offsetof(SyntheticImage, strings), .strsize = sizeof(img->strings),
    };
    img->dysymtab = (struct dysymtab_command){
        .cmd = LC_DYSYMTAB, .cmdsize = sizeof(img->dysymtab),
        .iundefsym = 0, .nundefsym = count,
        .indirectsymoff = (uint32_t)offsetof(SyntheticImage, indirect), .nindirectsyms = count,
    };
    return img;
}

#define _dyld_image_count fakeCount
#define _dyld_get_image_name fakeName
#define _dyld_get_image_header fakeHeader
#define _dyld_get_image_vmaddr_slide fakeSlide

#define strcmp countedStrcmp
#import "Core/SGRebind.m"
#undef strcmp

#import "Shared/WireGuard/SGWGNative.m"

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        NSString *mode = @(argv[1]);
        SyntheticImage *mainImage = NULL;
        SyntheticImage *sharedImage = NULL;

        if ([mode isEqualToString:@"5a-no-pooling"]) {
            // Omit sendmsg (bit 4) from main, provide it in SpotifyShared -> must fail completeness.
            mainImage = allocateImage(0x0F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0x10, YES, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(!SGWGInstallNativePatches());
            HARNESS_CHECK(linkeditScans == 2 && gotSegmentScans == 2);
        } else if ([mode isEqualToString:@"5b-shared-partial"]) {
            // Main has all 5 specs; inspectable SpotifyShared lacks sendmsg -> must pass.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0x0F, YES, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(SGWGInstallNativePatches());
            HARNESS_CHECK([SGWGNativeReportLines().firstObject isEqualToString:@"native.slots: expected 9 guarded 9 deferred 0"]);
            HARNESS_CHECK(linkeditScans == 2 && gotSegmentScans == 2);
        } else if ([mode isEqualToString:@"6a-missing-shared"]) {
            // Main complete, no SpotifyShared -> must report incomplete.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gCount = 1;
            HARNESS_CHECK(!SGWGInstallNativePatches());
            HARNESS_CHECK(linkeditScans == 1 && gotSegmentScans == 1);
        } else if ([mode isEqualToString:@"6b-uninspectable-shared-metadata"]) {
            // Main complete, matching SpotifyShared missing symtab/dysymtab/linkedit -> incomplete.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0, NO, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(!SGWGInstallNativePatches());
            HARNESS_CHECK(linkeditScans == 1 && gotSegmentScans == 1);
        } else if ([mode isEqualToString:@"6b-uninspectable-shared-magic"]) {
            // Main complete, matching SpotifyShared with invalid magic -> incomplete.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0, NO, 0);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(!SGWGInstallNativePatches());
            HARNESS_CHECK(linkeditScans == 1 && gotSegmentScans == 1);
        } else if ([mode isEqualToString:@"6c-empty-inspectable-shared"]) {
            // Main complete, inspectable SpotifyShared with 0 matching slots -> complete.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0, YES, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(SGWGInstallNativePatches());
            HARNESS_CHECK([SGWGNativeReportLines().firstObject isEqualToString:@"native.slots: expected 5 guarded 5 deferred 0"]);
            HARNESS_CHECK(linkeditScans == 2 && gotSegmentScans == 1);
        } else if ([mode isEqualToString:@"scan-reduction"]) {
            // Both main and shared import all 5 specs: exactly 1 linkedit/symtab scan and 1 GOT scan per image.
            mainImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            sharedImage = allocateImage(0x1F, YES, MH_MAGIC_64);
            gHeaders[0] = (const struct mach_header *)&mainImage->header;
            gNames[0] = "/var/mobile/Containers/Spotify";
            gSlides[0] = (intptr_t)mainImage;
            gHeaders[1] = (const struct mach_header *)&sharedImage->header;
            gNames[1] = "/var/mobile/Containers/Frameworks/SpotifyShared";
            gSlides[1] = (intptr_t)sharedImage;
            gCount = 2;
            HARNESS_CHECK(SGWGInstallNativePatches());
            HARNESS_CHECK([SGWGNativeReportLines().firstObject isEqualToString:@"native.slots: expected 10 guarded 10 deferred 0"]);
            HARNESS_CHECK(linkeditScans == 2 && gotSegmentScans == 2);
            printf("AFTER ok=1 total_images=2 linkedit_scans=%lu (%lu/image) got_segment_scans=%lu (%lu/image)\n",
                   (unsigned long)linkeditScans, (unsigned long)(linkeditScans / 2),
                   (unsigned long)gotSegmentScans, (unsigned long)(gotSegmentScans / 2));
        } else {
            HARNESS_FAIL(@"unknown mode: %@", mode);
        }

        if (mainImage) HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)mainImage, vm_page_size) == KERN_SUCCESS);
        if (sharedImage) HARNESS_CHECK(vm_deallocate(mach_task_self(), (vm_address_t)sharedImage, vm_page_size) == KERN_SUCCESS);
        printf("PASS %s\n", argv[1]);
    }
    return 0;
}
