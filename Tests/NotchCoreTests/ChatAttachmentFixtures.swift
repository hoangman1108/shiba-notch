import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Real files for attachment tests, written into `folder`.
struct AttachmentFixtures {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-attach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    func write(_ data: Data, named name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    /// A red rectangle in the given image format, 4x4 unless sized; `orientation` is the EXIF
    /// value written into the file.
    func image(
        _ type: UTType, named name: String, width: Int = 4, height: Int = 4,
        orientation: Int? = nil
    ) throws -> URL {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encode(type) }
        return try write(data as Data, named: name)
    }

    /// A one-page PDF; with `text` it has a text layer, without it is like a scan.
    func pdf(text: String?, named name: String) throws -> URL {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        if let text {
            let attributed = NSAttributedString(
                string: text,
                attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 12, nil)])
            context.textPosition = CGPoint(x: 10, y: 50)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
        } else {
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
        }
        context.endPDFPage()
        context.closePDF()
        return try write(data as Data, named: name)
    }

    enum FixtureError: Error {
        case encode(UTType)
    }
}
