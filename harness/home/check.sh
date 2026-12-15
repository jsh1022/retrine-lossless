#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/home-following.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/Following.app"
mkdir -p "$APP/Contents/MacOS"
for unit in HomeHeader HomeSections; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Home/$unit.x" > "$OUT/$unit.m"
done
SDK=$(xcrun --sdk macosx --show-sdk-path)
cc() {
    xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
        -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -Wno-unused-function -I"$SRC" -I"$SRC/Redesigned/Home" -I"$HERE/.." "$@"
}
cc -DSGRHomeArtworkSlots=unusedSlots -DSGRHomeLook=unusedLook -DSGRedesignAvailable=unusedAvailability -DSGGlassPaneKind=unusedPane \
    -c "$HERE/../home-podcasts/stubs.m" -o "$OUT/glass.o"
cc "$HERE/check.m" "$HERE/../scene.m" "$OUT/glass.o" "$OUT/HomeHeader.m" "$OUT/HomeSections.m" "$SRC/Redesigned/Home/HomeShelves.m" \
    "$HERE/playing-colour.m" "$HERE/../shared/bars-player.m" "$SRC/Redesigned/Kit/SGRPlayingColour.m" \
    "$SRC/Redesigned/Kit/SGRRestyle.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPalette.m" \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework CoreText -framework Foundation \
    -o "$APP/Contents/MacOS/Following"
plutil -create xml1 "$APP/Contents/Info.plist"
plutil -insert CFBundleExecutable -string Following "$APP/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string com.retrine.home.following "$APP/Contents/Info.plist"
plutil -insert CFBundleVersion -string 1 "$APP/Contents/Info.plist"
plutil -insert UIApplicationSceneManifest -json '{"UISceneConfigurations":{"UIWindowSceneSessionRoleApplication":[{"UISceneDelegateClassName":"SGRHarnessScene"}]}}' "$APP/Contents/Info.plist"
codesign -f -s - "$APP"
"$APP/Contents/MacOS/Following"
"$APP/Contents/MacOS/Following" -harness.legacy YES
"$APP/Contents/MacOS/Following" -spotifyglass.redesign.home.playingColor YES
"$APP/Contents/MacOS/Following" -harness.lookOff YES -spotifyglass.redesign.home.look NO
