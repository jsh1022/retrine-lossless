#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
export CFFIXED_USER_HOME="$out"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${SPEED_SOURCE:-$src/Shared/Player/SpeedPitch.x}" > "$out/SpeedPitch.gen.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Player/SpeedPitchMenu.x" > "$out/Menu.gen.m"
xcrun clang -target arm64-apple-ios17.0-macabi -isysroot "$sdk" -fobjc-arc \
    -DAudioComponentInstanceNew=RestoreCreate -DAudioUnitSetParameter=RestoreParameter -DAudioUnitReset=RestoreReset \
    -c "$src/Shared/Player/SGTimePitch.m" -o "$out/dsp.o"
xcrun clang -target arm64-apple-ios17.0-macabi -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Wno-deprecated-declarations -I"$out" -I"${SONGS_DIR:-$src/Shared/Player}" -I"$src/Shared/Player" -I"$src" \
<<<<<<< HEAD
    "$here/restore-check.m" "$src/Shared/Lossless/SGPCMReplacement.m" "$out/Menu.gen.m" "$src/Core/SGViewTree.m" "$here/../shared/lyrics-pip-disabled.m" "$out/dsp.o" \
=======
    "$here/restore-check.m" "$src/Shared/Player/SGMixerLimit.m" "$src/Shared/Lossless/SGPCMReplacement.m" "$out/Menu.gen.m" "$src/Core/SGViewTree.m" "$here/../shared/lyrics-pip-disabled.m" "$out/dsp.o" \
    "$here/../shared/player-panel-disabled.m" \
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    -framework AudioToolbox -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o "$out/restore"
for order in dj-mute report mixer manual race rollback seek neutral anchor continuity notification follows direct reconnect commit-generation dormant; do
    "$out/restore" "dev.retrine.restore.$(basename "$out")" "$order"
done
