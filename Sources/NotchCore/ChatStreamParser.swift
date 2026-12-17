import Foundation

public enum ChatStreamEvent: Equatable, Sendable {
    /// The CLI's session id (Claude `init`, Codex `thread.started`).
    case session(String)
    /// A new text block began; separates the text of several assistant messages in one turn.
    case blockStart
    case textDelta(String)
    /// A whole message (Codex sends no token deltas).
    case message(String)
    case failure(ChatFailure)
    /// An error line that is fatal only if the run then fails (Codex can retry and finish).
    case warning(ChatFailure)
}

/// Turns one stdout line into events. Lines that do not parse, and event types the tab does
/// not show (thinking, tool attempts, hooks, rate-limit status), yield nothing.
public enum ChatStreamParser {
    public static func parse(_ line: String, agent: ChatAgent, model: String?) -> [ChatStreamEvent]
    {
        guard let data = line.data(using: .utf8),
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return [] }
        switch agent {
        case .claude: return claude(object, model: model)
        case .codex: return codex(object, model: model)
        }
    }

    // Text comes from deltas only: with --include-partial-messages the full `assistant` line
    // repeats it, and `result.result` holds only the last message of the turn.
    private static func claude(_ object: [String: Any], model: String?) -> [ChatStreamEvent] {
        switch object["type"] as? String {
        case "system":
            guard object["subtype"] as? String == "init",
                let id = object["session_id"] as? String
            else { return [] }
            return [.session(id)]
        case "stream_event":
            return claudeStreamEvent(object["event"] as? [String: Any] ?? [:])
        case "assistant":
            guard let code = object["error"] as? String else { return [] }
            let text = firstText(of: object["message"] as? [String: Any]) ?? code
            return [.failure(claudeFailure(code: code, text: text, model: model))]
        case "result":
            // `subtype` says "success" even on errors; `is_error` is the real flag.
            guard object["is_error"] as? Bool == true else { return [] }
            let text = (object["result"] as? String) ?? "Claude stopped with an error."
            return [.failure(.other(text))]
        default:
            return []
        }
    }

    private static func claudeStreamEvent(_ event: [String: Any]) -> [ChatStreamEvent] {
        switch event["type"] as? String {
        case "content_block_start":
            let block = event["content_block"] as? [String: Any]
            return block?["type"] as? String == "text" ? [.blockStart] : []
        case "content_block_delta":
            let delta = event["delta"] as? [String: Any]
            guard delta?["type"] as? String == "text_delta",
                let text = delta?["text"] as? String
            else { return [] }
            return [.textDelta(text)]
        default:
            return []
        }
    }

    static func claudeFailure(code: String, text: String, model: String?) -> ChatFailure {
        switch code {
        case "authentication_failed": .notLoggedIn(.claude)
        case "rate_limit": .rateLimited(.claude)
        case "model_not_found": .modelUnavailable(model ?? "this model")
        // A file the API refused; the CLI answers anyway and leaves `is_error` false.
        case "invalid_request": .fileRejected(.claude, detail: text)
        default: .other(text)
        }
    }

    private static func firstText(of message: [String: Any]?) -> String? {
        let content = message?["content"] as? [[String: Any]] ?? []
        return content.first { $0["type"] as? String == "text" }?["text"] as? String
    }

    private static func codex(_ object: [String: Any], model: String?) -> [ChatStreamEvent] {
        switch object["type"] as? String {
        case "thread.started":
            guard let id = object["thread_id"] as? String else { return [] }
            return [.session(id)]
        case "item.completed":
            let item = object["item"] as? [String: Any]
            guard item?["type"] as? String == "agent_message",
                let text = item?["text"] as? String
            else { return [] }
            return [.message(text)]
        case "turn.failed":
            let error = object["error"] as? [String: Any]
            let text = (error?["message"] as? String) ?? "Codex stopped with an error."
            return [.failure(codexFailure(text: text, model: model))]
        case "error":
            let text = (object["message"] as? String) ?? "Codex stopped with an error."
            return [.warning(codexFailure(text: text, model: model))]
        default:
            return []
        }
    }

    /// Codex has no error codes in `exec --json`, only text; the sign-in text is from a real
    /// signed-out run, the others match the words its errors use.
    static func codexFailure(text: String, model: String?) -> ChatFailure {
        let lower = text.lowercased()
        if lower.contains("sign in") || lower.contains("log in") || lower.contains("logged in")
            || Self.hasCode(401, in: lower) || lower.contains("unauthorized")
        {
            return .notLoggedIn(.codex)
        }
        if lower.contains("rate limit") || lower.contains("usage limit")
            || Self.hasCode(429, in: lower)
        {
            return .rateLimited(.codex)
        }
        if lower.contains("model"),
            lower.contains("not found") || lower.contains("does not exist")
                || lower.contains("not supported")
        {
            return .modelUnavailable(model ?? "this model")
        }
        return .other(text)
    }

    /// A status code as its own number, so "req_4013ab" is not read as a 401.
    private static func hasCode(_ code: Int, in text: String) -> Bool {
        text.range(of: "\\b\(code)\\b", options: .regularExpression) != nil
    }
}
