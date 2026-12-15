#!/bin/bash
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$1
STORE="$SRC/Shared/AnimatedArtwork/SGArtistLogos.m"
BINDING="$SRC/Redesigned/Artist/ArtistLogoBinding.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=(xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks"
    -fobjc-arc -I"$SRC" -I"$SRC/Shared/AnimatedArtwork" -I"$SRC/Redesigned/Artist")
"${CC[@]}" -Drenameat=fixtureRenameat -Dwrite=fixtureWrite -Dfsync=fixtureSync -Dunlinkat=fixtureUnlinkat \
    -Dfstat=fixtureFstat -Dfstatat=fixtureFstatat -DpostNotificationName=fixturePostNotificationName \
    -DSGArtistLogoForeground=fixtureForeground -c "${2:-$STORE}" -o "$OUT/store.o"
"${CC[@]}" -Dread=fixtureRead -Dwrite=fixtureWrite -DCGImageSourceCreateThumbnailAtIndex=fixtureThumbnail \
    -DCGImageSourceCreateImageAtIndex=fixtureMasterDecode -DcoordinateReadingItemAtURL=fixtureCoordinateReadingItemAtURL -Dcancel=fixtureCancel \
    -c "$SRC/Shared/AnimatedArtwork/SGArtistLogoMedia.m" -o "$OUT/media.o"
"${CC[@]}" -Ddispatch_async=fixtureBindingAsync -DSGArtistLogoRead=fixtureBindingRead -DbeginForArtist=offMainBeginForArtist \
    -c "${3:-$BINDING}" -o "$OUT/binding.o"
"${CC[@]}" '-DSG_VERSION="fixture"' "$SRC/App/About/AboutSettings.m" "$HERE/storage-fixture.m" "$HERE/check.m" \
    "$OUT/store.o" "$OUT/media.o" "$OUT/binding.o" -Wl,-dead_strip -framework UIKit -framework Foundation -framework CoreGraphics -framework ImageIO -lz \
    -framework Vision -framework CoreImage -framework CoreVideo \
    -o "$OUT/artist-logo-check"
