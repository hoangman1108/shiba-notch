import AppKit
import NotchCore
import SwiftUI

/// The black surface hanging from the notch. Width, height and bottom radius animate on the
/// render path, so expanding never re-lays out the window or the content inside it.
struct NotchShape: Shape {
    var width: CGFloat
    var height: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), bottomRadius) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let surface = CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height)
        let radius = max(0, min(bottomRadius, width / 2, height / 2))
        return UnevenRoundedRectangle(
            bottomLeadingRadius: radius,
            bottomTrailingRadius: radius,
            style: .continuous
        )
        .path(in: surface)
    }
}

private struct RevealEffect: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.96 : 1, anchor: .top)
            .blur(radius: hidden ? 4 : 0)
    }
}

struct NotchRootView: View {
    let model: AppModel
    let layout: NotchLayout
    let onCollapse: () -> Void
    let onOpenApprovals: () -> Void
    let onShowChanges: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let collapsedRadius: CGFloat = 10
    private static let bannerRadius: CGFloat = 20
    private static let expandedRadius: CGFloat = 26

    private var isExpanded: Bool { layout.isExpanded }
    private var mode: NotchMode { layout.mode }

    var body: some View {
        ZStack(alignment: .top) {
            surface
            content.clipShape(reduceMotion ? expandedShape : currentShape)
        }
        .frame(width: layout.expandedWidth, height: layout.detailMaxHeight, alignment: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.wingActivity)
        .animation(
            reduceMotion ? nil : .spring(duration: 0.3, bounce: 0),
            value: layout.expandedHeight
        )
        .animation(morphAnimation, value: mode)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .foregroundStyle(Theme.textPrimary)
        .preferredColorScheme(.dark)
    }

    /// With reduce motion the three sizes crossfade instead of morphing.
    @ViewBuilder private var surface: some View {
        if reduceMotion {
            ZStack(alignment: .top) {
                collapsedShape.fill(Theme.notchBackground)
                bannerShape.fill(Theme.notchBackground).opacity(mode == .banner ? 1 : 0)
                expandedShape.fill(Theme.notchBackground).opacity(isExpanded ? 1 : 0)
            }
        } else {
            currentShape.fill(Theme.notchBackground)
        }
    }

    private var content: some View {
        ZStack(alignment: .top) {
            CollapsedNotchView(
                activity: model.wingActivity,
                sessions: model.sessions,
                notchWidth: layout.notchSize.width
            )
            .frame(height: layout.notchSize.height)
            .opacity(isExpanded ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isExpanded)
            .accessibilityHidden(isExpanded)
            if mode == .banner, let banner = model.banner {
                bannerView(banner)
                    .padding(.top, layout.notchSize.height)
                    .frame(width: layout.bannerWidth, height: bannerHeight, alignment: .top)
                    .transition(revealTransition)
            }
            if isExpanded {
                ExpandedNotchView(
                    model: model,
                    notchHeight: layout.notchSize.height,
                    notchWidth: layout.notchSize.width,
                    tabMaxHeight: layout.maxExpandedHeight,
                    detailMaxHeight: layout.detailMaxHeight,
                    onHeightChange: { layout.expandedHeight = $0 },
                    onCollapse: onCollapse
                )
                .frame(width: layout.expandedWidth)
                .transition(revealTransition)
            }
        }
        .animation(revealAnimation, value: mode)
        .frame(width: layout.expandedWidth, height: layout.detailMaxHeight, alignment: .top)
    }

    @ViewBuilder private func bannerView(_ banner: NotchBanner) -> some View {
        switch banner {
        case let .approval(approval, waitingCount):
            ApprovalBanner(
                approval: approval,
                waitingCount: waitingCount,
                decide: { model.decide(id: $0, decision: $1) },
                onOpen: onOpenApprovals,
                appName: model.focusAppName(sessionID: approval.sessionId),
                openSession: { model.focus(sessionID: approval.sessionId) },
                onTyping: { model.onBannerTyping?($0) }
            )
        case let .completion(completion, othersCount):
            CompletionBanner(
                completion: completion,
                othersCount: othersCount,
                captures: model.capturePair(for: completion),
                onShowChanges: model.canShowChanges(sessionId: completion.sessionId)
                    ? { onShowChanges(completion.sessionId) } : nil
            ) {
                model.openCompletion(completion)
            }
        }
    }

    private var collapsedShape: NotchShape {
        let wings = model.wingActivity != nil ? 2 * NotchGeometry.wingWidth : 0
        return NotchShape(
            width: layout.notchSize.width + wings,
            height: layout.notchSize.height,
            bottomRadius: Self.collapsedRadius
        )
    }

    private var expandedShape: NotchShape {
        NotchShape(
            width: layout.expandedWidth,
            height: layout.expandedHeight,
            bottomRadius: Self.expandedRadius
        )
    }

    private var bannerHeight: CGFloat {
        model.banner?.isQuestion == true ? layout.questionBannerHeight : layout.bannerHeight
    }

    private var bannerShape: NotchShape {
        NotchShape(
            width: layout.bannerWidth,
            height: bannerHeight,
            bottomRadius: Self.bannerRadius
        )
    }

    private var currentShape: NotchShape {
        switch mode {
        case .collapsed: collapsedShape
        case .banner: bannerShape
        case .expanded: expandedShape
        }
    }

    /// Shrinking waits for the content to fade first, so nothing is clipped mid-shrink.
    private var morphAnimation: Animation? {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return layout.isGrowing
            ? .spring(duration: 0.35, bounce: 0)
            : .spring(duration: 0.28, bounce: 0).delay(0.08)
    }

    /// Content appears once the shape has mostly grown, and leaves before it shrinks.
    private var revealAnimation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return layout.isGrowing ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.1)
    }

    private var revealTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(active: RevealEffect(hidden: true), identity: RevealEffect(hidden: false))
    }
}

/// Stays mounted at opacity 0 while expanded, so it runs no repeating effect: one would keep
/// drawing behind the expanded panel, and a dismissed notch must not nag. Each wing holds one
/// item of the current `WingActivity`: the leading wing its glyph, the trailing wing a count.
struct CollapsedNotchView: View {
    let activity: WingActivity?
    let sessions: [AgentSession]
    let notchWidth: CGFloat

    private static let outerInset: CGFloat = 10

    var body: some View {
        HStack(spacing: 0) {
            // Fixed clear wings with the content overlaid: an EmptyView takes no width even
            // inside .frame(width:), which shifted the row half a wing off the notch.
            Color.clear
                .frame(width: NotchGeometry.wingWidth)
                .overlay(alignment: .leading) { leading.padding(.leading, Self.outerInset) }
            Color.clear.frame(width: notchWidth)
            Color.clear
                .frame(width: NotchGeometry.wingWidth)
                .overlay(alignment: .trailing) { trailing.padding(.trailing, Self.outerInset) }
        }
        .animation(.easeOut(duration: 0.15), value: activity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenSummary(sessions, activity: activity))
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .session(let phase, _):
            MiniAvatar(phase: phase).transition(.opacity)
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.statusSuccess)
                .frame(width: 10, height: 10)
                .transition(.opacity)
        case nil:
            EmptyView()
        }
    }

    /// A count of 1 says nothing the glyph does not, so the wing stays empty.
    @ViewBuilder private var trailing: some View {
        switch activity {
        case .session(let phase, let count) where count > 1:
            WingCount(count: count, color: phase.textColor)
        case .done(let count) where count > 1:
            WingCount(count: count, color: Theme.statusSuccess)
        case .session, .done, nil:
            EmptyView()
        }
    }

    /// Built from every session: the wings show only the highest-priority one.
    static func spokenSummary(_ sessions: [AgentSession], activity: WingActivity?) -> String {
        var parts: [String] = []
        if case .done(let count) = activity { parts.append("\(count) just finished") }
        if sessions.isEmpty {
            parts.append("No Claude sessions")
            return parts.joined(separator: ", ")
        }
        parts.append(sessions.count == 1 ? "1 session" : "\(sessions.count) sessions")
        let phases: [AgentPhase] = [.waitingForApproval, .needsInput, .working]
        for phase in phases {
            let count = sessions.filter { $0.phase == phase }.count
            if count > 0 { parts.append("\(count) \(phase.label.lowercased())") }
        }
        return parts.joined(separator: ", ")
    }
}

private struct WingCount: View {
    let count: Int
    let color: Color

    var body: some View {
        Text(count > 9 ? "9+" : "\(count)")
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .fixedSize()
            .transition(.opacity)
    }
}
