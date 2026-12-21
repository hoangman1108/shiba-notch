import Foundation
import Testing

@testable import NotchCore

@Suite struct ChatModeArgumentTests {
    private let project = URL(fileURLWithPath: "/Users/me/code/app")

    private func claude(_ mode: ChatMode, notes: String? = nil) -> [String] {
        ChatCommand.claudeArguments(
            sessionID: "s1", resume: false, model: nil, mode: mode, directory: project,
            projectNotes: notes)
    }

    private func value(after flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).map { arguments[$0 + 1] }
    }

    @Test func aChatFileFromBeforeModesOpensAsAPlainChat() throws {
        let json = #"""
            {"id":"6F1C1B8E-5E0A-4C1B-9C1A-1D2E3F405060","agent":"claude","sessionID":"s",
             "sessionStarted":true,"createdAt":0,"updatedAt":0,"messages":[]}
            """#
        let chat = try JSONDecoder().decode(Chat.self, from: Data(json.utf8))
        #expect(chat.effectiveMode == .chat)
        #expect(chat.project == nil)
    }

    @Test func aPlainChatKeepsNoProjectEvenWhenOneIsPassed() {
        let chat = Chat(agent: .claude, model: nil, mode: .chat, project: project, createdAt: .now)
        #expect(chat.projectPath == nil)
    }

    @Test func askReadsTheProjectOnlyWithNoSettingsOrHooks() {
        let arguments = claude(.ask)
        #expect(value(after: "--tools", in: arguments) == "Read,Grep,Glob")
        #expect(arguments.contains("--restricted"))
        #expect(value(after: "--add-dir", in: arguments) == project.path)
        #expect(value(after: "--permission-mode", in: arguments) == "manual")
        #expect(value(after: "--permission-prompts", in: arguments) == "none")
        #expect(arguments.contains("--strict-mcp-config"))
        #expect(!arguments.contains("--include-hook-events"))
        #expect(!arguments.contains("--setting-sources"))
    }

    @Test func codeRunsTheUsersSetupAndAlwaysAsks() {
        let arguments = claude(.code)
        #expect(value(after: "--setting-sources", in: arguments) == "user,project,local")
        #expect(value(after: "--permission-mode", in: arguments) == "manual")
        #expect(arguments.contains("--include-hook-events"))
        #expect(!arguments.contains("--tools"))
        #expect(!arguments.contains("--restricted"))
        #expect(!arguments.contains("--append-system-prompt"))
    }

    @Test func aPlainChatStillHasNoTools() {
        let arguments = claude(.chat)
        #expect(value(after: "--tools", in: arguments) == "")
        #expect(value(after: "--setting-sources", in: arguments) == "")
    }

    @Test func projectNotesJoinTheOneSystemPrompt() {
        let ask = claude(.ask, notes: "Use tabs.")
        #expect(ask.filter { $0 == "--append-system-prompt" }.count == 1)
        let prompt = value(after: "--append-system-prompt", in: ask) ?? ""
        #expect(prompt.hasPrefix(ChatCommand.askSystemPrompt))
        #expect(prompt.hasSuffix("Use tabs."))
        let code = claude(.code, notes: "Use tabs.")
        #expect(value(after: "--append-system-prompt", in: code)?.hasSuffix("Use tabs.") == true)
    }

    @Test func codexAskKeepsTheShellUnderTheReadOnlySandbox() {
        let arguments = ChatCommand.codexArguments(
            threadID: nil, model: nil, mode: .ask, directory: project)
        let joined = arguments.joined(separator: " ")
        #expect(joined.contains("-s read-only"))
        #expect(joined.contains("-C \(project.path)"))
        #expect(joined.contains("-c skills.include_instructions=false"))
        #expect(!arguments.contains("shell_tool"))
        let chat = ChatCommand.codexArguments(
            threadID: nil, model: nil, mode: .chat, directory: project)
        #expect(chat.contains("shell_tool"))
    }

    @Test func codeIsClaudeOnly() {
        #expect(ChatMode.code.isAvailable(for: .claude))
        #expect(!ChatMode.code.isAvailable(for: .codex))
        #expect(ChatMode.ask.isAvailable(for: .codex))
    }

    @Test func theChildDropsTheHostSessionButKeepsProviderSettings() {
        let base = [
            "CLAUDE_CODE_SESSION_ID": "host", "CLAUDE_CODE_ENTRYPOINT": "sdk",
            "CLAUDE_CODE_MESSAGING_SOCKET": "/tmp/s", "CLAUDE_CODE_USE_BEDROCK": "1",
            "PATH": "/bin", "__CFBundleIdentifier": "dev.shiba.notch",
        ]
        let ask = ChatCommand.environment(base, mode: .ask)
        #expect(ask["__CFBundleIdentifier"] == nil)
        #expect(ask["CLAUDE_CODE_SESSION_ID"] == nil)
        #expect(ask["CLAUDE_CODE_ENTRYPOINT"] == nil)
        #expect(ask["CLAUDE_CODE_MESSAGING_SOCKET"] == nil)
        #expect(ask["CLAUDE_CODE_USE_BEDROCK"] == "1")
        #expect(ask["CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"] == "1")
        let code = ChatCommand.environment(base, mode: .code)
        #expect(code["CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"] == nil)
    }

    @Test func terminalResumesFromTheProject() {
        var chat = Chat(agent: .claude, model: nil, mode: .ask, project: project, createdAt: .now)
        chat.sessionStarted = true
        let command = ChatCommand.terminalCommand(for: chat, directory: project) ?? ""
        #expect(command.hasPrefix("cd '/Users/me/code/app' && claude --resume "))
    }
}

@Suite struct ChatProjectNotesTests {
    private func folder(_ files: [String: String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, text) in files {
            try text.write(to: url.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return url
    }

    @Test func readsAgentsMarkdown() throws {
        let url = try folder(["AGENTS.md": "  Run swift test.\n"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ChatCommand.projectNotes(in: url) == "Run swift test.")
    }

    @Test func skipsNotesClaudeMarkdownAlreadyImports() throws {
        let url = try folder(["AGENTS.md": "Rules", "CLAUDE.md": "@AGENTS.md\n"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ChatCommand.projectNotes(in: url) == nil)
    }

    @Test func noFileOrAnEmptyOneGivesNoNotes() throws {
        let url = try folder(["AGENTS.md": " \n"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ChatCommand.projectNotes(in: url) == nil)
        #expect(ChatCommand.projectNotes(in: url.appendingPathComponent("missing")) == nil)
    }

    @Test func longNotesAreCutToTheLimitEvenMidCharacter() throws {
        let long = String(repeating: "é", count: ChatCommand.agentsNotesLimit)
        let url = try folder(["AGENTS.md": long])
        defer { try? FileManager.default.removeItem(at: url) }
        let notes = try #require(ChatCommand.projectNotes(in: url))
        #expect(notes.utf8.count <= ChatCommand.agentsNotesLimit)
        #expect(notes.hasPrefix("éé"))
    }
}

@Suite struct ChatApprovalParsingTests {
    private func parse(_ line: String) -> [ChatStreamEvent] {
        ChatStreamParser.parse(line, agent: .claude, model: nil)
    }

    @Test func aPermissionHookIsAWaitingApproval() {
        let started = #"{"type":"system","subtype":"hook_started","hook_id":"h","#
            + #""hook_name":"PermissionRequest:Bash","hook_event":"PermissionRequest"}"#
        let answered = #"{"type":"system","subtype":"hook_response","hook_id":"h","#
            + #""hook_name":"PermissionRequest:Bash","hook_event":"PermissionRequest"}"#
        #expect(parse(started) == [.approvalRequested("Bash")])
        #expect(parse(answered) == [.approvalAnswered])
    }

    @Test func otherHooksAreNotShown() {
        let line = #"{"type":"system","subtype":"hook_started","hook_id":"h","#
            + #""hook_name":"SessionStart:startup","hook_event":"SessionStart"}"#
        #expect(parse(line).isEmpty)
    }
}
