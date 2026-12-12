/// Stateless with respect to text. Only shortcut codes and press timing are examined.
public struct Shortcut {
    public enum Input {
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
    public init() {}

    public mutating func handle(_ input: Input, active: Bool) -> Response {
        switch input {
        case .disconnected:
            self = Shortcut()
            return Response(false, .cancel)
        case .fn(let down, let modified, let timestamp):
            guard down != pressed, !(down && modified) else { return Response() }
            pressed = down
            if down { chord = false }
            return Response(true, down ? .down(timestamp) : .up(timestamp))
        case .release(let code):
            return Response(swallowed.remove(code) != nil)
        case .press(let code):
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
