#!/bin/bash
# Offline Mac Catalyst harness for Shared/PlanLabel: config/sanitization, Settings UI + refreshVisibility,
# target label discovery (Status Row, CurrentPlanCard, SideDrawer.BadgeLabel), typography & layout expansion,
# async Spotify mutation resilience, cell reuse safety, and zero-overhead Default launch.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-plan-label.XXXXXX")
cleanup() {
    defaults delete com.retrine.plan-label-check >/dev/null 2>&1 || true
    rm -rf "$OUT"
}
trap cleanup EXIT
defaults delete com.retrine.plan-label-check >/dev/null 2>&1 || true
SDK=$(xcrun --sdk macosx --show-sdk-path)
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
APP="$OUT/PlanLabelCheck.app"
mkdir -p "$APP/Contents/MacOS" "$OUT/home/Library/Preferences"
"$LOGOS" -c generator=internal "$SRC/Shared/PlanLabel/PlanLabel.x" > "$OUT/PlanLabel.m"

cat > "$OUT/assoc-probe.h" <<'HDR'
#import <objc/runtime.h>
extern id SGHarnessGetAssociatedObject(id object, const void *key);
#define objc_getAssociatedObject SGHarnessGetAssociatedObject
HDR

COMMON_CFLAGS=(
    -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -O0 -g
    -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations
    -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks"
    -I"$SRC" -I"$SRC/Shared/PlanLabel"
)

xcrun clang "${COMMON_CFLAGS[@]}" -include "$OUT/assoc-probe.h" \
    -c "$OUT/PlanLabel.m" -o "$OUT/PlanLabel.o"

xcrun clang "${COMMON_CFLAGS[@]}" \
    "$HERE/check.m" "$OUT/PlanLabel.o" "$SRC/Shared/PlanLabel/PlanLabelSettings.m" \
    "$SRC/Settings/SGModPage.m" "$SRC/Settings/SGPage.m" "$SRC/Settings/SGPageStyle.m" \
    "$SRC/Settings/SGGlowSwitch.m" \
    "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGLog.m" \
    "$SRC/Core/SGFlagForce.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGGlass.m" "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    "$HERE/../settings-search/search-attach-stub.m" \
    -Wl,-dead_strip \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/PlanLabelCheck"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PlanLabelCheck</string>
<key>CFBundleIdentifier</key><string>com.retrine.plan-label-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>PlanLabelScene</string>
</dict></array></dict></dict></dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null
export CFFIXED_USER_HOME="$OUT/home"
export TMPDIR="$OUT/home"
"$APP/Contents/MacOS/PlanLabelCheck" -AppleLanguages '(en)'
