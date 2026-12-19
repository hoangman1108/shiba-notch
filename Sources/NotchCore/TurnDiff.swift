import Foundation

public enum TurnFileStatus: String, Codable, Sendable, Equatable {
    case added
    case modified
    case deleted
    case typeChanged
}

public struct TurnFileChange: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    /// Relative to the worktree root.
    public let path: String
    public let status: TurnFileStatus
    /// nil for a binary file, which git counts in bytes rather than lines.
    public let insertions: Int?
    public let deletions: Int?

    public init(path: String, status: TurnFileStatus, insertions: Int?, deletions: Int?) {
        self.path = path
        self.status = status
        self.insertions = insertions
        self.deletions = deletions
    }

    public var isBinary: Bool { insertions == nil }
}

/// What the banner and card show: "4 files +38 −12".
public struct TurnDiffSummary: Codable, Sendable, Equatable {
    public let filesChanged: Int
    public let insertions: Int
    public let deletions: Int
    /// Untracked files over `TurnDiffLimits.maxUntrackedFileBytes` that the turn added,
    /// changed or removed; they are left out of `filesChanged` and the line counts.
    public let largeFilesSkipped: Int

    public init(filesChanged: Int, insertions: Int, deletions: Int, largeFilesSkipped: Int = 0) {
        self.filesChanged = filesChanged
        self.insertions = insertions
        self.deletions = deletions
        self.largeFilesSkipped = largeFilesSkipped
    }

    public var isEmpty: Bool { filesChanged == 0 }

    /// Something to show: listed files or skipped large ones.
    public var hasChanges: Bool { filesChanged > 0 || largeFilesSkipped > 0 }

    public var label: String {
        let files = filesChanged == 1 ? "1 file" : "\(filesChanged) files"
        return "\(files) +\(insertions) \u{2212}\(deletions)"
    }

    /// Up to 9999 as is, then "12.5k" or "1.2M", so a huge diff keeps the banner's width.
    public static func compactCount(_ count: Int) -> String {
        guard count > 9999 else { return "\(count)" }
        let (value, suffix) = count < 999_950
            ? (Double(count) / 1000, "k") : (Double(count) / 1_000_000, "M")
        let rounded = (value * 10).rounded() / 10
        let text = rounded == rounded.rounded()
            ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return text + suffix
    }

    /// "2 large files skipped", or nil when none were.
    public var skippedLabel: String? {
        switch largeFilesSkipped {
        case 0: nil
        case 1: "1 large file skipped"
        default: "\(largeFilesSkipped) large files skipped"
        }
    }
}

/// Where a turn's snapshot objects live: a private directory, read together with the repo's
/// own store.
public struct TurnObjects: Sendable, Equatable {
    public let directory: String
    public let repository: String

    public init(directory: String, repository: String) {
        self.directory = directory
        self.repository = repository
    }
}

/// The change one turn made to its worktree, between two trees git wrote at UserPromptSubmit
/// and at Stop. The trees stay in `objects`, so a file's patch can be read later.
public struct TurnDiff: Sendable, Equatable {
    public let worktreeRoot: String
    public let baseTree: String
    public let headTree: String
    public let objects: TurnObjects
    public let summary: TurnDiffSummary
    /// At most `TurnDiffLimits.maxFiles`, in git's path order; the summary counts every file.
    public let files: [TurnFileChange]

    public init(
        worktreeRoot: String, baseTree: String, headTree: String, objects: TurnObjects,
        summary: TurnDiffSummary, files: [TurnFileChange]
    ) {
        self.worktreeRoot = worktreeRoot
        self.baseTree = baseTree
        self.headTree = headTree
        self.objects = objects
        self.summary = summary
        self.files = files
    }

    public var isFileListTruncated: Bool { files.count < summary.filesChanged }
}

public struct FilePatch: Sendable, Equatable {
    /// Unified diff text, cut at a line break when it passed `TurnDiffLimits.maxPatchBytes`.
    public let text: String
    public let isTruncated: Bool

    public init(text: String, isTruncated: Bool) {
        self.text = text
        self.isTruncated = isTruncated
    }
}

public enum TurnDiffLimits {
    public static let maxFiles = 300
    public static let maxPatchBytes = 256 * 1024
    /// A repo without a .gitignore for its build output would copy all of it into the object
    /// store on every prompt, so the snapshot is skipped past this many untracked files.
    public static let maxUntrackedFiles = 2000
    /// Hashing and compressing a few large untracked files (a dump, a video, a build
    /// artifact) can outlast `gitTimeout`, and a patch past `maxPatchBytes` is cut anyway.
    public static let maxUntrackedFileBytes = 1024 * 1024
    public static let gitTimeout: Duration = .seconds(5)
}

public enum TurnDiffError: LocalizedError, Equatable {
    case tooManyUntracked(count: Int, root: String)
    case unexpectedOutput(command: String)

    public var errorDescription: String? {
        switch self {
        case let .tooManyUntracked(count, root):
            return "Turn diff skipped: \(count) untracked files in \(root) (limit "
                + "\(TurnDiffLimits.maxUntrackedFiles)); add them to .gitignore to get diffs"
        case let .unexpectedOutput(command):
            return "Turn diff: could not read the output of `git \(command)`"
        }
    }
}

/// Parsers for `git diff-tree -z` output.
enum TurnDiffParser {
    struct Changes {
        var statuses: [(path: String, status: TurnFileStatus)] = []
        var counts: [String: (insertions: Int?, deletions: Int?)] = [:]
    }

    /// `--raw --numstat -z --no-renames`: first ":mode mode blob blob M" and a path per file,
    /// then "added\tdeleted\tpath" per file, with "-" for a binary one.
    static func changes(_ data: Data) -> Changes {
        var result = Changes()
        var fields = nulFields(data)[...]
        while let header = fields.first, header.hasPrefix(":"), fields.count > 1 {
            let path = fields[fields.startIndex + 1]
            let letter = header.split(separator: " ").last.map(String.init) ?? ""
            result.statuses.append((path, status(letter)))
            fields = fields.dropFirst(2)
        }
        for record in fields {
            let parts = record.split(
                separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { continue }
            result.counts[String(parts[2])] = (Int(parts[0]), Int(parts[1]))
        }
        return result
    }

    static func nulFields(_ data: Data) -> [String] {
        data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func status(_ letter: String) -> TurnFileStatus {
        switch letter.first {
        case "A": .added
        case "D": .deleted
        case "T": .typeChanged
        default: .modified
        }
    }

    /// Cut at the last line break inside the limit so the view never shows half a line.
    static func patch(_ data: Data, limit: Int) -> FilePatch {
        guard data.count > limit else {
            return FilePatch(text: String(decoding: data, as: UTF8.self), isTruncated: false)
        }
        let head = data.prefix(limit)
        let end = head.lastIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? head.endIndex
        return FilePatch(text: String(decoding: head[..<end], as: UTF8.self), isTruncated: true)
    }
}
