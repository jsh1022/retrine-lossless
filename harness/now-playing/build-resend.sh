#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
SRC=${SRC:-"$HERE/../../tweak/Sources"}
OUT=${OUT:-"$HERE/build-resend"}
mkdir -p "$OUT"
# Like the Logos harness, compile the owner unchanged except for unavailable platform boundaries.
# Replace the ActivityKit transport and UIKit assertion, not the queue or its send loop.
python3 - "$SRC/Shared/LiveActivity/LiveActivityBridge.swift" "$HERE/resend-check.swift" "$OUT/check.swift" <<'PY'
import pathlib, sys
source, fixture, output = map(pathlib.Path, sys.argv[1:])
text = source.read_text()
queue = text[text.index("    private enum Change:"):text.index("    // In the background, iOS lets")]
delay = text[text.index("    private static func quietForASecond"):text.index("    // Both senders share an assertion")]
delay = delay.replace("Task.sleep(nanoseconds: 1_000_000_000)", "HarnessClock.sleep()")
sender = text[text.index("    private actor BackgroundTime"):text.index("    // Single execution owner")]
owner = '''final class SGLiveActivityBridge {
private typealias State = HarnessState
private static let log = Logger()
private static let ending = OSAllocatedUnfairLock(initialState: Set<String>())
private static func update(_ id: String, _ content: ActivityContent<HarnessState>) async { await HarnessTransport.update(id) }
private static func end(_ ids: [String]) async { HarnessTransport.dismissed.continuation.yield(ids) }
''' + queue + delay + sender + '\n}'
output.write_text(fixture.read_text().replace("// PRODUCTION", owner))
# Use the shipping state, initializer and budget on macOS without ActivityKit.
shared = source.with_name("LiveActivityShared.swift").read_text()
attributes = shared[shared.index("struct SGLyricsAttributes:"):shared.index("// The same activity under a second name.")]
attributes = attributes.replace(": ActivityAttributes", "")
fitted = text[text.index("    // Single execution owner"):text.index("    // A new activity can only be requested")]
fitted = fitted.replace("@MainActor private static ", "").replace("JSONEncoder()", "CountingEncoder()")
bridge = text[text.index("    @objc public static func show(view:"):text.index("        let effectiveStaleAfter")]
bridge = bridge.replace("@objc public static func show", "func budgetedState").replace("-> Bool", "-> State?")
bridge = bridge.replace("return false", "return nil")
bridge += "    return state\n}\n"
test = fixture.with_name("state-budget.swift").read_text()
output.with_name("budget.swift").write_text(test.replace("// PRODUCTION STATE AND BUDGET", attributes + fitted + bridge))
PY
xcrun swiftc -parse-as-library "$OUT/check.swift" -o "$OUT/resend"
"$OUT/resend" --dismiss
"$OUT/resend" --quiet
"$OUT/resend"
xcrun swift "$OUT/budget.swift"
