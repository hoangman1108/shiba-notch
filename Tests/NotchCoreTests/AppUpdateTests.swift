import Foundation
import Testing

@testable import NotchCore

struct AppUpdateTests {
    @Test func downloadProgressIsAWholePercentNeverPastAHundred() {
        #expect(AppUpdate.downloading("2", received: 0, expected: 300)
            == .downloading("2", percent: 0))
        #expect(AppUpdate.downloading("2", received: 299, expected: 300)
            == .downloading("2", percent: 99))
        #expect(AppUpdate.downloading("2", received: 400, expected: 300)
            == .downloading("2", percent: 100))
    }

    @Test func unknownDownloadSizeShowsNoPercent() {
        let update = AppUpdate.downloading("2", received: 50, expected: 0)
        #expect(update == .downloading("2", percent: nil))
        #expect(update.detail(current: "1") == "Downloading…")
    }

    @Test func offersLeaveTheNotchWhenTheirTimeIsUpButWorkStays() {
        #expect(AppUpdate.available("2").showsBanner(isOffering: true))
        #expect(!AppUpdate.available("2").showsBanner(isOffering: false))
        #expect(!AppUpdate.failed(version: "2", reason: "").showsBanner(isOffering: false))
        for work in [
            AppUpdate.downloading("2", percent: 1), .installing("2"), .waiting("2", for: .chat),
        ] {
            #expect(work.showsBanner(isOffering: false))
        }
    }

    @Test func aCheckWithNothingToInstallNeverOpensTheNotch() {
        for quiet in [
            AppUpdate.idle, .checking, .upToDate, .failed(version: nil, reason: "offline"),
        ] {
            #expect(!quiet.showsBanner(isOffering: true))
        }
    }

    @Test func aRestartWaitsForWhateverItWouldCutOff() {
        #expect(RestartBlocker(hasApprovals: false, isChatAnswering: false, isRecording: false)
            == nil)
        #expect(RestartBlocker(hasApprovals: true, isChatAnswering: true, isRecording: true)
            == .approval)
        #expect(RestartBlocker(hasApprovals: false, isChatAnswering: true, isRecording: true)
            == .chat)
        #expect(RestartBlocker(hasApprovals: false, isChatAnswering: false, isRecording: true)
            == .recording)
    }

    @Test func everyOtherBannerComesBeforeAnUpdate() throws {
        let update = AppUpdate.available("2")
        let welcome = try #require(
            Welcome(isInstalled: true, alreadyShown: false, isConnected: false))
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            welcome: welcome, update: update) == .welcome(welcome))
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            update: update) == .update(update))
    }
}
