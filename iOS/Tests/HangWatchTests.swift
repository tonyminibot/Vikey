import XCTest

/// HangWatch (Keyboard/HangWatch.swift): a main thread that doesn't answer for a second is reported once, with the step
/// it was at, and again when it comes back; a process iOS put to sleep isn't a hang, but its sleep is noted (Z).
final class HangWatchTests: XCTestCase {
    private var reports: [String] = []
    private var pending: [(TimeInterval) -> Void] = []   // the main thread's answers, run when the test says so
    private var saved: ((Bool, String, Int) -> Void)!
    private var sleeps: [String] = []
    private var savedSlept: ((String, String, Int) -> Void)!

    override func setUp() {
        super.setUp()
        saved = HangWatch.report
        HangWatch.report = { [unowned self] stuck, step, ms in reports.append("\(stuck ? "stuck" : "back") \(step) \(ms)") }
        savedSlept = HangWatch.slept
        HangWatch.slept = { [unowned self] step, now, ms in sleeps.append("\(step) \(now) \(ms)") }
        HangWatch.reset()
    }

    override func tearDown() {
        HangWatch.report = saved
        HangWatch.slept = savedSlept
        HangWatch.reset()
        super.tearDown()
    }

    private func tick(_ t: TimeInterval) { HangWatch.check(now: t) { [unowned self] in pending.append($0) } }
    private func answer(at t: TimeInterval) { let p = pending; pending = []; p.forEach { $0(t) } }

    func testAMainThreadThatAnswersIsNeverReported() {
        for i in 0..<40 {
            let t = 100 + Double(i) * HangWatch.interval
            tick(t)
            answer(at: t + 0.02)
        }
        XCTAssertEqual(reports, [])
    }

    func testAStallIsReportedOnceWithItsStepThenWhenItEnds() {
        HangWatch.at("haptics")
        tick(100)                               // asked
        for i in 1...8 { tick(100 + Double(i) * HangWatch.interval) }   // 2 s without an answer
        HangWatch.at("up")                      // what the main thread did after: not where it was stuck
        answer(at: 118.5)
        XCTAssertEqual(reports, ["stuck haptics 1000", "back haptics 18500"])
        tick(118.75)
        answer(at: 118.8)
        XCTAssertEqual(reports.count, 2)
    }

    func testAStallThatNeverEndsIsStillReported() {
        HangWatch.at("appearing")
        for i in 0...40 { tick(200 + Double(i) * HangWatch.interval) }
        XCTAssertEqual(reports, ["stuck appearing 1000"])
    }

    func testAProcessIOSSuspendedIsNotAHang() {
        tick(100)                               // asked; then the whole process sleeps a minute
        tick(160)
        tick(160.25)
        XCTAssertEqual(reports, [])
        answer(at: 160.3)
        XCTAssertEqual(reports, [])
        XCTAssertEqual(sleeps, ["start start 60000"])   // Z: from which step, to which, how long
    }

    func testOnTimeTicksAreNoSleep() {
        HangWatch.at("appearing")
        for i in 0..<20 { let t = 100 + Double(i) * 0.25; tick(t); answer(at: t + 0.01) }
        XCTAssertEqual(sleeps, [])
        HangWatch.at("up")   // moved on before the late tick: the gap began at "appearing"
        tick(106.5)          // 1.75 s late
        XCTAssertEqual(sleeps, ["appearing up 1750"])
    }
}
