import XCTest
@testable import TorliStats

final class MonitoringPerformanceTests: XCTestCase {
    func testIdleTypingStopsSchedulingWithoutLosingDailyCounts() {
        let suite = "typing-tests-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = TypingStatsService(defaults: defaults)
        XCTAssertFalse(service.hasScheduledSpeedUpdate)
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
        service.recordInput(at: now)
        service.recordInput(at: now.addingTimeInterval(2))
        XCTAssertTrue(service.hasScheduledSpeedUpdate)
        XCTAssertEqual(service.keysPerMinute, 2)
        XCTAssertEqual(service.activeSeconds, 2)
        service.updateSpeed(now: now.addingTimeInterval(60))
        XCTAssertEqual(service.keysPerMinute, 1)
        service.updateSpeed(now: now.addingTimeInterval(62))
        XCTAssertFalse(service.hasScheduledSpeedUpdate)
        XCTAssertEqual(service.keysPerMinute, 0)
        XCTAssertEqual(service.todayKeyCount, 2)
        service.recordInput(at: now.addingTimeInterval(86400))
        XCTAssertEqual(service.todayKeyCount, 1)
        XCTAssertEqual(service.totalKeyCount, 3)
        service.clearHistory()
        XCTAssertFalse(service.hasScheduledSpeedUpdate)
        XCTAssertEqual(service.totalKeyCount, 0)
    }

    func testStatusComparisonAccountsForColorThresholds() {
        XCTAssertEqual(SystemStatusMetric.percent("CPU", 12.1), .percent("CPU", 12.9))
        XCTAssertNotEqual(SystemStatusMetric.percent("CPU", 80), .percent("CPU", 80.1))
        XCTAssertNotEqual(SystemStatusMetric.percent("GPU", nil), .percent("GPU", 0))
    }

    func testSystemAndNetworkShareOnlyCommonDeadlines() {
        var schedule = MetricSchedule(now: 20, system: 5, network: 2)
        for tick in 1...10 {
            let due = schedule.takeDue(at: 20 + Double(tick))
            XCTAssertEqual(due.system, tick.isMultiple(of: 5))
            XCTAssertEqual(due.network, tick.isMultiple(of: 2))
        }
        XCTAssertEqual(schedule.next, 32)
        XCTAssertEqual(schedule.takeDue(at: 51.1), .init(system: true, network: true))
        XCTAssertEqual(schedule.next, 52)
        XCTAssertEqual(schedule.takeDue(at: 51.2), .init(system: false, network: false))
    }

    @MainActor
    func testNetworkOnlyTickLeavesSystemHistoryUntouched() async {
        let store = MetricsStore(refreshInterval: 5)
        let tick = expectation(description: "Independent network update")
        var systemHistory: [Double]?
        store.onDisplayChange = { [weak store] change in
            guard let store else { return }
            if change == .system { systemHistory = store.cpuHistory }
            if change == .network {
                XCTAssertEqual(store.cpuHistory, systemHistory)
                XCTAssertEqual(store.statusLine.download, store.download)
                XCTAssertEqual(store.statusLine.upload, store.upload)
                XCTAssertEqual(store.networkDownloadHistory.last, store.download)
                store.onDisplayChange = nil
                tick.fulfill()
            }
        }
        await fulfillment(of: [tick], timeout: 8)
        store.setMonitoringPauseState(true, message: nil)
    }

    func testNetworkDefaultsPreserveExplicitIntervals() {
        let pluggedIn = NetworkSamplingPolicy.defaultPluggedIn
        let battery = NetworkSamplingPolicy.defaultBattery
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval(nil, fallback: pluggedIn), 2)
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval(nil, fallback: battery), 3)
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval(1, fallback: pluggedIn), 1)
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval(0, fallback: pluggedIn), 0)
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval("0", fallback: pluggedIn), 0)
        XCTAssertEqual(NetworkSamplingPolicy.savedInterval(-5, fallback: battery), 3)
    }

    func testNetworkSamplingPowerAndVisibility() {
        var policy = NetworkSamplingPolicy()
        XCTAssertEqual(policy.interval(system: 5, onBattery: false, minimum: 1), 2)
        XCTAssertEqual(policy.interval(system: 10, onBattery: true, minimum: 1), 3)
        XCTAssertEqual(policy.interval(system: 10, onBattery: false, minimum: 10), 10)
        XCTAssertEqual(policy.interval(system: 30, onBattery: true, minimum: 30), 30)
        policy.pluggedIn = 0
        XCTAssertEqual(policy.interval(system: 5, onBattery: false, minimum: 1), 5)
        policy.statusVisible = false
        XCTAssertEqual(policy.interval(system: 10, onBattery: true, minimum: 1), 10)
        policy.dashboardVisible = true
        XCTAssertEqual(policy.interval(system: 10, onBattery: true, minimum: 1), 3)
        policy.cardEnabled = false
        XCTAssertNil(policy.interval(system: 10, onBattery: true, minimum: 1))
        var schedule = MetricSchedule(now: 0, system: 5, network: nil)
        XCTAssertEqual(schedule.takeDue(at: 5), .init(system: true, network: false))
    }

    func testNetworkSampleUsesInlineNameWithoutSystemLookup() throws {
        var message = if_msghdr2()
        var link = sockaddr_dl()
        message.ifm_type = UInt8(RTM_IFINFO2)
        message.ifm_index = 62000
        message.ifm_addrs = RTA_IFP
        message.ifm_data.ifi_ibytes = 12345
        message.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size + MemoryLayout<sockaddr_dl>.size)
        link.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
        link.sdl_family = UInt8(AF_LINK)
        link.sdl_index = message.ifm_index
        link.sdl_nlen = 3
        link.sdl_data.0 = 101
        link.sdl_data.1 = 110
        link.sdl_data.2 = 57
        let packet = withUnsafeBytes(of: message) { Data($0) } + withUnsafeBytes(of: link) { Data($0) }
        let sample = try XCTUnwrap(NetworkReader.parse(packet))
        XCTAssertEqual(sample.interfaces["en9"]?.received, 12345)
    }
}
