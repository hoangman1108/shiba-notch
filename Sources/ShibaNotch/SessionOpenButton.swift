import SwiftUI

extension View {
    /// A Button rather than onTapGesture, so the row is reachable with the keyboard. It pushes the
    /// agent detail view.
    func opensSession(_ open: @escaping () -> Void) -> some View {
        SessionOpenButton(open: open) { self }
    }
}

private struct SessionOpenButton<Content: View>: View {
    let open: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            content()
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovering ? Theme.surfaceHover : Theme.surfaceNone)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .pointerStyle(.link)
        .accessibilityLabel { label in
            Text("Show agent")
            label
        }
    }
}
