import Foundation

public enum ModelPolicy: String, CaseIterable, Sendable {
    case adaptive, compact, responsive
    public var title: String {
        switch self {
        case .adaptive: return "Automatic"
        case .compact: return "Save memory"
        case .responsive: return "Quick start"
        }
    }
    public var detail: String {
        switch self {
        case .adaptive: return "Keeps the model ready for longer when you dictate often."
        case .compact: return "Releases the model after each dictation."
        case .responsive: return "Keeps the model ready for up to 15 minutes after use."
        }
    }
    public func idleSeconds(recent: Bool, constrained: Bool) -> Int {
        if self == .compact { return 0 }
        if constrained { return 30 }
        if self == .responsive { return 900 }
        return recent ? 300 : 90
    }
}

/// Disjoint 16 kHz windows. Leave headroom for the last word and split
/// between syllables only if no real pause exists near the model limit.
public struct SpeechBuffer {
    public static let rate = 16_000
    public private(set) var pending: [Float] = []
    private var checkAt = rate * 23
    public init() { pending.reserveCapacity(Self.rate * 4) }

    // Called by the async consumer once per second, never on the audio tap.
    public mutating func push(_ samples: [Float]) -> [Float]? {
        pending.append(contentsOf: samples)
        guard pending.count >= checkAt else { return nil }
        let rate = Self.rate, block = rate / 20
        let limit = min(pending.count - rate, 32 * rate)
        var best = 0, lowest = Float.infinity
        // Require 200 ms of low energy. Prefer the last equally quiet gap.
        var rolling = [Float](repeating: 0, count: 4)
        var count = 0
        for i in stride(from: max(17 * rate, limit - 5 * rate), through: limit - block, by: block) {
            var sum: Float = 0
            for x in pending[i..<(i + block)] { sum += x * x }
            rolling[count % 4] = sum
            count += 1
            guard count >= 4, let peak = rolling.max(), peak <= lowest else { continue }
            best = i - block
            lowest = peak
        }
        guard best > 0, lowest < 0.000025 * Float(block) || pending.count >= rate * 33 else {
            checkAt = min(33 * rate, pending.count + rate)
            return nil
        }
        let head = Array(pending.prefix(best))
        pending.removeFirst(best)
        checkAt = rate * 23
        return head
    }
    public static func join(_ parts: [String]) -> String {
        var text = ""
        for part in parts {
            let next = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let right = next.first else { continue }
            if let left = text.last,
               !",;:.!?，。！？、：；）》」』".contains(right),
               !(left.isHan && right.isHan),
               !("，。！？、：；」』".contains(left) && right.isHan) {
                text.append(" ")
            }
            text += next
        }
        return text
    }
}

extension Character {
    var isHan: Bool {
        guard let v = unicodeScalars.first?.value else { return false }
        return (0x3400...0x9fff).contains(v) || (0x20000...0x323af).contains(v) || (0xf900...0xfaff).contains(v)
    }
}
