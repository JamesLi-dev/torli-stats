import Foundation

struct GPUDetails {
    let device: Double?
    let renderer: Double?
    let tiler: Double?
    let allocated: UInt64?
    let inUse: UInt64?

    init?(statistics: [String: Any]) {
        func percent(_ key: String) -> Double? {
            guard let value = (statistics[key] as? NSNumber)?.doubleValue,
                  (0...100).contains(value) else { return nil }
            return value
        }
        func bytes(_ key: String) -> UInt64? {
            guard let value = statistics[key] as? NSNumber, value.int64Value >= 0 else { return nil }
            return value.uint64Value
        }
        device = percent("Device Utilization %")
        renderer = percent("Renderer Utilization %")
        tiler = percent("Tiler Utilization %")
        allocated = bytes("Alloc system memory")
        inUse = bytes("In use system memory")
        guard device != nil || renderer != nil || tiler != nil || allocated != nil || inUse != nil else { return nil }
    }
}

enum GPUReader {
    static func details() async -> GPUDetails? {
        // Keep all five counters from a single accelerator, even with multiple GPUs.
        IORegistryReader.properties(matching: "IOAccelerator")
            .compactMap { $0["PerformanceStatistics"] as? [String: Any] }
            .compactMap(GPUDetails.init)
            .max { ($0.device ?? $0.renderer ?? 0) < ($1.device ?? $1.renderer ?? 0) }
    }

    static func usage() -> Double? {
        utilization(IORegistryReader.properties(matching: "IOAccelerator", recursive: true, property: "PerformanceStatistics"))
    }

    static func utilization(_ entries: [[String: Any]]) -> Double? {
        let statistics = entries.compactMap { $0["PerformanceStatistics"] as? [String: Any] }
        let renderer = statistics.compactMap { ($0["Renderer Utilization %"] as? NSNumber)?.doubleValue }.filter(\.isFinite)
        let device = statistics.compactMap { ($0["Device Utilization %"] as? NSNumber)?.doubleValue }.filter(\.isFinite)
        let values = renderer.isEmpty ? device : renderer
        guard !values.isEmpty else { return nil }
        return min(100, max(0, values.reduce(0, +) / Double(values.count)))
    }
}
