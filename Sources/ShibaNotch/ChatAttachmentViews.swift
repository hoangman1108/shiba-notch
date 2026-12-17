import AppKit
import NotchCore
import SwiftUI

/// The files of one message: removable in a field, click-to-open once sent. Images show a small
/// thumbnail in place of their icon.
struct AttachmentChips: View {
    let attachments: [ChatAttachment]
    let store: ChatAttachmentStore
    var onOpen: ((ChatAttachment) -> Void)?
    var onRemove: ((ChatAttachment) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { attachment in
                    AttachmentChip(
                        attachment: attachment, store: store,
                        onOpen: onOpen.map { open in { open(attachment) } },
                        onRemove: onRemove.map { remove in { remove(attachment) } })
                }
            }
        }
        .scrollClipDisabled()
    }
}

/// The images of a sent message as square tiles; a click opens the stored copy.
struct AttachmentImageTiles: View {
    let images: [ChatAttachment]
    let store: ChatAttachmentStore
    let onOpen: (ChatAttachment) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(images) { image in
                    Button { onOpen(image) } label: {
                        ChatThumbnail(attachment: image, store: store, shape: .tile)
                            .clipShape(Self.shape)
                            .overlay(Self.shape.strokeBorder(Color.white.opacity(0.1)))
                            .contentShape(Self.shape)
                    }
                    .buttonStyle(PressScaleStyle())
                    .help("Open \(image.name)")
                    .accessibilityLabel("Open \(image.name)")
                }
            }
        }
        .scrollClipDisabled()
    }

    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
}

private struct AttachmentChip: View {
    let attachment: ChatAttachment
    let store: ChatAttachmentStore
    let onOpen: (() -> Void)?
    let onRemove: (() -> Void)?

    private var symbol: String {
        switch attachment.kind {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .text: "doc.text"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            label
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .help("Remove \(attachment.name)")
                .accessibilityLabel("Remove \(attachment.name)")
            }
        }
        .background(Capsule().fill(Theme.surfaceControl))
    }

    /// Padded inside the Open button, so the whole chip (padding included) opens the file.
    @ViewBuilder private var label: some View {
        let isImage = attachment.kind == .image
        let content = HStack(spacing: isImage ? 5 : 4) {
            if isImage {
                // Inset 3pt in the 24pt capsule: radius 12 - 3 = 9, a concentric 18pt circle.
                ChatThumbnail(attachment: attachment, store: store, shape: .chip)
                    .clipShape(Circle())
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(verbatim: attachment.name)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160, alignment: .leading)
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.leading, isImage ? 3 : 8)
        .padding(.trailing, onRemove == nil ? 8 : 0)
        .frame(height: 24)
        .contentShape(Capsule())
        if let onOpen {
            Button(action: onOpen) { content }
                .buttonStyle(PressScaleStyle())
                .help("Open \(attachment.name)")
                .accessibilityLabel("Open \(attachment.name)")
        } else {
            content.accessibilityLabel(attachment.name)
        }
    }
}

/// A preview of an image attachment: a cropped square in a chip, the picture's own shape (within
/// bounds) as a tile. Until it loads it holds a tile's height and a square width.
struct ChatThumbnail: View {
    let attachment: ChatAttachment
    let store: ChatAttachmentStore
    let shape: ChatThumbnails.Shape
    @State private var image: NSImage?

    init(attachment: ChatAttachment, store: ChatAttachmentStore, shape: ChatThumbnails.Shape) {
        self.attachment = attachment
        self.store = store
        self.shape = shape
        _image = State(initialValue: ChatThumbnails.cached(attachment, shape))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Theme.surfaceCode
            }
        }
        .frame(width: shape.width(for: image?.size), height: shape.height)
        .clipped()
        .accessibilityHidden(true)
        .task(id: attachment.storedName) {
            guard image == nil else { return }
            image = await ChatThumbnails.load(attachment, from: store, shape)
        }
    }
}

/// Decoded thumbnails, so scrolling a thread or redrawing a chip does not read the file again.
@MainActor
enum ChatThumbnails {
    enum Shape {
        case chip, tile

        var height: CGFloat { self == .chip ? 18 : 96 }

        /// A chip is always square; a tile follows the picture between a narrow portrait and
        /// a wide screenshot, so neither is cropped much.
        func width(for size: NSSize?) -> CGFloat {
            guard self == .tile, let size, size.height > 0 else { return height }
            return min(max(height * size.width / size.height, 72), 192)
        }

        /// Longest side in pixels, at 2x: every Mac with a notch has a Retina built-in display.
        var maxPixelSize: Int { self == .chip ? 36 : 384 }
    }

    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()

    private static func key(_ attachment: ChatAttachment, _ shape: Shape) -> NSString {
        "\(attachment.storedName)@\(shape.maxPixelSize)" as NSString
    }

    static func cached(_ attachment: ChatAttachment, _ shape: Shape) -> NSImage? {
        cache.object(forKey: key(attachment, shape))
    }

    static func load(
        _ attachment: ChatAttachment, from store: ChatAttachmentStore, _ shape: Shape
    ) async -> NSImage? {
        if let hit = cached(attachment, shape) { return hit }
        let maxPixelSize = shape.maxPixelSize
        let thumbnail = await Task.detached(priority: .utility) {
            store.thumbnail(for: attachment, maxPixelSize: maxPixelSize)
        }.value
        guard let thumbnail else { return nil }
        let image = NSImage(cgImage: thumbnail, size: .zero)
        cache.setObject(image, forKey: key(attachment, shape))
        return image
    }

    #if DEBUG
    /// The shot run renders synchronously, before any `.task` could finish.
    static func warm(_ attachment: ChatAttachment, from store: ChatAttachmentStore) {
        for shape in [Shape.chip, .tile] {
            guard let thumbnail = store.thumbnail(for: attachment, maxPixelSize: shape.maxPixelSize)
            else { continue }
            cache.setObject(
                NSImage(cgImage: thumbnail, size: .zero), forKey: key(attachment, shape))
        }
    }
    #endif
}
