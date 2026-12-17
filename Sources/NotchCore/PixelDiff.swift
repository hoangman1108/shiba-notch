import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How much of a page changed between two captures, and where.
public struct PixelDiffResult: Sendable, Equatable {
    /// 0...1, the share of pixels whose largest channel moved more than the threshold.
    public let changedFraction: Double
    /// The After image dimmed, with changed pixels painted over it.
    public let heatmapPNG: Data

    public var label: String { PixelDiff.label(changedFraction) }
}

public enum PixelDiffError: Error, Equatable, LocalizedError {
    case unreadableImage
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: "A capture could not be read as an image"
        case .encodingFailed: "The changes overlay could not be encoded"
        }
    }
}

/// Compares two PNG captures with Core Image: about 5 ms at 2560×1600 once warm.
///
/// A pixel counts as changed when its largest channel differs by more than 24/255, which
/// ignores antialiasing noise between two loads of the same page. Captures of different sizes
/// (a 1× and a 2× display) are scaled to the smaller one first.
public final class PixelDiff: Sendable {
    public static let threshold: Float = 24 / 255
    // One context is kept: its first render costs up to ~100 ms.
    private let context = CIContext(options: [
        .workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false,
    ])

    public init() {}

    public func compare(before: Data, after: Data) throws(PixelDiffError) -> PixelDiffResult {
        guard var old = CIImage(data: before), var new = CIImage(data: after),
              !old.extent.isEmpty, !new.extent.isEmpty
        else { throw .unreadableImage }
        let size = CGSize(
            width: min(old.extent.width, new.extent.width),
            height: min(old.extent.height, new.extent.height))
        old = Self.fit(old, to: size)
        new = Self.fit(new, to: size)
        let extent = CGRect(origin: .zero, size: size)

        let difference = CIFilter.differenceBlendMode()
        difference.inputImage = new
        difference.backgroundImage = old
        let largest = CIFilter.maximumComponent()
        largest.inputImage = difference.outputImage
        let mask = CIFilter.colorThreshold()
        mask.inputImage = largest.outputImage
        mask.threshold = Self.threshold
        guard let changed = mask.outputImage?.cropped(to: extent) else {
            throw .unreadableImage
        }
        let fraction = averageRed(of: changed, extent: extent)
        let heatmap = try encode(Self.heatmap(after: new, mask: changed), extent: extent)
        return PixelDiffResult(changedFraction: fraction, heatmapPNG: heatmap)
    }

    /// "+3% changed"; under half a percent still reads as a change, never as "+0%".
    public static func label(_ fraction: Double) -> String {
        guard fraction > 0 else { return "No visible change" }
        let percent = (fraction * 100).rounded()
        return percent < 1 ? "<1% changed" : "+\(Int(percent))% changed"
    }

    /// Scales down to `size`, keeping the top-left corner, then crops what is left over.
    private static func fit(_ image: CIImage, to size: CGSize) -> CIImage {
        let scale = min(size.width / image.extent.width, size.height / image.extent.height)
        var fitted = image
        if scale < 1 {
            fitted = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let top = fitted.extent.maxY - size.height
        return fitted
            .cropped(to: CGRect(
                x: fitted.extent.minX, y: top, width: size.width, height: size.height))
            .transformed(by: CGAffineTransform(translationX: -fitted.extent.minX, y: -top))
    }

    private static func heatmap(after: CIImage, mask: CIImage) -> CIImage {
        let dimmed = after.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: -0.35, kCIInputSaturationKey: 0.2,
        ])
        let tint = CIImage(color: CIColor(red: 1, green: 0.25, blue: 0.3, alpha: 0.85))
            .cropped(to: after.extent)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = tint
        blend.backgroundImage = dimmed
        blend.maskImage = mask
        return blend.outputImage ?? dimmed
    }

    private func averageRed(of image: CIImage, extent: CGRect) -> Double {
        let average = CIFilter.areaAverage()
        average.inputImage = image
        average.extent = extent
        guard let output = average.outputImage else { return 0 }
        var pixel = [Float](repeating: 0, count: 4)
        context.render(
            output, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBAf, colorSpace: nil)
        return Double(min(max(pixel[0], 0), 1))
    }

    private func encode(_ image: CIImage, extent: CGRect) throws(PixelDiffError) -> Data {
        guard let cgImage = context.createCGImage(
            image, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        else { throw .encodingFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil)
        else { throw .encodingFailed }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { throw .encodingFailed }
        return data as Data
    }
}
