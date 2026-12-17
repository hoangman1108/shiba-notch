import NotchCore
import SwiftUI

extension FocusedValues {
    /// Set while a note field has focus, so window-wide shortcuts (the Inbox's Command-Return
    /// and Command-Delete) stand down instead of answering another card.
    @Entry var noteFieldFocused: Bool?
}

/// The one-line field behind "Deny…" and "Something else…": Return sends, Escape cancels.
struct InlineNoteField: View {
    let placeholder: String
    let sendTitle: String
    /// "Deny" sends a blank note as a plain deny; a typed answer needs text.
    let allowsBlank: Bool
    let send: (String) -> Void
    let cancel: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var canSend: Bool { allowsBlank || TypedNote.trimmed(text) != nil }

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .focusedValue(\.noteFieldFocused, true)
                .onSubmit { if canSend { send(text) } }
                .onKeyPress(.escape) {
                    cancel()
                    return .handled
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.surfaceCard))
                .accessibilityLabel(placeholder)
            Button(sendTitle) { send(text) }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(!canSend)
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .help("Cancel (Escape)")
            .accessibilityLabel("Cancel")
        }
        // The window may become key on the same click that showed the field.
        .task { focused = true }
    }
}
