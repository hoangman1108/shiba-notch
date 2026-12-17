import NotchCore
import SwiftUI

/// The files of one message: removable in a field, click-to-open once sent.
struct AttachmentChips: View {
    let attachments: [ChatAttachment]
    var onOpen: ((ChatAttachment) -> Void)?
    var onRemove: ((ChatAttachment) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { attachment in
                    AttachmentChip(
                        attachment: attachment,
                        onOpen: onOpen.map { open in { open(attachment) } },
                        onRemove: onRemove.map { remove in { remove(attachment) } })
                }
            }
        }
        .scrollClipDisabled()
    }
}

private struct AttachmentChip: View {
    let attachment: ChatAttachment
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
        let content = HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(verbatim: attachment.name)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160, alignment: .leading)
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.leading, 8)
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
