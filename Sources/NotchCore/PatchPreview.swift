import Foundation

public enum PatchLineKind: Sendable, Equatable {
    case hunk
    case added
    case removed
    case context
    case note
}

public struct PatchLine: Sendable, Equatable, Identifiable {
    public let id: Int
    public let text: String
    public let kind: PatchLineKind

    public init(id: Int, text: String, kind: PatchLineKind) {
        self.id = id
        self.text = text
        self.kind = kind
    }
}

/// The lines of one file's unified diff the Changes view draws, at most `limit` of them.
public struct PatchPreview: Sendable, Equatable {
    public let lines: [PatchLine]
    /// Lines past the limit, left out so a 256 KiB patch does not build thousands of rows.
    public let hiddenLineCount: Int

    public init(lines: [PatchLine], hiddenLineCount: Int) {
        self.lines = lines
        self.hiddenLineCount = hiddenLineCount
    }

    /// Drops git's file header (`diff --git`, `index`, `---`, `+++`): the row above already
    /// names the file. A patch with no hunk (a binary file, a mode change) keeps its header as
    /// notes, since that is all it says.
    public static func parse(_ text: String, limit: Int) -> PatchPreview {
        var raw = text.split(separator: "\n", omittingEmptySubsequences: false)
        if raw.last?.isEmpty == true { raw.removeLast() }
        let firstHunk = raw.firstIndex { $0.hasPrefix("@@") }
        let body = firstHunk.map { raw[$0...] } ?? raw[...]
        var lines: [PatchLine] = []
        var inHunks = false
        for line in body.prefix(limit) {
            if line.hasPrefix("@@") { inHunks = true }
            let kind = inHunks ? hunkKind(line) : .note
            lines.append(PatchLine(id: lines.count, text: String(line), kind: kind))
        }
        return PatchPreview(lines: lines, hiddenLineCount: max(0, body.count - limit))
    }

    private static func hunkKind(_ line: Substring) -> PatchLineKind {
        switch line.first {
        case "@": .hunk
        case "+": .added
        case "-": .removed
        case "\\": .note
        default: .context
        }
    }
}

/// A changed file's path split for display: the folders dimmed, the name in full.
public struct ChangedPath: Sendable, Equatable {
    /// Ends with "/" when not empty.
    public let folder: String
    public let name: String

    public init(_ path: String) {
        if let slash = path.lastIndex(of: "/") {
            folder = String(path[...slash])
            name = String(path[path.index(after: slash)...])
        } else {
            folder = ""
            name = path
        }
    }
}
