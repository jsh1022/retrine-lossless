#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sdk=$(xcrun --sdk macosx --show-sdk-path)
sh "$here/mode-source.sh" "$src" > "$out/SGUIMode.fixture.inc"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -I"$src" -I"$src/Core" -I"$out" "$here/ui-mode.m" "$src/Core/SGPrefs.m" -framework UIKit -framework Foundation -o "$out/mode"
suite="com.retrine.mode-check.$(uuidgen)"
for event in restart resign background background-launch timer; do
    "$out/mode" "$suite" "$event"
    "$out/mode" "$suite" verify-clean
done
for stage in loaded active boolean; do
    "$out/mode" "$suite" "$stage"
    "$out/mode" "$suite" recover
    "$out/mode" "$suite" verify-recovered
done
printf '%s\n' 'ui-mode: foreground recovery and all clean launches passed'
