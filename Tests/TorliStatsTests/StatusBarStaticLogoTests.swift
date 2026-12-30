import AppKit
import XCTest
@testable import TorliStats

final class StatusBarStaticLogoTests: XCTestCase {
    func testEveryStaticLogoScalesWithFontAndKeepsSeparatePreview() throws {
        let cases: [(StatusBarFontSize, CGFloat)] = [(.small, 15), (.standard, 16), (.large, 17)]
        for logo in StatusBarStaticLogo.allCases {
            let preview = try XCTUnwrap(logo.previewImage)
            XCTAssertEqual(max(preview.size.width, preview.size.height), 26)
            for (font, side) in cases {
                let image = try XCTUnwrap(logo.makeImage(for: font), "Missing symbol for \(logo.rawValue)")
                XCTAssertTrue(image === logo.makeImage(for: font))
                XCTAssertTrue(image.isTemplate)
                XCTAssertNotNil(image.tiffRepresentation)
                XCTAssertEqual(max(image.size.width, image.size.height), side)
                // AppKit can resample cgImage(forProposedRect:) for the current display.
                // Check the stored 2x artwork independently of the runner's display scale.
                XCTAssertTrue(image.representations.contains {
                    $0.pixelsWide == Int(image.size.width * 2) && $0.pixelsHigh == Int(image.size.height * 2)
                }, "Missing 2x artwork for \(logo.rawValue) at \(side) pt")
                XCTAssertEqual(image.size.width / image.size.height,
                               preview.size.width / preview.size.height, accuracy: 0.04)
            }
        }
    }

    func testEveryStaticLogoRetainsTransparency() throws {
        for logo in StatusBarStaticLogo.allCases {
            let image = try XCTUnwrap(logo.makeImage())
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
            var transparent = 0
            var opaque = 0
            for row in 0..<16 {
                for column in 0..<16 {
                    let alpha = try XCTUnwrap(bitmap.colorAt(
                        x: column * (bitmap.pixelsWide - 1) / 15,
                        y: row * (bitmap.pixelsHigh - 1) / 15
                    )).alphaComponent
                    if alpha < 0.05 { transparent += 1 }
                    if alpha > 0.9 { opaque += 1 }
                }
            }
            XCTAssertGreaterThan(transparent, 20, "Artwork must not be an opaque rectangle")
            XCTAssertGreaterThan(opaque, 20, "Artwork must not be blank")
        }
    }

    func testReplacedSelectionsMigrateAndRetainedSelectionsStaySelected() {
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "torli"), .orbit)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "cat"), .link)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "mountain"), .prism)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "pulse"), .pulse)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "leaf"), .leaf)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "sparkles"), .sparkles)
        XCTAssertEqual(StatusBarStaticLogo(savedValue: "unknown"), .orbit)
    }
}
