import SwiftUI
import TorliStatsShared

private func memorySize(_ bytes: UInt64) -> String {
    String(format: "%.2f GB", Double(bytes) / 1_073_741_824)
}

private func utilization(_ value: Double) -> String {
    String(format: "%.1f%%", value)
}

private extension View {
    func sampleWhileOpen(paused: Bool, interval: Duration, sample: @escaping @MainActor () async -> Void) -> some View {
        task(id: paused) {
            guard !paused else { return }
            while !Task.isCancelled {
                await sample()
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }
}

private struct ResourceDetailRow: View {
    let key: String
    let value: String?
    var hint: String? = nil
    var index: Int?

    var body: some View {
        HStack(spacing: MetricBubbleStyle.spacing) {
            Text(index.map { StatsL10n.format(key, $0) } ?? StatsL10n.text(key))
                .font(MetricBubbleStyle.labelFont)
                .foregroundStyle(.primary.opacity(0.68))
                .frame(width: Self.labelWidth, alignment: .leading)
            Text(value ?? "—")
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.78)
        .frame(height: MetricBubbleStyle.rowHeight)
        .help(hint.map(StatsL10n.text) ?? value ?? StatsL10n.text("details.unavailable"))
    }

    private static var labelWidth: CGFloat {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? 52 : 96
    }

    static var bubbleWidth: CGFloat { labelWidth + 96 }
}

struct MemoryDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let breakdown: MemoryBreakdown?
    let paused: Bool
    @State private var swap: UInt64?

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: 5, width: ResourceDetailRow.bubbleWidth) {
            VStack(spacing: 0) {
                ResourceDetailRow(key: "memory.app", value: breakdown.map { memorySize($0.app) })
                ResourceDetailRow(key: "memory.wired", value: breakdown.map { memorySize($0.wired) })
                ResourceDetailRow(key: "memory.compressed", value: breakdown.map { memorySize($0.compressed) })
                ResourceDetailRow(key: "memory.swap", value: swap.map(memorySize))
                ResourceDetailRow(key: "memory.cached", value: breakdown.map { memorySize($0.cachedFiles) })
            }
        }
        .sampleWhileOpen(paused: paused, interval: .seconds(3)) {
            swap = await MemoryReader.swapUsed()
        }
    }
}

struct DiskDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let paused: Bool
    @State private var health: DiskHealth?
    @State private var trash: UInt64?
    @State private var rates: (read: Double, write: Double)?

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: 6, width: ResourceDetailRow.bubbleWidth) {
            VStack(spacing: 0) {
                ResourceDetailRow(key: "disk.trash", value: trash.map { Self.size(Double($0)) },
                                  hint: trash == nil ? "disk.trash_unavailable" : nil)
                ResourceDetailRow(key: "disk.read", value: rates.map { Self.speed($0.read) })
                ResourceDetailRow(key: "disk.write", value: rates.map { Self.speed($0.write) })
                ResourceDetailRow(key: "disk.health", value: health.map { "\($0.remainingLife)%" },
                                  hint: health == nil ? nil : "disk.health_help")
                ResourceDetailRow(key: "disk.written", value: health?.writtenBytes.map(Self.size))
                ResourceDetailRow(key: "disk.temperature", value: health?.temperature.map { "\($0) °C" })
            }
        }
        .task { trash = await DiskDetailsReader.trashBytes() }
        .task(id: paused) {
            rates = nil
            guard let reader = await DiskDetailsReader.open(), !Task.isCancelled else { return }
            var previous: DiskIOCounters?
            var nextHealthCheck = ContinuousClock.now
            repeat {
                if ContinuousClock.now >= nextHealthCheck {
                    let sample = await reader.health()
                    guard !Task.isCancelled else { return }
                    health = sample
                    nextHealthCheck = .now + .seconds(30)
                }
                guard !paused else { return }
                let next = await reader.counters()
                guard !Task.isCancelled else { return }
                rates = previous.flatMap { next?.rates(since: $0) }
                previous = next
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            } while !Task.isCancelled
        }
    }

    static func speed(_ bytes: Double) -> String {
        if bytes == 0 { return "0 KB/s" }
        if bytes < 1_000 { return "<1 KB/s" }
        return size(bytes) + "/s"
    }

    static func size(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var amount = bytes
        var index = 0
        while amount >= 1_000 && index < units.count - 1 {
            amount /= 1_000
            index += 1
        }
        return String(format: amount < 10 && index > 0 ? "%.1f " : "%.0f ", amount) + units[index]
    }
}

struct CPUDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let chip: String
    let load: CPUTimeBreakdown?
    let cores: CPUCoreCounts

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: 6, width: ResourceDetailRow.bubbleWidth + 40) {
            VStack(spacing: 0) {
                ResourceDetailRow(key: "cpu.chip", value: chip)
                ResourceDetailRow(key: "cpu.performance", value: cores.performance.map { StatsL10n.format("dashboard.cpu_cores", $0) })
                ResourceDetailRow(key: "cpu.efficiency", value: cores.efficiency.map { StatsL10n.format("dashboard.cpu_cores", $0) })
                ResourceDetailRow(key: "cpu.user", value: load.map { utilization($0.user) })
                ResourceDetailRow(key: "cpu.system", value: load.map { utilization($0.system) })
                ResourceDetailRow(key: "cpu.idle", value: load.map { utilization($0.idle) })
            }
        }
    }
}

struct GPUDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let paused: Bool
    @State private var sample: GPUDetails?

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: 5, width: ResourceDetailRow.bubbleWidth + 8) {
            VStack(spacing: 0) {
                ResourceDetailRow(key: "gpu.device", value: sample?.device.map(utilization))
                ResourceDetailRow(key: "gpu.renderer", value: sample?.renderer.map(utilization))
                ResourceDetailRow(key: "gpu.tiler", value: sample?.tiler.map(utilization))
                ResourceDetailRow(key: "gpu.allocated", value: sample?.allocated.map(memorySize))
                ResourceDetailRow(key: "gpu.in_use", value: sample?.inUse.map(memorySize))
            }
        }
        .sampleWhileOpen(paused: paused, interval: .seconds(2)) {
            sample = await GPUReader.details()
        }
    }
}

struct FanDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let fans: [FanReading]
    let rpm: Int?
    let maximum: Int?
    let mode: FanControlMode
    let thermal: SystemThermalState

    private var modeKey: String {
        switch mode {
        case .automatic: return "fan.control.automatic"
        case .cooling, .coolingWarm, .coolingHot: return "fan.control.cooling"
        case .maximumCooling: return "fan.control.maximum_cooling"
        }
    }

    private var thermalKey: String {
        switch thermal {
        case .nominal: return "fan.thermal.normal"
        case .fair: return "fan.thermal.fair"
        case .serious: return "fan.thermal.serious"
        case .critical: return "fan.thermal.critical"
        }
    }

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: 2 + 2 * max(1, fans.count),
                     width: ResourceDetailRow.bubbleWidth + 54) {
            VStack(spacing: 0) {
                if fans.isEmpty {
                    ResourceDetailRow(key: "fan.current", value: rpm.map { "\($0) RPM" }, hint: "fan.legacy_help")
                    ResourceDetailRow(key: "fan.maximum", value: maximum.map { "\($0) RPM" })
                } else {
                    ForEach(fans) { fan in
                        ResourceDetailRow(key: "fan.number", value: "\(fan.rpm) RPM", index: fan.id + 1)
                        ResourceDetailRow(key: "fan.range", value: fan.rangeText)
                    }
                }
                ResourceDetailRow(key: "fan.mode", value: StatsL10n.text(modeKey))
                ResourceDetailRow(key: "fan.thermal", value: StatsL10n.text(thermalKey))
            }
        }
    }
}

private extension FanReading {
    var rangeText: String? {
        guard minimum != nil || maximum != nil else { return nil }
        return "\(minimum.map(String.init) ?? "—") – \(maximum.map(String.init) ?? "—") RPM"
    }
}

struct PowerDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let paused: Bool
    @State private var sample: PowerDetails?

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: sample?.minutes == nil ? 6 : 7,
                     width: ResourceDetailRow.bubbleWidth + 30) {
            VStack(spacing: 0) {
                ResourceDetailRow(key: "power.design", value: sample?.design.map { "\($0) mAh" })
                ResourceDetailRow(key: "power.full", value: sample?.full.map { "\($0) mAh" })
                ResourceDetailRow(key: "power.current", value: sample?.current.map { "\($0) mAh" })
                ResourceDetailRow(key: "power.voltage", value: sample?.volts.map { String(format: "%.2f V", $0) })
                ResourceDetailRow(key: "power.watts", value: sample?.watts.map { String(format: "%.1f W", $0) },
                                  hint: "power.watts_help")
                ResourceDetailRow(key: "power.state", value: sample?.state.map { StatsL10n.text("power.state." + $0.rawValue) })
                if let minutes = sample?.minutes {
                    ResourceDetailRow(key: sample?.state == .charging ? "power.until_full" : "power.remaining",
                                      value: minutes < 60 ? StatsL10n.format("power.minutes", minutes)
                                          : StatsL10n.format("power.time", minutes / 60, minutes % 60))
                }
            }
        }
        .sampleWhileOpen(paused: paused, interval: .seconds(5)) {
            sample = await PowerDetails.read()
        }
    }
}
