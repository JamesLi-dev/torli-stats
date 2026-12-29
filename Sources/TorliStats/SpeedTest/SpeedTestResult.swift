import Foundation

public enum SpeedRating: String, Codable, CaseIterable {
    case poor, fair, good, excellent, exceptional

    static let currentRule = 3

    static func grade(_ points: Int) -> Self {
        switch points {
        case 90...: return .exceptional
        case 80...: return .excellent
        case 65...: return .good
        case 45...: return .fair
        default: return .poor
        }
    }

    // Interpolate between anchors so a boundary crossing costs at most one point.
    private static func points(_ value: Double, _ anchors: [(Double, Double)]) -> Double {
        for ((x, a), (y, b)) in zip(anchors, anchors.dropFirst()) where value <= y {
            return a + (b - a) * (value - x) / (y - x)
        }
        return anchors.last!.1
    }

    static func score(down: Double?, peak: Double? = nil, up: Double?, latency: Double?, jitter: Double?) -> Int? {
        guard let down, let up, let latency, let jitter, down > 0, up > 0,
              latency >= 0, jitter >= 0, (peak ?? down) >= down,
              [down, peak ?? down, up, latency, jitter].allSatisfy(\.isFinite) else { return nil }
        let download: [(Double, Double)] = [(0, 0), (10, 8), (50, 22), (100, 30), (200, 35), (500, 40)]
        let steadyPoints = points(down, download)
        // A missing peak gets baseline throughput credit, never a fabricated reading.
        let peakPoints = points(peak ?? down, download) * 15 / 40
        let uploadPoints = points(up, [(0, 0), (2, 4), (10, 15), (20, 17), (50, 20)])
        let latencyPoints = points(latency, [(0, 15), (20, 15), (40, 13), (80, 10), (150, 7), (300, 3), (600, 0)])
        let jitterPoints = points(jitter, [(0, 10), (5, 10), (10, 9), (20, 7), (40, 4), (100, 0)])
        return Int((steadyPoints + peakPoints + uploadPoints + latencyPoints + jitterPoints).rounded())
    }

    static func bandwidth(_ mbps: Double) -> Int? {
        let tiers = [50, 100, 200, 300, 500, 1000, 2000]
        return tiers.first { abs(mbps - Double($0)) <= Double($0) / 10 }
    }
}

public struct SpeedTestRecord: Codable, Identifiable {
    public let id: UUID
    public let date: Date
    public let mode: String
    public let connection: String
    public let node: String
    public let download: Double?
    public let upload: Double?
    public let latency: Double?
    public let jitter: Double?
    public let score: Int?
    public let rating: SpeedRating?
    public let rule: Int
    public let shortSample: Bool
    let shortDownload: Bool?  // Absent on rule 1 records, where both directions shared one flag.
    public let elapsedMS: Int
    public let downloadedMB: Double
    public let uploadedMB: Double
    public let downloadPeak: Double?
    let downloadRamping: Bool?

    var tier: Int? {
        guard !(shortDownload ?? shortSample), !(rule >= 3 && downloadRamping == true), let download else { return nil }
        if let tier = SpeedRating.bandwidth(download) { return tier }
        // Only use a sustained peak to refine a nearby tier. Never move the
        // reference by more than 10%, even if a burst survives the window filter.
        guard let downloadPeak, downloadPeak > download else { return nil }
        let reference = download + min(downloadPeak - download, download * 0.25) * 0.4
        return SpeedRating.bandwidth(reference)
    }
}

public enum SpeedTestIssue: String, Error {
    case offline, changed, sleep, privacy, unavailable, timeout, denied, network, engine, invalid, cancelled
}

public enum SpeedTestPhase: String, Decodable {
    case idle, selecting, ping, download, upload, done
}

enum SpeedNode: String, Decodable {
    case cloudflare
    case tokyo = "libre-tokyo"
    case amsterdam = "libre-amsterdam"
    case singapore = "hetzner-sin"
}

struct SpeedEvent: Decodable {
    struct Measurement: Decodable {
        struct Timing: Decodable {
            let downSteadySecs: Double
            let upSteadySecs: Double
        }
        let downMbps: Double?
        let downPeakMbps: Double?
        let downRamping: Bool?
        let upMbps: Double?
        let pingMs: Double?
        let jitterMs: Double?
        let actualDownMb: Double
        let actualUpMb: Double
        let timings: Timing
        let downloadOnly: Bool
        let node: SpeedNode?

        func record(id: UUID, connection: String, elapsed: Int) throws -> SpeedTestRecord {
            let downTime = timings.downSteadySecs, upTime = timings.upSteadySecs
            let source = node ?? .cloudflare
            guard source != .singapore || downloadOnly,
                  !downloadOnly || (node != nil && upMbps == nil && actualUpMb == 0 && upTime == 0),
                  (1...30_000).contains(elapsed),
                  (0...250).contains(actualDownMb), (0...50).contains(actualUpMb),
                  (0...Double(elapsed)/1000 + 0.01).contains(downTime),
                  (0...Double(elapsed)/1000 + 0.01).contains(upTime),
                  downPeakMbps == nil || (downMbps != nil && downTime >= 0.5 && (downPeakMbps ?? 0) >= (downMbps ?? 0)),
                  [downMbps, downPeakMbps, upMbps, pingMs, jitterMs].compactMap({ $0 }).allSatisfy({ $0 >= 0 && $0.isFinite }),
                  downMbps != nil || upMbps != nil,
                  downMbps == nil || (actualDownMb > 0 && downMbps != 0),
                  upMbps == nil || (actualUpMb > 0 && upMbps != 0) else { throw SpeedTestIssue.invalid }
            let short = downTime < 0.5 || (upMbps != nil && upTime < 0.5)
            let score = short ? nil : SpeedRating.score(down: downMbps, peak: downPeakMbps, up: upMbps,
                                                       latency: pingMs, jitter: jitterMs)
            return SpeedTestRecord(id: id, date: Date(), mode: "quick", connection: connection, node: source.rawValue,
                                   download: downMbps, upload: upMbps, latency: pingMs, jitter: jitterMs,
                                   score: score, rating: score.map(SpeedRating.grade),
                                   rule: SpeedRating.currentRule, shortSample: short,
                                   shortDownload: downTime < 0.5, elapsedMS: elapsed,
                                   downloadedMB: actualDownMb, uploadedMB: actualUpMb,
                                   downloadPeak: downPeakMbps, downloadRamping: downRamping)
        }
    }

    enum Kind: String, Decodable { case sample, result, error }
    let version: Int
    let id: String
    let event: Kind
    let phase: SpeedTestPhase?
    let node: SpeedNode?
    let elapsedMs: Int?
    let mbps: Double?
    let result: Measurement?
    let code: String?

    static func decode(_ data: Data, job: UUID) throws -> SpeedEvent {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let value = try? decoder.decode(Self.self, from: data),
              value.version == 1, value.id == job.speedArgument else { throw SpeedTestIssue.invalid }
        switch value.event {
        case .sample:
            guard value.phase != nil, let ms = value.elapsedMs, (0...30_000).contains(ms),
                  (value.mbps ?? 0) >= 0, value.result == nil, value.code == nil else { throw SpeedTestIssue.invalid }
        case .result:
            guard value.result != nil, value.elapsedMs != nil, value.code == nil else { throw SpeedTestIssue.invalid }
        case .error:
            guard let code = value.code, ["timeout", "denied", "network", "cancelled", "engine"].contains(code),
                  value.result == nil else { throw SpeedTestIssue.invalid }
        }
        return value
    }
}

extension UUID {
    var speedArgument: String { uuidString.replacingOccurrences(of: "-", with: "") }
}
