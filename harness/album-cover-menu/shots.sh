#!/bin/sh
# Screenshots of the album cover's menu and its sheets (shots.m), in an iPhone 17 Pro simulator clone made for the
# run and deleted after it, into OUT: album-cover-<state>.png for each state below, or for those STATES names.
#     sh harness/album-cover-menu/shots.sh <OUT>
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$1
mkdir -p "$OUT"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/album-cover-shots.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
APP=$WORK/AlbumCoverShots.app
mkdir -p "$APP"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -isysroot "$SDK" -fobjc-arc -Wall -Werror -Wno-deprecated-declarations \
    -I"$SRC" "$HERE/shots.m" "$HERE/../scene.m" "$SRC/Redesigned/Album/AlbumCoverMenu.m" "$SRC/Core/SGGlass.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework CoreGraphics -framework QuartzCore -framework PhotosUI -framework UniformTypeIdentifiers \
    -o "$APP/AlbumCoverShots"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AlbumCoverShots</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.albumcovershots</string>
<key>CFBundleName</key><string>AlbumCoverShots</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST

SOURCE=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == "iPhone 17 Pro"))')
UDID=$(xcrun simctl clone "$SOURCE" "AlbumCoverShots-$$")
trap 'xcrun simctl delete "$UDID"; rm -rf "$WORK"' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" > /dev/null
xcrun simctl install "$UDID" "$APP"
for state in ${STATES:-menu-automatic menu-chosen editions-loading editions-rows editions-picking editions-empty editions-failed failure progress}; do
    python3 "$HERE/shot.py" "$UDID" app.retrine.harness.albumcovershots "$OUT" "$state"
done
xcrun simctl shutdown "$UDID"
