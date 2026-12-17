import Foundation

public enum ChatAgent: String, Codable, CaseIterable, Sendable {
    case claude
    case codex

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }

    public var executableName: String { rawValue }
}

/// A model the user can pick. `id` is what the CLI's model flag takes.
public struct ChatModelOption: Hashable, Sendable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public enum ChatRole: String, Codable, Sendable {
    case user
    case assistant
}

public enum ChatMessageStatus: String, Codable, Sendable {
    case done
    case stopped
    case failed
}

public struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let role: ChatRole
    public var text: String
    public var status: ChatMessageStatus
    public var errorMessage: String?
    public let at: Date

    public init(
        id: UUID = UUID(), role: ChatRole, text: String, status: ChatMessageStatus = .done,
        errorMessage: String? = nil, at: Date
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.status = status
        self.errorMessage = errorMessage
        self.at = at
    }
}

/// One conversation, stored as one JSON file. `sessionID` is the CLI's own id: chosen up front
/// for Claude (`--session-id`), read from `thread.started` for Codex.
public struct Chat: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let agent: ChatAgent
    /// `nil` is the CLI's default model.
    public let model: String?
    public var sessionID: String?
    /// Set once a launch has spawned, so the next message resumes instead of starting over.
    public var sessionStarted: Bool
    public let createdAt: Date
    public var updatedAt: Date
    public var messages: [ChatMessage]

    public init(id: UUID = UUID(), agent: ChatAgent, model: String?, createdAt: Date) {
        self.id = id
        self.agent = agent
        self.model = model
        self.sessionID = agent == .claude ? UUID().uuidString.lowercased() : nil
        self.sessionStarted = false
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.messages = []
    }

    public var title: String {
        guard let first = messages.first(where: { $0.role == .user }) else { return "New chat" }
        let line = first.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }
}

public enum ChatFailure: Error, Equatable, Sendable {
    case notLoggedIn(ChatAgent)
    case rateLimited(ChatAgent)
    case modelUnavailable(String)
    case binaryMissing(ChatAgent)
    case sessionMissing
    case other(String)

    public var message: String {
        switch self {
        case .notLoggedIn(let agent):
            "\(agent.displayName) isn't signed in on this Mac. Run `\(agent.loginCommand)` in a "
                + "terminal, then send again."
        case .rateLimited(let agent):
            "\(agent.displayName) hit its usage limit. Try again after it resets."
        case .modelUnavailable(let model):
            "This account can't use \(model). Pick another model for a new chat."
        case .binaryMissing(let agent):
            "Couldn't find the `\(agent.executableName)` command. Install \(agent.displayName)'s "
                + "CLI, then send again."
        case .sessionMissing:
            "The CLI lost this conversation. Start a new chat."
        case .other(let text):
            text
        }
    }
}

extension ChatAgent {
    var loginCommand: String {
        switch self {
        case .claude: "claude /login"
        case .codex: "codex login"
        }
    }
}
