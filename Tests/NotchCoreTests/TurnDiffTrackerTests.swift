import Foundation
import Synchronization
import Testing
@testable import NotchCore

/// Real git against throwaway repos, so the temp-index snapshot is checked against git itself.
@Suite(.serialized) struct TurnDiffTrackerTests {
    private let root: URL
    private let repo: String
    private let runner = ProcessRunner()
    private let tracker: TurnDiffTracker

    init() throws {
        // realpath, not resolvingSymlinksInPath: Foundation maps /private/var back to /var,
        // while git reports the real path.
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("turn-diff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let real = try #require(realpath(temp.path, nil))
        defer { free(real) }
        root = URL(fileURLWithPath: String(cString: real))
        repo = root.appendingPathComponent("repo").path
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        tracker = TurnDiffTracker(temporaryDirectory: root)
    }

    @discardableResult
    private func git(_ args: String..., in dir: String? = nil) async throws -> String {
        let data = try await runner.run("/usr/bin/git", ["-C", dir ?? repo] + args)
        return String(decoding: data, as: UTF8.self)
    }

    private func write(_ name: String, _ text: String, in dir: String? = nil) throws {
        let url = URL(fileURLWithPath: dir ?? repo).appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func initRepo(commit: Bool = true) async throws {
        try await git("init", "-q", "-b", "main")
        try await git("config", "user.email", "t@e.st")
        try await git("config", "user.name", "t")
        try await git("config", "commit.gpgsign", "false")
        guard commit else { return }
        try write("a.txt", "one\ntwo\nthree\n")
        try write("gone.txt", "x\ny\n")
        try write(".gitignore", "build/\n")
        try await git("add", "-A")
        try await git("commit", "-q", "-m", "root")
    }

    private func turn(
        cwd: String? = nil, _ edit: () async throws -> Void
    ) async throws -> TurnDiff? {
        await tracker.promptSubmitted(sessionId: "s", cwd: cwd ?? repo)
        try await edit()
        return try await tracker.stopped(sessionId: "s")
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @Test func cleanTreeGivesAnEmptyDiff() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try #require(try await turn {})
        #expect(diff.summary == TurnDiffSummary(filesChanged: 0, insertions: 0, deletions: 0))
        #expect(diff.files.isEmpty)
        #expect(diff.baseTree == diff.headTree)
        let headTree = try await git("rev-parse", "HEAD^{tree}")
        #expect(diff.baseTree == headTree.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test func stopAsksGitOnlyForWhatThePromptDidNot() async throws {
        defer { cleanUp() }
        try await initRepo()
        let counting = CountingRunner()
        let counted = TurnDiffTracker(runner: counting, temporaryDirectory: root)
        await counted.promptSubmitted(sessionId: "s", cwd: repo)
        counting.commands.withLock { $0 = [] }
        try await counted.stopped(sessionId: "s")
        #expect(counting.commands.withLock { $0 } == ["ls-files", "config", "add", "write-tree"])
        try write("b.txt", "b\n")
        counting.commands.withLock { $0 = [] }
        let diff = try await counted.stopped(sessionId: "s")
        #expect(diff?.files.map(\.path) == ["b.txt"])
        #expect(counting.commands.withLock { $0 }
            == ["ls-files", "config", "add", "write-tree", "diff-tree"])
    }

    @Test func worktreeRemovedMidTurnEndsWithoutADiffOrError() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try await turn { try FileManager.default.removeItem(atPath: repo) }
        #expect(diff == nil)
    }

    @Test func mainCheckoutMovedMidTurnEndsWithoutADiffOrError() async throws {
        defer { cleanUp() }
        try await initRepo()
        let linked = root.appendingPathComponent("linked").path
        try await git("worktree", "add", "-q", "-b", "feat", linked)
        let diff = try await turn(cwd: linked) {
            try FileManager.default.moveItem(atPath: repo, toPath: repo + "-moved")
        }
        #expect(diff == nil)
    }

    @Test func anotherCopyStartingMidTurnKeepsTheSnapshot() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try await turn {
            _ = TurnDiffTracker(temporaryDirectory: root)
            try write("b.txt", "b\n")
        }
        #expect(diff?.files.map(\.path) == ["b.txt"])
    }

    @Test func removeLeftoversDeletesAnEarlierRunsObjects() async throws {
        defer { cleanUp() }
        try await initRepo()
        _ = try await turn { try write("b.txt", "b\n") }
        let objects = root.appendingPathComponent("shiba-notch-turn-objects").path
        TurnDiffTracker(temporaryDirectory: root).removeLeftovers()
        #expect(!FileManager.default.fileExists(atPath: objects))
    }

    @Test func leftoversOfACutShortDeletionGoAndOtherFoldersStay() throws {
        defer { cleanUp() }
        try write("x", "x", in: root.path + "/objects-old-1")
        try write("x", "x", in: root.path + "/objects-old-2")
        try write("x", "x", in: root.path + "/objects")
        LeftoverFolder.deleteAll(in: root, prefix: "objects-old-")
        let left = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(left.sorted() == ["objects", "repo"])
    }

    @Test func modifiedAddedAndDeletedFilesAreCounted() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try #require(try await turn {
            try write("a.txt", "one\nTWO\nthree\nfour\n")
            try write("src/new.swift", "let x = 1\nlet y = 2\n")
            try FileManager.default.removeItem(atPath: repo + "/gone.txt")
            try write("build/out.o", "ignored\n")
        })
        #expect(diff.files == [
            TurnFileChange(path: "a.txt", status: .modified, insertions: 2, deletions: 1),
            TurnFileChange(path: "gone.txt", status: .deleted, insertions: 0, deletions: 2),
            TurnFileChange(path: "src/new.swift", status: .added, insertions: 2, deletions: 0),
        ])
        #expect(diff.summary.label == "3 files +4 \u{2212}3")
        #expect(diff.worktreeRoot == repo)
    }

    @Test func untrackedFileFromBeforeThePromptIsNotPartOfTheTurn() async throws {
        defer { cleanUp() }
        try await initRepo()
        try write("notes.md", "mine\n")
        try write("a.txt", "staged\n")
        try await git("add", "a.txt")
        let diff = try #require(try await turn { try write("b.txt", "turn\n") })
        #expect(diff.files.map(\.path) == ["b.txt"])
    }

    @Test func secondPromptBeforeStopKeepsTheFirstSnapshot() async throws {
        defer { cleanUp() }
        try await initRepo()
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        try write("first.txt", "1\n")
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        try write("second.txt", "2\n")
        let diff = try #require(try await tracker.stopped(sessionId: "s"))
        #expect(diff.files.map(\.path) == ["first.txt", "second.txt"])
    }

    /// A blocking Stop hook sends Claude back to work: the second Stop of the same prompt
    /// diffs from the prompt's snapshot again, and both diffs share one object directory.
    @Test func laterStopOfTheSameTurnCoversEditsAfterTheFirstStop() async throws {
        defer { cleanUp() }
        try await initRepo()
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        try write("b.txt", "before the hook blocked\n")
        let first = try #require(try await tracker.stopped(sessionId: "s"))
        #expect(first.files.map(\.path) == ["b.txt"])
        try write("c.txt", "after the hook blocked\n")
        let second = try #require(try await tracker.stopped(sessionId: "s"))
        #expect(second.files.map(\.path) == ["b.txt", "c.txt"])
        #expect(second.baseTree == first.baseTree)
        #expect(await tracker.latestDiff(for: "s") == second)
        let patch = try await tracker.patch(for: "c.txt", in: second)
        #expect(patch.text.contains("+after the hook blocked"))
        let objects = root.appendingPathComponent("shiba-notch-turn-objects").path
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).count == 1)
        await tracker.sessionEnded(sessionId: "s")
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).isEmpty)
    }

    @Test func promptAfterStopTakesAFreshSnapshot() async throws {
        defer { cleanUp() }
        try await initRepo()
        _ = try await turn { try write("b.txt", "first turn\n") }
        try write("between.txt", "edited by hand between turns\n")
        let diff = try #require(try await turn { try write("d.txt", "second turn\n") })
        #expect(diff.files.map(\.path) == ["d.txt"])
    }

    @Test func nonGitDirectoryRecordsNothing() async throws {
        defer { cleanUp() }
        let diff = try await turn { try write("x.txt", "x\n") }
        #expect(diff == nil)
        #expect(await tracker.latestDiff(for: "s") == nil)
    }

    @Test func stopWithoutAPromptGivesNil() async throws {
        defer { cleanUp() }
        try await initRepo()
        #expect(try await tracker.stopped(sessionId: "s") == nil)
    }

    @Test func subdirectoryCwdDiffsTheWholeWorktree() async throws {
        defer { cleanUp() }
        try await initRepo()
        try write("pkg/keep.txt", "k\n")
        let diff = try #require(try await turn(cwd: repo + "/pkg") { try write("a.txt", "z\n") })
        #expect(diff.files.map(\.path) == ["a.txt"])
        #expect(diff.worktreeRoot == repo)
    }

    @Test func unbornBranchSnapshotsToo() async throws {
        defer { cleanUp() }
        try await initRepo(commit: false)
        let diff = try #require(try await turn { try write("first.txt", "a\nb\n") })
        #expect(diff.files == [
            TurnFileChange(path: "first.txt", status: .added, insertions: 2, deletions: 0),
        ])
    }

    @Test func linkedWorktreeUsesItsOwnIndex() async throws {
        defer { cleanUp() }
        try await initRepo()
        let linked = root.appendingPathComponent("wt").path
        try await git("worktree", "add", "-q", "-b", "feat", linked)
        let diff = try #require(try await turn(cwd: linked) {
            try write("l.txt", "l\n", in: linked)
        })
        #expect(diff.files.map(\.path) == ["l.txt"])
        #expect(diff.worktreeRoot == linked)
    }

    @Test func binaryFileHasNoLineCounts() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try #require(try await turn {
            try Data([0, 1, 2, 0, 255]).write(to: URL(fileURLWithPath: repo + "/img.bin"))
        })
        let file = try #require(diff.files.first)
        #expect(file.isBinary)
        #expect(file.status == .added)
        #expect(diff.summary.insertions == 0)
    }

    @Test func patchIsReadOnDemandFromTheTwoTrees() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try #require(try await turn { try write("a.txt", "one\nTWO\nthree\n") })
        try write("a.txt", "changed again after Stop\n")
        let patch = try await tracker.patch(for: "a.txt", in: diff)
        #expect(!patch.isTruncated)
        #expect(patch.text.contains("-two\n+TWO\n"))
        #expect(!patch.text.contains("after Stop"))
    }

    @Test func tooManyUntrackedFilesSkipsTheSnapshot() async throws {
        defer { cleanUp() }
        try await initRepo()
        let dir = repo + "/node_modules"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for index in 0...TurnDiffLimits.maxUntrackedFiles {
            FileManager.default.createFile(atPath: "\(dir)/\(index)", contents: nil)
        }
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        let expected = TurnDiffError.tooManyUntracked(
            count: TurnDiffLimits.maxUntrackedFiles + 1, root: repo)
        await #expect(throws: expected) { try await tracker.stopped(sessionId: "s") }
    }

    /// Sparse, so the size is real but nothing is written.
    private func writeLarge(_ name: String) throws {
        let path = repo + "/" + name
        FileManager.default.createFile(atPath: path, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(TurnDiffLimits.maxUntrackedFileBytes + 1))
    }

    /// The glob characters check the exclude is literal: as a glob, `big[1]*.bin` would also
    /// drop `big1x.bin`.
    @Test func largeUntrackedFileIsSkippedAndCounted() async throws {
        defer { cleanUp() }
        try await initRepo()
        let diff = try #require(try await turn {
            try writeLarge("big[1]*.bin")
            try write("big1x.bin", "small\n")
        })
        #expect(diff.files.map(\.path) == ["big1x.bin"])
        #expect(diff.summary.filesChanged == 1)
        #expect(diff.summary.largeFilesSkipped == 1)
        #expect(diff.summary.skippedLabel == "1 large file skipped")
    }

    @Test func unchangedLargeFileFromBeforeThePromptIsNotCounted() async throws {
        defer { cleanUp() }
        try await initRepo()
        try writeLarge("dump.sql")
        let diff = try #require(try await turn { try write("a.txt", "changed\n") })
        #expect(diff.files.map(\.path) == ["a.txt"])
        #expect(diff.summary.largeFilesSkipped == 0)
        #expect(diff.summary.skippedLabel == nil)
    }

    /// In the base tree but over the cap at Stop: without the skip on both sides it would
    /// read as deleted.
    @Test func fileGrowingPastTheCapIsCountedNotDeleted() async throws {
        defer { cleanUp() }
        try await initRepo()
        try write("app.log", "start\n")
        let diff = try #require(try await turn { try writeLarge("app.log") })
        #expect(diff.files.isEmpty)
        #expect(diff.summary.largeFilesSkipped == 1)
    }

    /// A nested repo with no commit makes plain `add -A` fail; one with commits becomes a
    /// gitlink that changes whenever something commits there. Neither is the turn's edit.
    @Test func nestedReposNeitherFailNorShowUp() async throws {
        defer { cleanUp() }
        try await initRepo()
        let nested = repo + "/vendor/lib"
        try await git("init", "-q", nested, in: repo)
        try await git("-c", "user.email=t@e.st", "-c", "user.name=t", "-c", "commit.gpgsign=false",
                      "commit", "-q", "--allow-empty", "-m", "one", in: nested)
        try await git("init", "-q", repo + "/empty", in: repo)
        try write("empty/z.txt", "z\n")
        let diff = try #require(try await turn {
            try await git("-c", "user.email=t@e.st", "-c", "user.name=t",
                          "-c", "commit.gpgsign=false", "commit", "-q", "--allow-empty",
                          "-m", "two", in: nested)
            try write("a.txt", "changed\n")
        })
        #expect(diff.files.map(\.path) == ["a.txt"])
    }

    /// The next prompt drops the stopped turn while its Stop still runs; when that Stop then
    /// yields nothing, it must delete the objects itself, since nothing else holds them.
    @Test func failedStopOvertakenByThePromptLeavesNoObjects() async throws {
        defer { cleanUp() }
        try await initRepo()
        let gate = Gate()
        let gated = TurnDiffTracker(
            runner: GatedRunner(inner: runner, gate: gate), temporaryDirectory: root)
        await gated.promptSubmitted(sessionId: "s", cwd: repo)
        await gate.arm()
        let stop = Task { try await gated.stopped(sessionId: "s") }
        await gate.waitUntilBlocked()
        try FileManager.default.moveItem(atPath: repo, toPath: repo + "-moved")
        await gated.promptSubmitted(sessionId: "s", cwd: repo)
        await gate.release()
        _ = try? await stop.value
        let objects = root.appendingPathComponent("shiba-notch-turn-objects").path
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).isEmpty)
    }

    @Test func sessionEndDuringStopDropsTheDiff() async throws {
        defer { cleanUp() }
        try await initRepo()
        let gate = Gate()
        let gated = TurnDiffTracker(
            runner: GatedRunner(inner: runner, gate: gate), temporaryDirectory: root)
        await gated.promptSubmitted(sessionId: "s", cwd: repo)
        try write("b.txt", "b\n")
        await gate.arm()
        let stop = Task { try await gated.stopped(sessionId: "s") }
        await gate.waitUntilBlocked()
        await gated.sessionEnded(sessionId: "s")
        await gate.release()
        #expect(try await stop.value?.files.map(\.path) == ["b.txt"])
        #expect(await gated.latestDiff(for: "s") == nil)
        let objects = root.appendingPathComponent("shiba-notch-turn-objects").path
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).isEmpty)
    }

    @Test func sessionEndForgetsTheDiff() async throws {
        defer { cleanUp() }
        try await initRepo()
        _ = try await turn { try write("b.txt", "b\n") }
        #expect(await tracker.latestDiff(for: "s") != nil)
        await tracker.sessionEnded(sessionId: "s")
        #expect(await tracker.latestDiff(for: "s") == nil)
    }

    /// The point of the temp index: a full prompt-to-Stop cycle leaves the real index bytes,
    /// the stash list, HEAD, the working tree and the status exactly as they were.
    @Test func snapshotNeverTouchesIndexStashObjectsOrWorkingTree() async throws {
        defer { cleanUp() }
        try await initRepo()
        try write("a.txt", "staged\n")
        try await git("add", "a.txt")
        try write("a.txt", "staged then edited\n")
        try write("untracked.txt", "u\n")
        let index = URL(fileURLWithPath: repo + "/.git/index")
        // Read before any status, which may rewrite the index's stat cache.
        let indexBefore = try Data(contentsOf: index)
        let headBefore = try await git("rev-parse", "HEAD")
        let stashBefore = try await git("stash", "list")
        let fileBefore = try Data(contentsOf: URL(fileURLWithPath: repo + "/a.txt"))
        let objectsBefore = try await git("count-objects", "-v")

        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        let diff = try #require(try await tracker.stopped(sessionId: "s"))
        #expect(diff.files.map(\.path) == [])

        #expect(try Data(contentsOf: index) == indexBefore)
        #expect(try await git("rev-parse", "HEAD") == headBefore)
        #expect(try await git("stash", "list") == stashBefore)
        #expect(stashBefore.isEmpty)
        #expect(try Data(contentsOf: URL(fileURLWithPath: repo + "/a.txt")) == fileBefore)
        let status = try await git("status", "--porcelain=v2", "--untracked-files=all")
        #expect(status.split(whereSeparator: \.isNewline).map { String($0.prefix(4)) }
            == ["1 MM", "? un"])
        #expect(try await git("count-objects", "-v") == objectsBefore)
        let objects = root.appendingPathComponent("shiba-notch-turn-objects").path
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).count == 1)
        await tracker.sessionEnded(sessionId: "s")
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects).isEmpty)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(leftovers.sorted() == ["repo", "shiba-notch-turn-objects"])
    }

    @Test func patchFailsOnceANewerTurnReplacesTheDiff() async throws {
        defer { cleanUp() }
        try await initRepo()
        let first = try #require(try await turn { try write("a.txt", "first\n") })
        _ = try await turn { try write("b.txt", "second\n") }
        await #expect(throws: (any Error).self) {
            try await tracker.patch(for: "a.txt", in: first)
        }
    }
}

@Suite struct TurnDiffParserTests {
    private func nul(_ fields: [String]) -> Data {
        Data(fields.joined(separator: "\0").utf8 + [0])
    }

    private let header = ":100644 100644 ed09eb4 cf97317 "

    @Test func changesPairStatusesAndCounts() {
        let changes = TurnDiffParser.changes(nul([
            header + "M", "a.txt", header + "A", "dir/b c.txt", header + "D", "gone",
            header + "T", "link", header + "M", "img.png", header + "M", ":odd\tname",
            "3\t1\ta.txt", "2\t0\tdir/b c.txt", "0\t9\tgone", "1\t1\tlink", "-\t-\timg.png",
            "0\t4\t:odd\tname",
        ]))
        #expect(changes.statuses.map { "\($0.status) \($0.path)" } == [
            "modified a.txt", "added dir/b c.txt", "deleted gone", "typeChanged link",
            "modified img.png", "modified :odd\tname",
        ])
        #expect(changes.counts["a.txt"]?.insertions == 3)
        #expect(changes.counts["a.txt"]?.deletions == 1)
        #expect(changes.counts["img.png"]?.insertions == nil)
        #expect(changes.counts[":odd\tname"]?.deletions == 4)
    }

    @Test func noOutputMeansNoChanges() {
        let changes = TurnDiffParser.changes(Data())
        #expect(changes.statuses.isEmpty && changes.counts.isEmpty)
    }

    @Test func patchIsCutAtALineBreak() {
        let patch = TurnDiffParser.patch(Data("abc\ndef\nghi".utf8), limit: 9)
        #expect(patch == FilePatch(text: "abc\ndef\n", isTruncated: true))
        let whole = TurnDiffParser.patch(Data("abc\n".utf8), limit: 9)
        #expect(whole == FilePatch(text: "abc\n", isTruncated: false))
    }

    @Test(arguments: [
        (0, "0"), (9999, "9999"), (10_000, "10k"), (12_499, "12.5k"), (99_960, "100k"),
        (999_949, "999.9k"), (999_950, "1M"), (1_250_000, "1.3M"),
    ])
    func compactCount(count: Int, expected: String) {
        #expect(TurnDiffSummary.compactCount(count) == expected)
    }

    @Test func summaryLabel() {
        #expect(TurnDiffSummary(filesChanged: 4, insertions: 38, deletions: 12).label
            == "4 files +38 \u{2212}12")
        #expect(TurnDiffSummary(filesChanged: 1, insertions: 0, deletions: 2).label
            == "1 file +0 \u{2212}2")
        let skipped = TurnDiffSummary(
            filesChanged: 1, insertions: 0, deletions: 2, largeFilesSkipped: 3)
        #expect(skipped.label == "1 file +0 \u{2212}2")
        #expect(skipped.skippedLabel == "3 large files skipped")
        #expect(skipped.hasChanges)
        #expect(TurnDiffSummary(filesChanged: 0, insertions: 0, deletions: 0, largeFilesSkipped: 1)
            .hasChanges)
        #expect(!TurnDiffSummary(filesChanged: 0, insertions: 0, deletions: 0).hasChanges)
    }
}

@Suite struct TurnDiffCompletionTests {
    private let now = Date(timeIntervalSince1970: 0)
    private let summary = TurnDiffSummary(filesChanged: 2, insertions: 5, deletions: 1)

    private func completion(_ id: String, turn: Int = 1) -> Completion {
        Completion(
            sessionId: id, turn: turn, project: "p", summary: nil, duration: 30,
            finishedAt: now, focus: FocusTarget())
    }

    private func add(_ completion: Completion, to queue: inout CompletionQueue) {
        queue.add(completion, now: now, approvalPending: false, panelExpanded: false)
    }

    @Test func attachFillsTheQueuedCompletion() {
        var queue = CompletionQueue()
        add(completion("a"), to: &queue)
        add(completion("b"), to: &queue)
        let attached = queue.attach(summary, sessionId: "a", turn: 1)
        #expect(attached)
        #expect(queue.entries.first?.turnDiff == summary)
        #expect(queue.latest?.turnDiff == nil)
        let attachedToGone = queue.attach(summary, sessionId: "gone", turn: 1)
        #expect(!attachedToGone)
    }

    /// Turn 1's diff is still running when the next prompt clears its banner and turn 2's
    /// Stop queues a new one: the late diff must not label turn 2's banner.
    @Test func lateDiffOfAnEarlierTurnDoesNotAttachToTheNextTurn() {
        var queue = CompletionQueue()
        add(completion("a", turn: 1), to: &queue)
        queue.remove(sessionId: "a")
        add(completion("a", turn: 2), to: &queue)
        let attached = queue.attach(summary, sessionId: "a", turn: 1)
        #expect(!attached)
        #expect(queue.latest?.turnDiff == nil)
        let ownDiff = TurnDiffSummary(filesChanged: 1, insertions: 1, deletions: 0)
        let attachedOwn = queue.attach(ownDiff, sessionId: "a", turn: 2)
        #expect(attachedOwn)
        #expect(queue.latest?.turnDiff == ownDiff)
    }

    /// A blocking Stop hook makes a second Stop for the same prompt; its fuller diff replaces
    /// the first one on the banner.
    @Test func laterStopOfTheSameTurnReplacesTheDiff() {
        var queue = CompletionQueue()
        add(completion("a", turn: 3), to: &queue)
        queue.attach(summary, sessionId: "a", turn: 3)
        let fuller = TurnDiffSummary(filesChanged: 3, insertions: 9, deletions: 1)
        let replaced = queue.attach(fuller, sessionId: "a", turn: 3)
        #expect(replaced)
        #expect(queue.latest?.turnDiff == fuller)
    }

    @Test func overtakenStopOnlyFillsAnEmptyBanner() {
        var queue = CompletionQueue()
        add(completion("a", turn: 3), to: &queue)
        let filled = queue.attach(summary, sessionId: "a", turn: 3, replacing: false)
        #expect(filled)
        let stale = TurnDiffSummary(filesChanged: 1, insertions: 1, deletions: 0)
        let replaced = queue.attach(stale, sessionId: "a", turn: 3, replacing: false)
        #expect(!replaced)
        #expect(queue.latest?.turnDiff == summary)
    }
}

@Suite struct CleanWorktreeTests {
    private let merged = PRLinkState.linked(FakePRs.pr(1, .merged))

    @Test func endedMergedCleanWorktreeIsEligible() {
        #expect(CleanWorktree.isEligible(
            sessionEnded: true, pr: merged, row: safeRow(), inUse: false))
    }

    @Test(arguments: [
        PRLinkState.linked(FakePRs.pr(1, .closed)), .linked(FakePRs.pr(1, .open)), .none,
        .pending, .failed("offline"),
    ])
    func onlyAMergedPRCounts(_ pr: PRLinkState) {
        #expect(!CleanWorktree.isEligible(
            sessionEnded: true, pr: pr, row: safeRow(), inUse: false))
    }

    @Test func liveDirtyOrMainCheckoutIsNotEligible() {
        #expect(!CleanWorktree.isEligible(
            sessionEnded: false, pr: merged, row: safeRow(), inUse: false))
        #expect(!CleanWorktree.isEligible(
            sessionEnded: true, pr: merged, row: safeRow(dirty: 2), inUse: false))
        #expect(!CleanWorktree.isEligible(
            sessionEnded: true, pr: merged, row: safeRow(), inUse: true))
        #expect(!CleanWorktree.isEligible(sessionEnded: true, pr: merged, row: nil, inUse: false))
        #expect(!CleanWorktree.isEligible(
            sessionEnded: true, pr: nil, row: safeRow(), inUse: false))
    }
}

/// Runs git and notes its subcommands.
private final class CountingRunner: CommandRunner {
    let commands = Mutex<[String]>([])
    private static let known = [
        "rev-parse", "ls-files", "config", "add", "write-tree", "diff-tree",
    ]

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        if let command = arguments.first(where: Self.known.contains) {
            commands.withLock { $0.append(command) }
        }
        return try await ProcessRunner().run(executable, arguments)
    }
}

/// Holds the next command once armed, so a test can act while git is mid-run.
private actor Gate {
    private var armed = false
    private var held: CheckedContinuation<Void, Never>?
    private var watcher: CheckedContinuation<Void, Never>?

    func arm() { armed = true }

    func pass() async {
        guard armed else { return }
        armed = false
        await withCheckedContinuation { continuation in
            held = continuation
            watcher?.resume()
            watcher = nil
        }
    }

    func waitUntilBlocked() async {
        guard held == nil else { return }
        await withCheckedContinuation { watcher = $0 }
    }

    func release() {
        held?.resume()
        held = nil
    }
}

private struct GatedRunner: CommandRunner {
    let inner: any CommandRunner
    let gate: Gate

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        await gate.pass()
        return try await inner.run(executable, arguments)
    }
}
