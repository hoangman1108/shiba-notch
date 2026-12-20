/// What the collapsed notch's wings show. One activity at a time, highest priority first, so the
/// wings stay one glyph wide; with nothing to show they disappear and the notch matches the
/// hardware. New live sources (now playing, timers) become cases ranked against these.
public enum WingActivity: Equatable, Sendable {
    case session(phase: AgentPhase, count: Int)
    /// Turns that finished moments ago, while their completions are still queued.
    case done(count: Int)
    /// The user's own pull requests with failing CI on a commit the open Inbox has not shown.
    case failingCI(count: Int)
    /// Files waiting on the shelf. The quietest activity: anything an agent does outranks it.
    case shelf(count: Int)
    /// A plan limit that is running out while nothing else shows. With anything else on the
    /// wings, the limit is a ring around its glyph instead.
    case limit(percent: Int)

    private static let needsUser: [AgentPhase] = [.waitingForApproval, .needsInput]

    /// `finishedCount` ranks below anything that needs the user and above work in progress:
    /// it lasts seconds, and below .working it would rarely show while other agents run.
    /// Failing CI ranks right under it for the same reason, and leaves once the Inbox is opened.
    public static func current(
        for sessions: [AgentSession],
        finishedCount: Int = 0,
        failingCICount: Int = 0,
        shelfCount: Int = 0,
        limitPercent: Int? = nil
    ) -> WingActivity? {
        for phase in needsUser {
            let count = sessions.filter { $0.phase == phase }.count
            if count > 0 { return .session(phase: phase, count: count) }
        }
        if finishedCount > 0 { return .done(count: finishedCount) }
        if failingCICount > 0 { return .failingCI(count: failingCICount) }
        let working = sessions.filter { $0.phase == .working }.count
        if working > 0 { return .session(phase: .working, count: working) }
        if shelfCount > 0 { return .shelf(count: shelfCount) }
        return limitPercent.map { .limit(percent: $0) }
    }
}
