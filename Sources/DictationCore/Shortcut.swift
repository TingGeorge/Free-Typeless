/// Stateless with respect to text. Only shortcut codes and press timing are examined.
public struct Shortcut {
    public enum Trigger: String, CaseIterable {
        case option, fn
        public var title: String { self == .option ? "Double-tap Option" : "Hold fn" }
    }
    public enum Input {
        case option(code: Int64, down: Bool, modified: Bool, timestamp: Double)
        case interrupt
        case fn(down: Bool, modified: Bool, timestamp: Double)
        case press(Int64)
        case release(Int64)
        case disconnected
    }
    public struct Response {
        public let consume: Bool
        public let event: Session.Event?

        init(_ consume: Bool = false, _ event: Session.Event? = nil) {
            self.consume = consume
            self.event = event
        }
    }
    private var pressed = false
    private var swallowed: Set<Int64> = []
    private var chord = false
    private var downTap: (code: Int64, time: Double)?
    private var firstTap: (code: Int64, time: Double)?
    public let trigger: Trigger
    public var tracking: Bool {
        pressed || downTap != nil || firstTap != nil || !swallowed.isEmpty
    }
    public init(_ trigger: Trigger = .option) { self.trigger = trigger }

    private mutating func resetTaps() {
        firstTap = nil
        downTap = nil
    }

    public mutating func handle(_ input: Input, active: Bool) -> Response {
        switch input {
        case .disconnected:
            self = Shortcut(trigger)
            return Response(false, .cancel)
        case .interrupt:
            resetTaps()
            return Response()
        case .option(let code, let down, let modified, let timestamp):
            // Observe only. Both modifier events must still reach the front app.
            guard trigger == .option, !modified else { resetTaps(); return Response() }
            if down {
                guard downTap == nil else { resetTaps(); return Response() }
                downTap = (code, timestamp)
                return Response()
            }
            defer { downTap = nil }
            guard let start = downTap, code == start.code, timestamp >= start.time,
                  timestamp - start.time <= 0.25 else { resetTaps(); return Response() }
            if let first = firstTap, code == first.code, start.time >= first.time,
               timestamp - first.time <= 0.36 {
                firstTap = nil
                return Response(false, .toggle)
            }
            firstTap = (code, timestamp)
            return Response()
        case .fn(let down, let modified, let timestamp):
            resetTaps()
            guard trigger == .fn else { return Response() }
            guard down != pressed, !(down && modified) else { return Response() }
            pressed = down
            if down { chord = false }
            return Response(true, down ? .down(timestamp) : .up(timestamp))
        case .release(let code):
            return Response(swallowed.remove(code) != nil)
        case .press(let code):
            resetTaps()
            if swallowed.contains(code) { return Response(true) }
            if code == 53 && (active || pressed) {
                swallowed.insert(code)
                return Response(true, .cancel)
            }
            guard pressed && !chord else { return Response() }
            if code == 49 {
                swallowed.insert(code)
                return Response(true, .lock)
            }
            // Let fn+arrows/delete/function keys through, including their repeats.
            chord = true
            return Response(false, .cancel)
        }
    }
}
