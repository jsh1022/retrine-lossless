import Foundation
import os

struct ActivityContent<T: Sendable>: Sendable { let state: T }

struct HarnessState: Equatable, Sendable {
    var title: String
    var line: String = ""
    var nextLine: String = ""
    var translation: String? = nil
}

final class BackgroundTask {
    static let ended = AsyncStream<Void>.makeStream()
    let valid = true
    func end() { Self.ended.continuation.yield(()) }
}

enum HarnessTransport {
    static let dismissed = AsyncStream<[String]>.makeStream()
    static let cancelled = AsyncStream<String>.makeStream()
    static let started = AsyncStream<String>.makeStream()
    static let cancellations = OSAllocatedUnfairLock(initialState: [String]())
    static let gates = OSAllocatedUnfairLock(initialState: [String: CheckedContinuation<Void, Never>]())
    static func update(_ id: String) async {
        await withTaskCancellationHandler {
            // Unlike Task.sleep, a system call need not return when cancelled.
            await withCheckedContinuation { continuation in
                gates.withLock { $0[id] = continuation }
                started.continuation.yield(id)
            }
        } onCancel: {
            cancellations.withLock { $0.append(id) }
            cancelled.continuation.yield(id)
        }
    }
    static func release(_ id: String) { gates.withLock { $0.removeValue(forKey: id) }?.resume() }
}

enum HarnessClock {
    struct Waiting {
        var continuation: CheckedContinuation<Void, Error>?
        var cancelled = false
    }
    static let waiting = OSAllocatedUnfairLock(initialState: Waiting())
    static let sleeps = OSAllocatedUnfairLock(initialState: 0)
    static let started = AsyncStream<Void>.makeStream()
    static func sleep() async throws {
        sleeps.withLock { $0 += 1 }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                waiting.withLock { state in
                    if state.cancelled { continuation.resume(throwing: CancellationError()) }
                    else { state.continuation = continuation }
                }
                started.continuation.yield(())
            }
        } onCancel: {
            waiting.withLock { state in
                state.cancelled = true
                state.continuation?.resume(throwing: CancellationError())
                state.continuation = nil
            }
        }
    }
    static func release() {
        waiting.withLock { state in
            state.cancelled = false
            state.continuation?.resume()
            state.continuation = nil
        }
    }
}

// The build inserts the production queue and deferred resend here, replacing only the sleep boundary.
// PRODUCTION

extension SGLiveActivityBridge {
    static func checkQuietTransition() async {
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            fputs("FAIL quiet-transition reliability check timed out\n", stderr)
            exit(1)
        }
        var sending = HarnessTransport.started.stream.makeAsyncIterator()
        var slept = HarnessClock.started.stream.makeAsyncIterator()
        var idle = BackgroundTask.ended.stream.makeAsyncIterator()
        let panel = HarnessState(title: "Stable Panel")
        func sleepCount() -> Int { HarnessClock.sleeps.withLock { $0 } }

        // Foreground panel establishes lastSent with quiet == false and schedules no resend.
        queue(.update("card", ActivityContent(state: panel), background: false, quiet: false))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 0 else {
            fputs("FAIL foreground send must not schedule a background resend\n", stderr)
            exit(1)
        }

        // First lock on the same panel adopts the quiet stale policy with identical content.state:
        // needsSecondCopy must admit the bounded 1-second reliability copy despite unchanged state.
        queue(.update("card", ActivityContent(state: panel), background: true, quiet: true))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await slept.next()
        HarnessClock.release()
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 1 else {
            fputs("FAIL first quiet lock must schedule exactly one bounded resend\n", stderr)
            exit(1)
        }

        // A second identical update already under the quiet policy does not schedule another copy.
        queue(.update("card", ActivityContent(state: panel), background: true, quiet: true))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 1 else {
            fputs("FAIL repeated identical quiet update must not schedule a second copy\n", stderr)
            exit(1)
        }

        // Returning to foreground restores the 60-second stale policy on the same unchanged panel;
        // locking again must still recognize the quiet transition and admit the reliability copy.
        queue(.update("card", ActivityContent(state: panel), background: false, quiet: false))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 1 else {
            fputs("FAIL foreground return must not schedule a background resend\n", stderr)
            exit(1)
        }

        queue(.update("card", ActivityContent(state: panel), background: true, quiet: true))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await slept.next()
        HarnessClock.release()
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 2 else {
            fputs("FAIL second lock after foreground return must admit bounded reliability copy\n", stderr)
            exit(1)
        }

        // Foreground lyrics send records its state so a subsequent background active line-only
        // change (quiet == false) skips the bounded second copy.
        let firstLine = HarnessState(title: "Lyrics", line: "First")
        queue(.update("card", ActivityContent(state: firstLine), background: false, quiet: false))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 2 else { exit(1) }

        let secondLine = HarnessState(title: "Lyrics", line: "Second")
        queue(.update("card", ActivityContent(state: secondLine), background: true, quiet: false))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 2 else {
            fputs("FAIL active lyric line-only change must skip the bounded second copy\n", stderr)
            exit(1)
        }

        // Quiet lyric transition and subsequent quiet line change both keep the reliability copy.
        let thirdLine = HarnessState(title: "Lyrics", line: "Third")
        queue(.update("card", ActivityContent(state: thirdLine), background: true, quiet: true))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await slept.next()
        HarnessClock.release()
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 3 else { exit(1) }

        let fourthLine = HarnessState(title: "Lyrics", line: "Fourth")
        queue(.update("card", ActivityContent(state: fourthLine), background: true, quiet: true))
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await slept.next()
        HarnessClock.release()
        guard await sending.next() == "card" else { exit(1) }
        HarnessTransport.release("card")
        await idle.next()
        guard sleepCount() == 4 else { exit(1) }

        timeout.cancel()
        print("PASS quiet-policy transition admits bounded background resend across lock-foreground-lock while skipping redundant copies")
    }

    static func check() async {
        if CommandLine.arguments.contains("--quiet") {
            await checkQuietTransition()
            return
        }
        let dismiss = CommandLine.arguments.contains("--dismiss")
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            fputs("FAIL ActivityKit send/cancellation did not complete\n", stderr)
            exit(1)
        }
        let old = Task { await quietForASecond(since: 0) }
        var started = HarnessClock.started.stream.makeAsyncIterator()
        await started.next()
        func update(_ id: String) {
            queue(.update(id, ActivityContent(state: HarnessState(title: id)), background: false, quiet: false))
        }
        update("old")
        guard await old.value == false else {
            fputs("FAIL obsolete activity was admitted for resend\n", stderr)
            exit(1)
        }
        var sending = HarnessTransport.started.stream.makeAsyncIterator()
        let first = await sending.next()
        var cancelled = HarnessTransport.cancelled.stream.makeAsyncIterator()
        if dismiss {
            // Disable stops the producer; this is the final enqueue. The first
            // update ignores cancellation and stays in transport until released.
            queue(.end(["card"], background: false))
            var ended = HarnessTransport.dismissed.stream.makeAsyncIterator()
            guard await ended.next() == ["card"], await cancelled.next() == "old" else { exit(1) }
            HarnessTransport.release("old")
            timeout.cancel()
            print("PASS dismissal delivered past a stalled update without another enqueue")
            return
        }
        update("replacement")
        let second = await sending.next()
        guard first == "old", second == "replacement", await cancelled.next() == "old" else { exit(1) }
        update("next")
        // If another sender is allowed through, the second call gets cancelled
        // instead of draining the pending change when released.
        guard HarnessTransport.cancellations.withLock({ $0 }) == ["old"] else {
            fputs("FAIL stalled send must be cancelled without cancelling its replacement\n", stderr)
            exit(1)
        }
        HarnessTransport.release("replacement")
        guard await sending.next() == "next" else { exit(1) }
        HarnessTransport.release("old")
        HarnessTransport.release("next")
        timeout.cancel()
        print("PASS stuck sender cancelled, only one successor admitted")
        print("PASS newer ActivityKit change cancels deferred resend without advancing its clock")
    }
}

@main struct Check {
    static func main() async { await SGLiveActivityBridge.check() }
}
