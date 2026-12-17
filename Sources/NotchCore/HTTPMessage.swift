import Foundation

struct HTTPRequest: Equatable, Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

struct HTTPResponse: Equatable, Sendable {
    let status: Int
    let body: Data

    static func json(_ status: Int, _ body: Data) -> HTTPResponse {
        HTTPResponse(status: status, body: body)
    }

    static func error(_ status: Int, _ message: String) -> HTTPResponse {
        let object = ["error": message]
        let body =
            (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            ?? Data("{}".utf8)
        return HTTPResponse(status: status, body: body)
    }

    func serialized() -> Data {
        let head =
            "HTTP/1.1 \(status) \(Self.reason(for: status))\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Connection: close\r\n\r\n"
        return Data(head.utf8) + body
    }

    static func reason(for status: Int) -> String {
        switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 413: "Content Too Large"
        case 415: "Unsupported Media Type"
        case 501: "Not Implemented"
        case 503: "Service Unavailable"
        default: "Internal Server Error"
        }
    }
}

struct HTTPParseError: Error, Equatable {
    let status: Int
    let message: String
}

enum HTTPParseResult: Equatable {
    case incomplete
    case complete(HTTPRequest)
}

/// Parses one HTTP/1.1 request from the bytes received so far. Only `Content-Length` bodies;
/// the hook script never sends chunked bodies.
enum HTTPRequestParser {
    static let maxRequestBytes = 1 << 20
    private static let headerTerminator = Data("\r\n\r\n".utf8)

    static func parse(_ buffer: Data) throws(HTTPParseError) -> HTTPParseResult {
        guard let end = buffer.range(of: headerTerminator) else {
            if buffer.count > maxRequestBytes { throw tooLarge }
            return .incomplete
        }
        let headBytes = buffer[buffer.startIndex..<end.lowerBound]
        guard let head = String(data: headBytes, encoding: .utf8) else {
            throw HTTPParseError(status: 400, message: "request head is not UTF-8")
        }
        var lines = head.components(separatedBy: "\r\n")
        let (method, path) = try parseRequestLine(lines.removeFirst())
        let headers = try parseHeaders(lines)
        if headers["transfer-encoding"] != nil {
            throw HTTPParseError(status: 501, message: "Transfer-Encoding is not supported")
        }
        let length = try contentLength(headers)
        let headCount = end.upperBound - buffer.startIndex
        if length > maxRequestBytes - headCount { throw tooLarge }
        let bodyStart = end.upperBound
        guard buffer.endIndex - bodyStart >= length else { return .incomplete }
        let body = Data(buffer[bodyStart..<(bodyStart + length)])
        return .complete(HTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    private static var tooLarge: HTTPParseError {
        HTTPParseError(status: 413, message: "request exceeds \(maxRequestBytes) bytes")
    }

    private static func parseRequestLine(_ line: String) throws(HTTPParseError) -> (String, String)
    {
        let parts = line.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, parts[1].hasPrefix("/"),
            parts[2].hasPrefix("HTTP/1.")
        else {
            throw HTTPParseError(status: 400, message: "malformed request line: \(line)")
        }
        let target = parts[1]
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        return (String(parts[0]), path)
    }

    private static func parseHeaders(_ lines: [String]) throws(HTTPParseError) -> [String: String] {
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else {
                throw HTTPParseError(status: 400, message: "malformed header line: \(line)")
            }
            let name = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let existing = headers[name], existing != value {
                throw HTTPParseError(status: 400, message: "conflicting \(name) headers")
            }
            headers[name] = value
        }
        return headers
    }

    private static func contentLength(_ headers: [String: String]) throws(HTTPParseError) -> Int {
        guard let raw = headers["content-length"] else { return 0 }
        guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && $0.isNumber }), let length = Int(raw)
        else {
            throw HTTPParseError(status: 400, message: "invalid Content-Length: \(raw)")
        }
        return length
    }
}
