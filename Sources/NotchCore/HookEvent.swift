import Foundation

/// The stdin payload Claude Code or Codex sends to a command hook. Both use these field names.
/// Field lists: https://code.claude.com/docs/en/hooks.md and
/// https://learn.chatgpt.com/docs/hooks (only the ones the notch uses).
public struct HookEvent: Codable, Sendable, Equatable {
    public let hookEventName: String
    public let sessionId: String
    public let cwd: String
    public let transcriptPath: String?
    public let toolName: String?
    public let toolInput: JSONValue?
    public let notificationType: String?
    public let message: String?
    public let prompt: String?
    public let lastAssistantMessage: String?
    public let reason: String?
    public let focus: FocusTarget?
    /// PermissionRequest only: the rules Claude Code would save for "don't ask again".
    public let permissionSuggestions: JSONValue?
    /// Set when a subagent or teammate, not the main conversation, caused the event.
    public let agentId: String?
    /// Not in the payload: the hook script names the agent in the `X-Shiba-Agent` header.
    public var agent: ChatAgent = .claude

    enum CodingKeys: String, CodingKey {
        case hookEventName = "hook_event_name"
        case sessionId = "session_id"
        case cwd
        case transcriptPath = "transcript_path"
        case toolName = "tool_name"
        case toolInput = "tool_input"
        case notificationType = "notification_type"
        case message
        case prompt
        case lastAssistantMessage = "last_assistant_message"
        case reason
        case focus
        case permissionSuggestions = "permission_suggestions"
        case agentId = "agent_id"
    }

    public init(
        hookEventName: String,
        sessionId: String,
        cwd: String,
        transcriptPath: String? = nil,
        toolName: String? = nil,
        toolInput: JSONValue? = nil,
        notificationType: String? = nil,
        message: String? = nil,
        prompt: String? = nil,
        lastAssistantMessage: String? = nil,
        reason: String? = nil,
        focus: FocusTarget? = nil,
        permissionSuggestions: JSONValue? = nil,
        agentId: String? = nil,
        agent: ChatAgent = .claude
    ) {
        self.hookEventName = hookEventName
        self.sessionId = sessionId
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.toolName = toolName
        self.toolInput = toolInput
        self.notificationType = notificationType
        self.message = message
        self.prompt = prompt
        self.lastAssistantMessage = lastAssistantMessage
        self.reason = reason
        self.focus = focus
        self.permissionSuggestions = permissionSuggestions
        self.agentId = agentId
        self.agent = agent
    }

    /// The main conversation moved on, so a question it had open was answered in Claude, which
    /// leaves the hook that offered it to the notch waiting.
    public var settlesOpenQuestion: Bool {
        guard agentId == nil else { return false }
        return ["PreToolUse", "Stop", "UserPromptSubmit", "SessionEnd"].contains(hookEventName)
    }

    public static func decode(_ data: Data) throws -> HookEvent {
        try JSONDecoder().decode(HookEvent.self, from: data)
    }
}
