import Foundation
import NotchCore

extension AppModel {
    /// Queues `text` for the session and sends it at `sendAt` (now when nil or in the past).
    /// Images are copied into the private store first, so the message names files that stay.
    /// Returns the outbox id for `cancelMessage(_:)`, or nil when there is nothing to send.
    @discardableResult
    func send(
        _ text: String, attachments: [ReplyAttachment] = [], to sessionID: String,
        at sendAt: Date? = nil
    ) throws -> UUID? {
        let sent = try attachmentStore.save(attachments, sessionId: sessionID)
        let now = Date()
        let id = outbox.enqueue(
            text, attachments: sent, to: sessionID, sendAt: sendAt ?? now, now: now)
        fireDueMessages()
        return id
    }

    @discardableResult
    func cancelMessage(_ id: UUID) -> Bool {
        let cancelled = outbox.cancel(id)
        scheduleOutboxTick()
        return cancelled
    }

    func noteOutbox(for event: HookEvent) {
        switch event.hookEventName {
        case "UserPromptSubmit":
            guard let prompt = event.prompt else { return }
            outbox.notePrompt(prompt, sessionId: event.sessionId, at: Date())
        case "SessionEnd":
            outbox.sessionEnded(event.sessionId)
            replyAttachments[event.sessionId] = nil
            replyNotices[event.sessionId] = nil
            attachmentStore.removeFiles(sessionId: event.sessionId)
        default:
            break
        }
    }

    /// The socket path is read at send time, so a scheduled message uses the latest one.
    /// One task sends a tick's messages in order, so two due together arrive in send order.
    private func fireDueMessages() {
        var batch: [(item: OutboxItem, socket: String)] = []
        for item in outbox.takeDue(now: Date()) {
            guard let socket = messagingSocket(for: item.sessionId) else {
                let reason = SessionMessengerError.noSocket.localizedDescription
                outbox.markFailed(item.id, reason: reason)
                continue
            }
            batch.append((item, socket))
        }
        if !batch.isEmpty {
            Task { [weak self, messenger] in
                for (item, socket) in batch {
                    do {
                        try await messenger.send(item.message, to: socket)
                        self?.outbox.markDelivered(item.id, at: Date())
                    } catch {
                        self?.outbox.markFailed(item.id, reason: error.localizedDescription)
                    }
                }
            }
        }
        scheduleOutboxTick()
    }

    /// Sleeps until the earliest scheduled message instead of polling.
    private func scheduleOutboxTick() {
        outboxTask?.cancel()
        guard let next = outbox.nextSendAt else { return }
        outboxTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            } catch {
                return
            }
            self?.fireDueMessages()
        }
    }
}
