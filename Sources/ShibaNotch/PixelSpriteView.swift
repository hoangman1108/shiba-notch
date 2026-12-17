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
        let fit = min(size.width / CGFloat(sprite.width), size.height / CGFloat(sprite.height))
        let wholeScale = (fit * displayScale).rounded(.down)
        let pixel = max(1, wholeScale) / displayScale
        let originX = snapped((size.width - pixel * CGFloat(sprite.width)) / 2)
        let originY = snapped((size.height - pixel * CGFloat(sprite.height)) / 2)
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
