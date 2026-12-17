/// Whether a panel opened by hover should close, asked on a timer as well as on mouse events: a
/// pointer that leaves without a mouse-moved event, or a panel that shrinks away from a resting
/// pointer, sends nothing to react to.
public struct HoverHold: Sendable, Equatable {
    /// VoiceOver can open the panel with the pointer elsewhere; that must not close it at once.
    private var pointerHasBeenInside: Bool

    public init(pointerInside: Bool) {
        pointerHasBeenInside = pointerInside
    }

    public mutating func shouldClose(pointerInside: Bool) -> Bool {
        if pointerInside { pointerHasBeenInside = true }
        return pointerHasBeenInside && !pointerInside
    }
}
