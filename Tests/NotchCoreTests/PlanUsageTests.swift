import Foundation
import Testing
@testable import NotchCore

@Suite struct PlanUsageTests {
    @Test func takesNewestSampleWhole() throws {
        let json = #"{"version":2,"samples":["#
            + #"{"t":1797600000000,"org":"old","u":{"fh":100,"sd":99}},"#
            + #"{"t":1797700000000,"org":"new","u":{"sd":12}},"#
            + #"{"t":1797650000000,"org":"old","u":{"fh":14,"sd":100}}]}"#
        let plan = try #require(try PlanUsageFile.latest(from: Data(json.utf8)))
        #expect(plan.sampledAt == Date(timeIntervalSince1970: 1_797_700_000))
        #expect(plan.fiveHourPercent == nil)
        #expect(plan.sevenDayPercent == 12)
    }

    @Test func noSamplesIsNil() throws {
        #expect(try PlanUsageFile.latest(from: Data(#"{"version":2,"samples":[]}"#.utf8)) == nil)
    }

    @Test func rejectsOtherVersions() {
        #expect(throws: PlanUsageFile.ReadError.unsupportedVersion(nil)) {
            try PlanUsageFile.latest(from: Data(#"{"samples":[]}"#.utf8))
        }
    }

    @Test func rejectsMalformedFile() {
        #expect(throws: PlanUsageFile.ReadError.malformed) {
            try PlanUsageFile.latest(from: Data("{".utf8))
        }
    }
}
