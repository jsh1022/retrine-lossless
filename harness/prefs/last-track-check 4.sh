#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
bundle_id="app.retrine.last-track.check.$(uuidgen | tr '[:upper:]' '[:lower:]')"
app="$out/LastTrackCheck.app"
exe="$app/Contents/MacOS/last-track-check"
cleanup() {
    if [ -x "$exe" ]; then "$exe" cleanup >/dev/null 2>&1 || true; fi
    rm -rf "$out"
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>last-track-check</string>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$sdk" \
    -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    -I"$src" -I"$src/Core" -I"$src/Shared/Player" \
    "$here/last-track.m" "$src/Shared/Player/SGLastTrack.m" "$src/Core/SGPrefs.m" \
    -framework UIKit -framework CoreGraphics -framework Foundation -o "$exe"
"$exe" seed-legacy
"$exe" write-and-die
"$exe" verify-cold-launch
printf '%s\n' 'last-track: isolation, observer count, legacy read and cold-launch restart passed'
