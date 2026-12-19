import Foundation
import Testing

@testable import NotchCore

@Suite struct OutboxTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    // #expect and #require cannot wrap a mutating call, so these lift them out.
    private func add(
        _ outbox: inout Outbox, _ text: String, to session: String, sendAt: Date, now: Date
    ) throws -> UUID {
        let id = outbox.enqueue(text, to: session, sendAt: sendAt, now: now)
        return try #require(id)
    }

    private func due(_ outbox: inout Outbox, _ now: Date) -> [OutboxItem] {
        outbox.takeDue(now: now)
    }

    private func cancel(_ outbox: inout Outbox, _ id: UUID) -> Bool {
        outbox.cancel(id)
    }

    @Test func blankTextIsNotQueued() {
        var outbox = Outbox()
        let id = outbox.enqueue("  \n ", to: "s", sendAt: start, now: start)
        #expect(id == nil)
        #expect(outbox.items.isEmpty)
    }

    @Test func attachmentsAloneAreQueuedAndSentAsPaths() {
        var outbox = Outbox()
        let image = SentAttachment(kind: .image, path: "/store/s/a b.png")

        let id = outbox.enqueue(" ", attachments: [image], to: "s", sendAt: start, now: start)

        #expect(id != nil)
        #expect(outbox.items.first?.id == id)
        #expect(outbox.items.first?.message == "Image: /store/s/a b.png")
    }

    @Test func pickUpMatchesTheWholeMessageWithItsPaths() {
        var outbox = Outbox()
        let image = SentAttachment(kind: .image, path: "/store/s/a.png")
        _ = outbox.enqueue("look", attachments: [image], to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)

        outbox.notePrompt("look", sessionId: "s", at: at(1))
        #expect(outbox.items.first?.state == .sending)

        outbox.notePrompt(
            "Another Claude session sent a message:\nlook\nImage: /store/s/a.png\nThis came…",
            sessionId: "s", at: at(2))
        #expect(outbox.items.first?.state == .pickedUp(at: at(2)))
    }

    @Test(arguments: [
        (AgentPhase.working, "Queued: Claude reads it after the current step"),
        (.waitingForApproval, "Queued until Claude's waiting prompt is answered"),
        (.needsInput, "Queued until Claude's waiting prompt is answered"),
        (.idle, "Delivered, waiting for Claude"),
    ])
    func deliveredLabelSaysWhenClaudeIsBusy(phase: AgentPhase, expected: String) {
        #expect(Outbox.deliveredLabel(phase: phase) == expected)
    }

    @Test func fullLifecycleQueuedSendingDeliveredPickedUp() throws {
        var outbox = Outbox()
        let id = try add(&outbox, "make it purple", to: "s", sendAt: start, now: start)
        #expect(outbox.items.first?.state == .queued)

        let due = outbox.takeDue(now: start)
        #expect(due.map(\.id) == [id])
        #expect(outbox.items.first?.state == .sending)

        outbox.markDelivered(id, at: at(1))
        #expect(outbox.items.first?.state == .delivered(at: at(1)))

        outbox.notePrompt("make it purple", sessionId: "s", at: at(2))
        #expect(outbox.items.first?.state == .pickedUp(at: at(2)))
    }

    @Test func failedSendIsFinal() throws {
        var outbox = Outbox()
        let id = try add(&outbox, "hi", to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)
        outbox.markFailed(id, reason: "gone")
        outbox.markDelivered(id, at: at(1))
        outbox.notePrompt("hi", sessionId: "s", at: at(2))
        #expect(outbox.items.first?.state == .failed(reason: "gone"))
    }

    /// The hook event can arrive before the socket write returns; delivery must not undo it.
    @Test func pickUpThatRacesAheadOfDeliveryStands() throws {
        var outbox = Outbox()
        let id = try add(&outbox, "hi", to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)
        outbox.notePrompt("hi", sessionId: "s", at: at(1))
        outbox.markDelivered(id, at: at(2))
        #expect(outbox.items.first?.state == .pickedUp(at: at(1)))
    }

    @Test func pickUpMatchesWrappedPromptAndCollapsedWhitespace() throws {
        var outbox = Outbox()
        let id = try add(&outbox, "make the\n  button purple", to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)
        outbox.markDelivered(id, at: start)

        let wrapped = "Another Claude session sent a message: make the button purple. Treat it…"
        outbox.notePrompt(wrapped, sessionId: "s", at: at(1))

        #expect(outbox.items.first?.state == .pickedUp(at: at(1)))
    }

    @Test func pickUpIgnoresOtherSessionsAndUnrelatedPrompts() throws {
        var outbox = Outbox()
        let id = try add(&outbox, "hi there", to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)
        outbox.markDelivered(id, at: start)

        outbox.notePrompt("hi there", sessionId: "other", at: at(1))
        outbox.notePrompt("something else", sessionId: "s", at: at(1))

        #expect(outbox.items.first?.state == .delivered(at: start))
    }

    @Test func identicalMessagesArePickedUpOldestFirst() throws {
        var outbox = Outbox()
        let first = try add(&outbox, "again", to: "s", sendAt: start, now: start)
        let second = try add(&outbox, "again", to: "s", sendAt: at(1), now: start)
        _ = outbox.takeDue(now: at(1))
        outbox.markDelivered(first, at: at(1))
        outbox.markDelivered(second, at: at(1))

        outbox.notePrompt("again", sessionId: "s", at: at(2))

        #expect(outbox.items.map(\.state) == [.pickedUp(at: at(2)), .delivered(at: at(1))])
    }

    @Test func queuedMessagesAreNotPickedUp() throws {
        var outbox = Outbox()
        _ = try add(&outbox, "later", to: "s", sendAt: at(60), now: start)
        outbox.notePrompt("later", sessionId: "s", at: at(1))
        #expect(outbox.items.first?.state == .queued)
    }

    @Test func scheduledMessageFiresOnlyOnceItsTimeComes() throws {
        var outbox = Outbox()
        let later = try add(&outbox, "later", to: "s", sendAt: at(60), now: start)
        let soon = try add(&outbox, "soon", to: "s", sendAt: at(10), now: start)
        #expect(outbox.nextSendAt == at(10))

        #expect(due(&outbox, at(9)).isEmpty)
        #expect(due(&outbox, at(10)).map(\.id) == [soon])
        #expect(outbox.nextSendAt == at(60))
        #expect(due(&outbox, at(59)).isEmpty)
        #expect(due(&outbox, at(120)).map(\.id) == [later])
        #expect(outbox.nextSendAt == nil)
    }

    @Test func secondTickDoesNotResendInFlightMessages() throws {
        var outbox = Outbox()
        _ = try add(&outbox, "once", to: "s", sendAt: start, now: start)
        #expect(due(&outbox, start).count == 1)
        #expect(due(&outbox, at(1)).isEmpty)
    }

    @Test func dueItemsComeBackInSendOrder() throws {
        var outbox = Outbox()
        let b = try add(&outbox, "b", to: "s", sendAt: at(5), now: start)
        let a = try add(&outbox, "a", to: "s", sendAt: at(2), now: start)
        #expect(due(&outbox, at(10)).map(\.id) == [a, b])
    }

    @Test func pastSendTimeMeansNow() throws {
        var outbox = Outbox()
        _ = try add(&outbox, "x", to: "s", sendAt: at(-30), now: start)
        #expect(outbox.items.first?.sendAt == start)
    }

    @Test func cancelRemovesOnlyQueuedMessages() throws {
        var outbox = Outbox()
        let queued = try add(&outbox, "q", to: "s", sendAt: at(60), now: start)
        let sent = try add(&outbox, "n", to: "s", sendAt: start, now: start)
        _ = outbox.takeDue(now: start)

        #expect(cancel(&outbox, sent) == false)
        #expect(cancel(&outbox, queued))
        #expect(cancel(&outbox, queued) == false)
        #expect(outbox.items.map(\.id) == [sent])
        #expect(due(&outbox, at(120)).isEmpty)
    }

    @Test func sessionEndFailsEverythingUnfinishedForThatSession() throws {
        var outbox = Outbox()
        let queued = try add(&outbox, "q", to: "s", sendAt: at(60), now: start)
        let delivered = try add(&outbox, "d", to: "s", sendAt: start, now: start)
        let picked = try add(&outbox, "p", to: "s", sendAt: start, now: start)
        let other = try add(&outbox, "o", to: "t", sendAt: at(60), now: start)
        _ = outbox.takeDue(now: start)
        outbox.markDelivered(delivered, at: start)
        outbox.markDelivered(picked, at: start)
        outbox.notePrompt("p", sessionId: "s", at: at(1))

        outbox.sessionEnded("s")

        let ended = OutboxState.failed(reason: Outbox.sessionEndedReason)
        let states = Dictionary(uniqueKeysWithValues: outbox.items.map { ($0.id, $0.state) })
        #expect(states[queued] == ended)
        #expect(states[delivered] == ended)
        #expect(states[picked] == .pickedUp(at: at(1)))
        #expect(states[other] == .queued)
    }

    @Test func itemsForSessionFilters() throws {
        var outbox = Outbox()
        _ = outbox.enqueue("a", to: "s", sendAt: start, now: start)
        _ = outbox.enqueue("b", to: "t", sendAt: start, now: start)
        #expect(outbox.items(for: "s").map(\.text) == ["a"])
    }
}

@Suite struct OutboxFileTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let zip = URL(fileURLWithPath: "/Users/acme/report.zip")
    private let week: TimeInterval = 7 * 24 * 60 * 60

    private func outbox(sendAt: Date? = nil) -> Outbox {
        var outbox = Outbox()
        outbox.enqueue(
            "look",
            attachments: [
                SentAttachment(kind: .file, path: zip.path),
                SentAttachment(kind: .image, path: "/private/copy.png"),
            ], to: "s", sendAt: sendAt ?? start, now: start)
        return outbox
    }

    @Test func aSentFileIsInUseUntilItsSessionEnds() {
        var outbox = outbox()
        for item in outbox.takeDue(now: start) { outbox.markDelivered(item.id, at: start) }
        outbox.notePrompt(
            "look File: \(zip.path) Image: /private/copy.png", sessionId: "s", at: start)
        let hourLater = start.addingTimeInterval(3_600)
        #expect(outbox.filesInUse(now: hourLater, lifetime: week) == [zip])

        outbox.sessionEnded("other")
        #expect(outbox.filesInUse(now: hourLater, lifetime: week) == [zip])
        outbox.sessionEnded("s")
        #expect(outbox.filesInUse(now: hourLater, lifetime: week).isEmpty)
    }

    @Test func aSessionThatNeverEndsLetsGoAfterTheLifetime() {
        let outbox = outbox(sendAt: start.addingTimeInterval(60))
        #expect(outbox.filesInUse(now: start.addingTimeInterval(week), lifetime: week) == [zip])
        #expect(
            outbox.filesInUse(now: start.addingTimeInterval(week + 60), lifetime: week).isEmpty)
    }

    @Test func aCancelledMessageLetsGoOfItsFiles() throws {
        var outbox = outbox(sendAt: start.addingTimeInterval(60))
        outbox.cancel(try #require(outbox.items.first).id)
        #expect(outbox.filesInUse(now: start, lifetime: week).isEmpty)
    }

    @Test func onlyAScheduledMessageFollowsAMove() {
        let new = URL(fileURLWithPath: "/Users/acme/final.zip")
        let moves = [ShelfMove(from: zip, to: new)]
        var scheduled = outbox(sendAt: start.addingTimeInterval(60))
        scheduled.relocate(moves)
        #expect(
            scheduled.items.first?.attachments == [
                SentAttachment(kind: .file, path: new.path),
                SentAttachment(kind: .image, path: "/private/copy.png"),
            ])

        var sent = outbox()
        _ = sent.takeDue(now: start)
        sent.relocate(moves)
        #expect(sent.items.first?.attachments.first?.path == zip.path)
    }
}
