import Foundation
import Testing
@testable import NotchCore

/// Real git against throwaway repos in the temp folder, so the porcelain, for-each-ref and
/// removal commands are checked against git itself rather than a script of it.
@Suite(.serialized) struct CleanerGitIntegrationTests {
    private let root: URL
    private let runner = ProcessRunner()

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleaner-it-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func git(_ args: String...) async throws {
        _ = try await runner.run("/usr/bin/git", Array(args))
    }

    /// A clone of a bare "remote" with three worktrees: `merged` (pushed, upstream set),
    /// `dirty` (pushed, then an uncommitted file) and a detached one with a local commit.
    private func makeRepo() async throws -> RepoEntry {
        let remote = root.appendingPathComponent("remote.git").path
        let main = root.appendingPathComponent("main").path
        try await git("init", "-q", "--bare", "-b", "master", remote)
        try await git("clone", "-q", remote, main)
        for (key, value) in [("user.email", "t@e.st"), ("user.name", "t")] {
            try await git("-C", main, "config", key, value)
        }
        try await git("-C", main, "commit", "-q", "--allow-empty", "-m", "root")
        try await git("-C", main, "push", "-q", "origin", "master")
        for name in ["merged", "dirty", "squashed"] {
            let path = root.appendingPathComponent("wt/\(name)").path
            try await git("-C", main, "worktree", "add", "-q", "-b", name, path)
            try await git("-C", path, "commit", "-q", "--allow-empty", "-m", name)
            try await git("-C", path, "push", "-q", "-u", "origin", name)
        }
        // What GitHub does after a squash merge: the PR branch is deleted on the remote.
        try await git("-C", main, "push", "-q", "origin", "--delete", "squashed")
        try await git("-C", main, "fetch", "-q", "--prune")
        try Data("x".utf8).write(to: root.appendingPathComponent("wt/dirty/new.txt"))
        let detached = root.appendingPathComponent("wt/loose").path
        try await git("-C", main, "worktree", "add", "-q", "--detach", detached)
        try await git("-C", detached, "commit", "-q", "--allow-empty", "-m", "only here")
        return RepoEntry(name: "it", cloneURL: "https://github.com/o/r.git", path: main)
    }

    private func headOf(_ name: String) async throws -> String {
        let data = try await runner.run("/usr/bin/git", ["-C", path(name), "rev-parse", "HEAD"])
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func path(_ name: String) -> String { root.appendingPathComponent("wt/\(name)").path }

    @Test func scanAndRemoveAgainstRealGit() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try await makeRepo()
        let prs = FakePRs(byBranch: [
            "merged": FakePRs.pr(1, .merged), "dirty": FakePRs.pr(2, .merged),
            "squashed": FakePRs.pr(3, .merged, head: try await headOf("squashed")),
        ])
        let fs = LocalFileSystem()
        let scanner = WorktreeScanner(runner: runner, fileSystem: fs, prLookup: prs)
        let scan = await scanner.scanRepo(repo)
        guard case let .scanned(rows) = scan.status else {
            Issue.record("scan failed: \(scan.status)")
            return
        }
        let byName = Dictionary(uniqueKeysWithValues: rows.map { ($0.name, $0) })
        #expect(Set(byName.keys) == ["merged", "dirty", "squashed", "loose"])
        let squashed = try #require(byName["squashed"])
        #expect(squashed.unpushed == .upstreamGone)
        #expect(WorktreeSafety.verdict(for: squashed, inUse: false) == .safe)
        let merged = try #require(byName["merged"])
        let dirty = try #require(byName["dirty"])
        let loose = try #require(byName["loose"])
        #expect(merged.unpushed == .count(0))
        #expect(WorktreeSafety.verdict(for: merged, inUse: false) == .safe)
        #expect(WorktreeSafety.verdict(for: dirty, inUse: false) == .kept([.dirty(1)]))
        #expect(WorktreeSafety.verdict(for: loose, inUse: false) == .kept([.detached]))

        let cleaner = Cleaner(runner: runner, fileSystem: fs, scanner: scanner, home: "/nohome")
        try Data(".env\n".utf8).write(
            to: URL(fileURLWithPath: repo.path).appendingPathComponent(".git/info/exclude"))
        try Data("KEY=1".utf8).write(to: URL(fileURLWithPath: path("merged/.env")))
        let shown = try await cleaner.ignoredFiles(path("merged"))
        #expect(shown == [".env"])
        await #expect {
            try await cleaner.removeWorktree(merged, sessionPaths: [])
        } throws: { error in
            if case .ignoredFilesChanged = error as? CleanerError { true } else { false }
        }
        #expect(fs.exists(path("merged/.env")))
        try await cleaner.removeWorktree(merged, sessionPaths: [], shownIgnored: shown)
        #expect(!fs.exists(path("merged")))
        await #expect(throws: CleanerError.self) {
            try await cleaner.removeWorktree(dirty, sessionPaths: [])
        }
        #expect(fs.exists(path("dirty/new.txt")))

        let review = try await cleaner.reviewDetached(loose)
        #expect(review.orphanCommits.count == 1)
        #expect(review.orphanCommits.first?.hasSuffix("only here") == true)
        await #expect(throws: CleanerError.nameMismatch(expected: "loose")) {
            try await cleaner.removeDetached(review, typedName: nil, sessionPaths: [])
        }
        #expect(fs.exists(path("loose")))
        try await cleaner.removeDetached(review, typedName: "loose", sessionPaths: [])
        #expect(!fs.exists(path("loose")))
    }

    @Test func gitItselfRefusesADirtyWorktreeWithoutForce() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try await makeRepo()
        await #expect {
            try await git("-C", repo.path, "worktree", "remove", path("dirty"))
        } throws: { error in
            "\(error.localizedDescription)".contains("modified or untracked files")
        }
        #expect(FileManager.default.fileExists(atPath: path("dirty/new.txt")))
    }
}
