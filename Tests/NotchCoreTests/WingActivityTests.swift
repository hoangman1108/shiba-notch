import Foundation
import NotchCore
import Testing

struct WingActivityTests {
    private func session(_ id: String, _ phase: AgentPhase) -> AgentSession {
        AgentSession(
            id: id, cwd: "/tmp/\(id)", phase: phase, lastEventAt: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func noSessionsShowsNoWings() {
        #expect(WingActivity.current(for: []) == nil)
    }

    @Test func idleAndEndedSessionsShowNoWings() {
        let sessions = [session("a", .idle), session("b", .ended)]
        #expect(WingActivity.current(for: sessions) == nil)
    }

    @Test func approvalOutranksInputAndWork() {
        let sessions = [
            session("a", .working), session("b", .needsInput),
            session("c", .waitingForApproval), session("d", .waitingForApproval),
        ]
        let expected = WingActivity.session(phase: .waitingForApproval, count: 2)
        #expect(WingActivity.current(for: sessions) == expected)
    }

    @Test func inputOutranksWork() {
        let sessions = [session("a", .working), session("b", .needsInput)]
        #expect(WingActivity.current(for: sessions) == .session(phase: .needsInput, count: 1))
    }

    @Test func workingCountsOnlyWorkingSessions() {
        let sessions = [session("a", .working), session("b", .working), session("c", .idle)]
        #expect(WingActivity.current(for: sessions) == .session(phase: .working, count: 2))
    }
}
