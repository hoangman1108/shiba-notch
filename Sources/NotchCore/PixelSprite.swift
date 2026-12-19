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

/// A pixel-art animation. Each frame is `height` rows of `width` palette keys; the
/// transparent key draws nothing. Frame 0 must carry the meaning alone: it is what Reduce Motion
/// and the collapsed wing show.
public struct PixelSprite: Sendable, Equatable {
    public static let transparent: Character = "."

    public let name: String
    public let width: Int
    public let height: Int
    public let fps: Double
    public let frames: [[String]]
    /// Dot diameter per key, as a share of a pixel, for the halftone dots style. Empty means
    /// the dots style draws the derived outline instead.
    public var halftone: [Character: Double] = [:]

    public var palette: [Character: PixelColor] { Self.palette }

    /// The same animation facing the other way. Named apart because rendered frames are cached
    /// by name.
    public var mirrored: PixelSprite {
        PixelSprite(
            name: "\(name)-mirrored", width: width, height: height, fps: fps,
            frames: frames.map { frame in frame.map { String($0.reversed()) } },
            halftone: halftone)
    }

    /// Cuts a frame written as pieces of its row-major text back into rows. The generator
    /// splits frames wider than a source line this way to keep the file's line limit.
    static func rows(width: Int, _ pieces: [String]) -> [String] {
        let cells = Array(pieces.joined())
        return stride(from: 0, to: cells.count, by: width).map { start in
            String(cells[start..<min(start + width, cells.count)])
        }
    }
}

extension AgentPhase {
    /// Ended has no animal of its own: it shows the sleeping otter, held still by the view.
    public var sprite: PixelSprite {
        switch self {
        case .working: .rabbitRun
        case .waitingForApproval: .catPlead
        case .needsInput: .shibaAsk
        case .idle, .ended: .otterSleep
        }
    }
}

/// How avatars are drawn. Stored in UserDefaults under `defaultsKey`, so
/// `defaults write dev.shiba.notch avatarStyle dots` switches it too.
public enum AvatarStyle: String, Sendable, CaseIterable {
    case pixel
    case dots

    public static let defaultsKey = "avatarStyle"
}

/// The art that marks a finished turn: the dark martini (yang, the default) or the bright lily
/// (yin). Stored in UserDefaults under `defaultsKey`, so
/// `defaults write dev.shiba.notch finishedMood bright` switches it too.
public enum FinishedMood: String, Sendable, CaseIterable {
    case dark
    case bright

    public static let defaultsKey = "finishedMood"

    public var sprite: PixelSprite {
        switch self {
        case .dark: .martiniOlive
        case .bright: .lilyBloom
        }
    }
}

extension PixelSprite {
    /// Keys the art uses as drawn lines. With the silhouette edge they form the dot outline.
    static let lineKeys: Set<Character> = ["K", "G", "r"]
    /// Keys that keep their color in the dot style: the z, the ?, the water and the pink blush.
    static let accentKeys: Set<Character> = ["Z", "V", "P"]
    public static let dotKey: Character = "S"
    /// Eyes and noses: inked as solid blocks in the dot color, so a nose reads heavier than the
    /// outline the way it does in a line-drawn face.
    public static let solidKey: Character = "E"

    /// Frame `index` as a dot outline, derived so both styles animate in step: silhouette edge,
    /// line pixels become plain dots, eyes and accents keep their key, fills drop out.
    public func outline(of index: Int) -> [String] {
        let grid = frames[index].map(Array.init)
        return grid.indices.map { y in
            String(grid[y].indices.map { x in outlineKey(grid, x: x, y: y) })
        }
    }

    private func outlineKey(_ grid: [[Character]], x: Int, y: Int) -> Character {
        let key = grid[y][x]
        if key == Self.transparent { return key }
        if key == Self.solidKey || Self.accentKeys.contains(key) { return key }
        if Self.lineKeys.contains(key) || isEdge(grid, x: x, y: y) { return Self.dotKey }
        return Self.transparent
    }

    private func isEdge(_ grid: [[Character]], x: Int, y: Int) -> Bool {
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let nx = x + dx, ny = y + dy
            guard grid.indices.contains(ny), grid[ny].indices.contains(nx) else { return true }
            if grid[ny][nx] == Self.transparent { return true }
        }
        return false
    }
}
