import Foundation

/// Input events and model completions are serialized on the UI thread.
/// A late completion from an abandoned session must never paste into a new one.
public struct Session {
    public enum Phase: Equatable { case idle, holding, locked, processing }
    public enum Event {
        case down(Double), up(Double), lock, finish, cancel, resolved(Int)
    }
    public enum Action: Equatable { case none, start, lock, transcribe(Int), abort, deliver }
    public private(set) var phase = Phase.idle
    public private(set) var id = 0
    private var pressedAt = 0.0
    public init() {}

    @discardableResult public mutating func send(_ event: Event) -> Action {
        switch (phase, event) {
        case (.idle, .down(let now)):
            pressedAt = now
            id += 1
            phase = .holding
            return .start
        case (.holding, .up(let now)) where now - pressedAt < 0.24:
            phase = .locked
            return .lock
        case (.holding, .lock):
            phase = .locked
            return .lock
        case (.locked, .down), (.holding, .up), (.locked, .finish), (.holding, .finish):
            phase = .processing
            return .transcribe(id)
        case (.processing, .resolved(let token)) where id == token:
            phase = .idle
            return .deliver
        case (.idle, _): return .none
        case (_, .cancel):
            phase = .idle
            return .abort
        default: return .none
        }
    }
}

public enum Language: String, CaseIterable, Sendable {
    case mixed, chinese, english
    public var title: String {
        switch self {
        case .mixed: return "中英混說・自動偵測"
        case .chinese: return "中文"
        case .english: return "English"
        }
    }
}

public enum Transcript {
    public static func render(_ raw: String, traditional: Bool, dictionary: String = "") -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if traditional {
            text = text.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? text
        }
        for line in dictionary.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty else { continue }
            let from = NSRegularExpression.escapedPattern(for: pair[0])
            let pattern = "(?<![A-Za-z0-9_])" + from + "(?![A-Za-z0-9_])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                withTemplate: NSRegularExpression.escapedTemplate(for: pair[1]))
        }
        return text
    }
}

public struct Waveform {
    public static let count = 17
    public static let width = 164.0
    public static let compactWidth = 112.0
    public static let height = 46.0
    private var history = Array(repeating: 0.0, count: 5)
    public private(set) var bars = Array(repeating: 3.0, count: count)
    public init() {}
    /// 30 Hz attack/release smoothing of measured RMS. Even at zero input the baseline is visible.
    public mutating func tick(rms: Float, reduced: Bool = false) {
        let volume = max(0, min(1, (20 * log10(max(0.00001, Double(rms))) + 55) / 34))
        history.insert(volume, at: 0)
        history.removeLast()
        for i in bars.indices {
            let distance = Double(abs(i - Self.count / 2)) / Double(Self.count / 2)
            let envelope = (1 - 0.78 * distance * distance) * [0.92,0.61,0.78,0.48,1.0][i % 5]
            let delayed = history[abs(i - Self.count / 2) / 2]
            let target = 3 + 23 * envelope * (reduced ? (volume > 0.08 ? 0.44 : 0) : delayed)
            bars[i] += (target - bars[i]) * (target > bars[i] ? 0.65 : 0.23)
        }
    }
}
