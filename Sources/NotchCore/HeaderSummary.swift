import Foundation

/// The expanded header's one-line read of every session: "1 needs you · 2 working".
public enum HeaderSummary {
    public static let quiet = "All quiet"

    public static func text(sessions: [AgentSession], waitingCount: Int) -> String {
        let parts = parts(sessions: sessions, waitingCount: waitingCount)
        return parts.isEmpty ? quiet : parts.joined(separator: " · ")
    }

    /// Most urgent first, so a narrow header can show only the first part. `waitingCount` is
    /// pending approvals and questions; a waiting phase the broker no longer holds still counts,
    /// so "needs you" is the larger of the two.
    public static func parts(sessions: [AgentSession], waitingCount: Int) -> [String] {
        let waitingPhases = sessions.filter {
            $0.phase == .waitingForApproval || $0.phase == .needsInput
        }.count
        let needsYou = max(waitingCount, waitingPhases)
        let working = sessions.filter { $0.phase == .working }.count
        var parts: [String] = []
        if needsYou > 0 { parts.append("\(needsYou) needs you") }
        if working > 0 { parts.append("\(working) working") }
        return parts
    }
}
