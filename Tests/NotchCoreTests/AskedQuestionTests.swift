import Foundation
import Testing

@testable import NotchCore

enum QuestionFixtures {
    static func input(
        question: String = "Which color?",
        options: [JSONValue] = [label("Red"), label("Blue")],
        multiSelect: JSONValue? = .bool(false),
        extra: [String: JSONValue] = [:]
    ) -> JSONValue {
        var entry: [String: JSONValue] = [
            "question": .string(question),
            "header": .string("Color"),
            "options": .array(options),
        ]
        entry["multiSelect"] = multiSelect
        return .object(["questions": .array([.object(entry)])].merging(extra) { old, _ in old })
    }

    static func label(_ text: String) -> JSONValue {
        .object(["label": .string(text), "description": .string("Choose \(text)")])
    }

    static func decode(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }
}

@Suite struct AskedQuestionTests {
    @Test func singleChoiceQuestionGetsChips() {
        let asked = AskedQuestion.chipEligible(from: QuestionFixtures.input())

        let expected = AskedQuestion(
            question: "Which color?",
            header: "Color",
            options: ["Red", "Blue"]
        )
        #expect(asked == expected)
    }

    @Test func missingMultiSelectCountsAsSingleChoice() {
        #expect(AskedQuestion.chipEligible(from: QuestionFixtures.input(multiSelect: nil)) != nil)
    }

    @Test func multiSelectIsLeftToClaude() {
        let input = QuestionFixtures.input(multiSelect: .bool(true))

        #expect(AskedQuestion.chipEligible(from: input) == nil)
    }

    @Test func severalQuestionsAreLeftToClaude() {
        let one = QuestionFixtures.input()["questions"]?.firstElement ?? .null
        let input = JSONValue.object(["questions": .array([one, one])])

        #expect(AskedQuestion.chipEligible(from: input) == nil)
    }

    @Test(arguments: [
        [JSONValue](),
        [QuestionFixtures.label("Red"), .object(["description": .string("no label")])],
        [QuestionFixtures.label("Red"), QuestionFixtures.label("  ")],
        [QuestionFixtures.label("Red"), QuestionFixtures.label("Red")],
    ])
    func malformedOptionsAreLeftToClaude(options: [JSONValue]) {
        #expect(AskedQuestion.chipEligible(from: QuestionFixtures.input(options: options)) == nil)
    }

    @Test func blankQuestionOrMissingInputIsLeftToClaude() {
        #expect(AskedQuestion.chipEligible(from: QuestionFixtures.input(question: " ")) == nil)
        #expect(AskedQuestion.chipEligible(from: nil) == nil)
        #expect(AskedQuestion.chipEligible(from: .string("questions")) == nil)
    }

    @Test func answerEchoesTheInputAndAddsAnswers() throws {
        let input = QuestionFixtures.input(extra: ["metadata": .object(["source": .string("x")])])

        let data = try #require(AskedQuestion.hookResponse(answer: "Blue", toolInput: input))

        guard case .object(var expectedInput) = input else { throw TestFailure() }
        expectedInput["answers"] = .object(["Which color?": .string("Blue")])
        let expected: JSONValue = .object([
            "hookSpecificOutput": .object([
                "hookEventName": .string("PreToolUse"),
                "permissionDecision": .string("allow"),
                "updatedInput": .object(expectedInput),
            ])
        ])
        #expect(try QuestionFixtures.decode(data) == expected)
    }

    @Test func answersKeyUsesTheQuestionTextExactlyAsSent() throws {
        let input = QuestionFixtures.input(question: "  Which color?\n")

        let data = try #require(AskedQuestion.hookResponse(answer: "Red", toolInput: input))

        let answers = try QuestionFixtures.decode(data)["hookSpecificOutput"]?["updatedInput"]?[
            "answers"]
        #expect(answers == .object(["  Which color?\n": .string("Red")]))
    }

    @Test func labelsKeepTheirExactTextForChipsAndAnswers() throws {
        let input = QuestionFixtures.input(options: [
            QuestionFixtures.label("Red "), QuestionFixtures.label("Red"),
        ])

        #expect(AskedQuestion.chipEligible(from: input)?.options == ["Red ", "Red"])
        let data = try #require(AskedQuestion.hookResponse(answer: "Red ", toolInput: input))
        let answers = try QuestionFixtures.decode(data)["hookSpecificOutput"]?["updatedInput"]?[
            "answers"]
        #expect(answers == .object(["Which color?": .string("Red ")]))
    }

    @Test(arguments: ["Green", "", "red"])
    func answerThatIsNotAnOptionIsRefused(answer: String) {
        let input = QuestionFixtures.input()

        #expect(AskedQuestion.hookResponse(answer: answer, toolInput: input) == nil)
    }
}

private struct TestFailure: Error {}

extension JSONValue {
    fileprivate var firstElement: JSONValue? {
        guard case .array(let items) = self else { return nil }
        return items.first
    }
}
