#!/usr/bin/env python3
"""Extract SGPlayerAdvanceRepeat and SPTPlayerOptionOverrides shim for now-playing harness builds."""
import pathlib
import re
import sys

src = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])

player_state = (src / "Shared/Player/PlayerState.x").read_text()
matches = re.findall(r"^[^\n]*\bSGPlayerAdvanceRepeat\([^\n]*\) \{\n.*?^\}", player_state, re.M | re.S)
if len(matches) != 1:
    raise SystemExit(f"expected one complete definition of SGPlayerAdvanceRepeat, found {len(matches)}")
(out / "player-state-repeat.inc").write_text(matches[0] + "\n")

header = (src / "Headers/SPTPlayer.h").read_text()
if "@interface SPTPlayerOptionOverrides" in header:
    overrides = "@implementation SPTPlayerOptionOverrides\n@end\n"
else:
    # Support SRC=<older-checkout> before SPTPlayerOptionOverrides was added to Headers/SPTPlayer.h.
    overrides = (
        "@interface SPTPlayerOptionOverrides : NSObject\n"
        "@property (nonatomic, strong) NSNumber *shufflingContext;\n"
        "@property (nonatomic, strong) NSNumber *repeatingContext;\n"
        "@property (nonatomic, strong) NSNumber *repeatingTrack;\n"
        "@end\n"
        "@implementation SPTPlayerOptionOverrides\n"
        "@end\n"
    )
(out / "player-option-overrides.inc").write_text(overrides)
