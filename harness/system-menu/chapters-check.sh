#!/bin/sh
# Scenario 6: Podcast Chapters in Redesigned "..." menu (real PlayerMenu.m + MenuLayout.m + ContextMenu.x
# + FireControl.m + PlayerLyricLine.x + en/ko Localizable.strings on Mac Catalyst).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
SRC=${SRC:-$ROOT/tweak/Sources}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
OUT=$(mktemp -d "${TMPDIR:-/tmp}/system-menu-chapters.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
"$LOGOS" -c generator=internal "${CONTEXT_MENU_SOURCE:-$SRC/Redesigned/ContextMenu/ContextMenu.x}" > "$OUT/ContextMenu.m"
"$LOGOS" -c generator=internal "${PLAYER_LYRIC_LINE_SOURCE:-$SRC/Redesigned/Player/PlayerLyricLine.x}" > "$OUT/PlayerLyricLine.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/ContextMenu" -I"$SRC/Redesigned/Player" -I"$SRC/Shared/Player" -I"$HERE/.." \
    -iquote "$SRC/Core" -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$OUT/ContextMenu.m" "$OUT/PlayerLyricLine.m" "$HERE/chapters-check.m" \
    "$SRC/Redesigned/Player/PlayerMenu.m" "$SRC/Redesigned/ContextMenu/MenuLayout.m" \
    "$SRC/Redesigned/ContextMenu/FireControl.m" "$SRC/Redesigned/ContextMenu/SGRContextMenuRows.m" \
    "$SRC/Redesigned/Player/PlayerLyricFit.m" "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" \
    "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Settings/SGPageStyle.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundleIdentifier</key><string>com.retrine.systemmenu.chapterscheck</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null 2>&1
RETRINE_BUNDLE="$ROOT/tweak/layout/Library/Application Support/Retrine.bundle" "$APP/Contents/MacOS/Check"
