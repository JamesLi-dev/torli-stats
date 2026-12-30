import Combine
import Foundation
import Observation

private struct HighFrequencySnapshot {
    let cpu: Double
    let cpuPerCore: [Double]
    let cpuBreakdown: CPUTimeBreakdown?
    let gpu: Double?
    let memoryBreakdown: MemoryBreakdown?
    let memory: Double
    let memoryUsed: String
    let memoryTotal: String
    let memoryPressure: MemoryPressureLevel
    let network: NetworkSnapshot?
    let cpuHistory: [Double]
    let gpuHistory: [Double]
    let memoryHistory: [Double]
}

private struct NetworkSnapshot {
    let download: Double
    let upload: Double
    let downloads: [Double]
    let uploads: [Double]
}

private struct LowFrequencySnapshot {
    let disk: DiskSnapshot?
    let battery: BatterySnapshot
    let bluetoothBatteries: [BluetoothBatterySnapshot]
    let processes: [ProcessRow]
    let deviceInfo: DeviceInfo?
}

@Observable
final class MetricsStore: ObservableObject {
    enum DisplayChange { case system, network, sensors, disk }
    @ObservationIgnored var onDisplayChange: ((DisplayChange) -> Void)?

    // SwiftUI observes individual metrics. The menu bar only receives relevant changes.
    @ObservationIgnored let objectWillChange = ObservableObjectPublisher()

    private(set) var cpu = 0.0
    private(set) var cpuPerCore: [Double] = []
    private(set) var cpuBreakdown: CPUTimeBreakdown?
    private(set) var gpu: Double?
    private(set) var memoryBreakdown: MemoryBreakdown?
    private(set) var memory = 0.0
    private(set) var memoryUsed = "—"
    private(set) var memoryTotal = "—"
    private(set) var memoryPressure: MemoryPressureLevel = .unknown
    private(set) var disk: DiskSnapshot?
    private(set) var download = 0.0
    private(set) var upload = 0.0
    private(set) var battery = BatterySnapshot(
        percentage: 0,
        health: nil,
        thermalState: .nominal,
        cycleCount: nil,
        adapterWatts: nil,
        isCharging: false,
        powerSource: StatsL10n.text("dashboard.power_source.battery")
    )
    private(set) var deviceInfo = DeviceInfo.placeholder()
    private(set) var bluetoothBatteries: [BluetoothBatterySnapshot] = []
    private(set) var fanReadings: [FanReading] = []
    private(set) var fanRPM: Int?
    private(set) var fanMaxRPM: Int?
    private(set) var cpuTemperature: Double?
    private(set) var gpuTemperature: Double?
    private(set) var processes: [ProcessRow] = []
    private(set) var networkApplications: [NetworkApplicationRow] = []
    private(set) var hasNetworkApplicationSample = false
    private(set) var statusLine = StatusLine(
        cpu: "0%", memory: "0%", download: 0, upload: 0
    )

    private(set) var cpuHistory: [Double] = Array(repeating: 0, count: 24)
    private(set) var gpuHistory: [Double] = Array(repeating: 0, count: 24)
    private(set) var memoryHistory: [Double] = Array(repeating: 0, count: 24)
    private(set) var networkDownloadHistory: [Double] = Array(repeating: 0, count: 24)
    private(set) var networkUploadHistory: [Double] = Array(repeating: 0, count: 24)

    // Sampling state is confined to background queues. UI-facing metrics are
    // only changed in apply* methods on the main queue. Keeping the high- and
    // low-frequency queues separate prevents a slow battery/Bluetooth/process
    // read from delaying CPU, GPU, or network updates.
    @ObservationIgnored private let highMetricsQueue = DispatchQueue(label: "local.torli.stats.metrics.high", qos: .userInitiated)
    @ObservationIgnored private let lowMetricsQueue = DispatchQueue(label: "local.torli.stats.metrics.low", qos: .utility)
    @ObservationIgnored private let networkApplicationsQueue = DispatchQueue(label: "local.torli.stats.metrics.network-applications", qos: .utility)
    @ObservationIgnored private var highTimer: DispatchSourceTimer?
    @ObservationIgnored private var schedule: MetricSchedule?
    @ObservationIgnored private var networkPolicy = NetworkSamplingPolicy()
    @ObservationIgnored private var lowTimer: DispatchSourceTimer?
    @ObservationIgnored private var networkApplicationsTimer: DispatchSourceTimer?
    @ObservationIgnored private let monitoringPauseLock = NSLock()
    @ObservationIgnored private var monitoringPaused = false
    @ObservationIgnored private var adaptiveLowFrequency = false
    private(set) var isMonitoringPaused = false
    private(set) var monitoringPauseMessage: String?
    private(set) var isAdaptiveLowFrequency = false
    @ObservationIgnored private var cpuSampler = CPUSampler()
    // The first valid interval after launch can include app startup work. Keep
    // that warm-up interval out of the UI so a fresh build does not briefly
    // report a misleading 100% CPU value.
    @ObservationIgnored private var cpuWarmupSamples = 1
    @ObservationIgnored private var previousNetwork: NetworkTotals?
    @ObservationIgnored private var previousNetworkTime: TimeInterval?
    @ObservationIgnored private var workerGPU = 0.0
    @ObservationIgnored private var hasGPUSample = false
    @ObservationIgnored private var gpuMonitoringEnabled = true
    @ObservationIgnored private var lastGPUSampleTime: TimeInterval?
    // Throttle registry traversal independently of CPU/network sampling.
    @ObservationIgnored private var gpuSampleInterval: TimeInterval = 10
    @ObservationIgnored private var recentGPUSamples: [Double] = []
    @ObservationIgnored private var workerCPUHistory = Array(repeating: 0.0, count: 24)
    @ObservationIgnored private var workerGPUHistory = Array(repeating: 0.0, count: 24)
    @ObservationIgnored private var workerMemoryHistory = Array(repeating: 0.0, count: 24)
    @ObservationIgnored private var workerDownloadHistory = Array(repeating: 0.0, count: 24)
    @ObservationIgnored private var workerUploadHistory = Array(repeating: 0.0, count: 24)
    @ObservationIgnored private var workerIntervalSeconds = 3
    @ObservationIgnored private var batteryRefreshIntervalSeconds = 10
    @ObservationIgnored private var lowBatterySavingEnabled = true
    @ObservationIgnored private var lowBatteryThreshold = 20
    @ObservationIgnored private var isUsingBatteryPower = false
    @ObservationIgnored private var batteryPercentage = 100.0
    @ObservationIgnored private var processLimit = 5
    @ObservationIgnored private var processSort: ProcessSortOption = .cpu
    @ObservationIgnored private var powerSavingMode = false
    @ObservationIgnored private var lowQueuePowerSavingMode = false
    @ObservationIgnored private var sensorHelperEnabled = false
    @ObservationIgnored private var diskMonitoringEnabled = false
    @ObservationIgnored private var bluetoothMonitoringEnabled = false
    @ObservationIgnored private var processMonitoringEnabled = false
    @ObservationIgnored private var networkApplicationMonitoringEnabled = false
    @ObservationIgnored private var sensorReadingsNeeded = false
    @ObservationIgnored private var sensorPollingStopped = false
    // Temperature can change substantially during a short compile or render.
    // Sample it independently of the 30-second low-frequency collectors, but
    // retain a modest throttle because each read crosses the privileged XPC
    // boundary and queries multiple SMC keys.
    @ObservationIgnored private let sensorSampleInterval: TimeInterval = 5
    @ObservationIgnored private var sensorRetryAfter: TimeInterval = 0
    @ObservationIgnored private var lastSensorSampleUptime: TimeInterval?
    @ObservationIgnored private var deviceInfoLoaded = false
    @ObservationIgnored private let sensorClient = SensorClient()
    private(set) var intervalSeconds: Int

    init(refreshInterval: Int = 3, startsMonitoring: Bool = true) {
        let resolvedInterval = AppSettings.supportedRefreshIntervals.contains(refreshInterval) ? refreshInterval : 3
        intervalSeconds = resolvedInterval
        workerIntervalSeconds = resolvedInterval
        if startsMonitoring { startMonitoring() }
    }

    /// Explicit user refreshes remain available during quiet hours.
    func refreshNow() {
        highMetricsQueue.async { [weak self] in self?.collectHighFrequency(force: true) }
        lowMetricsQueue.async { [weak self] in self?.collectLowFrequency(force: true) }
        networkApplicationsQueue.async { [weak self] in self?.collectNetworkApplications(force: true) }
    }

    /// Publishes pause state and its user-facing reason together, so Dashboard
    /// never needs an intermediate redraw with a stale or generic message.
    func setMonitoringPauseState(_ paused: Bool, message: String?) {
        monitoringPauseLock.lock()
        let samplingChanged = monitoringPaused != paused
        monitoringPaused = paused
        monitoringPauseLock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.isMonitoringPaused != paused || self.monitoringPauseMessage != message else {
                return
            }
            self.isMonitoringPaused = paused
            self.monitoringPauseMessage = message
            self.objectWillChange.send()
        }
        guard samplingChanged else { return }

        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.highTimer?.cancel()
            self.highTimer = nil
            self.schedule = nil
            // Do not convert bytes/CPU accumulated while paused into a fake
            // low rate or a multi-hour CPU average at the next wake-up.
            self.previousNetwork = nil
            self.previousNetworkTime = nil
            self.cpuSampler = CPUSampler()
            self.cpuWarmupSamples = 1
            guard !paused else { return }
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
            self.collectHighFrequency()
        }
        lowMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.lowTimer?.cancel()
            self.lowTimer = nil
            guard !paused else { return }
            self.installLowTimer(interval: self.effectiveLowRefreshInterval())
            self.collectLowFrequency()
        }
        networkApplicationsQueue.async { [weak self] in
            guard let self else { return }
            self.networkApplicationsTimer?.cancel()
            self.networkApplicationsTimer = nil
            guard !paused, self.networkApplicationMonitoringEnabled else {
                self.publishNetworkApplications([], hasSample: false)
                return
            }
            self.installNetworkApplicationsTimer()
            self.collectNetworkApplications()
        }
    }

    func setAdaptiveLowFrequency(_ enabled: Bool) {
        monitoringPauseLock.lock()
        let changed = adaptiveLowFrequency != enabled
        adaptiveLowFrequency = enabled
        monitoringPauseLock.unlock()
        guard changed else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isAdaptiveLowFrequency = enabled
            self.objectWillChange.send()
        }
        highMetricsQueue.async { [weak self] in
            guard let self, !self.isAutomaticallyPaused else { return }
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
        }
        lowMetricsQueue.async { [weak self] in
            guard let self, !self.isAutomaticallyPaused else { return }
            self.installLowTimer(interval: self.effectiveLowRefreshInterval())
        }
    }

    func setRefreshInterval(_ seconds: Int) {
        guard AppSettings.supportedRefreshIntervals.contains(seconds), intervalSeconds != seconds else { return }
        intervalSeconds = seconds
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.workerIntervalSeconds = seconds
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
            self.collectHighFrequency()
        }
    }

    func setNetworkPolicy(_ policy: NetworkSamplingPolicy) {
        highMetricsQueue.async { [weak self] in
            guard let self, policy != self.networkPolicy else { return }
            self.networkPolicy = policy
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
        }
    }

    func setGPUMonitoring(card: Bool, dashboardVisible: Bool, statusItem: Bool) {
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            let enabled = card || statusItem
            let interval: TimeInterval = statusItem || dashboardVisible ? 10 : 30
            guard self.gpuMonitoringEnabled != enabled || self.gpuSampleInterval != interval else { return }
            self.gpuMonitoringEnabled = enabled
            self.gpuSampleInterval = interval
            guard !self.isAutomaticallyPaused else { return }
            // Opening the card must not reset CPU or network deltas.
            self.sampleGPUIfNeeded(now: ProcessInfo.processInfo.systemUptime)
            let usage = self.hasGPUSample ? self.workerGPU : nil
            DispatchQueue.main.async {
                guard self.gpu != usage else { return }
                self.gpu = usage
                self.onDisplayChange?(.system)
            }
        }
    }

    private func sampleGPUIfNeeded(now: TimeInterval) {
        if gpuMonitoringEnabled, let lastGPUSampleTime,
           now - lastGPUSampleTime < gpuSampleInterval { return }
        guard gpuMonitoringEnabled, let raw = GPUReader.usage() else {
            recentGPUSamples.removeAll()
            hasGPUSample = false
            workerGPU = 0
            lastGPUSampleTime = gpuMonitoringEnabled ? now : nil
            return
        }
        recentGPUSamples.append(raw)
        if recentGPUSamples.count > 5 { recentGPUSamples.removeFirst() }
        lastGPUSampleTime = now
        // A cached sample must not acquire extra weight on each CPU tick.
        let stable = median(recentGPUSamples)
        workerGPU = hasGPUSample ? workerGPU * 0.7 + stable * 0.3 : stable
        hasGPUSample = true
    }

    func setPowerPolicy(
        batteryRefreshInterval: Int,
        enablesLowBatterySaving: Bool,
        lowBatteryThreshold: Int
    ) {
        guard AppSettings.supportedRefreshIntervals.contains(batteryRefreshInterval),
              [10, 20, 30].contains(lowBatteryThreshold) else { return }
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.batteryRefreshIntervalSeconds = batteryRefreshInterval
            self.lowBatterySavingEnabled = enablesLowBatterySaving
            self.lowBatteryThreshold = lowBatteryThreshold
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
        }
    }

    func setSensorHelperEnabled(_ enabled: Bool) {
        lowMetricsQueue.async { [weak self] in
            guard let self else { return }
            // Do not restart a failed sensor session unless authorization
            // actually changed; otherwise unrelated settings edits would defeat
            // the no-retry rule for unavailable fan permissions.
            guard self.sensorHelperEnabled != enabled else { return }
            self.sensorHelperEnabled = enabled
            self.sensorPollingStopped = !enabled
            self.sensorRetryAfter = 0
            self.lastSensorSampleUptime = nil
            if enabled {
                self.pollSensorIfNeeded()
            } else {
                DispatchQueue.main.async {
                    self.fanReadings = []
                    self.fanRPM = nil
                    self.fanMaxRPM = nil
                    self.cpuTemperature = nil
                    self.gpuTemperature = nil
                    self.onDisplayChange?(.sensors)
                }
            }
        }
    }

    /// Low-frequency readers can be substantially more expensive than CPU and
    /// network sampling (notably process enumeration and the privileged sensor
    /// helper). Only poll for active dashboard, menu bar and fan control consumers.
    func setLowFrequencyMonitoring(
        disk: Bool,
        bluetooth: Bool,
        processes: Bool,
        sensorReadings: Bool
    ) {
        lowMetricsQueue.async { [weak self] in
            guard let self else { return }
            let changed = self.diskMonitoringEnabled != disk
                || self.bluetoothMonitoringEnabled != bluetooth
                || self.processMonitoringEnabled != processes
                || self.sensorReadingsNeeded != sensorReadings
            guard changed else { return }

            self.diskMonitoringEnabled = disk
            self.bluetoothMonitoringEnabled = bluetooth
            self.processMonitoringEnabled = processes
            self.sensorReadingsNeeded = sensorReadings
            if !sensorReadings {
                self.lastSensorSampleUptime = nil
                DispatchQueue.main.async {
                    self.objectWillChange.send()
                    self.fanReadings = []
                    self.fanRPM = nil
                    self.fanMaxRPM = nil
                    self.cpuTemperature = nil
                    self.gpuTemperature = nil
                    self.onDisplayChange?(.sensors)
                }
            }
            // Populate newly enabled cards immediately rather than making the
            // user wait for the next low-frequency tick.
            self.collectLowFrequency()
        }
    }

    func setNetworkApplicationMonitoring(_ enabled: Bool) {
        networkApplicationsQueue.async { [weak self] in
            guard let self, self.networkApplicationMonitoringEnabled != enabled else { return }
            self.networkApplicationMonitoringEnabled = enabled
            self.networkApplicationsTimer?.cancel()
            self.networkApplicationsTimer = nil
            guard enabled, !self.isAutomaticallyPaused else {
                self.publishNetworkApplications([], hasSample: false)
                return
            }
            self.installNetworkApplicationsTimer()
            self.collectNetworkApplications()
        }
    }

    func setProcessLimit(_ limit: Int) {
        guard [3, 5, 8, 10, 15].contains(limit) else { return }
        lowMetricsQueue.async { [weak self] in self?.processLimit = limit }
    }

    func setProcessSort(_ sort: ProcessSortOption) {
        lowMetricsQueue.async { [weak self] in
            guard let self, self.processSort != sort else { return }
            self.processSort = sort
            // Header sorting is a direct Dashboard interaction; refresh the
            // process block now instead of waiting for the next low-frequency
            // collection interval.
            self.collectLowFrequency()
        }
    }

    func setPowerSavingMode(_ enabled: Bool) {
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            guard self.powerSavingMode != enabled else { return }
            self.powerSavingMode = enabled
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
            self.collectHighFrequency()
        }
        lowMetricsQueue.async { [weak self] in
            guard let self else { return }
            guard self.lowQueuePowerSavingMode != enabled else { return }
            self.lowQueuePowerSavingMode = enabled
            self.installLowTimer(interval: self.effectiveLowRefreshInterval())
        }
    }

    private var isAutomaticallyPaused: Bool {
        monitoringPauseLock.lock()
        defer { monitoringPauseLock.unlock() }
        return monitoringPaused
    }

    private var isAdaptiveLowFrequencyEnabled: Bool {
        monitoringPauseLock.lock()
        defer { monitoringPauseLock.unlock() }
        return adaptiveLowFrequency
    }

    private func startMonitoring() {
        let initialInterval = TimeInterval(intervalSeconds)
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.installHighTimer(interval: self.effectiveHighRefreshInterval(fallback: initialInterval))
            self.collectHighFrequency()
        }
        lowMetricsQueue.async { [weak self] in
            guard let self else { return }
            self.installLowTimer(interval: self.effectiveLowRefreshInterval())
            self.collectLowFrequency()
        }
    }

    private func installHighTimer(interval: TimeInterval) {
        guard !isAutomaticallyPaused else { return }
        let networkInterval = networkPolicy.interval(
            system: interval, onBattery: isUsingBatteryPower, minimum: minimumRefreshInterval
        )
        if let schedule, schedule.systemInterval == interval, schedule.networkInterval == networkInterval { return }
        let now = ProcessInfo.processInfo.systemUptime
        if schedule?.networkInterval == nil, schedule != nil, networkInterval != nil {
            previousNetwork = NetworkReader.totals()
            previousNetworkTime = now
        }
        if networkInterval == nil {
            previousNetwork = nil
            previousNetworkTime = nil
        }
        schedule = MetricSchedule(now: now, system: interval, network: networkInterval)
        if highTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: highMetricsQueue)
            timer.setEventHandler { [weak self] in self?.collectDueMetrics() }
            highTimer = timer
            armHighTimer()
            timer.resume()
        } else {
            armHighTimer()
        }
    }

    private func armHighTimer() {
        guard let schedule else { return }
        let delay = max(0, schedule.next - ProcessInfo.processInfo.systemUptime)
        highTimer?.schedule(deadline: .now() + delay, leeway: .milliseconds(50))
    }

    private func collectDueMetrics() {
        guard !isAutomaticallyPaused,
              let due = schedule?.takeDue(at: ProcessInfo.processInfo.systemUptime) else { return }
        armHighTimer()
        if due.system {
            collectHighFrequency(includeNetwork: due.network)
        } else if due.network {
            let sample = collectNetwork()
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isAutomaticallyPaused else { return }
                self.applyNetwork(sample)
                self.statusLine = StatusLine(cpu: self.statusLine.cpu, memory: self.statusLine.memory,
                                             download: sample.download, upload: sample.upload)
                self.onDisplayChange?(.network)
            }
        }
    }

    private func installLowTimer(interval: TimeInterval) {
        guard !isAutomaticallyPaused else { return }
        lowTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: lowMetricsQueue)
        // Battery, Bluetooth, disk, process and sensor reads are deliberately
        // kept out of the high-frequency path.
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in self?.collectLowFrequency() }
        timer.resume()
        lowTimer = timer
    }

    private func installNetworkApplicationsTimer() {
        guard !isAutomaticallyPaused, networkApplicationMonitoringEnabled else { return }
        networkApplicationsTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: networkApplicationsQueue)
        timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.collectNetworkApplications() }
        timer.resume()
        networkApplicationsTimer = timer
    }

    deinit {
        highTimer?.cancel()
        lowTimer?.cancel()
        networkApplicationsTimer?.cancel()
    }

    private func collectHighFrequency(force: Bool = false, includeNetwork: Bool = true) {
        guard force || !isAutomaticallyPaused else { return }
        // Keep temperatures reasonably current without putting disk,
        // Bluetooth, and process enumeration on this high-frequency queue.
        lowMetricsQueue.async { [weak self] in self?.pollSensorIfNeeded() }

        let cpuSnapshot = cpuSampler.sample()
        let shouldPublishCPU = cpuSnapshot.isReady && cpuWarmupSamples == 0
        if !cpuSnapshot.isReady {
            cpuWarmupSamples = 1
        } else if cpuWarmupSamples > 0 {
            cpuWarmupSamples -= 1
        }
        let sampledCPU = shouldPublishCPU ? cpuSnapshot.total : 0
        let sampledPerCore = shouldPublishCPU
            ? cpuSnapshot.perCore
            : Array(repeating: 0, count: cpuSnapshot.perCore.count)
        let now = ProcessInfo.processInfo.systemUptime
        sampleGPUIfNeeded(now: now)
        let memorySnapshot = MemoryReader.snapshot()
        let memory = memorySnapshot.percentage

        let network = includeNetwork && (networkPolicy.statusVisible || networkPolicy.cardEnabled)
            ? collectNetwork() : nil

        append(&workerCPUHistory, sampledCPU)
        append(&workerGPUHistory, workerGPU)
        append(&workerMemoryHistory, memory)

        let snapshot = HighFrequencySnapshot(
            cpu: sampledCPU,
            cpuPerCore: sampledPerCore,
            cpuBreakdown: shouldPublishCPU ? cpuSnapshot.breakdown : nil,
            gpu: hasGPUSample ? workerGPU : nil,
            memoryBreakdown: memorySnapshot.breakdown,
            memory: memory,
            memoryUsed: memorySnapshot.used,
            memoryTotal: memorySnapshot.total,
            memoryPressure: memorySnapshot.pressure,
            network: network,
            cpuHistory: workerCPUHistory,
            gpuHistory: workerGPUHistory,
            memoryHistory: workerMemoryHistory
        )
        DispatchQueue.main.async { [weak self] in self?.apply(snapshot) }
    }

    private func collectNetwork() -> NetworkSnapshot {
        let now = ProcessInfo.processInfo.systemUptime
        let totals = NetworkReader.totals()
        let elapsed = previousNetworkTime.map { max(now - $0, 0.001) } ?? 0
        let download: Double
        let upload: Double
        if let totals, let previousNetwork, elapsed > 0 {
            let delta = totals.delta(since: previousNetwork)
            download = Double(delta.received) / elapsed
            upload = Double(delta.sent) / elapsed
        } else {
            download = 0
            upload = 0
        }
        if let totals {
            previousNetwork = totals
            previousNetworkTime = now
        }

        append(&workerDownloadHistory, download)
        append(&workerUploadHistory, upload)
        return NetworkSnapshot(download: download, upload: upload,
                               downloads: workerDownloadHistory, uploads: workerUploadHistory)
    }

    private func applyNetwork(_ sample: NetworkSnapshot) {
        download = sample.download
        upload = sample.upload
        networkDownloadHistory = sample.downloads
        networkUploadHistory = sample.uploads
    }

    private func collectNetworkApplications(force: Bool = false) {
        guard networkApplicationMonitoringEnabled, (force || !isAutomaticallyPaused) else { return }
        // Keep a deeper source list than the Dashboard displays so changing
        // download/upload sort can reveal another active application at once.
        let applications = NetworkProcessReader.topApplications(limit: 20)
        guard networkApplicationMonitoringEnabled, (force || !isAutomaticallyPaused) else { return }
        publishNetworkApplications(applications, hasSample: true)
    }

    private func publishNetworkApplications(_ applications: [NetworkApplicationRow], hasSample: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.networkApplications != applications || self.hasNetworkApplicationSample != hasSample else {
                return
            }
            self.objectWillChange.send()
            self.networkApplications = applications
            self.hasNetworkApplicationSample = hasSample
        }
    }

    private func collectLowFrequency(force: Bool = false) {
        guard force || !isAutomaticallyPaused else { return }
        let disk = diskMonitoringEnabled ? DiskReader.snapshot() : nil
        // Battery data remains active even with the power card hidden because
        // the power policy uses it to select the high-frequency interval.
        let battery = BatteryReader.snapshot()
        let bluetooth = bluetoothMonitoringEnabled ? BluetoothReader.snapshot() : []
        let processes = processMonitoringEnabled
            ? ProcessReader.topProcesses(limit: processLimit, sort: processSort)
            : []
        let info: DeviceInfo?
        if deviceInfoLoaded {
            info = nil
        } else {
            info = DeviceInfo.current()
            deviceInfoLoaded = true
        }

        updatePowerSource(battery)

        let snapshot = LowFrequencySnapshot(
            disk: disk,
            battery: battery,
            bluetoothBatteries: bluetooth,
            processes: processes,
            deviceInfo: info
        )
        DispatchQueue.main.async { [weak self] in self?.apply(snapshot) }

        pollSensorIfNeeded(force: force)
    }

    private func updatePowerSource(_ battery: BatterySnapshot) {
        highMetricsQueue.async { [weak self] in
            guard let self else { return }
            let wasUsingBattery = self.isUsingBatteryPower
            let wasLowBattery = self.isLowBattery
            self.isUsingBatteryPower = !battery.isOnExternalPower
            self.batteryPercentage = battery.percentage

            guard wasUsingBattery != self.isUsingBatteryPower || wasLowBattery != self.isLowBattery else { return }
            self.installHighTimer(interval: self.effectiveHighRefreshInterval())
            self.collectHighFrequency()
        }
    }

    private var isLowBattery: Bool {
        isUsingBatteryPower && batteryPercentage <= Double(lowBatteryThreshold)
    }

    private func effectiveHighRefreshInterval(fallback: TimeInterval? = nil) -> TimeInterval {
        let pluggedInInterval = fallback ?? TimeInterval(workerIntervalSeconds)
        let baseInterval = isUsingBatteryPower ? TimeInterval(batteryRefreshIntervalSeconds) : pluggedInInterval
        return max(baseInterval, minimumRefreshInterval)
    }

    private var minimumRefreshInterval: TimeInterval {
        var interval: TimeInterval = 1
        if lowBatterySavingEnabled && isLowBattery { interval = max(interval, 30) }
        if powerSavingMode { interval = max(interval, 10) }
        if isAdaptiveLowFrequencyEnabled { interval = max(interval, 30) }
        return interval
    }

    private func effectiveLowRefreshInterval() -> TimeInterval {
        let baseInterval: TimeInterval = lowQueuePowerSavingMode ? 60 : 30
        return isAdaptiveLowFrequencyEnabled ? max(baseInterval, 120) : baseInterval
    }

    private func pollSensorIfNeeded(force: Bool = false) {
        guard (force || !isAutomaticallyPaused), sensorHelperEnabled,
              sensorReadingsNeeded, !sensorPollingStopped else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard force || now >= sensorRetryAfter else { return }
        guard force || lastSensorSampleUptime.map({ now - $0 >= sensorSampleInterval }) != false else {
            return
        }
        lastSensorSampleUptime = now

        sensorClient.read { [weak self] values in
            guard let self else { return }
            self.lowMetricsQueue.async {
                guard (force || !self.isAutomaticallyPaused), self.sensorHelperEnabled,
                      self.sensorReadingsNeeded, !self.sensorPollingStopped else { return }
                // Startup and wake can temporarily interrupt the helper.
                // Back off instead of permanently disabling sensor polling.
                guard values.isAvailable else {
                    self.sensorRetryAfter = ProcessInfo.processInfo.systemUptime + 30
                    return
                }
                self.sensorRetryAfter = 0

                // A missing fan key is a capability limitation, not a failed
                // helper session. Continue polling so CPU/GPU temperatures can
                // still update on machines that do not expose fan RPM.
                DispatchQueue.main.async {
                    self.objectWillChange.send()
                    self.fanReadings = values.fanReadings
                    if let fanRPM = values.fanRPM { self.fanRPM = fanRPM }
                    self.fanMaxRPM = values.fanMaxRPM
                    if let cpuTemperature = values.cpuTemperature { self.cpuTemperature = cpuTemperature }
                    if let gpuTemperature = values.gpuTemperature { self.gpuTemperature = gpuTemperature }
                    self.onDisplayChange?(.sensors)
                }
            }
        }
    }

    private func apply(_ snapshot: HighFrequencySnapshot) {
        objectWillChange.send()
        cpu = snapshot.cpu
        cpuPerCore = snapshot.cpuPerCore
        cpuBreakdown = snapshot.cpuBreakdown
        gpu = snapshot.gpu
        memoryBreakdown = snapshot.memoryBreakdown
        memory = snapshot.memory
        memoryUsed = snapshot.memoryUsed
        memoryTotal = snapshot.memoryTotal
        memoryPressure = snapshot.memoryPressure
        if let network = snapshot.network { applyNetwork(network) }
        cpuHistory = snapshot.cpuHistory
        gpuHistory = snapshot.gpuHistory
        memoryHistory = snapshot.memoryHistory
        statusLine = StatusLine(cpu: "\(Int(cpu))%", memory: "\(Int(memory))%", download: download, upload: upload)
        onDisplayChange?(.system)
    }

    private func apply(_ snapshot: LowFrequencySnapshot) {
        objectWillChange.send()
        let diskChanged = disk?.usage != snapshot.disk?.usage
        disk = snapshot.disk
        battery = snapshot.battery
        bluetoothBatteries = snapshot.bluetoothBatteries
        processes = snapshot.processes
        if var info = snapshot.deviceInfo {
            info.uptime = DeviceInfo.uptimeString()
            deviceInfo = info
        } else {
            deviceInfo.uptime = DeviceInfo.uptimeString()
        }
        if diskChanged { onDisplayChange?(.disk) }
    }

    private func append(_ values: inout [Double], _ value: Double) {
        values.append(value)
        if values.count > 24 { values.removeFirst() }
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }
}
