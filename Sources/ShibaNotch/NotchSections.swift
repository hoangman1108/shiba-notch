import AppKit
import NotchCore
import SwiftUI

/// Approvals are pinned above the scrolling details so a time-limited Allow/Deny is never
/// scrolled out of view. The panel reports its content height so the shape can hug it.
struct ExpandedNotchView: View {
    let model: AppModel
    let notchHeight: CGFloat
    let notchWidth: CGFloat
    let maxHeight: CGFloat
    let onHeightChange: (CGFloat) -> Void

    @State private var approvalsHeight: CGFloat = 0
    @State private var detailsHeight: CGFloat = 0

    private static let maxApprovalsHeight: CGFloat = 240
    private static let separatorHeight: CGFloat = 1
    private static let fadeHeight: CGFloat = 24
    private static let horizontalInset: CGFloat = 12

    private var hasApprovals: Bool { !model.approvals.isEmpty }

    private var tabSelection: Binding<PanelTab> {
        Binding(get: { model.cleaner.tab }, set: { model.cleaner.tab = $0 })
    }

    private var approvalsVisibleHeight: CGFloat {
        hasApprovals ? min(approvalsHeight, Self.maxApprovalsHeight) + Self.separatorHeight : 0
    }

    private var detailsVisibleHeight: CGFloat {
        let room = maxHeight - notchHeight - approvalsVisibleHeight
        return max(0, min(detailsHeight, room))
    }

    private var detailsOverflow: Bool { detailsHeight > detailsVisibleHeight + 0.5 }

    private var isMeasured: Bool { detailsHeight > 0 && (!hasApprovals || approvalsHeight > 0) }

    private var panelHeight: CGFloat {
        notchHeight + approvalsVisibleHeight + detailsVisibleHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderBand(model: model, notchWidth: notchWidth, height: notchHeight)
            if hasApprovals {
                approvals
                Theme.separator
                    .frame(height: Self.separatorHeight)
                    .padding(.horizontal, Self.horizontalInset + 8)
            }
            details
        }
        .frame(height: panelHeight, alignment: .top)
        .onChange(of: panelHeight) { _, height in
            // State starts at 0 on every expand; reporting before measuring would aim the
            // shape at the bare notch height mid-expand.
            if isMeasured { onHeightChange(height) }
        }
    }

    private var approvals: some View {
        ScrollView {
            ApprovalsSection(approvals: model.approvals) { id, decision in
                model.decide(id: id, decision: decision)
            }
            .padding(.horizontal, Self.horizontalInset)
            .padding(.vertical, 12)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { approvalsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .frame(height: min(approvalsHeight, Self.maxApprovalsHeight))
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PanelTabBar(selection: tabSelection, isLocked: hasApprovals)
                    .padding(.bottom, -12)
                switch hasApprovals ? .now : model.cleaner.tab {
                case .now:
                    banners
                    SessionsSection(sessions: model.sessions, links: model.sessionLinks) {
                        model.focus(sessionID: $0)
                    }
                    PullRequestsSection(prs: model.prs)
                case .cleaner:
                    CleanerSection(model: model.cleaner)
                case .usage:
                    UsageSection(report: model.usage)
                        .onAppear { model.refreshUsage(onlyIfOlderThan: 30) }
                }
            }
            .padding(.horizontal, Self.horizontalInset)
            .padding(.top, 12)
            .padding(.bottom, detailsOverflow ? Self.fadeHeight : 16)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { detailsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // With a mouse attached macOS draws wide legacy scrollers; the bottom fade already
        // says more rows sit below, so the panel shows no scroller at all.
        .scrollIndicators(.never)
        .mask { fadeMask }
        .frame(height: detailsVisibleHeight)
    }

    /// A bottom fade tells the user more rows sit below the edge.
    private var fadeMask: some View {
        VStack(spacing: 0) {
            Rectangle()
            if detailsOverflow {
                Rectangle().fill(Theme.fadeMask).frame(height: Self.fadeHeight)
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if let error = model.configError { ErrorBanner(text: error) }
        if let error = model.hotKeyError { ErrorBanner(text: error) }
        if let error = model.prError { ErrorBanner(text: error) }
    }
}

struct ErrorBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(Theme.statusWarning)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardBackground(fill: Theme.statusWarningFill))
    }
}

/// Radius 14 with 8 padding keeps 6pt controls concentric, and 14 + 12 panel inset meets the
/// panel's 26pt bottom corners.
struct CardBackground: View {
    var fill = Theme.surfaceCard

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.surfaceCardRing, lineWidth: 1)
            )
    }
}

struct SectionHeader: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.headline)
            if let count {
                Text("\(count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Filled pill for Allow/Deny; radius 6 sits concentric inside the 14pt card's 8pt padding.
struct ActionButtonStyle: ButtonStyle {
    let fill: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.actionLabel)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minWidth: 64)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Leading column shared by session and PR rows, so titles in both sections start on one edge.
let glyphColumnWidth: CGFloat = 28
