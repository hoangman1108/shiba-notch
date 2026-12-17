import Foundation

/// A folder offered in the project menu for Ask and Code chats.
public struct ChatProject: Hashable, Sendable {
    public let path: String
    public let lastUsed: Date

    public init(path: String, lastUsed: Date) {
        self.path = path
        self.lastUsed = lastUsed
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
    public var name: String { url.lastPathComponent }
}

/// Builds the project menu from folders the user already works in: past chat picks, live
/// agent sessions and the newest Claude Code transcript in each `~/.claude/projects` folder.
/// Reads files, so call it off the main actor.
public enum ChatProjects {
    public static let menuLimit = 12
    /// A transcript's first lines hold its `cwd`; the rest is the conversation.
    static let transcriptHeadBytes = 64 * 1024

    /// One entry per repository, newest first. A linked worktree or a subfolder counts as its
    /// main checkout, so fifty worktrees of one repo show once.
    public static func list(
        candidates: [(path: String, date: Date)], excluding excluded: [String],
        fileManager: FileManager = .default
    ) -> [ChatProject] {
        var newest: [String: Date] = [:]
        for candidate in candidates {
            guard isWorthListing(candidate.path, excluding: excluded) else { continue }
            let root = repositoryRoot(of: candidate.path, fileManager: fileManager)
            var isDirectory: ObjCBool = false
            guard isWorthListing(root, excluding: excluded),
                fileManager.fileExists(atPath: root, isDirectory: &isDirectory),
                isDirectory.boolValue
            else { continue }
            newest[root] = max(newest[root] ?? .distantPast, candidate.date)
        }
        let projects = newest.map { ChatProject(path: $0.key, lastUsed: $0.value) }
        return Array(
            projects.sorted { ($0.lastUsed, $1.path) > ($1.lastUsed, $0.path) }.prefix(menuLimit))
    }

    /// Temporary and app-owned folders: scratch sessions, not projects. Cloud drives also
    /// live under `~/Library` (`CloudStorage`, `Mobile Documents`) and stay listed.
    public static let temporaryFolders: [String] = {
        let library = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/"
        return ["/tmp", "/private/tmp", "/var/folders", "/private/var"]
            + ["Application Support", "Caches", "Containers", "Group Containers", "Developer"]
            .map { library + $0 }
    }()

    /// The home folder itself and the filesystem root are never projects: Ask would read
    /// everything under them.
    static func isWorthListing(_ path: String, excluding excluded: [String]) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard path.hasPrefix("/"), path != "/", path != home else { return false }
        return !excluded.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// The main checkout holding `path`, or `path` itself outside a repository. Uses the
    /// `.git` entry rather than running git, which would take seconds over hundreds of folders.
    static func repositoryRoot(of path: String, fileManager: FileManager = .default) -> String {
        var folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        while folder.path != "/" {
            let dotGit = folder.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                if isDirectory.boolValue { return folder.path }
                return mainCheckout(linkedBy: dotGit) ?? folder.path
            }
            folder.deleteLastPathComponent()
        }
        return path
    }

    /// A linked worktree's `.git` file reads `gitdir: <main>/.git/worktrees/<name>`.
    private static func mainCheckout(linkedBy dotGit: URL) -> String? {
        guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
            let line = text.split(whereSeparator: \.isNewline).first,
            line.hasPrefix("gitdir: ")
        else { return nil }
        let gitDir = URL(
            fileURLWithPath: String(line.dropFirst("gitdir: ".count)),
            relativeTo: dotGit.deletingLastPathComponent())
        let components = gitDir.standardizedFileURL.pathComponents
        guard components.count > 3, components[components.count - 2] == "worktrees",
            components[components.count - 3] == ".git"
        else { return nil }
        // git writes the way back in `<gitdir>/gitdir`; a `.git` file without it could point
        // anywhere, such as a folder far wider than the project.
        let backLink = try? String(
            contentsOf: gitDir.appendingPathComponent("gitdir"), encoding: .utf8)
        let linked = backLink.map {
            URL(fileURLWithPath: $0.trimmingCharacters(in: .whitespacesAndNewlines))
                .standardizedFileURL.resolvingSymlinksInPath().path
        }
        guard linked == dotGit.standardizedFileURL.resolvingSymlinksInPath().path
        else { return nil }
        return NSString.path(withComponents: Array(components.dropLast(3)))
    }

    /// The `cwd` of the newest transcript in each project folder, dated by that file.
    public static func transcriptFolders(
        in projectsDirectory: URL, fileManager: FileManager = .default
    ) -> [(path: String, date: Date)] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard
            let folders = try? fileManager.contentsOfDirectory(
                at: projectsDirectory, includingPropertiesForKeys: nil)
        else { return [] }
        var found: [(path: String, date: Date)] = []
        for folder in folders {
            let transcripts =
                (try? fileManager.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: keys)) ?? []
            let dated = transcripts.filter { $0.pathExtension == "jsonl" }.compactMap { url in
                (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate)
                    .map { (url, $0) }
            }
            guard let newest = dated.max(by: { $0.1 < $1.1 }),
                let cwd = cwd(inTranscript: newest.0)
            else { continue }
            found.append((cwd, newest.1))
        }
        return found
    }

    static func cwd(inTranscript url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: transcriptHeadBytes) else { return nil }
        for line in head.split(separator: UInt8(ascii: "\n")) {
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                let cwd = object["cwd"] as? String
            {
                return cwd
            }
        }
        return nil
    }
}
