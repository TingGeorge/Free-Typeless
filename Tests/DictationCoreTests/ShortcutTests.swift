import XCTest
@testable import DictationCore

final class ShortcutTests: XCTestCase {
    private var keys = Shortcut(.fn)
    private var session = Session()

    @discardableResult private func send(_ input: Shortcut.Input) -> Bool {
        let response = keys.handle(input, active: session.phase != .idle)
        if let event = response.event { session.send(event) }
        return response.consume
    }

    private let down = Shortcut.Input.fn(down: true, modified: false, timestamp: 0)
    private let up = Shortcut.Input.fn(down: false, modified: false, timestamp: 1)

    func testFnHoldThroughKeyboard() {
        XCTAssertTrue(send(down))
        XCTAssertEqual(session.phase, .holding)
        XCTAssertTrue(send(up))
        XCTAssertEqual(session.phase, .processing)
        XCTAssertTrue(send(.press(53)))
        XCTAssertEqual(session.phase, .idle)
        XCTAssertTrue(send(.release(53)))
        XCTAssertFalse(send(.press(53)))
    }
    func testLockIgnoresSpaceRepeat() {
        send(down)
        XCTAssertTrue(send(.press(49)))
        XCTAssertTrue(send(.press(49)))
        XCTAssertTrue(send(.release(49)))
        send(up)
        XCTAssertEqual(session.phase, .locked)
        XCTAssertFalse(send(.press(49)))
        send(down)
        send(up)
        XCTAssertEqual(session.phase, .processing)
    }
    func testFnArrowAndModifierCombinations() {
        XCTAssertFalse(send(.fn(down: true, modified: true, timestamp: 0)))
        XCTAssertFalse(send(up))
        XCTAssertEqual(session.phase, .idle)
        send(down)
        XCTAssertFalse(send(.press(123)))
        XCTAssertFalse(send(.press(123)))
        XCTAssertFalse(send(.release(123)))
        send(up)
        XCTAssertEqual(session.phase, .idle)
    }
    func testDisconnectResetsKey() {
        send(down)
        send(.disconnected)
        XCTAssertEqual(session.phase, .idle)
        XCTAssertTrue(send(down))
        XCTAssertEqual(session.phase, .holding)
    }

    private func tap(_ time: Double, _ code: Int64 = 58, length: Double = 0.08) {
        XCTAssertFalse(send(.option(code: code, down: true, modified: false, timestamp: time)))
        XCTAssertFalse(send(.option(code: code, down: false, modified: false, timestamp: time + length)))
    }
    func testDefaultDoubleOptionStartsAndFinishes() {
        keys = Shortcut()
        tap(1)
        XCTAssertEqual(session.phase, .idle)
        tap(1.18)
        XCTAssertEqual(session.phase, .locked)
        tap(4, 61)
        tap(4.23, 61)
        XCTAssertEqual(session.phase, .processing)
        XCTAssertEqual(session.id, 1)
        XCTAssertEqual(session.send(.resolved(1)), .deliver)
    }
    func testSlowerOrMixedSidesDoNotTrigger() {
        keys = Shortcut()
        tap(1)
        tap(1.45)
        tap(1.63, 61)
        tap(1.81, 58)
        tap(2, 58, length: 0.5)
        XCTAssertEqual(session.phase, .idle)
    }
    func testTypingAndClicksInvalidateTaps() {
        keys = Shortcut()
        for event in [Shortcut.Input.press(8), .interrupt, .fn(down: true, modified: false, timestamp: 1.12),
                      .option(code: 58, down: true, modified: true, timestamp: 1.12)] {
            keys = Shortcut()
            tap(1)
            XCTAssertFalse(send(event))
            tap(1.24)
            XCTAssertEqual(session.phase, .idle)
        }
        keys = Shortcut()
        send(.option(code: 61, down: true, modified: false, timestamp: 2))
        XCTAssertFalse(send(.press(9)))
        send(.option(code: 61, down: false, modified: false, timestamp: 2.06))
        tap(2.2, 61)
        XCTAssertEqual(session.phase, .idle)
    }
    func testDefaultFnPassesThroughAndEscapeCancels() {
        keys = Shortcut()
        XCTAssertFalse(send(down))
        XCTAssertFalse(send(up))
        tap(1)
        tap(1.25)
        XCTAssertTrue(send(.press(53)))
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(session.send(.resolved(1)), .none)
    }
}
