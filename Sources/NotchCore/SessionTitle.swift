import Foundation

/// The name Claude Code (and the desktop app's sidebar) shows for a session, read from the
/// `custom-title` and `ai-title` lines it appends to the session's transcript JSONL.
public struct SessionTitle: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// Set by a rename, or by the desktop app.
        case custom
        /// Generated from the conversation.
        case ai
    }

    public let text: String
    public let source: Source

    public init(text: String, source: Source) {
        self.text = text
        self.source = source
    }

    /// Title lines are rewritten throughout a session; across recent local transcripts the latest
    /// one sat at most ~34 KB from the end, so the tail covers it without reading a 15 MB file.
    static let tailBytes = 256 * 1024

    /// The newest title in the transcript's tail, nil when the file is missing or holds none.
    public static func read(transcriptAt path: String) -> SessionTitle? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil,
              let data = try? handle.readToEnd()
        else { return nil }
        return latest(in: data)
    }

    /// Scans JSONL from the end; a custom title wins over a newer AI one, as in the sidebar.
    static func latest(in data: Data) -> SessionTitle? {
        var aiTitle: SessionTitle?
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let title = parse(line) else { continue }
            if title.source == .custom { return title }
            if aiTitle == nil { aiTitle = title }
        }
        return aiTitle
    }

    private struct Line: Decodable {
        let type: String
        let customTitle: String?
        let aiTitle: String?
    }

    private static let titleLinePrefix = Data(#"{"type":""#.utf8)

    private static func parse(_ line: Data.SubSequence) -> SessionTitle? {
        // Cheap prefilter: most lines are large messages that never mention a title type.
        guard line.count < 4096, line.starts(with: titleLinePrefix) else { return nil }
        guard let decoded = try? JSONDecoder().decode(Line.self, from: Data(line)) else {
            return nil
        }
        let (text, source): (String?, Source) = switch decoded.type {
        case "custom-title": (decoded.customTitle, .custom)
        case "ai-title": (decoded.aiTitle, .ai)
        default: (nil, .ai)
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : SessionTitle(text: trimmed, source: source)
    }

    /// Which title a session keeps when a transcript read finds `found`.
    public static func merged(current: SessionTitle?, found: SessionTitle?) -> SessionTitle? {
        guard let found else { return current }
        if found.source == .ai, current?.source == .custom { return current }
        return found
    }
}
