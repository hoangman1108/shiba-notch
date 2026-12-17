import Foundation
import Testing

@testable import NotchCore

/// Lines are trimmed copies of real Claude Code 2.1.301 and codex-cli 0.141.0 output from the
/// spike (docs/spike-chat.md).
@Suite struct ChatStreamParserTests {
    private func claude(_ line: String, model: String? = nil) -> [ChatStreamEvent] {
        ChatStreamParser.parse(line, agent: .claude, model: model)
    }

    private func codex(_ line: String, model: String? = nil) -> [ChatStreamEvent] {
        ChatStreamParser.parse(line, agent: .codex, model: model)
    }

    @Test func claudeInitGivesTheSession() {
        let line = #"{"type":"system","subtype":"init","session_id":"25dc0e9a","tools":[]}"#
        #expect(claude(line) == [.session("25dc0e9a")])
    }

    @Test func claudeTextDeltasStream() {
        let line =
            #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"#
            + #""delta":{"type":"text_delta","text":"ello there"}},"session_id":"25dc0e9a"}"#
        #expect(claude(line) == [.textDelta("ello there")])
    }

    @Test func claudeKeepsOnlyTheToolNameFromThinkingToolInputAndRepeatedText() {
        let lines = [
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":"#
                + #"{"type":"thinking_delta","thinking":""}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":"#
                + #"{"type":"input_json_delta","partial_json":"{\"comma"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","content_block":"#
                + #"{"type":"tool_use","name":"Bash"}}}"#,
            #"{"type":"assistant","error":null,"message":{"content":"#
                + #"[{"type":"text","text":"hello there"}]}}"#,
            #"{"type":"result","subtype":"success","is_error":false,"result":"hello there"}"#,
            #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed"}}"#,
        ]
        #expect(lines.flatMap { claude($0) } == [.toolStart("Bash")])
    }

    @Test func claudeTextBlockStartIsMarked() {
        let line =
            #"{"type":"stream_event","event":{"type":"content_block_start","index":1,"#
            + #""content_block":{"type":"text","text":""}}}"#
        #expect(claude(line) == [.blockStart])
    }

    @Test func claudeNotLoggedIn() {
        let line =
            #"{"type":"assistant","error":"authentication_failed","message":{"content":"#
            + #"[{"type":"text","text":"Not logged in · Please run /login"}]}}"#
        #expect(claude(line) == [.failure(.notLoggedIn(.claude))])
    }

    @Test func claudeUnknownModelNamesTheModel() {
        let line =
            #"{"type":"assistant","error":"model_not_found","message":{"content":"#
            + #"[{"type":"text","text":"There's an issue with the selected model"}]}}"#
        #expect(claude(line, model: "opus") == [.failure(.modelUnavailable("opus"))])
    }

    @Test func claudeRateLimitAndUnknownCodes() {
        #expect(
            ChatStreamParser.claudeFailure(code: "rate_limit", text: "", model: nil)
                == .rateLimited(.claude))
        #expect(
            ChatStreamParser.claudeFailure(code: "billing_error", text: "Pay up", model: nil)
                == .other("Pay up"))
    }

    @Test func claudeResultErrorEvenWhenSubtypeSaysSuccess() {
        let line =
            #"{"type":"result","subtype":"success","is_error":true,"#
            + #""result":"Not logged in · Please run /login"}"#
        #expect(claude(line) == [.failure(.other("Not logged in · Please run /login"))])
    }

    @Test func codexThreadAndMessages() {
        #expect(
            codex(#"{"type":"thread.started","thread_id":"01a28554"}"#) == [.session("01a28554")])
        let message =
            #"{"type":"item.completed","item":{"id":"item_3","type":"agent_message","#
            + #""text":"Repo contains docs."}}"#
        #expect(codex(message) == [.message("Repo contains docs.")])
        let notice =
            #"{"type":"item.completed","item":{"id":"item_0","type":"error","#
            + #""message":"Skill descriptions were shortened"}}"#
        #expect(codex(notice).isEmpty)
    }

    @Test func codexSignedOut() {
        let line =
            #"{"type":"turn.failed","error":{"message":"Your access token could not be "#
            + #"refreshed. Please log out and sign in again."}}"#
        #expect(codex(line) == [.failure(.notLoggedIn(.codex))])
    }

    @Test func codexErrorLineIsOnlyAWarning() {
        let line = #"{"type":"error","message":"Reconnecting... 1/5"}"#
        #expect(codex(line) == [.warning(.other("Reconnecting... 1/5"))])
    }

    @Test func statusCodesMatchOnlyAsWholeNumbers() {
        #expect(
            ChatStreamParser.codexFailure(text: "500 internal error req_4013ab", model: nil)
                == .other("500 internal error req_4013ab"))
        #expect(
            ChatStreamParser.codexFailure(text: "unexpected status 401", model: nil)
                == .notLoggedIn(.codex))
        #expect(
            ChatStreamParser.codexFailure(text: "status 429 Too Many Requests", model: nil)
                == .rateLimited(.codex))
    }

    @Test func codexRateLimitModelAndOther() {
        #expect(
            ChatStreamParser.codexFailure(text: "You've hit your usage limit.", model: nil)
                == .rateLimited(.codex))
        #expect(
            ChatStreamParser.codexFailure(text: "model gpt-x does not exist", model: "gpt-x")
                == .modelUnavailable("gpt-x"))
        #expect(
            ChatStreamParser.codexFailure(text: "stream disconnected", model: nil)
                == .other("stream disconnected"))
    }

    @Test func garbageLinesYieldNothing() {
        #expect(claude("WARNING: proceeding").isEmpty)
        #expect(codex("").isEmpty)
        #expect(claude("[1,2]").isEmpty)
    }
}

@Suite struct ChatCommandTests {
    @Test func claudeStartsWithoutToolsHooksOrMCP() {
        let arguments = ChatCommand.claudeArguments(sessionID: "s1", resume: false, model: nil)
        #expect(
            arguments.starts(with: [
                "-p", "--input-format", "stream-json", "--output-format", "stream-json",
            ]))
        #expect(arguments.contains("--session-id"))
        #expect(!arguments.contains("--resume"))
        #expect(!arguments.contains("--model"))
        for pair in [
            ["--tools", ""], ["--setting-sources", ""], ["--permission-prompts", "none"],
        ] {
            let index = arguments.firstIndex(of: pair[0])
            #expect(index.map { arguments[$0 + 1] } == pair[1])
        }
        #expect(arguments.contains("--strict-mcp-config"))
    }

    @Test func claudeResumeAndModel() {
        let arguments = ChatCommand.claudeArguments(sessionID: "s1", resume: true, model: "opus")
        #expect(arguments.contains("--resume"))
        #expect(!arguments.contains("--session-id"))
        #expect(arguments.suffix(2) == ["--model", "opus"])
    }

    @Test func codexReadOnlyWithoutShellAndPromptOnStdin() {
        let workspace = URL(fileURLWithPath: "/tmp/chat ws")
        let first = ChatCommand.codexArguments(threadID: nil, model: nil, directory: workspace)
        #expect(first.first == "exec")
        #expect(first.last == "-")
        #expect(!first.contains("resume"))
        #expect(first.contains("--ignore-user-config"))
        #expect(first.joined(separator: " ").contains("-s read-only"))
        #expect(first.joined(separator: " ").contains("--disable shell_tool"))

        let next = ChatCommand.codexArguments(
            threadID: "t1", model: "gpt-5.5", directory: workspace)
        #expect(next.suffix(5) == ["-m", "gpt-5.5", "resume", "t1", "-"])
    }

    @Test func terminalCommandQuotesTheFolderAndNeedsAStartedSession() {
        var chat = Chat(agent: .claude, model: nil, createdAt: .now)
        let workspace = URL(
            fileURLWithPath: "/Users/me/Library/Application Support/X/chat-workspace")
        #expect(ChatCommand.terminalCommand(for: chat, directory: workspace) == nil)
        chat.sessionStarted = true
        let sessionID = chat.sessionID ?? ""
        #expect(
            ChatCommand.terminalCommand(for: chat, directory: workspace)
                == "cd '/Users/me/Library/Application Support/X/chat-workspace' && "
                + "claude --resume '\(sessionID)'")
    }

    @Test func desktopHandoffNeedsAStartedClaudeSession() {
        let project = URL(fileURLWithPath: "/Users/me/my app")
        var chat = Chat(agent: .claude, model: nil, createdAt: .now)
        #expect(ChatCommand.desktopHandoff(for: chat, directory: project, claude: "c") == nil)
        chat.sessionStarted = true
        let sessionID = chat.sessionID ?? ""
        let launch =
            ChatCommand.desktopHandoff(for: chat, directory: project, claude: "/bin/claude") ?? []
        #expect(launch.prefix(5) == ["/usr/bin/script", "-q", "/dev/null", "/bin/sh", "-c"])
        #expect(
            launch.last?.hasSuffix(
                "cd '/Users/me/my app' && exec '/bin/claude' --desktop --resume '\(sessionID)'")
                == true)

        var codex = Chat(agent: .codex, model: nil, createdAt: .now)
        codex.sessionStarted = true
        codex.sessionID = "thread"
        #expect(ChatCommand.desktopHandoff(for: codex, directory: project, claude: "c") == nil)
    }

    @Test func desktopHandoffFindsToolsBesideTheCLI() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("handoff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let interpreter = folder.appendingPathComponent("fakenode")
        let claude = folder.appendingPathComponent("claude")
        try "#!/bin/sh\necho \"ran $2 $3 ${CLAUDECODE:-clean}\"\n"
            .write(to: interpreter, atomically: true, encoding: .utf8)
        try "#!/usr/bin/env fakenode\n".write(to: claude, atomically: true, encoding: .utf8)
        for file in [interpreter, claude] {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        var chat = Chat(agent: .claude, model: nil, createdAt: .now)
        chat.sessionStarted = true
        let launch = try #require(
            ChatCommand.desktopHandoff(for: chat, directory: folder, claude: claude.path))

        setenv("CLAUDECODE", "1", 1)
        defer { unsetenv("CLAUDECODE") }
        let output = try await ProcessRunner().run(launch[0], Array(launch.dropFirst()))
        #expect(
            ChatCommand.desktopHandoffMessage(output)
                == "ran --desktop --resume clean")
    }

    @Test func desktopHandoffMessageDropsTerminalCodes() {
        let printed = "^D\u{8}\u{8}\u{4}\u{1B}[0m\u{1B}[31mNo session found with ID x.\u{1B}[0m\r\n\u{1B}[?25h"
        #expect(
            ChatCommand.desktopHandoffMessage(Data(printed.utf8)) == "No session found with ID x.")
        #expect(
            ChatCommand.desktopHandoffMessage(Data("\u{1B}[0m\n".utf8))
                == "Claude Desktop couldn't open this chat.")
    }

    @Test func shellQuoteEscapesSingleQuotes() {
        #expect(ChatCommand.shellQuote("it's") == #"'it'\''s'"#)
    }
}

@Suite struct ChatModelCatalogTests {
    private func write(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-catalog-\(UUID().uuidString)")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func codexDefaultReadsOnlyTheTopLevelModel() throws {
        let top = try write("model = \"gpt-5.5\"\nmodel_reasoning_effort = \"medium\"\n")
        let nested = try write("[profiles.fast]\nmodel = \"gpt-mini\"\n")
        let commented = try write("model = \"gpt-5.5\"  # my default\n")
        let single = try write("model = 'gpt-mini'\n")
        defer { [commented, single].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(ChatModelCatalog.codexDefaultModel(configFile: commented) == "gpt-5.5")
        #expect(ChatModelCatalog.codexDefaultModel(configFile: single) == "gpt-mini")
        let missing = URL(fileURLWithPath: "/nonexistent/config.toml")
        defer { [top, nested].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(ChatModelCatalog.codexDefaultModel(configFile: top) == "gpt-5.5")
        #expect(ChatModelCatalog.codexDefaultModel(configFile: nested) == nil)
        #expect(ChatModelCatalog.codexDefaultModel(configFile: missing) == nil)
    }

    @Test func codexModelsAreTheListedOnes() throws {
        let cache = try write(
            #"""
            {"models":[{"slug":"gpt-a","display_name":"GPT-A","visibility":"list"},
            {"slug":"hidden","display_name":"Hidden","visibility":"hide"},
            {"slug":"gpt-b","visibility":"list"}]}
            """#)
        defer { try? FileManager.default.removeItem(at: cache) }
        #expect(
            ChatModelCatalog.codex(cacheFile: cache)
                == [
                    ChatModelOption(id: "gpt-a", label: "GPT-A"),
                    ChatModelOption(id: "gpt-b", label: "gpt-b"),
                ])
        #expect(ChatModelCatalog.codex(cacheFile: URL(fileURLWithPath: "/nonexistent")).isEmpty)
    }
}

@Suite struct ChatStoreTests {
    @Test func savesLoadsNewestFirstSkipsBadFilesAndDeletes() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChatStore(directory: folder)
        var old = Chat(agent: .claude, model: "opus", createdAt: Date(timeIntervalSince1970: 100))
        old.messages = [ChatMessage(role: .user, text: "first", at: old.createdAt)]
        let new = Chat(agent: .codex, model: nil, createdAt: Date(timeIntervalSince1970: 200))
        try store.save(old)
        try store.save(new)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("broken.json"))

        let loaded = store.loadAll()
        #expect(loaded.chats.map(\.id) == [new.id, old.id])
        #expect(loaded.chats.last?.messages.first?.text == "first")
        #expect(loaded.chats.last?.model == "opus")
        #expect(loaded.unreadable.map(\.lastPathComponent) == ["broken.json"])

        try store.delete(old.id)
        try store.delete(old.id)
        #expect(store.loadAll().chats.map(\.id) == [new.id])
    }

    @Test func titleIsTheFirstLineOfTheFirstMessage() {
        var chat = Chat(agent: .claude, model: nil, createdAt: .now)
        #expect(chat.title == "New chat")
        chat.messages = [ChatMessage(role: .user, text: "  Why is the sky blue?\nmore", at: .now)]
        #expect(chat.title == "Why is the sky blue?")
        chat.messages = [
            ChatMessage(role: .user, text: String(repeating: "a", count: 80), at: .now)
        ]
        #expect(chat.title.count == 60)
        #expect(chat.title.hasSuffix("…"))
    }
}
