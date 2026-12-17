import Foundation
import Testing

@testable import NotchCore

@Suite struct OrderedJSONTests {
    private func roundTrip(_ text: String, indent: String = "  ") throws -> String {
        try OrderedJSON.parse(Data(text.utf8)).formatted(indent: indent)
    }

    @Test func printsLikeJSONStringifySoClaudeWrittenFilesRoundTrip() throws {
        let text = """
            {
              "zeta": 1,
              "alpha": [
                true,
                null,
                -0.5e+10,
                "tab\\tquote\\"slash/ é 🐕 \\u001b"
              ],
              "empty": {},
              "none": [],
              "nested": {
                "b": 130,
                "a": 2.50
              }
            }
            """
        #expect(try roundTrip(text) == text)
    }

    @Test func keepsTabIndentAndDetectsIt() throws {
        let text = "{\n\t\"a\": [\n\t\t1\n\t]\n}"
        let indent = OrderedJSON.detectIndent(in: Data(text.utf8))
        #expect(indent == "\t")
        #expect(try roundTrip(text, indent: indent) == text)
    }

    @Test func detectIndentDefaultsToTwoSpacesForCompactFiles() {
        #expect(OrderedJSON.detectIndent(in: Data(#"{"a":1}"#.utf8)) == "  ")
    }

    @Test func decodesEscapesAndSurrogatePairs() throws {
        let value = try OrderedJSON.parse(Data(#"["🐕", "\/", "é"]"#.utf8))
        #expect(value == .array([.string("🐕"), .string("/"), .string("é")]))
    }

    @Test func keepsDuplicateKeysInOrder() throws {
        let value = try OrderedJSON.parse(Data(#"{"a": 1, "b": 2, "a": 3}"#.utf8))
        #expect(value == .object([.init("a", .number("1")), .init("b", .number("2")),
                                  .init("a", .number("3"))]))
        #expect(value["a"] == .number("1"))
    }

    @Test(arguments: [
        ("{\"a\": 1,}", 1, 9),
        ("{\n  \"a\": tru\n}", 2, 8),
        ("[1 2]", 1, 4),
        ("\"open", 1, 6),
        ("01", 1, 2),
        ("1.", 1, 3),
        ("{} {}", 1, 4),
        ("", 1, 1),
    ])
    func rejectsInvalidJSONWithAPosition(text: String, line: Int, column: Int) {
        #expect {
            try OrderedJSON.parse(Data(text.utf8))
        } throws: { error in
            guard let error = error as? OrderedJSONError else { return false }
            return error.line == line && error.column == column
        }
    }

    @Test func rejectsRawControlCharactersInStrings() {
        #expect(throws: OrderedJSONError.self) {
            try OrderedJSON.parse(Data("[\"a\nb\"]".utf8))
        }
    }

    @Test(arguments: [#"["\ud800"]"#, #"["\ud800\u0041"]"#, #"["\udc00"]"#])
    func refusesUnpairedSurrogatesInsteadOfRewritingThem(text: String) {
        #expect(throws: OrderedJSONError.self) { try OrderedJSON.parse(Data(text.utf8)) }
    }

    @Test func stopsAtAbsurdNesting() {
        let deep = String(repeating: "[", count: 150) + String(repeating: "]", count: 150)
        #expect(throws: OrderedJSONError.self) { try OrderedJSON.parse(Data(deep.utf8)) }
    }

    @Test func subscriptSetAppendsReplacesAndRemoves() {
        var value = OrderedJSON.object([.init("a", .number("1"))])
        value["b"] = .bool(true)
        value["a"] = .null
        #expect(value == .object([.init("a", .null), .init("b", .bool(true))]))
        value["a"] = nil
        #expect(value == .object([.init("b", .bool(true))]))
    }
}
