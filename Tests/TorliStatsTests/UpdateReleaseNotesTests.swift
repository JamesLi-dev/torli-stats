import Foundation
import XCTest
@testable import TorliStats

final class UpdateReleaseNotesTests: XCTestCase {
    private func release(_ version: String, _ url: String) -> AppUpdateRelease {
        AppUpdateRelease(version: version, downloadURL: URL(string: url)!, publishedAt: nil)
    }

    func testNotesOnlyLoadFromMatchingOfficialRelease() {
        let official = release("1.13.0", "https://github.com/JamesLi-dev/torli-stats/releases/tag/v1.13.0")
        XCTAssertEqual(AppUpdateReleaseNotes.requestURL(for: official)?.absoluteString,
                       "https://api.github.com/repos/JamesLi-dev/torli-stats/releases/tags/v1.13.0")
        XCTAssertNil(AppUpdateReleaseNotes.requestURL(for: release("1.13.1", official.downloadURL.absoluteString)))
        XCTAssertNil(AppUpdateReleaseNotes.requestURL(for: release("1.13.0", "https://example.com/JamesLi-dev/torli-stats/releases/tag/v1.13.0")))
        XCTAssertNil(AppUpdateReleaseNotes.requestURL(for: release("1.13.0", "https://github.com/other/torli-stats/releases/tag/v1.13.0")))
        XCTAssertNil(AppUpdateReleaseNotes.requestURL(for: release("1.13.0", "https://github.com/JamesLi-dev/torli-stats/releases/tag/v1.13.0?redirect=1")))
    }

    func testNotesParsingRejectsWrongTagMissingBodyAndOversizedResponse() throws {
        let data = try JSONSerialization.data(withJSONObject: ["tag_name": "v1.13.0", "body": "### 中文\n- 新功能\n### English\n- Feature"])
        XCTAssertEqual(AppUpdateReleaseNotes.parse(data, expectedTag: "v1.13.0"), "### 中文\n- 新功能\n### English\n- Feature")
        XCTAssertNil(AppUpdateReleaseNotes.parse(data, expectedTag: "v1.12.6"))
        let missing = try JSONSerialization.data(withJSONObject: ["tag_name": "v1.13.0"])
        XCTAssertNil(AppUpdateReleaseNotes.parse(missing, expectedTag: "v1.13.0"))
        let empty = try JSONSerialization.data(withJSONObject: ["tag_name": "v1.13.0", "body": NSNull()])
        XCTAssertEqual(AppUpdateReleaseNotes.parse(empty, expectedTag: "v1.13.0"), "")
        XCTAssertNil(AppUpdateReleaseNotes.parse(Data(repeating: 65, count: AppUpdateReleaseNotes.maximumResponseBytes + 1), expectedTag: "v1.13.0"))
    }

    func testUpdateWindowShowsOnlyLanguageSectionsFromNestedReleaseNotes() {
        let notes = """
        Core revision / 基础提交：[`abc123`](https://example.com/commit/abc123)
        Changes / 提交范围：[a…b](https://example.com/compare/a...b)
        [Community 2.0.1 / 基础版 2.0.1](https://example.com/releases/tag/v2.0.1)
        Pro-specific features are unchanged.
        Pro 专属功能保持不变。
        ### Community core 2.0.1 / 基础版 2.0.1
        #### English
        - Smaller popovers.
        #### 中文
        - 气泡更紧凑。
        ### Build info
        Build 76
        """
        XCTAssertEqual(UpdateReleaseNoteLine.parse(notes), [
            .init(kind: .heading, text: "English"),
            .init(kind: .bullet, text: "Smaller popovers."),
            .init(kind: .heading, text: "中文"),
            .init(kind: .bullet, text: "气泡更紧凑。")
        ])
    }

    func testLanguageSectionsKeepNestedChangesAndIgnoreHeadingsInCode() {
        let notes = """
        ### 中文
        #### 新增
        - 支持测速。
        ```
        ### English
        ```
        ### Internal
        ~~~
        ### 中文
        ~~~
        ### English
        Speed tests are available.
        """
        XCTAssertEqual(UpdateReleaseNoteLine.parse(notes), [
            .init(kind: .heading, text: "中文"),
            .init(kind: .heading, text: "新增"),
            .init(kind: .bullet, text: "支持测速。"),
            .init(kind: .code, text: "### English"),
            .init(kind: .heading, text: "English"),
            .init(kind: .paragraph, text: "Speed tests are available.")
        ])
    }

    func testLegacyReleaseNotesKeepPlainTextWithoutRevisionLinks() {
        let metadata = "Core revision / 基础提交：`abc123`\nChanges / 提交范围：[a…b](https://example.com)"
        XCTAssertTrue(UpdateReleaseNoteLine.parse(metadata).isEmpty)
        XCTAssertEqual(UpdateReleaseNoteLine.parse(metadata + "\nFix startup.\n修复启动问题。"), [
            .init(kind: .paragraph, text: "Fix startup."),
            .init(kind: .paragraph, text: "修复启动问题。")
        ])
    }
}
