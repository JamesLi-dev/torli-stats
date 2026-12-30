import AppKit
import CoreImage.CIFilterBuiltins
import QuartzCore

/// The native button keeps a complete, static image for the other menu bars.
/// Only the active button's backing layer plays the runner. Neither layer owns
/// a view, so the whole item remains one native click target.
final class StatusBarRunnerLayer {
    private static let animationKey = "TorliRunner"
    private static let baseFPS = 8.0
    private let eraser = CALayer()
    private let sprite = CALayer()
    private let mask: CALayer?
    private let animation: CAKeyframeAnimation
    private var target: CALayer { mask ?? sprite }

    init?(frames: [NSImage], template: Bool) {
        guard frames.count > 1 else { return nil }
        let images = frames.compactMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard images.count == frames.count else { return nil }
        mask = template ? CALayer() : nil
        animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = images
        animation.duration = Double(images.count) / Self.baseFPS
        animation.calculationMode = .discrete
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false

        // Clear only the first-frame artwork beneath the animated sprite.
        // An opaque destination makes source-out transparent inside this slot.
        let filter = CIFilter.sourceOutCompositing()
        filter.backgroundImage = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 150, height: 80))
        eraser.backgroundFilters = [filter]
        eraser.masksToBounds = true
        sprite.masksToBounds = true
        sprite.mask = mask
        target.contents = images[0]
        target.magnificationFilter = .nearest
    }

    deinit { detach() }

    func detach() {
        target.removeAnimation(forKey: Self.animationKey)
        sprite.removeFromSuperlayer()
        eraser.removeFromSuperlayer()
    }

    func attach(to host: CALayer, rect: CGRect, scale: CGFloat, dark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if sprite.superlayer !== host || eraser.superlayer !== host {
            host.addSublayer(eraser)
            host.addSublayer(sprite)
        }
        if sprite.frame != rect {
            eraser.frame = rect
            sprite.frame = rect
            mask?.frame = sprite.bounds
        }
        if sprite.contentsScale != scale {
            sprite.contentsScale = scale
            eraser.contentsScale = scale
            mask?.contentsScale = scale
        }
        if mask != nil {
            let color = (dark ? NSColor.white : NSColor.black).cgColor
            if sprite.backgroundColor != color { sprite.backgroundColor = color }
        }
        if target.animation(forKey: Self.animationKey) == nil {
            target.add(animation, forKey: Self.animationKey)
        }
    }

    /// Rebase the layer clock at the current frame, including on pause/resume.
    /// The keyframes never need rebuilding for changes in CPU load.
    func setFrameRate(_ fps: Double, at now: CFTimeInterval = CACurrentMediaTime()) {
        let speed = Float(fps / Self.baseFPS)
        guard speed != sprite.speed, let host = sprite.superlayer else { return }
        let localTime = sprite.convertTime(now, from: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.beginTime = host.convertTime(now, from: nil)
        sprite.timeOffset = localTime
        sprite.speed = speed
        CATransaction.commit()
    }
}
