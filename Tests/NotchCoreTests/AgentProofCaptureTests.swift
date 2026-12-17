import Foundation
import Testing

@testable import NotchCore

/// Agent proofs inside `TurnCaptures`: they join the viewer's timeline without disturbing the
/// page turns' open-turn rules.
@Suite final class AgentProofCaptureTests {
    let scratch: URL
    let url = URL(string: "http://localhost:5173/")!
    let start = Date(timeIntervalSince1970: 1_000_000)

    init() throws {
        scratch = try AgentFixtures.scratch("proofs")
    }

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    func stored(_ name: String) -> StoredAgentFile {
        StoredAgentFile(
            file: scratch.appendingPathComponent(name), originalName: name, kind: .png,
            byteCount: 1)
    }

    func page() -> Result<PageCapture, CaptureFailure> {
        .success(PageCapture(
            png: Data("png".utf8), finalURL: url, statusCode: 200, isComplete: true))
    }

    func proof(at offset: TimeInterval, before: Bool = true) -> TurnCapture {
        TurnCapture.proof(
            before: before ? stored("b.png") : nil, after: stored("a.png"), title: "Header",
            url: nil, receivedAt: start.addingTimeInterval(offset))
    }

    @Test func proofSentMidTurnStaysNewestWhenTheTurnsAfterLands() throws {
        var store = TurnCaptures(temporaryDirectory: scratch)
        let begun = store.begin(sessionId: "s", url: url, prompt: "p", at: start)
        let turn = try #require(begun)
        try store.record(page(), slot: .before, sessionId: "s", turn: turn, at: start)
        let sent = proof(at: 10)
        #expect(store.addProof(sent, sessionId: "s") == nil)
        #expect(store.openTurn(for: "s")?.id == turn)
        let closing = store.finish(sessionId: "s", at: start.addingTimeInterval(20))
        let finished = try #require(closing)
        #expect(finished.id == turn)
        try store.record(
            page(), slot: .after, sessionId: "s", turn: turn, at: start.addingTimeInterval(21))
        #expect(store.timeline(for: "s").map(\.id) == [turn, sent.id])
        #expect(store.turns(for: "s").map(\.id) == [turn])
        #expect(store.pair(for: "s", stoppedAt: start.addingTimeInterval(20))?.id == turn)
    }

    @Test func proofIsAClosedAgentTurn() {
        let both = proof(at: 0)
        #expect(both.source == .agent(title: "Header"))
        #expect(both.hasPair)
        #expect(!both.isOpen)
        let afterOnly = proof(at: 0, before: false)
        #expect(afterOnly.before == .notSent)
        #expect(!afterOnly.hasPair)
        #expect(afterOnly.after?.shot?.file.lastPathComponent == "a.png")
        #expect(afterOnly.url == nil)
    }

    @Test func proofsGetChangesOverlaysAndLeaveWithTheSession() throws {
        var store = TurnCaptures(temporaryDirectory: scratch)
        let sent = proof(at: 0)
        _ = store.addProof(sent, sessionId: "s")
        let diff = PixelDiffResult(changedFraction: 0.25, heatmapPNG: Data("heat".utf8))
        try store.recordDiff(.success(diff), sessionId: "s", turn: sent.id)
        let overlay = try #require(store.proofs(for: "s").first?.diff?.heatmap)
        #expect(FileManager.default.fileExists(atPath: overlay.path))
        store.sessionEnded("s")
        #expect(store.timeline(for: "s").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: overlay.path))
    }

    @Test func oldestProofIsDroppedPastTheCap() {
        var store = TurnCaptures(temporaryDirectory: scratch)
        let first = proof(at: 0)
        _ = store.addProof(first, sessionId: "s")
        for index in 1..<TurnCaptures.maxTurns {
            #expect(store.addProof(proof(at: TimeInterval(index)), sessionId: "s") == nil)
        }
        #expect(store.addProof(proof(at: 99), sessionId: "s")?.id == first.id)
        #expect(store.proofs(for: "s").count == TurnCaptures.maxTurns)
    }

    @Test func retainDropsProofsOfSessionsThatAreGone() {
        var store = TurnCaptures(temporaryDirectory: scratch)
        _ = store.addProof(proof(at: 0), sessionId: "gone")
        store.retain(sessionIds: [])
        #expect(store.proofs(for: "gone").isEmpty)
    }
}
