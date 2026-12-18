import SwiftUI

/// Outline icons traced from Tabler Icons (MIT, tabler.io/icons) on their 24-unit grid, for
/// glyphs SF Symbols has no match for. Stroke them; the stroke width is in grid units too.
enum TablerGlyph {
    case gitMerge
    case circleCheck
    case clock
    case circle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch self {
        case .gitMerge:
            path.addEllipse(in: CGRect(x: 5, y: 16, width: 4, height: 4))
            path.addEllipse(in: CGRect(x: 5, y: 4, width: 4, height: 4))
            path.addEllipse(in: CGRect(x: 15, y: 10, width: 4, height: 4))
            path.move(to: CGPoint(x: 7, y: 8))
            path.addLine(to: CGPoint(x: 7, y: 16))
            path.move(to: CGPoint(x: 7, y: 8))
            path.addArc(
                center: CGPoint(x: 11, y: 8), radius: 4,
                startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            path.addLine(to: CGPoint(x: 15, y: 12))
        case .circleCheck:
            path.addEllipse(in: CGRect(x: 3, y: 3, width: 18, height: 18))
            path.move(to: CGPoint(x: 9, y: 12))
            path.addLine(to: CGPoint(x: 11, y: 14))
            path.addLine(to: CGPoint(x: 15, y: 10))
        case .clock:
            path.addEllipse(in: CGRect(x: 3, y: 3, width: 18, height: 18))
            path.move(to: CGPoint(x: 12, y: 7))
            path.addLine(to: CGPoint(x: 12, y: 12))
            path.addLine(to: CGPoint(x: 15, y: 15))
        case .circle:
            path.addEllipse(in: CGRect(x: 3, y: 3, width: 18, height: 18))
        }
        let scale = min(rect.width, rect.height) / 24
        return path.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

struct TablerIcon: View {
    let glyph: TablerGlyph
    var size: CGFloat = 15

    var body: some View {
        let lineWidth = 2 * size / 24
        GlyphShape(glyph: glyph)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

private struct GlyphShape: Shape {
    let glyph: TablerGlyph

    func path(in rect: CGRect) -> Path { glyph.path(in: rect) }
}
