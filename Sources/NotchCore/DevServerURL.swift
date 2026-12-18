import Foundation

/// A TCP port some process listens on, with what is needed to tell whose server it is.
public struct Listener: Sendable, Equatable {
    public let port: Int
    public let pid: Int32
    public let processName: String
    /// Empty when the process's cwd could not be read.
    public let cwd: String

    public init(port: Int, pid: Int32, processName: String, cwd: String) {
        self.port = port
        self.pid = pid
        self.processName = processName
        self.cwd = cwd
    }
}

/// Picks the page Before/After captures for a session's turn.
///
/// The rule, in order:
/// 1. The last loopback URL (`localhost`, `127.0.0.1` or `[::1]`, with a port) the prompt
///    names, when that port is one rule 3 would pick from or one an earlier turn of the session
///    used. A pasted URL of another project's server is ignored, so the notch never loads a
///    page the session has nothing to do with.
/// 2. The URL an earlier turn of the session used, while its port still listens, so a session
///    keeps comparing the same page.
/// 3. The lowest port a process listens on whose cwd is the session's project root or inside
///    it, but not inside another repo or worktree nested in it: Claude Code puts worktrees in
///    the main checkout's `.claude/worktrees/`, and a session in `~` holds every repo. A
///    submodule is part of the project and still counts. Claude Code's own loopback listeners
///    share that cwd and are left out.
///
/// The host is always `localhost`: vite binds only `[::1]` and refuses `127.0.0.1`.
public enum DevServerURL {
    public static func choose(
        prompt: String?, remembered: URL?, usedPorts: Set<Int> = [], listeners: [Listener],
        projectRoot: String, isSeparateRepo: (String) -> Bool = DevServerURL.isSeparateRepo
    ) -> URL? {
        let owned = ownedPorts(listeners, projectRoot: projectRoot, isSeparateRepo: isSeparateRepo)
        if let prompt, let named = named(in: prompt), let port = named.port,
           owned.contains(port) || usedPorts.contains(port) {
            return named
        }
        let listening = Set(listeners.map(\.port))
        if let remembered, let port = remembered.port, listening.contains(port) {
            return remembered
        }
        return owned.min().flatMap(localURL(port:))
    }

    /// The last loopback URL with a port in `text`, rewritten to `localhost`. A URL with user
    /// info (`http://localhost:3000@example.com/`), a port outside 1–65535 or another host is
    /// skipped, as if the text did not name it.
    public static func named(in text: String) -> URL? {
        // A bracketed IPv6 host, then no brackets, so a Markdown link splits into its parts.
        let candidates = text.matches(
            of: #/(?i)https?://(?:\[[0-9a-f:]+\])?[^\s"'`<>()\[\]]+/#)
        for match in candidates.reversed() {
            if let url = loopbackURL(trimmed(String(match.output))) { return url }
        }
        return nil
    }

    /// Whether a page load may go to `url`: loopback hosts only.
    public static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { return false }
        return loopbackHosts.contains(host)
    }

    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]
    private static let ignoredProcesses: Set<String> = ["claude"]

    /// Prose wraps URLs in brackets and ends sentences after them.
    private static func trimmed(_ candidate: String) -> String {
        var text = candidate
        while let last = text.last, ".,;:!?)]}".contains(last) { text.removeLast() }
        return text
    }

    private static func loopbackURL(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(), loopbackHosts.contains(host),
              let port = parts.port, (1...65_535).contains(port)
        else { return nil }
        var local = URLComponents()
        local.scheme = scheme
        local.host = "localhost"
        local.port = port
        local.percentEncodedPath = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        local.percentEncodedQuery = parts.percentEncodedQuery
        local.percentEncodedFragment = parts.percentEncodedFragment
        return local.url
    }

    /// Whether `directory` is the top of a repo or worktree of its own: it holds a `.git`
    /// folder, or a `.git` file whose `gitdir:` is not under a `modules/` folder, as a
    /// submodule's is.
    public static func isSeparateRepo(_ directory: String) -> Bool {
        let gitPath = directory + "/.git"
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: gitPath, isDirectory: &isFolder) else {
            return false
        }
        if isFolder.boolValue { return true }
        guard let pointer = try? String(contentsOfFile: gitPath, encoding: .utf8) else {
            return true
        }
        return !pointer.contains("/modules/")
    }

    private static func ownedPorts(
        _ listeners: [Listener], projectRoot: String, isSeparateRepo: (String) -> Bool
    ) -> Set<Int> {
        let root = normalized(projectRoot)
        guard root != "/" else { return [] }
        let owned = listeners.filter { listener in
            let cwd = normalized(listener.cwd)
            return !ignoredProcesses.contains(listener.processName)
                && isInside(cwd, root: root)
                && !isInNestedRepo(cwd, root: root, isSeparateRepo: isSeparateRepo)
        }
        return Set(owned.map(\.port))
    }

    /// Whether a folder between `path` and `root`, `path` included and `root` not, is a repo or
    /// worktree of its own: the server then belongs to it, not to the session.
    private static func isInNestedRepo(
        _ path: String, root: String, isSeparateRepo: (String) -> Bool
    ) -> Bool {
        var directory = path
        while directory != root, directory.count > root.count {
            if isSeparateRepo(directory) { return true }
            directory = (directory as NSString).deletingLastPathComponent
        }
        return false
    }

    private static func localURL(port: Int) -> URL? {
        URL(string: "http://localhost:\(port)/")
    }

    private static func normalized(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        let standard = (path as NSString).standardizingPath
        // libproc reports realpaths; hooks may send /var/... for /private/var/....
        return standard.hasPrefix("/var/") || standard.hasPrefix("/tmp/")
            ? "/private" + standard : standard
    }

    private static func isInside(_ path: String, root: String) -> Bool {
        !path.isEmpty && (path == root || path.hasPrefix(root + "/"))
    }
}
