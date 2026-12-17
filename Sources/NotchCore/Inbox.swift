import Foundation

/// One thing in the Inbox tab, keyed so SwiftUI keeps rows stable across refreshes.
public enum InboxItem: Identifiable, Equatable, Sendable {
    case approval(PendingApproval)
    case completion(Completion)
    case failingCI(PullRequest)

    public var id: String {
        switch self {
        case let .approval(approval): "approval-\(approval.id.uuidString)"
        case let .completion(completion): "completion-\(completion.sessionId)"
        case let .failingCI(pr): "ci-\(pr.id)"
        }
    }

    /// Unknown PR update times sort last rather than first.
    public var date: Date {
        switch self {
        case let .approval(approval): approval.createdAt
        case let .completion(completion): completion.finishedAt
        case let .failingCI(pr): pr.updatedAt ?? .distantPast
        }
    }

    /// Only these block an agent, so only these earn the orange tab badge.
    public var isBlocking: Bool {
        if case .approval = self { return true }
        return false
    }
}

public enum InboxFeed {
    /// Newest first; the id tiebreak keeps equal dates from swapping between refreshes.
    /// CI counts only for the user's own ready PRs: a reviewer cannot fix someone else's red CI.
    public static func items(
        approvals: [PendingApproval],
        completions: [Completion],
        prs: [PullRequest]
    ) -> [InboxItem] {
        let failing = prs.filter { $0.role == .authored && !$0.isDraft && $0.ciState == .failing }
        let items = approvals.map(InboxItem.approval)
            + completions.map(InboxItem.completion)
            + failing.map(InboxItem.failingCI)
        return items.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }
}

/// Finished turns kept for the Inbox. Unlike `CompletionQueue` (the 6 s banner), these stay
/// until the session's next prompt, an Open, or a dismiss, so a turn that ended while the
/// panel was open or an approval waited is still listed.
public struct InboxCompletions: Equatable, Sendable {
    public static let capacity = 10

    /// Oldest first, one per session.
    public private(set) var entries: [Completion] = []

    public init() {}

    public mutating func add(_ completion: Completion) {
        remove(sessionId: completion.sessionId)
        entries.append(completion)
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
    }

    public mutating func remove(sessionId: String) {
        entries.removeAll { $0.sessionId == sessionId }
    }
}
