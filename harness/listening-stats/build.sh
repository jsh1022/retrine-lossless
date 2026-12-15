#!/bin/sh
# Builds the listening stats harness for the Mac: SGPlayLog.m as the tweak compiles it, and main.m.
set -e
cd "$(dirname "$0")"
OUT=${BUILD_DIR:-build}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
xcrun clang -fobjc-arc -O2 -Wall -Werror -I ../../tweak/Sources -framework Foundation \
    main.m ../../tweak/Sources/Shared/ListeningStats/SGPlayLog.m ../../tweak/Sources/Shared/ListeningStats/SGTopCharts.m \
    ../../tweak/Sources/Shared/ListeningStats/SGRecap.m ../../tweak/Sources/Core/SGLocalize.m -o "$OUT/listening-stats"
SRC=$(cd ../../tweak/Sources && pwd)
SDK=$(xcrun --sdk macosx --show-sdk-path)
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/ListeningStats/ListeningStats.x" > "$OUT/ListeningStats.m"
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -O2 -Wall -Werror \
    -I"$SRC" -I"$SRC/Shared/ListeningStats" recorder.m "$OUT/ListeningStats.m" \
    "$SRC/Shared/ListeningStats/SGPlayLog.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework Foundation "$SRC/Core/SGDataRoot.m" -o "$OUT/recorder"
# The recorder checks count plays from an empty log, so every run starts from an empty home. Without
# the daemon bypass, cfprefsd would write the "recorder" defaults to the real ~/Library/Preferences.
rm -rf "$OUT/recorder-home"
mkdir -p "$OUT/recorder-home"
__CFPREFERENCES_AVOID_DAEMON=1 CFFIXED_USER_HOME="$OUT/recorder-home" "$OUT/recorder"
album_clang() {
    xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
        -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -O2 -Wall \
        -I"$SRC" -I"$SRC/Redesigned/Album" "$@"
}
for unit in AlbumRows AlbumPlaysMenu; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Album/$unit.x" > "$OUT/$unit.m"
done
# Reuse the menu harness's Spotify cell, sheet and Kit doubles, not its fake counter or entry point.
album_clang -Wno-deprecated-declarations -Dmain=MenuFixtureMain -DSGRAlbumPlayCount=MenuFixtureCount \
    -DSGRAlbumPlayCountsDidChangeNotification=MenuFixtureNotification -c ../ui-refinements/menu-check.m -o "$OUT/menu-fixture.o"
album_clang -Werror -Wno-deprecated-declarations -DSGR_ALBUM_COUNT_PROBE album-plays.m "$SRC/Redesigned/Album/AlbumPlays.m" \
    "$OUT"/AlbumRows.m "$OUT"/AlbumPlaysMenu.m "$OUT/menu-fixture.o" \
    "$SRC/Redesigned/Album/AlbumSpotifyCounts.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Redesigned/Kit/SGRPlayingBarsView.m" ../shared/bars-player.m \
    "$SRC/Redesigned/Album/AlbumPlaysPlace.m" "$SRC/Redesigned/Album/AlbumPlaysText.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGDataRoot.m" \
    "$SRC/Shared/ListeningStats/SGPlayLog.m" "$SRC/Core/SGLocalize.m" \
    -framework QuartzCore -framework CoreGraphics -framework UIKit -framework Foundation -o "$OUT/album-plays"
for scenario in headless lazy burst append merge erase row menu; do
    place=1
    if [ "$scenario" = menu ]; then place=2; fi
    "$OUT/album-plays" "$scenario" -spotifyglass.redesign.album.playCounts.place "$place" -AppleLanguages '(en)' -AppleLocale en_US
done
