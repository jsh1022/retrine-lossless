#!/usr/bin/env python3
"""Run selected Player UI scenarios against one build; use a booted UDID or create a simulator."""
import argparse
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--udid", help="use this booted simulator instead of creating one")
<<<<<<< HEAD
parser.add_argument("scenarios", nargs="+", choices=["settings", "automix", "artwork", "artwork-unowned", "still", "cd", "share", "share-system", "timerow", "rail-tail", "sponsorblock", "seek", "volumebar", "preview", "preview-tap", "preview-pending", "autoviz", "shuffle", "heat", "landscape-owner", "cold-still", "cold-colors", "background-sheet", "sheet-photo", "sheet-photo-sound"])
=======
parser.add_argument("--device", help="simulator device type suffix when creating a simulator (default: iPhone-17-Pro, or iPad-Pro-13-inch-M5 for iPad scenarios)")
parser.add_argument("scenarios", nargs="+", choices=["lyrics-wake", "lyrics-wake-title", "lyrics-wake-plain", "settings", "automix", "artwork", "artwork-unowned", "still", "cd", "share", "share-system", "timerow", "rail-tail", "sponsorblock", "seek", "volumebar", "preview", "preview-tap", "preview-pending", "lyrics-open", "lyrics-open-offline", "lyrics-wide-offline", "cover-empty-strip", "cover-strip-preview", "autoviz", "shuffle", "heat", "landscape-owner", "landscape-motion", "motion", "renderer", "cold-still", "cold-colors", "background-sheet", "sheet-photo", "sheet-photo-sound"])
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
args = parser.parse_args()

def terminate(signum, frame):
    raise SystemExit(128 + signum)

signal.signal(signal.SIGTERM, terminate)
with tempfile.TemporaryDirectory(prefix="player-ui-") as work:
    work = Path(work)
    subprocess.run(["sh", str(HERE / "build.sh")],
                   env=dict(os.environ, OUT=str(work / "build")), check=True)
    if set(args.scenarios) & {"settings", "still", "autoviz", "preview", "cold-still", "cold-colors", "background-sheet", "sheet-photo-sound"}:
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc",
                        str(HERE / "settings-clip.m"), "-framework", "Foundation",
                        "-framework", "AVFoundation", "-framework", "CoreMedia",
                        "-framework", "CoreVideo", "-o", str(work / "settings-clip")], check=True)
        subprocess.run([str(work / "settings-clip"), str(work / "clip.mp4")], check=True)
        subprocess.run([str(work / "settings-clip"), str(work / "square.mp4"), "square"], check=True)
    udid = args.udid
    if not udid:
        runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))
        runtime = next(r["identifier"] for r in reversed(runtimes["runtimes"])
                       if r["isAvailable"] and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"))
        if args.device:
            device_type = f"com.apple.CoreSimulator.SimDeviceType.{args.device}"
        elif args.scenarios == ["lyrics-wide-offline"]:
            devicetypes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devicetypes", "-j"]))
            device_type = next(d["identifier"] for d in devicetypes["devicetypes"]
                               if d["identifier"].startswith("com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch"))
        else:
            device_type = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
        udid = subprocess.check_output(["xcrun", "simctl", "create", f"PlayerUI-{os.getpid()}",
                                       device_type, runtime], text=True).strip()
    try:
        if not args.udid:
            subprocess.run(["xcrun", "simctl", "boot", udid], check=True)
            subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True)
        subprocess.run(["xcrun", "simctl", "install", udid, str(work / "build/PlayerHarness.app")], check=True)
        for name, option in [("APPEARANCE", "appearance"), ("CONTENT_SIZE", "content_size")]:
            if name in os.environ:
                subprocess.run(["xcrun", "simctl", "ui", udid, option, os.environ[name]], check=True)
        for scenario in args.scenarios:
            env = dict(os.environ, SIMCTL_CHILD_HARNESS_SCENARIO=scenario,
                       SIMCTL_CHILD_HARNESS_CANVAS_FILE=str(work / "clip.mp4"),
                       SIMCTL_CHILD_HARNESS_SQUARE_FILE=str(work / "square.mp4"))
            if scenario in ("timerow", "rail-tail", "volumebar", "sponsorblock"):
                env["SIMCTL_CHILD_HARNESS_NO_ARTWORK"] = "1"
            app = subprocess.run([sys.executable, HERE.parent / "sim-launch.py", udid, "com.vojta.playerharness"],
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", env=env)
            verdict = None
            for line in app.stdout.splitlines():
                print(line, flush=True)
                result = re.search(rf"{scenario} checks: (\d+) of (\d+) right -- (PASS|FAIL)", line)
                if result:
                    verdict = result.group(3)
            if verdict != "PASS" or app.returncode:
                raise SystemExit(f"FAILED: player {scenario}: {verdict or 'no verdict'}, app status {app.returncode}")
    finally:
        if not args.udid:
            try:
                subprocess.run(["xcrun", "simctl", "shutdown", udid], check=True)
            finally:
                subprocess.run(["xcrun", "simctl", "delete", udid], check=True)
