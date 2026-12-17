import Foundation

public enum OutboxState: Equatable, Sendable {
    /// Waiting for `sendAt`.
    case queued
    /// Handed to the socket; the result is not back yet.
    case sending
    /// The socket accepted the line.
    case delivered(at: Date)
    /// A later UserPromptSubmit for the session carried the text.
    case pickedUp(at: Date)
    case failed(reason: String)

    public var isFinished: Bool {
        switch self {
        case .pickedUp, .failed: true
        case .queued, .sending, .delivered: false
        }
    }
}

public struct OutboxItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionId: String
    public let text: String
    public let createdAt: Date
    public let sendAt: Date
    public internal(set) var state: OutboxState
}

/// Messages typed in the notch for a session, from scheduling to Claude picking them up.
/// Pure state: callers pass `now`, so tests drive the clock.
public struct Outbox: Equatable, Sendable {
    public private(set) var items: [OutboxItem] = []

    static let sessionEndedReason = "The session ended before it picked the message up."

    public init() {}

    public func items(for sessionId: String) -> [OutboxItem] {
        items.filter { $0.sessionId == sessionId }
    }

    /// The earliest `sendAt` still waiting, so a timer knows when to tick next.
    public var nextSendAt: Date? {
        items.filter { $0.state == .queued }.map(\.sendAt).min()
    }

    /// Returns nil for text that is only whitespace. A `sendAt` in the past means "now".
    @discardableResult
    public mutating func enqueue(
        _ text: String, to sessionId: String, sendAt: Date, now: Date
    ) -> UUID? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let item = OutboxItem(
            id: UUID(), sessionId: sessionId, text: text,
            createdAt: now, sendAt: max(sendAt, now), state: .queued
        )
        items.append(item)
        return item.id
    }

    /// Only a queued message can be cancelled; once it reached the socket it is out of reach.
    @discardableResult
    public mutating func cancel(_ id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].state == .queued else { return false }
        items.remove(at: index)
        return true
    }

    /// The tick: moves every queued message whose time has come to `.sending` and returns
    /// them in send order, so a second tick before the send finishes cannot send them twice.
    public mutating func takeDue(now: Date) -> [OutboxItem] {
        var due: [OutboxItem] = []
        for index in items.indices where items[index].state == .queued
            && items[index].sendAt <= now {
            items[index].state = .sending
            due.append(items[index])
        }
        return due.sorted { ($0.sendAt, $0.createdAt) < ($1.sendAt, $1.createdAt) }
    }

    /// A pick-up that raced ahead of the socket result wins: it is the later fact.
    public mutating func markDelivered(_ id: UUID, at now: Date) {
        update(id) { state in
            if state == .sending { state = .delivered(at: now) }
        }
    }

    public mutating func markFailed(_ id: UUID, reason: String) {
        update(id) { state in
            if !state.isFinished { state = .failed(reason: reason) }
        }
    }

    /// Marks the oldest in-flight message whose text the prompt carries as picked up.
    /// Containment, not equality: without the auth line Claude Code wraps a peer message
    /// ("Another Claude session sent a message: …") before it reaches the hook.
    public mutating func notePrompt(_ prompt: String, sessionId: String, at now: Date) {
        let normalized = TextClip.collapseWhitespace(prompt)
        let match = items.indices
            .filter { index in
                let item = items[index]
                return item.sessionId == sessionId && Self.awaitsPickUp(item.state)
                    && normalized.contains(TextClip.collapseWhitespace(item.text))
            }
            .min { items[$0].sendAt < items[$1].sendAt }
        guard let match else { return }
        items[match].state = .pickedUp(at: now)
    }

    /// The session's socket is gone with it, so nothing still pending can arrive.
    public mutating func sessionEnded(_ sessionId: String) {
        for index in items.indices where items[index].sessionId == sessionId
            && !items[index].state.isFinished {
            items[index].state = .failed(reason: Self.sessionEndedReason)
        }
    }

    private static func awaitsPickUp(_ state: OutboxState) -> Bool {
        switch state {
        case .sending, .delivered: true
        case .queued, .pickedUp, .failed: false
        }
    }

    private mutating func update(_ id: UUID, _ change: (inout OutboxState) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index].state)
    }
}
