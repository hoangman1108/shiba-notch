import Foundation
import Synchronization

/// Runs git in a directory an agent may control, without letting that repo's config make git
/// run a program. Every git call in NotchCore goes through `run`.
///
/// Two layers, since a repo can name a program in more places than can be listed:
/// - Config overrides, passed as `GIT_CONFIG_COUNT` pairs: they beat every config file
///   (local, worktree, included) and reach the child gits that `status` and
///   `worktree remove` start. They turn off fsmonitor, hooks and signature checks, and, for a
///   command that reads file content, blank every filter driver the worktree's config names,
///   so a repo with filters (git-lfs included) behaves as if it had none. Pairs, not `-c`:
///   a filter name may contain `=`, which `-c` would split at.
/// - `sandbox-exec` with a profile that lets git start only git itself. It covers what the
///   overrides cannot name: a filter defined after the names were read (a required one then
///   fails the call instead of running), a submodule's own filters, and settings not listed
///   here. git may still start git, so transports, which can run git with any arguments, are
///   turned off too.
///
/// System and global config stay read: they are the user's own, and `--exclude-standard`
/// needs the global excludes file.
struct GitCommand: Sendable {
    static let envPath = "/usr/bin/env"
    static let sandboxExecPath = "/usr/bin/sandbox-exec"

    static let fixedOverrides: [(key: String, value: String)] = [
        ("core.fsmonitor", "false"),
        ("core.hooksPath", "/dev/null"),
        ("log.showSignature", "false"),
    ]

    /// What decides which git binary `gitPath` starts. `/usr/bin/git` is a shim that runs the
    /// git of `DEVELOPER_DIR`, else of the directory `xcode-select -s` linked; a Homebrew
    /// upgrade moves the real path of its git.
    struct Toolchain: Equatable, Sendable {
        let developerDirectory: String?
        let gitBinary: String

        static let selectLink = "/var/db/xcode_select_link"

        static func current(
            gitPath: String,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> Toolchain {
            let selected = try? FileManager.default.destinationOfSymbolicLink(atPath: selectLink)
            return Toolchain(
                developerDirectory: environment["DEVELOPER_DIR"] ?? selected,
                gitBinary: GitCommand.resolved(gitPath))
        }
    }

    let runner: any CommandRunner
    let gitPath: String
    private let toolchain: @Sendable (String) -> Toolchain
    private let profile = ProfileCache()

    init(
        runner: any CommandRunner, gitPath: String,
        toolchain: @escaping @Sendable (String) -> Toolchain = { Toolchain.current(gitPath: $0) }
    ) {
        self.runner = runner
        self.gitPath = gitPath
        self.toolchain = toolchain
    }

    /// Overrides that turn every filter driver a checkout's config names into a no-op.
    struct FilterBlanks: Sendable {
        let overrides: [(key: String, value: String)]
    }

    /// `git -C directory arguments…`. Commands that hash or compare file content (`add`,
    /// `status`, `write-tree`, `worktree remove`) take `filters`, from `filterBlanks(of:)`.
    func run(
        in directory: String, _ arguments: [String], environment: [String: String] = [:],
        filters: FilterBlanks? = nil
    ) async throws -> Data {
        let overrides = Self.fixedOverrides + (filters?.overrides ?? [])
        let assignments = Self.assignments(overrides) + Self.noTransport
            + environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        let launch = [Self.sandboxExecPath, "-p", try await sandboxProfile(), gitPath]
        let gitArguments = ["-C", directory] + arguments
        do {
            return try await runner.run(Self.envPath, assignments + launch + gitArguments)
        } catch let error as ProcessRunnerError {
            throw Self.naming(error, command: ([gitPath] + gitArguments).joined(separator: " "))
        }
    }

    /// Errors name the git command, not the env and sandbox wrapper around it, since they
    /// reach the UI.
    private static func naming(_ error: ProcessRunnerError, command: String) -> ProcessRunnerError {
        switch error {
        case let .launchFailed(_, reason):
            return .launchFailed(command: command, reason: reason)
        case let .nonZeroExit(_, code, stderr, stdout):
            return .nonZeroExit(command: command, code: code, stderr: stderr, stdout: stdout)
        case let .timedOut(_, seconds):
            return .timedOut(command: command, seconds: seconds)
        }
    }

    /// The sandbox still lets git start git, and a promisor remote makes git fetch a missing
    /// object, through a transport such as `ext::`, which runs any argv. Nothing here needs
    /// the network, so no lazy fetch and no transport at all.
    static let noTransport = ["GIT_NO_LAZY_FETCH=1", "GIT_ALLOW_PROTOCOL=none"]

    static func assignments(_ overrides: [(key: String, value: String)]) -> [String] {
        var result = ["GIT_CONFIG_COUNT=\(overrides.count)"]
        for (index, override) in overrides.enumerated() {
            result.append("GIT_CONFIG_KEY_\(index)=\(override.key)")
            result.append("GIT_CONFIG_VALUE_\(index)=\(override.value)")
        }
        return result
    }

    /// Read in the checkout git reads content from: its own `config.worktree` may define
    /// filters the repo's config does not. `git config` reads files and runs nothing; exit 1
    /// means no key matched.
    func filterBlanks(of worktree: String) async throws -> FilterBlanks {
        let output: Data
        do {
            output = try await run(
                in: worktree, ["config", "-z", "--name-only", "--get-regexp", #"^filter\."#])
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == 1 {
            return FilterBlanks(overrides: [])
        }
        return FilterBlanks(overrides: Self.filterNames(output).flatMap { name in
            [
                ("filter.\(name).clean", ""), ("filter.\(name).smudge", ""),
                ("filter.\(name).process", ""), ("filter.\(name).required", "false"),
            ]
        })
    }

    /// Drivers named in `filter.<name>.<key>` entries. The name may hold dots; the key never.
    static func filterNames(_ output: Data) -> [String] {
        var names: [String] = []
        for entry in output.split(separator: 0) {
            let key = String(decoding: entry, as: UTF8.self)
            // `[filter] x = y` lists as `filter.x`, with no name between the dots.
            guard key.hasPrefix("filter."), let dot = key.lastIndex(of: ".") else { continue }
            let nameStart = key.index(key.startIndex, offsetBy: 7)
            guard dot > nameStart else { continue }
            let name = String(key[nameStart..<dot])
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// Rebuilt when the toolchain changes or the git it allowed is gone (Xcode deleted, so
    /// xcrun falls back to the Command Line Tools): a stale profile would deny the git the
    /// shim now starts.
    private func sandboxProfile() async throws -> String {
        let current = toolchain(gitPath)
        if let cached = profile.value.withLock({ $0 }), cached.toolchain == current,
            FileManager.default.fileExists(atPath: cached.realGit)
        {
            return cached.text
        }
        let built = try await buildProfile(for: current)
        profile.value.withLock { $0 = built }
        return built.text
    }

    /// `--exec-path` is answered before git looks for a repository, so this one call runs
    /// outside the sandbox and reads no repo config.
    private func buildProfile(for toolchain: Toolchain) async throws -> Profile {
        let output = try await runner.run(gitPath, ["--exec-path"])
        let execPath = String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard execPath.hasPrefix("/") else {
            throw ProcessRunnerError.launchFailed(
                command: "\(gitPath) --exec-path",
                reason: "printed \(execPath.debugDescription), not an absolute path")
        }
        return Profile(
            toolchain: toolchain, realGit: Self.realGit(execPath: execPath),
            text: Self.profile(gitPath: gitPath, execPath: execPath))
    }

    private struct Profile: Sendable {
        let toolchain: Toolchain
        let realGit: String
        let text: String
    }

    private static func realGit(execPath: String) -> String {
        resolved(resolved(execPath) + "/../../bin/git")
    }

    /// The git binary may be a shim (`/usr/bin/git` runs Xcode's git through `xcrun`) or a
    /// symlink, so both the given path and the real ones are allowed. Nothing else may be
    /// started: no shell, so no filter, hook, fsmonitor, pager, editor or credential helper.
    static func profile(gitPath: String, execPath: String) -> String {
        let execDirectory = resolved(execPath)
        var literals = [gitPath, resolved(gitPath), realGit(execPath: execPath)]
        if gitPath == "/usr/bin/git" { literals.append("/usr/bin/xcrun") }
        var unique: [String] = []
        for path in literals where !unique.contains(path) { unique.append(path) }
        let allowed = unique.map { "(literal \(quoted($0)))" }.joined(separator: " ")
        return "(version 1)(allow default)(deny process-exec)"
            + "(allow process-exec \(allowed) (subpath \(quoted(execDirectory))))"
    }

    /// realpath, not `resolvingSymlinksInPath`: Foundation maps /private/var back to /var, and
    /// the sandbox matches the real path.
    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    private static func quoted(_ path: String) -> String {
        let escaped = path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// One `--exec-path` lookup per owner (tracker, scanner, Cleaner, resolver) and toolchain,
    /// not per call.
    private final class ProfileCache: Sendable {
        let value = Mutex<Profile?>(nil)
    }
}
