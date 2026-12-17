import Foundation
import NotchCore
import os

extension AppModel {
    nonisolated private static let turnDiffLog = Logger(
        subsystem: "dev.shiba.notch", category: "turn-diff")

    /// UserPromptSubmit waits for the snapshot so the hook answers only after it is written,
    /// and Claude's first edit cannot land in it. Stop diffs in the background.
    func trackTurnDiff(for event: HookEvent) async {
        switch event.hookEventName {
        case "UserPromptSubmit":
            await turnDiffs.promptSubmitted(sessionId: event.sessionId, cwd: event.cwd)
        case "Stop":
            Task { await finishTurnDiff(sessionId: event.sessionId) }
        case "SessionEnd":
            await turnDiffs.sessionEnded(sessionId: event.sessionId)
        default:
            break
        }
    }

    func forgetTurnDiffs(sessionIds: some Sequence<String>) {
        for id in sessionIds {
            Task { await turnDiffs.sessionEnded(sessionId: id) }
        }
    }

    private func finishTurnDiff(sessionId: String) async {
        do {
            guard let diff = try await turnDiffs.stopped(sessionId: sessionId) else { return }
            completions.attach(diff.summary, sessionId: sessionId)
        } catch {
            let reason = error.localizedDescription
            Self.turnDiffLog.error(
                "Turn diff for \(sessionId, privacy: .public) failed: \(reason, privacy: .public)")
        }
    }
}
