#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
APP="$out/Route.app"
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${FOOTER_SOURCE:-$src/Redesigned/Player/PlayerFooter.x}" > "$out/PlayerFooter.gen.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${CONNECT_SOURCE:-$src/Redesigned/Player/PlayerConnectVolume.x}" > "$out/Connect.m"
xcrun clang -target arm64-apple-ios17.0-macabi -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Wno-deprecated-declarations -I"$src" -I"$src/Redesigned/Player" -I"$out" \
    "$here/route-check.m" "$out/Connect.m" "$src/Shared/Navigation/TabIcons.m" "$src/Redesigned/Kit/SGRGlyph.m" "$src/Redesigned/Kit/SGRTokens.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework Symbols -framework AVFoundation \
    -o "$APP/Contents/MacOS/route"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>route</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.route-check</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign -f -s - "$APP"
"$APP/Contents/MacOS/route"
