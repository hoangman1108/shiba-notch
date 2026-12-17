import Foundation
import Testing

@testable import NotchCore

@Suite struct ToolActivityLogTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func toolUse(_ tool: String?, session: String = "s1", file: String = "a.swift") -> HookEvent {
        HookEvent(
            hookEventName: "PreToolUse",
            sessionId: session,
            cwd: "/tmp/app",
            toolName: tool,
            toolInput: .object(["file_path": .string("/repo/\(file)")])
        )
    }

    func plain(_ name: String, session: String = "s1") -> HookEvent {
        HookEvent(hookEventName: name, sessionId: session, cwd: "/tmp/app")
    }

    @Test func preToolUseRecordsLabelToolAndTime() {
        var log = ToolActivityLog()
        log.apply(toolUse("Edit", file: "Navigation.swift"), now: start)
        #expect(log.recent(for: "s1") == [
            ToolActivity(label: "Editing Navigation.swift", tool: "Edit", at: start),
        ])
    }

    @Test func keepsOnlyTheNewestTwenty() {
        var log = ToolActivityLog()
        for index in 0..<25 {
            let at = start.addingTimeInterval(Double(index))
            log.apply(toolUse("Read", file: "f\(index).txt"), now: at)
        }
        let recent = log.recent(for: "s1")
        #expect(recent.count == ToolActivityLog.capacity)
        #expect(recent.first?.label == "Reading f5.txt")
        #expect(recent.last?.label == "Reading f24.txt")
    }

    @Test func turnEventsKeepTheHistory() {
        var log = ToolActivityLog()
        log.apply(toolUse("Bash"), now: start)
        for name in ["Stop", "UserPromptSubmit", "Notification", "PermissionRequest"] {
            log.apply(plain(name), now: start)
        }
        #expect(log.recent(for: "s1").count == 1)
    }

    @Test func sessionEndClearsSoAReusedIDStartsEmpty() {
        var log = ToolActivityLog()
        log.apply(toolUse("Bash"), now: start)
        log.apply(plain("SessionEnd"), now: start)
        #expect(log.recent(for: "s1").isEmpty)
        log.apply(toolUse("Read"), now: start)
        #expect(log.recent(for: "s1").map(\.tool) == ["Read"])
    }

    @Test func missingOrEmptyToolNameAddsNothing() {
        var log = ToolActivityLog()
        log.apply(toolUse(nil), now: start)
        log.apply(toolUse(""), now: start)
        #expect(log.recent(for: "s1").isEmpty)
    }

    @Test func sessionsAreSeparateAndRetainDropsPruned() {
        var log = ToolActivityLog()
        log.apply(toolUse("Bash", session: "s1"), now: start)
        log.apply(toolUse("Read", session: "s2"), now: start)
        #expect(log.recent(for: "s2").map(\.tool) == ["Read"])
        log.retain(sessionIDs: ["s2"])
        #expect(log.recent(for: "s1").isEmpty)
        #expect(log.recent(for: "s2").count == 1)
    }
}
