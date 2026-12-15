#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1%/}"
PLIST="$APP/Info.plist"
shopt -s nullglob

names=()
pids=()
for png in "$ROOT"/icons/*.png; do
  name="$(basename "$png" .png)"
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "icon names are letters, digits, _ and - only: $png" >&2; exit 1; }
  names+=("$name")
  (
    sips -s format png -z 120 120 "$png" --out "$APP/$name@2x.png" >/dev/null
    sips -s format png -z 180 180 "$png" --out "$APP/$name@3x.png" >/dev/null
    sips -s format png -z 152 152 "$png" --out "$APP/$name@2x~ipad.png" >/dev/null
  ) &
  pids+=("$!")
done

status=0
if [ "${#pids[@]}" -gt 0 ]; then
  for pid in "${pids[@]}"; do
    wait "$pid" || status=1
  done
fi
[ "$status" = 0 ] || exit "$status"

if [ "${#names[@]}" -gt 0 ]; then
  python3 -B - "$PLIST" "${names[@]}" <<'PY'
import plistlib, sys
from pathlib import Path

plist_path = Path(sys.argv[1])
names = sys.argv[2:]
raw = plist_path.read_bytes()
fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist00") else plistlib.FMT_XML
data = plistlib.loads(raw)
for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
    icons = data.get(key)
    if not isinstance(icons, dict):
        continue
    alt = icons.get("CFBundleAlternateIcons")
    if not isinstance(alt, dict):
        alt = {}
        icons["CFBundleAlternateIcons"] = alt
    for name in names:
        alt[name] = {"CFBundleIconFiles": [name]}
with plist_path.open("wb") as f:
    plistlib.dump(data, f, fmt=fmt)
PY
fi
