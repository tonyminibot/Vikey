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
        var lastStep = "start"     // the step at the last tick: where a gap in the ticks began
        var sleeps = 0             // Z lines written by this process (capped)
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static let queue = DispatchQueue(label: "vikey.hangwatch", qos: .utility)
    private static var timer: DispatchSourceTimer?   // main thread only

    /// Where reports go: `stuck` when the main thread has been away `ms` at `step`, then not stuck once it's back.
    static var report: (_ stuck: Bool, _ step: String, _ ms: Int) -> Void = { stuck, step, ms in
        LaunchRecorder.hang(stuck: stuck, step: step, ms: ms)
    }

    /// Where gaps go: the watch's own ticks stopped for `ms`, from `step` (the step at the tick before) to `now`. Most
    /// likely iOS suspended the whole process; a starved background queue would look the same. Tony's build 91
    /// Spotlight freezes had no hang: was Vikey's process stopped while iOS didn't show it? (Z lines)
    static var slept: (_ step: String, _ now: String, _ ms: Int) -> Void = { step, now, ms in
        LaunchRecorder.slept(step: step, now: now, ms: ms)
    }
    static let sleepsLogged = 40
    /// The step the main thread is at now.
    static func at(_ step: String) { state.withLock { $0.step = step } }

    /// Off under XCTest: the tests open many keyboards, and drive the watch themselves.
    private static let on = NSClassFromString("XCTestCase") == nil

    /// From when the keyboard loads (main thread).
    static func start() {
        guard on, timer == nil else { return }
        state.withLock { $0 = State(step: $0.step, sleeps: $0.sleeps) }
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
        // Reports go out under the lock: "back" can't be written before its "stuck" (CodeRabbit on #185). report()
        // only queues the write.
        let ask = state.withLock { s -> Bool in
            // a late tick: the whole process was asleep (iOS suspends a keyboard off screen), not only its main thread
            if s.lastTick > 0, now - s.lastTick > interval * 4, s.stuckAt == nil {
                s.asked = nil
                if s.sleeps < sleepsLogged { s.sleeps += 1; slept(s.lastStep, s.step, Int((now - s.lastTick) * 1000)) }
            }
            s.lastTick = now
            s.lastStep = s.step
            guard let a = s.asked else { s.asked = now; return true }
            if s.stuckAt == nil, now - a >= limit {
                s.stuckAt = s.step
                report(true, s.step, Int((now - a) * 1000))
            }
            return false
        }
        guard ask else { return }
        answer { t in
            state.withLock { s in
                if let step = s.stuckAt, let a = s.asked { report(false, step, Int((t - a) * 1000)) }
                s.asked = nil
                s.stuckAt = nil
            }
        }
    }

    /// Tests: a fresh watch.
    static func reset() { state.withLock { $0 = State() } }
}
