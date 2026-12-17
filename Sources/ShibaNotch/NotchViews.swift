import AppKit
import NotchCore
import SwiftUI

struct NotchRootView: View {
    let model: AppModel
    let layout: NotchLayout
    let onHover: (Bool) -> Void
    let onCollapse: () -> Void

    var body: some View {
        Group {
            if layout.isExpanded {
                ExpandedNotchView(model: model, notchHeight: layout.notchSize.height)
                    .onExitCommand(perform: onCollapse)
            } else {
                CollapsedNotchView(sessions: model.sessions, notchWidth: layout.notchSize.width)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onHover(perform: onHover)
        .preferredColorScheme(.dark)
    }
}

struct CollapsedNotchView: View {
    let sessions: [AgentSession]
    let notchWidth: CGFloat

    private static let maxDotsPerWing = 4

    var body: some View {
        HStack(spacing: 0) {
            wing(Array(sessions.prefix(Self.maxDotsPerWing)))
            Spacer().frame(width: notchWidth)
            wing(Array(sessions.dropFirst(Self.maxDotsPerWing).prefix(Self.maxDotsPerWing)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
            .fill(.black))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sessions.isEmpty ? "No Claude sessions" : "\(sessions.count) sessions")
    }

    private func wing(_ items: [AgentSession]) -> some View {
        HStack(spacing: 3) {
            ForEach(items) { session in
                PhaseDot(phase: session.phase, size: 5)
                    .accessibilityLabel("\(session.projectName): \(session.phase.label)")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct PhaseDot: View {
    let phase: AgentPhase
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if phase == .waitingForApproval, !reduceMotion {
            dot.phaseAnimator([1.0, 0.3]) { view, opacity in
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
        case .working: .blue
        case .waitingForApproval: .orange
        case .needsInput: .yellow
        case .idle, .ended: .gray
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

struct ExpandedNotchView: View {
    let model: AppModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: notchHeight)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    banners
                    ApprovalsSection(approvals: model.approvals) { id, decision in
                        model.decide(id: id, decision: decision)
                    }
                    SessionsSection(sessions: model.sessions)
                    PullRequestsSection(prs: model.prs)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .foregroundStyle(.white)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22)
            .fill(.black))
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
            .foregroundStyle(.yellow)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(.yellow.opacity(0.12)))
    }
}

struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyRow: View {
    let text: String

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}
