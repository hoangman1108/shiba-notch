import AppKit
import NotchCore
import SwiftUI

/// A row that keeps its own width while it fits, and scrolls inside the space it is given once
/// it doesn't, so many files never widen the thread past the panel.
private struct AttachmentRow<Content: View>: View {
    let alignment: HorizontalAlignment
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // At its own width: offered more, a chip's name frame would stretch to fill it.
            row.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal) { row }
                .scrollIndicators(.never)
                .defaultScrollAnchor(alignment == .trailing ? .trailing : .leading)
        }
    }

    private var row: some View {
        HStack(spacing: 6) { content() }
    }
}

/// The files of one message or draft: a click opens Quick Look, and a draft can also remove
/// one. Images show a small thumbnail in place of their icon.
struct AttachmentChips: View {
    let attachments: [ChatAttachment]
    let store: ChatAttachmentStore
    var alignment: HorizontalAlignment = .leading
    var onOpen: ((ChatAttachment) -> Void)?
    var onRemove: ((ChatAttachment) -> Void)?

    var body: some View {
        AttachmentRow(alignment: alignment) {
            ForEach(attachments) { attachment in
                AttachmentChip(
                    attachment: attachment, store: store,
                    onOpen: onOpen.map { open in { open(attachment) } },
                    onRemove: onRemove.map { remove in { remove(attachment) } })
            }
        }
    }
}

/// The images of a sent message as tiles at their own proportions; a click opens Quick Look.
struct AttachmentImageTiles: View {
    let images: [ChatAttachment]
    let store: ChatAttachmentStore
    let onOpen: (ChatAttachment) -> Void

    var body: some View {
        AttachmentRow(alignment: .trailing) {
            ForEach(images) { image in
                Button { onOpen(image) } label: {
                    ChatThumbnail(attachment: image, store: store, shape: .tile)
                        .clipShape(Self.shape)
                        .overlay(Self.shape.strokeBorder(Color.white.opacity(0.1)))
                        .contentShape(Self.shape)
                }
                .buttonStyle(PressScaleStyle())
                .help("Quick Look \(image.name)")
                .accessibilityLabel("Quick Look \(image.name)")
            }
        }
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
                .help("Quick Look \(attachment.name)")
                .accessibilityLabel("Quick Look \(attachment.name)")
        } else {
            content.accessibilityLabel(attachment.name)
        }
    }
}

/// A preview of an image attachment: a cropped square in a chip, the picture's own
/// proportions (within bounds) as a tile. Its size comes from the file's header, so the row
/// is laid out right before the picture decodes.
struct ChatThumbnail: View {
    let attachment: ChatAttachment
    let store: ChatAttachmentStore
    let shape: ChatThumbnails.Shape
    private let frame: CGSize
    @State private var image: NSImage?
    @State private var failed = false

    init(attachment: ChatAttachment, store: ChatAttachmentStore, shape: ChatThumbnails.Shape) {
        self.attachment = attachment
        self.store = store
        self.shape = shape
        frame = shape.frame(for: ChatThumbnails.pixelSize(of: attachment, in: store))
        _image = State(initialValue: ChatThumbnails.cached(attachment, frame: frame))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: frame.width, height: frame.height)
        .clipped()
        .accessibilityHidden(true)
        .task(id: attachment.storedName) {
            guard image == nil else { return }
            image = await ChatThumbnails.load(attachment, from: store, frame: frame)
            failed = image == nil
        }
    }

    /// Blank while loading; the photo glyph, and in a tile the name, once it can't be shown.
    @ViewBuilder private var placeholder: some View {
        ZStack {
            Theme.surfaceCode
            if failed {
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                        .font(.system(size: shape == .chip ? 9 : 16))
                    if shape == .tile {
                        Text(verbatim: attachment.name)
                            .font(.system(size: 10))
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 6)
                    }
                }
                .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

/// Decoded thumbnails and image sizes, so scrolling a thread or redrawing a chip reads no file
/// again.
@MainActor
enum ChatThumbnails {
    enum Shape {
        case chip, tile

        /// A chip's thumbnail is an 18pt square; a tile is 96pt tall and follows the picture
        /// from a narrow portrait to a wide screenshot, so neither is cropped much. A square
        /// until the size is known.
        func frame(for pixelSize: CGSize?) -> CGSize {
            switch self {
            case .chip:
                return CGSize(width: 18, height: 18)
            case .tile:
                let height: CGFloat = 96
                guard let pixelSize, pixelSize.height > 0 else {
                    return CGSize(width: height, height: height)
                }
                let width = min(max(height * pixelSize.width / pixelSize.height, 72), 192)
                return CGSize(width: width.rounded(), height: height)
            }
        }
    }

    /// Every Mac with a notch has a Retina built-in display, where the notch panel lives.
    private static let scale: CGFloat = 2

    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()

    /// A header read (no decode), done once per file; nil stays nil, a missing file has none.
    private static var sizes: [String: CGSize?] = [:]

    static func pixelSize(of attachment: ChatAttachment, in store: ChatAttachmentStore) -> CGSize? {
        guard attachment.kind == .image else { return nil }
        if let known = sizes[attachment.storedName] { return known }
        let size = store.pixelSize(of: attachment)
        sizes[attachment.storedName] = size
        return size
    }

    private static func key(_ attachment: ChatAttachment, _ frame: CGSize) -> NSString {
        "\(attachment.storedName)@\(Int(frame.width))x\(Int(frame.height))" as NSString
    }

    static func cached(_ attachment: ChatAttachment, frame: CGSize) -> NSImage? {
        images.object(forKey: key(attachment, frame))
    }

    static func load(
        _ attachment: ChatAttachment, from store: ChatAttachmentStore, frame: CGSize
    ) async -> NSImage? {
        if let hit = cached(attachment, frame: frame) { return hit }
        let pixels = CGSize(width: frame.width * scale, height: frame.height * scale)
        let thumbnail = await Task.detached(priority: .utility) {
            store.thumbnail(for: attachment, filling: pixels)
        }.value
        guard let thumbnail else { return nil }
        let image = NSImage(cgImage: thumbnail, size: .zero)
        images.setObject(image, forKey: key(attachment, frame))
        return image
    }

    #if DEBUG
    /// The shot run renders synchronously, before any `.task` could finish.
    static func warm(_ attachment: ChatAttachment, from store: ChatAttachmentStore) {
        let size = pixelSize(of: attachment, in: store)
        for shape in [Shape.chip, .tile] {
            let frame = shape.frame(for: size)
            let pixels = CGSize(width: frame.width * scale, height: frame.height * scale)
            guard let thumbnail = store.thumbnail(for: attachment, filling: pixels) else {
                continue
            }
            let image = NSImage(cgImage: thumbnail, size: .zero)
            images.setObject(image, forKey: key(attachment, frame))
        }
    }
    #endif
}
