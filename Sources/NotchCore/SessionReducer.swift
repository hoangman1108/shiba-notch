import Foundation

public enum SessionReducer {
    static let messageLimit = 140

    /// Folds one hook event into the per-session state, keyed by `session_id`.
    public static func apply(
        _ event: HookEvent,
        to sessions: inout [String: AgentSession],
        now: Date
    ) {
        // SessionEnd removes the row regardless of what phase() returns for it.
        if event.hookEventName == "SessionEnd" {
            sessions.removeValue(forKey: event.sessionId)
            return
        }
        let existing = sessions[event.sessionId]
        let nextPhase = phase(after: event, current: existing?.phase)
        var session = existing ?? AgentSession(
            id: event.sessionId,
            agent: event.agent,
            cwd: event.cwd,
            phase: nextPhase ?? .working,
            lastEventAt: now
        )
        session.cwd = event.cwd
        session.transcriptPath = event.transcriptPath ?? session.transcriptPath
        session.lastEventAt = now
        session.hasSentHook = true
        session.isQuiet = false
        if let nextPhase {
            session.phase = nextPhase
        }
        if let message = displayMessage(for: event) {
            session.lastMessage = message
            session.lastMessageIsPrompt = event.hookEventName == "UserPromptSubmit"
        }
        updateActivity(&session, for: event, phase: nextPhase, now: now)
        updateTurnStart(&session, for: event, now: now)
        if let focus = event.focus {
            session.focus = session.focus.merged(with: focus)
        }
        sessions[event.sessionId] = session
    }

    /// Which phase a session is in after `event`; nil keeps the current phase.
    public static func phase(after event: HookEvent, current: AgentPhase?) -> AgentPhase? {
        switch event.hookEventName {
        // PreToolUse fires before the permission check, so it clears a wait answered elsewhere.
        case "UserPromptSubmit", "PreToolUse": .working
        case "PermissionRequest": .waitingForApproval
        case "Stop": .idle
        case "SessionEnd": .ended
        // Codex also sends it after compacting, mid-turn, so only a new session starts idle.
        case "SessionStart": current == nil ? .idle : nil
        case "Notification": phase(forNotification: event.notificationType)
        default: nil
        }
    }

    private static func phase(forNotification type: String?) -> AgentPhase? {
        switch type {
        case "permission_prompt": .waitingForApproval
        case "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog": .needsInput
        case "idle_prompt": .idle
        default: nil
        }
    }

    /// Brings the rows in line with the sessions folder: running sessions stay however long they
    /// are silent, crashed ones go at once, and any other goes after `maxIdle` without an event.
    /// `ended` names sessions that sent SessionEnd and whose file may not be gone yet.
    public static func reconcile(
        _ sessions: inout [String: AgentSession],
        with scan: LiveSessionScan,
        ended: Set<String> = [],
        now: Date,
        maxIdle: TimeInterval
    ) {
        sessions = sessions.filter { id, session in
            if scan.running[id] != nil { return true }
            return !scan.crashed.contains(id)
                && now.timeIntervalSince(session.lastEventAt) <= maxIdle
        }
        for (id, entry) in scan.running {
            if var session = sessions[id] {
                update(&session, from: entry.session, now: now, maxIdle: maxIdle)
                sessions[id] = session
            } else if entry.session.kind == "interactive", !ended.contains(id) {
                sessions[id] = AgentSession(entry, now: now)
            }
        }
        for (id, session) in sessions {
            sessions[id]?.isQuiet = session.phase == .idle
                && now.timeIntervalSince(session.lastEventAt) > maxIdle
        }
    }

    private static func update(
        _ session: inout AgentSession, from live: LiveSession, now: Date, maxIdle: TimeInterval
    ) {
        guard session.hasSentHook else {
            session.phase = live.phase
            session.lastEventAt = live.statusDate ?? session.lastEventAt
            return
        }
        // An interrupted turn sends no hook, so the row would read as busy until the next prompt.
        guard live.phase == .idle, let idleSince = live.statusDate,
            idleSince > session.lastEventAt
        else { return }
        // Whether the file says idle during a permission prompt is unknown, so a wait is only
        // given up on once it is old.
        let isOld = now.timeIntervalSince(session.lastEventAt) > maxIdle
        guard session.phase == .working || isOld else { return }
        session.phase = .idle
        session.activity = nil
        session.activityAt = nil
        session.turnStartedAt = nil
    }

    private static func updateActivity(
        _ session: inout AgentSession,
        for event: HookEvent,
        phase: AgentPhase?,
        now: Date
    ) {
        if event.hookEventName == "PreToolUse" {
            guard let toolName = event.toolName, !toolName.isEmpty else { return }
            let input = event.toolInput
            session.activity = ActivityFormatter.label(toolName: toolName, toolInput: input)
            session.activityAt = now
            return
        }
        // An interrupted turn sends no Stop, so a new prompt or a wait for the user also ends
        // the old tool call; otherwise its label would hide the newer message.
        let endsToolCall = event.hookEventName == "UserPromptSubmit"
            || phase == .idle || phase == .needsInput
        if endsToolCall {
            session.activity = nil
            session.activityAt = nil
        }
    }

    // PreToolUse also means .working, but only a prompt starts a turn. Clearing on Stop keeps
    // a second Stop for the same prompt (a blocking Stop hook) from reporting the turn twice.
    private static func updateTurnStart(
        _ session: inout AgentSession,
        for event: HookEvent,
        now: Date
    ) {
        switch event.hookEventName {
        case "UserPromptSubmit":
            session.turnStartedAt = now
            session.turn += 1
        case "Stop": session.turnStartedAt = nil
        default: break
        }
    }

    private static func displayMessage(for event: HookEvent) -> String? {
        let raw: String?
        switch event.hookEventName {
        case "Notification": raw = event.message
        case "Stop": raw = event.lastAssistantMessage
        case "UserPromptSubmit": raw = event.prompt
        default: raw = nil
        }
        guard let raw else { return nil }
        let line = TextClip.collapseWhitespace(raw)
        guard !line.isEmpty else { return nil }
        return TextClip.truncateAtWord(line, limit: messageLimit)
    }
}

extension AgentSession {
    fileprivate init(_ entry: LiveSessionScan.Entry, now: Date) {
        let live = entry.session
        self.init(
            id: live.sessionId, cwd: live.cwd, phase: live.phase,
            startedAt: live.startDate, lastEventAt: live.statusDate ?? now, focus: entry.focus,
            // `.ai`, so that a title from the transcript replaces it.
            title: live.name.flatMap { $0.isEmpty ? nil : SessionTitle(text: $0, source: .ai) },
            hasSentHook: false)
    }
}

public enum ApprovalFormatter {
    static let summaryLimit = 120
    /// Bash keeps every line up to this cap: the user approves the whole command, so the
    /// summary must not stop at a first line that hides what follows.
    static let commandLimit = 2000
    static let preferredGenericKeys = ["pattern", "query", "description", "prompt", "path"]

    /// Human-readable description of what the tool wants to do: one line, except a Bash
    /// command, which keeps its lines.
    public static func summary(toolName: String, toolInput: JSONValue?) -> String {
        let text: String
        switch toolName {
        case "Bash":
            return bashCommand(toolInput) ?? toolName
        case "Edit", "MultiEdit", "NotebookEdit":
            text = fileSummary(verb: "Edit", input: toolInput) ?? toolName
        case "Write":
            text = fileSummary(verb: "Write", input: toolInput) ?? toolName
        case CodexPatch.toolName:
            text = CodexPatch.summary(of: toolInput).map { "Edit \($0)" } ?? "Edit files"
        case "WebFetch":
            text = urlSummary(toolInput) ?? toolName
        default:
            text = mcpSummary(toolName) ?? genericSummary(toolName: toolName, input: toolInput)
        }
        return TextClip.truncate(TextClip.collapseWhitespace(text), limit: summaryLimit)
    }

    /// The approval banner's question, phrased with the tool's verb.
    public static func prompt(toolName: String) -> String {
        switch toolName {
        case "Bash": return "Run this command?"
        case "Edit", "MultiEdit", "NotebookEdit": return "Edit this file?"
        case "Write": return "Write this file?"
        case CodexPatch.toolName: return "Apply this edit?"
        case "Read": return "Read this file?"
        case "WebFetch": return "Fetch this page?"
        case "WebSearch": return "Search the web?"
        default: break
        }
        let name = mcpParts(toolName).map { String($0.tool) } ?? toolName
        return "Use \(name)?"
    }

    static func nonEmptyString(_ value: JSONValue?) -> String? {
        guard let string = value?.stringValue else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func bashCommand(_ input: JSONValue?) -> String? {
        guard let command = nonEmptyString(input?["command"]) else { return nil }
        let lines = command.split(whereSeparator: \.isNewline)
            .map { TextClip.collapseWhitespace(String($0)) }
            .filter { !$0.isEmpty }
        return TextClip.truncate(lines.joined(separator: "\n"), limit: commandLimit)
    }

    private static func fileSummary(verb: String, input: JSONValue?) -> String? {
        let path = nonEmptyString(input?["file_path"]) ?? nonEmptyString(input?["notebook_path"])
        guard let path else { return nil }
        let name = URL(fileURLWithPath: path).lastPathComponent
        return "\(verb) \(name.isEmpty ? path : name)"
    }

    private static func urlSummary(_ input: JSONValue?) -> String? {
        guard let raw = nonEmptyString(input?["url"]) else { return nil }
        guard let components = URLComponents(string: raw), let host = components.host,
            !host.isEmpty
        else { return withoutSchemeAndUserInfo(raw) }
        return host + components.path
    }

    // Unparsable URLs are shown raw, so drop credentials the same way the parsed path does.
    private static func withoutSchemeAndUserInfo(_ raw: String) -> String {
        let authorityStart = raw.range(of: "://")?.upperBound ?? raw.startIndex
        let authorityEnd = raw[authorityStart...].firstIndex(of: "/") ?? raw.endIndex
        let authority = raw[authorityStart..<authorityEnd]
        guard let at = authority.lastIndex(of: "@") else {
            return String(raw[authorityStart...])
        }
        return String(raw[raw.index(after: at)...])
    }

    private static func mcpSummary(_ toolName: String) -> String? {
        guard let parts = mcpParts(toolName) else { return nil }
        return "\(parts.server): \(parts.tool)"
    }

    /// Splits `mcp__server__tool`; nil for built-in tools and malformed names.
    static func mcpParts(_ toolName: String) -> (server: Substring, tool: Substring)? {
        let prefix = "mcp__"
        guard toolName.hasPrefix(prefix) else { return nil }
        let rest = toolName.dropFirst(prefix.count)
        guard let separator = rest.range(of: "__") else { return nil }
        let server = rest[..<separator.lowerBound]
        let tool = rest[separator.upperBound...]
        guard !server.isEmpty, !tool.isEmpty else { return nil }
        return (server, tool)
    }

    private static func genericSummary(toolName: String, input: JSONValue?) -> String {
        guard case .object(let fields) = input else { return toolName }
        // JSONValue objects lose payload order, so try the keys that best describe the call
        // first, then sorted keys so the same input always gives the same summary.
        let rest = fields.keys.sorted().filter { !preferredGenericKeys.contains($0) }
        for key in preferredGenericKeys + rest {
            if let value = nonEmptyString(fields[key]) {
                return "\(toolName) \(value)"
            }
        }
        return toolName
    }
}

enum TextClip {
    static let ellipsis = "…"

    static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Hard cut; the result including the ellipsis is at most `limit` characters.
    static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + ellipsis
    }

    /// Cuts at the last space that fits; falls back to a hard cut for one long word.
    static func truncateAtWord(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit - 1)
        if text[head.endIndex].isWhitespace {
            return head.trimmingCharacters(in: .whitespaces) + ellipsis
        }
        guard let space = head.lastIndex(of: " "), space > head.startIndex else {
            return String(head) + ellipsis
        }
        let cut = head[..<space].trimmingCharacters(in: .whitespaces)
        return cut + ellipsis
    }
}
