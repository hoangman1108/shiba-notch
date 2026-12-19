import CoreGraphics
import Foundation
import Testing

@testable import NotchCore

struct WelcomeTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func greetsOnceAndOnlyFromAnInstalledCopy() {
        #expect(Welcome(isInstalled: true, alreadyShown: false, isConnected: false) != nil)
        #expect(Welcome(isInstalled: true, alreadyShown: true, isConnected: false) == nil)
        #expect(Welcome(isInstalled: false, alreadyShown: false, isConnected: false) == nil)
    }

    @Test func offersConnectOnlyWhileNothingIsConnected() throws {
        let fresh = try #require(
            Welcome(isInstalled: true, alreadyShown: false, isConnected: false))
        let connected = try #require(
            Welcome(isInstalled: true, alreadyShown: false, isConnected: true))
        #expect(fresh.offersConnect)
        #expect(!connected.offersConnect)
        #expect(fresh.detail != connected.detail)
    }

    @Test func everyOtherBannerComesBeforeTheWelcome() throws {
        let welcome = try #require(
            Welcome(isInstalled: true, alreadyShown: false, isConnected: false))
        let device = SimDevice(udid: "A", name: "iPhone", runtime: "iOS 26.5", isBooted: true)
        let offer = try #require(SimulatorShutdownOffer(booted: [device], now: now))
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            simulatorOffer: offer, welcome: welcome) == .simulatorShutdown(offer))
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            welcome: welcome) == .welcome(welcome))
    }
}

struct ConfettiBurstTests {
    private struct Counter: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    private func burst(seed: UInt64 = 1) -> ConfettiBurst {
        var generator = Counter(state: seed)
        return ConfettiBurst(using: &generator)
    }

    @Test func piecesFlyOutwardFromBothSidesThenFall() throws {
        let burst = burst()
        for (index, piece) in burst.pieces.enumerated() {
            let early = try #require(burst.position(of: piece, at: 0.4, notchWidth: 200))
            let late = try #require(burst.position(of: piece, at: 2.4, notchWidth: 200))
            let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            #expect(early.x * side > 100)
            #expect(late.x * side > early.x * side)
            #expect(late.y > early.y)
        }
    }

    /// Wider or taller than the window and pieces would be cut off at an invisible edge.
    @Test func noVisiblePieceLeavesTheWindow() throws {
        let burst = burst()
        let half = ConfettiBurst.canvasSize.width / 2
        for piece in burst.pieces {
            let end = try #require(burst.position(
                of: piece, at: ConfettiBurst.duration - 0.01, notchWidth: 500))
            #expect(abs(end.x) + piece.size.width / 2 <= half)
            #expect(end.y + 32 + piece.size.height / 2 <= ConfettiBurst.canvasSize.height)
        }
    }

    @Test func nothingShowsBeforeTheBurstOrOnceItEnds() throws {
        let burst = burst()
        let piece = try #require(burst.pieces.first)
        #expect(burst.position(of: piece, at: -0.1, notchWidth: 200) == nil)
        #expect(burst.position(of: piece, at: ConfettiBurst.duration, notchWidth: 200) == nil)
        #expect(ConfettiBurst.opacity(at: 0) == 1)
        #expect(ConfettiBurst.opacity(at: ConfettiBurst.duration) == 0)
    }
}
