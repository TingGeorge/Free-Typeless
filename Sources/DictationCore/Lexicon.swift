import Foundation

public struct Term: Equatable {
    public let heard: String
    public let written: String

    public init?(_ source: String, _ replacement: String) {
        heard = source.trimmingCharacters(in: .whitespacesAndNewlines)
        written = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !written.isEmpty, !heard.contains("="),
              !heard.contains(where: \.isNewline), !written.contains(where: \.isNewline) else { return nil }
    }

    /// Read prior installations' one-rule-per-line preference, including '=' in replacements.
    public static func parse(_ value: String) -> [Term] {
        value.split(whereSeparator: \.isNewline).compactMap { line in
            let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return pair.count == 2 ? Term(String(pair[0]), String(pair[1])) : nil
        }
    }

    public static func store(_ terms: [Term]) -> String {
        terms.map { $0.heard + " = " + $0.written }.joined(separator: "\n")
    }
}
