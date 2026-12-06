#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
export CFFIXED_USER_HOME="$out" __CFPREFERENCES_AVOID_DAEMON=1
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -target arm64-apple-ios17.0-macabi -sdk "$sdk" -Fsystem "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -warnings-as-errors -emit-library "$src/Shared/Player/DJQueueRowBridge.swift" "$here/QueueFixture.swift" \
    -Xlinker -install_name -Xlinker @rpath/libDJFixture.dylib -o "$out/libDJFixture.dylib"
for f in Shared/Player/DJQueue.x Shared/Player/PlayerState.x Native/Home/DJArtwork.x Redesigned/Home/DJArtwork.x; do
    name=$(basename "$f" .x)
    case $f in Native/*) name=Native$name;; Redesigned/*) name=Redesigned$name;; esac
    input="$src/$f"
    if [ "$name" = DJQueue ]; then input=${DJ_QUEUE_SOURCE:-$input}; fi
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$input" > "$out/$name.gen.m"
done
xcrun clang -target arm64-apple-ios17.0-macabi -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Werror -Wno-deprecated-declarations -I"$src" -I"$src/Shared/Player" -I"$out" \
    -I"$src/Redesigned/Home" "$out/NativeDJArtwork.gen.m" "$out/RedesignedDJArtwork.gen.m" \
    "$here/check.m" "$out/PlayerState.gen.m" "$src/Shared/Player/DJArtworkIdentity.m" \
    "$src/Shared/AdBlock/Protobuf.m" "$src/Core/SGViewTree.m" \
    "$src/Native/NowPlaying/DJQueueButton.m" "$src/Redesigned/NowPlaying/DJQueueButton.m" \
    -L"$out" -lDJFixture -Wl,-rpath,"$out" -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o "$out/dj-check"
for scenario in paired-table-first paired-other-first paired-main-wins review-terminal-owner review-worker-delivery review-fresh-passage review-hidden-selection review-pending-player review-reentrant-clear review-anchor-change review-physical-generation review-no-source review-ordinary-forward review-native-target platform rejection hidden-physical card-gesture determinate toolbar-deselect toolbar-reject nav-previous nav-kept nav-voice jump-redraw-manual jump-redraw-cancel replace-table-swipe replace-table-prefix natural-remove natural-copy crossing-mute crossing-reentry retry-pause retry-retired retire-overtake retire-expiry disjoint disjoint-prefetch paused-transitions paused-transitions-stalled forwarded toolbar-remove toolbar-up ordinary-partial ordinary-unmapped edits-async edits receipt receipt-async baseline replacements replacements-reverse replacements-leave replacements-reverse-leave landing copies copies-duplicate copies-stripped hand-write hand-relaunch physical-move prepared-match prepared-mismatch unconfirmed edit-lifetime remote-next native-set valid expired malformed uid uri context artwork; do
    "$out/dj-check" "$scenario" -AppleLanguages '(ko)'
done
