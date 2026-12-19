import Foundation

/// The one-time hello when an installed ShibaNotch first opens: a banner, and confetti.
public struct Welcome: Equatable, Sendable {
    public static let displaySeconds: TimeInterval = 20
    public static let shownKey = "welcomeShown"

    public let offersConnect: Bool

    /// - Parameter isInstalled: a `build/` copy shares the installed app's defaults, so greeting
    ///   from one would use up the only welcome.
    /// - Returns: nil when this open gets no welcome.
    public init?(isInstalled: Bool, alreadyShown: Bool, isConnected: Bool) {
        guard isInstalled, !alreadyShown else { return nil }
        offersConnect = !isConnected
    }

    public var title: String { "ShibaNotch is in your notch" }

    public var detail: String {
        offersConnect ? "Connect Claude Code or Codex" : "Hover it to see your sessions"
    }
}
