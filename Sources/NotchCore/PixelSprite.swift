/// A 24-bit sRGB color from the shared sprite palette.
public struct PixelColor: Sendable, Equatable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(_ rgb: UInt32) {
        red = UInt8((rgb >> 16) & 0xFF)
        green = UInt8((rgb >> 8) & 0xFF)
        blue = UInt8(rgb & 0xFF)
    }
}

/// A square pixel-art animation. Each frame is `size` rows of `size` palette keys; the
/// transparent key draws nothing. Frame 0 must carry the meaning alone: it is what Reduce Motion
/// and the collapsed wing show.
public struct PixelSprite: Sendable, Equatable {
    public static let transparent: Character = "."

    public let name: String
    public let size: Int
    public let fps: Double
    public let frames: [[String]]

    public var palette: [Character: PixelColor] { Self.palette }

    public func frameIndex(at seconds: Double) -> Int {
        guard frames.count > 1, fps > 0 else { return 0 }
        let tick = Int((seconds * fps).rounded(.down))
        return ((tick % frames.count) + frames.count) % frames.count
    }
}

extension AgentPhase {
    /// Ended has no animal of its own: it shows the sleeping otter, held still by the view.
    public var sprite: PixelSprite {
        switch self {
        case .working: .rabbitRun
        case .waitingForApproval: .catPlead
        case .needsInput: .puppyAsk
        case .idle, .ended: .otterSleep
        }
    }
}
