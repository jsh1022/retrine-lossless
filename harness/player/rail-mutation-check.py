"""Run the rail-tail mutations on a booted iPhone simulator."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CROSS = ("9.2.2", "920002054")
REPRESENTATIVE = ("9.2.0", "920002054")
CASES = {
    "independent-pair-matching": (
        [("!version || ![verified[version] isEqual:build]",
          "!version || !verified[version] || ![verified.allValues containsObject:build]")],
        f"{'/'.join(CROSS)} native"),
    "anchor-before-mounted-update": (
        [("if (mountedRail((UISlider *)self, rail)) placeRestingRail((UISlider *)self, rail);",
          "if (mountedRail((UISlider *)self, rail)) { anchorTail(rail, receiverModel((UISlider *)self, rail)); "
          "rail.modelUpdate = SGRRestingModel; placeRestingRail((UISlider *)self, rail); }")],
        "remounted tail cannot start a detached sample after replay"),
    "fraction-retirement": (
        [("rail.sampleRetired && sameTailSample(rail, model)) return;",
          "rail.sampleRetired && rail.sample.position / rail.sample.duration == model.position / model.duration) return;")],
        "resume at the paused position advances"),
    "native-during-apply": (
        [("if (rail.modelUpdate == SGRApplyingModel) return;", "")],
        "duplicate pending apply keeps the extrapolated cut before the queue turn"),
    "generation-after-reanchor": (
        [("if (rail.inputGeneration == generation) return NO;",
          "if (rail.inputGeneration != generation && !isfinite(rail.sampleTime)) { anchorTail(rail, receiverModel(slider, rail)); rail.inputGeneration = generation; }\n"
          "    if (rail.inputGeneration == generation) return NO;")],
        "foreground cannot reanchor the sample from before a hidden seek"),
    "native-eligibility": (
        [("fabsf((float)model.duration - (float)model.position)", "fabsf((float)model.duration - slider.value)")],
        "intermediate tail pixel before layout"),
    "changed-maximum-only": (
        [("scheduleRestingRail((UISlider *)self);",
          "if (value != ((UISlider *)self).maximumValue) scheduleRestingRail((UISlider *)self);")],
        "intermediate tail pixel before layout"),
    "queued-model": (
        [("if (rail.modelUpdate == SGRApplyingModel) rail.modelUpdate = SGRRestingModel;",
          "if (rail.modelUpdate == SGRApplyingModel) { rail.sample = model; rail.modelUpdate = SGRRestingModel; }")],
        "equal-length incoming model wins pending paint"),
    "largest-share": (
        [("BOOL rtl = reversedRail(slider);", "if (split.source == SGRModelSplit && track.size.width > 0) "
          "share = MAX(share, rail.fill.bounds.size.width/track.size.width);\n    BOOL rtl = reversedRail(slider);")],
        "intermediate tail pixel before layout"),
    "ignore-advancing": (
        [("BOOL advancing = !model.isBuffering &&", "BOOL advancing =")],
        "buffering stops extrapolation even with a rate"),
    "no-clamp": (
        [("MIN(position, model.duration) / model.duration", "position / model.duration")],
        "replacement clock clamps an overshooting tick to the endpoint"),
    "keep-link-on-reset": (
        [("SGRSliderModel920 model) {\n    [rail stopTail];", "SGRSliderModel920 model) {")],
        "old link survived a receiver model reset"),
    "suspend-on-inactive": (
        [("@[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification,",
          "@[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification,"),
         ("if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _appBackground = YES;",
          "if ([note.name isEqual:UIApplicationWillResignActiveNotification] || [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _appBackground = YES;")],
        "inactive visible rail keeps advancing"),
}

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--only", choices=CASES, action="append")
args = parser.parse_args()
with tempfile.TemporaryDirectory(prefix="rail-mutations-") as temp:
    work = Path(temp)
    sources = work / "tweak/Sources"
    shutil.copytree(ROOT / "tweak/Sources", sources)
    (work / "NativeDownloads").symlink_to(ROOT / "NativeDownloads", target_is_directory=True)
    target = sources / "Redesigned/Player/PlayerControls.x"
    pristine = target.read_text()
    env = dict(os.environ, SRC=str(sources), OUT=str(work / "build"), PLAYER_INCREMENTAL="1",
               SIMCTL_CHILD_HARNESS_SCENARIO="rail-tail", SIMCTL_CHILD_HARNESS_NO_ARTWORK="1")
    app = work / "build/PlayerHarness.app"

    def build(driver=HERE / "main.m"):
        subprocess.run(["sh", HERE / "build.sh"], env=dict(env, PLAYER_MAIN=str(driver)), check=True)

    def launch(pair, expectation=None):
        plist = app / "Info.plist"
        info = plistlib.loads(plist.read_bytes())
        info["CFBundleShortVersionString"], info["CFBundleVersion"] = pair
        plist.write_bytes(plistlib.dumps(info))
        subprocess.run(["xcrun", "simctl", "install", args.udid, app], check=True)
        child = env.copy()
        if expectation:
            child["SIMCTL_CHILD_HARNESS_RAIL_EXPECT"] = expectation
        return subprocess.run([sys.executable, HERE.parent / "sim-launch.py", args.udid, "com.vojta.playerharness"],
                              env=child, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def check_pair(pair, expectation):
        run = launch(pair, expectation)
        step = f"{'/'.join(pair)} {expectation}"
        if run.returncode or not any(step in line and "-- ok" in line for line in run.stdout.splitlines()):
            sys.exit(f"{step}: expected measured rail cut, got status {run.returncode}\n{run.stdout}")
        print(f"{step}: PASS", flush=True)

    if not args.only:
        build()
        for pair in (("9.1.90", "919002269"), REPRESENTATIVE, ("9.2.2", "920202587"), ("9.2.4", "920402656")):
            check_pair(pair, "advance")
        for pair in (CROSS, ("9.3.0", "930000001")):
            check_pair(pair, "native")
        driver = (HERE / "main.m").read_text()
        for name, old, new in (
            ("other-class", "@interface _TtCO17NowPlaying_ECMKit11ProgressBar6Slider :",
             "#define _TtCO17NowPlaying_ECMKit11ProgressBar6Slider HarnessOtherSlider\n"
             "@interface HarnessOtherSlider :"),
            ("missing-ivar", "void *seekHandler;", "void *otherHandler;"),
            ("wrong-offset", "void *seekHandler;", "void *padding, *seekHandler;"),
        ):
            if driver.count(old) != 1:
                sys.exit(f"{name}: receiver fixture site is not unique: {old}")
            fixture = work / f"{name}.m"
            fixture.write_text(driver.replace(old, new))
            build(fixture)
            check_pair(REPRESENTATIVE, "native")

    for name in args.only or CASES:
        edits, symptom = CASES[name]
        text = pristine
        for old, new in edits:
            if text.count(old) != 1:
                sys.exit(f"{name}: mutation site is not unique: {old}")
            text = text.replace(old, new)
        target.write_text(text)
        build()
        run = launch(CROSS, "native") if name == "independent-pair-matching" else launch(REPRESENTATIVE)
        if run.returncode != 1 or not any(symptom in line and ("-- WRONG" in line or "[harness] FAIL " in line)
                                           for line in run.stdout.splitlines()):
            sys.exit(f"{name}: expected {symptom!r}, got status {run.returncode}\n{run.stdout}")
        print(f"{name}: caught by {symptom}", flush=True)
