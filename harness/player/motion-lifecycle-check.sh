#!/bin/sh
# The player clip's lifecycle (issue #82), compiled from the production sources: PlayerField.x's visibility and
# close-pending state with its appearance hook bodies, transition-end observer and SGRPlayerConfigureField, and
# PlayerMotion.x's consumerVisible, brieflyUnseen, alreadyShowing, show, lifecycleChanged, beginTrack and the
# follower's found block with the %ctor's observer loop.
# Runs as a Mac Catalyst process with doubles for the clip's view, the follower and the poster; no simulator.
#   sh harness/player/motion-lifecycle-check.sh        (from the repository root; SRC=<tweak/Sources> for another tree)
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d /tmp/retrine-motion-lifecycle.XXXXXXXX)
trap 'rm -rf "$OUT"' EXIT
python3 - "$SRC/Redesigned/Player/PlayerField.x" "$SRC/Redesigned/Player/PlayerMotion.x" "$SRC/Shared/Player/PlayerEvents.x" "$OUT" <<'PY'
import pathlib
import re
import sys

field = pathlib.Path(sys.argv[1]).read_text()
motion = pathlib.Path(sys.argv[2]).read_text()
events = pathlib.Path(sys.argv[3]).read_text()
out = pathlib.Path(sys.argv[4])
STATE = "UIApplication.sharedApplication.applicationState"

def one(pattern, source, what):
    found = re.findall(pattern, source, re.M | re.S)
    if len(found) != 1:
        raise SystemExit(f"expected one {what}, found {len(found)}")
    return found[0]

# The visibility state, up to the morph's coverage hooks (Logos).
start = field.index("static __weak SGRArtworkField *sg_field;")
end = field.index("SGRArtworkField *SGRPlayerField(void)")
region = field[start:end]
for needed in ("BOOL SGRPlayerClosePending(void)", "static void visibilityChanged(void)"):
    if needed not in region:
        raise SystemExit(f"PlayerField.x: {needed} not in the visibility region")
region = re.sub(r"^%group.*?^%end\n%end\n", "", region, flags=re.M | re.S)
if re.search(r"%(hook|orig|group|end|init)", region):
    raise SystemExit("PlayerField.x: Logos left in the visibility region")

# The background controller's appearance hooks, their bodies without %orig.
hook = one(r"^%hook _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController\n(.*?)^%end", field, "background controller hook")
hooks = ["@interface FixtureFieldController : UIViewController @end\n@implementation FixtureFieldController"]
calls = []
for name in ("viewWillAppear", "viewDidAppear", "viewWillDisappear", "viewDidDisappear"):
    body = one(r"^- \(void\)" + name + r":\(BOOL\)animated \{\n(.*?)^\}", hook, name)
    body = body.replace("%orig;", f"[super {name}:animated];")
    hooks.append(f"- (void){name}:(BOOL)animated {{\n{body}\n}}\n")
    calls.append(f"static void field_{name}(void) {{ [fieldController {name}:YES]; }}")
hooks += ["@end\nstatic FixtureFieldController *fieldController;", *calls]
<<<<<<< HEAD
ended = one(r"^    \[NSNotificationCenter\.defaultCenter addObserverForName:SGPlayerTransitionEndedNotification .*?^    \}\];\n",
            field, "transition-end observer")
hooks.append("static void field_observe(void) {\n" + ended + "}\n")
=======
observers = [one(r"^    \[NSNotificationCenter\.defaultCenter addObserverForName:" + name + r" .*?^    \}\];\n",
                 field, name) for name in ("SGPlayerTransitionEndedNotification", "SGRPlayerVisibilityDidChangeNotification",
                                          "UIApplicationDidBecomeActiveNotification")]
observers.append(one(r"^    for \(NSNotificationName name in @\[UIApplicationWillResignActiveNotification, "
                     r"UIApplicationDidEnterBackgroundNotification\]\) \{\n"
                     r"        \[NSNotificationCenter\.defaultCenter addObserverForName:name .*?^    \}\n", field, "field resign observer loop"))
hooks.append("static void field_observe(void) {\n" + "".join(observers) + "}\n")
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
# What the field draws for a song without a clip, and the background kinds it is drawn from (Player.h).
configure = one(r"^static SGRPlayerBackgroundKind noClipFieldKind\(void\) \{\n.*?^\}\n\nvoid SGRPlayerConfigureField\(.*?^\}\n",
                field, "noClipFieldKind and SGRPlayerConfigureField")
header = pathlib.Path(sys.argv[1]).with_name("Player.h").read_text()
kinds = one(r"^typedef NS_ENUM\(NSInteger, SGRPlayerBackgroundKind\) \{\n.*?^\};\n", header, "SGRPlayerBackgroundKind")
(out / "kinds.inc").write_text(kinds)
(out / "field.inc").write_text((region + "\n" + "\n".join(hooks) + "\n" + configure).replace(STATE, "harnessAppState"))

parts = []
parts.append(one(r"^static BOOL sg_stageTakesCover;.*?^BOOL SGRPlayerCoverHidden\(void\) \{\n.*?^\}\n",
                 motion, "cover visibility policy"))
for pattern, what in (
        (r"^static BOOL consumerVisible\(void\) \{\n.*?^\}\n", "consumerVisible"),
        (r"^static BOOL brieflyUnseen\(void\) \{\n.*?^\}\n", "brieflyUnseen"),
        (r"^static BOOL alreadyShowing\(NSString \*track, NSURL \*file\) \{\n.*?^\}\n", "alreadyShowing"),
        (r"^static BOOL showStill\(void\) \{\n.*?^\}\n", "showStill"),
        (r"^static void show\(NSString \*track, NSURL \*file\) \{\n.*?^\}\n", "show"),
        (r"^static void lifecycleChanged\(NSNotificationName name\) \{\n.*?^\}\n", "lifecycleChanged"),
        (r"^BOOL SGRPlayerTrackHasNoClip\(void\) \{\n.*?^\}\n", "SGRPlayerTrackHasNoClip"),
        (r"^static BOOL beginTrack\(NSString \*track\) \{\n.*?^\}\n", "beginTrack")):
    parts.append(one(pattern, motion, what))
# The follower's answer for a walk, as a function.
found = one(r"^    \} found:\^\(NSString \*uri, NSURL \*file\) \{\n(.*?)^    \}\];\n", motion, "the follower's found block")
parts.append("static void motion_found(NSString *uri, NSURL *file) {\n" + found + "}\n")
loop = one(r"^    for \(NSNotificationName name in @\[UIApplicationWillResignActiveNotification.*?^    \}\n", motion, "lifecycle observer loop")
for name in ("UIApplicationWillResignActiveNotification", "UIApplicationDidBecomeActiveNotification",
             "UIApplicationDidEnterBackgroundNotification", "SGRPlayerVisibilityDidChangeNotification", "lifecycleChanged(note.name)"):
    if name not in loop:
        raise SystemExit(f"PlayerMotion.x: the lifecycle observers lack {name}")
parts.append("static void motion_observe(void) {\n" + loop + "}\n")
(out / "motion.inc").write_text("\n".join(parts).replace(STATE, "harnessAppState")
                               .replace("SGURIString(SGPlayerState().track.URI)", "harnessPlayingURI"))

events_start = events.index("NSString *const SGPlayerTransitionNotification")
events_end = events.index("\n%hook ", events_start)
events_code = events[events_start:events_end]
if re.search(r"%(hook|orig|group|end|init)", events_code):
    raise SystemExit("PlayerEvents.x: Logos left in the transition producer")
events_code = events_code.replace("NSString *const SGPlayerTransitionEndedNotification", "// defined above: SGPlayerTransitionEndedNotification")
events_code = events_code.replace('SGLog(@"player: %@ (%@)", what, unit.class);', "(void)what; (void)unit;")
(out / "events.inc").write_text(events_code)
PY
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Wno-unused-variable \
    -Wno-unused-function -I"$SRC" -I"$OUT" -I"$HERE/.." "$HERE/motion-lifecycle-check.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -o "$OUT/motion-lifecycle"
"$OUT/motion-lifecycle"
