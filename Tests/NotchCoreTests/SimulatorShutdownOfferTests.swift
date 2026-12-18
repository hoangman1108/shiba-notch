import Foundation
import Testing

@testable import NotchCore

struct SimulatorShutdownOfferTests {
    private let now = Date(timeIntervalSince1970: 9_000)
    private let iPhone = SimDevice(
        udid: "8E0A3814-B1C8-4F50-9CD4-9C5975E1C6B8", name: "iPhone 17e", runtime: "iOS 26.5",
        isBooted: true)
    private let iPad = SimDevice(
        udid: "IPAD", name: "iPad Air", runtime: "iOS 26.5", isBooted: true)
    /// In the fixture list as shut down.
    private let air = SimDevice(
        udid: "A8770E08-DBC0-4E5F-947E-964E7B8596A3", name: "iPhone Air", runtime: "iOS 26.5",
        isBooted: true)
    private let stopped = SimDevice(
        udid: "OFF", name: "iPhone 16", runtime: "iOS 18.6", isBooted: false)

    private static func failing(_ rest: [String]) throws -> String {
        guard rest.first == "shutdown" else { return SimctlFixtures.devices }
        throw ProcessRunnerError.nonZeroExit(
            command: "xcrun simctl shutdown", code: 164,
            stderr: "Invalid device state")
    }

    @Test func nothingBootedOffersNothing() {
        #expect(SimulatorShutdownOffer(booted: [], now: now) == nil)
        #expect(SimulatorShutdownOffer(booted: [stopped], now: now) == nil)
    }

    @Test func oneDeviceIsNamedInTheTitle() throws {
        let offer = try #require(SimulatorShutdownOffer(booted: [stopped, iPhone], now: now))
        #expect(offer.devices == [iPhone])
        #expect(offer.title == "iPhone 17e is still running")
        #expect(offer.detail == "Simulator quit, but the device stays booted.")
        #expect(offer.deadline == now.addingTimeInterval(SimulatorShutdownOffer.displaySeconds))
    }

    @Test func severalDevicesAreCountedAndListed() throws {
        let offer = try #require(SimulatorShutdownOffer(booted: [iPhone, iPad], now: now))
        #expect(offer.title == "2 simulators are still running")
        #expect(offer.detail == "iPhone 17e, iPad Air")
    }

    @Test func anErrorReplacesTheDetail() throws {
        var offer = try #require(SimulatorShutdownOffer(booted: [iPhone], now: now))
        offer.error = "Invalid device state"
        #expect(offer.detail == "Invalid device state")
    }

    @Test func shutDownTouchesOnlyTheOfferedDevices() async {
        let fake = FakeSimctl { _ in "" }
        let failure = await SimulatorShutdownOffer.shutDown(
            [iPhone, iPad], simctl: Simctl(runner: fake))
        #expect(failure == nil)
        #expect(fake.recorded == [["shutdown", iPhone.udid], ["shutdown", "IPAD"]])
    }

    @Test func aDeviceStillBootedAfterAFailureIsTheError() async {
        let fake = FakeSimctl(Self.failing)
        let failure = await SimulatorShutdownOffer.shutDown([iPhone], simctl: Simctl(runner: fake))
        #expect(failure == "Invalid device state")
        #expect(fake.recorded == [["shutdown", iPhone.udid], ["list", "devices", "-j"]])
    }

    @Test func aDeviceThatWentDownAnotherWayIsNoError() async {
        let fake = FakeSimctl(Self.failing)
        let failure = await SimulatorShutdownOffer.shutDown([air], simctl: Simctl(runner: fake))
        #expect(failure == nil)
    }

    @Test func approvalsAndCompletionsComeBeforeTheOffer() throws {
        let offer = try #require(SimulatorShutdownOffer(booted: [iPhone], now: now))
        let approval = PendingApproval(
            id: UUID(), sessionId: "s", cwd: "/p", toolName: "Bash", summary: "ls",
            createdAt: now, deadline: now.addingTimeInterval(30))
        var queue = CompletionQueue()
        let completion = Completion(
            sessionId: "s", turn: 1, project: "p", summary: nil, duration: 60, finishedAt: now,
            focus: FocusTarget())
        _ = queue.add(completion, now: now, approvalPending: false, panelExpanded: false)

        #expect(NotchBanner.current(
            approvals: [approval], completions: queue, alertsEnabled: true, simulatorOffer: offer)
            == .approval(approval, waitingCount: 1))
        #expect(NotchBanner.current(
            approvals: [], completions: queue, alertsEnabled: true, simulatorOffer: offer)
            == .completion(completion, othersCount: 0))
        #expect(NotchBanner.current(
            approvals: [], completions: queue, alertsEnabled: false, simulatorOffer: offer)
            == .simulatorShutdown(offer))
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            simulatorOffer: nil) == nil)
    }
}
