import SwiftUI
import AppKit

extension AppSettings {
    func resetToDefaults() {
        FeatureRegistry.shared.reset()
        if launchAtLogin {
            setLaunchAtLogin(false)
        }

        [
            "showGPUStatusItem", "showDiskStatusItem", "showFanStatusItem",
            "themePreference", "showCPU", "showMemory", "showDownload", "showUpload",
            "showCPUCard", "showGPUCard", "showMemoryCard", "showDiskCard",
            "showNetworkCard", "publicNetworkLookupEnabled", "showNetworkApplicationsCard", "showFanCard", "showTypingCard", "showPowerCard", "showProcessesCard",
            "showCodexCard", "showWakaTimeCard", "wakaTimeEnabled", "wakaTimeRange", "dashboardDensity", "showDashboardDeviceInfo", "showTemperatureTags", "showProcessPID", "dashboardModuleOrder", "showCodexStatusItem", "showCPUTemperatureStatusItem", "showGPUTemperatureStatusItem", "showTypingStatusItem", "codexStatusMetric", "codexStatusBarMode", "codexStatusBarAccountLimit", "statusBarMetricOrder",
            "systemStatusBarStyle", "statusBarFontSize", "showStatusBarMetricIcons", "statusBarUsageColorsEnabled", "networkRateUnit", "networkRateDecimalPlaces", "showStatusBarLogo", "statusBarLogoStyle", "statusBarLogoAnimation", "statusBarLogoAnimated", "statusBarStaticLogo", "statusBarRunner", "privacyMode", "automaticUpdateChecks", "typingStatsEnabled", "codexDefaultAccountName", "codexHomePath", "codexAutoRefresh", "codexTokenActivityEnabled", "codexRefreshInterval", "codexManagedAccounts", "powerSavingMode", "manualMonitoringPaused", "backgroundMonitoringEnabled", "nightMonitoringPauseEnabled", "adaptiveSamplingEnabled", "nightMonitoringPauseStartSeconds", "nightMonitoringPauseEndSeconds", "batteryRefreshInterval", "lowBatterySavingEnabled", "lowBatteryThreshold", "processLimit", "processSort", "networkRefreshInterval", "networkBatteryRefreshInterval", "refreshInterval"
        ].forEach { defaults.removeObject(forKey: $0) }

        theme = .system
        showCPU = true
        showMemory = true
        showGPUStatusItem = false
        showDiskStatusItem = false
        showFanStatusItem = false
        showDownload = true
        showUpload = true
        showCPUCard = true
        showGPUCard = true
        showMemoryCard = true
        showDiskCard = true
        showNetworkCard = true
        publicNetworkLookupEnabled = false
        showNetworkApplicationsCard = true
        showFanCard = true
        showTypingCard = true
        showPowerCard = true
        showProcessesCard = true
        showCodexCard = true
        showWakaTimeCard = true
        wakaTimeEnabled = false
        wakaTimeRange = .last7Days
        dashboardDensity = .standard
        showDashboardDeviceInfo = true
        showTemperatureTags = true
        showProcessPID = true
        dashboardModuleOrder = DashboardModule.allCases
        showCodexStatusItem = true
        showCPUTemperatureStatusItem = false
        showGPUTemperatureStatusItem = false
        showTypingStatusItem = false
        codexStatusMetric = .remaining
        codexStatusBarMode = .defaultAccount
        codexStatusBarAccountLimit = 3
        statusBarMetricOrder = StatusBarMetricGroup.allCases
        systemStatusBarStyle = .compact
        statusBarFontSize = .standard
        showStatusBarMetricIcons = true
        statusBarUsageColorsEnabled = false
        networkRateUnit = .automatic
        networkRateDecimalPlaces = 1
        showStatusBarLogo = true
        statusBarLogoAnimated = true
        statusBarStaticLogo = .orbit
        statusBarLogoAnimation = true
        statusBarRunner = .runCat
        privacyMode = false
        automaticUpdateChecks = true
        typingStatsEnabled = false
        codexDefaultAccountName = StatsL10n.text("codex.settings.default_account")
        codexHomePath = ""
        codexAutoRefresh = true
        codexTokenActivityEnabled = true
        codexRefreshInterval = 5
        codexManagedAccounts = []
        refreshInterval = 3
        networkRefreshInterval = NetworkSamplingPolicy.defaultPluggedIn
        networkBatteryRefreshInterval = NetworkSamplingPolicy.defaultBattery
        powerSavingMode = false
        manualMonitoringPaused = false
        backgroundMonitoringEnabled = true
        nightMonitoringPauseEnabled = true
        adaptiveSamplingEnabled = false
        nightMonitoringPauseStartSeconds = 23 * 3_600 + 30 * 60
        nightMonitoringPauseEndSeconds = 7 * 3_600
        batteryRefreshInterval = 10
        lowBatterySavingEnabled = true
        lowBatteryThreshold = 20
        processLimit = 5
        processSort = .cpu
    }

}
