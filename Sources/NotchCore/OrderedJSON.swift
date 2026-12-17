import Foundation

/// A JSON tree that keeps object key order and each number's literal text, so a settings file
/// can be changed and written back without reshuffling or reformatting the parts left alone.
public enum OrderedJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([OrderedJSON])
    case object([Member])

    public struct Member: Equatable, Sendable {
        public var key: String
        public var value: OrderedJSON

        public init(_ key: String, _ value: OrderedJSON) {
            self.key = key
            self.value = value
        }
    }

    /// The first member named `key`; setting a missing key appends it, setting nil removes it.
    public subscript(key: String) -> OrderedJSON? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.first { $0.key == key }?.value
        }
        set {
            guard case .object(var members) = self else { return }
            let index = members.firstIndex { $0.key == key }
            switch (index, newValue) {
            case let (index?, value?): members[index].value = value
            case let (nil, value?): members.append(Member(key, value))
            case let (index?, nil): members.remove(at: index)
            case (nil, nil): return
            }
            self = .object(members)
        }
    }

    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    public var arrayValue: [OrderedJSON]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    public var isObject: Bool {
        if case .object = self { return true }
        return false
    }
}

public struct OrderedJSONError: Error, Equatable, CustomStringConvertible {
    public let message: String
    public let line: Int
    public let column: Int

    public var description: String { "\(message) at line \(line), column \(column)" }
}

extension OrderedJSON {
    public static func parse(_ data: Data) throws(OrderedJSONError) -> OrderedJSON {
        var parser = Parser(bytes: Array(data))
        return try parser.parseDocument()
    }
}

private struct Parser {
    let bytes: [UInt8]
    var index = 0
    var depth = 0

    private static let maxDepth = 100

    init(bytes: [UInt8]) {
        self.bytes = bytes
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { index = 3 }
    }

    mutating func parseDocument() throws(OrderedJSONError) -> OrderedJSON {
        skipWhitespace()
        let value = try parseValue()
        skipWhitespace()
        guard index == bytes.count else { throw error("Unexpected text after the JSON value") }
        return value
    }

    private mutating func parseValue() throws(OrderedJSONError) -> OrderedJSON {
        guard let byte = peek() else { throw error("Unexpected end of file") }
        switch byte {
        case UInt8(ascii: "{"): return try nested { (parser) throws(OrderedJSONError) in
            try parser.parseObject()
        }
        case UInt8(ascii: "["): return try nested { (parser) throws(OrderedJSONError) in
            try parser.parseArray()
        }
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expectLiteral("true"); return .bool(true)
        case UInt8(ascii: "f"): try expectLiteral("false"); return .bool(false)
        case UInt8(ascii: "n"): try expectLiteral("null"); return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return try parseNumber()
        default: throw error("Unexpected character '\(Character(UnicodeScalar(byte)))'")
        }
    }

    private mutating func nested(
        _ body: (inout Parser) throws(OrderedJSONError) -> OrderedJSON
    ) throws(OrderedJSONError) -> OrderedJSON {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maxDepth else { throw error("Nested too deeply") }
        return try body(&self)
    }

    private mutating func parseObject() throws(OrderedJSONError) -> OrderedJSON {
        index += 1
        var members: [OrderedJSON.Member] = []
        skipWhitespace()
        if peek() == UInt8(ascii: "}") {
            index += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard peek() == UInt8(ascii: "\"") else { throw error("Expected a quoted key") }
            let key = try parseString()
            skipWhitespace()
            try expect(":")
            skipWhitespace()
            members.append(OrderedJSON.Member(key, try parseValue()))
            skipWhitespace()
            if try endOfContainer("}") { return .object(members) }
        }
    }

    private mutating func parseArray() throws(OrderedJSONError) -> OrderedJSON {
        index += 1
        var elements: [OrderedJSON] = []
        skipWhitespace()
        if peek() == UInt8(ascii: "]") {
            index += 1
            return .array(elements)
        }
        while true {
            skipWhitespace()
            elements.append(try parseValue())
            skipWhitespace()
            if try endOfContainer("]") { return .array(elements) }
        }
    }

    /// Consumes a comma (more to come) or the closing bracket (done).
    private mutating func endOfContainer(_ close: Unicode.Scalar) throws(OrderedJSONError) -> Bool {
        switch peek() {
        case UInt8(ascii: ","):
            index += 1
            return false
        case UInt8(ascii: close):
            index += 1
            return true
        default:
            throw error("Expected ',' or '\(close)'")
        }
    }

    private mutating func parseString() throws(OrderedJSONError) -> String {
        index += 1
        var utf8: [UInt8] = []
        while let byte = peek() {
            index += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: utf8, as: UTF8.self)
            case UInt8(ascii: "\\"):
                try parseEscape(into: &utf8)
            case 0..<0x20:
                index -= 1
                throw error("Unescaped control character in a string")
            default:
                utf8.append(byte)
            }
        }
        throw error("Unterminated string")
    }

    private mutating func parseEscape(into utf8: inout [UInt8]) throws(OrderedJSONError) {
        guard let byte = peek() else { throw error("Unterminated string") }
        index += 1
        let simple: [UInt8: UInt8] = [
            UInt8(ascii: "\""): UInt8(ascii: "\""), UInt8(ascii: "\\"): UInt8(ascii: "\\"),
            UInt8(ascii: "/"): UInt8(ascii: "/"), UInt8(ascii: "b"): 0x08,
            UInt8(ascii: "f"): 0x0C, UInt8(ascii: "n"): 0x0A,
            UInt8(ascii: "r"): 0x0D, UInt8(ascii: "t"): 0x09,
        ]
        if let mapped = simple[byte] {
            utf8.append(mapped)
            return
        }
        guard byte == UInt8(ascii: "u") else { throw error("Unknown escape '\\\(byte)'") }
        var scalarValue = try parseHex4()
        // A lone surrogate has no String form; refusing it beats silently rewriting the text.
        if (0xD800..<0xDC00).contains(scalarValue) {
            guard bytes[index...].starts(with: Array("\\u".utf8)) else {
                throw error("Unpaired surrogate escape")
            }
            index += 2
            let low = try parseHex4()
            guard (0xDC00..<0xE000).contains(low) else {
                throw error("Unpaired surrogate escape")
            }
            scalarValue = 0x10000 + ((scalarValue - 0xD800) << 10) + (low - 0xDC00)
        }
        guard let scalar = Unicode.Scalar(scalarValue) else {
            throw error("Unpaired surrogate escape")
        }
        utf8.append(contentsOf: Array(String(Character(scalar)).utf8))
    }

    private mutating func parseHex4() throws(OrderedJSONError) -> UInt32 {
        guard index + 4 <= bytes.count,
              let text = String(bytes: bytes[index..<index + 4], encoding: .ascii),
              let value = UInt32(text, radix: 16)
        else { throw error("Bad \\u escape") }
        index += 4
        return value
    }

    private mutating func parseNumber() throws(OrderedJSONError) -> OrderedJSON {
        let start = index
        if peek() == UInt8(ascii: "-") { index += 1 }
        if peek() == UInt8(ascii: "0") {
            index += 1
        } else if skipDigits() == 0 {
            throw error("Bad number")
        }
        if peek() == UInt8(ascii: ".") {
            index += 1
            if skipDigits() == 0 { throw error("Bad number") }
        }
        if peek() == UInt8(ascii: "e") || peek() == UInt8(ascii: "E") {
            index += 1
            if peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-") { index += 1 }
            if skipDigits() == 0 { throw error("Bad number") }
        }
        return .number(String(decoding: bytes[start..<index], as: UTF8.self))
    }

    private mutating func skipDigits() -> Int {
        var count = 0
        while let byte = peek(), (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
            index += 1
            count += 1
        }
        return count
    }

    private mutating func expectLiteral(_ literal: String) throws(OrderedJSONError) {
        let expected = Array(literal.utf8)
        guard bytes[index...].starts(with: expected) else { throw error("Unknown word") }
        index += expected.count
    }

    private mutating func expect(_ scalar: Unicode.Scalar) throws(OrderedJSONError) {
        guard peek() == UInt8(ascii: scalar) else { throw error("Expected '\(scalar)'") }
        index += 1
    }

    private mutating func skipWhitespace() {
        while let byte = peek(), [0x20, 0x09, 0x0A, 0x0D].contains(byte) { index += 1 }
    }

    private func peek() -> UInt8? {
        index < bytes.count ? bytes[index] : nil
    }

    private func error(_ message: String) -> OrderedJSONError {
        let before = bytes[..<min(index, bytes.count)]
        let line = before.count { $0 == 0x0A } + 1
        let lineStart = before.lastIndex(of: 0x0A).map { $0 + 1 } ?? 0
        let column = String(decoding: bytes[lineStart..<before.endIndex], as: UTF8.self).count + 1
        return OrderedJSONError(message: message, line: line, column: column)
    }
}

extension OrderedJSON {
    /// Prints the way `JSON.stringify(value, null, indent)` does, which is how Claude Code
    /// writes its settings, so a file it wrote comes back byte for byte.
    public func formatted(indent: String = "  ") -> String {
        var output = ""
        write(to: &output, indent: indent, level: 0)
        return output
    }

    /// The whitespace of the first indented line, or two spaces when nothing is indented.
    public static func detectIndent(in data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let leading = line.prefix { $0 == " " || $0 == "\t" }
            if !leading.isEmpty, leading.count < line.count { return String(leading) }
        }
        return "  "
    }

    private func write(to output: inout String, indent: String, level: Int) {
        switch self {
        case .null: output += "null"
        case .bool(let value): output += value ? "true" : "false"
        case .number(let text): output += text
        case .string(let value): Self.writeString(value, to: &output)
        case .array(let elements):
            writeContainer(elements, open: "[", close: "]", output: &output, indent: indent,
                           level: level) { element, output in
                element.write(to: &output, indent: indent, level: level + 1)
            }
        case .object(let members):
            writeContainer(members, open: "{", close: "}", output: &output, indent: indent,
                           level: level) { member, output in
                Self.writeString(member.key, to: &output)
                output += ": "
                member.value.write(to: &output, indent: indent, level: level + 1)
            }
        }
    }

    private func writeContainer<Item>(
        _ items: [Item], open: String, close: String, output: inout String, indent: String,
        level: Int, writeItem: (Item, inout String) -> Void
    ) {
        guard !items.isEmpty else {
            output += open + close
            return
        }
        let inner = "\n" + String(repeating: indent, count: level + 1)
        output += open
        for (offset, item) in items.enumerated() {
            output += (offset == 0 ? "" : ",") + inner
            writeItem(item, &output)
        }
        output += "\n" + String(repeating: indent, count: level) + close
    }

    private static func writeString(_ value: String, to output: inout String) {
        output += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            case "\u{00}"..."\u{1F}":
                output += String(format: "\\u%04x", scalar.value)
            default: output.unicodeScalars.append(scalar)
            }
        }
        output += "\""
    }
}
