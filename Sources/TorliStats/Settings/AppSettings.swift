import AppKit
import Combine
import SwiftUI
import ServiceManagement
import TorliStatsShared

final class AppSettings: ObservableObject {
    static let supportedRefreshIntervals = [1, 3, 5, 10, 30]
    static let supportedCodexRefreshIntervals = [1, 5, 10, 30]

    // Shared with the reset extension; the reference is immutable.
    let defaults = UserDefaults.standard
    private var codexTextPersistenceWorkItem: DispatchWorkItem?

    @Published var theme: ThemePreference {
        didSet { defaults.set(theme.rawValue, forKey: "themePreference") }
    }
    @Published var appLanguage: AppLanguage {
        didSet { AppLanguageSettings.language = appLanguage }
    }
    @Published var showCPU: Bool {
        didSet { defaults.set(showCPU, forKey: "showCPU") }
    }
    @Published var showMemory: Bool {
        didSet { defaults.set(showMemory, forKey: "showMemory") }
    }
    @Published var showGPUStatusItem: Bool {
        didSet { defaults.set(showGPUStatusItem, forKey: "showGPUStatusItem") }
    }
    @Published var showDiskStatusItem: Bool {
        didSet { defaults.set(showDiskStatusItem, forKey: "showDiskStatusItem") }
    }
    @Published var showFanStatusItem: Bool {
        didSet { defaults.set(showFanStatusItem, forKey: "showFanStatusItem") }
    }
    @Published var showDownload: Bool {
        didSet { defaults.set(showDownload, forKey: "showDownload") }
    }
    @Published var showUpload: Bool {
        didSet { defaults.set(showUpload, forKey: "showUpload") }
    }
    @Published var showCPUCard: Bool {
        didSet { defaults.set(showCPUCard, forKey: "showCPUCard") }
    }
    @Published var showGPUCard: Bool {
        didSet { defaults.set(showGPUCard, forKey: "showGPUCard") }
    }
    @Published var showMemoryCard: Bool {
        didSet { defaults.set(showMemoryCard, forKey: "showMemoryCard") }
    }
    @Published var showDiskCard: Bool {
        didSet { defaults.set(showDiskCard, forKey: "showDiskCard") }
    }
    @Published var showNetworkCard: Bool {
        didSet { defaults.set(showNetworkCard, forKey: "showNetworkCard") }
    }
    @Published var publicNetworkLookupEnabled: Bool {
        didSet { defaults.set(publicNetworkLookupEnabled, forKey: "publicNetworkLookupEnabled") }
    }
    @Published var showNetworkApplicationsCard: Bool {
        didSet { defaults.set(showNetworkApplicationsCard, forKey: "showNetworkApplicationsCard") }
    }
    @Published var showFanCard: Bool {
        didSet { defaults.set(showFanCard, forKey: "showFanCard") }
    }
    @Published var showTypingCard: Bool {
        didSet { defaults.set(showTypingCard, forKey: "showTypingCard") }
    }
    @Published var showPowerCard: Bool {
        didSet { defaults.set(showPowerCard, forKey: "showPowerCard") }
    }
    @Published var showProcessesCard: Bool {
        didSet { defaults.set(showProcessesCard, forKey: "showProcessesCard") }
    }
    @Published var showCodexCard: Bool {
        didSet { defaults.set(showCodexCard, forKey: "showCodexCard") }
    }
    @Published var showWakaTimeCard: Bool {
        didSet { defaults.set(showWakaTimeCard, forKey: "showWakaTimeCard") }
    }
    @Published var wakaTimeEnabled: Bool {
        didSet { defaults.set(wakaTimeEnabled, forKey: "wakaTimeEnabled") }
    }
    @Published var wakaTimeRange: WakaTimeRange {
        didSet { defaults.set(wakaTimeRange.rawValue, forKey: "wakaTimeRange") }
    }
    @Published var dashboardDensity: DashboardDensity {
        didSet { defaults.set(dashboardDensity.rawValue, forKey: "dashboardDensity") }
    }
    @Published var showDashboardDeviceInfo: Bool {
        didSet { defaults.set(showDashboardDeviceInfo, forKey: "showDashboardDeviceInfo") }
    }
    @Published var showTemperatureTags: Bool {
        didSet { defaults.set(showTemperatureTags, forKey: "showTemperatureTags") }
    }
    @Published var showProcessPID: Bool {
        didSet { defaults.set(showProcessPID, forKey: "showProcessPID") }
    }
    @Published var dashboardModuleOrder: [DashboardModule] {
        didSet { defaults.set(dashboardModuleOrder.map(\.rawValue), forKey: "dashboardModuleOrder") }
    }
    @Published var showCodexStatusItem: Bool {
        didSet { defaults.set(showCodexStatusItem, forKey: "showCodexStatusItem") }
    }
    @Published var showCPUTemperatureStatusItem: Bool {
        didSet { defaults.set(showCPUTemperatureStatusItem, forKey: "showCPUTemperatureStatusItem") }
    }
    @Published var showGPUTemperatureStatusItem: Bool {
        didSet { defaults.set(showGPUTemperatureStatusItem, forKey: "showGPUTemperatureStatusItem") }
    }
    @Published var showTypingStatusItem: Bool {
        didSet { defaults.set(showTypingStatusItem, forKey: "showTypingStatusItem") }
    }
    @Published var codexStatusMetric: CodexStatusMetric {
        didSet { defaults.set(codexStatusMetric.rawValue, forKey: "codexStatusMetric") }
    }
    @Published var codexStatusBarMode: CodexStatusBarMode {
        didSet { defaults.set(codexStatusBarMode.rawValue, forKey: "codexStatusBarMode") }
    }
    /// Caps the per-account status-bar mode so the menu bar remains readable.
    @Published var codexStatusBarAccountLimit: Int {
        didSet { defaults.set(codexStatusBarAccountLimit, forKey: "codexStatusBarAccountLimit") }
    }
    @Published var statusBarMetricOrder: [StatusBarMetricGroup] {
        didSet { defaults.set(statusBarMetricOrder.map(\.rawValue), forKey: "statusBarMetricOrder") }
    }
    @Published var systemStatusBarStyle: SystemStatusBarStyle {
        didSet { defaults.set(systemStatusBarStyle.rawValue, forKey: "systemStatusBarStyle") }
    }
    @Published var statusBarFontSize: StatusBarFontSize {
        didSet { defaults.set(statusBarFontSize.rawValue, forKey: "statusBarFontSize") }
    }
    @Published var showStatusBarMetricIcons: Bool {
        didSet { defaults.set(showStatusBarMetricIcons, forKey: "showStatusBarMetricIcons") }
    }
    /// Keeps the default title color untouched unless users explicitly opt in
    /// to threshold colors, allowing AppKit to dim inactive menu bars.
    @Published var statusBarUsageColorsEnabled: Bool {
        didSet { defaults.set(statusBarUsageColorsEnabled, forKey: "statusBarUsageColorsEnabled") }
    }
    @Published var networkRateUnit: NetworkRateUnit {
        didSet { defaults.set(networkRateUnit.rawValue, forKey: "networkRateUnit") }
    }
    @Published var networkRateDecimalPlaces: Int {
        didSet { defaults.set(networkRateDecimalPlaces, forKey: "networkRateDecimalPlaces") }
    }
    @Published var showStatusBarLogo: Bool {
        didSet { defaults.set(showStatusBarLogo, forKey: "showStatusBarLogo") }
    }
    @Published var statusBarLogoAnimated: Bool {
        didSet { defaults.set(statusBarLogoAnimated, forKey: "statusBarLogoAnimated") }
    }
    @Published var statusBarStaticLogo: StatusBarStaticLogo {
        didSet { defaults.set(statusBarStaticLogo.rawValue, forKey: "statusBarStaticLogo") }
    }
    @Published var statusBarLogoAnimation: Bool {
        didSet { defaults.set(statusBarLogoAnimation, forKey: "statusBarLogoAnimation") }
    }
    @Published var statusBarRunner: StatusBarRunner {
        didSet { defaults.set(statusBarRunner.rawValue, forKey: "statusBarRunner") }
    }
    @Published var privacyMode: Bool {
        didSet { defaults.set(privacyMode, forKey: "privacyMode") }
    }
    @Published var automaticUpdateChecks: Bool {
        didSet { defaults.set(automaticUpdateChecks, forKey: "automaticUpdateChecks") }
    }
    @Published var typingStatsEnabled: Bool {
        didSet { defaults.set(typingStatsEnabled, forKey: "typingStatsEnabled") }
    }
    @Published var codexDefaultAccountName: String {
        didSet { scheduleCodexTextPersistence() }
    }
    @Published var codexHomePath: String {
        didSet { scheduleCodexTextPersistence() }
    }
    @Published var codexAutoRefresh: Bool {
        didSet { defaults.set(codexAutoRefresh, forKey: "codexAutoRefresh") }
    }
    @Published var codexTokenActivityEnabled: Bool {
        didSet { defaults.set(codexTokenActivityEnabled, forKey: "codexTokenActivityEnabled") }
    }
    @Published var codexRefreshInterval: Int {
        didSet { defaults.set(codexRefreshInterval, forKey: "codexRefreshInterval") }
    }
    @Published var codexManagedAccounts: [CodexAccountConfiguration] {
        didSet {
            guard let data = try? JSONEncoder().encode(codexManagedAccounts) else { return }
            defaults.set(data, forKey: "codexManagedAccounts")
        }
    }
    var codexRefreshSettings: CodexRefreshSettings {
        CodexRefreshSettings(
            isEnabled: codexAutoRefresh,
            intervalMinutes: codexRefreshInterval
        )
    }

    var codexAccounts: [CodexAccountConfiguration] {
        [
            .defaultAccount(
                homePath: codexHomePath,
                displayName: resolvedCodexDisplayName(codexDefaultAccountName, fallback: StatsL10n.text("codex.settings.default_account")),
                isDashboardVisible: showCodexCard,
                isStatusBarIncluded: showCodexStatusItem
            )
        ] + codexManagedAccounts
    }
    @Published var networkRefreshInterval: Int {
        didSet { defaults.set(networkRefreshInterval, forKey: "networkRefreshInterval") }
    }
    @Published var networkBatteryRefreshInterval: Int {
        didSet { defaults.set(networkBatteryRefreshInterval, forKey: "networkBatteryRefreshInterval") }
    }
    @Published var refreshInterval: Int {
        didSet { defaults.set(refreshInterval, forKey: "refreshInterval") }
    }
    @Published var powerSavingMode: Bool {
        didSet { defaults.set(powerSavingMode, forKey: "powerSavingMode") }
    }
    @Published var manualMonitoringPaused: Bool {
        didSet { defaults.set(manualMonitoringPaused, forKey: "manualMonitoringPaused") }
    }
    @Published var backgroundMonitoringEnabled: Bool {
        didSet { defaults.set(backgroundMonitoringEnabled, forKey: "backgroundMonitoringEnabled") }
    }
    @Published var nightMonitoringPauseEnabled: Bool {
        didSet { defaults.set(nightMonitoringPauseEnabled, forKey: "nightMonitoringPauseEnabled") }
    }
    @Published var adaptiveSamplingEnabled: Bool {
        didSet { defaults.set(adaptiveSamplingEnabled, forKey: "adaptiveSamplingEnabled") }
    }
    /// Seconds after local midnight. Integers make the schedule timezone-safe
    /// and avoid persisting an arbitrary reference date.
    @Published var nightMonitoringPauseStartSeconds: Int {
        didSet { defaults.set(nightMonitoringPauseStartSeconds, forKey: "nightMonitoringPauseStartSeconds") }
    }
    @Published var nightMonitoringPauseEndSeconds: Int {
        didSet { defaults.set(nightMonitoringPauseEndSeconds, forKey: "nightMonitoringPauseEndSeconds") }
    }
    @Published var batteryRefreshInterval: Int {
        didSet { defaults.set(batteryRefreshInterval, forKey: "batteryRefreshInterval") }
    }
    @Published var lowBatterySavingEnabled: Bool {
        didSet { defaults.set(lowBatterySavingEnabled, forKey: "lowBatterySavingEnabled") }
    }
    @Published var lowBatteryThreshold: Int {
        didSet { defaults.set(lowBatteryThreshold, forKey: "lowBatteryThreshold") }
    }
    @Published var processLimit: Int {
        didSet { defaults.set(processLimit, forKey: "processLimit") }
    }
    @Published var processSort: ProcessSortOption {
        didSet { defaults.set(processSort.rawValue, forKey: "processSort") }
    }
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var sensorHelperEnabled: Bool
    @Published private(set) var sensorHelperReachable: Bool
    @Published private(set) var sensorHelperChecking: Bool
    @Published private(set) var sensorFanAvailable: Bool
    @Published private(set) var sensorCPUTemperatureAvailable: Bool
    @Published private(set) var sensorGPUTemperatureAvailable: Bool
    @Published private(set) var sensorLastReadAt: Date?
    @Published private(set) var sensorHelperVersion: String?
    @Published private(set) var sensorProtocolVersion: Int?
    @Published private(set) var sensorSignatureMessage: String?
    @Published private(set) var sensorFanReason: String
    @Published private(set) var sensorCPUTemperatureReason: String
    @Published private(set) var sensorGPUTemperatureReason: String
    @Published private(set) var sensorOperationDiagnostic: String?
    @Published private(set) var sensorHelperMessage: String?
    @Published private(set) var sensorHelperRepairReason: SensorHelperRepairReason?
    @Published var fanControlMode: FanControlMode
    @Published var fanControlApplying: Bool
    @Published var fanControlTransitioning = false
    @Published var fanControlMessage: String?
    var appliedFanCoolingTarget: FanControlMode?
    var fanControlTransitionTarget: FanControlMode?
    var fanControlTransitionWorkItem: DispatchWorkItem?
    private var sensorProbeGeneration = 0
    let sensorClient = SensorClient()

    init() {
        theme = ThemePreference(rawValue: defaults.string(forKey: "themePreference") ?? "") ?? .system
        appLanguage = AppLanguageSettings.language
        showCPU = defaults.object(forKey: "showCPU") as? Bool ?? true
        showMemory = defaults.object(forKey: "showMemory") as? Bool ?? true
        showGPUStatusItem = defaults.bool(forKey: "showGPUStatusItem")
        showDiskStatusItem = defaults.bool(forKey: "showDiskStatusItem")
        showFanStatusItem = defaults.bool(forKey: "showFanStatusItem")
        showDownload = defaults.object(forKey: "showDownload") as? Bool ?? true
        showUpload = defaults.object(forKey: "showUpload") as? Bool ?? true
        showCPUCard = defaults.object(forKey: "showCPUCard") as? Bool ?? true
        showGPUCard = defaults.object(forKey: "showGPUCard") as? Bool ?? true
        showMemoryCard = defaults.object(forKey: "showMemoryCard") as? Bool ?? true
        showDiskCard = defaults.object(forKey: "showDiskCard") as? Bool ?? true
        showNetworkCard = defaults.object(forKey: "showNetworkCard") as? Bool ?? true
        publicNetworkLookupEnabled = defaults.bool(forKey: "publicNetworkLookupEnabled")
        showNetworkApplicationsCard = defaults.object(forKey: "showNetworkApplicationsCard") as? Bool ?? true
        showFanCard = defaults.object(forKey: "showFanCard") as? Bool ?? true
        showTypingCard = defaults.object(forKey: "showTypingCard") as? Bool ?? true
        showPowerCard = defaults.object(forKey: "showPowerCard") as? Bool ?? true
        showProcessesCard = defaults.object(forKey: "showProcessesCard") as? Bool ?? true
        showCodexCard = defaults.object(forKey: "showCodexCard") as? Bool ?? true
        showWakaTimeCard = defaults.object(forKey: "showWakaTimeCard") as? Bool ?? true
        wakaTimeEnabled = defaults.object(forKey: "wakaTimeEnabled") as? Bool ?? false
        wakaTimeRange = WakaTimeRange(rawValue: defaults.string(forKey: "wakaTimeRange") ?? "") ?? .last7Days
        dashboardDensity = DashboardDensity(rawValue: defaults.string(forKey: "dashboardDensity") ?? "") ?? .standard
        showDashboardDeviceInfo = defaults.object(forKey: "showDashboardDeviceInfo") as? Bool ?? true
        showTemperatureTags = defaults.object(forKey: "showTemperatureTags") as? Bool ?? true
        showProcessPID = defaults.object(forKey: "showProcessPID") as? Bool ?? true
        dashboardModuleOrder = Self.validDashboardModuleOrder(defaults.stringArray(forKey: "dashboardModuleOrder"))
        showCodexStatusItem = defaults.object(forKey: "showCodexStatusItem") as? Bool ?? true
        showCPUTemperatureStatusItem = defaults.object(forKey: "showCPUTemperatureStatusItem") as? Bool ?? false
        showGPUTemperatureStatusItem = defaults.object(forKey: "showGPUTemperatureStatusItem") as? Bool ?? false
        showTypingStatusItem = defaults.object(forKey: "showTypingStatusItem") as? Bool ?? false
        codexStatusMetric = CodexStatusMetric(rawValue: defaults.string(forKey: "codexStatusMetric") ?? "") ?? .remaining
        codexStatusBarMode = CodexStatusBarMode(rawValue: defaults.string(forKey: "codexStatusBarMode") ?? "") ?? .defaultAccount
        let savedCodexStatusBarAccountLimit = defaults.object(forKey: "codexStatusBarAccountLimit") as? Int
        codexStatusBarAccountLimit = savedCodexStatusBarAccountLimit.flatMap { [1, 2, 3].contains($0) ? $0 : nil } ?? 3
        statusBarMetricOrder = Self.validStatusBarMetricOrder(defaults.stringArray(forKey: "statusBarMetricOrder"))
        systemStatusBarStyle = SystemStatusBarStyle(rawValue: defaults.string(forKey: "systemStatusBarStyle") ?? "") ?? .compact
        statusBarFontSize = StatusBarFontSize(rawValue: defaults.string(forKey: "statusBarFontSize") ?? "") ?? .standard
        showStatusBarMetricIcons = defaults.object(forKey: "showStatusBarMetricIcons") as? Bool ?? true
        statusBarUsageColorsEnabled = defaults.object(forKey: "statusBarUsageColorsEnabled") as? Bool ?? false
        networkRateUnit = NetworkRateUnit(rawValue: defaults.string(forKey: "networkRateUnit") ?? "") ?? .automatic
        let savedNetworkRateDecimalPlaces = defaults.object(forKey: "networkRateDecimalPlaces") as? Int
        networkRateDecimalPlaces = savedNetworkRateDecimalPlaces.flatMap { [0, 1, 2].contains($0) ? $0 : nil } ?? 1
        showStatusBarLogo = defaults.object(forKey: "showStatusBarLogo") as? Bool ?? true
        statusBarLogoAnimated = defaults.object(forKey: "statusBarLogoAnimated") as? Bool ?? true
        statusBarStaticLogo = StatusBarStaticLogo(savedValue: defaults.string(forKey: "statusBarStaticLogo"))
        statusBarLogoAnimation = defaults.object(forKey: "statusBarLogoAnimation") as? Bool ?? true
        statusBarRunner = StatusBarRunner(rawValue: defaults.string(forKey: "statusBarRunner") ?? "") ?? .runCat
        privacyMode = defaults.object(forKey: "privacyMode") as? Bool ?? false
        automaticUpdateChecks = defaults.object(forKey: "automaticUpdateChecks") as? Bool ?? true
        typingStatsEnabled = defaults.object(forKey: "typingStatsEnabled") as? Bool ?? false
        codexDefaultAccountName = defaults.string(forKey: "codexDefaultAccountName") ?? StatsL10n.text("codex.settings.default_account")
        codexHomePath = defaults.string(forKey: "codexHomePath") ?? ""
        codexAutoRefresh = defaults.object(forKey: "codexAutoRefresh") as? Bool ?? true
        codexTokenActivityEnabled = defaults.object(forKey: "codexTokenActivityEnabled") as? Bool ?? true
        let savedCodexRefreshInterval = defaults.integer(forKey: "codexRefreshInterval")
        codexRefreshInterval = Self.supportedCodexRefreshIntervals.contains(savedCodexRefreshInterval)
            ? savedCodexRefreshInterval
            : 5
        codexManagedAccounts = Self.loadCodexManagedAccounts(from: defaults.data(forKey: "codexManagedAccounts"))
        networkRefreshInterval = NetworkSamplingPolicy.savedInterval(
            defaults.object(forKey: "networkRefreshInterval"), fallback: NetworkSamplingPolicy.defaultPluggedIn
        )
        networkBatteryRefreshInterval = NetworkSamplingPolicy.savedInterval(
            defaults.object(forKey: "networkBatteryRefreshInterval"), fallback: NetworkSamplingPolicy.defaultBattery
        )
        let savedInterval = defaults.integer(forKey: "refreshInterval")
        refreshInterval = Self.supportedRefreshIntervals.contains(savedInterval) ? savedInterval : 3
        powerSavingMode = defaults.object(forKey: "powerSavingMode") as? Bool ?? false
        manualMonitoringPaused = defaults.object(forKey: "manualMonitoringPaused") as? Bool ?? false
        backgroundMonitoringEnabled = defaults.object(forKey: "backgroundMonitoringEnabled") as? Bool ?? true
        nightMonitoringPauseEnabled = defaults.object(forKey: "nightMonitoringPauseEnabled") as? Bool ?? true
        // Preserve existing users' explicitly selected refresh cadence until
        // they choose the adaptive policy themselves.
        adaptiveSamplingEnabled = defaults.object(forKey: "adaptiveSamplingEnabled") as? Bool ?? false
        nightMonitoringPauseStartSeconds = Self.validDaySeconds(
            defaults.object(forKey: "nightMonitoringPauseStartSeconds") as? Int,
            fallback: 23 * 3_600 + 30 * 60
        )
        nightMonitoringPauseEndSeconds = Self.validDaySeconds(
            defaults.object(forKey: "nightMonitoringPauseEndSeconds") as? Int,
            fallback: 7 * 3_600
        )
        let savedBatteryInterval = defaults.integer(forKey: "batteryRefreshInterval")
        batteryRefreshInterval = Self.supportedRefreshIntervals.contains(savedBatteryInterval) ? savedBatteryInterval : 10
        lowBatterySavingEnabled = defaults.object(forKey: "lowBatterySavingEnabled") as? Bool ?? true
        let savedLowBatteryThreshold = defaults.integer(forKey: "lowBatteryThreshold")
        lowBatteryThreshold = [10, 20, 30].contains(savedLowBatteryThreshold) ? savedLowBatteryThreshold : 20

        let savedLimit = defaults.integer(forKey: "processLimit")
        processLimit = [3, 5, 8, 10, 15].contains(savedLimit) ? savedLimit : 5
        processSort = ProcessSortOption(rawValue: defaults.string(forKey: "processSort") ?? "") ?? .cpu
        launchAtLogin = SMAppService.mainApp.status == .enabled
        sensorHelperEnabled = false
        sensorHelperReachable = false
        sensorHelperChecking = true
        sensorFanAvailable = false
        sensorCPUTemperatureAvailable = false
        sensorGPUTemperatureAvailable = false
        sensorLastReadAt = nil
        sensorHelperVersion = nil
        sensorProtocolVersion = nil
        sensorSignatureMessage = nil
        sensorFanReason = StatsL10n.text("sensor.status.not_checked")
        sensorCPUTemperatureReason = StatsL10n.text("sensor.status.not_checked")
        sensorGPUTemperatureReason = StatsL10n.text("sensor.status.not_checked")
        sensorOperationDiagnostic = nil
        sensorHelperMessage = nil
        // Never restore a forced fan mode merely because the app relaunched.
        // A user must actively select a mode in the current session.
        fanControlMode = .automatic
        fanControlApplying = false
        fanControlMessage = nil
        probeSensorHelper()
    }

    private static func validDaySeconds(_ value: Int?, fallback: Int) -> Int {
        guard let value, (0..<24 * 3_600).contains(value) else { return fallback }
        return value
    }

    func flushCodexTextPersistence() {
        codexTextPersistenceWorkItem?.cancel()
        codexTextPersistenceWorkItem = nil
        defaults.set(codexDefaultAccountName, forKey: "codexDefaultAccountName")
        defaults.set(codexHomePath, forKey: "codexHomePath")
    }

    private func scheduleCodexTextPersistence() {
        codexTextPersistenceWorkItem?.cancel()
        let displayName = codexDefaultAccountName
        let homePath = codexHomePath
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.defaults.set(displayName, forKey: "codexDefaultAccountName")
            self.defaults.set(homePath, forKey: "codexHomePath")
            self.codexTextPersistenceWorkItem = nil
        }
        codexTextPersistenceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }

    private func resolvedCodexDisplayName(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    func moveStatusBarMetricGroup(from sourceIndex: Int, by offset: Int) {
        let destinationIndex = sourceIndex + offset
        guard statusBarMetricOrder.indices.contains(sourceIndex),
              statusBarMetricOrder.indices.contains(destinationIndex) else {
            return
        }
        statusBarMetricOrder.swapAt(sourceIndex, destinationIndex)
    }

    func resetStatusBarMetricOrder() {
        statusBarMetricOrder = StatusBarMetricGroup.allCases
    }

    func resetDashboardModuleOrder() {
        dashboardModuleOrder = DashboardModule.allCases
    }

    private static func validDashboardModuleOrder(_ savedOrder: [String]?) -> [DashboardModule] {
        let savedModules = (savedOrder ?? []).compactMap(DashboardModule.init(rawValue:))
        let uniqueModules = savedModules.reduce(into: [DashboardModule]()) { result, module in
            if !result.contains(module) {
                result.append(module)
            }
        }
        return uniqueModules + DashboardModule.allCases.filter { !uniqueModules.contains($0) }
    }

    static func validStatusBarMetricOrder(_ savedOrder: [String]?) -> [StatusBarMetricGroup] {
        let savedGroups = (savedOrder ?? []).compactMap(StatusBarMetricGroup.init(rawValue:))
        var uniqueGroups = savedGroups.reduce(into: [StatusBarMetricGroup]()) { result, group in
            if !result.contains(group) {
                result.append(group)
            }
        }
        if !uniqueGroups.contains(.logo) { uniqueGroups.insert(.logo, at: 0) }
        return uniqueGroups + StatusBarMetricGroup.allCases.filter { !uniqueGroups.contains($0) }
    }

    func installSensorHelper() {
        runSensorHelperScript(
            named: "install-sensor-helper",
            successMessage: StatsL10n.text("sensor.operation.installed")
        ) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self?.probeSensorHelper()
            }
        }
    }

    func uninstallSensorHelper() {
        sensorProbeGeneration += 1
        runSensorHelperScript(
            named: "uninstall-sensor-helper",
            successMessage: StatsL10n.text("sensor.operation.uninstalled")
        ) { [weak self] in
            self?.sensorHelperEnabled = false
            self?.sensorHelperRepairReason = nil
            self?.sensorHelperReachable = false
            self?.sensorFanAvailable = false
            self?.sensorCPUTemperatureAvailable = false
            self?.sensorGPUTemperatureAvailable = false
            self?.sensorLastReadAt = nil
            self?.sensorHelperVersion = nil
            self?.sensorProtocolVersion = nil
            self?.sensorSignatureMessage = nil
            self?.sensorFanReason = StatsL10n.text("sensor.operation.uninstalled")
            self?.sensorCPUTemperatureReason = StatsL10n.text("sensor.operation.uninstalled")
            self?.sensorGPUTemperatureReason = StatsL10n.text("sensor.operation.uninstalled")
            self?.sensorOperationDiagnostic = nil
        }
    }

    func refreshSensorStatus() {
        probeSensorHelper()
    }

    private func runSensorHelperScript(
        named name: String,
        successMessage: String,
        onSuccess: @escaping () -> Void = {}
    ) {
        guard let scriptURL = Bundle.main.url(forResource: name, withExtension: "sh") else {
            sensorHelperMessage = StatsL10n.text("sensor.operation.script_not_found")
            sensorOperationDiagnostic = StatsL10n.format("sensor.operation.script_missing", name)
            return
        }

        sensorHelperChecking = true
        sensorOperationDiagnostic = nil
        sensorHelperMessage = StatsL10n.text("sensor.operation.in_progress")
        let scriptPath = escapeForAppleScript(scriptURL.path)
        let appPath = escapeForAppleScript(Bundle.main.bundlePath)
        let appleScript = "do shell script \"/bin/bash \" & quoted form of \"\(scriptPath)\" & \" \" & quoted form of \"\(appPath)\" with administrator privileges"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", appleScript]
            let outputPipe = Pipe()
            let errorPipe = Pipe()
            task.standardOutput = outputPipe
            task.standardError = errorPipe
            do {
                try task.run()
                task.waitUntilExit()
                let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let errorOutput = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let diagnostic = Self.sensorOperationOutput(output, errorOutput: errorOutput)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.sensorHelperChecking = false
                    if task.terminationStatus == 0 {
                        self.sensorHelperMessage = successMessage
                        onSuccess()
                    } else {
                        self.sensorOperationDiagnostic = diagnostic ?? StatsL10n.format("sensor.operation.osascript_exit", Int(task.terminationStatus))
                        self.sensorHelperMessage = StatsL10n.format("sensor.operation.failed_with_reason", Self.sensorOperationSummary(self.sensorOperationDiagnostic!))
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.sensorHelperChecking = false
                    self?.sensorOperationDiagnostic = StatsL10n.format("sensor.operation.authorization_launch_failed", error.localizedDescription)
                    self?.sensorHelperMessage = StatsL10n.text("sensor.operation.failed")
                }
            }
        }
    }

    private func probeSensorHelper(retriesRemaining: Int = 3) {
        sensorProbeGeneration += 1
        let generation = sensorProbeGeneration
        sensorHelperChecking = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let installation = SensorHelperInstallationStatus.inspect()
            self?.sensorClient.read { [weak self] values in
                DispatchQueue.main.async {
                    guard let self else { return }
                    guard self.sensorProbeGeneration == generation else { return }
                    let protocolIsCompatible = values.protocolVersion == SensorServiceConstants.protocolVersion
                    let helperIsVerified = values.isHelperReachable && installation.signatureIsValid
                        && installation.clientIsAuthorized && protocolIsCompatible

                    // launchd/SMC may still be starting during the first request.
                    // Retry only verified installations and transient failures.
                    if retriesRemaining > 0, installation.signatureIsValid, installation.clientIsAuthorized,
                       !values.isHelperReachable || (protocolIsCompatible && !values.isAvailable) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                            guard let self, self.sensorProbeGeneration == generation else { return }
                            self.probeSensorHelper(retriesRemaining: retriesRemaining - 1)
                        }
                    }
                    self.sensorHelperChecking = false
                    let repairReason = installation.repairReason(
                        isReachable: values.isHelperReachable,
                        protocolVersion: values.protocolVersion,
                        retriesRemaining: retriesRemaining
                    )
                    self.sensorHelperRepairReason = repairReason
                    self.sensorHelperReachable = values.isHelperReachable
                    self.sensorHelperEnabled = helperIsVerified
                    self.sensorHelperVersion = values.helperVersion
                    self.sensorProtocolVersion = values.protocolVersion
                    self.sensorSignatureMessage = installation.signatureMessage
                    self.sensorFanReason = values.fanReason
                    self.sensorCPUTemperatureReason = values.cpuTemperatureReason
                    self.sensorGPUTemperatureReason = values.gpuTemperatureReason
                    self.sensorFanAvailable = helperIsVerified && values.isAvailable && values.fanRPM != nil
                    self.sensorCPUTemperatureAvailable = helperIsVerified && values.isAvailable && values.cpuTemperature != nil
                    self.sensorGPUTemperatureAvailable = helperIsVerified && values.isAvailable && values.gpuTemperature != nil

                    if let repairReason {
                        self.sensorLastReadAt = nil
                        self.sensorHelperMessage = repairReason.message
                    } else if helperIsVerified && values.isAvailable {
                        self.sensorLastReadAt = Date()
                        self.sensorHelperMessage = StatsL10n.text("sensor.operation.running_verified")
                    } else if !values.isHelperReachable {
                        self.sensorLastReadAt = nil
                        self.sensorHelperMessage = values.diagnosticMessage
                    } else if !protocolIsCompatible {
                        self.sensorLastReadAt = nil
                        self.sensorHelperMessage = StatsL10n.text("sensor.operation.incompatible")
                    } else if !installation.signatureIsValid {
                        self.sensorLastReadAt = nil
                        self.sensorHelperMessage = installation.signatureMessage
                    } else {
                        self.sensorLastReadAt = nil
                        self.sensorHelperMessage = values.diagnosticMessage ?? StatsL10n.text("sensor.smc.unavailable")
                    }
                }
            }
        }
    }

    private static var currentArchitecture: String {
        #if arch(arm64)
        "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        "Intel (x86_64)"
        #else
        StatsL10n.text("sensor.diagnostics.unknown")
        #endif
    }

    func copySensorDiagnostics() {
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? StatsL10n.text("sensor.diagnostics.unknown")
        let helperVersion = sensorHelperVersion ?? StatsL10n.text("sensor.diagnostics.not_read")
        let protocolVersion = sensorProtocolVersion.map(String.init) ?? StatsL10n.text("sensor.diagnostics.not_read")
        let report = StatsL10n.format(
            "sensor.diagnostics.report",
            appVersion,
            ProcessInfo.processInfo.operatingSystemVersionString,
            Self.currentArchitecture,
            StatsL10n.text(sensorHelperEnabled ? "sensor.diagnostics.connected" : "sensor.diagnostics.unavailable_or_unverified"),
            helperVersion,
            protocolVersion,
            SensorServiceConstants.protocolVersion,
            sensorSignatureMessage ?? StatsL10n.text("sensor.diagnostics.not_checked"),
            StatsL10n.text(sensorFanAvailable ? "sensor.diagnostics.available" : "sensor.diagnostics.unavailable"),
            sensorFanReason,
            StatsL10n.text(sensorCPUTemperatureAvailable ? "sensor.diagnostics.available" : "sensor.diagnostics.unavailable"),
            sensorCPUTemperatureReason,
            StatsL10n.text(sensorGPUTemperatureAvailable ? "sensor.diagnostics.available" : "sensor.diagnostics.unavailable"),
            sensorGPUTemperatureReason,
            sensorLastReadAt?.formatted(date: .numeric, time: .standard) ?? StatsL10n.text("sensor.diagnostics.none"),
            sensorOperationDiagnostic.map(Self.sanitizedSensorDiagnostic) ?? StatsL10n.text("sensor.diagnostics.none")
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        sensorHelperMessage = StatsL10n.text("sensor.diagnostics.copied")
    }

    private static func sensorOperationOutput(_ output: Data, errorOutput: Data) -> String? {
        let combined = [output, errorOutput]
            .compactMap { String(data: $0, encoding: .utf8) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return combined.isEmpty ? nil : sanitizedSensorDiagnostic(combined)
    }

    private static func sensorOperationSummary(_ diagnostic: String) -> String {
        let firstLine = diagnostic.split(whereSeparator: \.isNewline).first.map(String.init) ?? diagnostic
        return String(firstLine.prefix(100))
    }

    private static func sanitizedSensorDiagnostic(_ value: String) -> String {
        value.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
        } catch {
            // 未打包、未签名或系统拒绝注册时保持原状态，避免界面显示错误。
            print(StatsL10n.format("settings.system.launch_at_login_error", error.localizedDescription))
        }
    }
}
