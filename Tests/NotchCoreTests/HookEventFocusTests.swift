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

    @Test func partialFocusDecodesWithMissingFieldsNil() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"s","cwd":"/p","focus":{}}"#
        #expect(try HookEvent.decode(Data(json.utf8)).focus == FocusTarget())
    }

    @Test func payloadWithoutFocusDecodes() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"s","cwd":"/p"}"#
        #expect(try HookEvent.decode(Data(json.utf8)).focus == nil)
    }
}
