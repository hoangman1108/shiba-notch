import CoreGraphics
import Foundation

/// An 8-bit grayscale picture small enough to search by brute force.
public struct GrayImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "pixels must fill width × height")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// `image` drawn into `width` × `height`, stretched.
    public init?(_ image: CGImage, width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, pixels: pixels)
    }

    func value(_ x: Int, _ y: Int) -> Int { Int(pixels[y * width + x]) }
}

/// Finds the device screen inside a capture of the Simulator window, which also holds the
/// window's toolbar and the device bezel. The screen is the native screenshot scaled down and
/// centered horizontally; its size and top edge vary with the device and the window's zoom, so
/// both are searched for.
public enum ScreenLocator {
    static let columns = 12
    static let rows = 26
    /// Mean difference per sample, out of 255, above which no candidate counts as the screen.
    static let maxMeanDifference = 28

    /// The screen's rect in `window` pixels, top-left origin, or nil when nothing matches.
    public static func locate(screen: GrayImage, in window: GrayImage) -> CGRect? {
        let aspect = Double(screen.width) / Double(screen.height)
        let reference = samples(of: screen)
        var best: (score: Int, rect: CGRect)?
        // Widest first, and only a strictly better score replaces: on a flat screen every
        // rect inside it ties, and the widest of those is the screen itself.
        for width in stride(from: window.width, through: window.width / 3, by: -1) {
            let height = Int((Double(width) / aspect).rounded())
            guard height <= window.height else { continue }
            let left = (window.width - width) / 2
            for top in 0...(window.height - height) {
                let rect = CGRect(x: left, y: top, width: width, height: height)
                let score = difference(reference, window, rect, limit: best?.score ?? .max)
                if score < (best?.score ?? .max) { best = (score, rect) }
            }
        }
        guard let best, best.score <= maxMeanDifference * reference.count else { return nil }
        return best.rect
    }

    /// Samples reach within half a percent of each edge, so a rect that takes in a sliver of
    /// bezel scores worse than the screen even when the screen is one flat color.
    /// Mean difference per pixel, out of 255, below which two captures show the same screen.
    static let stillThreshold = 2

    /// Whether two same-sized captures show the same picture, give or take compression noise.
    public static func isStill(_ first: GrayImage, _ second: GrayImage) -> Bool {
        guard first.width == second.width, first.height == second.height else { return false }
        var total = 0
        for (lhs, rhs) in zip(first.pixels, second.pixels) {
            total += abs(Int(lhs) - Int(rhs))
        }
        return total < stillThreshold * max(first.pixels.count, 1)
    }

    private static func fraction(_ index: Int, of count: Int) -> Double {
        0.005 + 0.99 * Double(index) / Double(count - 1)
    }

    private static func samples(of image: GrayImage) -> [Int] {
        var values: [Int] = []
        values.reserveCapacity(columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                values.append(image.value(
                    Int(fraction(column, of: columns) * Double(image.width)),
                    Int(fraction(row, of: rows) * Double(image.height))))
            }
        }
        return values
    }

    /// Sum of absolute differences, abandoned once it passes `limit`.
    private static func difference(
        _ reference: [Int], _ window: GrayImage, _ rect: CGRect, limit: Int
    ) -> Int {
        var total = 0
        var index = 0
        for row in 0..<rows {
            let y = Int(rect.minY + fraction(row, of: rows) * rect.height)
            for column in 0..<columns {
                let x = Int(rect.minX + fraction(column, of: columns) * rect.width)
                total += abs(window.value(x, y) - reference[index])
                index += 1
            }
            if total >= limit { return total }
        }
        return total
    }
}
