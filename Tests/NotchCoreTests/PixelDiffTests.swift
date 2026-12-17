import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import NotchCore

/// Solid images with optional rectangles, drawn in code so every expected share is exact.
func testPNG(
    width: Int, height: Int, fill: (UInt8, UInt8, UInt8),
    rects: [(CGRect, (UInt8, UInt8, UInt8))] = []
) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func color(_ rgb: (UInt8, UInt8, UInt8)) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255,
                blue: CGFloat(rgb.2) / 255, alpha: 1)
    }
    context.setFillColor(color(fill))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    for (rect, rgb) in rects {
        context.setFillColor(color(rgb))
        context.fill(rect)
    }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
        data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

@Suite struct PixelDiffTests {
    let differ = PixelDiff()
    let white: (UInt8, UInt8, UInt8) = (255, 255, 255)

    @Test func identicalImagesChangeNothing() throws {
        let image = testPNG(width: 100, height: 80, fill: white,
                            rects: [(CGRect(x: 10, y: 10, width: 30, height: 20), (0, 0, 255))])
        let result = try differ.compare(before: image, after: image)
        #expect(result.changedFraction == 0)
        #expect(result.label == "No visible change")
    }

    @Test func completelyDifferentImagesChangeEverything() throws {
        let result = try differ.compare(
            before: testPNG(width: 64, height: 64, fill: white),
            after: testPNG(width: 64, height: 64, fill: (0, 0, 0)))
        #expect(abs(result.changedFraction - 1) < 0.0001)
        #expect(result.label == "+100% changed")
    }

    @Test func aRectangleChangesItsShare() throws {
        let before = testPNG(width: 200, height: 100, fill: white)
        let after = testPNG(width: 200, height: 100, fill: white,
                            rects: [(CGRect(x: 20, y: 30, width: 40, height: 15), (200, 0, 0))])
        let result = try differ.compare(before: before, after: after)
        #expect(abs(result.changedFraction - 600.0 / 20_000) < 0.0005)
        #expect(result.label == "+3% changed")
    }

    @Test func thresholdIgnoresAntialiasingNoise() throws {
        let base = testPNG(width: 50, height: 50, fill: (100, 100, 100))
        let below = testPNG(width: 50, height: 50, fill: (100, 100, 100),
                            rects: [(CGRect(x: 0, y: 0, width: 50, height: 25), (120, 100, 100))])
        let above = testPNG(width: 50, height: 50, fill: (100, 100, 100),
                            rects: [(CGRect(x: 0, y: 0, width: 50, height: 25), (100, 100, 130))])
        #expect(try differ.compare(before: base, after: below).changedFraction == 0)
        #expect(abs(try differ.compare(before: base, after: above).changedFraction - 0.5) < 0.001)
    }

    @Test func differentSizesAreScaledToTheSmaller() throws {
        let retina = testPNG(width: 200, height: 160, fill: white,
                             rects: [(CGRect(x: 0, y: 0, width: 100, height: 160), (0, 0, 0))])
        let plain = testPNG(width: 100, height: 80, fill: white,
                            rects: [(CGRect(x: 0, y: 0, width: 50, height: 80), (0, 0, 0))])
        let result = try differ.compare(before: retina, after: plain)
        // Only the scaled edge column may differ.
        #expect(result.changedFraction < 0.02)
        let size = try #require(CGImageSourceCreateWithData(result.heatmapPNG as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(size, 0, nil) as? [CFString: Any]
        #expect(properties?[kCGImagePropertyPixelWidth] as? Int == 100)
        #expect(properties?[kCGImagePropertyPixelHeight] as? Int == 80)
    }

    @Test func unreadableDataThrows() {
        #expect(throws: PixelDiffError.unreadableImage) {
            try differ.compare(before: Data("nope".utf8), after: Data())
        }
    }

    @Test func labelRoundsAndKeepsTinyChangesVisible() {
        #expect(PixelDiff.label(0.002) == "<1% changed")
        #expect(PixelDiff.label(0.026) == "+3% changed")
        #expect(PixelDiff.label(0) == "No visible change")
    }
}
