#!/bin/sh
# Production session and playback observer; no account or live network.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/retrine-sponsorblock.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT HUP INT TERM
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -I"$SRC" \
    "$HERE/main.m" "$SRC/Shared/SponsorBlock/SponsorBlockModel.m" \
    "$SRC/Shared/SponsorBlock/SponsorBlockPrefs.m" \
    "$SRC/App/About/SGDiagnosticRedaction.m" "$SRC/Core/SGPrefs.m" \
    "$SRC/Shared/SponsorBlock/SponsorBlockAPI.m" \
    -framework Foundation -o "$BUILD/sponsorblock"
"$BUILD/sponsorblock" "$HERE/segments.json"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/SponsorBlock/SponsorBlockPlayback.x" > "$BUILD/SponsorBlockPlayback.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun --sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall \
    -I"$SRC" -I"$SRC/Shared/SponsorBlock" -I"$BUILD" "$HERE/playback.m" \
    "$SRC/Shared/SponsorBlock/SponsorBlockModel.m" "$SRC/Shared/SponsorBlock/SponsorBlockPrefs.m" \
    -framework UIKit -framework Foundation -o "$BUILD/playback"
"$BUILD/playback" "$HERE/segments.json"
