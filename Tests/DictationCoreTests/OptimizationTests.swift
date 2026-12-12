import XCTest
@testable import DictationCore

final class OptimizationTests: XCTestCase {
    func testModelPolicy() {
        XCTAssertEqual(ModelPolicy.adaptive.idleSeconds(recent: false, constrained: false), 90)
        XCTAssertEqual(ModelPolicy.adaptive.idleSeconds(recent: true, constrained: false), 300)
        XCTAssertEqual(ModelPolicy.responsive.idleSeconds(recent: true, constrained: true), 30)
        XCTAssertEqual(ModelPolicy.compact.idleSeconds(recent: false, constrained: true), 0)
    }
    func testRealPauseWins() {
        let rate = SpeechBuffer.rate
        var audio = [Float](repeating: 0.15, count: 23 * rate)
        let gap = (19 * rate)..<(20 * rate)
        audio.replaceSubrange(gap, with: repeatElement(0, count: gap.count))
        var buffer = SpeechBuffer()
        let split = buffer.push(audio)
        XCTAssertTrue(gap.contains(split?.count ?? 0))
        XCTAssertEqual((split ?? []) + buffer.pending, audio)
    }
    func testNoPauseIsBounded() {
        var buffer = SpeechBuffer()
        let block = [Float](repeating: 0.5, count: 16_000)
        for _ in 0..<32 { XCTAssertNil(buffer.push(block)) }
        XCTAssertNotNil(buffer.push(block))
        XCTAssertLessThan(buffer.pending.count, 16000 * 7)
    }
    func testFullLengthNoDuplicateOrLostSamples() {
        var buffer = SpeechBuffer()
        var decoded = 0
        var generated = 0
        let rate = SpeechBuffer.rate
        func check(_ data: [Float]) {
            for value in data {
                if Float((decoded / rate) % 31) != value { XCTFail("Sample order changed"); return }
                decoded += 1
            }
        }
        for tick in 0..<600 {
            let data = Array(repeating: Float(tick % 31), count: rate)
            generated += data.count
            if let part = buffer.push(data) { check(part) }
            XCTAssertLessThan(buffer.pending.count, 34 * rate)
        }
        check(buffer.pending)
        XCTAssertEqual(decoded, generated)
    }
    func testSentenceJoin() {
        XCTAssertEqual(SpeechBuffer.join([" 明天", "開會。", "請帶", "MacBook", "和筆。"]), "明天開會。請帶 MacBook 和筆。")
        XCTAssertEqual(SpeechBuffer.join(["Hello", ",", " world.", "Next."]), "Hello, world. Next.")
    }
    func testProtectLiteralsAndNames() {
        let raw = "嗯，明天开SwiftUI的会! \u{60}app.main\u{60} hello@swift.org https://test.example/SwiftUI"
        XCTAssertEqual(Transcript.render(raw, traditional: true, dictionary: "SwiftUI = Swift UI\nswift = WRONG\napp = Wrong", clean: true),
                       "明天開 Swift UI 的會！ \u{60}app.main\u{60} hello@swift.org https://test.example/SwiftUI")
    }
    func testVerbatimSpacingAndFiller() {
        let value = "嗯，請問API版本是1.2.3?"
        XCTAssertEqual(Transcript.render(value, traditional: false, clean: false), value)
        XCTAssertEqual(Transcript.render(value, traditional: true, clean: true), "請問 API 版本是1.2.3?")
        XCTAssertEqual(Transcript.render("嗯，", traditional: true, clean: true), "嗯，")
        XCTAssertEqual(Transcript.render("Um, we, uh, need Swift 6.2.", traditional: true, clean: true), "We need Swift 6.2.")
    }
    func testMixedProductAndEmailBoundaries() {
        XCTAssertEqual(Transcript.render("我的email是name@example.com請用GPT-5和swiftui。", traditional: true, clean: true),
                       "我的 email 是 name@example.com 請用 GPT-5 和 SwiftUI。")
        XCTAssertEqual(Transcript.render("2026年12月13日用macos。", traditional: true, dictionary: "macos = Mac OS", clean: true),
                       "2026年12月13日用 Mac OS。")
        XCTAssertEqual(Transcript.render("打開https://example.org/網址。", traditional: true, clean: true), "打開 https://example.org/網址。")
    }
    func testLongestTermWinsAndDoesNotCascade() {
        let rules = "chat = Bad\nchat gpt = ChatGPT\nChatGPT = Wrong\nC++ = $1"
        XCTAssertEqual(Transcript.render("chat gpt C++ chatbot", traditional: true, dictionary: rules), "ChatGPT $1 chatbot")
    }
    func testCancelledOptionDoesNotAffectNewRun() {
        var s = Session()
        for i in 1...1000 {
            XCTAssertEqual(s.send(.toggle), .start)
            XCTAssertEqual(s.send(.toggle), .transcribe(i))
            XCTAssertEqual(s.send(.resolved(i - 1)), .none)
            XCTAssertEqual(s.send(.cancel), .abort)
        }
    }
}
