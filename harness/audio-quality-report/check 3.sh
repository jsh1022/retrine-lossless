#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/../../tweak/Sources"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/audio-quality-report.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
sed '/^static void hideBadge/,$d' "$SRC/Shared/Player/AudioQuality.x" > "$OUT/report.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -DSG_DRIVER=1 \
    -I"$OUT" -I"$SRC" -I"$SRC/Shared/Player" "$HERE/main.m" "$SRC/Shared/Player/AudioQualityRules.m" \
    -framework UIKit -framework Foundation -o "$OUT/report"
"$OUT/report"
