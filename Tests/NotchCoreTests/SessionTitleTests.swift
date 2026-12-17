import Foundation
import Testing

@testable import NotchCore

@Suite struct SessionTitleTests {
    let custom = SessionTitle(text: "Harden notch git calls", source: .custom)
    let ai = SessionTitle(text: "Explore git helpers", source: .ai)

    func transcript(_ lines: [String]) throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("session-title-\(UUID().uuidString).jsonl")
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        return url.path
    }

    @Test func readsTheNewestCustomTitle() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"first prompt","sessionId":"s"}"#,
            #"{"parentUuid":null,"type":"user","message":{"content":"hi"}}"#,
            #"{"type":"custom-title","customTitle":"Tên session mới","sessionId":"s"}"#,
        ])
        let title = SessionTitle.read(transcriptAt: path)
        #expect(title == SessionTitle(text: "Tên session mới", source: .custom))
    }

    @Test func customTitleBeatsANewerAITitle() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"Renamed","sessionId":"s"}"#,
            #"{"type":"ai-title","aiTitle":"Generated","sessionId":"s"}"#,
        ])
        #expect(SessionTitle.read(transcriptAt: path)?.text == "Renamed")
    }

    @Test func fallsBackToAITitle() throws {
        let path = try transcript([#"{"type":"ai-title","sessionId":"s","aiTitle":" Generated "}"#])
        let title = SessionTitle.read(transcriptAt: path)
        #expect(title == SessionTitle(text: "Generated", source: .ai))
    }

    @Test func ignoresBlankTitlesAndBrokenLines() throws {
        let path = try transcript([
            #"{"type":"custom-title","customTitle":"Kept","sessionId":"s"}"#,
            #"{"type":"custom-title","customTitle":"   ","sessionId":"s"}"#,
            #"{"type":"custom-title","customTi"#,
        ])
        #expect(SessionTitle.read(transcriptAt: path)?.text == "Kept")
    }

    @Test func missingOrUntitledTranscriptReadsNil() throws {
        #expect(SessionTitle.read(transcriptAt: "/nonexistent/x.jsonl") == nil)
        let path = try transcript([#"{"type":"user","message":{"content":"hi"}}"#])
        #expect(SessionTitle.read(transcriptAt: path) == nil)
    }

    @Test func readsOnlyTheTail() throws {
        let filler = String(repeating: "x", count: 1024)
        let noise = Array(repeating: #"{"type":"user","pad":"\#(filler)"}"#, count: 300)
        let path = try transcript(
            [#"{"type":"custom-title","customTitle":"Too far back","sessionId":"s"}"#] + noise)
        #expect(SessionTitle.read(transcriptAt: path) == nil)
    }

    @Test func mergeTakesAnyFoundCustomTitle() {
        let renamed = SessionTitle(text: "Renamed", source: .custom)
        #expect(SessionTitle.merged(current: custom, found: renamed) == renamed)
        #expect(SessionTitle.merged(current: ai, found: custom) == custom)
        #expect(SessionTitle.merged(current: nil, found: custom) == custom)
    }

    @Test func mergeKeepsCustomOverAFoundAITitle() {
        #expect(SessionTitle.merged(current: custom, found: ai) == custom)
        #expect(SessionTitle.merged(current: nil, found: ai) == ai)
    }

    @Test func mergeKeepsCurrentWhenNothingFound() {
        #expect(SessionTitle.merged(current: custom, found: nil) == custom)
        #expect(SessionTitle.merged(current: nil, found: nil) == nil)
    }

    @Test func reducerKeepsTheTranscriptPath() throws {
        var sessions: [String: AgentSession] = [:]
        let now = Date(timeIntervalSince1970: 0)
        let first = HookEvent(
            hookEventName: "UserPromptSubmit", sessionId: "s", cwd: "/a/app",
            transcriptPath: "/t/s.jsonl")
        SessionReducer.apply(first, to: &sessions, now: now)
        let stop = HookEvent(hookEventName: "Stop", sessionId: "s", cwd: "/a/app")
        SessionReducer.apply(stop, to: &sessions, now: now)
        let session = try #require(sessions["s"])
        #expect(session.transcriptPath == "/t/s.jsonl")
        #expect(session.displayName == "app")
        var titled = session
        titled.title = custom
        #expect(titled.displayName == "Harden notch git calls")
    }

    @Test func decodesTranscriptPathFromTheHookPayload() throws {
        let json = #"{"hook_event_name":"Stop","session_id":"s","cwd":"/a","#
            + #""transcript_path":"/t.jsonl"}"#
        #expect(try HookEvent.decode(Data(json.utf8)).transcriptPath == "/t.jsonl")
    }
}
