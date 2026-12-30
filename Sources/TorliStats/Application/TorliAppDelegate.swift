import AppKit
import Combine
import SwiftUI

final class TorliAppDelegate: NSObject, NSApplicationDelegate {
    // Shared state for the feature extensions; launch wiring stays in this file.
    var statusItem: NSStatusItem!
    let dashboardPanel = DashboardPanel()
    var localOutsideClickMonitor: Any?
    var globalOutsideClickMonitor: Any?
    let settings: AppSettings
    let monitoringPauseController: MonitoringPauseController
    let store: MetricsStore
    let codexUsageStore: CodexAccountsUsageStore
    let codexTokenActivityService: CodexTokenActivityService
    let wakaTimeUsageStore: WakaTimeUsageStore
    var deckManager: DeckManager?
    let typingStats = TypingStatsService()
    let updateChecker = AppUpdateChecker()
    var announcedUpdateVersion: String?
    var settingsWindow: NSWindow?
    var statisticsDetailsWindow: NSWindow?
    var typingStatusUpdateWorkItem: DispatchWorkItem?
    var lastTypingStatusUpdate = Date.distantPast
    private var cancellables = Set<AnyCancellable>()
    var statusBarCache = StatusBarCache()
    var statusFrameCache: StatusBarFrameCache?
    var statusLogoAnimator: StatusBarLogoAnimator?
    private var codexSettingsUpdateWorkItem: DispatchWorkItem?
    var popoverSizeUpdateWorkItem: DispatchWorkItem?
    var measuredHeightUpdateWorkItem: DispatchWorkItem?
    private var pendingCodexDefaultRefresh = false
    var appliedStatusLogoConfiguration: StatusBarLogoConfiguration?
    private var didPresentSensorRepair = false

    override init() {
        let appSettings = AppSettings()
        settings = appSettings
        monitoringPauseController = MonitoringPauseController(settings: appSettings)
        store = MetricsStore(refreshInterval: appSettings.refreshInterval, startsMonitoring: !monitoringPauseController.isPaused)
        store.setMonitoringPauseState(monitoringPauseController.isPaused, message: nil)
        codexUsageStore = CodexAccountsUsageStore(
            configurationsProvider: { appSettings.codexAccounts },
            refreshSettingsProvider: { appSettings.codexRefreshSettings },
            automaticRefreshPaused: monitoringPauseController.isPaused
        )
        codexTokenActivityService = CodexTokenActivityService(homePaths: { [appSettings.codexHomePath] })
        wakaTimeUsageStore = WakaTimeUsageStore(
            apiKeyProvider: { try WakaTimeKeychain.readOAuthToken() },
            interactiveCredentialProvider: { try WakaTimeKeychain.readOAuthToken(allowInteraction: true) },
            rangeProvider: { appSettings.wakaTimeRange },
            historyEnabled: FeatureRegistry.shared.statistics != nil
        )
        super.init()
        store.setProcessLimit(settings.processLimit)
        store.setProcessSort(settings.processSort)
        store.setPowerSavingMode(settings.powerSavingMode)
        store.setPowerPolicy(
            batteryRefreshInterval: settings.batteryRefreshInterval,
            enablesLowBatterySaving: settings.lowBatterySavingEnabled,
            lowBatteryThreshold: settings.lowBatteryThreshold
        )
        store.setSensorHelperEnabled(settings.sensorHelperEnabled)
        updateMetricsCollectionRequirements()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NotesAppBridge.shared.delegate = self

        if NotesSettings.notesDeckEnabled {
            startNotesDeckIfNeeded()
        }

        guard installStatusItem() else { return }

        dashboardPanel.dashboardContentSize = NSSize(
            width: DashboardView.panelWidth,
            height: min(
                DashboardView.preferredHeight(
                    for: settings,
                    codexAccountCount: codexUsageStore.accounts.filter(\.isDashboardVisible).count
                ),
                DashboardView.maximumPopoverHeight
            )
        )
        dashboardPanel.makeContentViewController = { [weak self] in
            self?.makeDashboardController()
        }
        updatePopoverSize()

        store.onDisplayChange = { [weak self] change in
            guard let self else { return }
            if change == .network {
                if self.settings.showUpload || self.settings.showDownload {
                    self.updateStatusTitle(self.store.statusLine, reuse: true, networkOnly: true)
                }
                return
            }
            if change == .disk && !self.settings.showDiskStatusItem { return }
            if change == .system { self.updateStatusBarLogoSpeed() }
            self.updateStatusTitle(self.store.statusLine, reuse: true)
            guard change == .system || change == .sensors else { return }
            self.settings.updateFanCoolingTarget(
                cpuTemperature: self.store.cpuTemperature,
                gpuTemperature: self.store.gpuTemperature,
                cpuUsage: self.store.cpu
            )
            self.settings.updateFanControlTransition(
                currentRPM: self.store.fanRPM,
                maximumRPM: self.store.fanMaxRPM
            )
        }

        // Each setting owns only the work it affects. This prevents harmless
        // layout and appearance edits from restarting metric sampling, probing
        // the sensor helper, or synchronizing Codex accounts.
        observeSetting(settings.$theme) { $0.applyTheme() }

        observeSetting(settings.$networkRefreshInterval) { $0.updateNetworkPolicy() }
        observeSetting(settings.$networkBatteryRefreshInterval) { $0.updateNetworkPolicy() }
        observeSetting(settings.$refreshInterval) { $0.store.setRefreshInterval($0.settings.refreshInterval) }
        observeSetting(settings.$processLimit) { $0.store.setProcessLimit($0.settings.processLimit) }
        observeSetting(settings.$processSort) { $0.store.setProcessSort($0.settings.processSort) }
        observeSetting(settings.$powerSavingMode) {
            $0.store.setPowerSavingMode($0.settings.powerSavingMode)
            $0.updateStatusBarLogoSpeed()
        }
        observeSetting(settings.$manualMonitoringPaused) { $0.monitoringPauseController.updateManualPause() }
        observeSetting(settings.$backgroundMonitoringEnabled) { $0.monitoringPauseController.updateBackgroundMonitoring() }
        observeSetting(settings.$nightMonitoringPauseEnabled) { $0.monitoringPauseController.updateSchedule() }
        observeSetting(settings.$adaptiveSamplingEnabled) { $0.monitoringPauseController.updateSchedule() }
        observeSetting(settings.$nightMonitoringPauseStartSeconds) { $0.monitoringPauseController.updateSchedule() }
        observeSetting(settings.$nightMonitoringPauseEndSeconds) { $0.monitoringPauseController.updateSchedule() }
        observeSetting(settings.$batteryRefreshInterval) { $0.applyPowerPolicy() }
        observeSetting(settings.$lowBatterySavingEnabled) { $0.applyPowerPolicy() }
        observeSetting(settings.$lowBatteryThreshold) { $0.applyPowerPolicy() }
        // The startup probe can finish before applicationDidFinishLaunching.
        // Replay its current result instead of dropping the initial value.
        settings.$sensorHelperEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.store.setSensorHelperEnabled(enabled)
            }
            .store(in: &cancellables)
        DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsUnlocked"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.presentSensorRepairIfNeeded(self.settings.sensorHelperRepairReason)
            }
            .store(in: &cancellables)
        settings.$sensorHelperRepairReason
            .receive(on: DispatchQueue.main)
            .sink { [weak self] reason in
                guard let self else { return }
                self.updateStatusTitle(self.store.statusLine)
                self.presentSensorRepairIfNeeded(reason)
            }
            .store(in: &cancellables)
        observeSetting(settings.$sensorHelperChecking) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$fanControlMode) { $0.updateMetricsCollectionRequirements() }
        observeSetting(settings.$showGPUCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$typingStatsEnabled) { app in
            app.typingStats.setEnabled(app.settings.typingStatsEnabled)
            app.updateStatusTitle(app.store.statusLine)
        }

        observeSetting(settings.$showCPUCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showMemoryCard) { $0.updatePopoverSize() }
        observeSetting(settings.$showDiskCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showNetworkCard) { app in
            app.updateNetworkPolicy()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showNetworkApplicationsCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showFanCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showTypingCard) { $0.updatePopoverSize() }
        observeSetting(settings.$showPowerCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showProcessesCard) { app in
            app.updateMetricsCollectionRequirements()
            app.updatePopoverSize()
        }
        observeSetting(settings.$showCodexCard) { app in
            app.updatePopoverSize()
            app.codexUsageStore.synchronize()
            app.codexTokenActivityService.setEnabled(app.settings.codexTokenActivityEnabled && app.settings.showCodexCard)
        }
        observeSetting(settings.$codexTokenActivityEnabled) { app in
            app.codexTokenActivityService.setEnabled(app.settings.codexTokenActivityEnabled && app.settings.showCodexCard)
            app.updatePopoverSize()
        }
        observeSetting(settings.$showWakaTimeCard) { $0.updatePopoverSize() }
        observeSetting(settings.$dashboardDensity) { $0.updatePopoverSize() }
        observeSetting(settings.$showDashboardDeviceInfo) { $0.updatePopoverSize() }
        observeSetting(settings.$showTemperatureTags) { $0.updatePopoverSize() }
        observeSetting(settings.$showProcessPID) { $0.updatePopoverSize() }
        observeSetting(settings.$dashboardModuleOrder) { $0.updatePopoverSize() }

        observeSetting(settings.$showCPU) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$showMemory) { $0.updateStatusTitle($0.store.statusLine) }
        for setting in [settings.$showGPUStatusItem, settings.$showDiskStatusItem, settings.$showFanStatusItem] {
            observeSetting(setting) { app in
                app.updateMetricsCollectionRequirements()
                app.updateStatusTitle(app.store.statusLine)
            }
        }
        for publisher in [settings.$showDownload, settings.$showUpload] {
            observeSetting(publisher) { app in
                app.updateNetworkPolicy()
                app.updateStatusTitle(app.store.statusLine)
            }
        }
        observeSetting(settings.$showCodexStatusItem) { app in
            app.codexUsageStore.synchronize()
            app.updateStatusTitle(app.store.statusLine)
        }
        observeSetting(settings.$showCPUTemperatureStatusItem) { app in
            app.updateMetricsCollectionRequirements()
            app.updateStatusTitle(app.store.statusLine)
        }
        observeSetting(settings.$showGPUTemperatureStatusItem) { app in
            app.updateMetricsCollectionRequirements()
            app.updateStatusTitle(app.store.statusLine)
        }
        observeSetting(settings.$showTypingStatusItem) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$codexStatusMetric) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$codexStatusBarMode) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$codexStatusBarAccountLimit) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$statusBarMetricOrder) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$systemStatusBarStyle) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$statusBarFontSize) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$showStatusBarMetricIcons) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$statusBarUsageColorsEnabled) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$networkRateUnit) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$networkRateDecimalPlaces) { $0.updateStatusTitle($0.store.statusLine) }
        settings.$privacyMode.sink { SpeedTestService.shared.setPrivacy($0) }.store(in: &cancellables)
        observeSetting(settings.$privacyMode) { $0.updateStatusTitle($0.store.statusLine) }
        observeSetting(settings.$showStatusBarLogo) { $0.updateStatusBarLogo() }
        observeSetting(settings.$statusBarLogoAnimation) { $0.updateStatusBarLogoSpeed() }
        observeSetting(settings.$statusBarLogoAnimated) { $0.updateStatusBarLogo() }
        observeSetting(settings.$statusBarStaticLogo) { $0.updateStatusBarLogo() }
        observeSetting(settings.$statusBarRunner) { $0.updateStatusBarLogo() }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBarLogo() }
            .store(in: &cancellables)

        observeSetting(settings.$wakaTimeEnabled) { app in
            app.wakaTimeUsageStore.synchronize(isEnabled: app.settings.wakaTimeEnabled)
        }
        observeSetting(settings.$wakaTimeRange) { $0.wakaTimeUsageStore.refresh(allowCredentialInteraction: false) }

        observeSetting(settings.$codexDefaultAccountName) { $0.scheduleCodexSettingsUpdate() }
        observeSetting(settings.$codexHomePath) { app in
            app.scheduleCodexSettingsUpdate(refreshDefaultAccount: true)
            app.codexTokenActivityService.refresh()
        }
        observeSetting(settings.$codexAutoRefresh) { $0.codexUsageStore.synchronize() }
        observeSetting(settings.$codexRefreshInterval) { $0.codexUsageStore.synchronize() }
        observeSetting(settings.$codexManagedAccounts) { app in
            app.codexUsageStore.synchronize()
        }


        FeatureRegistry.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .map { FeatureRegistry.shared.features.map { "\($0.id):\($0.isEnabled):\($0.estimatedHeight)" } }
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self, self.dashboardPanel.isShown else { return }
                self.schedulePopoverSizeUpdate()
            }
            .store(in: &cancellables)

        wakaTimeUsageStore.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.dashboardPanel.isShown else { return }
                self.schedulePopoverSizeUpdate()
            }
            .store(in: &cancellables)

        typingStats.$todayKeyCount.removeDuplicates().map { _ in () }
            .merge(with: typingStats.$permissionStatus.removeDuplicates().map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.scheduleTypingStatusUpdate()
            }
            .store(in: &cancellables)

        codexUsageStore.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.updateStatusTitle(self.store.statusLine, reuse: true)
                }
            }
            .store(in: &cancellables)

        monitoringPauseController.onSamplingModeChanged = { [weak self] mode in
            self?.applyMonitoringMode(mode)
        }
        applyMonitoringMode(monitoringPauseController.mode)
        monitoringPauseController.start()

        updateStatusBarLogo()
        typingStats.setEnabled(settings.typingStatsEnabled)
        codexTokenActivityService.setMonitoringPaused(monitoringPauseController.isPaused)
        codexTokenActivityService.setEnabled(settings.codexTokenActivityEnabled && settings.showCodexCard)
        wakaTimeUsageStore.start(isEnabled: settings.wakaTimeEnabled)
        updateStatusTitle(store.statusLine)
        if !monitoringPauseController.isPaused {
            checkForUpdatesIfNeeded()
        }
        TorliApplication.instanceController?.whenReady { [weak self] in
            self?.showExistingApplication()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        TorliApplication.instanceController?.requestActivation()
        return false
    }

    private func makeDashboardController() -> NSViewController {
        let dashboardController = NSHostingController(
            rootView: DashboardView(
                store: store,
                settings: settings,
                codexUsageStore: codexUsageStore,
                codexTokenActivityService: codexTokenActivityService,
                wakaTimeUsageStore: wakaTimeUsageStore,
                typingStats: typingStats,
                onCodexDisplayCountChange: { [weak self] count in
                    self?.updatePopoverSize(codexAccountCount: count)
                },
                onTypingDetails: { [weak self] in
                    self?.showStatisticsDetails(initialTab: .typing)
                },
                onWakaTimeDetails: { [weak self] in
                    self?.showStatisticsDetails(initialTab: .development)
                },
                onTypingPermission: { [weak self] in
                    self?.typingStats.openInputMonitoringSettings()
                },
                onOpenSettings: { [weak self] category in
                    SettingsNavigation.shared.selectedCategory = category
                    self?.openSettings()
                },
                onTabChange: { [weak self] in self?.schedulePopoverSizeUpdate() },
                onMeasuredHeightChange: { [weak self] height in self?.applyMeasuredPopoverHeight(height) }
            )
        )
        dashboardController.view.wantsLayer = true
        dashboardController.view.layer?.cornerRadius = DashboardLayout.popoverCornerRadius
        dashboardController.view.layer?.cornerCurve = .continuous
        dashboardController.view.layer?.masksToBounds = true
        return dashboardController
    }

    @discardableResult
    private func installStatusItem() -> Bool {
        if statusItem != nil { return statusItem.button != nil }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return false }
        configureStatusButton(button)
        return true
    }

    func configureStatusButton(_ button: NSStatusBarButton) {
        button.target = self
        button.action = #selector(handleStatusItemClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Torli Stats"
    }

    private func observeSetting<P: Publisher>(
        _ publisher: P,
        perform action: @escaping (TorliAppDelegate) -> Void
    ) where P.Failure == Never {
        publisher
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                action(self)
            }
            .store(in: &cancellables)
    }

    private func applyTheme() {
        settingsWindow?.appearance = settings.theme.windowAppearance
        settingsWindow?.backgroundColor = .clear
        LibraryWindow.shared.applyAppearance(settings.theme.windowAppearance)
        statisticsDetailsWindow?.appearance = settings.theme.windowAppearance
        statisticsDetailsWindow?.backgroundColor = AppColors.backgroundNSColor
        updateStatusTitle(store.statusLine)
    }

    private func presentSensorRepairIfNeeded(_ reason: SensorHelperRepairReason?) {
        guard let reason, !didPresentSensorRepair, !MonitoringPauseController.sessionIsLocked else { return }
        didPresentSensorRepair = true
        let alert = NSAlert()
        alert.messageText = StatsL10n.text("sensor.repair.title")
        alert.informativeText = reason.message
        alert.addButton(withTitle: StatsL10n.text("sensor.repair.open_settings"))
        alert.addButton(withTitle: StatsL10n.text("sensor.repair.later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            SettingsNavigation.shared.selectedCategory = .monitoring
            openSettings()
        }
    }

    private func applyMonitoringMode(_ mode: MonitoringSamplingMode) {
        let paused = mode.isPaused
        store.setMonitoringPauseState(paused, message: monitoringPauseMessage(for: mode))
        store.setAdaptiveLowFrequency(mode == .lowFrequency)
        // External requests and input monitoring pause only for hard-stop
        // states. Idle low-frequency mode affects local metric sampling only.
        codexUsageStore.setAutomaticRefreshPaused(paused)
        codexTokenActivityService.setMonitoringPaused(paused)
        wakaTimeUsageStore.setAutomaticRefreshPaused(paused)
        typingStats.setMonitoringPaused(paused)
        statusLogoAnimator?.setPaused(mode != .realtime)
        updateStatusTitle(store.statusLine)
        if !paused {
            checkForUpdatesIfNeeded()
        }
    }

    private func monitoringPauseMessage(for mode: MonitoringSamplingMode) -> String? {
        guard case let .paused(reason) = mode else { return nil }
        switch reason {
        case .manual:
            return StatsL10n.text("monitoring.pause_resume.manual")
        case .dashboardClosed:
            return StatsL10n.text("monitoring.pause_resume.dashboard_closed")
        case .nightSchedule:
            let seconds = settings.nightMonitoringPauseEndSeconds
            return StatsL10n.format("monitoring.pause_until", seconds / 3_600, (seconds % 3_600) / 60)
        case .systemSleep:
            return StatsL10n.text("monitoring.pause_resume.system_sleep")
        case .displaySleep:
            return StatsL10n.text("monitoring.pause_resume.display_sleep")
        case .screenLocked:
            return StatsL10n.text("monitoring.pause_resume.screen_locked")
        }
    }

    private func updateNetworkPolicy() {
        store.setNetworkPolicy(NetworkSamplingPolicy(
            pluggedIn: settings.networkRefreshInterval,
            battery: settings.networkBatteryRefreshInterval,
            statusVisible: settings.showUpload || settings.showDownload,
            cardEnabled: settings.showNetworkCard,
            dashboardVisible: dashboardPanel.isShown
        ))
    }

    func updateMetricsCollectionRequirements() {
        updateNetworkPolicy()
        let dashboardVisible = dashboardPanel.isShown
        store.setGPUMonitoring(card: settings.showGPUCard, dashboardVisible: dashboardVisible,
                               statusItem: settings.showGPUStatusItem)
        store.setLowFrequencyMonitoring(
            disk: settings.showDiskStatusItem || (dashboardVisible && settings.showDiskCard),
            bluetooth: dashboardVisible && settings.showPowerCard,
            processes: dashboardVisible && settings.showProcessesCard,
            sensorReadings: (dashboardVisible && (settings.showCPUCard || settings.showGPUCard || settings.showFanCard))
                || settings.showCPUTemperatureStatusItem || settings.showGPUTemperatureStatusItem
                || settings.showFanStatusItem || settings.fanControlMode != .automatic
        )
        store.setNetworkApplicationMonitoring(dashboardVisible && settings.showNetworkApplicationsCard)
    }

    private func applyPowerPolicy() {
        updateStatusBarLogoSpeed()
        store.setPowerPolicy(
            batteryRefreshInterval: settings.batteryRefreshInterval,
            enablesLowBatterySaving: settings.lowBatterySavingEnabled,
            lowBatteryThreshold: settings.lowBatteryThreshold
        )
    }

    private func scheduleCodexSettingsUpdate(refreshDefaultAccount: Bool = false) {
        pendingCodexDefaultRefresh = pendingCodexDefaultRefresh || refreshDefaultAccount
        codexSettingsUpdateWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let shouldRefreshDefaultAccount = self.pendingCodexDefaultRefresh
            self.pendingCodexDefaultRefresh = false
            self.codexSettingsUpdateWorkItem = nil
            if shouldRefreshDefaultAccount {
                self.codexUsageStore.refresh(accountID: CodexAccountConfiguration.defaultAccountID)
            } else {
                self.codexUsageStore.synchronize()
            }
        }
        codexSettingsUpdateWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }

    deinit {
        stopOutsideClickMonitors()
        popoverSizeUpdateWorkItem?.cancel()
    }
}
