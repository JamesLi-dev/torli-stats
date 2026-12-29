import Foundation
import Darwin

enum MemoryPressureLevel {
    case normal
    case warning
    case critical
    case unknown
}

/// VM estimate of physical memory usage. App memory excludes file-backed caches,
/// and compressor pages represent physical storage rather than logical size.
struct MemoryBreakdown: Equatable {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let cachedFiles: UInt64

    init(stats: vm_statistics64, pageSize: UInt64) {
        // Exclude reclaimable pages from App Memory. The VM counters can briefly overlap.
        let anonymous = UInt64(stats.internal_page_count)
        app = (anonymous - min(anonymous, UInt64(stats.purgeable_count))) * pageSize
        wired = UInt64(stats.wire_count) * pageSize
        compressed = UInt64(stats.compressor_page_count) * pageSize
        // Reclaimable file-backed and purgeable pages are outside the used total.
        cachedFiles = (UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)) * pageSize
    }

    var used: UInt64 { app + wired + compressed }
}

struct MemorySnapshot {
    let breakdown: MemoryBreakdown?
    let percentage: Double
    let used: String
    let total: String
    let pressure: MemoryPressureLevel
}

enum MemoryReader {
    static func swapUsed() async -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout.size(ofValue: usage)
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return usage.xsu_used
    }

    static func snapshot() -> MemorySnapshot {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }

        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let pressure = memoryPressureLevel()
        guard result == KERN_SUCCESS, totalBytes > 0 else {
            return MemorySnapshot(
                breakdown: nil,
                percentage: 0,
                used: "—",
                total: format(totalBytes),
                pressure: pressure
            )
        }

        let breakdown = MemoryBreakdown(stats: stats, pageSize: UInt64(vm_page_size))
        let usedBytes = min(totalBytes, breakdown.used)
        return MemorySnapshot(
            breakdown: breakdown,
            percentage: min(100, max(0, Double(usedBytes) / Double(totalBytes) * 100)),
            used: format(usedBytes),
            total: format(totalBytes),
            pressure: pressure
        )
    }

    private static func memoryPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .unknown
        }
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4, 8: return .critical
        default: return .unknown
        }
    }

    private static func format(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}
