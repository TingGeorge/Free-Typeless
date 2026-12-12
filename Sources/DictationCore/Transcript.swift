import Foundation

public enum Transcript {
    // A single pass prevents cascading replacements. Longer phrases win,
    // and the user's own spelling always takes precedence over stock names.
    private struct Spelling {
        let regex: NSRegularExpression?
        let values: [String: String]
        init(_ terms: [Term]) {
            var map = [String: String]()
            var phrases = [String]()
            for term in terms where map[term.heard.lowercased()] == nil {
                map[term.heard.lowercased()] = term.written
                phrases.append(term.heard)
            }
            values = map
            let alternatives = phrases.sorted { $0.utf16.count > $1.utf16.count }
                .map(NSRegularExpression.escapedPattern).joined(separator: "|")
            regex = terms.isEmpty ? nil : try? NSRegularExpression(
                pattern: "(?<![A-Za-z0-9_])(?:" + alternatives + ")(?![A-Za-z0-9_])", options: .caseInsensitive)
        }
        func apply(_ text: String) -> String {
            guard let regex else { return text }
            let source = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
            guard !matches.isEmpty else { return text }
            let out = NSMutableString(string: text)
            for match in matches.reversed() {
                if let value = values[source.substring(with: match.range).lowercased()] {
                    out.replaceCharacters(in: match.range, with: value)
                }
            }
            return out as String
        }
    }

    private static let names = ["GitHub", "macOS", "SwiftUI", "iPhone", "ChatGPT", "OpenAI", "MacBook"].compactMap { Term($0, $0) }
    private static let standard = Spelling(names)
    private static let leadingPause = try! NSRegularExpression(
        pattern: #"(^|[。！？!?]\s*)(?:(?:嗯+|呃+|唔+|um+|uh+)[，,、]\h*)+(?=[\p{L}\p{N}])"#, options: .caseInsensitive)
    private static let repeatedPause = try! NSRegularExpression(
        pattern: #"([，,]\h*)(?:嗯+|呃+|um+|uh+)[，,]\h*(?=[\p{L}\p{N}])"#, options: .caseInsensitive)
    private static let englishPause = try! NSRegularExpression(
        pattern: #"(?<=[a-z]),\h*(?:um+|uh+),\h*(?=[a-z])"#, options: .caseInsensitive)
    // Protect literal spans before normalizing prose. Limit the username to
    // avoid treating an entire Mandarin phrase as part of an email address.
    private static let literal = try! NSRegularExpression(
        pattern: #"\x60[^\x60\n]*\x60|(?:https?://|www\.)[^\s，。！？]+|[a-z0-9_.+%-]{1,64}@[a-z0-9.-]+\.[a-z]{2,63}|(?:/|~/)[\w./-]+"#,
        options: .caseInsensitive)

    public static func render(_ raw: String, traditional: Bool, dictionary: String = "", clean: Bool = false) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        let terms = Term.parse(dictionary)
        if !traditional && !clean && terms.isEmpty { return value }
        let spelling = clean && terms.isEmpty ? standard : Spelling(terms + (clean ? names : []))

        func prose(_ string: String) -> String {
            guard !string.isEmpty else { return "" }
            var text = string
            let han = text.contains(where: \.isHan)
            if traditional && han {
                text = text.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? text
            }
            if clean && (text.contains(",") || text.contains("，") || text.contains("、")) {
                for (pattern, replacement) in [(leadingPause, "$1"), (englishPause, " "), (repeatedPause, "$1")] {
                    text = pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
                }
                if text != string, let first = text.split(separator: " ").first,
                   ["i","we","they","you","he","she","it","please","can","could"].contains(String(first)) {
                    text = text.prefix(1).uppercased() + text.dropFirst()
                }
            }
            text = spelling.apply(text)
            if clean && (han || text.contains(where: \.isHan)) { text = mixedSpacing(text) }
            return text
        }

        var result = ""
        var start = value.startIndex
        for match in literal.matches(in: value, range: NSRange(value.startIndex..., in: value)) {
            guard let range = Range(match.range, in: value) else { continue }
            result += prose(String(value[start..<range.lowerBound]))
            if clean && result.last?.isHan == true && !value[range].hasPrefix("/") { result += " " }
            result += value[range]
            start = range.upperBound
            if clean && start < value.endIndex && value[start].isHan { result += " " }
        }
        result += prose(String(value[start...]))
        return result
    }

    private static func mixedSpacing(_ text: String) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count)
        var previous: Character?
        var latinToken = false
        for i in text.indices {
            let ch = text[i]
            if let left = previous {
                if (left.isHan && ch.isASCII && ch.isLetter) ||
                    (ch.isHan && latinToken && (left.isLetter || left.isNumber)) {
                    output.append(" ")
                }
                if left.isHan, let converted = wide[ch],
                   text.index(after: i) == text.endIndex || !text[text.index(after: i)].isASCII || text[text.index(after: i)].isWhitespace {
                    output.append(converted)
                    previous = converted
                    latinToken = false
                    continue
                }
            }
            if ch.isASCII && ch.isLetter { latinToken = true }
            else if !ch.isNumber && ch != "-" && ch != "." { latinToken = false }
            output.append(ch)
            previous = ch
        }
        return output
    }
    private static let wide: [Character: Character] = [",": "，", ".": "。", "!": "！", "?": "？", ";": "；"]
}
