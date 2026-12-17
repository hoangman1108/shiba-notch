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
    /// Optional so chat files written before attachments existed still decode.
    public var attachments: [ChatAttachment]?
    public let at: Date

    public init(
        id: UUID = UUID(), role: ChatRole, text: String, status: ChatMessageStatus = .done,
        errorMessage: String? = nil, attachments: [ChatAttachment]? = nil, at: Date
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.status = status
        self.errorMessage = errorMessage
        self.attachments = attachments
        self.at = at
    }
}

/// A message not sent yet: typed while an answer streams, or handed back after Stop.
public struct ChatDraft: Equatable, Sendable {
    public var text: String
    public var attachments: [ChatAttachment]

    public init(text: String, attachments: [ChatAttachment] = []) {
        self.text = text
        self.attachments = attachments
    }

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty
    }

    /// Two drafts as one message: texts joined by a blank line, files in order.
    public func appending(_ other: ChatDraft) -> ChatDraft {
        let texts = [text, other.text].filter { !$0.isEmpty }
        return ChatDraft(
            text: texts.joined(separator: "\n\n"), attachments: attachments + other.attachments)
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
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { trimmed = first.attachments?.first?.name ?? "New chat" }
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }
}

public enum ChatFailure: Error, Equatable, Sendable {
    case notLoggedIn(ChatAgent)
    case rateLimited(ChatAgent)
    case modelUnavailable(String)
    case binaryMissing(ChatAgent)
    case sessionMissing
    case attachment(ChatAttachmentError)
    /// The CLI couldn't process a file in the conversation (this message or an earlier one,
    /// since each turn resends the history) and answered without it.
    case fileRejected(ChatAgent, detail: String)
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
        case .attachment(let error):
            error.message
        case .fileRejected(let agent, _):
            "\(agent.displayName) couldn't read a file in this chat, so the answer may have "
                + "ignored it. Check that the file opens on this Mac, or start a new chat "
                + "without it."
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
