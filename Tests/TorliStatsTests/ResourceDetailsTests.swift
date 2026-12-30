import XCTest
@testable import TorliStats

final class ResourceDetailsTests: XCTestCase {
    func testMemoryRowsMatchUsedMemoryWithoutPurgeablePages() {
        var stats = vm_statistics64()
        stats.internal_page_count = 14
        stats.purgeable_count = 4
        stats.external_page_count = 21
        stats.wire_count = 3
        stats.compressor_page_count = 2
        let result = MemoryBreakdown(stats: stats, pageSize: 4096)
        XCTAssertEqual(result.app, 10 * 4096)
        XCTAssertEqual(result.wired, 3 * 4096)
        XCTAssertEqual(result.compressed, 2 * 4096)
        XCTAssertEqual(result.used, 15 * 4096)
        XCTAssertEqual(result.cachedFiles, 25 * 4096)

        stats.purgeable_count = 16
        XCTAssertEqual(MemoryBreakdown(stats: stats, pageSize: 4096).app, 0)
    }

    func testCPUBreakdownUsesOneDenominator() throws {
        let sample = try XCTUnwrap(CPUTimeBreakdown(userTicks: 30, systemTicks: 10, idleTicks: 160))
        XCTAssertEqual(sample.user, 15)
        XCTAssertEqual(sample.system, 5)
        XCTAssertEqual(sample.idle, 80)
        XCTAssertNil(CPUTimeBreakdown(userTicks: 0, systemTicks: 0, idleTicks: 0))
    }

    func testGPUCountersRemainIndependent() throws {
        let sample = try XCTUnwrap(GPUDetails(statistics: [
            "Device Utilization %": 48, "Renderer Utilization %": 0, "Tiler Utilization %": 12,
            "Alloc system memory": 9_000_000_000, "In use system memory": 1_800_000_000
        ]))
        XCTAssertEqual(sample.device, 48)
        XCTAssertEqual(sample.renderer, 0)
        XCTAssertEqual(sample.tiler, 12)
        XCTAssertEqual(sample.allocated, 9_000_000_000)
        XCTAssertEqual(sample.inUse, 1_800_000_000)
        XCTAssertNil(GPUDetails(statistics: ["Device Utilization %": 101, "Alloc system memory": -1]))
    }

    func testFanReadingsKeepIndividualRangesAndZeroRPM() throws {
        let result: NSDictionary = ["fanReadings": [
            ["index": 0, "rpm": 0, "minimum": 1499, "maximum": 5348],
            ["index": 1, "rpm": 1653, "minimum": 1499, "maximum": 5776]
        ]]
        let rows = try XCTUnwrap(result["fanReadings"] as? [[String: Int]]).compactMap(FanReading.init)
        XCTAssertEqual(rows.map(\.rpm), [0, 1653])
        XCTAssertEqual(rows.map(\.maximum), [5348, 5776])
        XCTAssertNil(FanReading(["index": 0, "rpm": -1]))
        XCTAssertNil(FanReading(["index": 1, "rpm": 1800, "minimum": 4800, "maximum": 3800])?.minimum)
    }

    func testFullBatteryUsesRawCapacitiesNotPercentages() {
        let sample = PowerDetails(properties: [
            "MaxCapacity": 100, "CurrentCapacity": 100, "FullyCharged": true, "ExternalConnected": true,
            "Voltage": 12901, "InstantAmperage": 0, "AvgTimeToFull": 65535,
            "BatteryData": ["DesignCapacity": 8694, "AppleRawMaxCapacity": 8371, "AppleRawCurrentCapacity": 8371]
        ])
        XCTAssertEqual(sample.design, 8694)
        XCTAssertEqual(sample.full, 8371)
        XCTAssertEqual(sample.current, 8371)
        XCTAssertEqual(sample.state, .full)
        XCTAssertEqual(sample.volts, 12.901)
        XCTAssertEqual(sample.watts, 0)
        XCTAssertNil(sample.minutes)
    }

    func testChargingAndDischargingUseSignedBatteryPowerAndRelevantEstimate() {
        let discharge = PowerDetails(properties: [
            "Voltage": 12000, "Amperage": NSNumber(value: UInt64.max - 999),
            "ExternalConnected": false, "AvgTimeToEmpty": 131, "AvgTimeToFull": 7
        ])
        XCTAssertEqual(discharge.watts, -12)
        XCTAssertEqual(discharge.minutes, 131)
        XCTAssertEqual(discharge.state, .discharging)
        let charge = PowerDetails(properties: [
            "Voltage": 12500, "InstantAmperage": 2000, "IsCharging": true, "AvgTimeToFull": 22
        ])
        XCTAssertEqual(charge.watts, 25)
        XCTAssertEqual(charge.minutes, 22)
        XCTAssertEqual(charge.state, .charging)
        XCTAssertNil(PowerDetails(properties: ["IsCharging": true, "AvgTimeToFull": 65535]).minutes)
        XCTAssertNil(PowerDetails(properties: ["MaxCapacity": 100]).full)
        XCTAssertNil(PowerDetails(properties: [:]).watts)
    }

    func testDiskUsageMatchesFooterAndMenuBar() {
        let disk = DiskSnapshot(total: 995_000_000_000, free: 680_000_000_000)
        XCTAssertEqual(DiskReader.formatBytes(disk.free), "680 GB")
        XCTAssertEqual(DiskReader.formatBytes(disk.used), "315 GB")
        XCTAssertEqual(SystemStatusMetric.percent("DSK", disk.usage).value, "31%")
        XCTAssertEqual(DiskSnapshot(total: 10, free: 11).usage, 0)
    }

    func testDiskRatesUseElapsedTimeAndDiscardCounterResets() throws {
        let old = DiskIOCounters(read: 5, written: 9, time: 10)
        let rates = try XCTUnwrap(DiskIOCounters(read: 15, written: 15, time: 12).rates(since: old))
        XCTAssertEqual(rates.read, 5)
        XCTAssertEqual(rates.write, 3)
        XCTAssertNil(old.rates(since: old))
        XCTAssertNil(DiskIOCounters(read: 0, written: 10, time: 13).rates(since: old))
        XCTAssertNil(DiskIOCounters(read: 6, written: 0, time: 13).rates(since: old))
    }

    @MainActor
    func testDiskReadoutUnitsAndUnavailableCounters() throws {
        let health = DiskHealth(percentageUsed: 3, writtenUnits: 175_781_250, kelvin: 307)
        XCTAssertEqual(health.remainingLife, 97)
        XCTAssertEqual(health.temperature, 34)
        XCTAssertEqual(DiskDetailsBubble.size(try XCTUnwrap(health.writtenBytes)), "90 TB")
        let worn = DiskHealth(percentageUsed: 110, writtenUnits: 0, kelvin: 0)
        XCTAssertEqual(worn.remainingLife, 0)
        XCTAssertNil(worn.writtenBytes)
        XCTAssertNil(worn.temperature)
        XCTAssertEqual(DiskDetailsBubble.speed(0), "0 KB/s")
        XCTAssertEqual(DiskDetailsBubble.speed(999), "<1 KB/s")
        XCTAssertEqual(DiskDetailsBubble.speed(1_200_000), "1.2 MB/s")
    }

    func testTrashCountsNestedFilesWithoutFollowingLinks() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("nested")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let file = folder.appendingPathComponent("file")
        try Data(count: 66_000).write(to: file)
        try manager.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: file)
        let bytes = await DiskDetailsReader.trashBytes(in: root)
        XCTAssertEqual(bytes, 66_000)
        let missing = await DiskDetailsReader.trashBytes(in: nil)
        XCTAssertNil(missing)
    }

    func testSystemMetricsDistinguishZeroFromMissingReadings() {
        XCTAssertEqual(SystemStatusMetric.percent("GPU", 0).value, "0%")
        XCTAssertEqual(SystemStatusMetric.percent("GPU", nil).value, "—")
    }

    func testFanUsesPercentageOfMaximumAndMatchesDashboardRounding() {
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 0, maximum: 5200).value, "0%")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 2456, maximum: 5200).value, "47%")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 2599, maximum: 5200).value, "50%")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 5300, maximum: 5200).value, "100%")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 2456, maximum: nil).value, "—")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: nil, maximum: 5200).value, "—")
        XCTAssertEqual(SystemStatusMetric.fan(rpm: 2600, maximum: 5200).usage, 50)
        XCTAssertNil(SystemStatusMetric.fan(rpm: 2500, maximum: 0).usage)
    }

    func testStatusItemPreferencesAreBackedUp() {
        let flags = ["showGPUStatusItem": true, "showDiskStatusItem": false, "showFanStatusItem": true]
        let saved = SettingsBackup.snapshot(domain: flags, wakaToken: nil, launchAtLogin: false)
        for (key, value) in flags {
            XCTAssertEqual(saved.preferences[key] as? Bool, value)
        }
    }

    func testResourceBubblesStayInsidePanelAndPointAtBadge() {
        let panel = CGSize(width: 360, height: 300)
        for width: CGFloat in [148, 178, 192, 202, 246] {
            for rows in [4, 5, 6, 7] {
                for x: CGFloat in [10, 125, 300] {
                    let badge = CGRect(x: x, y: 255, width: 50, height: 20)
                    let placement = MetricBubblePlacement(anchor: badge, panel: panel, rows: rows, width: width)
                    XCTAssertTrue(placement.above)
                    XCTAssertEqual(placement.frame.height, CGFloat(rows) * 22 + 18 + MetricBubblePlacement.arrow)
                    XCTAssertTrue(CGRect(origin: .zero, size: panel).contains(placement.frame))
                    XCTAssertEqual(placement.frame.minX + placement.arrowX, badge.midX)
                }
            }
        }
    }
}
