import Foundation

public enum Transcript {
    // Never send a dictated value back through the dictionary. A longer phrase
    // wins over its individual words. Replacements are literal, including $ and \.
    private static func replaceTerms(_ text: String, _ terms: [Term]) -> String {
        guard !terms.isEmpty else { return text }
        var values = [String: String]()
        var phrases = [String]()
        for term in terms where values[term.heard.lowercased()] == nil {
            values[term.heard.lowercased()] = term.written
            phrases.append(term.heard)
        }
        let alternatives = phrases.sorted { $0.utf16.count > $1.utf16.count }
            .map(NSRegularExpression.escapedPattern).joined(separator: "|")
        guard let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_])(?:" + alternatives + ")(?![A-Za-z0-9_])",
                                                   options: .caseInsensitive) else { return text }
        let source = text as NSString
        let out = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            if let value = values[source.substring(with: match.range).lowercased()] {
                out.replaceCharacters(in: match.range, with: value)
            }
        }
        return out as String
    }

    private static let leadingPause = try! NSRegularExpression(
        pattern: #"(^|[。！？!?]\s*)(?:(?:嗯+|呃+|唔+|um+|uh+)[，,、]\h*)+(?=[\p{L}\p{N}])"#, options: .caseInsensitive)
    private static let repeatedPause = try! NSRegularExpression(
        pattern: #"([，,]\h*)(?:嗯+|呃+|um+|uh+)[，,]\h*(?=[\p{L}\p{N}])"#, options: .caseInsensitive)
    // Don't split URLs, code spans, paths, addresses or version numbers.
    private static let literal = try! NSRegularExpression(
        pattern: #"\x60[^\x60\n]*\x60|(?:https?://|www\.)[^\s，。！？，]+|[\w.+-]+@[\w.-]+\.\w+|(?:/|~/)[\w./-]+"#,
        options: .caseInsensitive)

    public static func render(_ raw: String, traditional: Bool, dictionary: String = "", clean: Bool = false) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        let terms = Term.parse(dictionary)
        if !traditional && !clean && terms.isEmpty { return value }

        func prose(_ string: String) -> String {
            var text = string
            let han = text.contains(where: \.isHan)
            if traditional && han {
                text = text.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? text
            }
            if clean {
                for pattern in [leadingPause, repeatedPause] {
                    text = pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
                }
            }
            text = replaceTerms(text, terms)
            if clean && (han || text.contains(where: \.isHan)) { text = mixedSpacing(text) }
            return text
        }

        var result = ""
        var start = value.startIndex
        for match in literal.matches(in: value, range: NSRange(value.startIndex..., in: value)) {
            guard let range = Range(match.range, in: value) else { continue }
            result += prose(String(value[start..<range.lowerBound]))
            result += value[range]
            start = range.upperBound
        }
        result += prose(String(value[start...]))
        return result
    }

    private static func mixedSpacing(_ text: String) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count)
        var previous: Character?
        for i in text.indices {
            let ch = text[i]
            if let left = previous {
                if (left.isHan && ch.isASCII && ch.isLetter) ||
                    (ch.isHan && left.isASCII && left.isLetter) {
                    output.append(" ")
                }
                if left.isHan, let converted = wide[ch],
                   text.index(after: i) == text.endIndex || !text[text.index(after: i)].isASCII || text[text.index(after: i)].isWhitespace {
                    output.append(converted)
                    previous = converted
                    continue
                }
            }
            output.append(ch)
            previous = ch
        }
        return output
    }
    private static let wide: [Character: Character] = [",": "，", ".": "。", "!": "！", "?": "？", ";": "；"]
}
