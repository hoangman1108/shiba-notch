import Foundation
import Testing

@testable import NotchCore

@Suite struct DenyNoteTests {
    private func decision(_ data: Data) throws -> NSDictionary {
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let output = try #require(object["hookSpecificOutput"] as? NSDictionary)
        #expect(output["hookEventName"] as? String == "PermissionRequest")
        return try #require(output["decision"] as? NSDictionary)
    }

    @Test func noteGoesBackAsTheDenyMessage() throws {
        let data = HookServer.hookResponse(for: .denyWithNote("use pnpm, not npm"))

        let expected: NSDictionary = [
            "behavior": "deny", "message": "Denied from ShibaNotch: use pnpm, not npm",
        ]
        #expect(try decision(data) == expected)
    }

    @Test(arguments: [
        #"say "hi" then \n literally"#,
        "line one\nline two\ttabbed",
        "🐕 ünïcödé — 中文",
        #"</script>{"behavior":"allow"}"#,
        "back\\slash at the end\\",
    ])
    func typedTextSurvivesEncodingByteForByte(note: String) throws {
        let data = HookServer.hookResponse(for: .denyWithNote(note))

        let message = try decision(data)["message"] as? String
        #expect(message == "Denied from ShibaNotch: \(note)")
        #expect(try decision(data)["behavior"] as? String == "deny")
    }

    @Test(arguments: ["", "   ", "\n\t "])
    func blankNoteIsAPlainDeny(note: String) {
        #expect(DenyNote.message(for: note) == "Denied from ShibaNotch")
        let parsed = try? JSONSerialization.jsonObject(
            with: HookServer.hookResponse(for: .denyWithNote(note))) as? NSDictionary
        let plain = try? JSONSerialization.jsonObject(
            with: HookServer.hookResponse(for: .deny)) as? NSDictionary
        #expect(parsed == plain)
    }

    @Test func noteIsTrimmedAndCapped() {
        let long = String(repeating: "a", count: TypedNote.maxCharacters + 50)

        #expect(DenyNote.message(for: "  why \n") == "Denied from ShibaNotch: why")
        #expect(TypedNote.trimmed(long)?.count == TypedNote.maxCharacters)
    }

    @Test func plainDenyBytesAreUnchanged() {
        let expected = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","#
            + #""decision":{"behavior":"deny","message":"Denied from ShibaNotch"}}}"#
        #expect(HookServer.hookResponse(for: .deny) == Data(expected.utf8))
    }

    @Test func aTypedAnswerNeverDecidesAPermission() {
        #expect(HookServer.hookResponse(for: .typedAnswer("yes")) == Data("{}".utf8))
    }

    @Test func aNoteNeverAnswersAQuestion() {
        let response = HookServer.questionResponse(
            for: .denyWithNote("Blue"), toolInput: QuestionFixtures.input())
        #expect(response == Data("{}".utf8))
    }
}

@Suite struct TypedAnswerTests {
    @Test func typedTextBecomesTheAnswer() throws {
        let input = QuestionFixtures.input()

        let data = HookServer.questionResponse(
            for: .typedAnswer(#" Teal, and a "quoted" word "#), toolInput: input)

        let answers = try QuestionFixtures.decode(data)["hookSpecificOutput"]?["updatedInput"]?[
            "answers"]
        #expect(answers == .object(["Which color?": .string(#"Teal, and a "quoted" word"#)]))
        #expect(
            try QuestionFixtures.decode(data)["hookSpecificOutput"]?["permissionDecision"]
                == .string("allow"))
    }

    @Test func blankTypedAnswerFallsBackToClaude() {
        let data = HookServer.questionResponse(for: .typedAnswer("  "), toolInput: .null)
        #expect(data == Data("{}".utf8))
        #expect(
            AskedQuestion.hookResponse(typedAnswer: " \n", toolInput: QuestionFixtures.input())
                == nil)
    }

    @Test func typedAnswerNeedsAQuestionTheNotchCouldShow() {
        let input = QuestionFixtures.input(question: " ")
        #expect(AskedQuestion.hookResponse(typedAnswer: "Teal", toolInput: input) == nil)
    }
}
