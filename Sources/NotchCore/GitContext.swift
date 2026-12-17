import Foundation

public struct GitContext: Sendable, Equatable, Codable {
    /// `owner/name` parsed from `origin`; nil without an origin or for a non-GitHub host.
    public let repoSlug: String?
    /// nil on detached HEAD.
    public let branch: String?
    /// Abbreviated commit, set only on detached HEAD so the row has something to show.
    public let detachedSHA: String?
    public let worktreeRoot: String
    public let isLinkedWorktree: Bool

    public init(
        repoSlug: String?,
        branch: String?,
        detachedSHA: String? = nil,
        worktreeRoot: String,
        isLinkedWorktree: Bool
    ) {
        self.repoSlug = repoSlug
        self.branch = branch
        self.detachedSHA = detachedSHA
        self.worktreeRoot = worktreeRoot
        self.isLinkedWorktree = isLinkedWorktree
    }
}

/// The three lines of `git rev-parse --show-toplevel --git-common-dir --abbrev-ref HEAD`.
struct RevParse: Equatable {
    let worktreeRoot: String
    let isLinkedWorktree: Bool
    let branch: String?

    /// `--git-common-dir` is relative to `cwd` in the main worktree (".git", "../.git") and
    /// absolute in a linked one, so it is resolved against `cwd` before comparing.
    init?(output: String, cwd: String) {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count >= 3, lines[0].hasPrefix("/") else { return nil }
        worktreeRoot = lines[0]
        let base = URL(fileURLWithPath: cwd, isDirectory: true)
        let commonDir = URL(fileURLWithPath: lines[1], relativeTo: base)
        let ownGitDir = URL(fileURLWithPath: lines[0]).appendingPathComponent(".git")
        isLinkedWorktree = Self.canonical(commonDir) != Self.canonical(ownGitDir)
        branch = lines[2] == "HEAD" ? nil : lines[2]
    }

    // /tmp vs /private/tmp would otherwise mark a plain clone as linked.
    private static func canonical(_ url: URL) -> String {
        url.absoluteURL.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

public enum RemoteURL {
    /// `owner/name` for github.com remotes in https, ssh or scp form; nil for anything else,
    /// including enterprise hosts, which `gh` would query against the wrong server.
    public static func slug(from remote: String) -> String? {
        let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let path = githubPath(trimmed) else { return nil }
        var parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
        let slug = parts.joined(separator: "/")
        return PRService.isValidRepo(slug) ? slug : nil
    }

    private static func githubPath(_ remote: String) -> String? {
        if remote.contains("://") {
            guard let components = URLComponents(string: remote),
                let host = components.host?.lowercased(), host == "github.com"
            else { return nil }
            let scheme = components.scheme?.lowercased()
            guard scheme == "https" || scheme == "ssh" || scheme == "git" else { return nil }
            return components.path
        }
        // scp-like form: [user@]github.com:owner/name.git
        guard let colon = remote.firstIndex(of: ":") else { return nil }
        let authority = remote[..<colon]
        let host = authority.split(separator: "@").last.map { $0.lowercased() }
        guard host == "github.com" else { return nil }
        return String(remote[remote.index(after: colon)...])
    }
}

/// Which hook event asked for the context; decides whether a cached value may be refreshed.
public enum GitRefreshTrigger: Sendable {
    case promptSubmitted
    case stopped
    case other

    public init(hookEventName: String) {
        switch hookEventName {
        case "UserPromptSubmit": self = .promptSubmitted
        case "Stop": self = .stopped
        default: self = .other
        }
    }
}

public actor GitContextResolver {
    private struct Entry {
        let context: GitContext?
        let resolvedAt: Date
    }

    public static let minimumRefreshInterval: TimeInterval = 10

    private let runner: any CommandRunner
    private let gitPath: String
    private let now: @Sendable () -> Date
    private var cache: [String: Entry] = [:]
    private var inFlight: [String: Task<GitContext?, Never>] = [:]

    public init(
        runner: any CommandRunner,
        gitPath: String = "/usr/bin/git",
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.runner = runner
        self.gitPath = gitPath
        self.now = now
    }

    /// Cached context for `cwd`, refreshed when `trigger` allows and the entry is older than
    /// `minimumRefreshInterval`. A non-repo `cwd` is retried only on the next prompt.
    public func context(for cwd: String, trigger: GitRefreshTrigger) async -> GitContext? {
        if let entry = cache[cwd], !shouldRefresh(entry, trigger: trigger) {
            return entry.context
        }
        if let running = inFlight[cwd] { return await running.value }
        let task = Task { await resolve(cwd) }
        inFlight[cwd] = task
        let context = await task.value
        inFlight[cwd] = nil
        cache[cwd] = Entry(context: context, resolvedAt: now())
        return context
    }

    public func cached(for cwd: String) -> GitContext? {
        cache[cwd]?.context
    }

    private func shouldRefresh(_ entry: Entry, trigger: GitRefreshTrigger) -> Bool {
        switch trigger {
        case .other: return false
        case .stopped where entry.context == nil: return false
        case .stopped, .promptSubmitted:
            return now().timeIntervalSince(entry.resolvedAt) >= Self.minimumRefreshInterval
        }
    }

    private func resolve(_ cwd: String) async -> GitContext? {
        let revParse: RevParse
        do {
            let data = try await runner.run(gitPath, [
                "-C", cwd, "rev-parse", "--show-toplevel", "--git-common-dir", "--abbrev-ref",
                "HEAD",
            ])
            guard let parsed = RevParse(output: String(decoding: data, as: UTF8.self), cwd: cwd)
            else { return nil }
            revParse = parsed
        } catch {
            // Not a repo, an unborn branch, or git missing: all mean "no branch to show".
            return nil
        }
        async let slug = originSlug(cwd)
        async let sha = revParse.branch == nil ? shortSHA(cwd) : nil
        return GitContext(
            repoSlug: await slug, branch: revParse.branch, detachedSHA: await sha,
            worktreeRoot: revParse.worktreeRoot, isLinkedWorktree: revParse.isLinkedWorktree)
    }

    // No origin is a normal repo state, so it yields a nil slug rather than a nil context.
    private func originSlug(_ cwd: String) async -> String? {
        guard let data = try? await runner.run(gitPath, ["-C", cwd, "remote", "get-url", "origin"])
        else { return nil }
        return RemoteURL.slug(from: String(decoding: data, as: UTF8.self))
    }

    private func shortSHA(_ cwd: String) async -> String? {
        guard let data = try? await runner.run(gitPath, ["-C", cwd, "rev-parse", "--short", "HEAD"])
        else { return nil }
        let sha = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sha.isEmpty ? nil : sha
    }
}
