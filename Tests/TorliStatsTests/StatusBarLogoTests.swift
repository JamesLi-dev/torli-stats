import AppKit
import XCTest
@testable import TorliStats

final class StatusBarLogoTests: XCTestCase {
    func testGalleryAnimationsUseOriginalFrameCountsAndColors() throws {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
        let cases: [(StatusBarRunner, Int, Bool)] = [
            (.catTail, 8, true), (.chineseDragon, 12, true), (.dots, 10, true), (.recordPlayer, 5, true),
            (.flashCat, 5, false), (.friedShrimp, 12, false), (.goldenCat, 10, false)
        ]
        for (runner, count, monochrome) in cases {
            XCTAssertEqual(runner.usesTemplateRendering, monochrome)
            let sheet = resources.appendingPathComponent(runner.resourceName + ".png")
            let frames = StatusBarLogoAnimator.makeFrames(for: runner, from: sheet)
            XCTAssertEqual(frames.count, count, runner.rawValue)
            let frame = try XCTUnwrap(frames.first)
            switch runner {
            case .dots: XCTAssertEqual(frame.size.width, 22)
            case .flashCat: XCTAssertEqual(frame.size.width, 84.0 / 36 * 19, accuracy: 0.01)
            case .goldenCat: XCTAssertEqual(frame.size.width, 89.0 / 36 * 19, accuracy: 0.01)
            default: XCTAssertLessThanOrEqual(frame.size.width, 37, runner.rawValue)
            }
            XCTAssertTrue(frames.allSatisfy { $0.size == frame.size && $0.size.height == 20 })

            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let appearance = try XCTUnwrap(NSAppearance(named: name))
                let output = NSImage(size: frame.size)
                appearance.performAsCurrentDrawingAppearance {
                    output.lockFocus()
                    frame.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
                    output.unlockFocus()
                }
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(output.tiffRepresentation)))
                var foundInk = false
                var foundColor = false
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                              pixel.alphaComponent > 0.5 else { continue }
                        foundInk = true
                        if abs(pixel.redComponent - pixel.blueComponent) > 0.15 { foundColor = true }
                        if monochrome {
                            XCTAssertEqual(pixel.redComponent, name == .darkAqua ? 1 : 0, accuracy: 0.05)
                        }
                    }
                }
                XCTAssertTrue(foundInk, runner.rawValue)
                XCTAssertEqual(foundColor, !monochrome, runner.rawValue)
            }
        }
    }

    func testCPUAccelerationReachesTwelveAtFiftyPercent() {
        for (cpu, expected) in [(0.0, 6.0), (10, 6), (15, 6), (17.5, 7), (20, 8), (27.5, 9),
                                (30, 28.0 / 3), (35, 10), (42.5, 11), (49, 11.8666666667), (50, 12), (100, 12)] {
            XCTAssertEqual(StatusBarLogoAnimator.framesPerSecond(
                cpuUsage: cpu, acceleratesWithCPU: true, powerSaving: false
            ), expected, accuracy: 0.000001)
            XCTAssertEqual(StatusBarLogoAnimator.framesPerSecond(
                cpuUsage: cpu, acceleratesWithCPU: false, powerSaving: false
            ), 8)
            for adaptive in [true, false] {
                XCTAssertEqual(StatusBarLogoAnimator.framesPerSecond(
                    cpuUsage: cpu, acceleratesWithCPU: adaptive, powerSaving: true
                ), 6)
            }
        }
    }

    func testLayerClockPreservesPhaseAcrossChangesAndPause() throws {
        let frames = (0..<3).map { _ in NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in true } }
        for template in [true, false] {
            let host = CALayer()
            let runner = try XCTUnwrap(StatusBarRunnerLayer(frames: frames, template: template))
            let rect = CGRect(x: 6, y: 1, width: 20, height: 20)
            runner.attach(to: host, rect: rect, scale: 2, dark: false)
            let sprite = try XCTUnwrap(host.sublayers?.last)
            XCTAssertEqual(sprite.mask != nil, template)
            let target = sprite.mask ?? sprite
            let key = try XCTUnwrap(target.animationKeys()?.first)
            let animation = try XCTUnwrap(target.animation(forKey: key) as? CAKeyframeAnimation)
            XCTAssertEqual(animation.calculationMode, .discrete)
            XCTAssertEqual(animation.duration, 3.0 / 8)
            let start = CACurrentMediaTime()
            let initial = sprite.convertTime(start, from: nil)
            runner.setFrameRate(12, at: start)
            runner.setFrameRate(0, at: start + 2)
            XCTAssertEqual(sprite.convertTime(start + 8, from: nil), initial + 3, accuracy: 0.0001)
            runner.setFrameRate(6, at: start + 8)
            XCTAssertEqual(sprite.convertTime(start + 10, from: nil), initial + 4.5, accuracy: 0.0001)
            let secondHost = CALayer()
            runner.attach(to: secondHost, rect: rect.offsetBy(dx: 2, dy: 0), scale: 1, dark: true)
            XCTAssertTrue(host.sublayers?.isEmpty ?? true)
            XCTAssertEqual(secondHost.sublayers?.count, 2)
            XCTAssertEqual(sprite.frame.minX, 8)
            XCTAssertEqual(target.contentsScale, 1)
            XCTAssertEqual(target.animationKeys(), [key])
            runner.detach()
            XCTAssertNil(sprite.superlayer)
            XCTAssertNil(target.animation(forKey: key))
        }
    }

    func testInlineCachePreservesWidthAndSeparatesFrames() throws {
        XCTAssertNil(StatusBarFrameCache(title: NSAttributedString()))
        for fontSize: CGFloat in [8, 9, 10] {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = fontSize + 1
            style.maximumLineHeight = fontSize + 1
            let title = NSAttributedString(string: "CPU 20%\nMEM 60%", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium),
                .paragraphStyle: style, .baselineOffset: -max(0, fontSize - 5)
            ])
            let cache = try XCTUnwrap(StatusBarFrameCache(title: title))
            let frameSize = NSSize(width: 27.7778, height: 20)
            let first = NSImage(size: frameSize, flipped: false) { _ in true }
            let next = NSImage(size: frameSize, flipped: false) { _ in true }
            let combined = try XCTUnwrap(cache.image(for: first))
            XCTAssertEqual(combined.size.width, ceil(frameSize.width) + ceil(title.size().width) + 6)
            XCTAssertEqual(combined.size.height, 22)
            XCTAssertTrue(cache.image(for: first) === combined)
            XCTAssertFalse(try XCTUnwrap(cache.image(for: next)) === combined)
            XCTAssertEqual(cache.title.string, title.string)
        }
    }

    func testInlineCacheRetainsUsageColorWhenAppearanceChanges() throws {
        let title = NSAttributedString(string: "CPU", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
            .foregroundColor: NSColor.red
        ])
        let cache = try XCTUnwrap(StatusBarFrameCache(title: title))
        let frame = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in true }
        let combined = try XCTUnwrap(cache.image(for: frame))
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            // Compare to AppKit drawing the same color on this display, not
            // absolute RGB components which differ on wide-gamut monitors.
            func foreground(_ draw: () -> Void) throws -> NSColor {
                let output = NSImage(size: combined.size)
                appearance.performAsCurrentDrawingAppearance {
                    output.lockFocus()
                    draw()
                    output.unlockFocus()
                }
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(output.tiffRepresentation)))
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), pixel.alphaComponent > 0.95 {
                            return pixel
                        }
                    }
                }
                XCTFail("No opaque text pixels")
                return .clear
            }
            let expected = try foreground { title.draw(at: .zero) }
            let actual = try foreground { combined.draw(at: .zero, from: .zero, operation: .copy, fraction: 1) }
            XCTAssertEqual(actual.redComponent, expected.redComponent, accuracy: 0.02)
            XCTAssertEqual(actual.greenComponent, expected.greenComponent, accuracy: 0.02)
            XCTAssertEqual(actual.blueComponent, expected.blueComponent, accuracy: 0.02)
        }
    }

    func testCachedFramePreservesSizeAndMaskAcrossAppearances() throws {
        let size = NSSize(width: 28, height: 20)
        let source = NSImage(size: size)
        source.lockFocus()
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: 12, height: 20).fill()
        source.unlockFocus()
        XCTAssertTrue(StatusBarLogoAnimator.cachedFrame(source) === source)
        source.isTemplate = true
        let cached = StatusBarLogoAnimator.cachedFrame(source)
        XCTAssertEqual(cached.size, size)
        for name in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            let output = NSImage(size: size)
            appearance.performAsCurrentDrawingAppearance {
                output.lockFocus()
                cached.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
                output.unlockFocus()
            }
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(output.tiffRepresentation)))
            let ink = try XCTUnwrap(bitmap.colorAt(x: 4, y: 10)?.usingColorSpace(.deviceRGB))
            XCTAssertEqual(ink.alphaComponent, 1, accuracy: 0.01)
            XCTAssertEqual(ink.redComponent, name == .darkAqua ? 1 : 0, accuracy: 0.01)
            XCTAssertEqual(bitmap.colorAt(x: bitmap.pixelsWide - 4, y: 10)?.alphaComponent, 0)
        }
    }
}
