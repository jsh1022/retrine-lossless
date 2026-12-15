#!/bin/sh
set -eu
DEVICE=${1:?pass a booted iOS simulator UDID}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC="$HERE/../../tweak/Sources"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/keep-paused-output.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/SpeedPitch.x" > "$OUT/SpeedPitch.m"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc -O1 \
    -I"$SRC" -I"$SRC/Shared/Player" -I"$OUT" -Wno-deprecated-declarations \
    "$HERE/keep-paused-output.m" "$SRC/Shared/Player/SGMixerLimit.m" "$SRC/Shared/Player/SGTimePitch.m" \
    "$SRC/Core/SGRebind.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGFlagForce.m" \
    -framework UIKit -framework Foundation -framework AVFoundation -framework AudioToolbox -framework QuartzCore \
    -o "$OUT/keep-paused-output"
xcrun simctl spawn "$DEVICE" "$OUT/keep-paused-output"
