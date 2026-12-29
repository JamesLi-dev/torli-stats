import CNVMeSMART
import Foundation
import IOKit

struct DiskHealth {
    let percentageUsed: Int
    let writtenUnits: UInt64
    let kelvin: Int

    var remainingLife: Int { max(0, 100 - percentageUsed) }
    var temperature: Int? { (1..<65535).contains(kelvin) ? kelvin - 273 : nil }
    // NVMe reports thousands of 512-byte units. A zero counter can mean unsupported.
    var writtenBytes: Double? { writtenUnits > 0 ? Double(writtenUnits) * 512_000 : nil }
}

struct DiskIOCounters {
    let read: UInt64
    let written: UInt64
    let time: TimeInterval

    func rates(since previous: Self) -> (read: Double, write: Double)? {
        let elapsed = time - previous.time
        guard elapsed > 0, read >= previous.read, written >= previous.written else { return nil }
        return (Double(read - previous.read) / elapsed, Double(written - previous.written) / elapsed)
    }
}

final class DiskDetailsReader {
    private let driver: io_registry_entry_t
    private init(driver: io_registry_entry_t) { self.driver = driver }
    deinit { IOObjectRelease(driver) }

    // Follow the home volume through APFS to its physical driver. Do not add up
    // unrelated external disks or assume the startup drive is always disk0.
    static func open() async -> DiskDetailsReader? {
        var fs = statfs()
        guard statfs(NSHomeDirectory(), &fs) == 0 else { return nil }
        let device = withUnsafeBytes(of: fs.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard device.hasPrefix("/dev/"),
              let match = IOBSDNameMatching(kIOMainPortDefault, 0, String(device.dropFirst(5))) else { return nil }
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, match)
        while entry != 0 {
            if IOObjectConformsTo(entry, "IOBlockStorageDriver") != 0 {
                return DiskDetailsReader(driver: entry)
            }
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            guard status == KERN_SUCCESS else { return nil }
            entry = parent
        }
        return nil
    }

    func counters() async -> DiskIOCounters? {
        guard let stats = IORegistryEntryCreateCFProperty(driver, "Statistics" as CFString, nil, 0)?
            .takeRetainedValue() as? [String: NSNumber],
              let read = stats["Bytes (Read)"], let written = stats["Bytes (Write)"] else { return nil }
        return DiskIOCounters(read: read.uint64Value, written: written.uint64Value,
                              time: ProcessInfo.processInfo.systemUptime)
    }

    func health() async -> DiskHealth? {
        var device: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(driver, kIOServicePlane, &device) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(device) }
        var health = TorliDiskHealth()
        guard IORegistryEntryCreateCFProperty(device, "NVMe SMART Capable" as CFString, nil, 0)?
            .takeRetainedValue() as? Bool == true, TorliReadNVMeHealth(device, &health) else { return nil }
        guard health.percentageUsed != 0 || health.kelvin != 0 || health.writtenUnits != 0 else { return nil }
        return DiskHealth(percentageUsed: Int(health.percentageUsed), writtenUnits: health.writtenUnits,
                          kelvin: Int(health.kelvin))
    }

    static func trashBytes(in folder: URL? = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first) async -> UInt64? {
        guard let folder else { return nil }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        var failed = false
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
            errorHandler: { _, _ in failed = true; return false }) else { return nil }
        var bytes: UInt64 = 0
        while let url = files.nextObject() as? URL {
            guard !Task.isCancelled, let values = try? url.resourceValues(forKeys: keys) else { return nil }
            if values.isRegularFile == true, let size = values.fileSize, size > 0 { bytes += UInt64(size) }
        }
        return failed ? nil : bytes
    }
}
