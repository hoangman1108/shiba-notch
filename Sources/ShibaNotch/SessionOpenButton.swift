import SwiftUI

extension View {
    /// A Button rather than onTapGesture, so the row is reachable with the keyboard.
    func opensSession(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .pointerStyle(.link)
        .accessibilityLabel { label in
            Text("Open session")
            label
        }
    }
}
