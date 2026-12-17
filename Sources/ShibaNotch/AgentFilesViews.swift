import AppKit
import NotchCore
import Quartz
import SwiftUI

/// The Inbox card for files an agent sent: thumbnails that open Quick Look, then reveal,
/// Attach to reply and close. It stays until closed.
struct AgentFilesCardView: View {
    let card: AgentFilesCard
    /// nil once the sending session is gone, or when there never was one.
    let onAttach: (() -> Void)?
    let onClose: () -> Void

    private var urls: [URL] { card.files.map(\.file) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                InboxTile(
                    symbol: card.heading == "Photos" ? "photo.on.rectangle" : "doc.on.doc",
                    color: Theme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(card.heading).font(.system(size: 12, weight: .semibold)).fixedSize()
                        Text(verbatim: card.project)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        AgeText(since: card.receivedAt)
                    }
                    Text(verbatim: detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DismissButton(action: onClose)
                    .accessibilityLabel("Close \(card.heading.lowercased()) from \(card.project)")
            }
            thumbnails
            actions
        }
        .padding(8)
        .background(CardBackground())
        .accessibilityElement(children: .contain)
    }

    /// The proof's title when the files came from an unmatched `shiba proof`, else the names.
    private var detail: String {
        let names = card.files.map(\.originalName).joined(separator: ", ")
        guard let title = card.title else { return names }
        return "\(title) · \(names)"
    }

    private var thumbnails: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(card.files.enumerated()), id: \.element.id) { index, file in
                    Button { QuickLookPreview.shared.show(urls, at: index) } label: {
                        AgentFileThumbnail(file: file)
                    }
                    .buttonStyle(PressScaleStyle())
                    .help("Quick Look \(file.originalName)")
                    .accessibilityLabel("Quick Look \(file.originalName)")
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var actions: some View {
        HStack(spacing: 4) {
            Button("Quick Look") { QuickLookPreview.shared.show(urls, at: 0) }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .help("Show in Finder")
            Spacer(minLength: 8)
            if let onAttach {
                Button("Attach to reply", action: onAttach)
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                    .help("Adds these files' paths to the session's message field")
            }
        }
    }
}

/// 64×40 crop of an image, or a document glyph with the name for a PDF.
private struct AgentFileThumbnail: View {
    let file: StoredAgentFile

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Group {
            if file.kind.isImage, let image = CaptureImages.image(at: file.file) {
                Image(nsImage: image).resizable().interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                VStack(spacing: 2) {
                    Image(systemName: "doc.richtext").font(.system(size: 13))
                    Text(verbatim: file.originalName)
                        .font(.system(size: 8))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 3)
                }
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surfaceCode)
            }
        }
        .frame(width: 64, height: 40)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
    }
}

/// Shows files in the shared Quick Look panel. The notch panel never becomes key, so the
/// data source is set directly rather than through the responder chain.
@MainActor
final class QuickLookPreview: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookPreview()

    private var items: [URL] = []

    func show(_ urls: [URL], at index: Int) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        items = urls
        NSApp.activate()
        panel.dataSource = self
        panel.reloadData()
        panel.currentPreviewItemIndex = min(max(index, 0), urls.count - 1)
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { items.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int)
        -> (any QLPreviewItem)!
    {
        let url: URL? = MainActor.assumeIsolated {
            items.indices.contains(index) ? items[index] : nil
        }
        return url.map { $0 as NSURL }
    }
}
