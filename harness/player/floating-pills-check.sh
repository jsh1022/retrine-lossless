#!/bin/sh
# Scenario 5: FloatingElementsUnit reversible suppression, title-row video/audio switch icon,
# video surface identity, view reuse/restoration, authoritative hide setting, and empty-strip
# cover restoration (real PlayerTitle.x + PlayerLyricLine.x + VideoSwitch.x + FireControl.m).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-floating-pills.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
"$LOGOS" -c generator=internal "${PLAYER_TITLE_SOURCE:-$SRC/Redesigned/Player/PlayerTitle.x}" > "$OUT/PlayerTitle.m"
"$LOGOS" -c generator=internal "${PLAYER_LYRIC_LINE_SOURCE:-$SRC/Redesigned/Player/PlayerLyricLine.x}" > "$OUT/PlayerLyricLine.m"
"$LOGOS" -c generator=internal "${VIDEO_SWITCH_SOURCE:-$SRC/Shared/Player/VideoSwitch.x}" > "$OUT/VideoSwitch.m"
python3 -B - "${PLAYER_LYRICS_SOURCE:-$SRC/Redesigned/Player/PlayerLyrics.x}" "$OUT/PlayerLyricsUnits.x" <<'PY'
from pathlib import Path
import sys

src = Path(sys.argv[1]).read_text()
info_fn_start = src.index("static BOOL unitAttachedToLivePlayer(")
info_fn_end = src.index("static void durationUnitLaidOut(")
info_hook_start = src.index("%hook _TtC20NowPlaying_ModesImpl23InformationElementsUnit")
info_hook_end = src.index("%end", info_hook_start) + len("%end")
fl_start = src.index("%hook _TtC20NowPlaying_ModesImpl20FloatingElementsUnit")
fl_end = src.index("%end", fl_start) + len("%end")
unit_code = src[info_fn_start:info_fn_end] + "\n" + src[info_hook_start:info_hook_end] + "\n" + src[fl_start:fl_end]
preamble = "\n".join([
    '#import <UIKit/UIKit.h>',
    '#import <objc/message.h>',
    '#import <objc/runtime.h>',
    '#import "Core/SGCore.h"',
    '#import "Redesigned/Kit/SGRKit.h"',
    '#import "Redesigned/Player/Player.h"',
    'static char kTitleKey;',
    'static __weak UIView *sg_host, *sg_titleElement;',
    'static __weak UIViewController *sg_info, *sg_floating;',
    'UIViewController *fp_lyricsInfo(void) { return sg_info; }',
    'UIViewController *fp_lyricsFloating(void) { return sg_floating; }',
    'static inline void replace(void) {}',
    '%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController',
    '- (void)viewDidLayoutSubviews {',
    '    %orig;',
    '    UIView *host = ((UIViewController *)self).viewIfLoaded;',
    '    if (host.window) sg_host = host;',
    '}',
    '%end',
]) + "\n"
Path(sys.argv[2]).write_text(preamble + unit_code + "\n%ctor { if (SGRedesignedUI()) %init; }\n")
PY
"$LOGOS" -c generator=internal "$OUT/PlayerLyricsUnits.x" > "$OUT/PlayerLyricsUnits.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$SRC/Shared/Player" -I"$HERE" \
    -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$OUT/PlayerTitle.m" "$OUT/PlayerLyricLine.m" "$OUT/PlayerLyricsUnits.m" "$OUT/VideoSwitch.m" \
    "$HERE/floating-pills-check.m" \
    "$SRC/Redesigned/ContextMenu/FireControl.m" \
    "$SRC/Redesigned/Player/PlayerLyricFit.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Settings/SGPageStyle.m" "$SRC/Redesigned/Kit/SGRTokens.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" "$HERE/../no-restart.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.floatingpillscheck</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null 2>&1
HARNESS_LYRIC_LINE=0 "$APP/Contents/MacOS/Check"
HARNESS_LYRIC_LINE=1 "$APP/Contents/MacOS/Check"
