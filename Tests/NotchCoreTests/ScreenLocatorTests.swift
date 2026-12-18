import CoreGraphics
import Testing

@testable import NotchCore

struct ScreenLocatorTests {
    /// A screen with structure: a gradient with a bright block, so only one place matches.
    private func screen(width: Int, height: Int) -> GrayImage {
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let inBlock = x > width / 4 && x < width / 2 && y > height / 5 && y < height / 3
                pixels.append(inBlock ? 250 : UInt8(40 + (y * 150 / height)))
            }
        }
        return GrayImage(width: width, height: height, pixels: pixels)
    }

    /// A window: dark toolbar strip, black bezel, and `inner` drawn at `rect`.
    private func window(width: Int, height: Int, inner: GrayImage, at rect: CGRect) -> GrayImage {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                if y < 26 {
                    pixels[y * width + x] = 45
                } else if rect.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) {
                    let sx = Int((Double(x) - rect.minX) / rect.width * Double(inner.width))
                    let sy = Int((Double(y) - rect.minY) / rect.height * Double(inner.height))
                    pixels[y * width + x] = UInt8(inner.value(sx, sy))
                }
            }
        }
        return GrayImage(width: width, height: height, pixels: pixels)
    }

    @Test func findsTheScreenBelowTheToolbarInsideTheBezel() throws {
        let native = screen(width: 117, height: 253)
        let truth = CGRect(x: 31, y: 84, width: 390, height: 844)
        let capture = window(width: 452, height: 950, inner: native, at: truth)
        let found = try #require(ScreenLocator.locate(screen: native, in: capture))
        #expect(abs(found.minX - truth.minX) <= 1)
        #expect(abs(found.minY - truth.minY) <= 1)
        #expect(abs(found.width - truth.width) <= 2)
    }

    @Test func aFlatScreenStillGetsTheWholeScreen() throws {
        let flat = GrayImage(width: 39, height: 84, pixels: .init(repeating: 220, count: 39 * 84))
        let truth = CGRect(x: 20, y: 60, width: 156, height: 336)
        let capture = window(width: 196, height: 420, inner: flat, at: truth)
        let found = try #require(ScreenLocator.locate(screen: flat, in: capture))
        #expect(abs(found.width - truth.width) <= 2)
    }

    @Test func aWindowShowingSomethingElseMatchesNothing() {
        let native = screen(width: 117, height: 253)
        let blank = GrayImage(width: 200, height: 420, pixels: .init(repeating: 0, count: 84_000))
        #expect(ScreenLocator.locate(screen: native, in: blank) == nil)
    }

    @Test func stillnessNeedsTheSamePictureAtTheSameSize() {
        let native = screen(width: 40, height: 80)
        let moved = GrayImage(
            width: 40, height: 80, pixels: native.pixels.map { $0 > 200 ? 40 : $0 })
        #expect(ScreenLocator.isStill(native, native))
        #expect(!ScreenLocator.isStill(native, moved))
        #expect(!ScreenLocator.isStill(native, screen(width: 40, height: 81)))
    }
}
