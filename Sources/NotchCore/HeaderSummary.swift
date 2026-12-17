import Foundation

/// The expanded header's one-line read of every session: "1 needs you · 2 working".
public enum HeaderSummary {
    public static let quiet = "All quiet"

    /// `waitingCount` counts pending approvals and questions; a session with several counts
    /// once, so it is the larger of that and the sessions in a waiting phase.
    public static func text(sessions: [AgentSession], waitingCount: Int) -> String {
        let waitingPhases = sessions.filter {
            $0.phase == .waitingForApproval || $0.phase == .needsInput
        }.count
        let needsYou = max(waitingCount, waitingPhases)
        let working = sessions.filter { $0.phase == .working }.count
        var parts: [String] = []
        if needsYou > 0 { parts.append("\(needsYou) needs you") }
        if working > 0 { parts.append("\(working) working") }
        return parts.isEmpty ? quiet : parts.joined(separator: " · ")
    }
}
