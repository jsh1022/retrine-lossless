#!/usr/bin/env python3
"""Static regression for Spotify queue-history isolation and per-style limits."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
player = (ROOT / "tweak/Sources/Redesigned/Player/PlayerQueue.m").read_text()
history = (ROOT / "tweak/Sources/Redesigned/Player/PlayerHistory.m").read_text()
hooks = (ROOT / "tweak/Sources/Redesigned/Player/PlayerHistoryHooks.x").read_text()
header = (ROOT / "tweak/Sources/Redesigned/Player/PlayerHistory.h").read_text()

checks = {
    "legacy renderer uses the existing queue-history setting":
        "#define SGRKeyPlayerHistory SGRKeyPlayerQueueHistory" in header,
    "legacy renderer is limited to Spotify queue style":
        "SGRPlayerQueueStyle() == SGRPlayerQueueStyleSpotify" in history,
    "history fetch, refresh, and replay honor the shared setting and style gate":
        history.count("!historyEnabled()") >= 9 and "SGFlag(SGRKeyPlayerHistory, YES)" in history,
    "native queue hook is installed only for Spotify queue style":
        "SGInt(SGRKeyPlayerQueueStyle, SGRPlayerQueueStyleSpotify) != SGRPlayerQueueStyleSpotify" in hooks
        and "SGRPlayerQueueStyle() != SGRPlayerQueueStyleSpotify" in hooks,
    "Spotify sheet gets a 25-row cap while Apple Music remains at 10":
        "kHistoryRows = 10" in player and "kSpotifyHistoryRows = 25" in player
        and "NSUInteger historyLimit = !_musicStyle && SGRPlayerQueueStyle() == SGRPlayerQueueStyleSpotify" in player
        and "? kSpotifyHistoryRows : kHistoryRows;" in player,
    "history replay is allowed for Apple Music or explicitly selected Spotify style only":
        "group.history && (_musicStyle || SGRPlayerQueueStyle() == SGRPlayerQueueStyleSpotify)" in player,
    "replay does not run Apple Music carry or return-to-rest behavior in Spotify style":
        bool(re.search(r"if\s*\(_musicStyle\)\s*\{\s*\[self carryHistoryTo:spotify replaying:track\];\s*\[self returnToRest\];\s*\}", player)),
}

for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + ": " + name)
if not all(checks.values()):
    raise SystemExit(1)
