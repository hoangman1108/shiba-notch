import Foundation
import Testing

@testable import NotchCore

@Suite struct HookEventFocusTests {
    @Test func focusFieldsDecode() throws {
        let json = #"""
            {"hook_event_name":"Stop","session_id":"s","cwd":"/p","focus":{
            "host_session_id":"local_x","entrypoint":"claude-desktop",
            "term_program":"ghostty","tmux_pane":"%4"}}
            """#
        let event = try HookEvent.decode(Data(json.utf8))
        #expect(event.focus == FocusTarget(
            hostSessionId: "local_x",
            entrypoint: "claude-desktop",
            termProgram: "ghostty",
            tmuxPane: "%4"
        ))
    }

    @Test func messagingFieldsDecode() throws {
        let json = #"""
            {"hook_event_name":"Stop","session_id":"s","cwd":"/p","focus":{
            "messaging_socket":"/tmp/cc-socks/42.sock","messaging_token":"tok-secret"}}
            """#
        let focus = try #require(try HookEvent.decode(Data(json.utf8)).focus)
        #expect(focus.messagingSocket == "/tmp/cc-socks/42.sock")
        #expect(focus.messagingToken == "tok-secret")
    }

    /// The snapshot endpoint encodes sessions; the token must never leave the process.
    @Test func encodingASessionLeavesTheTokenOut() throws {
        let focus = FocusTarget(
            messagingSocket: "/tmp/cc-socks/42.sock", messagingToken: "tok-secret")
        let session = AgentSession(
            id: "s", cwd: "/p", phase: .idle, lastEventAt: Date(timeIntervalSince1970: 0),
            focus: focus
        )
        let text = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        #expect(!text.contains("tok-secret"))
        #expect(!text.contains("messaging_token"))
        #expect(text.contains("cc-socks"))
    }

    @Test func mergeKeepsMessagingFieldsAnEventLeftOut() {
        let old = FocusTarget(messagingSocket: "/tmp/cc-socks/1.sock", messagingToken: "a")
        #expect(old.merged(with: FocusTarget(tmuxPane: "%1")) == FocusTarget(
            tmuxPane: "%1", messagingSocket: "/tmp/cc-socks/1.sock", messagingToken: "a"
        ))
        let newer = FocusTarget(messagingSocket: "/tmp/cc-socks/2.sock", messagingToken: "b")
        #expect(old.merged(with: newer) == newer)
    }

    @Test func partialFocusDecodesWithMissingFieldsNil() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"s","cwd":"/p","focus":{}}"#
        #expect(try HookEvent.decode(Data(json.utf8)).focus == FocusTarget())
    }

    @Test func payloadWithoutFocusDecodes() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"s","cwd":"/p"}"#
        #expect(try HookEvent.decode(Data(json.utf8)).focus == nil)
    }
}
