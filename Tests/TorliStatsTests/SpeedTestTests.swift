import AppKit
import XCTest
@testable import TorliStats

final class SpeedTestTests: XCTestCase {
    private let wifi = NetworkConnection(kind: .wifi, interface: "en0", tunnel: false)
    private let offline = NetworkConnection(kind: .offline, interface: nil, tunnel: false)
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var history: SpeedTestHistory { SpeedTestHistory(directory: root.appendingPathComponent("history")) }
    private let payload = #"{"event":"result","elapsed_ms":7000,"result":{"ping_ms":18,"down_mbps":486.32,"up_mbps":52.68,"jitter_ms":4,"actual_down_mb":50,"actual_up_mb":30,"download_only":false,"timings":{"down_steady_secs":1.2,"up_steady_secs":1.3}}}"#

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testRatingsAndTierEdgesAreUnrounded() {
        for tier in [50, 100, 200, 300, 500, 1000, 2000] {
            for edge in [Double(tier * 9) / 10, Double(tier * 11) / 10] {
                XCTAssertEqual(SpeedRating.bandwidth(edge), tier)
                XCTAssertNil(SpeedRating.bandwidth(edge < Double(tier) ? edge.nextDown : edge.nextUp))
            }
        }
        XCTAssertEqual(SpeedRating.bandwidth(486.32), 500)
        XCTAssertEqual(SpeedRating.bandwidth(932), 1000)
        XCTAssertNil(SpeedRating.bandwidth(730))
        XCTAssertNil(SpeedRating.score(down: 500, up: nil, latency: 10, jitter: 1))
        XCTAssertNil(SpeedRating.score(down: .nan, up: 50, latency: 10, jitter: 1))
        for (points, expected) in [(0, SpeedRating.poor), (44, .poor), (45, .fair), (64, .fair),
                                    (65, .good), (79, .good), (80, .excellent), (89, .excellent),
                                    (90, .exceptional), (100, .exceptional)] {
            XCTAssertEqual(SpeedRating.grade(points), expected)
        }
    }

    func testWeightedScoreAndRouteWarnings() throws {
        XCTAssertEqual(SpeedRating.score(down: 500, peak: 550, up: 50, latency: 20, jitter: 5), 100)
        XCTAssertEqual(SpeedRating.score(down: 500, up: 50, latency: 900, jitter: 100), 75)
        XCTAssertEqual(SpeedRating.score(down: 500, up: 50, latency: 20, jitter: 100), 90)
        XCTAssertNil(SpeedRating.score(down: 100, peak: 80, up: 50, latency: 20, jitter: 5))
        XCTAssertNil(SpeedRating.score(down: 100, up: 50, latency: 20, jitter: nil))
        // Historical records lack jitter. Use synthetic values on either side of the old cutoff.
        let tokyo = try XCTUnwrap(SpeedRating.score(down: 113.18, peak: 382.58, up: 12.97, latency: 178.2, jitter: 12.6))
        XCTAssertEqual(SpeedRating.grade(tokyo), .good)
        for jitter in [39.9, 40.1, 100.0] {
            let score = try XCTUnwrap(SpeedRating.score(down: 109.01, peak: 225.74, up: 12.06, latency: 897.6, jitter: jitter))
            XCTAssertEqual(SpeedRating.grade(score), .fair)
        }
        let base = try XCTUnwrap(SpeedRating.score(down: 100, up: 10, latency: 80, jitter: 20))
        let peak = try XCTUnwrap(SpeedRating.score(down: 100, peak: 500, up: 10, latency: 80, jitter: 20))
        XCTAssertGreaterThan(peak, base)
    }

    private func record(_ body: String, id: UUID = UUID()) throws -> SpeedTestRecord {
        let line = #"{"version":1,"id":"\#(id.speedArgument)","# + body.dropFirst()
        let event = try SpeedEvent.decode(Data(line.utf8), job: id)
        return try XCTUnwrap(event.result).record(id: id, connection: "wifi", elapsed: event.elapsedMs ?? 0)
    }

    func testRoutedQuickTestAndIndependentBandwidthEstimate() throws {
        let routed = payload.replacingOccurrences(of: #""ping_ms":18"#, with: #""node":"libre-tokyo","ping_ms":172"#)
        let result = try record(routed)
        XCTAssertEqual(result.node, "libre-tokyo")
        XCTAssertEqual(result.tier, 500)
        XCTAssertEqual(result.rating, .exceptional)
        XCTAssertEqual(result.rule, 3)
        XCTAssertEqual(try record(payload).node, "cloudflare")
        XCTAssertThrowsError(try record(routed.replacingOccurrences(of: "libre-tokyo", with: "other")))
        let shortUp = try record(routed.replacingOccurrences(of: "1.3", with: "0.49"))
        XCTAssertNil(shortUp.rating)
        XCTAssertEqual(shortUp.tier, 500)
        let singapore = routed.replacingOccurrences(of: "libre-tokyo", with: "hetzner-sin")
        XCTAssertThrowsError(try record(singapore))
        let partial = singapore.replacingOccurrences(of: "false", with: "true")
            .replacingOccurrences(of: "52.68", with: "null")
            .replacingOccurrences(of: "1.3", with: "0")
        XCTAssertThrowsError(try record(partial))
        let download = try record(partial.replacingOccurrences(of: "30,", with: "0,"))
        XCTAssertNil(download.upload)
        XCTAssertNil(download.rating)
        XCTAssertEqual(download.tier, 500)
        try history.save(download, existing: [])
        XCTAssertEqual(try history.load().records.first?.node, "hetzner-sin")
        XCTAssertNil(download.score)
        XCTAssertEqual(download.jitter, 4)
    }

    func testLegacyRecordKeepsItsGradeAndSampleFlag() throws {
        let old = try record(payload)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        fields.removeValue(forKey: "score")
        fields.removeValue(forKey: "jitter")
        fields["rule"] = 2
        fields["rating"] = "fair"
        let legacy = try JSONDecoder().decode(SpeedTestRecord.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertNil(legacy.score)
        XCTAssertNil(legacy.jitter)
        XCTAssertEqual(legacy.rating, .fair)
        fields.removeValue(forKey: "shortDownload")
        fields["shortSample"] = true
        fields["rule"] = 1
        fields["rating"] = "poor"
        let saved = try JSONDecoder().decode(SpeedTestRecord.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertNil(saved.tier)
        XCTAssertEqual(saved.rating, .poor)
    }

    func testAdaptiveLimitsAndPeakHistory() throws {
        let body = payload.replacingOccurrences(of: "7000", with: "30000")
            .replacingOccurrences(of: "486.32", with: #"436.28,"down_peak_mbps":512.36,"down_ramping":true"#)
            .replacingOccurrences(of: "50,", with: "250,")
        let run = try record(body)
        XCTAssertNil(run.tier)
        XCTAssertEqual(try record(body.replacingOccurrences(of: "true", with: "false")).tier, 500)
        XCTAssertEqual(run.download, 436.28)
        XCTAssertEqual(run.downloadPeak, 512.36)
        XCTAssertEqual(run.downloadRamping, true)
        XCTAssertEqual(run.downloadedMB, 250)
        XCTAssertEqual(run.rating, .exceptional)
        try history.save(run, existing: [])
        let stored = try XCTUnwrap(history.load().records.first)
        XCTAssertEqual(stored.downloadPeak, 512.36)
        XCTAssertEqual(stored.jitter, 4)
        XCTAssertEqual(stored.score, run.score)
        XCTAssertNil(try record(payload).downloadPeak)
        XCTAssertNil(try record(body.replacingOccurrences(of: "436.28", with: "380")).tier)
        for (key, invalid) in [("30000", "30001"), ("250,", "250.1,"), ("30,", "50.1,"),
                               ("512.36", "410"), ("1.2", "0.49")] {
            XCTAssertThrowsError(try record(body.replacingOccurrences(of: key, with: invalid)))
        }
    }

    func testShortMissingAndDamagedMeasurements() throws {
        let high = try record(payload.replacingOccurrences(of: "1.2", with: "0.49"))
        XCTAssertNil(high.tier)
        XCTAssertNil(high.rating)
        XCTAssertEqual(high.download, 486.32)
        let missing = try record(payload.replacingOccurrences(of: "52.68", with: "null"))
        XCTAssertNil(missing.rating)
        XCTAssertNil(missing.upload)
        XCTAssertThrowsError(try record(payload.replacingOccurrences(of: "52.68", with: "-2")))
        XCTAssertThrowsError(try record(payload.replacingOccurrences(of: "30,", with: "51,")))
        XCTAssertThrowsError(try record(payload.replacingOccurrences(of: "timings", with: "other")))
        XCTAssertThrowsError(try SpeedEvent.decode(Data("{}".utf8), job: UUID()))
        let stale = #"{"version":1,"id":"0000","event":"error","code":"timeout"}"#
        XCTAssertThrowsError(try SpeedEvent.decode(Data(stale.utf8), job: UUID()))
    }

    func testRetentionPreservesUnknownDetailsAndCorruptNeighbors() throws {
        let original = try record(payload)
        try history.save(original, existing: [])
        let file = history.url(original.id)
        let data = try Data(contentsOf: file)
        let plain = String(decoding: data, as: UTF8.self)
        for field in ["ssid", "ipAddress", "proxy", "location", "jitter_ms", "en0", "sampleLog"] {
            XCTAssertFalse(plain.contains(field))
        }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["details"] = ["future": true]
        let augmented = try JSONSerialization.data(withJSONObject: object)
        try augmented.write(to: file)
        let damaged = history.url(UUID())
        try Data("bad".utf8).write(to: damaged)
        var saved = [original]
        for _ in 0..<101 {
            let new = try record(payload)
            try history.save(new, existing: saved)
            saved.insert(new, at: 0)
        }
        let result = try history.load()
        XCTAssertTrue(result.damaged)
        XCTAssertEqual(result.records.count, 101)
        XCTAssertEqual(result.records.first?.id, saved.first?.id)
        XCTAssertEqual(try Data(contentsOf: file), augmented)
        try history.delete(original.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try history.clear()
        XCTAssertTrue(try history.load().records.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: damaged.path))
    }

    // Only tests launch this local executable. The application uses the fixed bundle path.
    private func fixture(_ body: String) throws -> URL {
        let executable = root.appendingPathComponent(UUID().uuidString)
        let source = """
        #!/bin/sh
        test "$1" = "--id" && test "$3" = "--quick" || exit 2
        event() { printf '{"version":1,"id":"%s",%s\\n' "$2" "$1"; }
        event '"event":"sample","phase":"ping","elapsed_ms":1}' "$2"
        result() { event '\(payload.dropFirst())' "$1"; }
        \(body)
        """
        try Data(source.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return executable
    }

    @MainActor private func service(_ body: String, timeout: Double = 3) throws -> (SpeedTestService, NetworkConnectionStore) {
        let network = NetworkConnectionStore(observePath: false)
        network.update(wifi)
        return (SpeedTestService(network: network, history: history, executable: try fixture(body), timeout: timeout), network)
    }

    @MainActor private func wait(_ service: SpeedTestService) async throws {
        for _ in 0..<300 where service.running { try await Task.sleep(for: .milliseconds(15)) }
        XCTAssertFalse(service.running)
    }

    @MainActor func testOneProcessOneRecordAndPathInvalidation() async throws {
        let (service, path) = try service(#"result "$2""#)
        service.startQuick()
        service.startQuick()
        path.update(wifi)
        try await wait(service)
        XCTAssertNil(service.issue)
        XCTAssertEqual(service.records.count, 1)
        XCTAssertEqual(service.result?.rating, .exceptional)
        XCTAssertEqual(service.result?.tier, 500)
        path.update(wifi, pathID: 2)
        XCTAssertNil(service.result)
        XCTAssertEqual(service.records.count, 1)
        service.delete(service.records[0].id)
        XCTAssertTrue(service.records.isEmpty)
    }

    @MainActor func testQuickEngineIntegration() async throws {
        // verify.py supplies a disposable, loopback-only Rust executable. Ordinary
        // swift test runs use a fixture and cannot initiate a public speed test.
        let engine = ProcessInfo.processInfo.environment["TORLI_TEST_LOOPBACK_ENGINE"]
        let path = NetworkConnectionStore(observePath: false)
        path.update(wifi)
        let executable = try engine.map { URL(fileURLWithPath: $0) } ?? fixture(#"result "$2""#)
        let service = SpeedTestService(network: path, history: history, executable: executable)
        service.startQuick()
        for _ in 0..<310 where service.running { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(service.issue)
        let saved = try XCTUnwrap(service.result)
        XCTAssertEqual(try history.load().records.first?.id, saved.id)
        XCTAssertEqual(saved.connection, "wifi")
        XCTAssertEqual(saved.node, engine == nil ? "cloudflare" : "libre-tokyo")
        XCTAssertGreaterThan(saved.upload ?? 0, 0)
        XCTAssertLessThanOrEqual(saved.uploadedMB, 50)
        XCTAssertLessThanOrEqual(saved.downloadedMB, 250)
        if engine != nil {
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(saved.downloadPeak), try XCTUnwrap(saved.download))
        }
        XCTAssertNotNil(saved.rating)
        XCTAssertNotNil(saved.score)
        XCTAssertNotNil(saved.jitter)
        service.clearHistory()
        XCTAssertTrue(service.records.isEmpty)
        XCTAssertNil(service.result)
    }

    @MainActor func testAbortPathsNeverCommitLateSuccess() async throws {
        for reason in [SpeedTestIssue.cancelled, .offline, .changed, .privacy, .sleep, .timeout] {
            let (service, path) = try service(#"read input; result "$2""#, timeout: 0.2)
            service.startQuick()
            switch reason {
            case .cancelled: service.cancel()
            case .offline: path.update(offline)
            case .changed: path.update(wifi, pathID: 7)
            case .privacy: service.setPrivacy(true)
            case .sleep: service.stop(.sleep)
            default: break
            }
            try await wait(service)
            XCTAssertNil(service.result)
            XCTAssertTrue(service.records.isEmpty)
            if [.privacy, .offline].contains(reason) {
                service.startQuick()
                XCTAssertFalse(service.running)
            }
            XCTAssertEqual(service.issue, reason == .cancelled ? nil : reason)
        }
    }

    @MainActor func testBrokenStreamExitAndCancellationEscalation() async throws {
        for (script, error) in [
            (#"result "$2"; result "$2""#, SpeedTestIssue.invalid),
            (#"result "$2"; exit 1"#, .engine),
            (#"printf '{"version":2,"id":"%s","event":"error","code":"timeout"}\n' "$2""#, .invalid),
            (#"printf '%20000s' x"#, .invalid),
            (#"event '"event":"error","code":"denied"}' "$2"; exit 1"#, .denied),
            (#"kill -KILL $$"#, .engine),
            (#"trap '' TERM; while :; do read x || :; done"#, .timeout)
        ] {
            let (service, _) = try service(script, timeout: error == .timeout ? 1 : 3)
            service.startQuick()
            try await wait(service)
            XCTAssertEqual(service.issue, error, script)
            XCTAssertTrue(service.records.isEmpty)
        }
    }

    @MainActor func testWriteFailureKeepsCurrentResultAndExitReaps() async throws {
        try Data().write(to: history.directory)
        let (first, _) = try service(#"result "$2""#)
        first.startQuick()
        try await wait(first)
        XCTAssertNotNil(first.result)
        XCTAssertEqual(first.historyWarning, "speed.unsaved")
        let (second, _) = try service("read x")
        second.startQuick()
        second.shutdown()
        try await wait(second)
        XCTAssertNil(second.result)
    }

    @MainActor func testNavigationAndPlacement() {
        let categories = SettingsCategory.allCases
        XCTAssertEqual(categories.firstIndex(of: .speedTest), categories.firstIndex(of: .monitoring).map { $0 + 1 })
        XCTAssertEqual(categories.filter { $0 == .speedTest }.count, 1)
        XCTAssertNil(FeatureRegistry.shared.speedTest)
        for density in [DashboardDensity.compact, .standard, .detailed] {
            let size = CGSize(width: 360, height: DashboardLayout.metricCardHeight(for: density) * 4)
            for x: CGFloat in [6, 161, 331] {
                for y: CGFloat in [6, size.height - 29] {
                    let layout = MetricBubblePlacement(anchor: CGRect(x: x, y: y, width: 22, height: 20),
                                                       panel: size, rows: 11, width: 278)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(layout.frame))
                }
            }
        }
    }

    func testSpeedBubbleUsesMeasuredHeightWithCompactInsets() {
        let layout = MetricBubblePlacement(anchor: CGRect(x: 290, y: 12, width: 22, height: 20),
                                           panel: CGSize(width: 360, height: 480), rows: 8,
                                           width: 278, contentHeight: 273)
        XCTAssertEqual(layout.frame.height, 273 + 18 + MetricBubblePlacement.arrow)
    }
}
