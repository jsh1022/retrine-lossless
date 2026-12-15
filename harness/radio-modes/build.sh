#!/bin/sh
set -eu
cd "$(dirname "$0")"
OUT=${OUT:-build}
mkdir -p "$OUT"
python3 - "../../tweak/Sources/Shared/Player/PlayerState.x" "$OUT/player-state-repeat.inc" <<'PY'
import pathlib, re, sys
source = pathlib.Path(sys.argv[1]).read_text()
matches = re.findall(r"^[^\n]*\bSGPlayerAdvanceRepeat\([^\n]*\) \{\n.*?^\}", source, re.M | re.S)
if len(matches) != 1:
    raise SystemExit(f"expected one complete definition of SGPlayerAdvanceRepeat, found {len(matches)}")
pathlib.Path(sys.argv[2]).write_text(matches[0] + "\n")
PY
xcrun clang -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-unused-parameter -I "$OUT" -I ../shared/foundation -I ../../tweak/Sources \
    -framework Foundation check.m ../../tweak/Sources/Shared/AdBlock/RadioModes.m -o "$OUT/check"
"$OUT/check"
SG_RADIO_TEST_OFF=1 "$OUT/check"
