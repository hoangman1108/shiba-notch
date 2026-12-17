import Foundation
import Testing

@testable import NotchCore

@Suite final class EmptyComparisonTests {
    let scratch: URL
    let url = URL(string: "http://localhost:8787/")!
    let at = Date(timeIntervalSince1970: 1_000_000)

    init() throws {
        scratch = try AgentFixtures.scratch("empty")
    }

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    /// A finished turn with the given statuses and changed share.
    func turn(before: Int?, after: Int?, changed: Double?) throws -> TurnCapture {
        var store = TurnCaptures(temporaryDirectory: scratch)
        let begun = store.begin(sessionId: "s", url: url, prompt: "p", at: at)
        let id = try #require(begun)
        func page(_ status: Int?) -> Result<PageCapture, CaptureFailure> {
            .success(PageCapture(
                png: Data("png".utf8), finalURL: url, statusCode: status, isComplete: true))
        }
        try store.record(page(before), slot: .before, sessionId: "s", turn: id, at: at)
        _ = store.finish(sessionId: "s", at: at)
        try store.record(page(after), slot: .after, sessionId: "s", turn: id, at: at)
        if let changed {
            let diff = PixelDiffResult(changedFraction: changed, heatmapPNG: Data("h".utf8))
            try store.recordDiff(.success(diff), sessionId: "s", turn: id)
        }
        return try #require(store.turns(for: "s").last)
    }

    @Test func errorPagesWithNothingChangedAreEmpty() throws {
        #expect(try turn(before: 404, after: 404, changed: 0).isEmptyComparison)
        #expect(try turn(before: 500, after: 404, changed: 0).isEmptyComparison)
    }

    @Test(arguments: [
        (200, 200, 0.0),
        (404, 200, 0.0),
        (200, 404, 0.0),
        (404, 404, 0.02),
    ])
    func aPageOrAChangeIsWorthShowing(before: Int, after: Int, changed: Double) throws {
        #expect(try !turn(before: before, after: after, changed: changed).isEmptyComparison)
    }

    @Test func unknownStatusOrPendingDiffIsShown() throws {
        #expect(try !turn(before: nil, after: nil, changed: 0).isEmptyComparison)
        #expect(try !turn(before: 404, after: 404, changed: nil).isEmptyComparison)
    }

    @Test func agentProofIsNeverEmpty() {
        let file = StoredAgentFile(
            file: scratch.appendingPathComponent("a.png"), originalName: "a.png", kind: .png,
            byteCount: 1)
        let proof = TurnCapture.proof(
            before: file, after: file, title: nil, url: nil, receivedAt: at)
        #expect(!proof.isEmptyComparison)
    }
}
