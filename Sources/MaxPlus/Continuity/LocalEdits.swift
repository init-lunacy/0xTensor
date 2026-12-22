import Foundation

/// Literal, whole-term substitutions in one pass. Never feed a replacement
/// back into the matcher. A longer phrase takes precedence over its prefix.
enum LocalEdits {
    static func suggest(_ input: String, terms: [String: String]) -> String {
        let keys = terms.keys.filter { !$0.isEmpty && $0.count <= 80 }.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count > $1.count
        }
        guard !keys.isEmpty, keys.count <= 100, input.utf8.count <= 8000 else { return input }
        let alternatives = keys.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        guard let pattern = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])("# + alternatives + #")(?![\p{L}\p{N}_])"#,
                                                    options: .caseInsensitive) else { return input }
        var output = input
        for match in pattern.matches(in: input, range: NSRange(input.startIndex..., in: input)).reversed() {
            guard let range = Range(match.range, in: input),
                  let key = keys.first(where: { $0.caseInsensitiveCompare(String(input[range])) == .orderedSame }),
                  let replacement = terms[key], !replacement.isEmpty, replacement.count <= 80,
                  let destination = Range(match.range, in: output) else { continue }
            output.replaceSubrange(destination, with: replacement)
            if output.utf8.count > 8000 { return input }
        }
        return output
    }
}
