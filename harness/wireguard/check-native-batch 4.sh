#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sgwg-native-batch.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
xcrun clang -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-unused-parameter -I "$ROOT/tweak/Sources" \
  "$ROOT/harness/wireguard/native-batch.m" "$ROOT/tweak/Sources/Core/SGLog.m" \
  "$ROOT/tweak/Sources/Shared/WireGuard/SGWGAdmission.m" \
  -framework Foundation -framework Network -o "$WORK/native-batch"
for mode in \
  5a-no-pooling \
  5b-shared-partial \
  6a-missing-shared \
  6b-uninspectable-shared-metadata \
  6b-uninspectable-shared-magic \
  6c-empty-inspectable-shared \
  scan-reduction; do
  "$WORK/native-batch" "$mode"
done
