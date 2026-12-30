import AppKit

struct StatusBarLogoConfiguration: Equatable {
    let isVisible: Bool
    let isAnimated: Bool
    let staticLogo: StatusBarStaticLogo
    let runner: StatusBarRunner
    let acceleratesWithCPU: Bool
    let reduceMotion: Bool
}

struct StatusLine {
    let cpu: String
    let memory: String
    /// Raw bytes per second. Formatting belongs to the status-bar preferences,
    /// so changing units or precision updates immediately without resampling.
    let download: Double
    let upload: Double
}

struct SystemStatusMetric: Equatable {
    let label: String
    let value: String
    let usage: Double?

    // Fractional changes within the same label and color band draw identically.
    private var colorBand: Int? {
        usage.map { $0 > 80 ? 2 : ($0 >= 50 ? 1 : 0) }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.label == rhs.label && lhs.value == rhs.value && lhs.colorBand == rhs.colorBand
    }

    static func percent(_ label: String, _ usage: Double?) -> Self {
        Self(label: label, value: usage.map { "\(Int($0))%" } ?? "—", usage: usage)
    }

    static func fan(rpm: Int?, maximum: Int?) -> Self {
        guard let rpm, rpm >= 0, let maximum, maximum > 0 else { return .percent("FAN", nil) }
        // Match the dashboard badge's whole-percent rounding and upper bound.
        let usage = min(1, Double(rpm) / Double(maximum)) * 100
        return .percent("FAN", usage.rounded(.toNearestOrEven))
    }
}
