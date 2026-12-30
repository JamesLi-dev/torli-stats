import Foundation

/// System and interface counters share one timer but have independent deadlines.
/// Keep the phase of each stream when a wakeup is delayed. Never replay missed ticks.
struct MetricSchedule {
    struct Due: Equatable {
        let system: Bool
        let network: Bool
    }

    let systemInterval: TimeInterval
    let networkInterval: TimeInterval?
    private var systemDeadline: TimeInterval
    private var networkDeadline: TimeInterval?

    init(now: TimeInterval, system: TimeInterval, network: TimeInterval?) {
        systemInterval = system
        networkInterval = network
        systemDeadline = now + system
        networkDeadline = network.map { now + $0 }
    }

    var next: TimeInterval { min(systemDeadline, networkDeadline ?? systemDeadline) }

    mutating func takeDue(at now: TimeInterval) -> Due {
        let system = now >= systemDeadline
        let network = networkDeadline.map { now >= $0 } ?? false
        if system { systemDeadline = Self.advance(systemDeadline, by: systemInterval, past: now) }
        if network, let deadline = networkDeadline, let interval = networkInterval {
            networkDeadline = Self.advance(deadline, by: interval, past: now)
        }
        return Due(system: system, network: network)
    }

    private static func advance(_ deadline: TimeInterval, by interval: TimeInterval, past now: TimeInterval) -> TimeInterval {
        deadline + (floor((now - deadline) / interval) + 1) * interval
    }
}

struct NetworkSamplingPolicy: Equatable {
    static let choices = [0, 1, 2, 3, 5]
    static let defaultPluggedIn = 2
    static let defaultBattery = 3

    static func savedInterval(_ saved: Any?, fallback: Int) -> Int {
        // NSArgumentDomain supplies numeric overrides as strings.
        let value = (saved as? Int) ?? (saved as? String).flatMap(Int.init)
        guard let seconds = value, choices.contains(seconds) else { return fallback }
        return seconds
    }

    var pluggedIn = Self.defaultPluggedIn
    var battery = Self.defaultBattery
    var statusVisible = true
    var cardEnabled = true
    var dashboardVisible = false

    func interval(system: TimeInterval, onBattery: Bool, minimum: TimeInterval) -> TimeInterval? {
        guard statusVisible || cardEnabled else { return nil }
        let seconds = onBattery ? battery : pluggedIn
        guard statusVisible || dashboardVisible, seconds > 0 else { return system }
        return max(TimeInterval(seconds), minimum)
    }
}
