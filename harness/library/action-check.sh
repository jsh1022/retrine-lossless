#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Redesigned/Library/LibraryRows.x" > "$out/LibraryRows.gen.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target arm64-apple-ios17.0-macabi -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Wno-deprecated-declarations -I"$src" -I"$src/Redesigned/Library" -I"$out" "$here/action-check.m" \
    "$src/Core/SGGlass.m" "$src/Core/SGLog.m" "$src/Core/SGViewTree.m" "$src/Redesigned/Kit/SGRGlass.m" "$src/Redesigned/Kit/SGRTokens.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -o "$out/library"
"$out/library"
