import Foundation
import Testing
@testable import NotchCore

private let featPath = "/r/app/.claude/worktrees/feat"
private let detachedPath = "/Users/me/.claude/elsewhere/work"

private func makeGit() -> FakeGit {
    FakeGit([
        featPath: .init(branch: "local-name", upstream: "fix/issue-1-remote"),
        detachedPath: .init(branch: nil, orphans: ["abc123 wip"]),
    ])
}

private func scanner(_ git: FakeGit, prs: FakePRs, fs: FakeFileSystem) -> WorktreeScanner {
    WorktreeScanner(
        runner: ScriptedRunner { try git.respond($0) }, fileSystem: fs, prLookup: prs)
}

@Suite struct WorktreeScannerTests {
    @Test func buildsRowsForLinkedWorktreesOnly() async throws {
        let prs = FakePRs(byBranch: ["fix/issue-1-remote": FakePRs.pr(9, .merged)])
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let scan = await scanner(makeGit(), prs: prs, fs: fs).scanRepo(fakeRepo)
        guard case let .scanned(rows) = scan.status else {
            Issue.record("expected rows, got \(scan.status)")
            return
        }
        #expect(rows.map(\.path) == [detachedPath, featPath])
        let feat = try #require(rows.last)
        #expect(feat.pr == .merged(FakePRs.pr(9, .merged)), "looked up by the remote name")
        #expect(feat.unpushed == .count(0))
        #expect(feat.dirtyFiles == 0)
        #expect(feat.lastCommitAt == Date(timeIntervalSince1970: 1_700_000_000))
        let detached = try #require(rows.first)
        #expect(detached.pr == .notApplicable && detached.unpushed == .notApplicable)
    }

    @Test func upstreamStatesAreReported() async throws {
        let git = FakeGit([
            "/w/none": .init(branch: "none"),
            "/w/gone": .init(branch: "gone", upstream: "gone", upstreamGone: true),
        ])
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let scan = await scanner(git, prs: FakePRs(byBranch: [:]), fs: fs).scanRepo(fakeRepo)
        guard case let .scanned(rows) = scan.status else {
            Issue.record("no rows")
            return
        }
        #expect(rows.map(\.unpushed) == [.upstreamGone, .noUpstream])
        #expect(rows.map(\.pr) == [.none, .none])
    }

    @Test func lookupFailureIsUnknownNotNone() async throws {
        let git = FakeGit(["/w/a": .init(branch: "a", upstream: "a")])
        let prs = FakePRs(byBranch: [:], failing: ["a"])
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let scan = await scanner(git, prs: prs, fs: fs).scanRepo(fakeRepo)
        guard case let .scanned(rows) = scan.status else {
            Issue.record("no rows")
            return
        }
        #expect(rows.first?.pr == .unknown("Not looked up: offline"))
    }

    @Test func missingTargetIsReportedNotThrown() async {
        let scan = await scanner(makeGit(), prs: FakePRs(byBranch: [:]), fs: FakeFileSystem())
            .scanRepo(fakeRepo)
        #expect(scan.status == .missing)
    }

    @Test func folderThatIsNotARepoIsReported() async {
        let runner = ScriptedRunner { _ in
            throw ProcessRunnerError.nonZeroExit(
                command: "git", code: 128, stderr: "not a git repository")
        }
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let scan = await WorktreeScanner(runner: runner, fileSystem: fs, prLookup: nil)
            .scanRepo(fakeRepo)
        guard case let .notGitRepo(message) = scan.status else {
            Issue.record("got \(scan.status)")
            return
        }
        #expect(message.contains("not a git repository"))
    }

    @Test func streamsReposThenSizesThenFinishes() async {
        let git = makeGit()
        let runner = ScriptedRunner { args in
            if args.first == "-k" { return "100\t\(args[4])/node_modules\n300\t\(args[4])\n" }
            return try git.respond(args)
        }
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let missing = RepoEntry(name: "gone", cloneURL: "u", path: "/nowhere")
        let scanner = WorktreeScanner(runner: runner, fileSystem: fs, prLookup: nil)
        var updates: [ScanUpdate] = []
        for await update in scanner.scan(repos: [fakeRepo, missing]) { updates.append(update) }
        #expect(updates.count == 5)
        #expect(updates[1] == .repo(RepoScan(repo: missing, status: .missing)))
        #expect(updates.contains(.usage(
            path: featPath, DiskUsage(kilobytes: 300, nodeModulesKilobytes: 100))))
        #expect(updates.last == .finished)
    }

    @Test func cancellingTheScanStopsFurtherCommands() async throws {
        let gate = AsyncStream.makeStream(of: Void.self)
        let runner = SlowRunner(makeGit())
        let fs = FakeFileSystem(existing: [FakeGit.repoPath])
        let scanner = WorktreeScanner(runner: runner, fileSystem: fs, prLookup: nil)
        let consumer = Task {
            for await update in scanner.scan(repos: Array(repeating: fakeRepo, count: 20)) {
                if case .repo = update { gate.continuation.yield() }
            }
        }
        for await _ in gate.stream { break }
        consumer.cancel()
        await consumer.value
        try await Task.sleep(for: .milliseconds(300))
        let settled = runner.inner.callCount
        try await Task.sleep(for: .milliseconds(200))
        #expect(runner.inner.callCount == settled, "no command once the scan is cancelled")
        #expect(settled < 3 * 8, "stopped within a few repos of 20")
    }
}

/// Each call takes 20 ms and gives up when its task is cancelled, like a killed child process.
private final class SlowRunner: CommandRunner {
    let inner: ScriptedRunner

    init(_ git: FakeGit) {
        inner = ScriptedRunner { try git.respond($0) }
    }

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        try await Task.sleep(for: .milliseconds(20))
        return try await inner.run(executable, arguments)
    }
}
