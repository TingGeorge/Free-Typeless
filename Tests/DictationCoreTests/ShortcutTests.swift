import XCTest
@testable import DictationCore

final class ShortcutTests: XCTestCase {
    private var keys = Shortcut()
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
}
