import Foundation
import IOKit
import TorliStatsShared

final class SensorService: NSObject, SensorServiceProtocol {
    private let queue = DispatchQueue(label: "local.torli.stats.sensor-service")
    /// The connection that put the fans into a manual mode. Only that
    /// client's disconnect restores automatic control, so an unrelated
    /// connection closing cannot undo the user's choice.
    private var manualFanControlOwner: ObjectIdentifier?

    func readSensors(withReply reply: @escaping (NSDictionary) -> Void) {
        queue.async { reply(SMCReader.snapshot()) }
    }

    func setFanControlMode(_ mode: NSNumber, withReply reply: @escaping (NSDictionary) -> Void) {
        let caller = NSXPCConnection.current().map(ObjectIdentifier.init)
        queue.async {
            guard let requestedMode = FanControlMode(rawValue: mode.intValue) else {
                reply(["success": false, "reason": "fan.control.invalid_mode"])
                return
            }
            let result = SMCReader.setFanControlMode(requestedMode)
            let succeeded = result["success"] as? Bool ?? false
            if succeeded {
                self.manualFanControlOwner = requestedMode == .automatic ? nil : caller
            }
            reply(result)
        }
    }

    func restoreAutomaticFanControlAfterDisconnect(_ connection: ObjectIdentifier) {
        queue.async {
            guard self.manualFanControlOwner == connection else { return }
            _ = SMCReader.setFanControlMode(.automatic)
            self.manualFanControlOwner = nil
        }
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let service = SensorService()

    /// Read on every connection so reinstalling the helper (which rewrites
    /// the file) takes effect without relying on cached state.
    private func clientRequirement() -> String? {
        let path = SensorServiceConstants.clientRequirementPath
        // Only trust a file that cannot have been planted by a normal user.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              (attributes[.ownerAccountID] as? NSNumber)?.intValue == 0,
              let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue,
              permissions & 0o022 == 0,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        let requirement = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return requirement.isEmpty ? nil : requirement
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Fail closed: without a recorded requirement (e.g. a helper installed
        // by an older version) no client may talk to this root process.
        // Reinstalling the helper from the app writes the requirement.
        guard let requirement = clientRequirement() else { return false }
        // The kernel-verified audit token of the peer is checked against the
        // requirement for every message, which also defeats PID reuse.
        connection.setCodeSigningRequirement(requirement)

        connection.exportedInterface = NSXPCInterface(with: SensorServiceProtocol.self)
        connection.exportedObject = service
        let identifier = ObjectIdentifier(connection)
        connection.invalidationHandler = { [weak self] in
            self?.service.restoreAutomaticFanControlAfterDisconnect(identifier)
        }
        connection.interruptionHandler = { [weak self] in
            self?.service.restoreAutomaticFanControlAfterDisconnect(identifier)
        }
        connection.resume()
        return true
    }
}

private enum SMCReader {
    // SMC key names are not a public API and differ between Apple Silicon
    // generations. We use the known keys as a fallback, but also enumerate
    // the keys exposed by the current machine instead of assuming that an M1
    // key layout is valid on every model.
    private static let fallbackCPUKeys = [
        "Tp01", "Tp02", "Tp04", "Tp05", "Tp06", "Tp08", "Tp09", "Tp0A", "Tp0D", "Tp0P", "Tp0T", "Tp0Y",
        "Tp20", "Tp21", "Tp24", "Tp25", "Tp28", "Tp2A", "Tp2D", "Tp2P", "Tp2Y", "Te00", "Te01",
        "TCMb", "TCMz", "TCDX", "TC0P", "TC0D"
    ]
    private static let fallbackGPUKeys = [
        "Tg04", "Tg05", "Tg0C", "Tg0D", "Tg0K", "Tg0L", "Tg0S", "Tg0T", "Tg0a", "Tg0i", "Tg0j",
        "Tg0q", "Tg0r", "Tg0y", "Tg0z", "Tg4a", "Tg7a", "Tg12", "Tg15", "Tg20", "Tg23", "Tg28",
        "Tg31", "Tg0P", "Tg0f", "TG0P", "TG0D", "TG0T", "TG1D", "TGDD"
    ]
    // Apple Silicon exposes different numbers of cluster sensors on
    // different generations. Keep these known four-character keys as a
    // fallback even when key enumeration is unavailable.
    private static let appleSiliconCPUKeys = (1...16).map { String(format: "Tp%02d", $0) }

    private static let smc = SMCConnection()
    private static var lastFanRPM: Int?
    private static var lastFanMaximumRPM: Int?
    private static var lastCPUTemperature: Double?
    private static var lastGPUTemperature: Double?

    static func snapshot() -> NSDictionary {
        guard smc.open() else {
            return [
                "available": false,
                "helperVersion": SensorServiceConstants.helperVersion,
                "protocolVersion": SensorServiceConstants.protocolVersion,
                "smcAvailable": false,
                "diagnosticMessage": smc.openFailureDescription ?? "sensor.smc.open_failed",
                "diagnosticStatus": smc.openFailureStatus as Any,
                "fanReason": "sensor.smc.unavailable",
                "cpuTemperatureReason": "sensor.smc.unavailable",
                "gpuTemperatureReason": "sensor.smc.unavailable"
            ]
        }

        let discovered = smc.discoverKeys()
        let cpuKeys = unique(fallbackCPUKeys + appleSiliconCPUKeys + discovered.filter {
            $0.hasPrefix("Tp") || $0.hasPrefix("Te") || $0.hasPrefix("TC")
        })
        let gpuKeys = unique(fallbackGPUKeys + discovered.filter { $0.hasPrefix("Tg") || $0.hasPrefix("TG") })
        // Do not depend on discoverKeys() for fans. Some Apple Silicon
        // versions expose the keys through the endpoint but do not return
        // them from the key index query.
        // SMC keys are exactly four characters, so fan indexes are encoded
        // as F0Ac...F9Ac (there is no valid five-character F10Ac key).
        let knownFanKeys = (0...9).map { "F\($0)Ac" }
        let fanKeys = unique(knownFanKeys + discovered.filter {
            $0.count == 4 && $0.first == "F" && $0.hasSuffix("Ac")
        })

        var result: [String: Any] = [
            "available": true,
            "helperVersion": SensorServiceConstants.helperVersion,
            "protocolVersion": SensorServiceConstants.protocolVersion,
            "smcAvailable": true
        ]

        // Zero is a valid reading: a MacBook fan can be stopped. Only an
        // absent/unreadable key should be treated as missing.
        var details: [[String: Int]] = []
        let fanReadings = fanKeys.compactMap { key -> (current: Double, maximum: Double?)? in
            guard let current = smc.readNumber(key), current >= 0, current < 20_000 else { return nil }
            let maximumKey = String(key.dropLast(2)) + "Mx"
            let maximum = smc.readNumber(maximumKey).flatMap { value in
                value > 0 && value < 20_000 ? value : nil
            }
            if let index = Int(key.dropFirst().prefix(1)) {
                var detail = ["index": index, "rpm": Int(current.rounded())]
                detail["maximum"] = maximum.map { Int($0.rounded()) }
                if let minimum = smc.readNumber(String(key.dropLast(2)) + "Mn"),
                   minimum >= 0, minimum <= (maximum ?? 19_999) {
                    detail["minimum"] = Int(minimum.rounded())
                }
                details.append(detail)
            }
            return (current, maximum)
        }
        // Additive metadata for protocol 5. Keep the existing aggregate fields for older clients.
        result["fanReadings"] = details
        if let reading = fanReadings.max(by: { $0.current < $1.current }) {
            lastFanRPM = Int(reading.current.rounded())
            // Multiple fans can have different limits. The dashboard reports
            // the highest current RPM, so use that same fan's limit for the
            // progress bar rather than combining unrelated fans.
            lastFanMaximumRPM = reading.maximum.map { Int($0.rounded()) }
            result["fanReason"] = "sensor.fan.read"
        } else {
            result["fanReason"] = "sensor.fan.unavailable"
        }

        // Ignore implausibly low values. Those are usually non-temperature /
        // status keys that happen to use a temperature-looking SMC data type.
        let cpuReadings = cpuKeys.compactMap { key -> (String, Double)? in
            guard let value = smc.readNumber(key), value >= 10, value <= 125 else { return nil }
            return (key, value)
        }
        // The dashboard presents a representative CPU temperature, not a
        // hotspot. TCMz is often the die hotspot and can be materially higher
        // than the temperature users see in mainstream monitoring tools. Use
        // TCMb when it is exposed; it is the steadier CPU-average reading.
        let preferredCPUKeys = ["TCMb", "TCDX", "TC0P", "TCMz"]
        if let temperature = preferredCPUKeys.compactMap({ key in
            cpuReadings.first(where: { $0.0 == key })?.1
        }).first {
            lastCPUTemperature = temperature
        } else {
            // On Apple Silicon, no single CPU-package key is guaranteed to be
            // available. A cluster median is representative without allowing
            // one hot core to make the dashboard appear hotter than the CPU as
            // a whole. Use all recognized CPU candidates only as a last resort.
            let clusterReadings = cpuReadings.filter { isAppleSiliconCPUKey($0.0) }
            let temperature = median(clusterReadings.map { $0.1 })
                ?? median(cpuReadings.map { $0.1 })
            if let temperature { lastCPUTemperature = temperature }
        }
        result["cpuTemperatureReason"] = lastCPUTemperature == nil
            ? "sensor.cpu_temperature.unavailable"
            : "sensor.cpu_temperature.read"

        let gpuReadings = gpuKeys.compactMap { key -> (String, Double)? in
            guard let value = smc.readNumber(key), value >= 10, value <= 125 else { return nil }
            return (key, value)
        }
        // GPU keys describe different GPU regions. Use the hottest valid
        // region, matching the thermal hotspot shown by most monitoring
        // utilities rather than a cool-region median.
        if let temperature = gpuReadings.map({ $0.1 }).max() {
            lastGPUTemperature = temperature
        }
        result["gpuTemperatureReason"] = lastGPUTemperature == nil
            ? "sensor.gpu_temperature.unavailable"
            : "sensor.gpu_temperature.read"

        if let lastFanRPM { result["fanRPM"] = NSNumber(value: lastFanRPM) }
        if let lastFanMaximumRPM { result["fanMaxRPM"] = NSNumber(value: lastFanMaximumRPM) }
        if let lastCPUTemperature { result["cpuTemperature"] = NSNumber(value: lastCPUTemperature) }
        if let lastGPUTemperature { result["gpuTemperature"] = NSNumber(value: lastGPUTemperature) }
        return result as NSDictionary
    }

    /// Fan control deliberately accepts only the fixed, user-visible modes in
    /// `FanControlMode`; it never forwards arbitrary SMC keys or RPM values.
    static func setFanControlMode(_ mode: FanControlMode) -> NSDictionary {
        guard smc.open() else {
            return ["success": false, "reason": "fan.control.smc_unavailable"]
        }

        let discovered = smc.discoverKeys()
        let actualKeys = unique((0...9).map { "F\($0)Ac" } + discovered.filter {
            $0.count == 4 && $0.first == "F" && $0.hasSuffix("Ac")
        })
        let fans = actualKeys.compactMap { key -> (index: String, minimum: Double, maximum: Double)? in
            let index = String(key.dropFirst().prefix(1))
            guard let minimum = smc.readNumber("F\(index)Mn"),
                  let maximum = smc.readNumber("F\(index)Mx"),
                  minimum >= 0, maximum >= minimum, maximum < 20_000 else {
                return nil
            }
            return (index, minimum, maximum)
        }
        guard !fans.isEmpty else {
            return ["success": false, "reason": "fan.control.unavailable"]
        }

        if mode == .automatic {
            let restored = fans.allSatisfy { smc.writeNumber("F\($0.index)Md", value: 0) }
            // Ftst is not present on every Apple Silicon generation. Clearing
            // it when available returns thermalmonitord to normal ownership.
            _ = smc.writeNumber("Ftst", value: 0)
            return [
                "success": restored,
                "mode": NSNumber(value: FanControlMode.automatic.rawValue),
                "reason": restored ? "fan.control.automatic" : "fan.control.restore_failed"
            ]
        }

        // Some Apple Silicon firmware accepts direct mode writes while others
        // require Ftst before thermalmonitord yields control. Try the direct
        // path first, then one guarded unlock attempt.
        var usedTestMode = false
        for fan in fans {
            if smc.writeNumber("F\(fan.index)Md", value: 1) { continue }
            if !usedTestMode {
                guard smc.writeNumber("Ftst", value: 1) else {
                    restoreAutomatic(fans)
                    return ["success": false, "reason": "fan.control.mode_failed"]
                }
                usedTestMode = true
            }
            guard smc.writeNumber("F\(fan.index)Md", value: 1) else {
                restoreAutomatic(fans)
                return ["success": false, "reason": "fan.control.mode_failed"]
            }
        }

        for fan in fans {
            guard let target = mode.targetRPM(minimum: fan.minimum, maximum: fan.maximum),
                  smc.writeNumber("F\(fan.index)Tg", value: target) else {
                restoreAutomatic(fans)
                return ["success": false, "reason": "fan.control.target_failed"]
            }
        }

        return [
            "success": true,
            "mode": NSNumber(value: mode.rawValue),
            "reason": "fan.control.applied"
        ]
    }

    private static func restoreAutomatic(_ fans: [(index: String, minimum: Double, maximum: Double)]) {
        for fan in fans { _ = smc.writeNumber("F\(fan.index)Md", value: 0) }
        _ = smc.writeNumber("Ftst", value: 0)
    }

    private static func unique(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    private static func isAppleSiliconCPUKey(_ key: String) -> Bool {
        guard key.count == 4, key.hasPrefix("Tp") else { return false }
        return key.dropFirst(2).allSatisfy { $0.isNumber }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}

private final class SMCConnection {
    private var connection: io_connect_t = 0
    private var isOpen = false
    private(set) var openFailureDescription: String?
    private(set) var openFailureStatus: Int?
    private var keyInfoCache: [String: (type: UInt32, size: UInt32)?] = [:]
    private var discoveredKeysCache: [String]?

    func open() -> Bool {
        if isOpen { return true }
        var didFindService = false
        var lastStatus: kern_return_t?
        for serviceName in ["AppleSMC", "AppleSMCKeysEndpoint"] {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(serviceName))
            guard service != 0 else { continue }
            didFindService = true
            let status = IOServiceOpen(service, mach_task_self_, 0, &connection)
            IOObjectRelease(service)
            if status == kIOReturnSuccess {
                isOpen = true
                openFailureDescription = nil
                openFailureStatus = nil
                return true
            }
            lastStatus = status
        }
        if !didFindService {
            openFailureDescription = "sensor.smc.service_not_found"
            openFailureStatus = nil
        } else if let lastStatus {
            openFailureDescription = "sensor.smc.open_failed_iokit"
            openFailureStatus = Int(lastStatus)
        } else {
            openFailureDescription = "sensor.smc.open_failed"
            openFailureStatus = nil
        }
        return false
    }

    deinit {
        if isOpen { IOServiceClose(connection) }
    }

    func discoverKeys() -> [String] {
        if let discoveredKeysCache { return discoveredKeysCache }
        guard isOpen else { return [] }

        var countInput = SMCKeyData()
        var countOutput = SMCKeyData()
        countInput.data8 = 4 // kSMCGetKeyCount
        var outputSize = MemoryLayout<SMCKeyData>.size
        let countStatus = IOConnectCallStructMethod(
            connection,
            2,
            &countInput,
            MemoryLayout<SMCKeyData>.size,
            &countOutput,
            &outputSize
        )
        guard countStatus == kIOReturnSuccess, countOutput.data32 > 0, countOutput.data32 < 4096 else {
            discoveredKeysCache = []
            return []
        }

        var keys: [String] = []
        for index in 0..<countOutput.data32 {
            var input = SMCKeyData()
            var output = SMCKeyData()
            input.data32 = index
            input.data8 = 8 // kSMCGetKeyFromIndex
            var size = MemoryLayout<SMCKeyData>.size
            guard IOConnectCallStructMethod(
                connection,
                2,
                &input,
                MemoryLayout<SMCKeyData>.size,
                &output,
                &size
            ) == kIOReturnSuccess else { continue }
            let key = fourCharString(output.key)
            if key.count == 4 { keys.append(key) }
        }
        discoveredKeysCache = keys
        return keys
    }

    func readNumber(_ key: String) -> Double? {
        guard isOpen, let info = keyInfo(key) else { return nil }
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.data8 = 5
        input.keyInfo.dataSize = info.size
        input.keyInfo.dataType = info.type

        var outputSize = MemoryLayout<SMCKeyData>.size
        let status = IOConnectCallStructMethod(
            connection,
            2,
            &input,
            MemoryLayout<SMCKeyData>.size,
            &output,
            &outputSize
        )
        guard status == kIOReturnSuccess else { return nil }
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(info.size))) }
        return decode(type: info.type, bytes: bytes)
    }

    /// Encodes only the SMC numeric representations used by fan mode and
    /// target keys. Unsupported key formats are rejected rather than guessed.
    func writeNumber(_ key: String, value: Double) -> Bool {
        guard isOpen, value.isFinite, let info = keyInfo(key),
              let bytes = encoded(value: value, type: info.type, size: Int(info.size)) else {
            return false
        }

        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.data8 = 6 // kSMCWriteKey
        input.keyInfo.dataSize = info.size
        input.keyInfo.dataType = info.type
        withUnsafeMutableBytes(of: &input.bytes) { destination in
            destination.prefix(bytes.count).copyBytes(from: bytes)
        }

        var outputSize = MemoryLayout<SMCKeyData>.size
        return IOConnectCallStructMethod(
            connection,
            2,
            &input,
            MemoryLayout<SMCKeyData>.size,
            &output,
            &outputSize
        ) == kIOReturnSuccess
    }

    private func keyInfo(_ key: String) -> (type: UInt32, size: UInt32)? {
        if let cached = keyInfoCache[key] { return cached }

        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.data8 = 9
        var outputSize = MemoryLayout<SMCKeyData>.size
        let status = IOConnectCallStructMethod(
            connection,
            2,
            &input,
            MemoryLayout<SMCKeyData>.size,
            &output,
            &outputSize
        )
        guard status == kIOReturnSuccess, output.keyInfo.dataSize > 0 else {
            keyInfoCache[key] = nil
            return nil
        }
        let info = (output.keyInfo.dataType, output.keyInfo.dataSize)
        keyInfoCache[key] = info
        return info
    }

    private func encoded(value: Double, type: UInt32, size: Int) -> [UInt8]? {
        guard size > 0 else { return nil }
        switch fourCharString(type) {
        case "fpe2":
            let raw = Int((value * 4).rounded())
            guard (0...Int(UInt16.max)).contains(raw), size >= 2 else { return nil }
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        case "flt ":
            guard size >= 4 else { return nil }
            let raw = Float(value).bitPattern
            return [UInt8(raw & 0xff), UInt8((raw >> 8) & 0xff), UInt8((raw >> 16) & 0xff), UInt8((raw >> 24) & 0xff)]
        case "ui8 ":
            let raw = Int(value.rounded())
            guard (0...Int(UInt8.max)).contains(raw) else { return nil }
            return [UInt8(raw)]
        case "ui16":
            let raw = Int(value.rounded())
            guard (0...Int(UInt16.max)).contains(raw), size >= 2 else { return nil }
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        default:
            return nil
        }
    }

    private func decode(type: UInt32, bytes: [UInt8]) -> Double? {
        switch fourCharString(type) {
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            return Double(Int8(bitPattern: bytes[0])) + Double(bytes[1]) / 256
        case "sp87":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(Int(bytes[0]) << 8 | Int(bytes[1]))) / 128
        case "sp5a":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(Int(bytes[0]) << 8 | Int(bytes[1]))) / 1024
        case "fp88":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(Int(bytes[0]) << 8 | Int(bytes[1]))) / 256
        case "fp79":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(Int(bytes[0]) << 8 | Int(bytes[1]))) / 512
        case "fpe4":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 16
        case "ui8 ":
            guard let byte = bytes.first else { return nil }
            return Double(byte)
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            let value = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
            return Double(value)
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            // SMC's Apple Silicon `flt ` payload is little-endian. Decoding
            // it as big-endian turns normal fan speeds into tiny floats that
            // round to 0 RPM and makes temperatures disappear as outliers.
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8
                | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        default:
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        }
    }

    private func fourCharCode(_ value: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in value.utf8.prefix(4) { result = result << 8 | UInt32(byte) }
        for _ in value.utf8.count..<4 { result = result << 8 | 0x20 }
        return result
    }

    private func fourCharString(_ value: UInt32) -> String {
        let bytes = [
            UInt8((value >> 24) & 0xff), UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff), UInt8(value & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}

private struct SMCKeyData {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
        (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
         0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

let listener = NSXPCListener(machServiceName: SensorServiceConstants.machServiceName)
let delegate = ListenerDelegate()
listener.delegate = delegate
listener.resume()
RunLoop.current.run()
