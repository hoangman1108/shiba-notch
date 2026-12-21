import Foundation

public enum AgentPhase: String, Codable, Sendable, Equatable {
    case working
    case waitingForApproval
    case needsInput
    case idle
    case ended
}

public struct AgentSession: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let agent: ChatAgent
    public var cwd: String
    public var phase: AgentPhase
    /// When the session's process started, or when ShibaNotch first saw it.
    public let startedAt: Date
    public var lastEventAt: Date
    public var lastMessage: String?
    /// True when `lastMessage` is shiba's own prompt rather than Claude's reply or a notification.
    public var lastMessageIsPrompt: Bool
    /// The latest PreToolUse label, such as "Editing Navigation.swift"; cleared on Stop.
    public var activity: String?
    public var activityAt: Date?
    /// Set by UserPromptSubmit and cleared by Stop, so a turn's length is known when it ends.
    public var turnStartedAt: Date?
    /// Counts prompts and is kept through Stop, so every Stop of one prompt (a blocking Stop
    /// hook makes several) names the same turn.
    public var turn: Int
    public var focus: FocusTarget
    public var transcriptPath: String?
    public var title: SessionTitle?
    /// False for a session known only from its file, whose phase then comes from there too.
    public var hasSentHook: Bool
    /// Idle for so long that it sits below the others and keeps nothing else in the app busy.
    public var isQuiet = false

    public var projectName: String {
        URL(fileURLWithPath: cwd).lastPathComponent
    }

    /// The sidebar's title for the session, or the cwd's folder name until one is written.
    public var displayName: String {
        title?.text ?? projectName
    }

    /// Sessions that wait for the user, then working ones, idle ones and quiet ones. The latest
    /// prompt leads among the busy; the idle keep the order they started in.
    public static func displayOrder(_ lhs: AgentSession, _ rhs: AgentSession) -> Bool {
        if lhs.displayRank != rhs.displayRank { return lhs.displayRank < rhs.displayRank }
        if lhs.phase != .idle {
            let left = lhs.turnStartedAt ?? .distantPast
            let right = rhs.turnStartedAt ?? .distantPast
            if left != right { return left > right }
        }
        return (lhs.startedAt, lhs.id) < (rhs.startedAt, rhs.id)
    }

    private var displayRank: Int {
        switch phase {
        case .waitingForApproval, .needsInput: 0
        case .working: 1
        case .idle, .ended: isQuiet ? 3 : 2
        }
    }

    public init(
        id: String,
        agent: ChatAgent = .claude,
        cwd: String,
        phase: AgentPhase,
        startedAt: Date? = nil,
        lastEventAt: Date,
        lastMessage: String? = nil,
        lastMessageIsPrompt: Bool = false,
        activity: String? = nil,
        activityAt: Date? = nil,
        turnStartedAt: Date? = nil,
        turn: Int = 0,
        focus: FocusTarget = FocusTarget(),
        transcriptPath: String? = nil,
        title: SessionTitle? = nil,
        hasSentHook: Bool = true
    ) {
        self.id = id
        self.agent = agent
        self.cwd = cwd
        self.phase = phase
        self.startedAt = startedAt ?? lastEventAt
        self.lastEventAt = lastEventAt
        self.lastMessage = lastMessage
        self.lastMessageIsPrompt = lastMessageIsPrompt
        self.activity = activity
        self.activityAt = activityAt
        self.turnStartedAt = turnStartedAt
        self.turn = turn
        self.focus = focus
        self.transcriptPath = transcriptPath
        self.title = title
        self.hasSentHook = hasSentHook
    }
}

extension [AgentSession] {
    /// The rows in the order of `ids`, with any session `ids` does not name after them.
    public func holding(order ids: [String]) -> [AgentSession] {
        let places = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return enumerated().sorted { lhs, rhs in
            let left = places[lhs.element.id] ?? ids.count
            let right = places[rhs.element.id] ?? ids.count
            return (left, lhs.offset) < (right, rhs.offset)
        }.map(\.element)
    }
}

/// Where a session runs, read by the hook script from the hook process's environment.
public struct FocusTarget: Codable, Sendable, Equatable {
    public var hostSessionId: String?
    public var entrypoint: String?
    public var termProgram: String?
    /// `__CFBundleIdentifier`: macOS sets it for an app it launches, and the shells inherit it.
    public var appBundleId: String?
    public var tmuxPane: String?
    /// `CLAUDE_CODE_MESSAGING_SOCKET`: the session's inbox socket, used to send it a reply.
    public var messagingSocket: String?

    enum CodingKeys: String, CodingKey {
        case hostSessionId = "host_session_id"
        case entrypoint
        case termProgram = "term_program"
        case appBundleId = "app_bundle_id"
        case tmuxPane = "tmux_pane"
        case messagingSocket = "messaging_socket"
    }

    public init(
        hostSessionId: String? = nil,
        entrypoint: String? = nil,
        termProgram: String? = nil,
        appBundleId: String? = nil,
        tmuxPane: String? = nil,
        messagingSocket: String? = nil
    ) {
        self.hostSessionId = hostSessionId
        self.entrypoint = entrypoint
        self.termProgram = termProgram
        self.appBundleId = appBundleId
        self.tmuxPane = tmuxPane
        self.messagingSocket = messagingSocket
    }

    /// Fields that `newer` leaves empty keep their old value, so an event from a hook that
    /// lacks an env var does not erase what an earlier event reported.
    public func merged(with newer: FocusTarget) -> FocusTarget {
        FocusTarget(
            hostSessionId: Self.nonEmpty(newer.hostSessionId) ?? hostSessionId,
            entrypoint: Self.nonEmpty(newer.entrypoint) ?? entrypoint,
            termProgram: Self.nonEmpty(newer.termProgram) ?? termProgram,
            appBundleId: Self.nonEmpty(newer.appBundleId) ?? appBundleId,
            tmuxPane: Self.nonEmpty(newer.tmuxPane) ?? tmuxPane,
            messagingSocket: Self.nonEmpty(newer.messagingSocket) ?? messagingSocket
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

public enum ApprovalDecision: Codable, Sendable, Equatable {
    case allow
    /// Allow, and have Claude Code save the approval's `RepoAllowRule` for this repo.
    case allowInRepo
    case deny
    /// Deny and tell Claude why; the note becomes the tool result Claude reads.
    case denyWithNote(String)
    /// The option label picked for an AskUserQuestion; ignored for permission requests.
    case answer(String)
    /// Free text typed under a question's "Something else…"; ignored for permission requests.
    case typedAnswer(String)
    /// No answer from the notch: Claude Code falls back to its own terminal prompt.
    case passthrough
}

public struct PendingApproval: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let sessionId: String
    public let cwd: String
    public let toolName: String
    public let summary: String
    public let createdAt: Date
    public let deadline: Date
    /// Set when this waits on an AskUserQuestion answer instead of an allow or deny.
    public let question: AskedQuestion?
    /// nil when Claude Code offered no repo-level "don't ask again" rule.
    public let repoRule: RepoAllowRule?

    public init(
        id: UUID,
        sessionId: String,
        cwd: String,
        toolName: String,
        summary: String,
        createdAt: Date,
        deadline: Date,
        question: AskedQuestion? = nil,
        repoRule: RepoAllowRule? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.cwd = cwd
        self.toolName = toolName
        self.summary = summary
        self.createdAt = createdAt
        self.deadline = deadline
        self.question = question
        self.repoRule = repoRule
    }
}

public enum CIState: String, Codable, Sendable, Equatable {
    case none
    case pending
    case passing
    case failing
}

public enum PRRole: String, Codable, Sendable, Equatable {
    case authored
    case reviewRequested
    case watchedRepo
}

public struct PullRequest: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(repo)#\(number)" }
    public let repo: String
    public let number: Int
    public let title: String
    public let url: URL
    public let isDraft: Bool
    public var role: PRRole
    public var ciState: CIState
    /// Checks that finished green (success, skipped or neutral) out of all reported checks.
    public var checksPassed: Int
    public var checksTotal: Int
    public var reviewDecision: String?
    /// GitHub's `mergeStateStatus` (CLEAN, DIRTY, BLOCKED, BEHIND, UNSTABLE, DRAFT, UNKNOWN…).
    public var mergeStateStatus: String?
    public var updatedAt: Date?
    /// Empty until known: search hits get it from the GraphQL enrichment.
    public var headRefName: String
    /// nil when not fetched (watched-repo listings carry no review threads).
    public var unresolvedThreads: Int?
    /// The head commit's SHA, from the GraphQL enrichment; nil for watched-repo listings.
    public var headSha: String?

    public init(
        repo: String,
        number: Int,
        title: String,
        url: URL,
        isDraft: Bool,
        role: PRRole,
        ciState: CIState = .none,
        checksPassed: Int = 0,
        checksTotal: Int = 0,
        reviewDecision: String? = nil,
        mergeStateStatus: String? = nil,
        updatedAt: Date? = nil,
        headRefName: String = "",
        unresolvedThreads: Int? = nil,
        headSha: String? = nil
    ) {
        self.repo = repo
        self.number = number
        self.title = title
        self.url = url
        self.isDraft = isDraft
        self.role = role
        self.ciState = ciState
        self.checksPassed = checksPassed
        self.checksTotal = checksTotal
        self.reviewDecision = reviewDecision
        self.mergeStateStatus = mergeStateStatus
        self.updatedAt = updatedAt
        self.headRefName = headRefName
        self.unresolvedThreads = unresolvedThreads
        self.headSha = headSha
    }
}
