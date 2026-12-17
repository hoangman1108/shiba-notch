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
/// 1. The last local URL (`localhost`, `127.0.0.1`, `0.0.0.0`, `[::1]` with a port) the prompt
///    names. The user said which page they mean.
/// 2. The URL an earlier turn of the session used, while its port still listens, so a session
///    keeps comparing the same page.
/// 3. The lowest port a process listens on whose cwd is the session's project root or inside
///    it. Claude Code's own loopback listeners share that cwd and are left out.
///
/// The host is always `localhost`: vite binds only `[::1]` and refuses `127.0.0.1`.
public enum DevServerURL {
    public static func choose(
        prompt: String?, remembered: URL?, listeners: [Listener], projectRoot: String
    ) -> URL? {
        let ports = Set(listeners.map(\.port))
        if let prompt, let named = named(in: prompt) { return named }
        if let remembered, let port = remembered.port, ports.contains(port) { return remembered }
        let root = normalized(projectRoot)
        guard root != "/" else { return nil }
        let owned = listeners.filter { listener in
            !ignoredProcesses.contains(listener.processName)
                && isInside(normalized(listener.cwd), root: root)
        }
        return owned.map(\.port).min().flatMap(localURL(port:))
    }

    /// The last local URL with a port in `text`, rewritten to `localhost`.
    public static func named(in text: String) -> URL? {
        let pattern =
            #/https?://(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]):(\d{2,5})([^\s"'`<>)\]]*)/#
        guard let match = text.matches(of: pattern).last,
              let port = Int(match.output.1), (1...65_535).contains(port)
        else { return nil }
        var path = String(match.output.2)
        while let last = path.last, ".,;:!?".contains(last) { path.removeLast() }
        let scheme = text[match.range].hasPrefix("https") ? "https" : "http"
        return URL(string: "\(scheme)://localhost:\(port)\(path.isEmpty ? "/" : path)")
    }

    private static let ignoredProcesses: Set<String> = ["claude"]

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
