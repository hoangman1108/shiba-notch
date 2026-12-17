import AppKit
import NotchCore

extension MenuBarIcon {
    private static let side: CGFloat = 18
    private static let markHeight: CGFloat = 16
    private static let tileRadius: CGFloat = 4
    private static let tileMarkHeight: CGFloat = 12.5

    var label: String {
        switch self {
        case .shiba: "Shiba"
        case .silhouette: "Silhouette"
        case .shibaTile: "Shiba tile"
        case .silhouetteTile: "Silhouette tile"
        }
    }

    /// A template image, so AppKit tints it to match a light or dark menu bar.
    var image: NSImage {
        let size = NSSize(width: Self.side, height: Self.side)
        let image = NSImage(size: size, flipped: true) { bounds in
            draw(in: bounds)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ShibaNotch"
        return image
    }

    private func draw(in bounds: CGRect) {
        NSColor.black.setFill()
        if isTile {
            NSBezierPath(roundedRect: bounds, xRadius: Self.tileRadius, yRadius: Self.tileRadius)
                .fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
        }
        markPath(in: bounds, height: isTile ? Self.tileMarkHeight : Self.markHeight).fill()
    }

    /// Even-odd filling cuts the markings out of the outline they sit inside.
    private func markPath(in bounds: CGRect, height: CGFloat) -> NSBezierPath {
        let left = bounds.midX - ShibaMark.width * height / 2
        let top = bounds.midY - height / 2
        let path = NSBezierPath()
        path.windingRule = .evenOdd
        let polygons = ShibaMark.outline + (showsMarkings ? ShibaMark.markings : [])
        for polygon in polygons {
            for (index, point) in polygon.enumerated() {
                let location = NSPoint(x: left + point.x * height, y: top + point.y * height)
                if index == 0 {
                    path.move(to: location)
                } else {
                    path.line(to: location)
                }
            }
            path.close()
        }
        return path
    }
}
