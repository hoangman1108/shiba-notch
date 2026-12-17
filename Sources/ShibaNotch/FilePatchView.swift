import AppKit
import NotchCore
import SwiftUI
import UniformTypeIdentifiers
import os

/// One file's unified diff, read on demand, with copy, reveal and open.
struct FilePatchView: View {
    let model: AppModel
    let sessionId: String
    let diff: TurnDiff
    let file: TurnFileChange
    @State private var phase: Phase = .loading

    /// About a screen of the detail page; the rest is a copy or an open away.
    nonisolated private static let lineLimit = 120

    enum Phase: Equatable {
        case loading
        case loaded(FilePatch, PatchPreview)
        case failed(String)
    }

    private var fileURL: URL {
        URL(fileURLWithPath: diff.worktreeRoot).appending(path: file.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch phase {
            case .loading:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Reading the diff…")
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 6)
            case let .failed(message):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.statusDangerText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            case let .loaded(patch, preview):
                PatchLinesBlock(preview: preview)
                notes(patch: patch, preview: preview)
                PatchActions(patchText: patch.text, fileURL: fileURL, file: file)
            }
        }
        .task(id: file.path) { await load() }
    }

    @ViewBuilder private func notes(patch: FilePatch, preview: PatchPreview) -> some View {
        let hidden = preview.hiddenLineCount
        if patch.isTruncated || hidden > 0 {
            VStack(alignment: .leading, spacing: 2) {
                if hidden > 0 {
                    Text("\(hidden) more lines not shown. Copy the patch or open the file.")
                }
                if patch.isTruncated {
                    Text("Truncated: the diff passed \(TurnDiffLimits.maxPatchBytes / 1024) KB.")
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 6)
        }
    }

    private func load() async {
        phase = .loading
        do {
            let patch = try await model.turnDiffs.patch(for: file.path, in: diff)
            let preview = await Task.detached(priority: .userInitiated) {
                PatchPreview.parse(patch.text, limit: Self.lineLimit)
            }.value
            phase = .loaded(patch, preview)
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(failureMessage(error))
        }
    }

    /// The tracker deletes a diff's objects once a newer turn stops, so a failure then is
    /// expected and names the cause rather than git's error.
    private func failureMessage(_ error: any Error) -> String {
        let replaced = model.readingTurnDiffs[sessionId] != nil
            || model.turnChanges[sessionId]?.diff != diff
        if replaced { return "A newer turn replaced this diff." }
        return "Could not read the diff: \(error.localizedDescription)"
    }
}

/// Monospaced lines that scroll sideways; tints span the block's full width even when every
/// line is short.
private struct PatchLinesBlock: View {
    let preview: PatchPreview
    @State private var blockWidth: CGFloat = 0

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(preview.lines) { line in
                    Text(verbatim: line.text.isEmpty ? " " : line.text)
                        .font(.system(size: 11).monospaced())
                        .foregroundStyle(textColor(line.kind))
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(fill(line.kind))
                }
            }
            .padding(.vertical, 4)
            .frame(minWidth: blockWidth, alignment: .leading)
            .textSelection(.enabled)
        }
        .scrollIndicators(.automatic)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { blockWidth = $0 }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceCode))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityLabel("Diff, \(preview.lines.count) lines")
    }

    private func textColor(_ kind: PatchLineKind) -> Color {
        switch kind {
        case .hunk: Theme.statusWorkingText
        case .note: Theme.textTertiary
        case .added, .removed, .context: Theme.textCode
        }
    }

    private func fill(_ kind: PatchLineKind) -> Color {
        switch kind {
        case .added: Theme.diffAddedFill
        case .removed: Theme.diffRemovedFill
        case .hunk, .context, .note: Theme.surfaceNone
        }
    }
}

/// Copy patch, reveal in Finder, open in a text editor. A deleted file has nothing on disk
/// to reveal or open.
private struct PatchActions: View {
    let patchText: String
    let fileURL: URL
    let file: TurnFileChange
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?

    private var fileExists: Bool {
        file.status != .deleted && FileManager.default.fileExists(atPath: fileURL.path)
    }

    private var openAvailability: ChangedFileOpener.Availability {
        ChangedFileOpener.availability(of: file, existsOnDisk: fileExists)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: copy) {
                HStack(spacing: 4) {
                    SwapIcon(symbol: copied ? "checkmark" : "doc.on.doc")
                    Text(copied ? "Copied" : "Copy patch")
                }
            }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .accessibilityLabel(copied ? "Patch copied" : "Copy patch")
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .disabled(!fileExists)
            openButton
            Spacer(minLength: 0)
        }
        .onDisappear { resetTask?.cancel() }
    }

    @ViewBuilder private var openButton: some View {
        let availability = openAvailability
        let button = Button("Open") { TextEditorOpener.open(fileURL) }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
        switch availability {
        case .available:
            button.help("Open in your text editor")
        case .unavailable(let reason):
            button.disabled(true).help(reason)
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(patchText, forType: .string)
        withAnimation(.spring(duration: 0.3, bounce: 0)) { copied = true }
        resetTask?.cancel()
        resetTask = Task {
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
            withAnimation(.spring(duration: 0.3, bounce: 0)) { copied = false }
        }
    }
}

/// An SF Symbol that swaps with scale 0.25→1, opacity and a 4pt blur; opacity only under
/// Reduce Motion.
private struct SwapIcon: View {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .id(symbol)
                .transition(reduceMotion ? .opacity : .iconSwap)
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}

private struct BlurEffect: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

extension AnyTransition {
    static var iconSwap: AnyTransition {
        .scale(scale: 0.25)
            .combined(with: .opacity)
            .combined(with: .modifier(active: BlurEffect(radius: 4), identity: BlurEffect(radius: 0)))
    }
}

/// Opens a file as a document in a text editor, never in the app its type would launch.
private enum TextEditorOpener {
    private static let log = Logger(subsystem: "dev.shiba.notch", category: "open-file")

    @MainActor static func open(_ file: URL) {
        let workspace = NSWorkspace.shared
        let plainTextDefault = workspace.urlForApplication(toOpen: .plainText)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        let bundleID = ChangedFileOpener.editorBundleID(plainTextDefault: plainTextDefault)
        guard let editor = workspace.urlForApplication(withBundleIdentifier: bundleID) else {
            log.error("No app for \(bundleID, privacy: .public) to open a changed file")
            return
        }
        workspace.open(
            [file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration()
        ) { _, error in
            guard let error else { return }
            log.error("Opening a changed file failed: \(error.localizedDescription)")
        }
    }
}
