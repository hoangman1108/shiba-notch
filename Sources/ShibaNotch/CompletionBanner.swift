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

    /// The text column's ideal width: below it the row drops the thumbnails, then the duration.
    /// At 72 a typical row (two thumbnails, "6 files +184 −22", duration, Open) still fits 472.
    private static let textIdealWidth: CGFloat = 72

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(showsThumbnails: true, showsDuration: true)
            row(showsThumbnails: false, showsDuration: true)
            row(showsThumbnails: false, showsDuration: false)
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }

    private func row(showsThumbnails: Bool, showsDuration: Bool) -> some View {
        HStack(spacing: 10) {
            FinishedAvatar()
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
            .frame(
                minWidth: 0, idealWidth: Self.textIdealWidth, maxWidth: .infinity,
                alignment: .leading)
            if showsThumbnails, let captures { thumbnails(captures) }
            if let diff = completion.turnDiff, diff.hasChanges {
                if let onShowChanges {
                    ShowChangesButton(summary: diff, action: onShowChanges)
                } else {
                    TurnDiffLabel(summary: diff)
                }
            }
            if showsDuration, let duration {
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
            Text(verbatim: "+" + TurnDiffSummary.compactCount(summary.insertions))
                .foregroundStyle(Theme.statusSuccess)
            Text(verbatim: "\u{2212}" + TurnDiffSummary.compactCount(summary.deletions))
                .foregroundStyle(Theme.statusDangerText)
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
                        .fill(isHovered ? Theme.surfaceControlHover : Theme.surfaceControl))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .help("Show changes")
        .accessibilityLabel("Show changes: \(summary.label)")
    }
}
