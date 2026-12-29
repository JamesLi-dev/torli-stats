import Foundation
import TorliStatsShared

struct FanControlResult {
    let success: Bool
    let mode: FanControlMode?
    let reason: String
}

struct FanReading: Equatable, Identifiable {
    let id: Int
    let rpm: Int
    let minimum: Int?
    let maximum: Int?

    init?(_ fields: [String: Int]) {
        guard let index = fields["index"], (0...9).contains(index),
              let speed = fields["rpm"], (0..<20_000).contains(speed) else { return nil }
        id = index
        rpm = speed
        let upper = fields["maximum"].flatMap { (1..<20_000).contains($0) ? $0 : nil }
        maximum = upper
        minimum = fields["minimum"].flatMap { (0...(upper ?? 19_999)).contains($0) ? $0 : nil }
    }
}

struct PrivilegedSensorValues {
    let isHelperReachable: Bool
    let isAvailable: Bool
    let fanReadings: [FanReading]
    let fanRPM: Int?
    let fanMaxRPM: Int?
    let cpuTemperature: Double?
    let gpuTemperature: Double?
    let helperVersion: String?
    let protocolVersion: Int?
    let diagnosticMessage: String?
    let fanReason: String
    let cpuTemperatureReason: String
    let gpuTemperatureReason: String
}

/// Serializes XPC sensor reads off the main thread. The helper can block while
/// opening SMC, so neither its timeout nor its reply handling touches AppKit.
final class SensorClient {
    private var connection: NSXPCConnection?
    private var isReading = false
    private var readID: UInt64 = 0
    private let callbackQueue = DispatchQueue(label: "local.torli.stats.sensor-client", qos: .utility)

    func read(completion: @escaping (PrivilegedSensorValues) -> Void) {
        callbackQueue.async { [weak self] in
            self?.startRead(completion: completion)
        }
    }

    func setFanControl(mode: FanControlMode, completion: @escaping (FanControlResult) -> Void) {
        callbackQueue.async { [weak self] in
            guard let self else { return }
            let connection = self.makeConnection()
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                self.callbackQueue.async {
                    completion(FanControlResult(success: false, mode: nil, reason: "fan.control.connection_failed"))
                }
            } as? SensorServiceProtocol
            guard let proxy else {
                completion(FanControlResult(success: false, mode: nil, reason: "fan.control.connection_failed"))
                return
            }
            proxy.setFanControlMode(NSNumber(value: mode.rawValue)) { values in
                self.callbackQueue.async {
                    completion(FanControlResult(
                        success: (values["success"] as? NSNumber)?.boolValue ?? false,
                        mode: (values["mode"] as? NSNumber).flatMap { FanControlMode(rawValue: $0.intValue) },
                        reason: values["reason"] as? String ?? "fan.control.operation_failed"
                    ))
                }
            }
        }
    }

    private func startRead(completion: @escaping (PrivilegedSensorValues) -> Void) {
        guard !isReading else { return }
        isReading = true
        readID &+= 1
        let currentReadID = readID

        let finish: (PrivilegedSensorValues) -> Void = { [weak self] values in
            guard let self, self.readID == currentReadID, self.isReading else { return }
            self.isReading = false
            if !values.isHelperReachable {
                let staleConnection = self.connection
                self.connection = nil
                staleConnection?.invalidate()
            }
            completion(values)
        }

        // A blocked SMC/XPC request must not prevent later reads forever.
        callbackQueue.asyncAfter(deadline: .now() + 5) {
            finish(Self.unavailableValues)
        }

        let connection = makeConnection()
        let proxy = connection.remoteObjectProxyWithErrorHandler { [weak self] _ in
            self?.callbackQueue.async {
                finish(Self.unavailableValues)
            }
        } as? SensorServiceProtocol

        guard let proxy else {
            finish(Self.unavailableValues)
            return
        }

        proxy.readSensors { [weak self] values in
            guard let self else { return }
            self.callbackQueue.async {
                let sensorValues = PrivilegedSensorValues(
                    isHelperReachable: true,
                    isAvailable: (values["available"] as? NSNumber)?.boolValue ?? false,
                    fanReadings: (values["fanReadings"] as? [[String: Int]] ?? []).compactMap(FanReading.init),
                    fanRPM: (values["fanRPM"] as? NSNumber)?.intValue,
                    fanMaxRPM: (values["fanMaxRPM"] as? NSNumber)?.intValue,
                    cpuTemperature: (values["cpuTemperature"] as? NSNumber)?.doubleValue,
                    gpuTemperature: (values["gpuTemperature"] as? NSNumber)?.doubleValue,
                    helperVersion: values["helperVersion"] as? String,
                    protocolVersion: (values["protocolVersion"] as? NSNumber)?.intValue,
                    diagnosticMessage: Self.localizedMessage(
                        values["diagnosticMessage"] as? String,
                        fallbackKey: "sensor.client.no_diagnostic",
                        argument: (values["diagnosticStatus"] as? NSNumber)?.intValue
                    ),
                    fanReason: Self.localizedMessage(values["fanReason"] as? String, fallbackKey: "sensor.client.no_fan_diagnostic"),
                    cpuTemperatureReason: Self.localizedMessage(values["cpuTemperatureReason"] as? String, fallbackKey: "sensor.client.no_cpu_temperature_diagnostic"),
                    gpuTemperatureReason: Self.localizedMessage(values["gpuTemperatureReason"] as? String, fallbackKey: "sensor.client.no_gpu_temperature_diagnostic")
                )
                finish(sensorValues)
            }
        }
    }

    private static func localizedMessage(_ key: String?, fallbackKey: String, argument: Int? = nil) -> String {
        guard let key else { return StatsL10n.text(fallbackKey) }
        let resolvedKey = legacySensorMessageKeys[key] ?? key
        if resolvedKey == "sensor.smc.open_failed_iokit", let argument {
            return StatsL10n.format(resolvedKey, argument)
        }
        return resolvedKey.hasPrefix("sensor.") ? StatsL10n.text(resolvedKey) : resolvedKey
    }

    // Helpers installed by pre-localization versions returned display text rather
    // than a stable message key. Keep those helpers readable in either app
    // language until users reinstall them.
    private static let legacySensorMessageKeys: [String: String] = [
        "已读取风扇转速。": "sensor.fan.read",
        "已读取 CPU 温度。": "sensor.cpu_temperature.read",
        "已读取 GPU 温度。": "sensor.gpu_temperature.read",
        "未发现可读取的风扇转速。": "sensor.fan.unavailable",
        "未返回 CPU 温度诊断信息。": "sensor.client.no_cpu_temperature_diagnostic",
        "未返回 GPU 温度诊断信息。": "sensor.client.no_gpu_temperature_diagnostic",
        "SMC 传感器当前不可用。": "sensor.smc.unavailable"
    ]

    private func makeConnection() -> NSXPCConnection {
        if let connection { return connection }
        let connection = NSXPCConnection(
            machServiceName: SensorServiceConstants.machServiceName,
            options: .privileged
        )
        connection.remoteObjectInterface = NSXPCInterface(with: SensorServiceProtocol.self)
        connection.invalidationHandler = { [weak self, weak connection] in
            self?.callbackQueue.async { [weak self, weak connection] in
                guard let self, let connection, self.connection === connection else { return }
                self.connection = nil
            }
        }
        connection.interruptionHandler = { [weak self, weak connection] in
            self?.callbackQueue.async { [weak self, weak connection] in
                guard let self, let connection, self.connection === connection else { return }
                self.connection = nil
                connection.invalidate()
            }
        }
        connection.resume()
        self.connection = connection
        return connection
    }

    private static let unavailableValues = PrivilegedSensorValues(
        isHelperReachable: false,
        isAvailable: false,
        fanReadings: [],
        fanRPM: nil,
        fanMaxRPM: nil,
        cpuTemperature: nil,
        gpuTemperature: nil,
        helperVersion: nil,
        protocolVersion: nil,
        diagnosticMessage: StatsL10n.text("sensor.client.connection_unavailable"),
        fanReason: StatsL10n.text("sensor.client.connection_unavailable_short"),
        cpuTemperatureReason: StatsL10n.text("sensor.client.connection_unavailable_short"),
        gpuTemperatureReason: StatsL10n.text("sensor.client.connection_unavailable_short")
    )
}
