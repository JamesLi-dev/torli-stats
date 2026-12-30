import AppKit
import Combine

enum StatusBarStaticLogo: String, CaseIterable, Identifiable {
    case orbit, link, pinwheel, meters, prism
    case leaf, sparkles, pulse

    var id: String { rawValue }
    var title: String { StatsL10n.text("static_logo.\(rawValue)") }

    init(savedValue: String?) {
        // Map replaced artwork without losing the user's static-mode choice.
        switch savedValue {
        case "torli": self = .orbit
        case "cat": self = .link
        case "mountain": self = .prism
        default: self = Self(rawValue: savedValue ?? "") ?? .orbit
        }
    }

    private var atlasIndex: Int? {
        switch self {
        case .orbit: return 0
        case .link: return 1
        case .pinwheel: return 2
        case .meters: return 3
        case .prism: return 4
        default: return nil
        }
    }

    private static let atlas: CGImage? = {
        let url = Bundle.main.url(forResource: "static-logo-atlas", withExtension: "png")
            ?? Bundle.module.url(forResource: "static-logo-atlas", withExtension: "png")
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return NSBitmapImageRep(data: data)?.cgImage
    }()

    // Scale each icon by its visible artwork, including SF Symbols with alignment padding.
    // Keep the larger picker preview independent of the menu-bar font.
    private static let previewSide: CGFloat = 26
    private static func side(for font: StatusBarFontSize) -> CGFloat { font.pointSize + 7 }

    private static let images: [Self: [CGFloat: NSImage]] = {
        let sizes = StatusBarFontSize.allCases.map { side(for: $0) } + [previewSide]
        var result: [Self: [CGFloat: NSImage]] = [:]
        for logo in allCases {
            guard let source = logo.sourceImage(), let artwork = croppedArtwork(source) else { continue }
            for size in sizes {
                result[logo, default: [:]][size] = logo.render(artwork, side: size)
            }
        }
        return result
    }()

    func makeImage(for font: StatusBarFontSize = .standard) -> NSImage? {
        Self.images[self]?[Self.side(for: font)]
    }

    var previewImage: NSImage? { Self.images[self]?[Self.previewSide] }

    private func sourceImage() -> CGImage? {
        if let index = atlasIndex {
            guard let atlas = Self.atlas else { return nil }
            let width = atlas.width / 3
            let height = atlas.height / 2
            return atlas.cropping(to: CGRect(
                x: (index % 3) * width, y: (index / 3) * height, width: width, height: height
            ))
        }

        let symbol: String
        switch self {
        case .leaf: symbol = "leaf.fill"
        case .sparkles: symbol = "sparkles"
        case .pulse: symbol = "waveform.path.ecg"
        default: return nil
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 64, weight: .medium))
        return image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func croppedArtwork(_ source: CGImage) -> CGImage? {
        // Inspect alpha bytes directly to avoid creating an NSColor for every source pixel.
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(data: nil, width: source.width, height: source.height,
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        bitmap.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        var left = source.width, top = source.height, right = -1, bottom = -1
        withExtendedLifetime(bitmap) {
            for y in 0..<source.height {
                let row = pixels.advanced(by: y * bitmap.bytesPerRow)
                for x in 0..<source.width where row[x * 4 + 3] > 12 {
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
        }
        guard right >= left, bottom >= top else { return nil }
        return source.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
    }

    private func render(_ artwork: CGImage, side: CGFloat) -> NSImage? {
        let scale = side * 2 / CGFloat(max(artwork.width, artwork.height))
        let width = max(1, Int((CGFloat(artwork.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(artwork.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(artwork, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raster = context.makeImage() else { return nil }
        let size = NSSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2)
        // Keep the 2x pixels even when the cache is first built on a 1x display.
        let bitmap = NSBitmapImageRep(cgImage: raster)
        bitmap.size = size
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        image.isTemplate = true
        image.accessibilityDescription = title
        return image
    }
}

enum StatusBarRunner: String, CaseIterable, Identifiable {
    case runCat
    case beagle
    case chicken
    case dinosaur
    case fishman
    case frog
    case horse
    case rabbit
    case rubberDuck
    case classicCat
    case goldenRetriever
    case catTail
    case chineseDragon
    case dots
    case recordPlayer
    case wallBreaker
    case dojoPanda
    case flashCat
    case friedShrimp
    case goldenCat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .runCat: return StatsL10n.text("runner.run_cat")
        case .beagle: return StatsL10n.text("runner.beagle")
        case .chicken: return StatsL10n.text("runner.chicken")
        case .dinosaur: return StatsL10n.text("runner.dinosaur")
        case .fishman: return StatsL10n.text("runner.fishman")
        case .frog: return StatsL10n.text("runner.frog")
        case .horse: return StatsL10n.text("runner.horse")
        case .rabbit: return StatsL10n.text("runner.rabbit")
        case .rubberDuck: return StatsL10n.text("runner.rubber_duck")
        case .classicCat: return StatsL10n.text("runner.classic_cat")
        case .goldenRetriever: return StatsL10n.text("runner.golden_retriever")
        case .catTail: return StatsL10n.text("runner.cat_tail")
        case .chineseDragon: return StatsL10n.text("runner.chinese_dragon")
        case .dots: return StatsL10n.text("runner.dots")
        case .recordPlayer: return StatsL10n.text("runner.record_player")
        case .wallBreaker: return StatsL10n.text("runner.wall_breaker")
        case .dojoPanda: return StatsL10n.text("runner.dojo_panda")
        case .flashCat: return StatsL10n.text("runner.flash_cat")
        case .friedShrimp: return StatsL10n.text("runner.fried_shrimp")
        case .goldenCat: return StatsL10n.text("runner.golden_cat")
        }
    }

    var resourceName: String {
        switch self {
        case .runCat: return "runner-runcat"
        case .beagle: return "runner-beagle"
        case .chicken: return "runner-chicken"
        case .dinosaur: return "runner-dinosaur"
        case .fishman: return "runner-fishman"
        case .frog: return "runner-frog"
        case .horse: return "runner-horse"
        case .rabbit: return "runner-rabbit"
        case .rubberDuck: return "runner-rubberduck"
        case .classicCat: return "runner-classic-cat"
        case .goldenRetriever: return "runner-golden-retriever"
        case .catTail: return "runner-cat-tail"
        case .chineseDragon: return "runner-chinese-dragon"
        case .dots: return "runner-dots"
        case .recordPlayer: return "runner-record-player"
        case .wallBreaker: return "runner-wall-breaker"
        case .dojoPanda: return "runner-dojo-panda"
        case .flashCat: return "runner-flash-cat"
        case .friedShrimp: return "runner-fried-shrimp"
        case .goldenCat: return "runner-golden-cat"
        }
    }

    fileprivate var frameCount: Int {
        switch self {
        case .runCat: return 5
        case .beagle: return 9
        case .chicken: return 5
        case .dinosaur: return 7
        case .fishman: return 5
        case .frog: return 5
        case .horse: return 6
        case .rabbit: return 5
        case .rubberDuck: return 6
        case .classicCat: return 5
        case .goldenRetriever: return 8
        case .catTail: return 8
        case .chineseDragon: return 12
        case .dots: return 10
        case .recordPlayer: return 5
        case .wallBreaker: return 16
        case .dojoPanda: return 12
        case .flashCat: return 5
        case .friedShrimp: return 12
        case .goldenCat: return 10
        }
    }

    var usesTemplateRendering: Bool {
        switch self {
        case .wallBreaker, .dojoPanda, .flashCat, .friedShrimp, .goldenCat: return false
        default: return true
        }
    }

    fileprivate var artworkBounds: NSSize {
        switch self {
        case .dots:
            return NSSize(width: 28, height: 20)
        case .flashCat, .goldenCat:
            // The trails take up much of each frame. Size for the cat's body.
            return NSSize(width: 47, height: 19)
        default:
            // Match the widest original runner (Golden Retriever, rounded up).
            return NSSize(width: 37, height: 20)
        }
    }
}

/// Renders bundled RunCatNeo and RunnerGallery sprite sheets. Monochrome
/// runners cache both menu-bar colors. Color runners retain their artwork.
/// See THIRD_PARTY_NOTICES.md for Apache-2.0 attribution.
final class StatusBarLogoAnimator {
    private static let slotHeight: CGFloat = 20

    static func framesPerSecond(cpuUsage: Double, acceleratesWithCPU: Bool, powerSaving: Bool) -> Double {
        if powerSaving { return 6 }
        guard acceleratesWithCPU else { return 8 }
        // Preserve the original low-load curve, then ramp from 8 to 12 FPS.
        if cpuUsage <= 20 { return max(6, cpuUsage * 0.4) }
        return min(12, 8 + (cpuUsage - 20) * 4 / 30)
    }

    private let onFrameChange: (NSImage) -> Void
    private let frames: [NSImage]
    private let runnerLayer: StatusBarRunnerLayer?
    private weak var button: NSStatusBarButton?
    private var observers: Set<AnyCancellable> = []
    private var combined = false
    private var frameIndex = 0
    private var timer: Timer?
    private var frameRate = 8.0
    private var isPaused = false
    private var usesLayer = false
    private let isAnimated: Bool

    var currentFrame: NSImage? { frames.indices.contains(frameIndex) ? frames[frameIndex] : nil }

    init(runner: StatusBarRunner, animated: Bool, button: NSStatusBarButton,
         onFrameChange: @escaping (NSImage) -> Void) {
        self.button = button
        self.onFrameChange = onFrameChange
        frames = Self.makeFrames(for: runner)
        runnerLayer = animated ? StatusBarRunnerLayer(frames: frames, template: runner.usesTemplateRendering) : nil
        isAnimated = animated && frames.count > 1
        guard isAnimated else { return }
        button.wantsLayer = true
        observeLayout(button)
    }

    deinit { timer?.invalidate() }

    func updateSpeed(cpuUsage: Double, acceleratesWithCPU: Bool, powerSaving: Bool) {
        let rate = Self.framesPerSecond(
            cpuUsage: cpuUsage, acceleratesWithCPU: acceleratesWithCPU, powerSaving: powerSaving
        )
        guard frameRate != rate else { return }
        frameRate = rate
        updatePlayback()
    }

    func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        updatePlayback()
    }

    private func observeLayout(_ button: NSStatusBarButton) {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let changes = [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                       NSWindow.didChangeScreenNotification, NSWindow.didChangeBackingPropertiesNotification]
            .map { center.publisher(for: $0) }
        Publishers.MergeMany(changes)
            .filter { [weak button] event in
                guard let window = event.object as? NSWindow else { return false }
                return window === button?.window
            }
            .merge(with: center.publisher(for: NSApplication.didChangeScreenParametersNotification),
                   workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
                   workspace.publisher(for: NSWorkspace.didWakeNotification),
                   workspace.publisher(for: NSWorkspace.screensDidWakeNotification))
            .map { _ in () }
            .merge(with: button.publisher(for: \.effectiveAppearance).map { _ in () },
                   button.publisher(for: \.layer).map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refreshLayout() }
            .store(in: &observers)
    }

    func layout(combined: Bool) {
        self.combined = combined
        refreshLayout()
    }

    private func refreshLayout() {
        guard let button, let frame = frames.first, isAnimated else { return }
        let imageRect = button.cell?.imageRect(forBounds: button.bounds) ?? .zero
        if let runnerLayer, let host = button.layer, let window = button.window, !imageRect.isEmpty {
            let slot = combined ? StatusBarFrameCache.logoRect(in: imageRect, size: frame.size) : imageRect
            let dark = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            runnerLayer.attach(to: host, rect: slot, scale: window.backingScaleFactor, dark: dark)
            if !usesLayer {
                timer?.invalidate()
                timer = nil
                usesLayer = true
                if frameIndex != 0 {
                    frameIndex = 0
                    onFrameChange(frame)
                }
            }
            runnerLayer.setFrameRate(isPaused ? 0 : frameRate)
        } else {
            if usesLayer { runnerLayer?.detach() }
            usesLayer = false
            updatePlayback()
        }
    }

    private func updatePlayback() {
        guard isAnimated else { return }
        if usesLayer {
            runnerLayer?.setFrameRate(isPaused ? 0 : frameRate)
            return
        }
        // Fall back to the cached native frames if the backing layer is unavailable.
        let interval = 1 / frameRate
        if !isPaused, let timer, abs(timer.timeInterval - interval) <= 0.002 { return }
        timer?.invalidate()
        timer = nil
        guard !isPaused else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.frameIndex = (self.frameIndex + 1) % self.frames.count
            self.onFrameChange(self.frames[self.frameIndex])
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func makeFrames(for runner: StatusBarRunner) -> [NSImage] {
        guard let url = Bundle.main.url(forResource: runner.resourceName, withExtension: "png") else { return [] }
        return makeFrames(for: runner, from: url)
    }

    static func makeFrames(for runner: StatusBarRunner, from url: URL) -> [NSImage] {
        guard let source = NSImage(contentsOf: url),
              let data = source.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data),
              let cgImage = bitmap.cgImage,
              cgImage.width.isMultiple(of: runner.frameCount) else {
            return []
        }

        let frameWidth = cgImage.width / runner.frameCount
        let horizontalBounds = visibleHorizontalBounds(
            in: cgImage,
            frameWidth: frameWidth,
            frameCount: runner.frameCount
        )
        let visibleWidth = horizontalBounds.count
        let aspectRatio = CGFloat(visibleWidth) / CGFloat(cgImage.height)
        // Fit the entire cycle once so individual frames never resize or recenter.
        let bounds = runner.artworkBounds
        let width = min(bounds.height * aspectRatio, bounds.width)
        let height = min(bounds.height, bounds.width / aspectRatio)
        // The four dots occupy separate quarters of the sheet. Close each gap
        // by 2 pt without scaling the circles or their vertical motion.
        let dotGapReduction: CGFloat = runner == .dots ? 2 : 0
        let imageSize = NSSize(width: width - 3 * dotGapReduction, height: slotHeight)
        let drawingRect = NSRect(x: 0, y: (slotHeight - height) / 2, width: width, height: height)

        return (0..<runner.frameCount).compactMap { index in
            let sourceRect = CGRect(
                x: index * frameWidth + horizontalBounds.lowerBound,
                y: 0,
                width: visibleWidth,
                height: cgImage.height
            )
            guard let cropped = cgImage.cropping(to: sourceRect) else { return nil }

            let frame = NSImage(size: imageSize)
            frame.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = height < slotHeight ? .high : .none
            let artwork = NSImage(cgImage: cropped, size: drawingRect.size)
            if runner == .dots {
                let column = width / 4
                for i in 0..<4 {
                    let source = NSRect(x: CGFloat(i) * column, y: 0, width: column, height: height)
                    let target = source.offsetBy(dx: -CGFloat(i) * dotGapReduction, dy: drawingRect.minY)
                    artwork.draw(in: target, from: source, operation: .sourceOver, fraction: 1)
                }
            } else {
                artwork.draw(in: drawingRect)
            }
            frame.unlockFocus()
            frame.isTemplate = runner.usesTemplateRendering
            return Self.cachedFrame(frame)
        }
    }

    static func cachedFrame(_ frame: NSImage) -> NSImage {
        guard frame.isTemplate else { return frame }
        let bounds = NSRect(origin: .zero, size: frame.size)
        return StatusBarBitmap.image(size: frame.size) { name in
            frame.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
            (name == .darkAqua ? NSColor.white : NSColor.black).setFill()
            bounds.fill(using: .sourceIn)
        } ?? frame
    }

    /// Sprite cells reserve transparent horizontal padding for animation
    /// motion. Remove only shared empty margins across all frames so the native
    /// status button can place the title closer without shrinking the artwork
    /// or making the animation jitter.
    private static func visibleHorizontalBounds(
        in image: CGImage,
        frameWidth: Int,
        frameCount: Int
    ) -> Range<Int> {
        let bitmap = NSBitmapImageRep(cgImage: image)
        var minimumX = frameWidth
        var maximumX = -1

        for frame in 0..<frameCount {
            for y in 0..<image.height {
                for x in 0..<frameWidth {
                    guard let color = bitmap.colorAt(x: frame * frameWidth + x, y: y),
                          color.alphaComponent > 0.02 else { continue }
                    minimumX = min(minimumX, x)
                    maximumX = max(maximumX, x)
                }
            }
        }

        guard maximumX >= minimumX else { return 0..<frameWidth }
        return minimumX..<(maximumX + 1)
    }
}
