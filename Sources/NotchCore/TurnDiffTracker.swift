import Foundation

/// A tree git wrote for a worktree's whole state: tracked changes and untracked, not ignored
/// files.
struct TreeSnapshot: Sendable, Equatable {
    let worktreeRoot: String
    let tree: String
}

/// Reads worktrees into trees without touching the working tree, the real index or the stash.
///
/// `git stash create` is not used: it leaves untracked files out, so an untracked file that
/// existed before the prompt would show as added by every turn, and it refreshes the real
/// index. Instead a copy of the index (kept for its stat cache, so unchanged files are not
/// hashed again) takes `add -A` and `write-tree` through `GIT_INDEX_FILE`. A clean tree
/// yields HEAD's tree, so no fallback is needed.
struct TreeSnapshotter: Sendable {
    let runner: any CommandRunner
    let gitPath: String
    let temporaryDirectory: URL

    /// nil when `cwd` is not inside a git worktree.
    func snapshot(_ cwd: String) async throws -> TreeSnapshot? {
        guard let location = try await locate(cwd) else { return nil }
        let untracked = try await git(location.root, [
            "ls-files", "--others", "--exclude-standard", "-z",
        ])
        let untrackedCount = untracked.split(separator: 0).count
        guard untrackedCount <= TurnDiffLimits.maxUntrackedFiles else {
            throw TurnDiffError.tooManyUntracked(count: untrackedCount, root: location.root)
        }
        let scratch = temporaryDirectory
            .appendingPathComponent("shiba-notch-turn-\(UUID().uuidString).index")
        defer {
            try? FileManager.default.removeItem(at: scratch)
            try? FileManager.default.removeItem(at: scratch.appendingPathExtension("lock"))
        }
        if FileManager.default.fileExists(atPath: location.index) {
            try FileManager.default.copyItem(
                at: URL(fileURLWithPath: location.index), to: scratch)
        }
        try await addAll(location.root, index: scratch.path)
        let output = try await git(location.root, ["write-tree"], index: scratch.path)
        let tree = String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tree.isEmpty else { throw TurnDiffError.unexpectedOutput(command: "write-tree") }
        return TreeSnapshot(worktreeRoot: location.root, tree: tree)
    }

    /// A nested repo with no commit checked out makes plain `add -A` abort, so errors are
    /// skipped and the exit code 1 they leave is accepted; the rest of the tree is still added.
    private func addAll(_ root: String, index: String) async throws {
        do {
            _ = try await git(
                root, ["-c", "advice.addEmbeddedRepo=false", "add", "-A", "--ignore-errors"],
                index: index)
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == 1 {
            return
        }
    }

    func diff(from base: TreeSnapshot, to head: TreeSnapshot) async throws -> TurnDiff {
        let root = base.worktreeRoot
        let range = Self.diffFlags + [base.tree, head.tree]
        async let numstat = git(root, ["diff-tree", "--numstat"] + range)
        async let names = git(root, ["diff-tree", "--name-status"] + range)
        let counts = TurnDiffParser.counts(try await numstat)
        let statuses = TurnDiffParser.statuses(try await names)
        var insertions = 0
        var deletions = 0
        for count in counts.values {
            insertions += count.insertions ?? 0
            deletions += count.deletions ?? 0
        }
        let files = statuses.prefix(TurnDiffLimits.maxFiles).map { entry in
            let count = counts[entry.path]
            return TurnFileChange(
                path: entry.path, status: entry.status,
                insertions: count?.insertions ?? nil, deletions: count?.deletions ?? nil)
        }
        return TurnDiff(
            worktreeRoot: base.worktreeRoot, baseTree: base.tree, headTree: head.tree,
            summary: TurnDiffSummary(
                filesChanged: statuses.count, insertions: insertions, deletions: deletions),
            files: Array(files))
    }

    func patch(_ diff: TurnDiff, path: String) async throws -> FilePatch {
        let data = try await git(diff.worktreeRoot, [
            "--literal-pathspecs", "diff-tree", "-p", "--no-textconv",
        ] + Self.diffFlags + [diff.baseTree, diff.headTree, "--", path])
        return TurnDiffParser.patch(data, limit: TurnDiffLimits.maxPatchBytes)
    }

    /// Fixed so a user's git config (external diff, colour, rename detection) cannot change
    /// what is parsed. Gitlinks are left out: `add -A` records every nested repo (another
    /// worktree, a vendored clone) as one, and its commits are not this turn's edits.
    private static let diffFlags = [
        "-r", "-z", "--no-renames", "--no-color", "--no-ext-diff", "--ignore-submodules=all",
    ]

    private struct Location {
        let root: String
        let index: String
    }

    private func locate(_ cwd: String) async throws -> Location? {
        let output: Data
        do {
            output = try await runner.run(gitPath, [
                "-C", cwd, "rev-parse", "--show-toplevel", "--git-path", "index",
            ])
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == 128 {
            return nil
        }
        let lines = String(decoding: output, as: UTF8.self)
            .split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count == 2, lines[0].hasPrefix("/") else { return nil }
        // `--git-path` is relative to cwd in the main checkout and absolute in a linked one.
        let index = URL(fileURLWithPath: lines[1], relativeTo: URL(fileURLWithPath: cwd))
        return Location(root: lines[0], index: index.standardizedFileURL.path)
    }

    /// `index` swaps the index through the environment, which `CommandRunner` does not take,
    /// so the command runs under `env`.
    private func git(_ root: String, _ arguments: [String], index: String? = nil) async throws
        -> Data
    {
        let gitArguments = ["--no-optional-locks", "-C", root] + arguments
        guard let index else { return try await runner.run(gitPath, gitArguments) }
        let environment = ["GIT_INDEX_FILE=\(index)", gitPath]
        return try await runner.run("/usr/bin/env", environment + gitArguments)
    }
}

/// Snapshots a session's worktree when a prompt is submitted and diffs it at Stop.
///
/// Keyed by session id, since two sessions can share a cwd. A second prompt before Stop keeps
/// the first snapshot: the diff then covers everything since the last Stop, which is the
/// change nobody has been shown yet.
public actor TurnDiffTracker {
    private let snapshotter: TreeSnapshotter
    private var pending: [String: Task<Result<TreeSnapshot?, any Error>, Never>] = [:]
    private var latest: [String: TurnDiff] = [:]
    /// The Stop still diffing for each session; SessionEnd clears it so the result is dropped.
    private var stopping: [String: UUID] = [:]

    public init(
        runner: any CommandRunner = ProcessRunner(timeout: TurnDiffLimits.gitTimeout),
        gitPath: String = "/usr/bin/git",
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        snapshotter = TreeSnapshotter(
            runner: runner, gitPath: gitPath, temporaryDirectory: temporaryDirectory)
    }

    /// Returns once the snapshot is written. The hook server answers a hook only after its
    /// event handler returns, and Claude Code waits for UserPromptSubmit hooks before the model
    /// starts, so awaiting this keeps the turn's first edit out of the snapshot for as long as
    /// the hook script waits (1 s). A failure is kept and thrown by `stopped`.
    public func promptSubmitted(sessionId: String, cwd: String) async {
        if let running = pending[sessionId] {
            _ = await running.value
            return
        }
        let snapshotter = snapshotter
        let task = Task<Result<TreeSnapshot?, any Error>, Never> {
            do {
                return .success(try await snapshotter.snapshot(cwd))
            } catch {
                return .failure(error)
            }
        }
        pending[sessionId] = task
        _ = await task.value
    }

    /// The turn's diff, also kept as `latestDiff(for:)`. nil when the prompt had no snapshot:
    /// a non-git cwd, or a Stop without a prompt seen. Throws a git or limit error, which also
    /// clears the previous turn's diff so the card does not show a stale one.
    @discardableResult
    public func stopped(sessionId: String) async throws -> TurnDiff? {
        guard let task = pending.removeValue(forKey: sessionId) else { return nil }
        latest[sessionId] = nil
        let token = UUID()
        stopping[sessionId] = token
        defer { if stopping[sessionId] == token { stopping[sessionId] = nil } }
        guard let base = try await task.value.get() else { return nil }
        guard let head = try await snapshotter.snapshot(base.worktreeRoot) else { return nil }
        let diff = try await snapshotter.diff(from: base, to: head)
        // SessionEnd often lands while git runs; storing then would outlive the session.
        if stopping[sessionId] == token { latest[sessionId] = diff }
        return diff
    }

    public func latestDiff(for sessionId: String) -> TurnDiff? {
        latest[sessionId]
    }

    /// Also call it when a session is dropped for being idle, or its entries stay.
    public func sessionEnded(sessionId: String) {
        pending.removeValue(forKey: sessionId)?.cancel()
        stopping[sessionId] = nil
        latest[sessionId] = nil
    }

    /// The unified diff of one file of `diff`, read on demand from the two trees.
    public nonisolated func patch(for path: String, in diff: TurnDiff) async throws -> FilePatch {
        try await snapshotter.patch(diff, path: path)
    }
}
