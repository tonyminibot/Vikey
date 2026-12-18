import Foundation
import os

/// The main thread stuck for over a second: an H line in the launch log (D71) that says at which step, written from a
/// background thread, so it's there even when the main thread never comes back. Tony, 2026-12-18: in Spotlight a new
/// keyboard sometimes took 18 s to come up, once never, with the last keys frozen on screen meanwhile; the log could
/// only say it was between loading (C) and showing (O).
///
///     2026-12-18 10:31:08 H pid=73066 stuck at=haptics for=1000ms
///     2026-12-18 10:31:25 H pid=73066 back at=haptics after=18176ms
///
/// The main thread is asked to answer every quarter of a second while the keyboard is loaded; `at(_:)` marks the steps
/// that call into iOS. No typed text: only step names and times.
enum HangWatch {
    /// How long the main thread may not answer before it counts.
    static let limit: TimeInterval = 1.0
    static let interval: TimeInterval = 0.25

    struct State {
        var step = "start"
        var asked: TimeInterval?   // when the main thread was asked to answer, and hasn't yet
        var stuckAt: String?       // the step it was at when reported stuck
        var lastTick: TimeInterval = 0
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static let queue = DispatchQueue(label: "vikey.hangwatch", qos: .utility)
    private static var timer: DispatchSourceTimer?   // main thread only

    /// Where reports go: `stuck` when the main thread has been away `ms` at `step`, then not stuck once it's back.
    static var report: (_ stuck: Bool, _ step: String, _ ms: Int) -> Void = { stuck, step, ms in
        LaunchRecorder.hang(stuck: stuck, step: step, ms: ms)
    }

    /// The step the main thread is at now.
    static func at(_ step: String) { state.withLock { $0.step = step } }

    /// Off under XCTest: the tests open many keyboards, and drive the watch themselves.
    private static let on = NSClassFromString("XCTestCase") == nil

    /// From when the keyboard loads (main thread).
    static func start() {
        guard on, timer == nil else { return }
        state.withLock { $0 = State(step: $0.step) }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(50))
        t.setEventHandler { check(now: ProcessInfo.processInfo.systemUptime) }
        t.resume()
        timer = t
    }

    /// Until it goes away (main thread): off screen, iOS soon suspends the process.
    static func stop() {
        timer?.cancel()
        timer = nil
    }

    /// One tick of the watch (on its queue; tests call it directly). `answer` runs its block on the main thread, with
    /// the time it ran.
    static func check(now: TimeInterval, answer: (@escaping (TimeInterval) -> Void) -> Void = { f in
        DispatchQueue.main.async { f(ProcessInfo.processInfo.systemUptime) }
    }) {
        let (ask, stuck) = state.withLock { s -> (Bool, (step: String, ms: Int)?) in
            // a late tick: the whole process was asleep (iOS suspends a keyboard off screen), not only its main thread
            if s.lastTick > 0, now - s.lastTick > interval * 4, s.stuckAt == nil { s.asked = nil }
            s.lastTick = now
            guard let a = s.asked else { s.asked = now; return (true, nil) }
            guard s.stuckAt == nil, now - a >= limit else { return (false, nil) }
            s.stuckAt = s.step
            return (false, (s.step, Int((now - a) * 1000)))
        }
        if let stuck { report(true, stuck.step, stuck.ms) }
        guard ask else { return }
        answer { t in
            let back = state.withLock { s -> (step: String, ms: Int)? in
                defer { s.asked = nil; s.stuckAt = nil }
                guard let step = s.stuckAt, let a = s.asked else { return nil }
                return (step, Int((t - a) * 1000))
            }
            if let back { report(false, back.step, back.ms) }
        }
    }

    /// Tests: a fresh watch.
    static func reset() { state.withLock { $0 = State() } }
}
