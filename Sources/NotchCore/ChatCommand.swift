import Foundation

/// Argument lists for one chat message. Every launch strips tools, MCP servers, hooks and user
/// settings, so a quick question can never edit files or run commands (docs/spike-chat.md).
/// The prompt goes on stdin, so a prompt that starts with "-" is never read as a flag: for
/// Claude as one stream-json message (which can carry files), for Codex as plain text.
public enum ChatCommand {
    static let claudeSystemPrompt =
        "You are answering a quick question in a chat window. "
        + "You have no tools: no shell, no file access, no web. Answer directly from what you know."

    public static func claudeArguments(
        sessionID: String, resume: Bool, model: String?
    ) -> [String] {
        var arguments = [
            "-p", "--input-format", "stream-json",
            "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            resume ? "--resume" : "--session-id", sessionID,
            "--tools", "", "--strict-mcp-config", "--setting-sources", "",
            "--permission-prompts", "none",
            "--append-system-prompt", claudeSystemPrompt,
        ]
        if let model { arguments += ["--model", model] }
        return arguments
    }

    /// Images go before `resume` in the `--image=` form: a bare `-i` takes several values and
    /// would read the trailing `-` as a second image.
    public static func codexArguments(
        threadID: String?, model: String?, workspace: URL, images: [URL] = []
    ) -> [String] {
        var arguments = [
            "exec", "--json", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules",
            "-s", "read-only", "--disable", "shell_tool", "--disable", "unified_exec",
            "-C", workspace.path,
        ]
        if let model { arguments += ["-m", model] }
        arguments += images.map { "--image=\($0.path)" }
        if let threadID { arguments += ["resume", threadID] }
        arguments.append("-")
        return arguments
    }

    /// The shell line Continue in Terminal runs: the interactive CLI resuming this chat, from
    /// the chat folder, because both CLIs file sessions by working directory.
    public static func terminalCommand(for chat: Chat, workspace: URL) -> String? {
        guard let sessionID = chat.sessionID, chat.sessionStarted else { return nil }
        let resume =
            switch chat.agent {
            case .claude: "claude --resume \(shellQuote(sessionID))"
            case .codex: "codex resume \(shellQuote(sessionID))"
            }
        return "cd \(shellQuote(workspace.path)) && \(resume)"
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
