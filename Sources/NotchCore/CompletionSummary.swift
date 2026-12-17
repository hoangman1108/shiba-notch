import Foundation

/// Text for the "Finished" banner, built from the raw `last_assistant_message` so line breaks
/// are still there to find the first line.
public enum CompletionSummary {
    static let limit = 80
    private static let markdownMarkers: Set<Character> = ["#", "-", "*", ">"]

    /// The first sentence or line of `message`, at most 80 characters; nil when there is none.
    public static func make(from message: String?) -> String? {
        guard let message else { return nil }
        guard let line = firstProseLine(message) else { return nil }
        let plain = line.replacingOccurrences(of: "**", with: "")
        let sentence = TextClip.collapseWhitespace(firstSentence(plain))
        guard !sentence.isEmpty else { return nil }
        return TextClip.truncateAtWord(sentence, limit: limit)
    }

    /// Compact turn length: "42s", "3m 05s", "1h 12m".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total)s" }
        if total < 3600 {
            let rest = total % 60
            return "\(total / 60)m " + (rest < 10 ? "0\(rest)s" : "\(rest)s")
        }
        return "\(total / 3600)h \((total % 3600) / 60)m"
    }

    // Code fences carry no prose; a message that opens with one is summarized from what follows.
    private static func firstProseLine(_ message: String) -> String? {
        var inFence = false
        for raw in message.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inFence.toggle()
                continue
            }
            if inFence { continue }
            let text = withoutListMarker(line)
            if !text.isEmpty { return text }
        }
        return nil
    }

    private static func withoutListMarker(_ line: String) -> String {
        let bulletless = line.drop(while: { markdownMarkers.contains($0) || $0 == " " })
        // "1. Fixed it" would otherwise end its first sentence at "1."
        if let match = bulletless.prefixMatch(of: /[0-9]+[.)] +/) {
            return String(bulletless[match.range.upperBound...])
        }
        return String(bulletless)
    }

    /// Ends at `.`, `!` or `?` followed by a space, so "AppModel.swift" and "1.2" stay whole.
    private static func firstSentence(_ line: String) -> String {
        var index = line.startIndex
        while index < line.endIndex {
            let next = line.index(after: index)
            if ".!?".contains(line[index]), next < line.endIndex, line[next].isWhitespace {
                return String(line[...index])
            }
            index = next
        }
        return line
    }
}
