import Foundation

/// The expanded header's one-line read of every session: "1 needs you · 2 working".
public enum HeaderSummary {
    public static let quiet = "All quiet"

    /// Most urgent first, so a narrow header can show only the first part. Each pending
    /// approval counts, plus each session in a waiting phase the broker no longer holds.
    public static func parts(sessions: [AgentSession], approvals: [PendingApproval]) -> [String] {
        let held = Set(approvals.map(\.sessionId))
        let waitingElsewhere = sessions.filter {
            ($0.phase == .waitingForApproval || $0.phase == .needsInput) && !held.contains($0.id)
        }.count
        let needsYou = approvals.count + waitingElsewhere
        let working = sessions.filter { $0.phase == .working && !held.contains($0.id) }.count
        var parts: [String] = []
        if needsYou > 0 { parts.append(needsYou == 1 ? "1 needs you" : "\(needsYou) need you") }
        if working > 0 { parts.append("\(working) working") }
        return parts
    }
}
