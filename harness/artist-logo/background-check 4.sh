#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d "${TMPDIR:-/tmp}/logo-background.XXXXXX")
trap 'rm -rf "$out"' EXIT
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios16.0-macabi" -fobjc-arc -Werror=unguarded-availability-new \
    -Wno-deprecated-declarations -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I"$src" -I"$src/Shared/AnimatedArtwork" "$here/background-check.m" \
    "$src/Shared/AnimatedArtwork/SGArtistLogos.m" "$src/Shared/AnimatedArtwork/SGArtistLogoMedia.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework CoreImage -framework Vision \
    -framework CoreVideo -framework ImageIO -o "$out/check"
"$out/check" "$out"
