import Foundation

/// How close a plan limit is. The ring and the banner key off these two steps.
public enum LimitLevel: Equatable, Sendable {
    case normal
    case warning
    case critical

    /// 70 is also where Claude's own usage meter starts to show.
    public static let warningPercent = 70
    public static let criticalPercent = 90

    public init(percent: Int) {
        self =
            if percent >= Self.criticalPercent { .critical }
            else if percent >= Self.warningPercent { .warning }
            else { .normal }
    }
}

/// One plan limit: how much of it is used, and when it starts over.
public struct LimitWindow: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case fiveHour
        case week
    }

    public let kind: Kind
    public let percent: Int
    public let resetsAt: Date

    public init(kind: Kind, percent: Int, resetsAt: Date) {
        self.kind = kind
        self.percent = percent
        self.resetsAt = resetsAt
    }

    /// Nil when a number is out of range, as in a damaged file: turning it into an Int would
    /// crash.
    init?(kind: Kind, used: Double, resetsAt: Date) {
        guard (0...1000).contains(used),
            (0...Self.latestReset).contains(resetsAt.timeIntervalSince1970)
        else { return nil }
        self.init(kind: kind, percent: Int(used.rounded(.down)), resetsAt: resetsAt)
    }

    /// The year 2100.
    private static let latestReset: TimeInterval = 4_102_444_800

    public var level: LimitLevel { LimitLevel(percent: percent) }
}

/// What one agent's plan reported, at `readAt`. A window the plan did not report is nil.
public struct AgentLimits: Equatable, Sendable {
    public let agent: ChatAgent
    public let fiveHour: LimitWindow?
    public let week: LimitWindow?
    public let readAt: Date

    public init(agent: ChatAgent, fiveHour: LimitWindow?, week: LimitWindow?, readAt: Date) {
        self.agent = agent
        self.fiveHour = fiveHour
        self.week = week
        self.readAt = readAt
    }

    /// Without the windows that have started over since; nil once none is left.
    public func current(at now: Date) -> AgentLimits? {
        let live = AgentLimits(
            agent: agent,
            fiveHour: fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
            week: week.flatMap { $0.resetsAt > now ? $0 : nil },
            readAt: readAt)
        return live.windows.isEmpty ? nil : live
    }

    public var windows: [LimitWindow] { [fiveHour, week].compactMap(\.self) }
}

/// A window with the agent it belongs to.
public struct AgentLimitWindow: Equatable, Sendable {
    public let agent: ChatAgent
    public let window: LimitWindow

    public init(agent: ChatAgent, window: LimitWindow) {
        self.agent = agent
        self.window = window
    }
}

public enum PlanLimits {
    /// The windows at least one agent reported. The week comes first: every plan seen so far has
    /// one, while the 5-hour window can be missing.
    public static func kinds(in limits: [AgentLimits]) -> [LimitWindow.Kind] {
        let reported = Set(limits.flatMap { $0.windows.map(\.kind) })
        return [.week, .fiveHour].filter(reported.contains)
    }

    /// The one window the ring shows: the fullest of the agents with a live session, or of every
    /// agent while none has one.
    public static func ringWindow(
        in limits: [AgentLimits], running: Set<ChatAgent>
    ) -> AgentLimitWindow? {
        limits
            .filter { running.isEmpty || running.contains($0.agent) }
            .flatMap { agent in
                agent.windows.map { AgentLimitWindow(agent: agent.agent, window: $0) }
            }
            .max { $0.window.percent < $1.window.percent }
    }
}

/// The banner shown once when a window gets close to its limit, and once when it reaches it.
public struct LimitAlert: Equatable, Sendable {
    public static let displaySeconds: TimeInterval = 20

    public let agent: ChatAgent
    public let window: LimitWindow
    /// This agent's sessions that are working right now.
    public let workingCount: Int

    public init(agent: ChatAgent, window: LimitWindow, workingCount: Int) {
        self.agent = agent
        self.window = window
        self.workingCount = workingCount
    }

    public var isReached: Bool { window.percent >= 100 }

    public var title: String { isReached ? "Limit reached" : "\(window.percent)% used" }

    public var scope: String {
        switch window.kind {
        case .fiveHour: "\(agent.displayName), 5 hours"
        case .week: "\(agent.displayName), this week"
        }
    }

    /// "2 agents working.", or nil with none.
    public var workingLabel: String? {
        switch workingCount {
        case 0: nil
        case 1: "1 agent working."
        default: "\(workingCount) agents working."
        }
    }

    /// The fullest window not yet announced at its step, or nil. `announced` holds the keys of
    /// the ones already shown.
    public static func next(
        in limits: [AgentLimits], announced: Set<String>, working: [ChatAgent: Int]
    ) -> LimitAlert? {
        limits
            .flatMap { agent in
                agent.windows.map {
                    LimitAlert(
                        agent: agent.agent, window: $0, workingCount: working[agent.agent] ?? 0)
                }
            }
            .filter { $0.window.level == .critical && !$0.isAnnounced(in: announced) }
            .max { $0.window.percent < $1.window.percent }
    }

    /// Names the step and the window, by its reset time.
    public var key: String { "\(stepKey)\(Int(window.resetsAt.timeIntervalSince1970))" }

    private var stepKey: String {
        "\(agent.rawValue)-\(window.kind.rawValue)-\(isReached ? "full" : "near")-"
    }

    /// Two reads of one window can give reset times seconds apart; two windows are hours apart.
    private static let sameWindowSeconds: TimeInterval = 30 * 60

    private func isAnnounced(in announced: Set<String>) -> Bool {
        announced.contains { key in
            guard key.hasPrefix(stepKey), let reset = TimeInterval(key.dropFirst(stepKey.count))
            else { return false }
            return abs(reset - window.resetsAt.timeIntervalSince1970) < Self.sameWindowSeconds
        }
    }
}

public enum LimitReset {
    /// "17:00" within a day, "Wed 17:00" further out, in the locale's clock.
    public static func label(
        _ date: Date, now: Date, locale: Locale = .current, timeZone: TimeZone = .current
    ) -> String {
        var style = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
        if date.timeIntervalSince(now) >= 24 * 60 * 60 {
            style = style.weekday(.abbreviated)
        }
        return date.formatted(style)
    }
}
