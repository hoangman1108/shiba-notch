import Foundation

/// Argument lists and environment for one chat message, per mode (docs/spike-chat.md):
/// - Chat strips tools, MCP servers, hooks and user settings, in an empty folder.
/// - Ask keeps only Claude's Read, Grep and Glob, confined to the project, or Codex's
///   read-only sandbox; no hooks, so an Ask chat never shows up as an agent.
/// - Code is the user's normal Claude setup in the project, always asking before an edit or
///   command their rules don't allow; their hooks send that question to the notch.
/// The prompt goes on stdin, so a prompt that starts with "-" is never read as a flag: for
/// Claude as one stream-json message (which can carry files), for Codex as plain text.
public enum ChatCommand {
    static let chatSystemPrompt =
        "You are answering a quick question in a chat window. "
        + "You have no tools: no shell, no file access, no web. Answer directly from what you know."
    static let askSystemPrompt =
        "You are answering questions about the project in your working directory, in a chat "
        + "window. You can read and search its files but not change them or run commands."

    /// Claude doesn't load AGENTS.md itself; Ask and Code pass a project's AGENTS.md in the
    /// system prompt, up to this many bytes, unless its CLAUDE.md already imports it.
    static let agentsNotesLimit = 32 * 1024

    public static func claudeArguments(
        sessionID: String, resume: Bool, model: String?, mode: ChatMode = .chat,
        directory: URL? = nil, projectNotes: String? = nil
    ) -> [String] {
        var arguments = [
            "-p", "--input-format", "stream-json",
            "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            resume ? "--resume" : "--session-id", sessionID,
        ]
        switch mode {
        case .chat:
            arguments += [
                "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                "--permission-prompts", "none",
                "--append-system-prompt", chatSystemPrompt,
            ]
        case .ask:
            // --restricted ignores every settings file and refuses paths outside the folder.
            arguments += [
                "--tools", "Read,Grep,Glob", "--restricted",
                "--add-dir", directory?.path ?? ".", "--strict-mcp-config",
                "--permission-mode", "manual", "--permission-prompts", "none",
                "--append-system-prompt", systemPrompt(askSystemPrompt, notes: projectNotes),
            ]
        case .code:
            // manual overrides a defaultMode of auto in the user's settings, which would
            // approve edits without asking the notch.
            arguments += [
                "--setting-sources", "user,project,local",
                "--permission-mode", "manual", "--permission-prompts", "none",
                "--include-hook-events",
            ]
            if let projectNotes {
                arguments += ["--append-system-prompt", systemPrompt(nil, notes: projectNotes)]
            }
        }
        if let model { arguments += ["--model", model] }
        return arguments
    }

    private static func systemPrompt(_ base: String?, notes: String?) -> String {
        guard let notes else { return base ?? "" }
        let section = "The project's AGENTS.md says:\n\n" + notes
        return base.map { $0 + "\n\n" + section } ?? section
    }

    /// The project's AGENTS.md for Claude, or nil when there is none, it is empty, or the
    /// project's CLAUDE.md already pulls it in with `@AGENTS.md`. Reads files.
    public static func projectNotes(in project: URL) -> String? {
        let claude = head(of: project.appendingPathComponent("CLAUDE.md"))
        if let claude, String(decoding: claude, as: UTF8.self).contains("@AGENTS.md") {
            return nil
        }
        guard let data = head(of: project.appendingPathComponent("AGENTS.md")) else { return nil }
        // A cut can split a character; decoding replaces that one with U+FFFD.
        let text = String(decoding: data.prefix(agentsNotesLimit), as: UTF8.self)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func head(of file: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: agentsNotesLimit)
    }

    /// Images go before `resume` in the `--image=` form: a bare `-i` takes several values and
    /// would read the trailing `-` as a second image. Ask keeps the shell, under a sandbox
    /// that blocks every write, so Codex can read with cat and rg.
    public static func codexArguments(
        threadID: String?, model: String?, mode: ChatMode = .chat, directory: URL,
        images: [URL] = []
    ) -> [String] {
        var arguments = [
            "exec", "--json", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules",
            "-s", "read-only",
        ]
        switch mode {
        case .chat, .code:
            arguments += ["--disable", "shell_tool", "--disable", "unified_exec"]
        case .ask:
            arguments += ["-c", "skills.include_instructions=false"]
        }
        arguments += ["-C", directory.path]
        if let model { arguments += ["-m", model] }
        arguments += images.map { "--image=\($0.path)" }
        if let threadID { arguments += ["resume", threadID] }
        arguments.append("-")
        return arguments
    }

    /// Variables that tie a process to ShibaNotch itself (its bundle id) or to the Claude
    /// session that launched it (a dev run from inside one). Passed on, they would make a chat's hooks focus the notch, or
    /// focus or reply to that session instead of the chat. Provider settings such as Bedrock stay.
    static let hostSessionVariables: Set<String> = [
        "CLAUDECODE", "CLAUDE_PID", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SESSION_ID",
        "CLAUDE_CODE_HOST_SESSION_ID", "CLAUDE_CODE_CHILD_SESSION", "CLAUDE_CODE_CHILD_NOTES_DIR",
        "CLAUDE_CODE_MESSAGING_SOCKET", "CLAUDE_CODE_MESSAGING_TOKEN",
        "CLAUDE_CODE_SESSION_ATTENDED", "__CFBundleIdentifier",
    ]

    public static func environment(_ base: [String: String], mode: ChatMode) -> [String: String] {
        var environment = base.filter { !hostSessionVariables.contains($0.key) }
        // With --add-dir, this loads the project's CLAUDE.md, which --restricted would skip.
        if mode == .ask { environment["CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"] = "1" }
        return environment
    }

    /// `environment`, with a PATH for the CLI, which may itself call `node` or other tools from
    /// the folder it lives in.
    static func cliEnvironment(
        _ base: [String: String], executable: String, mode: ChatMode
    ) -> [String: String] {
        var environment = environment(base, mode: mode)
        let folder = (executable as NSString).deletingLastPathComponent
        let inherited = environment["PATH"].map { ":" + $0 } ?? ""
        environment["PATH"] = folder + ":" + ChatExecutableLocator.searchPath + inherited
        return environment
    }

    /// The shell line Continue in Terminal runs: the interactive CLI resuming this chat, from
    /// the folder the chat runs in, because both CLIs file sessions by working directory.
    public static func terminalCommand(for chat: Chat, directory: URL) -> String? {
        guard let sessionID = chat.sessionID, chat.sessionStarted else { return nil }
        let resume =
            switch chat.agent {
            case .claude: "claude --resume \(shellQuote(sessionID))"
            case .codex: "codex resume \(shellQuote(sessionID))"
            }
        return "cd \(shellQuote(directory.path)) && \(resume)"
    }

    /// `script` and its arguments for Open in Claude Desktop: `claude --desktop --resume`, which
    /// refuses to run unless stdin and stdout are a terminal, so `script` gives it a pseudo-tty
    /// instead of a Terminal window. Claude only; Codex has no desktop handoff. Like a chat run,
    /// the CLI's own folder leads PATH (an npm install needs its `node`) and the launching
    /// session's variables are dropped.
    public static func desktopHandoff(for chat: Chat, directory: URL, claude: String) -> [String]? {
        guard chat.agent == .claude, let sessionID = chat.sessionID, chat.sessionStarted else {
            return nil
        }
        let folder = (claude as NSString).deletingLastPathComponent
        let line =
            "unset \(hostSessionVariables.sorted().joined(separator: " ")); "
            + "PATH=\(shellQuote(folder)):\"$PATH\"; export PATH; "
            + "cd \(shellQuote(directory.path)) && "
            + "exec \(shellQuote(claude)) --desktop --resume \(shellQuote(sessionID))"
        return ["/usr/bin/script", "-q", "/dev/null", "/bin/sh", "-c", line]
    }

    /// What `claude --desktop` printed through the pseudo-tty, without its colour codes and the
    /// `^D` and backspaces the tty echoes when `script` reads the end of its stdin, for the
    /// notice when the handoff fails.
    public static func desktopHandoffMessage(_ output: Data) -> String {
        let visible = String(decoding: output, as: UTF8.self)
            .replacingOccurrences(
                of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^D", with: "")
            .unicodeScalars.filter { $0 == "\n" || $0.properties.generalCategory != .control }
        let text = String(String.UnicodeScalarView(visible))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Claude Desktop couldn't open this chat." : text
    }

    static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Models offered after Default. Claude takes aliases for the newest of each family; Codex
/// lists what this account can use in `models_cache.json`.
public enum ChatModelCatalog {
    public static let claude: [ChatModelOption] = [
        ChatModelOption(id: "fable", label: "Fable"),
        ChatModelOption(id: "opus", label: "Opus"),
        ChatModelOption(id: "sonnet", label: "Sonnet"),
        ChatModelOption(id: "haiku", label: "Haiku"),
    ]

    public static func codex(cacheFile: URL = codexHome.appendingPathComponent("models_cache.json"))
        -> [ChatModelOption]
    {
        guard let data = try? Data(contentsOf: cacheFile),
            let cache = try? JSONDecoder().decode(CodexModelCache.self, from: data)
        else { return [] }
        return cache.models.compactMap { entry in
            guard entry.visibility == "list" else { return nil }
            return ChatModelOption(id: entry.slug, label: entry.displayName ?? entry.slug)
        }
    }

    /// `--ignore-user-config` drops the user's `model = "…"`, so Default reads it here and
    /// passes it on. Only the top-level key counts, not one inside a `[profile]` table.
    public static func codexDefaultModel(
        configFile: URL = codexHome.appendingPathComponent("config.toml")
    ) -> String? {
        guard let text = try? String(contentsOf: configFile, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { return nil }
            guard trimmed.hasPrefix("model"), let equals = trimmed.firstIndex(of: "=") else {
                continue
            }
            let key = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
            guard key == "model" else { continue }
            let value = trimmed[trimmed.index(after: equals)...]
                .trimmingCharacters(in: .whitespaces)
            return quotedString(at: value)
        }
        return nil
    }

    /// The TOML string a value starts with, in double or single quotes; a comment after it is
    /// ignored. Escapes are not unfolded: model names have none.
    private static func quotedString(at value: String) -> String? {
        guard let quote = value.first, quote == "\"" || quote == "'" else { return nil }
        let rest = value.dropFirst()
        guard let close = rest.firstIndex(of: quote) else { return nil }
        let name = String(rest[..<close])
        return name.isEmpty ? nil : name
    }

    public static var codexHome: URL {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
    }
}

private struct CodexModelCache: Decodable {
    struct Entry: Decodable {
        let slug: String
        let displayName: String?
        let visibility: String?

        enum CodingKeys: String, CodingKey {
            case slug
            case displayName = "display_name"
            case visibility
        }
    }

    let models: [Entry]
}
