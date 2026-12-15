#!/usr/bin/env python3
"""Run the artist hidden releases contract (hidden-releases-check.h) on a simulator of its own, deleted afterwards."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def main():
    workspace = Path(tempfile.mkdtemp(prefix="artist-hidden-releases-"))
    device = None
    try:
        run("sh", str(ROOT / "harness/artist/build.sh"), env=dict(os.environ, HARNESS_BUILD_DIR=str(workspace)), cwd=ROOT)
        runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "available", "-j"], text=True))
        runtime = next(r["identifier"] for r in runtimes["runtimes"] if r["platform"] == "iOS")
        device = subprocess.check_output([
            "xcrun", "simctl", "create", "Artist hidden releases check",
            "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", runtime], text=True).strip()
        run("xcrun", "simctl", "boot", device)
        run("xcrun", "simctl", "bootstatus", device, "-b")
        run("xcrun", "simctl", "install", device, str(workspace / "ArtistHarness.app"))
        result = subprocess.run([
            "xcrun", "simctl", "launch", "--console", "--terminate-running-process", device, "com.vojta.artistharness",
            "verify-hidden-releases", "-AppleLanguages", "(en)",
            "-spotifyglass.redesign.artist.logo", "NO", "-spotifyglass.redesign.artist.motion", "NO"],
            capture_output=True, text=True, timeout=120)
        log = result.stdout + result.stderr
        print(log, flush=True)
        if result.returncode or "[harness] PASS artist hidden releases:" not in log or "[harness] FAIL" in log:
            raise SystemExit(f"hidden releases check failed ({result.returncode})")
    finally:
        try:
            if device:
                devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "-j"], text=True))
                state = next(d["state"] for group in devices["devices"].values() for d in group if d["udid"] == device)
                if state != "Shutdown":
                    run("xcrun", "simctl", "shutdown", device)
                run("xcrun", "simctl", "delete", device)
        finally:
            shutil.rmtree(workspace)


if __name__ == "__main__":
    main()
