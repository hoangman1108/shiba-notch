import Foundation
import Synchronization
import Testing
@testable import NotchCore

final class ScriptedRunner: CommandRunner {
    let calls = Mutex<[[String]]>([])
    /// `--exec-path` lookups GitCommand made to build its sandbox profile.
    let lookups = Mutex(0)
    private let respond: @Sendable ([String]) throws -> String

    init(_ respond: @escaping @Sendable ([String]) throws -> String) {
        self.respond = respond
    }

    /// Git launches are recorded and answered as the plain git command inside the env and
    /// sandbox wrapper; GitCommand's own lookups are answered here and not recorded.
    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        if arguments == ["--exec-path"] {
            lookups.withLock { $0 += 1 }
            // Its ../../bin/git is /usr/bin/git, which exists, so the profile stays cached.
            return Data("/usr/share/man\n".utf8)
        }
        let argv = Self.unwrapped(executable, arguments)
        if argv.contains("--get-regexp") {
            throw ProcessRunnerError.nonZeroExit(command: "git config", code: 1, stderr: "")
        }
        calls.withLock { $0.append(argv) }
        return Data(try respond(Array(argv.dropFirst())).utf8)
    }

    static func unwrapped(_ executable: String, _ arguments: [String]) -> [String] {
        guard executable == GitCommand.envPath,
            let sandbox = arguments.firstIndex(of: GitCommand.sandboxExecPath),
            arguments.count > sandbox + 3
        else { return [executable] + arguments }
        return Array(arguments[(sandbox + 3)...])
    }

    var callCount: Int { calls.withLock { $0.count } }
}

final class TestClock: Sendable {
    private let current = Mutex(Date(timeIntervalSince1970: 1_000_000))

    var now: Date { current.withLock { $0 } }

    func advance(_ seconds: TimeInterval) {
        current.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private func failure(_ code: Int32 = 128) -> ProcessRunnerError {
    .nonZeroExit(command: "git", code: code, stderr: "fatal")
}

/// Answers like git for one repo; `branch` "HEAD" means detached.
private func gitRunner(
    root: String = "/r/app", commonDir: String = ".git", branch: String = "main",
    origin: String? = "git@github.com:me/app.git"
) -> ScriptedRunner {
    ScriptedRunner { args in
        if args.contains("--show-toplevel") { return "\(root)\n\(commonDir)\n\(branch)\n" }
        if args.contains("--short") { return "abc1234\n" }
        if args.contains("get-url") {
            guard let origin else { throw failure(2) }
            return origin + "\n"
        }
        throw failure()
    }
}

@Suite struct RemoteURLTests {
    @Test(arguments: [
        ("https://github.com/acme/webapp.git", "acme/webapp"),
        ("https://github.com/acme/webapp", "acme/webapp"),
        ("https://user:token@github.com/o/r.git", "o/r"),
        ("git@github.com:thuhoangle/shiba-notch.git", "thuhoangle/shiba-notch"),
        ("git@github.com:o/r", "o/r"),
        ("ssh://git@github.com/o/r.git", "o/r"),
        ("https://GitHub.com/O/R.git\n", "O/R"),
    ])
    func parsesGitHubRemotes(remote: String, slug: String) {
        #expect(RemoteURL.slug(from: remote) == slug)
    }

    @Test(arguments: [
        "https://github.example.com/o/r.git",
        "git@gitlab.com:o/r.git",
        "https://github.com/o",
        "https://github.com/o/r/extra",
        "git@github.com:-o/r.git",
        "/local/path/repo",
        "",
        "not a url",
        "ftp://github.com/o/r",
    ])
    func rejectsOtherRemotes(remote: String) {
        #expect(RemoteURL.slug(from: remote) == nil)
    }
}

@Suite struct RevParseTests {
    @Test func mainWorktreeAtRoot() throws {
        let parsed = try #require(RevParse(output: "/r/app\n.git\nmain\n", cwd: "/r/app"))
        #expect(parsed.worktreeRoot == "/r/app")
        #expect(!parsed.isLinkedWorktree)
        #expect(parsed.branch == "main")
    }

    @Test func mainWorktreeFromSubdirectoryResolvesAgainstCwd() throws {
        let parsed = try #require(RevParse(output: "/r/app\n../.git\nmain\n", cwd: "/r/app/src"))
        #expect(!parsed.isLinkedWorktree)
    }

    @Test func linkedWorktreeHasForeignCommonDir() throws {
        let output = "/r/app/.claude/worktrees/x\n/r/app/.git\nfeat/x\n"
        let parsed = try #require(RevParse(output: output, cwd: "/r/app/.claude/worktrees/x"))
        #expect(parsed.isLinkedWorktree)
        #expect(parsed.branch == "feat/x")
        #expect(parsed.worktreeRoot == "/r/app/.claude/worktrees/x")
    }

    @Test func detachedHeadHasNoBranch() throws {
        let parsed = try #require(RevParse(output: "/r/app\n.git\nHEAD\n", cwd: "/r/app"))
        #expect(parsed.branch == nil)
    }

    @Test(arguments: ["", "/r/app\n.git\n", "relative\n.git\nmain\n"])
    func rejectsMalformedOutput(output: String) {
        #expect(RevParse(output: output, cwd: "/r/app") == nil)
    }
}

@Suite struct GitContextResolverTests {
    @Test func resolvesLinkedWorktree() async {
        let runner = gitRunner(
            root: "/r/app/.claude/worktrees/x", commonDir: "/r/app/.git", branch: "feat/x")
        let resolver = GitContextResolver(runner: runner, gitPath: "/usr/bin/git")
        let context = await resolver.context(
            for: "/r/app/.claude/worktrees/x", trigger: .promptSubmitted)
        #expect(context == GitContext(
            repoSlug: "me/app", branch: "feat/x", worktreeRoot: "/r/app/.claude/worktrees/x",
            isLinkedWorktree: true))
        let first = runner.calls.withLock { $0.first }
        #expect(first == [
            "/usr/bin/git", "-C", "/r/app/.claude/worktrees/x", "rev-parse", "--show-toplevel",
            "--git-common-dir", "--abbrev-ref", "HEAD",
        ])
    }

    @Test func detachedHeadCarriesShortSHA() async {
        let resolver = GitContextResolver(runner: gitRunner(branch: "HEAD"))
        let context = await resolver.context(for: "/r/app", trigger: .other)
        #expect(context?.branch == nil)
        #expect(context?.detachedSHA == "abc1234")
    }

    @Test func missingOriginKeepsContextWithoutSlug() async {
        let resolver = GitContextResolver(runner: gitRunner(origin: nil))
        let context = await resolver.context(for: "/r/app", trigger: .other)
        #expect(context?.repoSlug == nil)
        #expect(context?.branch == "main")
    }

    @Test func refreshIsThrottledToTenSeconds() async {
        let clock = TestClock()
        let runner = gitRunner()
        let resolver = GitContextResolver(runner: runner, now: { clock.now })
        _ = await resolver.context(for: "/r/app", trigger: .promptSubmitted)
        let perResolve = runner.callCount

        clock.advance(9)
        _ = await resolver.context(for: "/r/app", trigger: .promptSubmitted)
        _ = await resolver.context(for: "/r/app", trigger: .stopped)
        #expect(runner.callCount == perResolve)

        clock.advance(1)
        _ = await resolver.context(for: "/r/app", trigger: .stopped)
        #expect(runner.callCount == 2 * perResolve)
    }

    @Test func otherEventsNeverRefresh() async {
        let clock = TestClock()
        let runner = gitRunner()
        let resolver = GitContextResolver(runner: runner, now: { clock.now })
        _ = await resolver.context(for: "/r/app", trigger: .other)
        let perResolve = runner.callCount
        clock.advance(3600)
        _ = await resolver.context(for: "/r/app", trigger: .other)
        #expect(runner.callCount == perResolve)
    }

    @Test func nonRepoIsRetriedOnlyOnPrompt() async {
        let clock = TestClock()
        let runner = ScriptedRunner { _ in throw failure() }
        let resolver = GitContextResolver(runner: runner, now: { clock.now })
        #expect(await resolver.context(for: "/tmp", trigger: .other) == nil)
        #expect(runner.callCount == 1)

        clock.advance(60)
        _ = await resolver.context(for: "/tmp", trigger: .stopped)
        #expect(runner.callCount == 1)
        _ = await resolver.context(for: "/tmp", trigger: .promptSubmitted)
        #expect(runner.callCount == 2)
    }

    @Test func triggerFromHookEventName() {
        #expect(GitRefreshTrigger(hookEventName: "UserPromptSubmit") == .promptSubmitted)
        #expect(GitRefreshTrigger(hookEventName: "Stop") == .stopped)
        #expect(GitRefreshTrigger(hookEventName: "PreToolUse") == .other)
    }
}
