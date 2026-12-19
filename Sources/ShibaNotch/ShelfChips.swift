import NotchCore
import SwiftUI

/// Switches shelves: one chip each, then the button that makes a new one. Wraps when the
/// shelves need more than one line.
struct ShelfChips: View {
    let model: AppModel

    var body: some View {
        WrappingRow(spacing: 2) {
            ForEach(model.shelves.shelves) { shelf in
                if model.shelfRenamingShelfID == shelf.id {
                    ShelfNameField(model: model, shelf: shelf)
                } else {
                    ShelfChip(model: model, shelf: shelf)
                }
            }
            ShelfAddButton(model: model)
        }
        .padding(.horizontal, 4)
    }
}

/// Click shows the shelf; double-click renames it. Rows of another shelf dropped on it move here.
private struct ShelfChip: View {
    let model: AppModel
    let shelf: Shelf
    @State private var isHovered = false

    private var isSelected: Bool { model.shelves.activeID == shelf.id }
    private var isTargeted: Bool { model.shelfDropTarget == .shelf(shelf.id) }

    var body: some View {
        Button { model.shelves.select(shelf.id) } label: {
            HStack(spacing: 5) {
                if shelf.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                CappedWidth(maxWidth: 160) {
                    Text(verbatim: shelf.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text("\(shelf.items.count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(tabFill(isSelected: isSelected, isHovered: isHovered)))
            .overlay {
                if isTargeted { Capsule().strokeBorder(Theme.statusAttention, lineWidth: 1.5) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .onDrop(
            of: [.fileURL],
            delegate: ShelfDropDelegate(model: model, target: .shelf(shelf.id)))
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.beginRenamingShelf(shelf.id) })
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Rename…") { model.beginRenamingShelf(shelf.id) }
            Button(shelf.pinned ? "Unpin" : "Pin") {
                model.shelves.setPinned(!shelf.pinned, shelf.id)
            }
            Divider()
            Button("Delete Shelf", role: .destructive) { model.deleteShelf(shelf.id) }
        }
        .panelHint("\(shelf.name): double-click to rename, right-click for more")
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var spokenLabel: String {
        let count = shelf.items.count
        let files = count == 1 ? "1 file" : "\(count) files"
        return shelf.pinned ? "\(shelf.name), pinned, \(files)" : "\(shelf.name), \(files)"
    }
}

/// Return or clicking away keeps the new name, Escape the old one.
private struct ShelfNameField: View {
    let model: AppModel
    let shelf: Shelf
    @State private var draft: String
    @FocusState private var focused: Bool

    init(model: AppModel, shelf: Shelf) {
        self.model = model
        self.shelf = shelf
        _draft = State(initialValue: shelf.name)
    }

    var body: some View {
        TextField("Shelf name", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .frame(width: 120)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.surfaceCode))
            .overlay(Capsule().strokeBorder(Theme.statusWorking, lineWidth: 1.5))
            .focused($focused)
            .onSubmit { model.renameShelf(shelf.id, to: draft) }
            .onExitCommand { model.shelfRenamingShelfID = nil }
            .onChange(of: focused) { _, isFocused in
                if !isFocused, model.shelfRenamingShelfID == shelf.id {
                    model.renameShelf(shelf.id, to: draft)
                }
            }
            .accessibilityLabel("New name for the shelf \(shelf.name)")
            .task { focused = true }
    }
}

/// "+" makes an empty shelf; the arrow beside it opens the menu of other ways to make one.
private struct ShelfAddButton: View {
    let model: AppModel
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button { model.shelves.addShelf() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .panelHint("New shelf")
            .accessibilityLabel("New shelf")
            Menu {
                Button("New Shelf") { model.shelves.addShelf() }
                Button("Shelf from Clipboard") { model.addShelfFromClipboard() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .panelHint("More ways to make a shelf")
            .accessibilityLabel("More ways to make a shelf")
        }
        .foregroundStyle(Theme.textSecondary)
        .background(Capsule().fill(tabFill(isSelected: false, isHovered: isHovered)))
        .onHover { isHovered = $0 }
    }
}

/// Lays its children out left to right and starts a new line when one no longer fits.
private struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let frames = frames(for: subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero
        var lineHeight: CGFloat = 0
        var frames: [CGRect] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + lineHeight + spacing)
                lineHeight = 0
            }
            frames.append(CGRect(origin: origin, size: size))
            origin.x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}
