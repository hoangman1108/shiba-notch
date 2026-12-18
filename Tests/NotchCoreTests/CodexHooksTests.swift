import Foundation
import Testing

@testable import NotchCore

@Suite struct CodexHookInstallerTests {
    private let folder: URL
    private let hooksFile: URL
    private let script = "/Applications/ShibaNotch.app/Contents/Resources/notch-hook.sh"

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexHookInstallerTests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        hooksFile = folder.appendingPathComponent("hooks.json")
    }

    private var installer: HookInstaller {
        .codex(hooksURL: hooksFile, scriptPath: script)
    }

    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: hooksFile)
    }

    private func json() throws -> OrderedJSON {
        try OrderedJSON.parse(Data(contentsOf: hooksFile))
    }

    /// "Event|command" for every hook, in file order.
    private func commands() throws -> [String] {
        guard case .object(let events) = try json()["hooks"] else { return [] }
        return events.flatMap { event in
            (event.value.arrayValue ?? []).flatMap { group in
                (group["hooks"]?.arrayValue ?? []).map {
                    "\(event.key)|\($0["command"]?.stringValue ?? "")"
                }
            }
        }
    }

    private var ourCommands: [String] {
        [
            "SessionStart|\(script) event codex",
            "PermissionRequest|\(script) approval codex",
            "UserPromptSubmit|\(script) event codex",
            "PreToolUse|\(script) event codex",
            "Stop|\(script) event codex",
        ]
    }

    /// The shape cmux writes into `~/.codex/hooks.json`: Apple's ` : ` spacing, `\/` escapes,
    /// no matcher key. Trimmed to two events.
    private static let cmux = #"""
        {
          "hooks" : {
            "PermissionRequest" : [
              {
                "hooks" : [
                  {
                    "command" : "cmux hooks feed --event PermissionRequest || echo '{}'",
                    "timeout" : 5,
                    "type" : "command"
                  }
                ]
              }
            ],
            "Stop" : [
              {
                "hooks" : [
                  {
                    "command" : "${TMPDIR:-\/tmp}\/cmux hooks codex stop || echo '{}'",
                    "timeout" : 5,
                    "type" : "command"
                  }
                ]
              }
            ]
          }
        }
        """#

    @Test func missingFileGetsEveryHookNamingCodex() throws {
        #expect(installer.status() == .notConnected)

        guard case .written(let backup) = try installer.connect() else {
            Issue.record("connect should write")
            return
        }

        #expect(backup == nil)
        #expect(try commands() == ourCommands)
        #expect(installer.status() == .connected)
    }

    @Test func emptyFileIsAnEmptyObject() throws {
        try write("")

        try installer.connect()

        #expect(try commands() == ourCommands)
    }

    @Test func existingHooksKeepTheirPlaceSoCodexTrustStillMatches() throws {
        try write(Self.cmux)
        let before = try json()

        try installer.connect()

        // Codex keys trust by event, group index and hook index: theirs must stay at 0.
        for event in ["PermissionRequest", "Stop"] {
            let groups = try #require(try json()["hooks"]?[event]?.arrayValue)
            #expect(groups.first == before["hooks"]?[event]?.arrayValue?.first)
            #expect(groups.count == 2)
        }
        #expect(try commands().filter { $0.contains("notch-hook.sh") }.sorted()
            == ourCommands.sorted())
        #expect(installer.backups().count == 1)
    }

    @Test func disconnectLeavesOnlyTheExistingHooks() throws {
        try write(Self.cmux)
        let before = try json()

        try installer.connect()
        try installer.disconnect()

        #expect(try json() == before)
        #expect(installer.status() == .notConnected)
    }

    @Test func reconnectChangesNothing() throws {
        try write(Self.cmux)
        try installer.connect()
        let first = try Data(contentsOf: hooksFile)

        #expect(try installer.connect() == .unchanged)
        #expect(try Data(contentsOf: hooksFile) == first)
        #expect(installer.backups().count == 1)
    }

    @Test(arguments: ["{\"hooks\": {", "{\"hooks\": {\"Stop\": {}}}", "[]"])
    func malformedFileIsLeftAlone(text: String) throws {
        try write(text)

        #expect(throws: HookInstallerError.self) { try installer.connect() }
        #expect(try String(contentsOf: hooksFile, encoding: .utf8) == text)
        #expect(installer.backups().isEmpty)
    }

    @Test func aHookWithoutTheAgentWordIsRewrittenToNameCodex() throws {
        let hook = #"{"type":"command","command":"\#(script) event"}"#
        try write(#"{"hooks":{"Stop":[{"hooks":[\#(hook)]}]}}"#)

        try installer.connect()

        #expect(try commands() == [
            "Stop|\(script) event codex",
            "SessionStart|\(script) event codex",
            "PermissionRequest|\(script) approval codex",
            "UserPromptSubmit|\(script) event codex",
            "PreToolUse|\(script) event codex",
        ])
    }
}

@Suite struct CodexEventTests {
    /// Trimmed from codex-cli 0.141.0 hook payloads.
    static let permissionRequest = #"""
        {"session_id":"019b2c4e","turn_id":"0","transcript_path":null,"cwd":"/tmp/proj",
        "hook_event_name":"PermissionRequest","model":"gpt-5.5","permission_mode":"default",
        "tool_name":"Bash","tool_input":{"command":"make clean","description":"Clean"}}
        """#

    static let patch = "*** Begin Patch\n*** Update File: Sources/App/Navigation.swift\n@@\n-a\n+b\n"
        + "*** Add File: Sources/App/Theme.swift\n+x\n*** End Patch\n"

    @Test func codexPayloadDecodesWithItsExtraFields() throws {
        let event = try HookEvent.decode(Data(Self.permissionRequest.utf8))

        #expect(event.hookEventName == "PermissionRequest")
        #expect(event.transcriptPath == nil)
        #expect(event.toolInput?["command"]?.stringValue == "make clean")
        #expect(event.agent == .claude)
    }

    @Test(arguments: [("codex", ChatAgent.codex), ("claude", .claude), ("grok", .claude)])
    func agentComesFromTheHeader(value: String, agent: ChatAgent) throws {
        let request = HTTPRequest(
            method: "POST", path: "/event", headers: ["x-shiba-agent": value],
            body: Data(Self.permissionRequest.utf8))

        #expect(try HookServer.decodeEvent(request).agent == agent)
    }

    @Test func sessionStartOpensAnIdleCodexRow() {
        var sessions: [String: AgentSession] = [:]
        let start = HookEvent(
            hookEventName: "SessionStart", sessionId: "c1", cwd: "/tmp/proj", agent: .codex)

        SessionReducer.apply(start, to: &sessions, now: Date())

        #expect(sessions["c1"]?.phase == .idle)
        #expect(sessions["c1"]?.agent == .codex)
    }

    /// Codex runs SessionStart again after compacting in the middle of a turn.
    @Test func sessionStartMidTurnKeepsTheSessionWorking() {
        var sessions: [String: AgentSession] = [:]
        let now = Date()
        SessionReducer.apply(
            HookEvent(hookEventName: "UserPromptSubmit", sessionId: "c1", cwd: "/p", prompt: "go",
                      agent: .codex),
            to: &sessions, now: now)

        SessionReducer.apply(
            HookEvent(hookEventName: "SessionStart", sessionId: "c1", cwd: "/p", agent: .codex),
            to: &sessions, now: now)

        #expect(sessions["c1"]?.phase == .working)
    }

    @Test func applyPatchNamesItsFiles() {
        let input = JSONValue.object(["command": .string(Self.patch)])

        #expect(ActivityFormatter.label(toolName: "apply_patch", toolInput: input)
            == "Editing Navigation.swift and 1 more")
        #expect(ApprovalFormatter.summary(toolName: "apply_patch", toolInput: input)
            == "Edit Navigation.swift and 1 more")
        #expect(ApprovalFormatter.prompt(toolName: "apply_patch") == "Apply this edit?")
    }

    @Test func applyPatchWithoutFileHeadersFallsBack() {
        let input = JSONValue.object(["command": .string("*** Begin Patch\n*** End Patch")])

        #expect(ActivityFormatter.label(toolName: "apply_patch", toolInput: input)
            == "Editing files")
        #expect(ApprovalFormatter.summary(toolName: "apply_patch", toolInput: nil) == "Edit files")
    }

    @Test func desktopScriptCallsShowTheirTitle() {
        let tool = "mcp__cua_repl__js"
        let input = JSONValue.object([
            "code": .string("await cua.getState()"),
            "title": .string("  Check available\n desktop apps "),
        ])

        #expect(ActivityFormatter.label(toolName: tool, toolInput: input)
            == "Check available desktop apps")
        #expect(ActivityFormatter.label(toolName: tool, toolInput: .object([:])) == "Running code")
        #expect(ActivityFormatter.label(toolName: tool, toolInput: nil) == "Running code")
    }

    @Test func aCodexRowWithNoTerminalOpensTheDesktopApp() {
        #expect(SessionFocuser.action(for: FocusTarget(), agent: .codex) == .activate(.codex))
        #expect(SessionFocuser.action(for: FocusTarget()) == .activate(.claude))
        #expect(SessionFocuser.appName(for: FocusTarget(termProgram: "ghostty"), agent: .codex)
            == "Ghostty")
    }
}

private actor CodexSessionStore {
    private(set) var sessions: [String: AgentSession] = [:]

    func apply(_ event: HookEvent) {
        SessionReducer.apply(event, to: &sessions, now: Date())
    }
}

private struct CodexHarness {
    let directory: URL
    let broker = ApprovalBroker()
    let store = CodexSessionStore()
    let server: HookServer
    let home: URL
    let env: [String: String]

    init() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cdx-" + UUID().uuidString.prefix(8))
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
        env = ["PATH": try MergeTool.jq.binDirectory(in: directory).path]
    }

    func cleanUp() {
        server.stop()
        try? FileManager.default.removeItem(at: directory)
    }

    /// Runs `notch-hook.sh approval codex` and answers the approval it parks with `decision`.
    func approve(
        _ decision: ApprovalDecision, payload: String = CodexEventTests.permissionRequest
    ) async throws -> (pending: PendingApproval, result: HookScript.Result) {
        let (home, env) = (home, env)
        let script = Task {
            try await HookScript.run(["approval", "codex"], stdin: payload, home: home, env: env)
        }
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }
        let pending = try #require(await broker.pending().first)
        await broker.resolve(id: pending.id, decision: decision)
        return (pending, try await script.value)
    }
}

@Suite struct CodexApprovalRoundTripTests {
    @Test func anEventFromTheCodexHookMarksTheSession() async throws {
        let app = try CodexHarness()
        defer { app.cleanUp() }
        let prompt = #"""
            {"session_id":"c1","turn_id":"0","transcript_path":null,"cwd":"/tmp/proj",
            "hook_event_name":"UserPromptSubmit","model":"gpt-5.5","permission_mode":"default",
            "prompt":"fix the tests"}
            """#

        let result = try await HookScript.run(
            ["event", "codex"], stdin: prompt, home: app.home, env: app.env)

        #expect(result == HookScript.Result(status: 0, stdout: ""))
        let session = try #require(await app.store.sessions["c1"])
        #expect(session.agent == .codex)
        #expect(session.lastMessage == "fix the tests")
    }

    /// Codex launched from a Claude Code terminal inherits its variables; only the terminal
    /// and tmux pane describe where the Codex session runs.
    @Test(arguments: [MergeTool.jq, .python3])
    func codexIgnoresAnEnclosingClaudeSession(tool: MergeTool) async throws {
        let app = try CodexHarness()
        defer { app.cleanUp() }
        let path = tool == .jq
            ? try #require(app.env["PATH"]) : try tool.binDirectory(in: app.directory).path
        let env: [String: String] = [
            "PATH": path,
            "CLAUDE_CODE_HOST_SESSION_ID": "local_0259fd01",
            "CLAUDE_CODE_ENTRYPOINT": "claude-desktop",
            "CLAUDE_CODE_MESSAGING_SOCKET": "/tmp/cc-socks/1.sock",
            "TERM_PROGRAM": "ghostty",
            "TMUX_PANE": "%3",
        ]
        let start = #"{"session_id":"c2","cwd":"/p","hook_event_name":"SessionStart"}"#

        _ = try await HookScript.run(["event", "codex"], stdin: start, home: app.home, env: env)

        let session = try #require(await app.store.sessions["c2"])
        #expect(session.focus == FocusTarget(termProgram: "ghostty", tmuxPane: "%3"))
    }

    @Test(arguments: [ApprovalDecision.allow, .deny, .denyWithNote("run the tests first")])
    func codexGetsTheDecisionShapeItParses(decision: ApprovalDecision) async throws {
        let app = try CodexHarness()
        defer { app.cleanUp() }

        let (pending, result) = try await app.approve(decision)

        #expect(pending.toolName == "Bash")
        #expect(pending.summary == "make clean")
        #expect(await app.store.sessions["019b2c4e"]?.phase == .waitingForApproval)
        #expect(await app.store.sessions["019b2c4e"]?.agent == .codex)
        #expect(result.status == 0)
        #expect(result.stdout == String(decoding: HookServer.hookResponse(for: decision),
                                        as: UTF8.self) + "\n")
    }

    /// Codex fails closed on `updatedPermissions`, so Allow in repo must stay a plain allow
    /// even when the payload carries Claude-style suggestions.
    @Test func allowInRepoNeverSendsUpdatedPermissionsToCodex() async throws {
        let app = try CodexHarness()
        defer { app.cleanUp() }
        let payload = CodexEventTests.permissionRequest.replacingOccurrences(
            of: #""tool_name""#,
            with: #""permission_suggestions":[{"type":"addRules","behavior":"allow","#
                + #""destination":"localSettings","rules":[{"toolName":"Bash","#
                + #""ruleContent":"make clean"}]}],"tool_name""#)

        let (pending, result) = try await app.approve(.allowInRepo, payload: payload)

        #expect(pending.repoRule == nil)
        #expect(!result.stdout.contains("updatedPermissions"))
        #expect(result.stdout.contains(#""behavior":"allow""#))
    }

    @Test func aClosedAppLeavesTheDecisionToCodex() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cdx-" + UUID().uuidString.prefix(8))
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = try HookScript.home(
            linkingTo: directory.appendingPathComponent("gone.sock").path, in: directory)

        let result = try await HookScript.run(
            ["approval", "codex"], stdin: CodexEventTests.permissionRequest, home: home)

        #expect(result == HookScript.Result(status: 0, stdout: "{}\n"))
    }

    @Test(arguments: [["event", "grok"], ["event", "codex", "x"]])
    func anUnknownAgentWordIsAUsageError(arguments: [String]) async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cdx-" + UUID().uuidString.prefix(8))
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = try HookScript.home(
            linkingTo: directory.appendingPathComponent("gone.sock").path, in: directory)

        let result = try await HookScript.run(arguments, stdin: "{}", home: home)

        #expect(result.status == 1)
    }
}
