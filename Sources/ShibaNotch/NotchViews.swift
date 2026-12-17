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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let collapsedRadius: CGFloat = 10
    private static let expandedRadius: CGFloat = 26

    private var isExpanded: Bool { layout.isExpanded }

    var body: some View {
        ZStack(alignment: .top) {
            surface
            content.clipShape(reduceMotion ? expandedShape : currentShape)
        }
        .frame(width: layout.expandedWidth, height: layout.maxExpandedHeight, alignment: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.hasActiveSessions)
        .animation(
            reduceMotion ? nil : .spring(duration: 0.3, bounce: 0),
            value: layout.expandedHeight
        )
        .animation(morphAnimation, value: isExpanded)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .foregroundStyle(Theme.textPrimary)
        .preferredColorScheme(.dark)
    }

    /// With reduce motion the two sizes crossfade instead of morphing.
    @ViewBuilder private var surface: some View {
        if reduceMotion {
            ZStack(alignment: .top) {
                collapsedShape.fill(Theme.notchBackground)
                expandedShape.fill(Theme.notchBackground).opacity(isExpanded ? 1 : 0)
            }
        } else {
            currentShape.fill(Theme.notchBackground)
        }
    }

    private var content: some View {
        ZStack(alignment: .top) {
            CollapsedNotchView(
                sessions: model.sessions,
                notchWidth: layout.notchSize.width,
                isHidden: isExpanded
            )
            .frame(height: layout.notchSize.height)
            .opacity(isExpanded ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isExpanded)
            .accessibilityHidden(isExpanded)
            if isExpanded {
                ExpandedNotchView(
                    model: model,
                    notchHeight: layout.notchSize.height,
                    maxHeight: layout.maxExpandedHeight,
                    onHeightChange: { layout.expandedHeight = $0 }
                )
                .frame(width: layout.expandedWidth)
                .onExitCommand(perform: onCollapse)
                .transition(revealTransition)
            }
        }
        .animation(revealAnimation, value: isExpanded)
        .frame(width: layout.expandedWidth, height: layout.maxExpandedHeight, alignment: .top)
    }

    private var collapsedShape: NotchShape {
        let wings = model.hasActiveSessions ? 2 * NotchGeometry.wingWidth : 0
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

    private var currentShape: NotchShape { isExpanded ? expandedShape : collapsedShape }

    /// Collapse waits for the content to fade first, so nothing is clipped mid-shrink.
    private var morphAnimation: Animation? {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return isExpanded
            ? .spring(duration: 0.35, bounce: 0)
            : .spring(duration: 0.28, bounce: 0).delay(0.08)
    }

    /// Content appears once the shape has mostly grown, and leaves before it shrinks.
    private var revealAnimation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return isExpanded ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.1)
    }

    private var revealTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(active: RevealEffect(hidden: true), identity: RevealEffect(hidden: false))
    }
}

struct CollapsedNotchView: View {
    let sessions: [AgentSession]
    let notchWidth: CGFloat
    let isHidden: Bool

    private static let dotsPerWing = 3

    var body: some View {
        let wings = Self.split(sessions)
        HStack(spacing: 0) {
            wing(wings.left, overflow: 0)
                .padding(.trailing, 6)
                .frame(width: NotchGeometry.wingWidth, alignment: .trailing)
            Color.clear.frame(width: notchWidth)
            wing(wings.right, overflow: wings.overflow)
                .padding(.leading, 6)
                .frame(width: NotchGeometry.wingWidth, alignment: .leading)
        }
        .animation(.easeOut(duration: 0.15), value: wings.left.map(\.id) + wings.right.map(\.id))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sessions.isEmpty ? "No Claude sessions" : "\(sessions.count) sessions")
    }

    /// Stable id order so a dot keeps its slot while its session works, filled alternately so
    /// both wings stay balanced. Past six sessions the right wing ends in a "+N" count.
    private static func split(
        _ sessions: [AgentSession]
    ) -> (left: [AgentSession], right: [AgentSession], overflow: Int) {
        let ordered = sessions.sorted { $0.id < $1.id }
        let capacity = 2 * dotsPerWing
        guard ordered.count > capacity else {
            let indices = Array(ordered.indices)
            return (
                indices.filter { $0.isMultiple(of: 2) }.map { ordered[$0] },
                indices.filter { !$0.isMultiple(of: 2) }.map { ordered[$0] },
                0
            )
        }
        let left = Array(ordered.prefix(dotsPerWing))
        let right = [ordered[dotsPerWing]]
        return (left, right, ordered.count - left.count - right.count)
    }

    private func wing(_ items: [AgentSession], overflow: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(items) { session in
                PhaseDot(phase: session.phase, size: 5, pulses: !isHidden)
                    .transition(.opacity)
                    .accessibilityLabel("\(session.projectName): \(session.phase.label)")
            }
            if overflow > 0 {
                // Two digits would run past the 30pt wing into the corner curve.
                Text(overflow > 9 ? "9+" : "+\(overflow)")
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize()
                    .accessibilityLabel("\(overflow) more")
            }
        }
    }
}

struct PhaseDot: View {
    let phase: AgentPhase
    let size: CGFloat
    var pulses = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if pulses, phase == .waitingForApproval, !reduceMotion {
            dot.phaseAnimator([1.0, 0.45]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.7) }
        } else {
            dot
        }
    }

    private var dot: some View {
        Circle().fill(phase.color).frame(width: size, height: size)
    }
}

extension AgentPhase {
    var color: Color {
        switch self {
        case .working: Theme.statusWorking
        case .waitingForApproval, .needsInput: Theme.statusAttention
        case .idle, .ended: Theme.statusNeutral
        }
    }

    var textColor: Color {
        switch self {
        case .working: Theme.statusWorkingText
        case .waitingForApproval, .needsInput: Theme.statusAttention
        case .idle, .ended: Theme.statusNeutral
        }
    }

    var label: String {
        switch self {
        case .working: "Working"
        case .waitingForApproval: "Waiting for approval"
        case .needsInput: "Needs input"
        case .idle: "Idle"
        case .ended: "Ended"
        }
    }
}
