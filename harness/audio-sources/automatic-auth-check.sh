#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$(mktemp -d /private/tmp/vitrine-automatic-auth.XXXXXX)"
trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT/module-cache"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
clang -fobjc-arc -fblocks -Wall -Wextra -Werror -Wno-unused-parameter \
  -isysroot "$SDK" -fmodules-cache-path="$OUT/module-cache" \
  -I"$ROOT/tweak/Sources" \
  "$ROOT/harness/audio-sources/automatic-auth.m" \
  "$ROOT/tweak/Sources/Shared/AudioSources/SGHostedAuthPolicy.m" \
  -framework Foundation -o "$OUT/check"
"$OUT/check" "$OUT/interaction.json"
node "$ROOT/harness/audio-sources/automatic-auth.js" "$OUT/interaction.json"
