/// What the collapsed notch's wings show. One activity at a time, highest priority first, so the
/// wings stay one glyph wide; with nothing to show they disappear and the notch matches the
/// hardware. New live sources (now playing, timers) become cases ranked against these.
public enum WingActivity: Equatable, Sendable {
    case session(phase: AgentPhase, count: Int)

    private static let sessionPriority: [AgentPhase] = [.waitingForApproval, .needsInput, .working]

    public static func current(for sessions: [AgentSession]) -> WingActivity? {
        for phase in sessionPriority {
            let count = sessions.filter { $0.phase == phase }.count
            if count > 0 { return .session(phase: phase, count: count) }
        }
        return nil
    }
}
