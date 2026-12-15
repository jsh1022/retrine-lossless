#!/bin/bash
# Run under the simulator lock with a booted iOS 26+ simulator UDID.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios26.0-simulator" -fobjc-arc \
    -I"$src" "$here/accent.m" "$src/Redesigned/Kit/SGRGlass.m" \
    "$src"/Core/{SGGlass,SGGlassTouch,SGViewTree,SGLegacyGlass,SGPrefs,SGLog}.m \
    -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o "$out/check"
for raw in 3 0 1 2; do
    xcrun simctl spawn "$1" "$out/check" -spotifyglass.redesign.glass.tint "$raw"
done
xcrun simctl spawn "$1" "$out/check" -spotifyglass.redesign.glass.tint 3 -solid YES
xcrun simctl spawn "$1" "$out/check" -spotifyglass.redesign.glass.tint 3 -legacy YES -spotifyglass.redesign.legacyglass YES
