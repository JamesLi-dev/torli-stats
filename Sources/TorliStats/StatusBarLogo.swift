import AppKit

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

    private static let images: [Self: NSImage] = Dictionary(uniqueKeysWithValues:
        allCases.compactMap { logo in logo.renderImage().map { (logo, $0) } }
    )

    func makeImage() -> NSImage? { Self.images[self] }

    private func renderImage() -> NSImage? {
        if let index = atlasIndex {
            guard let atlas = Self.atlas else { return nil }
            let cellWidth = atlas.width / 3
            let cellHeight = atlas.height / 2
            guard let cell = atlas.cropping(to: CGRect(
                x: (index % 3) * cellWidth, y: (index / 3) * cellHeight,
                width: cellWidth, height: cellHeight
            )) else { return nil }
            // Normalize transparent atlas padding once, keeping every mark's
            // aspect ratio and crisp negative space at menu-bar scale.
            let bitmap = NSBitmapImageRep(cgImage: cell)
            var left = cell.width, top = cell.height, right = -1, bottom = -1
            for y in 0..<cell.height {
                for x in 0..<cell.width {
                    guard (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 else { continue }
                    left = min(left, x); right = max(right, x)
                    top = min(top, y); bottom = max(bottom, y)
                }
            }
            guard right >= left, bottom >= top,
                  let cropped = cell.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)) else { return nil }
            let side = CGFloat(max(cropped.width, cropped.height))
            let size = NSSize(width: 18 * CGFloat(cropped.width) / side, height: 18 * CGFloat(cropped.height) / side)
            // AppKit masks template art on every status item snapshot. Keep
            // the native point size but do the atlas resampling just once.
            let width = Int(ceil(size.width * 2))
            let height = Int(ceil(size.height * 2))
            guard let context = CGContext(data: nil, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let raster = context.makeImage() else { return nil }
            let image = NSImage(cgImage: raster, size: size)
            image.isTemplate = true
            image.accessibilityDescription = title
            return image
        }
        let symbol: String
        switch self {
        case .leaf: symbol = "leaf.fill"
        case .sparkles: symbol = "sparkles"
        case .pulse: symbol = "waveform.path.ecg"
        default: return nil
        }
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .medium)) else { return nil }
        image.isTemplate = true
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
    case wallBreaker
    case dojoPanda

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
        case .wallBreaker: return StatsL10n.text("runner.wall_breaker")
        case .dojoPanda: return StatsL10n.text("runner.dojo_panda")
        }
    }

    fileprivate var resourceName: String {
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
        case .wallBreaker: return "runner-wall-breaker"
        case .dojoPanda: return "runner-dojo-panda"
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
        case .wallBreaker: return 16
        case .dojoPanda: return 12
        }
    }

    fileprivate var usesTemplateRendering: Bool {
        switch self {
        case .wallBreaker, .dojoPanda: return false
        default: return true
        }
    }
}

/// Renders bundled RunCatNeo and RunnerGallery sprite sheets. Monochrome
/// runners use menu-bar template rendering; color runners retain their artwork.
/// See THIRD_PARTY_NOTICES.md for Apache-2.0 attribution.
final class StatusBarLogoAnimator {
    private static let artworkHeight: CGFloat = 20
    // Replacing a native status-item image asks AppKit to redraw its menu-bar
    // replicas. Keep the runner deliberately low-rate to avoid turning the
    // animation into a CPU-feedback loop while retaining visible motion.
    private static let minimumFramesPerSecond: Double = 4
    private static let fixedFramesPerSecond: Double = 6
    private static let maximumFramesPerSecond: Double = 8

    private let onFrameChange: (NSImage?) -> Void
    private let frames: [NSImage]
    private let isAnimated: Bool
    private let acceleratesWithCPU: Bool
    private var frameIndex = 0
    private var timer: Timer?
    private var frameInterval: TimeInterval?
    private var awaitingFirstCPUSample = true
    private var isPaused = false
    private var latestCPUUsage = 0.0

    init(
        runner: StatusBarRunner,
        animated: Bool,
        acceleratesWithCPU: Bool,
        cpuUsage: Double,
        onFrameChange: @escaping (NSImage?) -> Void
    ) {
        self.onFrameChange = onFrameChange
        frames = Self.makeFrames(for: runner)
        isAnimated = animated
        self.acceleratesWithCPU = acceleratesWithCPU

        renderCurrentFrame()
        setCPUUsage(cpuUsage)
    }

    deinit {
        timer?.invalidate()
    }

    /// CPU acceleration keeps RunCat-like responsive motion between 4 and
    /// 8 fps. When disabled, the runner remains animated at a predictable,
    /// lower-cost 6 fps instead of becoming static.
    func setCPUUsage(_ cpuUsage: Double) {
        latestCPUUsage = cpuUsage
        guard !isPaused, isAnimated, frames.count > 1 else { return }
        let framesPerSecond: Double
        if acceleratesWithCPU {
            let speed: Double
            if awaitingFirstCPUSample, cpuUsage <= 0 {
                speed = 6
            } else {
                awaitingFirstCPUSample = false
                speed = max(1, min(20, cpuUsage / 5))
            }
            let requestedFramesPerSecond = speed / 0.5
            framesPerSecond = min(
                Self.maximumFramesPerSecond,
                max(Self.minimumFramesPerSecond, requestedFramesPerSecond)
            )
        } else {
            awaitingFirstCPUSample = false
            framesPerSecond = Self.fixedFramesPerSecond
        }
        let interval = 1 / framesPerSecond
        guard frameInterval == nil || abs((frameInterval ?? interval) - interval) > 0.002 else { return }
        frameInterval = interval
        timer?.invalidate()

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.advanceFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        timer?.invalidate()
        timer = nil
        frameInterval = nil
        if !paused {
            setCPUUsage(latestCPUUsage)
        }
    }

    private func advanceFrame() {
        guard !frames.isEmpty else { return }
        frameIndex = (frameIndex + 1) % frames.count
        renderCurrentFrame()
    }

    private func renderCurrentFrame() {
        onFrameChange(frames.indices.contains(frameIndex) ? frames[frameIndex] : nil)
    }

    private static func makeFrames(for runner: StatusBarRunner) -> [NSImage] {
        guard let url = Bundle.main.url(forResource: runner.resourceName, withExtension: "png"),
              let source = NSImage(contentsOf: url),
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
        let artworkWidth = artworkHeight * aspectRatio
        let imageSize = NSSize(width: artworkWidth, height: artworkHeight)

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
            NSGraphicsContext.current?.imageInterpolation = .none
            NSImage(cgImage: cropped, size: NSSize(width: artworkWidth, height: artworkHeight))
                .draw(in: NSRect(x: 0, y: 0, width: artworkWidth, height: artworkHeight))
            frame.unlockFocus()
            frame.isTemplate = runner.usesTemplateRendering
            return frame
        }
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
