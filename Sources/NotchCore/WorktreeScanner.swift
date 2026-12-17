import Foundation

/// One record of `git worktree list --porcelain`.
public struct WorktreeEntry: Sendable, Equatable {
    public var path: String
    public var head: String?
    /// Short name (`refs/heads/` stripped); nil on detached HEAD.
    public var branch: String?
    public var isDetached = false
    public var isBare = false
    public var lockedReason: String?
    public var prunableReason: String?

    public init(path: String) {
        self.path = path
    }

    public var isLocked: Bool { lockedReason != nil }
    public var isPrunable: Bool { prunableReason != nil }
    public var name: String { (path as NSString).lastPathComponent }
}

public enum WorktreePorcelain {
    /// Every record in order; the first one is the main worktree. `locked` and `prunable`
    /// may carry a reason or stand alone, so a bare keyword maps to an empty reason.
    public static func parse(_ text: String) -> [WorktreeEntry] {
        var entries: [WorktreeEntry] = []
        var current: WorktreeEntry?
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.isEmpty {
                if let done = current { entries.append(done) }
                current = nil
                continue
            }
            let (key, value) = split(line)
            if key == "worktree" {
                if let done = current { entries.append(done) }
                current = WorktreeEntry(path: value)
                continue
            }
            current?.apply(key: key, value: value)
        }
        if let done = current { entries.append(done) }
        return entries
    }

    private static func split(_ line: String) -> (String, String) {
        guard let space = line.firstIndex(of: " ") else { return (line, "") }
        return (String(line[..<space]), String(line[line.index(after: space)...]))
    }
}

private extension WorktreeEntry {
    mutating func apply(key: String, value: String) {
        switch key {
        case "HEAD": head = value
        case "branch":
            branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst(11)) : value
        case "detached": isDetached = true
        case "bare": isBare = true
        case "locked": lockedReason = value
        case "prunable": prunableReason = value
        default: break
        }
    }
}

/// How a branch tracks its remote, from `git for-each-ref`.
public struct UpstreamInfo: Sendable, Equatable {
    /// The branch name on the remote, which is the PR's head and can differ from the local name.
    public let remoteBranch: String
    public let isGone: Bool

    public init(remoteBranch: String, isGone: Bool) {
        self.remoteBranch = remoteBranch
        self.isGone = isGone
    }

    static let format = "%(refname:short)%00%(upstream:remoteref)%00%(upstream:track)"

    static func parse(_ text: String) -> [String: UpstreamInfo] {
        var result: [String: UpstreamInfo] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
                .map(String.init)
            guard fields.count == 3, fields[1].hasPrefix("refs/heads/") else { continue }
            result[fields[0]] = UpstreamInfo(
                remoteBranch: String(fields[1].dropFirst(11)), isGone: fields[2] == "[gone]")
        }
        return result
    }
}

public enum UnpushedState: Sendable, Equatable {
    case count(Int)
    case noUpstream
    case upstreamGone
    /// Detached HEAD has no upstream to compare with.
    case notApplicable
    case unknown(String)
}

public enum WorktreePRState: Sendable, Equatable {
    case open(SessionPR)
    case merged(SessionPR)
    case closed(SessionPR)
    case none
    /// Detached HEAD, or an origin that is not on GitHub.
    case notApplicable
    case unknown(String)

    init(_ pr: SessionPR?) {
        guard let pr else {
            self = .none
            return
        }
        switch pr.state {
        case .open: self = .open(pr)
        case .merged: self = .merged(pr)
        case .closed: self = .closed(pr)
        }
    }

    public var pullRequest: SessionPR? {
        switch self {
        case let .open(pr), let .merged(pr), let .closed(pr): pr
        case .none, .notApplicable, .unknown: nil
        }
    }
}

public struct WorktreeRow: Sendable, Equatable, Identifiable {
    public var id: String { entry.path }
    public let repo: RepoEntry
    public let entry: WorktreeEntry
    public let lastCommitAt: Date?
    /// Lines of `git status --porcelain`; nil when status failed.
    public let dirtyFiles: Int?
    public let unpushed: UnpushedState
    public let pr: WorktreePRState

    public init(
        repo: RepoEntry, entry: WorktreeEntry, lastCommitAt: Date?, dirtyFiles: Int?,
        unpushed: UnpushedState, pr: WorktreePRState
    ) {
        self.repo = repo
        self.entry = entry
        self.lastCommitAt = lastCommitAt
        self.dirtyFiles = dirtyFiles
        self.unpushed = unpushed
        self.pr = pr
    }

    public var path: String { entry.path }
    public var name: String { entry.name }
}

public enum RepoScanStatus: Sendable, Equatable {
    case scanned([WorktreeRow])
    case missing
    case notGitRepo(String)
}

public struct RepoScan: Sendable, Equatable {
    public let repo: RepoEntry
    public let status: RepoScanStatus

    public init(repo: RepoEntry, status: RepoScanStatus) {
        self.repo = repo
        self.status = status
    }
}

public enum ScanUpdate: Sendable, Equatable {
    case repo(RepoScan)
    case usage(path: String, DiskUsage?)
    case finished
}

/// Implemented by `PRLookup`; tests answer from a table.
public protocol PullRequestLookup: Sendable {
    func pullRequest(repo: String, branch: String) async throws -> SessionPR?
}

extension PRLookup: PullRequestLookup {}

public struct WorktreeScanner: Sendable {
    public static let gitConcurrency = 4
    public static let sizeConcurrency = 3

    private let runner: any CommandRunner
    private let fileSystem: any FileSystem
    private let prLookup: (any PullRequestLookup)?
    private let gitCommand: GitCommand

    public init(
        runner: any CommandRunner, fileSystem: any FileSystem,
        prLookup: (any PullRequestLookup)?, gitPath: String = "/usr/bin/git"
    ) {
        self.runner = runner
        self.fileSystem = fileSystem
        self.prLookup = prLookup
        gitCommand = GitCommand(runner: runner, gitPath: gitPath)
    }

    /// Git facts per repo first, then one size per worktree as each du finishes. Stopping the
    /// consumer (or cancelling its task) cancels the scan and the child processes with it.
    public func scan(repos: [RepoEntry]) -> AsyncStream<ScanUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: ScanUpdate.self)
        let task = Task(priority: .utility) {
            var paths: [String] = []
            for repo in repos {
                guard !Task.isCancelled else { break }
                let scan = await scanRepo(repo)
                if case let .scanned(rows) = scan.status { paths += rows.map(\.path) }
                continuation.yield(.repo(scan))
            }
            await Bounded.forEach(paths, limit: Self.sizeConcurrency) { path in
                await DiskUsageProbe.measure(path, runner: runner)
            } onResult: { path, usage in
                continuation.yield(.usage(path: path, usage))
            }
            if !Task.isCancelled { continuation.yield(.finished) }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func scanRepo(_ repo: RepoEntry) async -> RepoScan {
        guard fileSystem.exists(repo.path) else { return RepoScan(repo: repo, status: .missing) }
        do {
            let listing = try await list(repo)
            let rows = await Bounded.map(listing.entries, limit: Self.gitConcurrency) { entry in
                await inspect(entry, in: repo, listing: listing)
            }
            return RepoScan(repo: repo, status: .scanned(rows))
        } catch {
            return RepoScan(repo: repo, status: .notGitRepo(error.localizedDescription))
        }
    }

    /// Fresh facts for one worktree, read again right before an action so a commit made
    /// after the scan is not lost. nil when git no longer lists the path.
    public func inspect(repo: RepoEntry, path: String) async throws -> WorktreeRow? {
        let listing = try await list(repo)
        guard let entry = listing.entries.first(where: { $0.path == path }) else { return nil }
        return await inspect(entry, in: repo, listing: listing)
    }

    private struct Listing: Sendable {
        let entries: [WorktreeEntry]
        let upstreams: [String: UpstreamInfo]
        let slug: String?
    }

    /// Linked worktrees only: the first record is the main checkout and is never removable.
    private func list(_ repo: RepoEntry) async throws -> Listing {
        let porcelain = try await git(repo.path, ["worktree", "list", "--porcelain"])
        let entries = WorktreePorcelain.parse(porcelain).dropFirst().filter { !$0.isBare }
        let refs = (try? await git(repo.path, [
            "for-each-ref", "--format=\(UpstreamInfo.format)", "refs/heads",
        ])) ?? ""
        let origin = try? await git(repo.path, ["remote", "get-url", "origin"])
        let slug = origin.flatMap(RemoteURL.slug(from:)) ?? RemoteURL.slug(from: repo.cloneURL)
        return Listing(entries: Array(entries), upstreams: UpstreamInfo.parse(refs), slug: slug)
    }

    private func inspect(
        _ entry: WorktreeEntry, in repo: RepoEntry, listing: Listing
    ) async -> WorktreeRow {
        let upstream = entry.branch.flatMap { listing.upstreams[$0] }
        async let age = lastCommit(entry)
        async let dirty = dirtyCount(entry)
        async let unpushed = unpushed(entry, upstream: upstream)
        async let pr = pullRequest(entry, upstream: upstream, slug: listing.slug)
        return WorktreeRow(
            repo: repo, entry: entry, lastCommitAt: await age, dirtyFiles: await dirty,
            unpushed: await unpushed, pr: await pr)
    }

    private func lastCommit(_ entry: WorktreeEntry) async -> Date? {
        guard !entry.isPrunable,
            let text = try? await git(entry.path, ["log", "-1", "--format=%ct"]),
            let seconds = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    // --no-optional-locks: a plain status may take index.lock while a live session commits.
    private func dirtyCount(_ entry: WorktreeEntry) async -> Int? {
        guard !entry.isPrunable,
            let text = try? await git(entry.path, [
                "--no-optional-locks", "status", "--porcelain", "--untracked-files=all",
                "--ignore-submodules=none",
            ], readsContent: true)
        else { return nil }
        return text.split(whereSeparator: \.isNewline).count
    }

    private func unpushed(_ entry: WorktreeEntry, upstream: UpstreamInfo?) async -> UnpushedState {
        guard entry.branch != nil else { return .notApplicable }
        guard let upstream else { return .noUpstream }
        if upstream.isGone { return .upstreamGone }
        do {
            let text = try await git(entry.path, ["rev-list", "--count", "@{u}..HEAD"])
            guard let count = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return .unknown("rev-list printed \(text)")
            }
            return .count(count)
        } catch {
            return .unknown(error.localizedDescription)
        }
    }

    /// GitHub knows the PR by its remote head, so a branch tracking another name is looked
    /// up by that name.
    private func pullRequest(
        _ entry: WorktreeEntry, upstream: UpstreamInfo?, slug: String?
    ) async -> WorktreePRState {
        guard let local = entry.branch, let slug else { return .notApplicable }
        guard let prLookup else { return .unknown("gh not found") }
        do {
            let branch = upstream?.remoteBranch ?? local
            return WorktreePRState(try await prLookup.pullRequest(repo: slug, branch: branch))
        } catch {
            return .unknown(error.localizedDescription)
        }
    }

    private func git(
        _ directory: String, _ arguments: [String], readsContent: Bool = false
    ) async throws -> String {
        let filters = readsContent ? try await gitCommand.filterBlanks(of: directory) : nil
        let data = try await gitCommand.run(in: directory, arguments, filters: filters)
        return String(decoding: data, as: UTF8.self)
    }
}

enum Bounded {
    /// Results in input order, at most `limit` running at once.
    static func map<T: Sendable, R: Sendable>(
        _ items: [T], limit: Int, _ body: @escaping @Sendable (T) async -> R
    ) async -> [R] {
        var results: [Int: R] = [:]
        await forEach(Array(items.enumerated()), limit: limit) { pair in
            await body(pair.element)
        } onResult: { pair, result in
            results[pair.offset] = result
        }
        return items.indices.compactMap { results[$0] }
    }

    /// Stops starting new work once the task is cancelled; running bodies see the cancellation.
    static func forEach<T: Sendable, R: Sendable>(
        _ items: [T], limit: Int, _ body: @escaping @Sendable (T) async -> R,
        onResult: (T, R) -> Void
    ) async {
        await withTaskGroup(of: (T, R).self) { group in
            var iterator = items.makeIterator()
            for _ in 0..<max(1, limit) {
                guard let item = iterator.next() else { break }
                group.addTask { (item, await body(item)) }
            }
            while let (item, result) = await group.next() {
                onResult(item, result)
                if !Task.isCancelled, let next = iterator.next() {
                    group.addTask { (next, await body(next)) }
                }
            }
        }
    }
}
