import Foundation

/// One PreToolUse call as the agent detail view lists it: "Editing Navigation.swift · now".
public struct ToolActivity: Equatable, Sendable {
    public let label: String
    public let tool: String
    public let at: Date

    public init(label: String, tool: String, at: Date) {
        self.label = label
        self.tool = tool
        self.at = at
    }
}

/// The last `capacity` tool calls per session, oldest first. Kept beside `AgentSession` rather
/// than in it, so the session's Codable snapshot shape does not change.
public struct ToolActivityLog: Equatable, Sendable {
    public static let capacity = 20

    private var entries: [String: [ToolActivity]] = [:]

    public init() {}

    public func recent(for sessionID: String) -> [ToolActivity] {
        entries[sessionID] ?? []
    }

    /// Only PreToolUse adds and only SessionEnd clears: Stop ends a turn, not the history.
    public mutating func apply(_ event: HookEvent, now: Date) {
        switch event.hookEventName {
        case "SessionEnd":
            entries.removeValue(forKey: event.sessionId)
        case "PreToolUse":
            guard let tool = event.toolName, !tool.isEmpty else { return }
            let label = ActivityFormatter.label(toolName: tool, toolInput: event.toolInput)
            var list = entries[event.sessionId] ?? []
            list.append(ToolActivity(label: label, tool: tool, at: now))
            if list.count > Self.capacity { list.removeFirst(list.count - Self.capacity) }
            entries[event.sessionId] = list
        default:
            break
        }
    }

    /// Drops sessions the reducer pruned, which never send SessionEnd.
    public mutating func retain(sessionIDs: Set<String>) {
        entries = entries.filter { sessionIDs.contains($0.key) }
    }
}
