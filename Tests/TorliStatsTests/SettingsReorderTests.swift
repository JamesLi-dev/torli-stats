import XCTest
@testable import TorliStats

final class SettingsReorderTests: XCTestCase {
    private let left = CGRect(x: 0, y: 0, width: 300, height: 24)
    private let right = CGRect(x: 320, y: 0, width: 300, height: 24)

    func testStatusBarMovesAcrossColumnsInBothDirections() {
        let items: [StatusBarMetricGroup] = [.logo, .system, .network]
        let slots = SettingsReorderSlots(visibleItems: items, frames: [.logo: left, .system: right])
        let swapped: [StatusBarMetricGroup] = [.system, .logo, .network]
        XCTAssertEqual(slots.moving(.logo, to: CGPoint(x: 350, y: 12), in: items), swapped)
        XCTAssertEqual(slots.moving(.system, to: CGPoint(x: 20, y: 12), in: items), swapped)
    }

    func testDashboardDiagonalMovePreservesHiddenModules() {
        let order: [DashboardModule] = [.cpu, .gpu, .memory, .disk, .network]
        let slots = SettingsReorderSlots<DashboardModule>(
            visibleItems: [.cpu, .memory, .disk, .network],
            frames: [.cpu: left, .memory: right, .disk: left.offsetBy(dx: 0, dy: 32),
                     .network: right.offsetBy(dx: 0, dy: 32)]
        )
        XCTAssertEqual(slots.moving(.cpu, to: CGPoint(x: 400, y: 42), in: order),
                       [.gpu, .memory, .disk, .network, .cpu])
        XCTAssertEqual(slots.moving(.network, to: CGPoint(x: 12, y: 12), in: order),
                       [.network, .cpu, .gpu, .memory, .disk])
    }

    func testInvalidDropsDoNotWriteOrder() {
        let slots = SettingsReorderSlots(visibleItems: [1, 2], frames: [1: left, 2: right])
        for point in [CGPoint(x: 15, y: 12), CGPoint(x: 420, y: 46), CGPoint(x: 800, y: 12)] {
            XCTAssertNil(slots.moving(1, to: point, in: [1, 2]))
        }
    }

    func testStaleFrameOfHiddenItemCannotReceiveDrop() {
        let slots = SettingsReorderSlots(visibleItems: [1], frames: [1: left, 2: right])
        XCTAssertNil(slots.moving(1, to: CGPoint(x: 400, y: 12), in: [1, 2]))
        XCTAssertNil(slots.moving(2, to: CGPoint(x: 20, y: 12), in: [1, 2]))
    }

    func testSingleColumnUsesMeasuredRowPositions() {
        let slots = SettingsReorderSlots(visibleItems: [1, 2], frames: [1: left, 2: left.offsetBy(dx: 0, dy: 32)])
        XCTAssertEqual(slots.moving(1, to: CGPoint(x: 50, y: 42), in: [1, 2]), [2, 1])
    }
}
