import Foundation
import Testing
@testable import NotchCore

@Suite struct UsageSummaryTests {
    private typealias F = UsageFixtures

    private func summary(
        _ entries: [TokenEntry], hits: [LimitHit] = [], now: String
    ) -> UsageSummary {
        UsageSummary.make(
            entries: entries, hits: hits, plan: nil, now: F.date(now), calendar: F.utc)
    }

    @Test func splitsTodayAndWeekPerModel() {
        let result = summary([
            F.entry("a", at: "2026-12-17T09:00:00.000Z", tokens: 100),
            F.entry("b", at: "2026-12-17T00:00:00.000Z", model: "claude-sonnet-5-5", tokens: 50),
            F.entry("c", at: "2026-12-16T23:59:59.999Z", tokens: 7),
            F.entry("d", at: "2026-12-10T12:00:00.001Z", tokens: 3),
            F.entry("e", at: "2026-12-10T12:00:00.000Z", tokens: 1000),
        ], now: "2026-12-17T12:00:00.000Z")
        #expect(result.today.total == 150)
        #expect(result.week.total == 160)
        #expect(result.week.byModel.map(\.model) == ["claude-opus-5-5", "claude-sonnet-5-5"])
        #expect(result.week.byModel.map(\.tokens) == [110, 50])
    }

    @Test func ignoresEntriesFromTheFuture() {
        let result = summary([
            F.entry("a", at: "2026-12-17T12:00:00.000Z"),
            F.entry("skewed", at: "2026-12-17T12:00:00.001Z"),
        ], now: "2026-12-17T12:00:00.000Z")
        #expect(result.today.total == 100)
    }

    @Test func emptyInputHasNoBlock() {
        let result = summary([], now: "2026-12-17T12:00:00.000Z")
        #expect(result.block == nil)
        #expect(result.today.total == 0)
        #expect(result.week.byModel.isEmpty)
    }

    @Test func estimatesBlockFromFirstRequestFlooredToHour() throws {
        let result = summary([
            F.entry("old", at: "2026-12-17T02:10:00.000Z"),
            F.entry("a", at: "2026-12-17T08:45:00.000Z"),
            F.entry("b", at: "2026-12-17T12:59:59.000Z"),
        ], now: "2026-12-17T12:59:59.500Z")
        let block = try #require(result.block)
        #expect(block.start == F.date("2026-12-17T08:00:00.000Z"))
        #expect(block.end == F.date("2026-12-17T13:00:00.000Z"))
        #expect(block.tokens.total == 200)
    }

    @Test func blockClosesAtExactlyFiveHours() {
        let result = summary(
            [F.entry("a", at: "2026-12-17T08:45:00.000Z")], now: "2026-12-17T13:00:00.000Z")
        #expect(result.block == nil)
    }

    @Test func requestAtBlockEndOpensNewBlock() throws {
        let result = summary([
            F.entry("a", at: "2026-12-17T08:45:00.000Z"),
            F.entry("b", at: "2026-12-17T13:00:00.000Z"),
        ], now: "2026-12-17T13:30:00.000Z")
        let block = try #require(result.block)
        #expect(block.start == F.date("2026-12-17T13:00:00.000Z"))
        #expect(block.tokens.total == 100)
    }

    @Test func activeLimitsKeepLatestUnexpiredResetPerWindow() {
        let now = F.date("2026-12-10T08:00:00.000Z")
        func hit(_ window: LimitWindow, resets: String) -> LimitHit {
            LimitHit(date: F.date("2026-12-10T06:00:00.000Z"), window: window,
                     resetsAt: F.date(resets))
        }
        let limits = UsageSummary.activeLimits(hits: [
            hit(.sevenDay, resets: "2026-12-14T13:00:00.000Z"),
            hit(.sevenDay, resets: "2026-12-14T12:00:00.000Z"),
            hit(.fiveHour, resets: "2026-12-10T08:00:00.000Z"),
            hit(.fiveHour, resets: "2026-12-10T07:00:00.000Z"),
        ], now: now)
        #expect(limits == [.sevenDay: F.date("2026-12-14T13:00:00.000Z")])
    }

    @Test func serverResetSetsTheBlockWindow() throws {
        let reset = F.date("2026-12-17T15:40:00.000Z")
        let hit = LimitHit(
            date: F.date("2026-12-17T12:00:00.000Z"), window: .fiveHour, resetsAt: reset)
        let result = summary([
            F.entry("before", at: "2026-12-17T10:39:59.000Z"),
            F.entry("inside", at: "2026-12-17T10:40:00.000Z"),
        ], hits: [hit], now: "2026-12-17T12:30:00.000Z")
        let block = try #require(result.block)
        #expect(block.start == F.date("2026-12-17T10:40:00.000Z"))
        #expect(block.end == reset)
        #expect(block.tokens.total == 100)
        #expect(result.limits[.fiveHour] == reset)
    }
}
