import XCTest
@testable import DictationCore

final class DictationTests: XCTestCase {
    func testHold() {
        var s = Session()
        XCTAssertEqual(s.send(.down(0)), .start)
        XCTAssertEqual(s.send(.up(0.5)), .transcribe(1))
        XCTAssertEqual(s.send(.resolved(1)), .deliver)
        XCTAssertEqual(s.send(.resolved(1)), .none)
        XCTAssertEqual(s.phase, .idle)
    }
    func testHandsFree() {
        var s = Session()
        s.send(.down(1))
        XCTAssertEqual(s.send(.up(1.12)), .lock)
        XCTAssertEqual(s.phase, .locked)
        XCTAssertEqual(s.send(.down(2)), .transcribe(1))
        XCTAssertEqual(s.send(.up(2.1)), .none)
    }
    func testSpaceLock() {
        var s = Session()
        s.send(.down(1))
        XCTAssertEqual(s.send(.lock), .lock)
        XCTAssertEqual(s.send(.up(2)), .none)
        XCTAssertEqual(s.send(.finish), .transcribe(1))
    }
    func testCancelMidProcessingThenNewSession() {
        var s = Session()
        s.send(.down(1))
        s.send(.up(2))
        XCTAssertEqual(s.send(.cancel), .abort)
        XCTAssertEqual(s.send(.down(3)), .start)
        XCTAssertEqual(s.send(.up(4)), .transcribe(2))
        XCTAssertEqual(s.send(.resolved(1)), .none)
        XCTAssertEqual(s.send(.resolved(2)), .deliver)
    }
    func testRepeatedDownAndLateUp() {
        var s = Session()
        s.send(.down(1))
        XCTAssertEqual(s.send(.down(1.1)), .none)
        s.send(.cancel)
        XCTAssertEqual(s.send(.up(2)), .none)
        XCTAssertEqual(s.send(.finish), .none)
        XCTAssertEqual(s.phase, .idle)
    }
    func testMixed() {
        XCTAssertEqual(Transcript.render(" 今天开会用 SwiftUI 6.2！\n", traditional: true), "今天開會用 SwiftUI 6.2！")
        XCTAssertEqual(Transcript.render("MacBook’s USB-C port", traditional: true), "MacBook’s USB-C port")
        XCTAssertEqual(Transcript.render("开会", traditional: false), "开会")
    }
    func testTerms() {
        let terms = "get hub = GitHub\nui = UI\nc++ = C++\nfoo = $1\n=ignore\ninvalid"
        XCTAssertEqual(Transcript.render("打開Get Hub，build ui c++ foo", traditional: true, dictionary: terms),
                       "打開GitHub，build UI C++ $1")
    }
    func testModelManifest() {
        let files = ModelFile.required
        XCTAssertEqual(files.reduce(0) { $0 + $1.bytes }, 529766194)
        XCTAssertEqual(Set(files.map(\.path)).count, 11)
        XCTAssertTrue(files.allSatisfy { $0.sha256.count == 64 && !$0.path.contains("..") })
    }
    func testMeter() {
        var wave = Waveform()
        wave.tick(rms: 0)
        XCTAssertEqual(wave.bars.max(), 3)
        for _ in 0..<30 { wave.tick(rms: 1) }
        XCTAssertLessThanOrEqual(wave.bars.max()!, 26)
        XCTAssertGreaterThan(wave.bars.max()!, 25)
        for _ in 0..<35 { wave.tick(rms: 0) }
        XCTAssertLessThan(wave.bars.max()!, 3.01)
    }

    func testDictionaryCompatibilityAndCorrection() throws {
        let term = try XCTUnwrap(Term("辛辛那提示", "辛辛那提市"))
        let entries = [term, try XCTUnwrap(Term("equals", "a=b"))]
        let stored = Term.store(entries)
        XCTAssertEqual(Term.parse(stored), entries)
        XCTAssertEqual(Transcript.render("在俄亥俄州辛辛那提示以北约15英里", traditional: true,
                                          dictionary: stored), "在俄亥俄州辛辛那提市以北約15英里")
        XCTAssertNil(Term("=", "new"))
        XCTAssertNil(Term("hello", " "))
        XCTAssertNil(Term("a\nb", "c"))
    }
}
