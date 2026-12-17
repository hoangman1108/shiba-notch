import Foundation
import Testing
@testable import NotchCore

struct SessionPhaseTests {
    private func event(_ name: String, notification: String? = nil) -> HookEvent {
        HookEvent(
            hookEventName: name, sessionId: "s", cwd: "/tmp/p", notificationType: notification
        )
    }

    @Test(arguments: [
        ("UserPromptSubmit", AgentPhase.working),
        ("PreToolUse", .working),
        ("PermissionRequest", .waitingForApproval),
        ("Stop", .idle),
        ("StopFailure", .idle),
        ("SessionEnd", .ended),
    ])
    func lifecycleEventsSetPhase(name: String, expected: AgentPhase) {
        #expect(SessionReducer.phase(after: event(name), current: .idle) == expected)
    }

    @Test(arguments: [
        ("permission_prompt", AgentPhase.waitingForApproval),
        ("agent_needs_input", .needsInput),
        ("elicitation_dialog", .needsInput),
        ("elicitation_url_dialog", .needsInput),
        ("idle_prompt", .idle),
    ])
    func notificationTypesSetPhase(type: String, expected: AgentPhase) {
        let notification = event("Notification", notification: type)
        #expect(SessionReducer.phase(after: notification, current: .working) == expected)
    }

    @Test(arguments: ["auth_success", "agent_completed", "plugin_notification", ""])
    func informationalNotificationsKeepPhase(type: String) {
        let notification = event("Notification", notification: type)
        #expect(SessionReducer.phase(after: notification, current: .working) == nil)
    }

    @Test func notificationWithoutTypeKeepsPhase() {
        #expect(SessionReducer.phase(after: event("Notification"), current: .needsInput) == nil)
    }

    @Test(arguments: ["SubagentStop", "PostToolUse", "SomethingNew"])
    func unknownEventsKeepPhase(name: String) {
        #expect(SessionReducer.phase(after: event(name), current: .waitingForApproval) == nil)
    }

    @Test func approvalWaitClearsOnNextToolCall() {
        var sessions: [String: AgentSession] = [:]
        let now = Date(timeIntervalSince1970: 1_000)
        SessionReducer.apply(event("PermissionRequest"), to: &sessions, now: now)
        #expect(sessions["s"]?.phase == .waitingForApproval)
        SessionReducer.apply(event("PreToolUse"), to: &sessions, now: now)
        #expect(sessions["s"]?.phase == .working)
    }

    @Test func firstEventWithoutPhaseStartsAsWorking() {
        var sessions: [String: AgentSession] = [:]
        let start = Date(timeIntervalSince1970: 0)
        SessionReducer.apply(event("SubagentStop"), to: &sessions, now: start)
        #expect(sessions["s"]?.phase == .working)
    }
}
