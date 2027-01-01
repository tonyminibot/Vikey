import XCTest
import UIKit

/// Settings › Number row (D80): 1 to 0 above the letters, each digit over its letter (1 over Q … 0 over P). The
/// keyboard is a row taller on every page, so it keeps one height: the 123 and #+= pages spread their rows over it.
final class NumberRowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        DuoLayout.screenForTests = CGSize(width: 402, height: 874)
        KeyboardView.splitPref = false; KeyboardView.langStyle = 1
    }
    override func tearDown() {
        KeyboardView.numberRow = false; KeyboardView.barOn = false; KeyboardView.splitPref = false; KeyboardView.dictationOn = false
        KeyboardView.searchTop = nil; KeyboardView.portraitWidthForTests = nil; DuoLayout.screenForTests = nil
        super.tearDown()
    }

    private func keyboard(width W: CGFloat = 402, layer: KeyboardView.Layer = .letters, globe: Bool = false) -> KeyboardView {
        let kb = KeyboardView(frame: CGRect(x: 0, y: 0, width: W, height: KeyboardView.keyboardHeight(compactHeight: false, width: W)))
        kb.showsGlobe = globe
        kb.layer_ = layer
        kb.layoutIfNeeded()
        return kb
    }
    private func all(_ kb: KeyboardView, _ c: String) -> [CGRect] {
        kb.capFramesForTests.filter { $0.kind == .char(c) }.map(\.frame).sorted { $0.minX < $1.minX }
    }
    private func space(_ kb: KeyboardView) -> CGRect? { kb.capFramesForTests.first { $0.kind == .space }?.frame }
    /// Every key inside the view, none on another.
    private func checkKeys(_ kb: KeyboardView, _ what: String) {
        let frames = kb.capFramesForTests.map(\.frame)
        for f in frames { XCTAssertTrue(kb.bounds.insetBy(dx: -0.5, dy: -0.5).contains(f), "\(what): \(f) outside \(kb.bounds)") }
        for i in frames.indices { for j in frames.indices where j > i {
            XCTAssertFalse(frames[i].insetBy(dx: 0.5, dy: 0.5).intersects(frames[j]), "\(what): \(frames[i]) on \(frames[j])")
        } }
    }
    /// Each digit right over its letter, one row up; the letters a row lower than without the number row.
    private func checkDigits(_ kb: KeyboardView, over before: KeyboardView, _ what: String) throws {
        let q0 = try XCTUnwrap(all(before, "q").first, what), a0 = try XCTUnwrap(all(before, "a").first, what)
        let pitch = a0.minY - q0.minY
        XCTAssertEqual(kb.bounds.height, before.bounds.height + pitch, accuracy: 0.01, "\(what): one row taller")
        for (d, l) in zip("1234567890", "qwertyuiop") {
            let digits = all(kb, String(d)), letters = all(kb, String(l))
            XCTAssertEqual(digits.count, 1, "\(what): \(d) once")
            let dg = try XCTUnwrap(digits.first, what), lt = try XCTUnwrap(letters.first, what)
            XCTAssertEqual(dg.minX, lt.minX, accuracy: 0.01, "\(what): \(d) over \(l)")
            XCTAssertEqual(dg.width, lt.width, accuracy: 0.01, "\(what): \(d) as wide as \(l)")
            XCTAssertEqual(dg.height, lt.height, accuracy: 0.01, "\(what): \(d) as tall as \(l)")
            XCTAssertEqual(lt.minY - dg.minY, pitch, accuracy: 0.01, "\(what): \(l) a row below \(d)")
            XCTAssertEqual(dg.minY, q0.minY, accuracy: 0.01, "\(what): the digits where the top row was")
        }
        let s0 = try XCTUnwrap(space(before), what), s = try XCTUnwrap(space(kb), what)
        XCTAssertEqual(s.minY - s0.minY, pitch, accuracy: 0.01, "\(what): the space bar a row lower")
        XCTAssertEqual(s.size, s0.size, "\(what): the space bar's size")
        XCTAssertEqual(kb.bounds.height - s.maxY, before.bounds.height - s0.maxY, accuracy: 0.01, "\(what): the bottom inset")
        checkKeys(kb, what)
    }

    func testOffByDefault() {
        XCTAssertEqual(VKSettings.defaultValues[VKSettings.Key.numberRow] as? Bool, false)
        XCTAssertTrue(all(keyboard(), "1").isEmpty)
    }

    func testDigitsOverTheLetters() throws {
        for bar in [true, false] { for W in [375, 402, 440] as [CGFloat] {
            KeyboardView.barOn = bar
            KeyboardView.numberRow = false
            let before = keyboard(width: W)
            KeyboardView.numberRow = true
            try checkDigits(keyboard(width: W), over: before, "W \(W) bar \(bar)")
        } }
    }

    /// The 123 and #+= pages: no second row of digits, and the keyboard keeps the letters page's height.
    func testOtherPagesKeepTheHeight() throws {
        for bar in [true, false] {
            KeyboardView.barOn = bar
            KeyboardView.numberRow = true
            let letters = keyboard()
            let ls = try XCTUnwrap(space(letters))
            for layer in [KeyboardView.Layer.numbers, .symbols] {
                let kb = keyboard(layer: layer)
                let what = "\(layer) bar \(bar)"
                XCTAssertEqual(kb.bounds.height, letters.bounds.height, what)
                XCTAssertLessThanOrEqual(all(kb, "1").count, 1, "\(what): one 1 at most")
                let s = try XCTUnwrap(space(kb), what)
                XCTAssertEqual(s.maxY, ls.maxY, accuracy: 0.6, "\(what): the bottom row ends where the letters page's does")
                checkKeys(kb, what)
            }
        }
    }

    /// The iPhone Duo, folded and open, and split: the digits follow the letters' layout there too.
    func testDuo() throws {
        KeyboardView.barOn = true
        for (screen, W) in [(CGSize(width: 466, height: 678), CGFloat(452)), (CGSize(width: 669, height: 951), 655), (CGSize(width: 951, height: 669), 801)] {
            for split in [false, true] where !split || screen.width > screen.height {
                DuoLayout.screenForTests = screen
                KeyboardView.splitPref = split
                KeyboardView.numberRow = false
                let before = keyboard(width: W, globe: true)
                KeyboardView.numberRow = true
                let kb = keyboard(width: W, globe: true)
                let what = "Duo \(screen) split \(split)"
                if split {   // G and V twice; the digits over QWERT and YUIOP
                    XCTAssertEqual(all(kb, "g").count, 2, what)
                    for (d, l) in zip("1234567890", "qwertyuiop") {
                        let dg = try XCTUnwrap(all(kb, String(d)).first, what), lt = try XCTUnwrap(all(kb, String(l)).first, what)
                        XCTAssertEqual(dg.minX, lt.minX, accuracy: 0.01, "\(what): \(d) over \(l)")
                    }
                    checkKeys(kb, what)
                } else {
                    try checkDigits(kb, over: before, what)
                }
            }
        }
    }

    /// A touch just under a digit types the digit: the space-after-a-word rule is for the row right above the space
    /// bar (a touch just under B still gives the space).
    func testDigitsDontTypeSpace() throws {
        KeyboardView.numberRow = true
        KeyboardView.tapModelOn = false; defer { KeyboardView.tapModelOn = true }
        let kb = keyboard()
        kb.wordEnds = { _ in true }
        let five = try XCTUnwrap(all(kb, "5").first), b = try XCTUnwrap(all(kb, "b").first)
        XCTAssertEqual(kb.key(at: CGPoint(x: five.midX, y: five.maxY + 2))?.kind, .char("5"))
        XCTAssertEqual(kb.key(at: CGPoint(x: b.midX, y: b.maxY + 2))?.kind, .space)
    }

    /// Voice input on: the mic stays in the strip, above the number row, on nothing.
    func testWithVoiceMic() throws {
        KeyboardView.barOn = true; KeyboardView.dictationOn = true; KeyboardView.numberRow = true
        let kb = keyboard()
        kb.dark = false; kb.languageShort = "VI"; kb.languageTitle = "Tiếng Việt"; kb.layoutIfNeeded()
        XCTAssertFalse(kb.micButton.isHidden)
        let one = try XCTUnwrap(all(kb, "1").first), zero = try XCTUnwrap(all(kb, "0").first)
        XCTAssertLessThanOrEqual(kb.micButton.frame.maxY, one.minY, "the mic is above the digits")
        XCTAssertLessThanOrEqual(kb.micButton.frame.maxX, kb.bounds.maxX)
        XCTAssertGreaterThan(kb.micButton.frame.minX, zero.minX - 60, "at the strip's right end")
        checkKeys(kb, "voice + number row")
        let img = UIGraphicsImageRenderer(bounds: kb.bounds).image { ctx in
            UIColor(red: 0.82, green: 0.83, blue: 0.86, alpha: 1).setFill(); ctx.fill(kb.bounds)
            kb.layer.render(in: ctx.cgContext)
        }
        try? FileManager.default.createDirectory(atPath: "/tmp/claude-501/numberrow", withIntermediateDirectories: true)
        try? img.pngData()?.write(to: URL(fileURLWithPath: "/tmp/claude-501/numberrow/voice_numberrow.png"))
    }

    /// Emoji search lays the letters out under its field: no number row there, nor in its height.
    func testNotInEmojiSearch() {
        KeyboardView.numberRow = true
        let tall = KeyboardView.keyboardHeight(compactHeight: false)
        KeyboardView.searchTop = 52
        XCTAssertLessThan(KeyboardView.keyboardHeight(compactHeight: false), tall)
        XCTAssertTrue(all(keyboard(), "1").isEmpty)
    }

    /// Pictures for a look (and the pull request): letters and 123, light and dark.
    func testRender() {
        KeyboardView.barOn = true
        KeyboardView.numberRow = true
        try? FileManager.default.createDirectory(atPath: "/tmp/claude-501/numberrow", withIntermediateDirectories: true)
        for dark in [false, true] { for layer in [KeyboardView.Layer.letters, .numbers] {
            let kb = keyboard(layer: layer, globe: false)
            kb.dark = dark
            kb.languageShort = "VI"; kb.languageTitle = "Tiếng Việt"
            kb.layoutIfNeeded()
            let img = UIGraphicsImageRenderer(bounds: kb.bounds).image { ctx in
                (dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.83, blue: 0.86, alpha: 1)).setFill(); ctx.fill(kb.bounds)
                kb.layer.render(in: ctx.cgContext)
            }
            try? img.pngData()?.write(to: URL(fileURLWithPath: "/tmp/claude-501/numberrow/\(layer)_\(dark ? "dark" : "light").png"))
        } }
    }
}
