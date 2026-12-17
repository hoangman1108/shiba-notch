import NotchCore
import SwiftUI

/// The "Finished" strip for the latest completion, in the approval banner's slot and size.
struct CompletionBanner: View {
    let completion: Completion
    let othersCount: Int
    /// The turn's before/after pair of the session's local page, when one was captured.
    var captures: TurnCapture?
    /// Nil once the session has ended, since its diff went with it.
    let onShowChanges: (() -> Void)?
    let onOpen: () -> Void

    private var duration: String? { completion.duration.map(CompletionSummary.duration) }

    var body: some View {
        HStack(spacing: 10) {
            doneTile
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                if let summary = completion.summary {
                    Text(verbatim: summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let captures { thumbnails(captures) }
            if let diff = completion.turnDiff, diff.hasChanges {
                if let onShowChanges {
                    ShowChangesButton(summary: diff, action: onShowChanges)
                } else {
                    TurnDiffLabel(summary: diff)
                }
            }
            if let duration {
                Text(duration)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize()
                    .accessibilityLabel("ran \(duration)")
            }
            if completion.canOpen {
                Button("Open", action: onOpen)
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                    .accessibilityLabel("Open \(completion.project)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func thumbnails(_ turn: TurnCapture) -> some View {
        if let onShowChanges {
            Button(action: onShowChanges) { CaptureThumbnails(turn: turn) }
                .buttonStyle(PressScaleStyle())
                .help(turn.diff.map { "Show before and after, \($0.label)" }
                    ?? "Show before and after")
        } else {
            CaptureThumbnails(turn: turn)
        }
    }

    private var doneTile: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.statusSuccess)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceControl)
            )
            .accessibilityHidden(true)
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Finished")
                .font(.system(size: 12, weight: .semibold))
                .fixedSize()
            Text(verbatim: completion.project)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if othersCount > 0 {
                Text("+\(othersCount)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.statusSuccess)
                    .fixedSize()
                    .accessibilityLabel("\(othersCount) more finished")
            }
        }
    }
}

/// "4 files +38 −12", with the line counts in add and delete colours.
struct TurnDiffLabel: View {
    let summary: TurnDiffSummary

    var body: some View {
        let files = summary.filesChanged == 1 ? "1 file" : "\(summary.filesChanged) files"
        HStack(spacing: 4) {
            Text(verbatim: files).foregroundStyle(Theme.textTertiary)
            Text(verbatim: "+\(summary.insertions)").foregroundStyle(Theme.statusSuccess)
            Text(verbatim: "\u{2212}\(summary.deletions)").foregroundStyle(Theme.statusDangerText)
        }
        .font(.system(size: 11).monospacedDigit())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(files) changed, \(summary.insertions) added, \(summary.deletions) removed lines")
    }
}

/// The diff summary as a quiet button that opens the agent detail at its Changes.
private struct ShowChangesButton: View {
    let summary: TurnDiffSummary
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TurnDiffLabel(summary: summary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Theme.surfaceHover : Theme.surfaceControl))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .help("Show changes")
        .accessibilityLabel("Show changes: \(summary.label)")
    }
}
