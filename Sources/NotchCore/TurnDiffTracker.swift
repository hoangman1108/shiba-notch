import Foundation

/// A tree git wrote for a worktree's whole state: tracked changes and untracked, not ignored
/// files.
struct TreeSnapshot: Sendable, Equatable {
    let location: WorktreeLocation
    let tree: String
    let objects: TurnObjects
    /// Untracked files over `TurnDiffLimits.maxUntrackedFileBytes`, left out of `tree`.
    let skippedLargeFiles: [String: FileStamp]
}

struct WorktreeLocation: Sendable, Equatable {
    let root: String
    let index: String
    let objects: String

    /// False once the worktree was removed or moved, which git would report as an error.
    var exists: Bool {
        FileManager.default.fileExists(atPath: root + "/.git")
    }
}

/// Enough to tell whether a skipped file changed between two snapshots without reading it.
struct FileStamp: Sendable, Equatable {
    let size: Int
    let modified: Date?
}

/// Reads worktrees into trees without touching the working tree, the real index or the stash.
///
/// `git stash create` is not used: it leaves untracked files out, so an untracked file that
/// existed before the prompt would show as added by every turn, and it refreshes the real
/// index. Instead a copy of the index (kept for its stat cache, so unchanged files are not
/// hashed again) takes `add -A` and `write-tree` through `GIT_INDEX_FILE`. A clean tree
/// yields HEAD's tree, so no fallback is needed. The blobs and trees go to a private object
/// directory with the repo's store as an alternate, so the repo never collects unreachable
/// objects from them.
struct TreeSnapshotter: Sendable {
    let git: GitCommand
    let temporaryDirectory: URL

    /// nil when `cwd` is not inside a git worktree. `objectDirectory` must exist.
    func snapshot(_ cwd: String, objectDirectory: String) async throws -> TreeSnapshot? {
        guard let location = try await locate(cwd) else { return nil }
        return try await snapshot(location, objectDirectory: objectDirectory)
    }

    /// Takes a known location, so a Stop does not ask git again where its prompt's worktree is.
    func snapshot(
        _ location: WorktreeLocation, objectDirectory: String
    ) async throws -> TreeSnapshot {
        let objects = TurnObjects(directory: objectDirectory, repository: location.objects)
        let untracked = try await run(location.root, [
            "ls-files", "--others", "--exclude-standard", "-z",
        ])
        let untrackedPaths = TurnDiffParser.nulFields(untracked)
        guard untrackedPaths.count <= TurnDiffLimits.maxUntrackedFiles else {
            throw TurnDiffError.tooManyUntracked(count: untrackedPaths.count, root: location.root)
        }
        let large = Self.largeFiles(untrackedPaths, in: location.root)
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
        let filters = try await git.filterBlanks(of: location.root)
        try await addAll(
            location.root, objects: objects, index: scratch.path, filters: filters,
            excluding: Array(large.keys))
        // write-tree hashes racily clean entries again, through their filters.
        let output = try await run(
            location.root, ["write-tree"], objects: objects, index: scratch.path,
            filters: filters)
        let tree = String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tree.isEmpty else { throw TurnDiffError.unexpectedOutput(command: "write-tree") }
        return TreeSnapshot(
            location: location, tree: tree, objects: objects, skippedLargeFiles: large)
    }

    /// Regular files only: a symlink is stored as its target path, and a nested repo shows as
    /// a directory.
    private static func largeFiles(_ paths: [String], in root: String) -> [String: FileStamp] {
        var result: [String: FileStamp] = [:]
        for path in paths {
            let full = URL(fileURLWithPath: root).appendingPathComponent(path).path
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: full),
                attributes[.type] as? FileAttributeType == .typeRegular,
                let size = attributes[.size] as? Int,
                size > TurnDiffLimits.maxUntrackedFileBytes
            else { continue }
            result[path] = FileStamp(
                size: size, modified: attributes[.modificationDate] as? Date)
        }
        return result
    }

    /// A nested repo with no commit checked out makes plain `add -A` abort, so errors are
    /// skipped and the exit code 1 they leave is accepted; the rest of the tree is still added.
    /// Excluded paths go through a pathspec file, so their count never hits the argument limit.
    private func addAll(
        _ root: String, objects: TurnObjects, index: String, filters: GitCommand.FilterBlanks,
        excluding excluded: [String]
    ) async throws {
        var arguments = ["-c", "advice.addEmbeddedRepo=false", "add", "-A", "--ignore-errors"]
        let pathspecs = temporaryDirectory
            .appendingPathComponent("shiba-notch-turn-\(UUID().uuidString).pathspec")
        defer { try? FileManager.default.removeItem(at: pathspecs) }
        if !excluded.isEmpty {
            let specs = ["."] + excluded.map { ":(exclude,literal)\($0)" }
            try Data(specs.joined(separator: "\0").utf8).write(to: pathspecs)
            arguments += ["--pathspec-from-file=\(pathspecs.path)", "--pathspec-file-nul"]
        }
        do {
            _ = try await run(root, arguments, objects: objects, index: index, filters: filters)
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == 1 {
            return
        }
    }

    func diff(from base: TreeSnapshot, to head: TreeSnapshot) async throws -> TurnDiff {
        let changes = try await changes(from: base, to: head)
        // A file over the cap on one side only would show as added or deleted.
        let skipped = Set(base.skippedLargeFiles.keys).union(head.skippedLargeFiles.keys)
        let counts = changes.counts.filter { !skipped.contains($0.key) }
        let statuses = changes.statuses.filter { !skipped.contains($0.path) }
        var insertions = 0
        var deletions = 0
        for count in counts.values {
            insertions += count.insertions ?? 0
            deletions += count.deletions ?? 0
        }
        let changedSkipped = skipped.filter {
            base.skippedLargeFiles[$0] != head.skippedLargeFiles[$0]
        }
        let files = statuses.prefix(TurnDiffLimits.maxFiles).map { entry in
            let count = counts[entry.path]
            return TurnFileChange(
                path: entry.path, status: entry.status,
                insertions: count?.insertions ?? nil, deletions: count?.deletions ?? nil)
        }
        return TurnDiff(
            worktreeRoot: base.location.root, baseTree: base.tree, headTree: head.tree,
            objects: base.objects,
            summary: TurnDiffSummary(
                filesChanged: statuses.count, insertions: insertions, deletions: deletions,
                largeFilesSkipped: changedSkipped.count),
            files: Array(files))
    }

    /// Equal trees hold equal files, so a turn that changed nothing starts no git.
    private func changes(
        from base: TreeSnapshot, to head: TreeSnapshot
    ) async throws -> TurnDiffParser.Changes {
        guard base.tree != head.tree else { return TurnDiffParser.Changes() }
        let output = try await run(
            base.location.root,
            ["diff-tree", "--raw", "--numstat"] + Self.diffFlags + [base.tree, head.tree],
            objects: base.objects)
        return TurnDiffParser.changes(output)
    }

    func patch(_ diff: TurnDiff, path: String) async throws -> FilePatch {
        let data = try await run(diff.worktreeRoot, [
            "--literal-pathspecs", "diff-tree", "-p", "--no-textconv",
        ] + Self.diffFlags + [diff.baseTree, diff.headTree, "--", path], objects: diff.objects)
        return TurnDiffParser.patch(data, limit: TurnDiffLimits.maxPatchBytes)
    }

    /// Fixed so a user's git config (external diff, colour, rename detection) cannot change
    /// what is parsed. Gitlinks are left out: `add -A` records every nested repo (another
    /// worktree, a vendored clone) as one, and its commits are not this turn's edits.
    private static let diffFlags = [
        "-r", "-z", "--no-renames", "--no-color", "--no-ext-diff", "--ignore-submodules=all",
    ]

    func locate(_ cwd: String) async throws -> WorktreeLocation? {
        let output: Data
        do {
            output = try await git.run(in: cwd, [
                "rev-parse", "--show-toplevel", "--git-path", "index", "--git-path", "objects",
            ])
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == 128 {
            return nil
        }
        let lines = String(decoding: output, as: UTF8.self)
            .split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count == 3, lines[0].hasPrefix("/") else { return nil }
        // `--git-path` is relative to cwd in the main checkout and absolute in a linked one.
        let base = URL(fileURLWithPath: cwd)
        func absolute(_ path: String) -> String {
            URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL.path
        }
        return WorktreeLocation(
            root: lines[0], index: absolute(lines[1]), objects: absolute(lines[2]))
    }

    /// The object directory and index are swapped through the environment.
    private func run(
        _ root: String, _ arguments: [String], objects: TurnObjects? = nil, index: String? = nil,
        filters: GitCommand.FilterBlanks? = nil
    ) async throws -> Data {
        var environment: [String: String] = [:]
        if let objects {
            environment["GIT_OBJECT_DIRECTORY"] = objects.directory
            environment["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = objects.repository
        }
        if let index { environment["GIT_INDEX_FILE"] = index }
        return try await git.run(
            in: root, ["--no-optional-locks"] + arguments, environment: environment,
            filters: filters)
    }
}

/// Snapshots a session's worktree when a prompt is submitted and diffs it at Stop.
///
/// Keyed by session id, since two sessions can share a cwd. A second prompt before Stop keeps
/// the first snapshot: the diff then covers everything since the last Stop, which is the
/// change nobody has been shown yet. The snapshot also outlives Stop until the next prompt:
/// when a Stop hook blocks, Claude keeps working and stops again, and that later Stop diffs
/// from the same snapshot, so its diff holds every edit of the turn.
public actor TurnDiffTracker {
    private struct PendingTurn {
        let task: Task<Result<TreeSnapshot?, any Error>, Never>
        let objectDirectory: URL
        var hasStopped = false
    }

    private struct Stopping {
        let token: UUID
        let objectDirectory: URL
    }

    private let snapshotter: TreeSnapshotter
    /// One object directory per turn. Its head trees go there too, so it is deleted only once
    /// no pending turn, running Stop or latest diff of the session refers to it.
    private let objectsRoot: URL
    private var pending: [String: PendingTurn] = [:]
    private var latest: [String: TurnDiff] = [:]
    /// The Stop still diffing for each session; SessionEnd clears it so the result is dropped.
    private var stopping: [String: Stopping] = [:]

    public init(
        runner: any CommandRunner = ProcessRunner(timeout: TurnDiffLimits.gitTimeout),
        gitPath: String = "/usr/bin/git",
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        snapshotter = TreeSnapshotter(
            git: GitCommand(runner: runner, gitPath: gitPath),
            temporaryDirectory: temporaryDirectory)
        objectsRoot = temporaryDirectory.appendingPathComponent("shiba-notch-turn-objects")
    }

    /// Deletes what a quit or crash mid-session left over. Only for the copy that owns the hook
    /// socket: a debug run or a test shares the folder with the installed app, whose turns
    /// would lose their objects.
    public nonisolated func removeLeftovers() {
        LeftoverFolder.discard(objectsRoot)
    }

    /// Returns once the snapshot is written. The hook server answers a hook only after its
    /// event handler returns, and Claude Code waits for UserPromptSubmit hooks before the model
    /// starts, so awaiting this keeps the turn's first edit out of the snapshot for as long as
    /// the hook script waits (1 s). A failure is kept and thrown by `stopped`.
    public func promptSubmitted(sessionId: String, cwd: String) async {
        if let running = pending[sessionId] {
            guard running.hasStopped else {
                _ = await running.task.value
                return
            }
            pending[sessionId] = nil
            release(running.objectDirectory, of: sessionId)
        }
        let snapshotter = snapshotter
        let directory = objectsRoot.appendingPathComponent(UUID().uuidString)
        let task = Task<Result<TreeSnapshot?, any Error>, Never> {
            do {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
                let snapshot = try await snapshotter.snapshot(cwd, objectDirectory: directory.path)
                if snapshot == nil { Self.remove(directory) }
                return .success(snapshot)
            } catch {
                Self.remove(directory)
                return .failure(error)
            }
        }
        pending[sessionId] = PendingTurn(task: task, objectDirectory: directory)
        _ = await task.value
    }

    /// The turn's diff, also kept as `latestDiff(for:)`. nil when the prompt had no snapshot:
    /// a non-git cwd, or a Stop without a prompt seen. Throws a git or limit error, which also
    /// clears the previous turn's diff so the card does not show a stale one. Every Stop
    /// before the next prompt diffs from the prompt's snapshot again.
    @discardableResult
    public func stopped(sessionId: String) async throws -> TurnDiff? {
        guard let turn = pending[sessionId] else { return nil }
        pending[sessionId]?.hasStopped = true
        discardLatest(sessionId)
        let token = UUID()
        stopping[sessionId] = Stopping(token: token, objectDirectory: turn.objectDirectory)
        let diff: TurnDiff?
        do {
            diff = try await diffSinceSnapshot(turn)
        } catch {
            finishStop(sessionId, token: token, directory: turn.objectDirectory)
            throw error
        }
        // SessionEnd often lands while git runs, and a later Stop can overtake this one;
        // storing then would outlive the session or replace the newer diff. The diff is still
        // returned for the banner, but its patches go once nothing else holds its objects.
        guard let diff, stopping[sessionId]?.token == token else {
            finishStop(sessionId, token: token, directory: turn.objectDirectory)
            return diff
        }
        stopping[sessionId] = nil
        latest[sessionId] = diff
        return diff
    }

    /// A Stop that stores nothing lets go of its objects: the next prompt may already have
    /// dropped the turn while git ran, and then only this Stop still held them.
    private func finishStop(_ sessionId: String, token: UUID, directory: URL) {
        if stopping[sessionId]?.token == token { stopping[sessionId] = nil }
        release(directory, of: sessionId)
    }

    private func diffSinceSnapshot(_ turn: PendingTurn) async throws -> TurnDiff? {
        guard let base = try await turn.task.value.get(), base.location.exists else { return nil }
        let head: TreeSnapshot
        do {
            head = try await snapshotter.snapshot(
                base.location, objectDirectory: base.objects.directory)
        } catch let error as ProcessRunnerError {
            // A linked worktree keeps its `.git` file when its main checkout goes away.
            guard try await snapshotter.locate(base.location.root) != nil else { return nil }
            throw error
        }
        return try await snapshotter.diff(from: base, to: head)
    }

    public func latestDiff(for sessionId: String) -> TurnDiff? {
        latest[sessionId]
    }

    /// Also call it when a session is dropped for being idle, or its entries stay.
    /// A Stop still running keeps its objects until git is done; it releases them then.
    public func sessionEnded(sessionId: String) {
        let running = stopping.removeValue(forKey: sessionId)?.objectDirectory.path
        var directories: [URL] = []
        if let turn = pending.removeValue(forKey: sessionId) {
            turn.task.cancel()
            directories.append(turn.objectDirectory)
        }
        if let diff = latest.removeValue(forKey: sessionId) {
            directories.append(URL(fileURLWithPath: diff.objects.directory))
        }
        for directory in directories where directory.path != running {
            Self.remove(directory)
        }
    }

    private func discardLatest(_ sessionId: String) {
        guard let diff = latest.removeValue(forKey: sessionId) else { return }
        release(URL(fileURLWithPath: diff.objects.directory), of: sessionId)
    }

    /// Deletes `directory` unless the session's pending turn, running Stop or latest diff
    /// still reads from it.
    private func release(_ directory: URL, of sessionId: String) {
        let path = directory.path
        let inUse = pending[sessionId]?.objectDirectory.path == path
            || stopping[sessionId]?.objectDirectory.path == path
            || latest[sessionId]?.objects.directory == path
        if !inUse { Self.remove(directory) }
    }

    private static func remove(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The unified diff of one file of `diff`, read on demand from the two trees; fails once
    /// the diff is no longer the session's latest, since its objects are deleted then.
    public nonisolated func patch(for path: String, in diff: TurnDiff) async throws -> FilePatch {
        try await snapshotter.patch(diff, path: path)
    }
}
