import Foundation

public enum PRState: String, Codable, Sendable, Equatable {
    case open
    case merged
    case closed
}

/// The PR a session's branch belongs to, as the session row shows it.
public struct SessionPR: Codable, Sendable, Equatable {
    public let number: Int
    public let url: URL
    public let state: PRState
    public let ciState: CIState
    public let unresolvedThreads: Int?
    /// The PR's head commit as GitHub has it; set by the on-demand lookup only.
    public let headRefOid: String?

    public init(
        number: Int, url: URL, state: PRState, ciState: CIState, unresolvedThreads: Int?,
        headRefOid: String? = nil
    ) {
        self.number = number
        self.url = url
        self.state = state
        self.ciState = ciState
        self.unresolvedThreads = unresolvedThreads
        self.headRefOid = headRefOid
    }

    /// Every PR `PRService.fetch` loads is open.
    public init(openPR pr: PullRequest) {
        self.init(
            number: pr.number, url: pr.url, state: .open, ciState: pr.ciState,
            unresolvedThreads: pr.unresolvedThreads)
    }
}

public enum SessionPRMatcher {
    /// The loaded PR whose head is the session's branch. Repo case can differ between the origin
    /// URL and GitHub's canonical `nameWithOwner`; branch names are case-sensitive.
    public static func match(_ context: GitContext, in prs: [PullRequest]) -> PullRequest? {
        guard let slug = context.repoSlug?.lowercased(), let branch = context.branch else {
            return nil
        }
        return prs.first { $0.repo.lowercased() == slug && $0.headRefName == branch }
    }

    /// Branch names reach `gh` as argv, so the risk is option injection, not shell parsing:
    /// reject a leading `-` and anything `git check-ref-format` would refuse anyway.
    public static func isValidBranch(_ branch: String) -> Bool {
        guard !branch.isEmpty, !branch.hasPrefix("-"), !branch.hasSuffix("/"),
            !branch.hasSuffix(".lock"), !branch.contains(".."), !branch.contains("@{")
        else { return false }
        let forbidden = CharacterSet(charactersIn: " ~^:?*[\\")
            .union(.controlCharacters)
            .union(.whitespacesAndNewlines)
        return !branch.unicodeScalars.contains { forbidden.contains($0) }
    }
}

public enum PRLookupError: LocalizedError, Equatable {
    case invalidInput(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidInput(detail): return "Not looked up: \(detail)"
        }
    }
}

/// On-demand `gh pr list --head` for sessions whose branch is not among the loaded PRs.
/// Results, "no PR" included, are cached per (repo, branch) for `ttl` seconds; a failure is
/// replayed for `failureBackoff` seconds so an offline gh is not spawned on every hook event.
public actor PRLookup {
    private struct Entry {
        let result: Result<SessionPR?, any Error>
        let fetchedAt: Date
    }

    static let fields =
        "number,title,url,state,isDraft,headRefName,headRefOid,statusCheckRollup"
    public static let failureBackoff: TimeInterval = 60

    private let runner: any CommandRunner
    private let ghPath: String
    private let ttl: TimeInterval
    private let now: @Sendable () -> Date
    private var cache: [String: Entry] = [:]
    private var inFlight: [String: Task<SessionPR?, any Error>] = [:]

    public init(
        runner: any CommandRunner,
        ghPath: String,
        ttl: TimeInterval,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.runner = runner
        self.ghPath = ghPath
        self.ttl = ttl
        self.now = now
    }

    /// Throws `PRLookupError.invalidInput` before running gh, or the gh/decoding error.
    public func pullRequest(repo: String, branch: String) async throws -> SessionPR? {
        guard PRService.isValidRepo(repo) else {
            throw PRLookupError.invalidInput("`\(repo)` is not an `owner/name` repo")
        }
        guard SessionPRMatcher.isValidBranch(branch) else {
            throw PRLookupError.invalidInput("branch name is not a plain git ref")
        }
        let key = SessionLink.lookupKey(repo: repo, branch: branch)
        if let entry = cache[key], isFresh(entry) { return try entry.result.get() }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { try await fetch(repo: repo, branch: branch) }
        inFlight[key] = task
        let result: Result<SessionPR?, any Error>
        do {
            result = .success(try await task.value)
        } catch {
            result = .failure(error)
        }
        inFlight[key] = nil
        cache[key] = Entry(result: result, fetchedAt: now())
        return try result.get()
    }

    private func isFresh(_ entry: Entry) -> Bool {
        let age = now().timeIntervalSince(entry.fetchedAt)
        switch entry.result {
        case .success: return age < ttl
        case .failure: return age < min(ttl, Self.failureBackoff)
        }
    }

    private func fetch(repo: String, branch: String) async throws -> SessionPR? {
        let data = try await runner.run(ghPath, [
            "pr", "list", "-R", repo, "--head", branch, "--state", "all", "--limit", "1",
            "--json", Self.fields,
        ])
        return try Self.parse(data)
    }

    static func parse(_ data: Data) throws -> SessionPR? {
        guard let item = try PRService.decoder.decode([LookupItem].self, from: data).first else {
            return nil
        }
        return SessionPR(
            number: item.number, url: item.url, state: item.prState,
            ciState: PRService.ciState(for: item.statusCheckRollup), unresolvedThreads: nil,
            headRefOid: item.headRefOid)
    }
}

struct LookupItem: Decodable {
    let number: Int
    let url: URL
    let state: String
    let headRefOid: String?
    let statusCheckRollup: [CheckContext]?

    var prState: PRState {
        switch state.uppercased() {
        case "MERGED": .merged
        case "CLOSED": .closed
        default: .open
        }
    }
}

public enum PRLinkState: Sendable, Equatable {
    case linked(SessionPR)
    case none
    /// The on-demand lookup has not answered yet.
    case pending
    case failed(String)
}

/// What a session row shows under its title: the branch, and the PR when one can be looked up.
public struct SessionLink: Sendable, Equatable {
    public let git: GitContext
    /// nil when there is nothing to look up: detached HEAD or a non-GitHub origin.
    public let pr: PRLinkState?

    public init(git: GitContext, pr: PRLinkState?) {
        self.git = git
        self.pr = pr
    }

    public static func lookupKey(repo: String, branch: String) -> String {
        "\(repo.lowercased())\n\(branch)"
    }

    /// Loaded PRs win over lookups, so CI and threads come from the fresher, richer source.
    public static func make(
        git: GitContext, loaded prs: [PullRequest], lookups: [String: PRLinkState]
    ) -> SessionLink {
        guard let repo = git.repoSlug, let branch = git.branch else {
            return SessionLink(git: git, pr: nil)
        }
        if let pr = SessionPRMatcher.match(git, in: prs) {
            return SessionLink(git: git, pr: .linked(SessionPR(openPR: pr)))
        }
        return SessionLink(git: git, pr: lookups[lookupKey(repo: repo, branch: branch)] ?? .pending)
    }
}
