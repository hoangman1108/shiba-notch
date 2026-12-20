import AppKit
import NotchCore
import SwiftUI

/// Draws a pixel sprite one square per pixel, or one round dot per outline pixel in the dots
/// style, at the largest whole number of device pixels per art pixel that fits, so edges stay
/// hard. Shows frame 0 unless playing, and always under Reduce Motion.
///
/// Core Animation plays the frames: a TimelineView here made SwiftUI lay out and commit the
/// whole panel on every sprite tick.
struct PixelSpriteView: NSViewRepresentable {
    enum Playback {
        case still
        /// A few whole loops, about `onceDuration` in all, then frame 0.
        case once
        case loop
    }

    let sprite: PixelSprite
    let playback: Playback
    var style: AvatarStyle = .pixel

    func makeNSView(context: Context) -> SpriteLayerView { SpriteLayerView() }

    func updateNSView(_ view: SpriteLayerView, context: Context) {
        let isStill = context.environment.accessibilityReduceMotion || sprite.frames.count < 2
        view.content = SpriteLayerView.Content(
            sprite: sprite,
            style: style,
            playback: isStill ? .still : playback,
            displayScale: context.environment.displayScale
        )
    }
}

final class SpriteLayerView: NSView {
    struct Content: Equatable {
        let sprite: PixelSprite
        let style: AvatarStyle
        let playback: PixelSpriteView.Playback
        let displayScale: CGFloat
    }

    private static let animationKey = "frames"
    private static let onceDuration = 1.5

    private let spriteLayer = CALayer()
    private var shownScale = 0
    var content: Content? {
        didSet {
            guard content != oldValue else { return }
            shownScale = 0
            needsLayout = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(spriteLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard let content else { return }
        let sprite = content.sprite
        let displayScale = content.displayScale
        let fit = min(
            bounds.width / CGFloat(sprite.width), bounds.height / CGFloat(sprite.height))
        let scale = max(1, Int((fit * displayScale).rounded(.down)))
        let size = CGSize(
            width: CGFloat(sprite.width * scale) / displayScale,
            height: CGFloat(sprite.height * scale) / displayScale)
        func snapped(_ value: CGFloat) -> CGFloat {
            (value * displayScale).rounded(.down) / displayScale
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        spriteLayer.contentsScale = displayScale
        spriteLayer.frame = CGRect(
            origin: CGPoint(
                x: snapped((bounds.width - size.width) / 2),
                y: snapped((bounds.height - size.height) / 2)),
            size: size)
        guard scale != shownScale else { return }
        shownScale = scale
        show(content, scale: scale)
    }

    private func show(_ content: Content, scale: Int) {
        let sprite = content.sprite
        spriteLayer.removeAnimation(forKey: Self.animationKey)
        spriteLayer.contents = SpriteFrameCache.frame(
            0, of: sprite, style: content.style, scale: scale)
        guard content.playback != .still else { return }
        let count = sprite.frames.count
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = sprite.frames.indices.compactMap {
            SpriteFrameCache.frame($0, of: sprite, style: content.style, scale: scale)
        }
        animation.calculationMode = .discrete
        animation.keyTimes = (0...count).map { NSNumber(value: Double($0) / Double(count)) }
        animation.duration = Double(count) / sprite.fps
        if content.playback == .once {
            animation.repeatCount = max(
                1, Float((Self.onceDuration / animation.duration).rounded()))
        } else {
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // Every sprite follows the wall clock, so rows in the same phase move in step.
            animation.timeOffset = Date().timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: animation.duration)
        }
        // Without a range the display refreshes at its full rate between sprite frames.
        let rate = Float(sprite.fps)
        animation.preferredFrameRateRange = CAFrameRateRange(
            minimum: rate, maximum: rate, preferred: rate)
        spriteLayer.add(animation, forKey: Self.animationKey)
    }
}

/// Rendered frames, kept for the app's life. The sprite list is fixed, so this stops growing; the
/// empty-state carousels are the largest at about 7 MB each on a 2x display.
@MainActor
private enum SpriteFrameCache {
    private struct Key: Hashable {
        let sprite: String
        let frame: Int
        let style: AvatarStyle
        let scale: Int
    }

    private static var images: [Key: CGImage] = [:]

    static func frame(
        _ index: Int, of sprite: PixelSprite, style: AvatarStyle, scale: Int
    ) -> CGImage? {
        let key = Key(sprite: sprite.name, frame: index, style: style, scale: scale)
        if let image = images[key] { return image }
        let image = render(index, of: sprite, dots: style == .dots, scale: scale)
        images[key] = image
        return image
    }

    private static func render(
        _ index: Int, of sprite: PixelSprite, dots: Bool, scale: Int
    ) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: sprite.width * scale, height: sprite.height * scale,
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(sprite.height * scale))
        context.scaleBy(x: 1, y: -1)
        if dots && !sprite.halftone.isEmpty {
            fillHalftone(sprite.frames[index], of: sprite, scale: CGFloat(scale), in: context)
            return context.makeImage()
        }
        let dotInset = CGFloat(scale) / 6
        let rows = dots ? sprite.outline(of: index) : sprite.frames[index]
        for (y, row) in rows.enumerated() {
            for (x, key) in row.enumerated() where key != PixelSprite.transparent {
                let isSolid = key == PixelSprite.solidKey
                let colorKey = dots && isSolid ? PixelSprite.dotKey : key
                guard let color = sprite.palette[colorKey] else { continue }
                context.setFillColor(color.cgColor(in: space))
                let rect = CGRect(x: x * scale, y: y * scale, width: scale, height: scale)
                if dots && !isSolid {
                    context.fillEllipse(in: rect.insetBy(dx: dotInset, dy: dotInset))
                } else {
                    context.fill(rect)
                }
            }
        }
        return context.makeImage()
    }

    /// Every pixel becomes a white dot sized by its key's weight, so tone reads as dot density
    /// the way a printed halftone does.
    private static func fillHalftone(
        _ frame: [String], of sprite: PixelSprite, scale: CGFloat, in context: CGContext
    ) {
        guard let white = sprite.palette[PixelSprite.dotKey], let space = context.colorSpace
        else { return }
        context.setFillColor(white.cgColor(in: space))
        for (y, row) in frame.enumerated() {
            for (x, key) in row.enumerated() {
                guard let weight = sprite.halftone[key] else { continue }
                let diameter = scale * weight
                context.fillEllipse(in: CGRect(
                    x: (CGFloat(x) + 0.5) * scale - diameter / 2,
                    y: (CGFloat(y) + 0.5) * scale - diameter / 2,
                    width: diameter,
                    height: diameter))
            }
        }
    }
}

extension PixelColor {
    fileprivate func cgColor(in space: CGColorSpace) -> CGColor {
        let parts = [red, green, blue].map { CGFloat($0) / 255 } + [1]
        return CGColor(colorSpace: space, components: parts) ?? .clear
    }
}
