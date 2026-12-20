import Foundation

/// Who plays the avatars: Zoo (a different animal per state, the default) or Shibapawpaw (one
/// shiba in every role). A theme swaps the art only; what is shown and when stays the same.
/// Stored in UserDefaults under `defaultsKey`, so
/// `defaults write dev.shiba.notch avatarTheme shibapawpaw` switches it too.
public enum AvatarTheme: String, Sendable, CaseIterable {
    case zoo
    case shibapawpaw

    public static let defaultsKey = "avatarTheme"
    /// From this many working agents, Shibapawpaw's header shiba circles its drink.
    static let crowd = 3

    private static let shibaRunLeft = PixelSprite.shibaRun.mirrored

    public static func stored(in defaults: UserDefaults = .standard) -> AvatarTheme {
        defaults.string(forKey: defaultsKey).flatMap(AvatarTheme.init) ?? .zoo
    }

    /// Ended has no art of its own: it shows the sleeper, held still by the view.
    public func sprite(for phase: AgentPhase) -> PixelSprite {
        switch (self, phase) {
        case (.zoo, .working): .rabbitRun
        case (.zoo, .waitingForApproval): .catPlead
        case (.zoo, .idle), (.zoo, .ended): .otterSleep
        case (.shibapawpaw, .working): .shibaRun
        case (.shibapawpaw, .waitingForApproval): .shibaLeash
        case (.shibapawpaw, .idle), (.shibapawpaw, .ended): .shibaSleep
        case (_, .needsInput): .shibaAsk
        }
    }

    /// Only Zoo has a choice of mood.
    public func finishedSprite(mood: FinishedMood) -> PixelSprite {
        switch self {
        case .zoo: mood.sprite
        case .shibapawpaw: .shibaHorn
        }
    }

    public var failingCISprite: PixelSprite {
        switch self {
        case .zoo: .chiliPepper
        case .shibapawpaw: .shibaDroop
        }
    }

    /// The dog that chases the header's drink, facing left.
    public var runner: PixelSprite {
        switch self {
        case .zoo: .dachshundRun
        case .shibapawpaw: Self.shibaRunLeft
        }
    }

    /// The shiba running round its drink, or nil while the runner chases it.
    public func circleSprite(working: Int, isBeer: Bool) -> PixelSprite? {
        guard self == .shibapawpaw, working >= Self.crowd else { return nil }
        return isBeer ? .shibaCircleBeer : .shibaCircleMatcha
    }

    public var carousel: PixelSprite {
        switch self {
        case .zoo: .horseCarousel
        case .shibapawpaw: .shibaCarousel
        }
    }

    /// The collapsed notch's art, or nil where the wing draws a symbol instead.
    public func wingSprite(for activity: WingActivity?) -> PixelSprite? {
        switch activity {
        case .session(let phase, _): sprite(for: phase)
        case .failingCI: failingCISprite
        case .done: self == .shibapawpaw ? .shibaHorn : nil
        case .shelf, .limit, nil: nil
        }
    }
}
