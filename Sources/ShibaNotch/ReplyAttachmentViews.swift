import AppKit
import NotchCore
import SwiftUI
import UniformTypeIdentifiers

/// Reads what Command-V or a drop carries into attachments; the limits live in NotchCore.
enum AttachmentSources {
    /// nil when the paste belongs to the text field (plain text, or nothing it can attach).
    static func pasted(
        from pasteboard: NSPasteboard
    ) -> [Result<ReplyAttachment, AttachmentRejection>]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        let image = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        let action = AttachmentIntake.pasteAction(
            hasFileURLs: !(urls ?? []).isEmpty,
            hasImage: image != nil,
            hasText: pasteboard.string(forType: .string) != nil)
        guard action == .attach else { return nil }
        if let urls, !urls.isEmpty { return urls.map(AttachmentIntake.attachment(forFile:)) }
        return image.map { [AttachmentIntake.attachment(forImageData: $0)] }
    }

    @MainActor
    static func dropped(
        _ provider: NSItemProvider
    ) async -> Result<ReplyAttachment, AttachmentRejection>? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url)
                }
            }
            return url.map(AttachmentIntake.attachment(forFile:))
        }
        guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else {
            return nil
        }
        let data = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) {
                data, _ in continuation.resume(returning: data)
            }
        }
        let name = provider.suggestedName ?? "Dropped image"
        return data.map { AttachmentIntake.attachment(forImageData: $0, name: name) }
    }
}

/// Command-V reaches the field editor, which ignores an image-only pasteboard, so a local
/// monitor takes the paste first while the message field is focused.
@MainActor final class PasteMonitor {
    private var monitor: Any?

    func start(isActive: @escaping @MainActor () -> Bool, onPaste: @escaping @MainActor (
        [Result<ReplyAttachment, AttachmentRejection>]
    ) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == .command, event.charactersIgnoringModifiers == "v" else { return event }
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard isActive(), let results = AttachmentSources.pasted(from: .general) else {
                    return false
                }
                onPaste(results)
                return true
            }
            return handled ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    isolated deinit {
        stop()
    }
}

/// The attachments above the message field, each with a remove button.
struct AttachmentStrip: View {
    let attachments: [ReplyAttachment]
    let remove: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { attachment in
                    AttachmentThumbnail(attachment: attachment) { remove(attachment.id) }
                }
            }
        }
    }
}

private struct AttachmentThumbnail: View {
    let attachment: ReplyAttachment
    let remove: () -> Void

    @State private var image: NSImage?
    private static let side: CGFloat = 44

    var body: some View {
        ZStack(alignment: .topTrailing) {
            preview
                .frame(width: Self.side, height: Self.side)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.textTertiary.opacity(0.4), lineWidth: 0.5))
                .help(attachment.name)
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.textPrimary, Theme.surfaceControl)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .offset(x: 5, y: -5)
            .help("Remove")
            .accessibilityLabel("Remove \(attachment.name)")
        }
        .padding(.top, 5)
        .padding(.trailing, 5)
        .task(id: attachment.id) {
            if case let .imageData(data, _) = attachment.content { image = NSImage(data: data) }
        }
    }

    @ViewBuilder private var preview: some View {
        if let image {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            VStack(spacing: 2) {
                Image(systemName: attachment.isImage ? "photo" : "doc")
                    .font(.system(size: 14))
                Text(verbatim: attachment.name)
                    .font(.system(size: 8))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 2)
            }
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.surfaceCode)
        }
    }
}
