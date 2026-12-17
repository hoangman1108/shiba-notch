import Foundation
import Testing

@testable import NotchCore

@Suite struct ChatProjectsTests {
    /// Resolved, so `/var` and `/private/var` compare equal.
    private let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("projects-\(UUID().uuidString)", isDirectory: true)
        .resolvingSymlinksInPath()

    private func makeFolder(_ relative: String) throws -> String {
        let url = base.appendingPathComponent(relative, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func write(_ text: String, to relative: String) throws {
        try text.write(
            to: base.appendingPathComponent(relative), atomically: true, encoding: .utf8)
    }

    /// `app` is a repository with a linked worktree in `trees/app-fix`.
    private func makeRepository() throws -> (main: String, worktree: String) {
        let main = try makeFolder("app")
        _ = try makeFolder("app/.git/worktrees/app-fix")
        let worktree = try makeFolder("trees/app-fix")
        try write("gitdir: \(main)/.git/worktrees/app-fix\n", to: "trees/app-fix/.git")
        try write("\(worktree)/.git\n", to: "app/.git/worktrees/app-fix/gitdir")
        return (main, worktree)
    }

    @Test func aGitFileGitDoesNotLinkBackIsItsOwnProject() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let wide = try makeFolder("wide")
        _ = try makeFolder("wide/.git/worktrees/x")
        let planted = try makeFolder("wide/inner/repo")
        try write("gitdir: \(wide)/.git/worktrees/x\n", to: "wide/inner/repo/.git")
        #expect(ChatProjects.repositoryRoot(of: planted) == planted)
    }

    @Test func aWorktreeAndASubfolderCountAsTheirMainCheckout() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let repo = try makeRepository()
        let sub = try makeFolder("app/Sources/Core")
        #expect(ChatProjects.repositoryRoot(of: repo.worktree) == repo.main)
        #expect(ChatProjects.repositoryRoot(of: sub) == repo.main)

        let old = Date(timeIntervalSince1970: 100)
        let new = Date(timeIntervalSince1970: 200)
        let list = ChatProjects.list(
            candidates: [(sub, old), (repo.worktree, new)], excluding: [])
        #expect(list == [ChatProject(path: repo.main, lastUsed: new)])
    }

    @Test func aFolderOutsideARepositoryIsItsOwnProject() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let notes = try makeFolder("notes")
        #expect(ChatProjects.repositoryRoot(of: notes) == notes)
    }

    @Test func newestFirstWithoutMissingOrExcludedFolders() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let a = try makeFolder("a")
        let b = try makeFolder("b")
        let scratch = try makeFolder("scratch/s1")
        let list = ChatProjects.list(
            candidates: [
                (a, Date(timeIntervalSince1970: 1)), (b, Date(timeIntervalSince1970: 2)),
                (base.appendingPathComponent("gone").path, Date(timeIntervalSince1970: 3)),
                (scratch, Date(timeIntervalSince1970: 4)),
            ],
            excluding: [base.appendingPathComponent("scratch").path])
        #expect(list.map(\.path) == [b, a])
    }

    @Test func temporaryFoldersTheHomeFolderAndRootAreNeverListed() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let excluded = ChatProjects.temporaryFolders
        for path in ["/tmp/x", "/private/tmp", "/private/var/folders/q/T/x", "/", home,
            home + "/Library/Application Support/ShibaNotch/chat-workspace", "relative/path"]
        {
            #expect(!ChatProjects.isWorthListing(path, excluding: excluded), "\(path)")
        }
        #expect(ChatProjects.isWorthListing(home + "/code/app", excluding: excluded))
        let drive = home + "/Library/CloudStorage/Dropbox/code/app"
        #expect(ChatProjects.isWorthListing(drive, excluding: excluded))
        #expect(ChatProjects.isWorthListing("/tmpfiles/app", excluding: excluded))
    }

    @Test func theListStopsAtTheMenuLimit() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let candidates = try (0..<20).map { index in
            (try makeFolder("p\(index)"), Date(timeIntervalSince1970: Double(index)))
        }
        let list = ChatProjects.list(candidates: candidates, excluding: [])
        #expect(list.count == ChatProjects.menuLimit)
        #expect(list.first?.path == candidates.last?.0)
    }

    @Test func eachTranscriptFolderGivesTheCwdOfItsNewestTranscript() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let folder = try makeFolder("claude-projects/-code-app")
        _ = try makeFolder("claude-projects/-empty")
        let older = #"{"type":"user","cwd":"/code/old"}"#
        let newer = #"{"type":"queue-operation"}"# + "\n" + #"{"type":"user","cwd":"/code/app"}"#
        try write(older, to: "claude-projects/-code-app/a.jsonl")
        try write(newer, to: "claude-projects/-code-app/b.jsonl")
        let past = Date(timeIntervalSince1970: 1000)
        try FileManager.default.setAttributes(
            [.modificationDate: past], ofItemAtPath: folder + "/a.jsonl")

        let found = ChatProjects.transcriptFolders(
            in: base.appendingPathComponent("claude-projects"))
        #expect(found.map(\.path) == ["/code/app"])
    }
}

@Suite struct ClaudeTrustTests {
    private func file(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("trust-\(UUID().uuidString).json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func aTrustedFolderCoversTheFoldersInsideIt() throws {
        let url = try file(
            #"{"projects":{"/Users/me":{"hasTrustDialogAccepted":false},"#
                + #""/Users/me/code":{"hasTrustDialogAccepted":true}}}"#)
        defer { try? FileManager.default.removeItem(at: url) }
        let trusted = URL(fileURLWithPath: "/Users/me/code/app/Sources")
        #expect(ClaudeTrust.isTrusted(trusted, file: url))
        #expect(!ClaudeTrust.isTrusted(URL(fileURLWithPath: "/Users/me/downloads/x"), file: url))
        #expect(!ClaudeTrust.isTrusted(URL(fileURLWithPath: "/Users/me"), file: url))
    }

    @Test func noRecordMeansNotTrusted() throws {
        let missing = URL(fileURLWithPath: "/nonexistent/claude.json")
        #expect(!ClaudeTrust.isTrusted(URL(fileURLWithPath: "/Users/me/code"), file: missing))
        let url = try file("not json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(!ClaudeTrust.isTrusted(URL(fileURLWithPath: "/Users/me/code"), file: url))
    }
}
