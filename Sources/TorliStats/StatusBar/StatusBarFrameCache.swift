import AppKit

/// One image can be drawn on both light and dark menu bars in the same tick.
/// Resolve the appearance of the replica being drawn, not the settings window.
enum StatusBarBitmap {
    static func image(size: NSSize, draw: (NSAppearance.Name) -> Void) -> NSImage? {
        func render(_ name: NSAppearance.Name) -> CGImage? {
            guard let appearance = NSAppearance(named: name) else { return nil }
            let bitmap = NSImage(size: size)
            appearance.performAsCurrentDrawingAppearance {
                bitmap.lockFocus()
                draw(name)
                bitmap.unlockFocus()
            }
            return bitmap.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        guard let light = render(.aqua), let dark = render(.darkAqua) else { return nil }
        return NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let appearance = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua])
            context.draw(appearance == .darkAqua ? dark : light, in: rect)
            return true
        }
    }
}

/// Keep the runner and metrics on one native status button.
/// Render text once per change, then lazily compose only frames that are shown.
/// The delegate discards this cache when the animator or the title changes.
final class StatusBarFrameCache {
    let title: NSAttributedString
    private let metrics: NSImage
    private var images: [ObjectIdentifier: NSImage] = [:]

    init?(title: NSAttributedString) {
        let textSize = title.size()
        guard title.length > 0, textSize.width > 0, textSize.height <= 22 else { return nil }
        self.title = NSAttributedString(attributedString: title)
        // Match the native status cell's 22 pt content area and baseline for
        // the 18, 20 and 22 pt two-line titles, including the half-point inset.
        let size = NSSize(width: ceil(textSize.width) + 2, height: 22)
        let origin = NSPoint(x: 0.5, y: (size.height - textSize.height) / 2 - (textSize.height > 20 ? 1.5 : 0.5))
        let text = NSMutableAttributedString(attributedString: title)
        title.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: title.length)) { color, range, _ in
            if color == nil { text.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range) }
        }
        guard let metrics = StatusBarBitmap.image(size: size, draw: { _ in text.draw(at: origin) }) else { return nil }
        self.metrics = metrics
    }

    static func logoRect(in rect: NSRect, size: NSSize) -> NSRect {
        NSRect(x: rect.minX + 2 + (ceil(size.width) - size.width) / 2,
               y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    func image(for frame: NSImage) -> NSImage? {
        let key = ObjectIdentifier(frame)
        if let image = images[key] { return image }
        let width = ceil(frame.size.width)
        // The native image-only cell has 4 pt margins. A leading image with
        // a title has 6 pt margins and a 2 pt gap. Keep the title inset intact.
        let size = NSSize(width: width + metrics.size.width + 4, height: metrics.size.height)
        let origin = Self.logoRect(in: NSRect(origin: .zero, size: size), size: frame.size).origin
        let image = StatusBarBitmap.image(size: size) { _ in
            frame.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            metrics.draw(at: NSPoint(x: 3 + width, y: 0), from: .zero, operation: .sourceOver, fraction: 1)
        }
        images[key] = image
        return image
    }
}
