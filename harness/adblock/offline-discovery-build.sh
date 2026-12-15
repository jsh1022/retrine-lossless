#!/bin/sh
# Verify OfflineCompanion dyld discovery caching, identity/pinning, loader-lock safety, and ABI contracts.
set -eu
cd "$(dirname "$0")"
SRC=$(cd ../../tweak/Sources && pwd)
COMPANION_SRC=${OFFLINE_COMPANION_SOURCE:-"$SRC/Shared/AdBlock/OfflineCompanion.m"}
OUT=$(mktemp -d /tmp/retrine-offline-discovery.XXXXXX)
trap 'rm -rf "$OUT"' EXIT HUP INT TERM

mkdir -p "$OUT/status" "$OUT/legacy" "$OUT/decoy" "$OUT/dummy"

cat > "$OUT/status.m" <<'EOF'
#import <Foundation/Foundation.h>
#import "OfflineCompanion.h"
#include <stdatomic.h>
#include <stdbool.h>

static atomic_bool gAdmitted = false;
static atomic_bool gStatusRecognized = false;
static atomic_bool gStatusAdmitted = false;
static _Atomic(void (*)(const char *)) gOnProviderCall = NULL;

static void notifyCall(const char *sym) {
    void (*fn)(const char *) = atomic_load(&gOnProviderCall);
    if (fn) fn(sym);
}

__attribute__((visibility("default"))) void SGTestSetAdmitted(bool value) {
    atomic_store(&gAdmitted, value);
}

__attribute__((visibility("default"))) void SGTestSetStatusFlags(bool recognized, bool admitted) {
    atomic_store(&gStatusRecognized, recognized);
    atomic_store(&gStatusAdmitted, admitted);
}

__attribute__((visibility("default"))) void SGTestSetOnProviderCall(void (*fn)(const char *)) {
    atomic_store(&gOnProviderCall, fn);
}

__attribute__((visibility("default"))) bool SAPRuntimeProfileAdmitted(void) {
    notifyCall("SAPRuntimeProfileAdmitted");
    return atomic_load(&gAdmitted);
}

__attribute__((visibility("default"))) NSData *SAPRewriteOfflineAccountAttributes(NSData *input) {
    (void)input;
    notifyCall("SAPRewriteOfflineAccountAttributes");
    return [@"legacy-rewritten" dataUsingEncoding:NSUTF8StringEncoding];
}

__attribute__((visibility("default"))) NSData *SAPRewriteOfflineAccountAttributesWithStatus(
    NSData *input, SAPOfflineAttributesStatus *status) {
    (void)input;
    notifyCall("SAPRewriteOfflineAccountAttributesWithStatus");
    if (status) {
        status->recognized = atomic_load(&gStatusRecognized);
        status->admitted = atomic_load(&gStatusAdmitted);
    }
    return [@"status-rewritten" dataUsingEncoding:NSUTF8StringEncoding];
}
EOF

cat > "$OUT/legacy.m" <<'EOF'
#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <stdbool.h>

static atomic_bool gAdmitted = false;

__attribute__((visibility("default"))) void SGTestSetAdmitted(bool value) {
    atomic_store(&gAdmitted, value);
}

__attribute__((visibility("default"))) bool SAPRuntimeProfileAdmitted(void) {
    return atomic_load(&gAdmitted);
}

__attribute__((visibility("default"))) NSData *SAPRewriteOfflineAccountAttributes(NSData *input) {
    (void)input;
    return [@"legacy-rewritten" dataUsingEncoding:NSUTF8StringEncoding];
}
EOF

cat > "$OUT/decoy_dep.m" <<'EOF'
#import <Foundation/Foundation.h>
#import "OfflineCompanion.h"

__attribute__((visibility("default"))) NSData *SAPRewriteOfflineAccountAttributes(NSData *input) {
    (void)input;
    return [@"decoy-dep-legacy" dataUsingEncoding:NSUTF8StringEncoding];
}

__attribute__((visibility("default"))) NSData *SAPRewriteOfflineAccountAttributesWithStatus(
    NSData *input, SAPOfflineAttributesStatus *status) {
    (void)input;
    if (status) { status->recognized = YES; status->admitted = YES; }
    return [@"decoy-dep-status" dataUsingEncoding:NSUTF8StringEncoding];
}
EOF

cat > "$OUT/decoy.m" <<'EOF'
#import <Foundation/Foundation.h>
#include <stdbool.h>

extern NSData *SAPRewriteOfflineAccountAttributes(NSData *input);

__attribute__((visibility("default"))) bool SAPRuntimeProfileAdmitted(void) {
    return true;
}

__attribute__((visibility("hidden"))) void *sgKeepDepLink(void) {
    return (void *)&SAPRewriteOfflineAccountAttributes;
}
EOF

cat > "$OUT/dummy.c" <<'EOF'
__attribute__((visibility("default"))) int sgDummyImageSymbol(void) { return 1; }
EOF

xcrun clang -dynamiclib -fobjc-arc -fvisibility=hidden -std=gnu11 \
    -I "$SRC/Shared/AdBlock" "$OUT/status.m" -framework Foundation \
    -o "$OUT/status/SpotifyAudioProbe.dylib"

xcrun clang -dynamiclib -fobjc-arc -fvisibility=hidden -std=gnu11 \
    "$OUT/legacy.m" -framework Foundation \
    -o "$OUT/legacy/SpotifyAudioProbe.dylib"

xcrun clang -dynamiclib -fobjc-arc -fvisibility=hidden -std=gnu11 \
    -I "$SRC/Shared/AdBlock" "$OUT/decoy_dep.m" -framework Foundation \
    -install_name "@loader_path/librewritedep.dylib" \
    -o "$OUT/decoy/librewritedep.dylib"

xcrun clang -dynamiclib -fobjc-arc -fvisibility=hidden -std=gnu11 \
    "$OUT/decoy.m" -L "$OUT/decoy" -lrewritedep -framework Foundation \
    -o "$OUT/decoy/SpotifyAudioProbe.dylib"

xcrun clang -dynamiclib -fvisibility=hidden -std=gnu11 \
    "$OUT/dummy.c" -o "$OUT/dummy/Unrelated.dylib"

# Copy target source into $OUT/src so #include "OfflineCompanion.m" resolves the selected file.
mkdir -p "$OUT/src"
cp "$COMPANION_SRC" "$OUT/src/OfflineCompanion.m"

xcrun clang -fobjc-arc -fblocks -O0 -Wall -Werror -DSG_TEST_SHIM_DYLD \
    -I "$OUT/src" -I shim -I "$SRC" -I "$SRC/Shared/AdBlock" \
    offline-discovery-check.m -framework Foundation -o "$OUT/check-shim"

xcrun clang -fobjc-arc -fblocks -O0 -Wall -Werror \
    -I shim -I "$SRC" -I "$SRC/Shared/AdBlock" \
    offline-discovery-check.m "$COMPANION_SRC" -framework Foundation -o "$OUT/check-real"

"$OUT/check-shim" startup-absent
"$OUT/check-shim" startup-preloaded "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-real" real-preloaded "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-shim" arrival-during-miss "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-shim" removal-during-scan "$OUT/dummy/Unrelated.dylib" "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-real" identity-and-lifetime "$OUT/decoy/SpotifyAudioProbe.dylib" "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-shim" loader-lock-concurrent "$OUT/dummy/Unrelated.dylib"
"$OUT/check-real" status-provider "$OUT/status/SpotifyAudioProbe.dylib"
"$OUT/check-real" legacy-only-provider "$OUT/legacy/SpotifyAudioProbe.dylib"
