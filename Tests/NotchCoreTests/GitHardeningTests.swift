import Foundation
import Synchronization
import Testing
@testable import NotchCore

/// A repo an agent controls can carry config that makes git run a program. Each test plants
/// one such program, which appends to `marker` when run, then drives the real tracker, scanner
/// or Cleaner against it: the marker must stay absent.
@Suite(.serialized) struct GitHardeningTests {
    private let root: String
    private let marker: String
    private let runner = ProcessRunner()

    init() throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("git-hardening-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let real = try #require(realpath(temp.path, nil))
        defer { free(real) }
        root = String(cString: real)
        marker = root + "/marker"
    }

    /// A program that appends `name` to `marker`, then passes stdin through like a filter.
    /// git runs some settings (`gpg.program`) without a shell, so the path takes no arguments.
    private func program(_ name: String) throws -> String {
        let path = root + "/" + name
        try write(path, "#!/bin/sh\necho \(name) >> '\(marker)'\ncat\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    private func cleanUp() { try? FileManager.default.removeItem(atPath: root) }

    @discardableResult
    private func git(_ dir: String, _ args: String...) async throws -> String {
        let data = try await runner.run("/usr/bin/git", ["-C", dir] + args)
        return String(decoding: data, as: UTF8.self)
    }

    private func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    private func markerText() -> String {
        (try? String(contentsOfFile: marker, encoding: .utf8)) ?? ""
    }

    private func clearMarker() { try? FileManager.default.removeItem(atPath: marker) }

    /// A committed repo with `a.txt`, the way a session's checkout starts.
    private func makeRepo(_ name: String = "repo") async throws -> String {
        let path = root + "/" + name
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await git(path, "init", "-q", "-b", "main")
        for (key, value) in [
            ("user.email", "t@e.st"), ("user.name", "t"), ("commit.gpgsign", "false"),
        ] {
            try await git(path, "config", key, value)
        }
        try write(path + "/a.txt", "one\n")
        try await git(path, "add", "-A")
        try await git(path, "commit", "-q", "-m", "root")
        return path
    }

    /// The hostile config every vector below shares: an fsmonitor hook, a clean filter on
    /// `*.txt` (also under a name `-c` cannot express), and signature checks in `log`.
    private func plant(in dir: String, scope: String = "--local") async throws {
        try await git(dir, "config", scope, "core.fsmonitor", try program("fsmonitor"))
        try await git(dir, "config", scope, "filter.evil.clean", try program("clean"))
        try await git(dir, "config", scope, "filter.x=y.clean", try program("clean-eq"))
        try await git(dir, "config", scope, "log.showSignature", "true")
        try await git(dir, "config", scope, "gpg.program", try program("gpg"))
        try write(dir + "/.gitattributes", "*.txt filter=evil\n*.md filter=x=y\n")
    }

    /// A stat change with the same content makes status and `add` hash the file again, which
    /// is when a clean filter runs.
    private func touchOld(_ path: String) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: path)
    }

    @Test func turnSnapshotRunsNoRepoConfiguredProgram() async throws {
        defer { cleanUp() }
        let repo = try await makeRepo()
        try await plant(in: repo)
        try await git(repo, "config", "--local", "core.hooksPath", root + "/hooks")
        try FileManager.default.createDirectory(
            atPath: root + "/hooks", withIntermediateDirectories: true)
        try FileManager.default.moveItem(
            atPath: try program("post-index-change"), toPath: root + "/hooks/post-index-change")
        clearMarker()

        let tracker = TurnDiffTracker(temporaryDirectory: URL(fileURLWithPath: root))
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        try write(repo + "/a.txt", "one\ntwo\n")
        try write(repo + "/b.txt", "new\n")
        try write(repo + "/c.md", "eq\n")
        let diff = try #require(try await tracker.stopped(sessionId: "s"))

        #expect(markerText().isEmpty, "git ran: \(markerText())")
        #expect(Set(diff.files.map(\.path)) == ["a.txt", "b.txt", "c.md"])
        let patch = try await tracker.patch(for: "a.txt", in: diff)
        #expect(patch.text.contains("+two"))
    }

    /// A linked worktree's own `config.worktree` is read only by git running in it.
    @Test func worktreeScanRunsNoRepoConfiguredProgram() async throws {
        defer { cleanUp() }
        let repo = try await makeRepo()
        let linked = root + "/wt"
        try await git(repo, "worktree", "add", "-q", "-b", "feat", linked)
        try await git(repo, "config", "extensions.worktreeConfig", "true")
        try await plant(in: linked, scope: "--worktree")
        try await git(linked, "add", ".gitattributes")
        try await git(linked, "-c", "core.fsmonitor=false", "commit", "-q", "-m", "attrs")
        try write(linked + "/b.md", "x\n")
        try await git(linked, "-c", "core.fsmonitor=false", "-c", "filter.x=y.clean=", "add", ".")
        try await git(linked, "-c", "core.fsmonitor=false", "commit", "-q", "-m", "md")
        try signHead(linked)
        try touchOld(linked + "/a.txt")
        try touchOld(linked + "/b.md")
        clearMarker()

        let scanner = WorktreeScanner(
            runner: runner, fileSystem: LocalFileSystem(), prLookup: nil)
        let scan = await scanner.scanRepo(RepoEntry(name: "r", cloneURL: "", path: repo))

        #expect(markerText().isEmpty, "git ran: \(markerText())")
        guard case let .scanned(rows) = scan.status else {
            Issue.record("scan failed: \(scan.status)")
            return
        }
        #expect(rows.map(\.dirtyFiles) == [0])
        #expect(rows.first?.lastCommitAt != nil)
    }

    /// `git worktree remove` checks the tree with a status of its own, in the worktree.
    @Test func detachedRemovalRunsNoRepoConfiguredProgram() async throws {
        defer { cleanUp() }
        let repo = try await makeRepo()
        try await git(repo, "branch", "keep")
        let linked = root + "/loose"
        try await git(repo, "worktree", "add", "-q", "--detach", linked)
        try await git(repo, "config", "extensions.worktreeConfig", "true")
        try await plant(in: linked, scope: "--worktree")
        try await git(linked, "add", ".gitattributes")
        try await git(linked, "-c", "core.fsmonitor=false", "commit", "-q", "-m", "attrs")
        try signHead(linked)
        try await git(repo, "branch", "-f", "keep", try headOf(linked))
        try touchOld(linked + "/a.txt")
        clearMarker()

        let fileSystem = LocalFileSystem()
        let scanner = WorktreeScanner(runner: runner, fileSystem: fileSystem, prLookup: nil)
        let cleaner = Cleaner(
            runner: runner, fileSystem: fileSystem, scanner: scanner, home: root)
        let entry = RepoEntry(name: "r", cloneURL: "", path: repo)
        let row = try #require(try await scanner.inspect(repo: entry, path: linked))
        let review = try await cleaner.reviewDetached(row)
        try await cleaner.removeDetached(review, typedName: nil, sessionPaths: [])

        #expect(markerText().isEmpty, "git ran: \(markerText())")
        #expect(!FileManager.default.fileExists(atPath: linked))
    }

    /// Status recurses into submodules with a git of their own, whose filter names the
    /// superproject's config does not list.
    @Test func submoduleStatusRunsNoSubmoduleConfiguredProgram() async throws {
        defer { cleanUp() }
        let sub = try await makeRepo("sub")
        let repo = try await makeRepo()
        let linked = root + "/wt"
        try await git(repo, "worktree", "add", "-q", "-b", "feat", linked)
        try await git(
            linked, "-c", "protocol.file.allow=always", "submodule", "add", "-q", sub, "sub")
        try await git(linked, "commit", "-q", "-m", "sub")
        let inner = linked + "/sub"
        try await git(inner, "config", "filter.subevil.clean", try program("submodule-clean"))
        let attributes = try await git(inner, "rev-parse", "--git-path", "info/attributes")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let attributesPath = attributes.hasPrefix("/") ? attributes : inner + "/" + attributes
        try FileManager.default.createDirectory(
            atPath: (attributesPath as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try write(attributesPath, "*.txt filter=subevil\n")
        try touchOld(inner + "/a.txt")
        clearMarker()

        let scanner = WorktreeScanner(
            runner: runner, fileSystem: LocalFileSystem(), prLookup: nil)
        _ = await scanner.scanRepo(RepoEntry(name: "r", cloneURL: "", path: repo))

        #expect(markerText().isEmpty, "git ran: \(markerText())")
    }

    /// A filter marked required, as `git lfs install` does, must not make the snapshot fail.
    @Test func requiredFilterStillSnapshots() async throws {
        defer { cleanUp() }
        let repo = try await makeRepo()
        try await git(repo, "config", "filter.big.clean", "cat")
        try await git(repo, "config", "filter.big.required", "true")
        try write(repo + "/.gitattributes", "*.bin filter=big\n")

        let tracker = TurnDiffTracker(temporaryDirectory: URL(fileURLWithPath: root))
        await tracker.promptSubmitted(sessionId: "s", cwd: repo)
        try write(repo + "/data.bin", "payload\n")
        let diff = try #require(try await tracker.stopped(sessionId: "s"))

        #expect(diff.files.map(\.path) == ["data.bin"])
    }

    /// git itself may run under the sandbox, and a promisor remote makes it start a transport
    /// for a missing object: `ext::` runs any argv, here a git that writes the marker.
    @Test func lazyFetchStartsNoTransport() async throws {
        defer { cleanUp() }
        let repo = try await makeRepo()
        let linked = root + "/wt"
        try await git(repo, "worktree", "add", "-q", "-b", "feat", linked)
        // The git the sandbox allows: it would stop any other by itself.
        let execPath = try await git(repo, "--exec-path")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedGit = GitCommand.resolved(execPath + "/../../bin/git")
        for (key, value) in [
            ("core.repositoryformatversion", "1"), ("extensions.partialClone", "origin"),
            ("remote.origin.promisor", "true"), ("protocol.ext.allow", "always"),
            ("remote.origin.url", "ext::\(allowedGit) config --file \(marker) lazy.fetch ran"),
        ] {
            try await git(repo, "config", key, value)
        }
        let missing = String(repeating: "1", count: 40)
        try write(repo + "/.git/refs/heads/feat", missing + "\n")

        let scanner = WorktreeScanner(
            runner: runner, fileSystem: LocalFileSystem(), prLookup: nil)
        _ = await scanner.scanRepo(RepoEntry(name: "r", cloneURL: "", path: repo))

        #expect(markerText().isEmpty, "git ran: \(markerText())")
    }

    private func headOf(_ dir: String) throws -> String {
        let head = try String(contentsOfFile: try gitDir(dir) + "/HEAD", encoding: .utf8)
        return head.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func gitDir(_ dir: String) throws -> String {
        let link = try String(contentsOfFile: dir + "/.git", encoding: .utf8)
        return String(link.dropFirst("gitdir: ".count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Puts a commit carrying a `gpgsig` header on the detached or branch HEAD, so a `log`
    /// that checks signatures calls `gpg.program`.
    private func signHead(_ dir: String) throws {
        let script = """
            set -e
            cd '\(dir)'
            tree=$(/usr/bin/git -c core.fsmonitor=false write-tree)
            parent=$(/usr/bin/git rev-parse HEAD)
            commit=$(printf 'tree %s\\nparent %s\\nauthor t <t@e.st> 1700000000 +0000\\n\
            committer t <t@e.st> 1700000000 +0000\\ngpgsig -----BEGIN PGP SIGNATURE-----\\n \\n\
             -----END PGP SIGNATURE-----\\n\\nsigned\\n' "$tree" "$parent" \
              | /usr/bin/git hash-object -t commit -w --stdin)
            /usr/bin/git update-ref HEAD "$commit"
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
}

@Suite struct GitFilterNameTests {
    @Test func namesKeepDotsAndSkipKeysWithoutAName() {
        let output = Data(
            "filter.foo\0filter.a.b.clean\0filter.lfs.required\0filter.lfs.clean\0".utf8)
        #expect(GitCommand.filterNames(output) == ["a.b", "lfs"])
    }
}

/// The profile allows one git binary. `/usr/bin/git` runs whichever one the developer
/// directory names, so a cached profile must follow that choice.
@Suite struct GitSandboxToolchainTests {
    private final class Toolchains: Sendable {
        let current: Mutex<GitCommand.Toolchain>
        init(_ initial: GitCommand.Toolchain) { current = Mutex(initial) }
        func read(_: String) -> GitCommand.Toolchain { current.withLock { $0 } }
    }

    private static let xcode = GitCommand.Toolchain(
        developerDirectory: nil, gitBinary: "/usr/bin/git")
    private static let tools = GitCommand.Toolchain(
        developerDirectory: "/Library/Developer/CommandLineTools", gitBinary: "/usr/bin/git")

    private func lookups(_ runner: ScriptedRunner) -> Int {
        runner.lookups.withLock { $0 }
    }

    @Test func profileIsBuiltOncePerToolchain() async throws {
        let runner = ScriptedRunner { _ in "" }
        let toolchains = Toolchains(Self.xcode)
        let git = GitCommand(
            runner: runner, gitPath: "/usr/bin/git", toolchain: toolchains.read)
        _ = try await git.run(in: "/r", ["rev-parse", "HEAD"])
        _ = try await git.run(in: "/r", ["rev-parse", "HEAD"])
        #expect(lookups(runner) == 1)

        toolchains.current.withLock { $0 = Self.tools }
        _ = try await git.run(in: "/r", ["rev-parse", "HEAD"])
        _ = try await git.run(in: "/r", ["rev-parse", "HEAD"])
        #expect(lookups(runner) == 2)
    }

    @Test func toolchainReadsTheDeveloperDirectoryOverride() {
        let toolchain = GitCommand.Toolchain.current(
            gitPath: "/usr/bin/git", environment: ["DEVELOPER_DIR": "/opt/dev"])
        #expect(toolchain.developerDirectory == "/opt/dev")
        #expect(toolchain.gitBinary == "/usr/bin/git")
    }

    /// Real git: the shim would pick a git again on every call, from an environment the
    /// profile was not built for.
    @Test func startsTheRealGitAndAllowsNoShim() async throws {
        let runner = RecordingRunner()
        let git = GitCommand(runner: runner, gitPath: "/usr/bin/git")
        _ = try await git.run(in: FileManager.default.temporaryDirectory.path, ["--version"])
        let launch = try #require(runner.launches.withLock { $0.last })
        let profile = try #require(launch.first { $0.hasPrefix("(version 1)") })
        #expect(!launch.contains("/usr/bin/git"))
        #expect(!profile.contains("\"/usr/bin/git\""))
        #expect(!profile.contains("xcrun"))
    }
}

private final class RecordingRunner: CommandRunner {
    let launches = Mutex<[[String]]>([])

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        launches.withLock { $0.append([executable] + arguments) }
        return try await ProcessRunner().run(executable, arguments)
    }
}
