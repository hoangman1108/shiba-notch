import NotchCore
import SwiftUI

/// Draws a pixel sprite one rect per pixel, or one round dot per outline pixel in the dots
/// style, at the largest whole number of device pixels per art pixel that fits, so edges stay
/// hard. Shows frame 0 unless animating, and always under Reduce Motion.
struct PixelSpriteView: View {
    let sprite: PixelSprite
    let isAnimating: Bool
    var style: AvatarStyle = .pixel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    private var plays: Bool { isAnimating && !reduceMotion && sprite.frames.count > 1 }

    var body: some View {
        // .periodic has no `paused` flag, so a still sprite drops the TimelineView entirely
        // and schedules no redraws.
        if plays {
            TimelineView(.periodic(from: .now, by: 1 / sprite.fps)) { context in
                frameCanvas(sprite.frameIndex(at: context.date.timeIntervalSinceReferenceDate))
            }
        } else {
            frameCanvas(0)
        }
    }

    private func frameCanvas(_ index: Int) -> some View {
        Canvas { context, size in
            switch style {
            case .pixel: draw(sprite.frames[index], in: &context, size: size, dots: false)
            case .dots where !sprite.halftone.isEmpty:
                drawHalftone(sprite.frames[index], in: &context, size: size)
            case .dots: draw(sprite.outline(of: index), in: &context, size: size, dots: true)
            }
        }
    }

    private func draw(
        _ frame: [String],
        in context: inout GraphicsContext,
        size: CGSize,
        dots: Bool
    ) {
        let (pixel, origin) = layout(in: size)
        let originX = origin.x, originY = origin.y
        let dotInset = pixel / 6
        var paths: [Character: Path] = [:]
        for (y, row) in frame.enumerated() {
            for (x, key) in row.enumerated() where key != PixelSprite.transparent {
                let rect = CGRect(
                    x: originX + CGFloat(x) * pixel,
                    y: originY + CGFloat(y) * pixel,
                    width: pixel,
                    height: pixel
                )
                if dots && key != PixelSprite.solidKey {
                    let dot = rect.insetBy(dx: dotInset, dy: dotInset)
                    paths[key, default: Path()].addEllipse(in: dot)
                } else {
                    paths[key, default: Path()].addRect(rect)
                }
            }
        }
        for (key, path) in paths {
            let colorKey = dots && key == PixelSprite.solidKey ? PixelSprite.dotKey : key
            guard let color = sprite.palette[colorKey] else { continue }
            context.fill(path, with: .color(Color(pixel: color)))
        }
    }

    /// Every pixel becomes a white dot sized by its key's weight, so tone reads as dot density
    /// the way a printed halftone does.
    private func drawHalftone(_ frame: [String], in context: inout GraphicsContext, size: CGSize) {
        let grid = layout(in: size)
        var dots = Path()
        for (y, row) in frame.enumerated() {
            for (x, key) in row.enumerated() {
                guard let weight = sprite.halftone[key] else { continue }
                let diameter = grid.pixel * weight
                dots.addEllipse(in: CGRect(
                    x: grid.origin.x + (CGFloat(x) + 0.5) * grid.pixel - diameter / 2,
                    y: grid.origin.y + (CGFloat(y) + 0.5) * grid.pixel - diameter / 2,
                    width: diameter,
                    height: diameter
                ))
            }
        }
        guard let white = sprite.palette[PixelSprite.dotKey] else { return }
        context.fill(dots, with: .color(Color(pixel: white)))
    }

    /// The whole-device-pixel cell size and the snapped top-left corner that centers the art.
    private func layout(in size: CGSize) -> (pixel: CGFloat, origin: CGPoint) {
        let fit = min(size.width / CGFloat(sprite.width), size.height / CGFloat(sprite.height))
        let pixel = max(1, (fit * displayScale).rounded(.down)) / displayScale
        let origin = CGPoint(
            x: snapped((size.width - pixel * CGFloat(sprite.width)) / 2),
            y: snapped((size.height - pixel * CGFloat(sprite.height)) / 2)
        )
        return (pixel, origin)
    }

    private func snapped(_ value: CGFloat) -> CGFloat {
        (value * displayScale).rounded(.down) / displayScale
    }
}

extension Color {
    init(pixel: PixelColor) {
        self.init(
            .sRGB,
            red: Double(pixel.red) / 255,
            green: Double(pixel.green) / 255,
            blue: Double(pixel.blue) / 255
        )
    }
}
