import Foundation
import Testing

@testable import NotchCore

private actor SessionStore {
    private(set) var sessions: [String: AgentSession] = [:]

    func apply(_ event: HookEvent) {
        SessionReducer.apply(event, to: &sessions, now: Date())
    }
}

/// Which JSON tool the hook script finds on PATH: each case is a bin dir of symlinks to only
/// what that run is allowed to use.
enum MergeTool: String, CaseIterable, Sendable {
    case jq
    case python3
    case neither

    private var tools: [String] {
        let base = ["/bin/bash", "/usr/bin/curl", "/bin/cat"]
        switch self {
        case .jq: return base + ["/usr/bin/jq"]
        case .python3:
            let python = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
                .first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
            return base + [python]
        case .neither: return base
        }
    }

    func binDirectory(in directory: URL) throws -> URL {
        let bin = directory.appendingPathComponent("bin-\(rawValue)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for tool in tools {
            let name = URL(fileURLWithPath: tool).lastPathComponent
            try FileManager.default.createSymbolicLink(
                atPath: bin.appendingPathComponent(name).path,
                withDestinationPath: tool
            )
        }
        return bin
    }
}

private struct FocusHarness {
    let directory: URL
    let broker = ApprovalBroker()
    let store = SessionStore()
    let server: HookServer
    let home: URL

    init() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focus-" + UUID().uuidString.prefix(8))
        let socket = directory.appendingPathComponent("n.sock")
        let store = store
        server = HookServer(
            socketURL: socket,
            broker: broker,
            approvalWindow: .seconds(30),
            onEvent: { await store.apply($0) },
            snapshot: { Data("{}".utf8) }
        )
        try server.start()
        home = try HookScript.home(linkingTo: socket.path, in: directory)
    }

    func cleanUp() {
        server.stop()
        try? FileManager.default.removeItem(at: directory)
    }
}

private let focusEnv = [
    "CLAUDE_CODE_HOST_SESSION_ID": "local_0259fd01-51f9-40d0-9f78-1067df784ff6",
    "CLAUDE_CODE_ENTRYPOINT": "claude-desktop",
    "TERM_PROGRAM": "ghostty",
    "__CFBundleIdentifier": "com.cmuxterm.app",
    "TMUX_PANE": "%7",
    "CLAUDE_CODE_MESSAGING_SOCKET": "/tmp/cc-socks/4242.sock",
    "CLAUDE_CODE_MESSAGING_TOKEN": "tok-e2e",
]

private let prompt = #"""
    {"hook_event_name":"UserPromptSubmit","session_id":"e2e","cwd":"/tmp/proj","prompt":"hi"}
    """#

@Suite struct HookFocusEndToEndTests {
    @Test(arguments: [MergeTool.jq, .python3])
    func eventCarriesTheHookEnvironment(tool: MergeTool) async throws {
        let app = try FocusHarness()
        defer { app.cleanUp() }
        let bin = try tool.binDirectory(in: app.directory)
        let env = focusEnv.merging(["PATH": bin.path]) { $1 }

        let result = try await HookScript.run(["event"], stdin: prompt, home: app.home, env: env)

        #expect(result == HookScript.Result(status: 0, stdout: ""))
        let session = try #require(await app.store.sessions["e2e"])
        #expect(session.focus == FocusTarget(
            hostSessionId: "local_0259fd01-51f9-40d0-9f78-1067df784ff6",
            entrypoint: "claude-desktop",
            termProgram: "ghostty",
            appBundleId: "com.cmuxterm.app",
            tmuxPane: "%7",
            messagingSocket: "/tmp/cc-socks/4242.sock"
        ))
        #expect(session.lastMessage == "hi")
    }

    /// The token marks a sender as the session's own child; the notch must never hold it.
    @Test(arguments: MergeTool.allCases)
    func messagingTokenNeverLeavesTheHook(tool: MergeTool) async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tok-" + UUID().uuidString.prefix(6))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = try OneShotSocketServer(path: directory.appendingPathComponent("n.sock").path)
        defer { server.closeListener() }
        let home = try HookScript.home(linkingTo: server.path, in: directory)
        let bin = try tool.binDirectory(in: directory)
        let env = focusEnv.merging(["PATH": bin.path]) { $1 }

        async let request = server.receiveOne()
        _ = try await HookScript.run(["event"], stdin: prompt, home: home, env: env)

        let text = String(decoding: await request, as: UTF8.self)
        #expect(text.contains("POST /event"))
        #expect(!text.contains("tok-e2e"))
        #expect(!text.contains("messaging_token"))
    }

    @Test(arguments: [MergeTool.jq, .python3])
    func unsetAndEmptyVariablesAreLeftOut(tool: MergeTool) async throws {
        let app = try FocusHarness()
        defer { app.cleanUp() }
        let bin = try tool.binDirectory(in: app.directory)
        let env = ["PATH": bin.path, "TERM_PROGRAM": "", "TMUX_PANE": "%1"]

        _ = try await HookScript.run(["event"], stdin: prompt, home: app.home, env: env)

        let session = try #require(await app.store.sessions["e2e"])
        #expect(session.focus == FocusTarget(tmuxPane: "%1"))
    }

    @Test func withoutJqOrPythonTheRawPayloadIsStillPosted() async throws {
        let app = try FocusHarness()
        defer { app.cleanUp() }
        let bin = try MergeTool.neither.binDirectory(in: app.directory)
        let env = focusEnv.merging(["PATH": bin.path]) { $1 }

        let result = try await HookScript.run(["event"], stdin: prompt, home: app.home, env: env)

        #expect(result == HookScript.Result(status: 0, stdout: ""))
        let session = try #require(await app.store.sessions["e2e"])
        #expect(session.lastMessage == "hi")
        #expect(session.focus == FocusTarget())
    }

    @Test(arguments: MergeTool.allCases)
    func approvalStillRoundTrips(tool: MergeTool) async throws {
        let app = try FocusHarness()
        defer { app.cleanUp() }
        let bin = try tool.binDirectory(in: app.directory)
        let env = focusEnv.merging(["PATH": bin.path]) { $1 }
        let request = #"""
            {"hook_event_name":"PermissionRequest","session_id":"e2e","cwd":"/tmp/proj",
            "tool_name":"Bash","tool_input":{"command":"ls"}}
            """#
        let home = app.home
        let script = Task {
            try await HookScript.run(["approval"], stdin: request, home: home, env: env)
        }
        try await HookFixtures.waitUntil { await app.broker.pending().count == 1 }
        let pending = try #require(await app.broker.pending().first)

        await app.broker.resolve(id: pending.id, decision: .allow)

        let result = try await script.value
        #expect(result.status == 0)
        #expect(result.stdout.contains(#""behavior":"allow""#))
    }

    /// A payload jq cannot merge into must still reach the app untouched.
    @Test func nonObjectPayloadFallsBackToTheRawBody() async throws {
        let app = try FocusHarness()
        defer { app.cleanUp() }
        let bin = try MergeTool.jq.binDirectory(in: app.directory)

        let result = try await HookScript.run(
            ["approval"], stdin: "[1]", home: app.home, env: ["PATH": bin.path]
        )

        #expect(result == HookScript.Result(status: 0, stdout: "{}\n"))
    }
}
