import SwiftUI

extension View {
    /// A hover hint drawn by the panel: AppKit tooltips (`.help`) don't show in the
    /// non-activating panel while another app is active. Shows nothing for empty text.
    func panelHint(_ text: String) -> some View {
        modifier(PanelHintModifier(text: text))
    }

    /// Draws the hint of whichever descendant is hovered, above every row and outside any
    /// scroll view's clip, kept inside this view's bounds.
    func panelHintHost() -> some View {
        modifier(PanelHintHost())
    }
}

private struct PanelHintRequest {
    let id: UUID
    let text: String
    let anchor: Anchor<CGRect>
    let appearsInstantly: Bool
}

private struct PanelHintKey: PreferenceKey {
    static var defaultValue: PanelHintRequest? { nil }

    static func reduce(value: inout PanelHintRequest?, nextValue: () -> PanelHintRequest?) {
        value = nextValue() ?? value
    }
}

/// Shared across hints: moving from one hinted element to the next skips the delay.
@MainActor
private enum PanelHintClock {
    static var lastHiddenAt: ContinuousClock.Instant?

    static var hidRecently: Bool {
        guard let lastHiddenAt else { return false }
        return lastHiddenAt.duration(to: .now) < .milliseconds(500)
    }
}

private struct PanelHintModifier: ViewModifier {
    let text: String
    @State private var shown: (id: UUID, appearsInstantly: Bool)?
    @State private var delayTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                delayTask?.cancel()
                guard hovering, !text.isEmpty else {
                    hide()
                    return
                }
                if PanelHintClock.hidRecently {
                    shown = (UUID(), true)
                    return
                }
                delayTask = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    shown = (UUID(), false)
                }
            }
            .onDisappear {
                delayTask?.cancel()
                hide()
            }
            .anchorPreference(key: PanelHintKey.self, value: .bounds) { anchor in
                guard let shown, !text.isEmpty else { return nil }
                return PanelHintRequest(
                    id: shown.id, text: text, anchor: anchor,
                    appearsInstantly: shown.appearsInstantly)
            }
    }

    private func hide() {
        guard shown != nil else { return }
        shown = nil
        PanelHintClock.lastHiddenAt = .now
    }
}

private struct PanelHintHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(PanelHintKey.self) { request in
            GeometryReader { proxy in
                ZStack {
                    if let request {
                        HintPlacement(anchor: proxy[request.anchor]) {
                            PanelHintBubble(text: request.text)
                        }
                        .id(request.id)
                        .transition(transition(for: request))
                    }
                }
                .animation(animation(for: request), value: request?.id)
            }
            .allowsHitTesting(false)
        }
    }

    private func transition(for request: PanelHintRequest) -> AnyTransition {
        if request.appearsInstantly { return .identity }
        if reduceMotion { return .opacity }
        return .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
    }

    /// Nil on hide and on an instant show, so neither fades.
    private func animation(for request: PanelHintRequest?) -> Animation? {
        guard let request, !request.appearsInstantly else { return nil }
        return .easeOut(duration: 0.12)
    }
}

private struct PanelHintBubble: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.surfaceTooltip, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.surfaceCardRing))
            .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
    }
}

/// Below the anchor, or above it when the bottom edge would cut it; shifted left to stay
/// inside the host.
private struct HintPlacement: Layout {
    let anchor: CGRect

    private static let maxWidth: CGFloat = 280
    private static let gap: CGFloat = 4
    private static let margin: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard let hint = subviews.first else { return }
        let width = min(Self.maxWidth, bounds.width - 2 * Self.margin)
        let size = hint.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let x = max(Self.margin, min(anchor.minX, bounds.width - Self.margin - size.width))
        let below = anchor.maxY + Self.gap
        let fitsBelow = below + size.height <= bounds.height - Self.margin
        let y = fitsBelow ? below : max(Self.margin, anchor.minY - Self.gap - size.height)
        hint.place(
            at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading,
            proposal: ProposedViewSize(size))
    }
}
