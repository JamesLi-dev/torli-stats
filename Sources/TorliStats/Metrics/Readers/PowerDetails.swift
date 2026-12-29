import Foundation

struct PowerDetails {
    enum State: String {
        case full, charging, discharging, plugged
    }

    let design: Int?
    let full: Int?
    let current: Int?
    let volts: Double?
    let watts: Double?
    let state: State?
    let minutes: Int?

    static func read() async -> Self? {
        IORegistryReader.properties(matching: "AppleSmartBattery").first.map(Self.init)
    }

    init(properties: [String: Any]) {
        let nested = properties["BatteryData"] as? [String: Any]
        func number(_ key: String) -> NSNumber? {
            (properties[key] ?? nested?[key]) as? NSNumber
        }
        func positive(_ key: String) -> Int? {
            guard let value = number(key)?.intValue, value > 0 else { return nil }
            return value
        }
        // CurrentCapacity / MaxCapacity can be percentages. Use raw mAh counters.
        design = positive("DesignCapacity")
        full = positive("AppleRawMaxCapacity") ?? positive("NominalChargeCapacity") ?? positive("FullChargeCapacity")
        current = number("AppleRawCurrentCapacity").flatMap { $0.intValue >= 0 ? $0.intValue : nil }
        volts = positive("Voltage").map { Double($0) / 1_000 }
        // Registry discharge current can arrive as an unsigned representation of signed mA.
        if let volts, let current = number("InstantAmperage") ?? number("Amperage") {
            watts = volts * Double(current.int32Value) / 1_000
        } else {
            watts = nil
        }

        if number("IsCharging")?.boolValue == true {
            state = .charging
        } else if number("ExternalConnected")?.boolValue == false {
            state = .discharging
        } else if number("FullyCharged")?.boolValue == true {
            state = .full
        } else if number("ExternalConnected")?.boolValue == true {
            state = .plugged
        } else {
            state = nil
        }

        let estimate: Int?
        switch state {
        case .charging: estimate = positive("AvgTimeToFull")
        case .discharging: estimate = positive("AvgTimeToEmpty") ?? positive("TimeRemaining")
        default: estimate = nil
        }
        // The battery controller reports 0xffff while an estimate is unavailable.
        minutes = estimate.flatMap { $0 < 0xffff ? $0 : nil }
    }
}
