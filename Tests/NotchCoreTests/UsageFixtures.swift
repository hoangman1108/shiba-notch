import Foundation
@testable import NotchCore

/// Transcript lines shaped like Claude Code's, with placeholder content only.
enum UsageFixtures {
    static func assistant(
        id: String, request: String = "req", at time: String,
        model: String = "claude-opus-5-5", input: Int = 10, output: Int = 20,
        cacheWrite: Int = 30, cacheRead: Int = 40
    ) -> String {
        #"{"parentUuid":"p","isSidechain":false,"message":{"model":"\#(model)","id":"\#(id)","#
            + #""type":"message","role":"assistant","content":[{"type":"text","text":"x"}],"#
            + #""usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(cacheWrite),"#
            + #""cache_read_input_tokens":\#(cacheRead),"output_tokens":\#(output),"#
            + #""service_tier":"standard"}},"requestId":"\#(request)","type":"assistant","#
            + #""uuid":"u","timestamp":"\#(time)","sessionId":"s"}"#
    }

    static func limit(at time: String, window: String, resetsAt: Int) -> String {
        #"{"message":{"model":"<synthetic>","id":"m","type":"message","role":"assistant","#
            + #""content":[{"type":"text","text":"limit"}],"usage":{"input_tokens":0,"#
            + #""output_tokens":0}},"type":"assistant","timestamp":"\#(time)","#
            + #""error":"rate_limit","isApiErrorMessage":true,"quotaLimits":{"status":"rejected","#
            + #""resetsAt":\#(resetsAt),"rateLimitType":"\#(window)"}}"#
    }

    static let user = #"{"type":"user","message":{"role":"user","content":"hi"},"#
        + #""timestamp":"2026-12-17T10:00:00.000Z"}"#

    static func date(_ text: String) -> Date {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? Date(timeIntervalSince1970: 0)
    }

    static func entry(_ id: String, at time: String, model: String = "claude-opus-5-5",
                      tokens: Int = 100) -> TokenEntry {
        TokenEntry(key: id, date: date(time), model: model,
                   input: tokens, output: 0, cacheWrite: 0, cacheRead: 0)
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
}
