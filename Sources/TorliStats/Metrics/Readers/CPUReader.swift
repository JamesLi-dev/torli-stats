import Foundation
import Darwin

struct CPUTimeBreakdown: Equatable {
    let user: Double
    let system: Double
    let idle: Double

    init?(userTicks: UInt64, systemTicks: UInt64, idleTicks: UInt64) {
        let total = Double(userTicks) + Double(systemTicks) + Double(idleTicks)
        guard total > 0 else { return nil }
        user = Double(userTicks) / total * 100
        system = Double(systemTicks) / total * 100
        idle = Double(idleTicks) / total * 100
    }
}

struct CPUCoreCounts {
    var performance: Int?
    var efficiency: Int?

    // Match the level name instead of assuming a particular core order.
    static let current: Self = {
        var counts = Self()
        for index in 0..<8 {
            let prefix = "hw.perflevel\(index)"
            var name = [CChar](repeating: 0, count: 64)
            var size = name.count
            guard sysctlbyname(prefix + ".name", &name, &size, nil, 0) == 0 else { break }
            var cores: Int32 = 0
            size = MemoryLayout.size(ofValue: cores)
            guard sysctlbyname(prefix + ".physicalcpu", &cores, &size, nil, 0) == 0, cores > 0 else { continue }
            switch String(cString: name) {
            case "Performance": counts.performance = Int(cores)
            case "Efficiency": counts.efficiency = Int(cores)
            default: continue
            }
        }
        return counts
    }()
}

struct CPUSnapshot {
    let total: Double
    let perCore: [Double]
    let isReady: Bool
    var breakdown: CPUTimeBreakdown?
}

struct CPUSampler {
    private static let minimumSampleInterval: TimeInterval = 0.5
    private var previous: [UInt64]?
    private var lastSampleTime: TimeInterval?

    mutating func sample() -> CPUSnapshot {
        var processorCount: natural_t = 0
        var processorInfo: processor_info_array_t?
        var processorInfoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &processorInfo,
            &processorInfoCount
        )

        guard result == KERN_SUCCESS, let processorInfo else {
            return CPUSnapshot(total: 0, perCore: [], isReady: false)
        }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: processorInfo),
                vm_size_t(processorInfoCount) * vm_size_t(MemoryLayout<integer_t>.size)
            )
        }

        let coreCount = Int(processorCount)
        var current = Array(repeating: UInt64(0), count: coreCount * Int(CPU_STATE_MAX))
        for core in 0..<coreCount {
            let offset = core * Int(CPU_STATE_MAX)
            for state in 0..<Int(CPU_STATE_MAX) {
                current[offset + state] = UInt64(processorInfo[offset + state])
            }
        }

        let now = ProcessInfo.processInfo.systemUptime

        // The first sample only establishes a baseline. A processor can also
        // be added/removed while the app is running, so reset in that case.
        guard let previous, previous.count == current.count else {
            self.previous = current
            self.lastSampleTime = now
            return CPUSnapshot(total: 0, perCore: Array(repeating: 0, count: coreCount), isReady: false)
        }

        // Several settings are applied during launch and can request samples
        // back-to-back. A near-zero interval makes startup work look like
        // 100% CPU because almost no idle ticks have elapsed yet.
        guard let lastSampleTime else {
            self.lastSampleTime = now
            self.previous = current
            return CPUSnapshot(total: 0, perCore: Array(repeating: 0, count: coreCount), isReady: false)
        }
        guard now - lastSampleTime >= Self.minimumSampleInterval else {
            return CPUSnapshot(total: 0, perCore: Array(repeating: 0, count: coreCount), isReady: false)
        }

        self.previous = current
        self.lastSampleTime = now

        var perCore: [Double] = []
        perCore.reserveCapacity(coreCount)
        var userTicks: UInt64 = 0
        var systemTicks: UInt64 = 0
        var idleTicks: UInt64 = 0

        for core in 0..<coreCount {
            let offset = core * Int(CPU_STATE_MAX)
            let user = current[offset + Int(CPU_STATE_USER)] - previous[offset + Int(CPU_STATE_USER)]
            let system = current[offset + Int(CPU_STATE_SYSTEM)] - previous[offset + Int(CPU_STATE_SYSTEM)]
            let nice = current[offset + Int(CPU_STATE_NICE)] - previous[offset + Int(CPU_STATE_NICE)]
            let idle = current[offset + Int(CPU_STATE_IDLE)] - previous[offset + Int(CPU_STATE_IDLE)]
            let busy = user + system + nice
            let total = busy + idle
            userTicks += user + nice
            systemTicks += system
            idleTicks += idle
            perCore.append(total > 0 ? min(100, Double(busy) / Double(total) * 100) : 0)
        }

        let busyTicks = userTicks + systemTicks
        let totalTicks = busyTicks + idleTicks
        let overall = totalTicks > 0 ? Double(busyTicks) / Double(totalTicks) * 100 : 0
        return CPUSnapshot(
            total: min(100, max(0, overall)),
            perCore: perCore,
            isReady: true,
            breakdown: CPUTimeBreakdown(userTicks: userTicks, systemTicks: systemTicks, idleTicks: idleTicks)
        )
    }
}
