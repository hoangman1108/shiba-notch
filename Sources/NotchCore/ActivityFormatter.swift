import Foundation

/// A short "what is it doing now" label for a session row, built from a PreToolUse event.
/// It names the file, host or command head only: never file contents or command output.
public enum ActivityFormatter {
    static let detailLimit = 40
    static let labelLimit = 60
    /// The ChatGPT desktop app's Computer Use runner: `code` is a script, `title` its summary.
    static let codexDesktopScriptTool = "mcp__cua_repl__js"

    public static func label(toolName: String, toolInput: JSONValue?) -> String {
        let text: String
        switch toolName {
        case "Bash":
            text = detail("Running", commandHead(toolInput), fallback: "a command")
        case "Read":
            text = detail("Reading", fileName(toolInput?["file_path"]), fallback: "a file")
        case "Edit", "MultiEdit":
            text = detail("Editing", fileName(toolInput?["file_path"]), fallback: "a file")
        case "Write":
            text = detail("Writing", fileName(toolInput?["file_path"]), fallback: "a file")
        case CodexPatch.toolName:
            text = detail("Editing", CodexPatch.summary(of: toolInput), fallback: "files")
        case "NotebookEdit":
            text = detail("Editing", fileName(toolInput?["notebook_path"]), fallback: "a notebook")
        case "Grep", "Glob":
            text = detail("Searching", clipped(toolInput?["pattern"]), fallback: "files")
        case "WebSearch":
            text = detail("Searching", clipped(toolInput?["query"]), fallback: "the web")
        case "WebFetch":
            text = detail("Fetching", host(toolInput), fallback: "a page")
        case "Task", "Agent":
            text = "Running a subagent"
        case "TodoWrite":
            text = "Updating todos"
        case codexDesktopScriptTool:
            text = ApprovalFormatter.nonEmptyString(toolInput?["title"])
                .map(TextClip.collapseWhitespace) ?? "Running code"
        default:
            text = otherTool(toolName)
        }
        return TextClip.truncate(text, limit: labelLimit)
    }

    private static func otherTool(_ toolName: String) -> String {
        guard let parts = ApprovalFormatter.mcpParts(toolName) else { return "Using \(toolName)" }
        return String(parts.tool)
    }

    private static func detail(_ verb: String, _ value: String?, fallback: String) -> String {
        "\(verb) \(value ?? fallback)"
    }

    private static func clipped(_ value: JSONValue?) -> String? {
        guard let text = ApprovalFormatter.nonEmptyString(value) else { return nil }
        return TextClip.truncate(TextClip.collapseWhitespace(text), limit: detailLimit)
    }

    private static func commandHead(_ input: JSONValue?) -> String? {
        guard let command = ApprovalFormatter.nonEmptyString(input?["command"]),
              let firstLine = command.split(whereSeparator: \.isNewline).first
        else { return nil }
        let line = TextClip.collapseWhitespace(String(firstLine))
        return line.isEmpty ? nil : TextClip.truncate(line, limit: detailLimit)
    }

    private static func fileName(_ value: JSONValue?) -> String? {
        guard let path = ApprovalFormatter.nonEmptyString(value) else { return nil }
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }

    /// Host only: a path or query string can carry tokens.
    private static func host(_ input: JSONValue?) -> String? {
        guard let raw = ApprovalFormatter.nonEmptyString(input?["url"]),
              let host = URLComponents(string: raw)?.host, !host.isEmpty
        else { return nil }
        return host
    }
}
