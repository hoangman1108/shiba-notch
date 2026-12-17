import AppKit
import NotchCore
import SwiftUI

/// The code the last turn changed: the whole Before/After area when the turn has no
/// screenshots, and the code half of its Changes mode when it does.
struct ChangesSection: View {
    let model: AppModel
    let sessionId: String
    var showsHeader = true

    var body: some View {
        let state = model.turnChangesState(for: sessionId)
        if state != .none {
            VStack(alignment: .leading, spacing: 8) {
                if showsHeader || state.isReading {
                    HStack(spacing: 6) {
                        if showsHeader { CapsSectionHeader(title: "Changes", count: nil) }
                        if state.isReading {
                            ProgressView().controlSize(.mini)
                                .accessibilityLabel("Reading changes")
                        }
                    }
                }
                content(state)
            }
        }
    }

    @ViewBuilder private func content(_ state: TurnChangesState) -> some View {
        switch state {
        case .none:
            EmptyView()
        case .reading(previous: nil):
            StatusLine(text: "Reading this turn's changes…", color: Theme.textTertiary)
        case let .reading(previous?), let .ready(previous):
            TurnChangesCard(model: model, sessionId: sessionId, changes: previous)
                .id(previous.diff.objects.directory)
        case let .failed(message):
            ErrorBanner(text: message)
        }
    }
}

private struct StatusLine: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
    }
}

/// Header with the prompt that caused the turn, then the file list. One file opens at a time
/// so the page stays short; a new turn re-creates the card, which closes it.
private struct TurnChangesCard: View {
    let model: AppModel
    let sessionId: String
    let changes: TurnChanges
    @State private var openPath: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var diff: TurnDiff { changes.diff }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if diff.summary.isEmpty, diff.summary.largeFilesSkipped == 0 {
                Text("No file changes in this turn")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(diff.files) { file in
                        fileEntry(file)
                    }
                }
                if diff.isFileListTruncated {
                    Text("\(diff.summary.filesChanged - diff.files.count) more files not listed")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            if let skipped = diff.summary.skippedLabel {
                Text(skipped)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .help("Untracked files over 1 MB are left out of the turn diff")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: changes.prompt ?? "Last turn")
                .font(.system(size: 12))
                .foregroundStyle(changes.prompt == nil ? Theme.textSecondary : Theme.textUserPrompt)
                .lineLimit(2)
                .help(changes.prompt ?? "")
            HStack(spacing: 6) {
                AgeText(since: changes.finishedAt)
                if !diff.summary.isEmpty { TurnDiffLabel(summary: diff.summary) }
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder private func fileEntry(_ file: TurnFileChange) -> some View {
        let isOpen = openPath == file.path
        ChangedFileRow(file: file, isOpen: isOpen) {
            withAnimation(toggleAnimation) { openPath = isOpen ? nil : file.path }
        }
        if isOpen {
            FilePatchView(model: model, sessionId: sessionId, diff: diff, file: file)
                .padding(.bottom, 6)
                .transition(.opacity)
        }
    }

    private var toggleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
    }
}

/// Status letter, folders dimmed with the name kept whole, then the line counts.
private struct ChangedFileRow: View {
    let file: TurnFileChange
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovered = false

    private var path: ChangedPath { ChangedPath(file.path) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                FileStatusGlyph(status: file.status)
                Text("\(folderText)\(nameText)")
                    .font(.system(size: 11).monospaced())
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                counts
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered || isOpen ? Theme.surfaceHover : Theme.surfaceNone))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .help(file.path)
        .accessibilityLabel(spokenLabel)
        .accessibilityHint(isOpen ? "Hides the diff" : "Shows the diff")
    }

    private var folderText: Text {
        Text(verbatim: path.folder).foregroundStyle(Theme.textTertiary)
    }

    private var nameText: Text {
        Text(verbatim: path.name).foregroundStyle(Theme.textPrimary)
    }

    @ViewBuilder private var counts: some View {
        if let added = file.insertions, let removed = file.deletions {
            HStack(spacing: 4) {
                Text(verbatim: "+\(added)").foregroundStyle(Theme.statusSuccess)
                Text(verbatim: "\u{2212}\(removed)").foregroundStyle(Theme.statusDangerText)
            }
            .font(.system(size: 11).monospacedDigit())
            .fixedSize()
        } else {
            Text("binary")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
        }
    }

    private var spokenLabel: String {
        let lines = file.insertions.map { "\($0) added, \(file.deletions ?? 0) removed" }
        return "\(file.status.spokenName) \(file.path), \(lines ?? "binary")"
    }
}

private struct FileStatusGlyph: View {
    let status: TurnFileStatus

    var body: some View {
        Text(verbatim: status.letter)
            .font(.system(size: 10, weight: .bold).monospaced())
            .foregroundStyle(status.color)
            .frame(width: 16, height: 16)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.surfaceControl))
            .accessibilityHidden(true)
    }
}

extension TurnFileStatus {
    var letter: String {
        switch self {
        case .added: "A"
        case .modified: "M"
        case .deleted: "D"
        case .typeChanged: "T"
        }
    }

    var spokenName: String {
        switch self {
        case .added: "Added"
        case .modified: "Modified"
        case .deleted: "Deleted"
        case .typeChanged: "Type changed"
        }
    }

    var color: Color {
        switch self {
        case .added: Theme.statusSuccess
        case .modified: Theme.statusWorkingText
        case .deleted: Theme.statusDangerText
        case .typeChanged: Theme.statusWarning
        }
    }
}
