import Foundation

struct DiskSnapshot {
    let total: UInt64
    let free: UInt64
    var usage: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }
    var used: UInt64 { total - min(total, free) }
}

enum DiskReader {
    static func formatBytes(_ bytes: UInt64) -> String {
        let gigabytes = Double(bytes) / 1_000_000_000
        if gigabytes >= 1 { return String(format: "%.0f GB", gigabytes) }
        return String(format: "%.0f MB", Double(bytes) / 1_000_000)
    }

    static func snapshot() -> DiskSnapshot? {
        guard let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let total = (attributes[.systemSize] as? NSNumber)?.uint64Value, total > 0,
              let free = (attributes[.systemFreeSize] as? NSNumber)?.uint64Value else { return nil }
        return DiskSnapshot(total: total, free: free)
    }
}
