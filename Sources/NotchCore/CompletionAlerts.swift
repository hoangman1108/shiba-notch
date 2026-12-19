import Foundation

/// One finished turn worth telling the user about.
public struct Completion: Identifiable, Equatable, Sendable {
    public var id: String { sessionId }
    public let sessionId: String
    /// `AgentSession.turn` at Stop; a turn diff attaches only to its own turn's completion.
    public let turn: Int
    public let project: String
    public let summary: String?
    /// nil for a `shiba notify` notice, which reports no turn length.
    public let duration: TimeInterval?
    public let finishedAt: Date
    /// Copied at Stop: a SessionEnd right after it removes the session, and Open must still work.
    public let focus: FocusTarget
    public let agent: ChatAgent
    /// False for a notice from a script outside any agent session: there is nothing to open.
    public let canOpen: Bool
    /// Arrives after the completion: git diffs the turn once Stop has been handled.
    public var turnDiff: TurnDiffSummary?

    public init(
        sessionId: String,
        turn: Int,
        project: String,
        summary: String?,
        duration: TimeInterval?,
        finishedAt: Date,
        focus: FocusTarget,
        agent: ChatAgent = .claude,
        canOpen: Bool = true,
        turnDiff: TurnDiffSummary? = nil
    ) {
        self.sessionId = sessionId
        self.turn = turn
        self.project = project
        self.summary = summary
        self.duration = duration
        self.finishedAt = finishedAt
        self.focus = focus
        self.agent = agent
        self.canOpen = canOpen
        self.turnDiff = turnDiff
    }
}

public enum CompletionDetector {
    /// Under 20 s the user usually asked a quick question and is still watching the answer
    /// arrive; past that they tend to switch away, which is when a "Finished" cue helps.
    public static let minimumTurn: TimeInterval = 20

    /// The completion a Stop event reports, judged against the session as it was before the
    /// event; nil for other events, unknown turn starts and short turns.
    public static func completion(
        for event: HookEvent,
        before session: AgentSession?,
        now: Date
    ) -> Completion? {
        guard event.hookEventName == "Stop", let session,
            let start = session.turnStartedAt
        else { return nil }
        let duration = now.timeIntervalSince(start)
        guard duration >= minimumTurn else { return nil }
        let focus = event.focus.map { session.focus.merged(with: $0) } ?? session.focus
        return Completion(
            sessionId: event.sessionId,
            turn: session.turn,
            project: URL(fileURLWithPath: event.cwd).lastPathComponent,
            summary: CompletionSummary.make(from: event.lastAssistantMessage),
            duration: duration,
            finishedAt: now,
            focus: focus,
            agent: session.agent
        )
    }
}

public enum AgentNotice {
    /// A `shiba notify` card. In a session it takes that session's slot, so the turn's own
    /// Finished later replaces it; outside one it gets an id of its own and no Open.
    public static func completion(
        title: String, body: String?, project: String?, session: AgentSession?, cwd: String,
        now: Date
    ) -> Completion {
        Completion(
            sessionId: session?.id ?? "notice-\(UUID().uuidString)",
            turn: session?.turn ?? 0,
            project: project ?? session?.projectName ?? URL(fileURLWithPath: cwd).lastPathComponent,
            summary: body.map { "\(title): \($0)" } ?? title,
            duration: nil,
            finishedAt: now,
            focus: session?.focus ?? FocusTarget(),
            agent: session?.agent ?? .claude,
            canOpen: session != nil
        )
    }
}

/// Completions waiting to be seen. The banner shows the latest and counts the rest; the whole
/// group leaves together when its deadline passes with the pointer off the banner.
public struct CompletionQueue: Equatable, Sendable {
    public static let displaySeconds: TimeInterval = 6
    /// Leaving the banner restarts a short timer instead of dismissing it under the pointer.
    public static let lingerSeconds: TimeInterval = 1.5

    /// Oldest first, one per session.
    public private(set) var entries: [Completion] = []
    public private(set) var deadline: Date?
    public private(set) var isHovered = false

    public init() {}

    public var latest: Completion? { entries.last }
    public var othersCount: Int { max(0, entries.count - 1) }
    public var isEmpty: Bool { entries.isEmpty }

    /// Returns whether the completion was queued. While an approval waits or the panel is
    /// open the user is already looking at the notch, so the completion is dropped.
    @discardableResult
    public mutating func add(
        _ completion: Completion,
        now: Date,
        approvalPending: Bool,
        panelExpanded: Bool
    ) -> Bool {
        guard !approvalPending, !panelExpanded else { return false }
        entries.removeAll { $0.sessionId == completion.sessionId }
        entries.append(completion)
        deadline = now.addingTimeInterval(Self.displaySeconds)
        return true
    }

    /// Fills in the turn diff of a queued completion; returns whether one was waiting for it.
    /// An empty diff is kept too, so the banner can tell "no changes" from "not known yet".
    /// A slow diff of an earlier turn finds no match once the next turn's completion replaced
    /// it; a later Stop of the same turn replaces the diff with the fuller one.
    /// With `replacing` false an existing diff is kept: an overtaken Stop of the same turn
    /// fills the banner only while the later one has not.
    @discardableResult
    public mutating func attach(
        _ diff: TurnDiffSummary, sessionId: String, turn: Int, replacing: Bool = true
    ) -> Bool {
        guard let index = entries.lastIndex(where: {
            $0.sessionId == sessionId && $0.turn == turn
        }), replacing || entries[index].turnDiff == nil else {
            return false
        }
        entries[index].turnDiff = diff
        return true
    }

    /// An approval takes the banner at once, and the stale completions do not come back.
    public mutating func approvalArrived() {
        clear()
    }

    /// A new prompt in a session means the user already went back to it.
    public mutating func remove(sessionId: String) {
        entries.removeAll { $0.sessionId == sessionId }
        if entries.isEmpty { clear() }
    }

    public mutating func setHovered(_ hovered: Bool, now: Date) {
        guard hovered != isHovered else { return }
        isHovered = hovered
        guard !hovered, let current = deadline else { return }
        deadline = max(current, now.addingTimeInterval(Self.lingerSeconds))
    }

    /// Clears the group once its deadline has passed with the pointer away; returns whether
    /// it did.
    @discardableResult
    public mutating func expire(now: Date) -> Bool {
        guard !isHovered, let deadline, deadline <= now else { return false }
        clear()
        return true
    }

    public mutating func clear() {
        entries = []
        deadline = nil
    }
}

/// What the strip under the notch shows: an approval, then a completion, then a plan limit
/// running out, then the offer to shut down simulators, then the first-open welcome, then
/// an update of ShibaNotch.
public enum NotchBanner: Equatable, Sendable {
    case approval(PendingApproval, waitingCount: Int)
    case completion(Completion, othersCount: Int)
    case limit(LimitAlert)
    case simulatorShutdown(SimulatorShutdownOffer)
    case welcome(Welcome)
    case update(AppUpdate)

    public static func current(
        approvals: [PendingApproval],
        completions: CompletionQueue,
        alertsEnabled: Bool,
        limitAlert: LimitAlert? = nil,
        simulatorOffer: SimulatorShutdownOffer? = nil,
        welcome: Welcome? = nil,
        update: AppUpdate? = nil
    ) -> NotchBanner? {
        if let first = approvals.first {
            return .approval(first, waitingCount: approvals.count)
        }
        if alertsEnabled, let latest = completions.latest {
            return .completion(latest, othersCount: completions.othersCount)
        }
        if let limitAlert { return .limit(limitAlert) }
        if let simulatorOffer { return .simulatorShutdown(simulatorOffer) }
        if let welcome { return .welcome(welcome) }
        return update.map(NotchBanner.update)
    }

    /// A question banner is taller: its chips get a row of their own.
    public var isQuestion: Bool {
        guard case .approval(let approval, _) = self else { return false }
        return approval.question != nil
    }
}
