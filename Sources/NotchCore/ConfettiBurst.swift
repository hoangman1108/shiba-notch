import CoreGraphics
import Foundation

/// Square confetti thrown from both sides of the notch. Where a piece is depends only on the
/// time since the burst, so nothing has to be stepped frame by frame.
public struct ConfettiBurst: Equatable, Sendable {
    public static let duration: TimeInterval = 2.8
    public static let canvasSize = CGSize(width: 1200, height: 640)

    public struct Piece: Equatable, Sendable {
        let side: CGFloat
        let velocity: CGVector
        let delay: TimeInterval
        public let size: CGSize
        public let color: PixelColor
    }

    private static let gravity: CGFloat = 110
    /// How fast the sideways throw dies out, per second.
    private static let drag: CGFloat = 1.6
    private static let fadeStart = 0.7
    private static let maxDelay: TimeInterval = 0.2
    private static let colorKeys: [Character] = ["C", "P", "M", "Z", "Y", "R", "S"]

    public let pieces: [Piece]

    public init(count: Int = 96, using generator: inout some RandomNumberGenerator) {
        let colors = Self.colorKeys.compactMap { PixelSprite.palette[$0] }
        var pieces: [Piece] = []
        for index in 0..<count {
            let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            let width = CGFloat([6, 8, 8, 10].randomElement(using: &generator) ?? 8)
            pieces.append(Piece(
                side: side,
                velocity: CGVector(
                    dx: side * .random(in: 40...540, using: &generator),
                    dy: .random(in: -70...60, using: &generator)),
                delay: .random(in: 0...Self.maxDelay, using: &generator),
                size: CGSize(width: width, height: index.isMultiple(of: 3) ? width / 2 : width),
                color: colors[index % colors.count]))
        }
        self.pieces = pieces
    }

    /// The piece's center `time` seconds in, measured from the middle of the notch's lower
    /// edge with y pointing down; nil before it leaves and after it fades out.
    public func position(of piece: Piece, at time: TimeInterval, notchWidth: CGFloat) -> CGPoint? {
        let age = time - piece.delay
        guard age >= 0, time < Self.duration else { return nil }
        let travelled = piece.velocity.dx * (1 - exp(-Self.drag * age)) / Self.drag
        return CGPoint(
            x: piece.side * notchWidth / 2 + travelled,
            y: piece.velocity.dy * age + Self.gravity * age * age / 2)
    }

    public static func opacity(at time: TimeInterval) -> Double {
        let progress = time / duration
        return min(1, max(0, (1 - progress) / (1 - fadeStart)))
    }
}
