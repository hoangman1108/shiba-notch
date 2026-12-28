import Foundation

/// One `name|clone_url|target_path` line of `~/hconfig/repos.conf`.
public struct RepoEntry: Sendable, Equatable, Hashable {
    public let name: String
    public let cloneURL: String
    public let path: String

    public init(name: String, cloneURL: String, path: String) {
        self.name = name
        self.cloneURL = cloneURL
        self.path = path
    }
}

public enum ReposConf {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("hconfig/repos.conf")
    }

    /// The repos in the file at `url`, or nil when there is no such file: not having one means no
    /// repos are set up, not an error. Any other read failure still throws.
    public static func load(from url: URL, home: String) throws -> [RepoEntry]? {
        do {
            return parse(try String(contentsOf: url, encoding: .utf8), home: home)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    /// Skips comments, blank lines and lines without exactly three non-empty fields; the file
    /// is shared with shell scripts, so a malformed line must not hide the rest.
    public static func parse(_ text: String, home: String) -> [RepoEntry] {
        var entries: [RepoEntry] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count == 3, !fields.contains(where: \.isEmpty) else { continue }
            entries.append(RepoEntry(
                name: fields[0], cloneURL: fields[1], path: expandHome(fields[2], home: home)))
        }
        return entries
    }

    static func expandHome(_ path: String, home: String) -> String {
        for prefix in ["${HOME}", "$HOME", "~"]
        where path == prefix || path.hasPrefix(prefix + "/") {
            return home + path.dropFirst(prefix.count)
        }
        return path
    }
}
