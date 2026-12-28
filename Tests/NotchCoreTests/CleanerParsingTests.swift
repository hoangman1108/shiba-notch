import Foundation
import Testing
@testable import NotchCore

@Suite struct ReposConfTests {
    @Test func missingFileMeansNoRepos() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("repos.conf")
        #expect(try ReposConf.load(from: url, home: "/h") == nil)
    }

    @Test func unreadableFileStillThrows() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: (any Error).self) { try ReposConf.load(from: folder, home: "/h") }
    }

    @Test func loadsEntriesFromAFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "-repos.conf")
        try "app|https://example.com/app.git|~/app"
            .write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try ReposConf.load(from: url, home: "/h")?.map(\.path) == ["/h/app"])
    }

    @Test func parsesEntriesAndExpandsHome() {
        let text = """
            # Repos bootstrap.sh clones
            # Format: name|clone_url|target_path

            qmux|https://github.com/llkhacquan/qmux.git|$HOME/qmux
              webapp | https://github.com/acme/webapp.git | $HOME/acme/webapp
            braced|https://github.com/o/b.git|${HOME}/b
            tilde|https://github.com/o/t.git|~/t
            abs|https://github.com/o/a.git|/opt/a
            """
        let entries = ReposConf.parse(text, home: "/Users/me")
        #expect(entries == [
            RepoEntry(name: "qmux", cloneURL: "https://github.com/llkhacquan/qmux.git",
                      path: "/Users/me/qmux"),
            RepoEntry(name: "webapp", cloneURL: "https://github.com/acme/webapp.git",
                      path: "/Users/me/acme/webapp"),
            RepoEntry(name: "braced", cloneURL: "https://github.com/o/b.git", path: "/Users/me/b"),
            RepoEntry(name: "tilde", cloneURL: "https://github.com/o/t.git", path: "/Users/me/t"),
            RepoEntry(name: "abs", cloneURL: "https://github.com/o/a.git", path: "/opt/a"),
        ])
    }

    @Test(arguments: [
        "only|two",
        "four|a|b|c",
        "name||/path",
        "|url|/path",
        "   ",
        "#commented|url|/p",
    ])
    func skipsMalformedLines(_ line: String) {
        #expect(ReposConf.parse(line + "\nok|u|/p", home: "/h").map(\.name) == ["ok"])
    }

    @Test func doesNotExpandHomeInsideAWord() {
        #expect(ReposConf.expandHome("$HOMEBREW/x", home: "/h") == "$HOMEBREW/x")
        #expect(ReposConf.expandHome("$HOME", home: "/h") == "/h")
    }
}

@Suite struct WorktreePorcelainTests {
    @Test func parsesBranchDetachedLockedPrunableAndBare() {
        let text = """
            worktree /r/main
            HEAD 1111
            branch refs/heads/master

            worktree /r/.claude/worktrees/feat
            HEAD 2222
            branch refs/heads/thuhoangle/feat-x

            worktree /Users/me/.claude/other/work
            HEAD 3333
            detached

            worktree /r/locked
            HEAD 4444
            branch refs/heads/l
            locked reason with spaces

            worktree /r/locked-bare-keyword
            HEAD 5555
            detached
            locked

            worktree /r/gone
            HEAD 6666
            branch refs/heads/g
            prunable gitdir file points to non-existent location

            worktree /r/bare.git
            bare
            """
        let entries = WorktreePorcelain.parse(text)
        #expect(entries.map(\.path) == [
            "/r/main", "/r/.claude/worktrees/feat", "/Users/me/.claude/other/work", "/r/locked",
            "/r/locked-bare-keyword", "/r/gone", "/r/bare.git",
        ])
        #expect(entries[1].branch == "thuhoangle/feat-x")
        #expect(entries[1].name == "feat")
        #expect(entries[2].isDetached && entries[2].branch == nil && entries[2].head == "3333")
        #expect(entries[3].lockedReason == "reason with spaces")
        #expect(entries[4].isLocked && entries[4].lockedReason == "")
        #expect(entries[5].isPrunable && !entries[5].isLocked)
        #expect(entries[6].isBare)
    }

    @Test func emptyOutputHasNoEntries() {
        #expect(WorktreePorcelain.parse("").isEmpty)
    }
}

@Suite struct UpstreamInfoTests {
    @Test func readsRemoteNameAndGoneState() {
        let text = [
            "same\0refs/heads/same\0",
            "local-name\0refs/heads/fix/issue-1-remote-name\0[ahead 2, behind 51]",
            "gone\0refs/heads/chore/x\0[gone]",
            "never-pushed\0\0",
        ].joined(separator: "\n")
        let info = UpstreamInfo.parse(text)
        #expect(info["same"] == UpstreamInfo(remoteBranch: "same", isGone: false))
        #expect(info["local-name"]?.remoteBranch == "fix/issue-1-remote-name")
        #expect(info["gone"] == UpstreamInfo(remoteBranch: "chore/x", isGone: true))
        #expect(info["never-pushed"] == nil)
    }
}

@Suite struct DiskUsageTests {
    @Test func readsTotalAndNodeModules() {
        let output = "12\t/w/x/.git\n6000000\t/w/x/node_modules\n40\t/w/x/src\n6500000\t/w/x\n"
        #expect(DiskUsageProbe.parse(output, path: "/w/x")
            == DiskUsage(kilobytes: 6_500_000, nodeModulesKilobytes: 6_000_000))
    }

    @Test func toleratesTrailingSlashAndMissingNodeModules() {
        #expect(DiskUsageProbe.parse("8\t/c\n", path: "/c/") == DiskUsage(kilobytes: 8))
    }

    @Test func exitOneStillYieldsThePartialTotal() async {
        let runner = ScriptedRunner { args in
            #expect(args == ["-k", "-d", "1", "--", "/x"])
            throw ProcessRunnerError.nonZeroExit(
                command: "du", code: 1, stderr: "Permission denied", stdout: Data("9\t/x\n".utf8))
        }
        #expect(await DiskUsageProbe.measure("/x", runner: runner) == DiskUsage(kilobytes: 9))
    }

    @Test func otherFailuresAreUnknown() async {
        let runner = ScriptedRunner { _ in
            throw ProcessRunnerError.nonZeroExit(
                command: "du", code: 2, stderr: "", stdout: Data("9\t/x\n".utf8))
        }
        #expect(await DiskUsageProbe.measure("/x", runner: runner) == nil)
    }

    @Test func realDuReportsATreeWithAnUnreadableFolder() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("du-\(UUID().uuidString)").resolvingSymlinksInPath()
        let locked = root.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 64 * 1024).write(to: root.appendingPathComponent("f"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }
        let usage = await DiskUsageProbe.measure(root.path, runner: ProcessRunner())
        #expect((usage?.kilobytes ?? 0) >= 64)
    }

    @Test func noTotalLineMeansUnknown() {
        #expect(DiskUsageProbe.parse("du: /x: Permission denied\n", path: "/x") == nil)
        #expect(DiskUsageProbe.parse("12\t/x/sub\n", path: "/x") == nil)
    }
}

@Suite struct IgnoredFilesTests {
    @Test func keepsWhatAnInstallCannotBringBack() {
        let output = [
            ".env.local", "node_modules/", "apps/www/.next/", ".DS_Store", "apps/.DS_Store",
            "screenshots/", "my notes/plan v2.md", "packages/core/tsconfig.tsbuildinfo",
            "apps/mobile-nitro/Modules/Haptics/nitrogen/generated/", ".claude/.cc-writes/",
            ".claude/settings.local.json", "apps/www/next-env.d.ts", "",
        ].joined(separator: "\0")
        #expect(IgnoredFiles.parse(output) == [
            ".env.local", "screenshots/", "my notes/plan v2.md", ".claude/settings.local.json",
        ])
    }

    @Test func genericFolderNamesStayListed() {
        let output = [".cache/auth.json", "scripts/build/local.env", "dist/", "generated/x.db"]
        #expect(IgnoredFiles.parse(output.joined(separator: "\0")) == output)
    }

    @Test func nameOnlyMatchesAWholePathComponent() {
        #expect(IgnoredFiles.parse("builds.txt\0distro/\0my-node_modules-notes.md") == [
            "builds.txt", "distro/", "my-node_modules-notes.md",
        ])
    }

    @Test func emptyOutputIsNothingLost() {
        #expect(IgnoredFiles.parse("").isEmpty)
    }
}
