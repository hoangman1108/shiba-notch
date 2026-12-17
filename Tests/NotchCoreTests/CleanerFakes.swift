import Foundation
import Synchronization
import Testing
@testable import NotchCore

final class FakeFileSystem: FileSystem {
    struct State {
        var existing: Set<String> = []
        var executables: Set<String> = []
        var children: [String: [String]] = [:]
        var symlinks: [String: String] = [:]
        var trashed: [String] = []
    }

    let state: Mutex<State>

    init(existing: Set<String> = [], executables: Set<String> = []) {
        state = Mutex(State(existing: existing, executables: executables))
    }

    var trashed: [String] { state.withLock { $0.trashed } }

    func exists(_ path: String) -> Bool { state.withLock { $0.existing.contains(path) } }

    func isExecutable(_ path: String) -> Bool {
        state.withLock { $0.executables.contains(path) }
    }

    func contents(of directory: String) throws -> [String] {
        state.withLock { $0.children[directory] ?? [] }
    }

    func resolvingSymlinks(_ path: String) -> String {
        state.withLock { state in
            for (link, target) in state.symlinks where path == link || path.hasPrefix(link + "/") {
                return target + path.dropFirst(link.count)
            }
            return path
        }
    }

    func trash(_ path: String) throws {
        state.withLock { $0.trashed.append(path) }
    }
}

/// Fails the test on any argument the Cleaner must never pass, whichever action sent it.
final class GuardedRunner: CommandRunner {
    let inner: ScriptedRunner

    init(_ respond: @escaping @Sendable ([String]) throws -> String) {
        inner = ScriptedRunner(respond)
    }

    var calls: [[String]] { inner.calls.withLock { $0 } }

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        let banned = arguments.filter { ["-f", "--force", "erase"].contains($0.lowercased()) }
        #expect(banned.isEmpty, "ran \(executable) \(arguments)")
        return try await inner.run(executable, arguments)
    }
}

struct FakePRs: PullRequestLookup {
    let byBranch: [String: SessionPR]
    var failing: Set<String> = []

    func pullRequest(repo: String, branch: String) async throws -> SessionPR? {
        if failing.contains(branch) { throw PRLookupError.invalidInput("offline") }
        return byBranch[branch]
    }

    static func pr(_ number: Int, _ state: PRState, head: String? = nil) -> SessionPR {
        SessionPR(
            number: number, url: URL(string: "https://github.com/o/r/pull/\(number)")!,
            state: state, ciState: .passing, unresolvedThreads: nil, headRefOid: head)
    }
}

/// Answers like git for one repo whose worktrees the test can change between calls.
final class FakeGit: Sendable {
    struct Tree: Sendable {
        var branch: String?
        var upstream: String?
        var upstreamGone = false
        var dirty = 0
        var unpushed = 0
        var orphans: [String] = []
        var locked = false
        var ignored: [String] = []
    }

    static let repoPath = "/r/app"

    let trees: Mutex<[String: Tree]>
    let removeRefusal: Mutex<String?> = Mutex(nil)
    let origin: String

    init(_ trees: [String: Tree], origin: String = "git@github.com:o/r.git") {
        self.trees = Mutex(trees)
        self.origin = origin
    }

    func update(_ path: String, _ change: (inout Tree) -> Void) {
        trees.withLock { change(&$0[path]!) }
    }

    func respond(_ args: [String]) throws -> String {
        let path = args.count > 1 && args[0] == "-C" ? args[1] : args.count > 2 ? args[2] : ""
        let trees = self.trees.withLock { $0 }
        if args.contains("list") { return porcelain(trees) }
        if args.contains("for-each-ref") { return refs(trees) }
        if args.contains("get-url") { return origin + "\n" }
        if args.contains("remove") {
            if let refusal = removeRefusal.withLock({ $0 }) {
                throw ProcessRunnerError.nonZeroExit(command: "git", code: 128, stderr: refusal)
            }
            return ""
        }
        guard let tree = trees[path] else {
            throw ProcessRunnerError.nonZeroExit(command: "git", code: 128, stderr: "no tree")
        }
        if args.contains("--format=%ct") { return "1700000000\n" }
        if args.contains("ls-files") { return tree.ignored.map { $0 + "\0" }.joined() }
        if args.contains("status") { return String(repeating: " M f\n", count: tree.dirty) }
        if args.contains("--count") { return "\(tree.unpushed)\n" }
        if args.contains("--oneline") { return tree.orphans.map { $0 + "\n" }.joined() }
        throw ProcessRunnerError.nonZeroExit(command: "git", code: 1, stderr: "unscripted")
    }

    private func porcelain(_ trees: [String: Tree]) -> String {
        var text = "worktree \(Self.repoPath)\nHEAD aaa\nbranch refs/heads/master\n\n"
        for (path, tree) in trees.sorted(by: { $0.key < $1.key }) {
            text += "worktree \(path)\nHEAD bbb\n"
            text += tree.branch.map { "branch refs/heads/\($0)\n" } ?? "detached\n"
            if tree.locked { text += "locked\n" }
            text += "\n"
        }
        return text
    }

    private func refs(_ trees: [String: Tree]) -> String {
        trees.values.compactMap { tree -> String? in
            guard let branch = tree.branch else { return nil }
            let remote = tree.upstream.map { "refs/heads/\($0)" } ?? ""
            let track = tree.upstreamGone ? "[gone]" : ""
            return "\(branch)\0\(remote)\0\(track)"
        }.joined(separator: "\n")
    }
}

let fakeRepo = RepoEntry(
    name: "app", cloneURL: "https://github.com/o/r.git", path: FakeGit.repoPath)

/// A row that passes every condition of the safe rule.
func safeRow(
    branch: String? = "feat/x", dirty: Int? = 0, unpushed: UnpushedState = .count(0),
    pr: WorktreePRState = .merged(FakePRs.pr(1, .merged)), locked: Bool = false,
    prunable: Bool = false
) -> WorktreeRow {
    var entry = WorktreeEntry(path: "/r/app/.claude/worktrees/x")
    entry.head = "c0ffee"
    entry.branch = branch
    entry.isDetached = branch == nil
    entry.lockedReason = locked ? "" : nil
    entry.prunableReason = prunable ? "gitdir file points to non-existent location" : nil
    return WorktreeRow(
        repo: fakeRepo, entry: entry, lastCommitAt: nil, dirtyFiles: dirty, unpushed: unpushed,
        pr: pr)
}
