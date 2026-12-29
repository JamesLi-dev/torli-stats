import AppKit
import SwiftUI
import TorliStatsShared

private enum DashboardLayoutBlock: Identifiable {
    case metrics([DashboardModule])
    case module(DashboardModule)

    var id: String {
        switch self {
        case let .metrics(modules): return "metrics-\(modules.map(\.rawValue).joined(separator: "-"))"
        case let .module(module): return "module-\(module.rawValue)"
        }
    }
}

private struct DashboardHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct DashboardContentSize: Equatable {
    let tab: String
    let height: CGFloat
}
private struct DashboardContentHeightKey: PreferenceKey {
    static var defaultValue: DashboardContentSize? = nil
    static func reduce(value: inout DashboardContentSize?, nextValue: () -> DashboardContentSize?) { value = nextValue() ?? value }
}

struct DashboardView: View {
    static let panelWidth: CGFloat = 360
    static let maximumPopoverHeight: CGFloat = 820

    @AppStorage("dashboardSelectedTab") private var selectedTab = "monitoring"
    @ObservedObject private var network = NetworkConnectionStore.shared
    @ObservedObject private var speedTest = SpeedTestService.shared
    @State private var selectedDetail: MetricDetail?
    @State private var headerHeight: CGFloat = 0
    @State private var measuredContent: DashboardContentSize?
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var features = FeatureRegistry.shared
    let store: MetricsStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var codexUsageStore: CodexAccountsUsageStore
    @ObservedObject var codexTokenActivityService: CodexTokenActivityService
    @ObservedObject var wakaTimeUsageStore: WakaTimeUsageStore
    @ObservedObject var typingStats: TypingStatsService
    let onCodexDisplayCountChange: (Int) -> Void
    let onTypingDetails: () -> Void
    let onWakaTimeDetails: () -> Void
    var onTypingPermission: () -> Void = {}
    var onOpenSettings: (SettingsCategory) -> Void = { _ in }
    var onTabChange: () -> Void = {}
    var onMeasuredHeightChange: (CGFloat) -> Void = { _ in }

    private var moduleSpacing: CGFloat {
        DashboardLayout.moduleSpacing(for: settings.dashboardDensity)
    }

    private var metricGridSpacing: CGFloat {
        moduleSpacing
    }

    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: metricGridSpacing),
            GridItem(.flexible(), spacing: metricGridSpacing)
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: moduleSpacing) {
                if settings.showDashboardDeviceInfo {
                    MetricObservationContent {
                        DeviceInfoView(
                            info: store.deviceInfo,
                            isPrivacyMode: settings.privacyMode,
                            density: settings.dashboardDensity
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                dashboardTabs
            }
            .padding(.horizontal, settings.dashboardDensity == .compact ? AppMetrics.compactPadding : AppMetrics.contentPadding)
            .padding(.top, settings.dashboardDensity == .compact ? AppMetrics.compactPadding : AppMetrics.contentPadding)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: DashboardHeaderHeightKey.self, value: proxy.size.height)
            })

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: moduleSpacing) {
                    MetricObservationContent {
                        if store.isMonitoringPaused || store.isAdaptiveLowFrequency {
                            HStack(spacing: 6) {
                                Image(systemName: store.isMonitoringPaused ? "moon.zzz.fill" : "leaf.fill")
                                Text(monitoringStatusMessage)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(monitoringStatusColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(monitoringStatusColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(monitoringStatusColor.opacity(0.16), lineWidth: 0.6)
                            }
                        }
                    }

                    if layoutBlocks.isEmpty {
                        VStack(spacing: 10) {
                            Text(StatsL10n.text("dashboard.tab.empty"))
                                .font(.caption).foregroundStyle(.secondary)
                            Button(StatsL10n.text("dashboard.tab.settings")) {
                                if activeTab.hasPrefix("feature:") {
                                    onOpenSettings(.feature(String(activeTab.dropFirst(8))))
                                } else {
                                    onOpenSettings(.dashboard)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                    }
                    ForEach(layoutBlocks) { block in
                        switch block {
                        case let .metrics(modules):
                            LazyVGrid(columns: columns, spacing: metricGridSpacing) {
                                ForEach(modules) { module in
                                    MetricObservationContent { metricCard(for: module) }
                                }
                            }
                        case let .module(module):
                            MetricObservationContent { moduleView(for: module) }
                        }
                    }
                }
                .padding(.horizontal, settings.dashboardDensity == .compact ? AppMetrics.compactPadding : AppMetrics.contentPadding)
                .padding(.top, moduleSpacing)
                .padding(.bottom, settings.dashboardDensity == .compact ? AppMetrics.compactPadding : AppMetrics.contentPadding)
                .frame(width: Self.panelWidth, alignment: .top)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: DashboardContentHeightKey.self,
                        value: DashboardContentSize(tab: activeTab, height: proxy.size.height))
                })
            }
            .id(activeTab)
        }
        .onAppear {
            if selectedTab != activeTab { selectedTab = activeTab }
        }
        .onChange(of: selectedTab) { _, _ in
            selectedDetail = nil
            onTabChange()
        }
        .onChange(of: [settings.showNetworkCard, settings.showMemoryCard, settings.showDiskCard,
                       settings.showCPUCard, settings.showGPUCard, settings.showFanCard, settings.showPowerCard]) { _, _ in
            selectedDetail = nil
        }
        .onPreferenceChange(DashboardHeaderHeightKey.self) { height in
            headerHeight = height
            reportMeasuredHeight()
        }
        .onPreferenceChange(DashboardContentHeightKey.self) { measurement in
            guard let measurement, measurement.tab == activeTab else { return }
            measuredContent = measurement
            reportMeasuredHeight()
        }
        .onChange(of: DashboardTab.available.map(\.id)) { _, _ in
            if selectedTab != activeTab { selectedTab = activeTab }
        }
        .frame(width: Self.panelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(panelSurface)
        .overlayPreferenceValue(MetricBadgeAnchors.self) { anchors in
            if let detail = selectedDetail, let anchor = anchors[detail],
               detail != .network || network.connection != nil {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle()).onTapGesture { selectedDetail = nil }
                    detailBubble(detail, anchor: proxy[anchor], panelSize: proxy.size)
                }
            }
        }
        .clipShape(DashboardLayout.popoverShape)
        .preferredColorScheme(settings.theme.colorScheme)
    }

    @ViewBuilder
    private func detailBubble(_ detail: MetricDetail, anchor: CGRect, panelSize: CGSize) -> some View {
        switch detail {
        case .speedTest:
            SpeedTestBubble(anchor: anchor, panelSize: panelSize, service: speedTest) {
                selectedDetail = nil
                SettingsNavigation.shared.speedHistoryRequest = UUID()
                onOpenSettings(.speedTest)
            }
        case .network:
            if let connection = network.connection {
                NetworkDetailsBubble(
                    anchor: anchor, panelSize: panelSize, connection: connection,
                    store: network, privacy: settings.privacyMode,
                    autoLookup: settings.publicNetworkLookupEnabled && !store.isMonitoringPaused
                )
                .id(network.revision)
            }
        case .memory:
            MemoryDetailsBubble(anchor: anchor, panelSize: panelSize, breakdown: store.memoryBreakdown,
                                paused: store.isMonitoringPaused)
        case .cpu:
            CPUDetailsBubble(anchor: anchor, panelSize: panelSize, chip: store.deviceInfo.cpuModel,
                             load: store.cpuBreakdown, cores: .current)
        case .gpu:
            GPUDetailsBubble(anchor: anchor, panelSize: panelSize, paused: store.isMonitoringPaused)
        case .fan:
            FanDetailsBubble(anchor: anchor, panelSize: panelSize, fans: store.fanReadings,
                             rpm: store.fanRPM, maximum: store.fanMaxRPM, mode: settings.fanControlMode,
                             thermal: store.battery.thermalState)
        case .power, .cycles:
            PowerDetailsBubble(anchor: anchor, panelSize: panelSize, paused: store.isMonitoringPaused)
        case .disk:
            DiskDetailsBubble(anchor: anchor, panelSize: panelSize, paused: store.isMonitoringPaused)
        }
    }

    private func reportMeasuredHeight() {
        guard headerHeight > 0, let measuredContent, measuredContent.tab == activeTab,
              measuredContent.height > 0 else { return }
        onMeasuredHeightChange(headerHeight + measuredContent.height)
    }

    private var dashboardTabs: some View {
        HStack(spacing: 3) {
            ForEach(DashboardTab.available) { tab in
                let selected = tab.id == activeTab
                Button {
                    selectedTab = tab.id
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tabIcon(for: tab.id))
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.72))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .dashboardCardSurface()
    }

    private func tabIcon(for id: String) -> String {
        switch id {
        case "monitoring": return "waveform.path.ecg"
        case "statistics": return "chart.bar"
        default:
            guard id.hasPrefix("feature:") else { return "square.grid.2x2" }
            return FeatureRegistry.shared.feature(String(id.dropFirst(8)))?.systemImage ?? "square.grid.2x2"
        }
    }

    private var activeTab: String {
        DashboardTab.resolvedID(selectedTab)
    }

    private var usesDarkGlass: Bool {
        settings.theme == .dark || (settings.theme == .system && colorScheme == .dark)
    }

    private var monitoringStatusColor: Color {
        store.isMonitoringPaused ? DashboardPalette.quotaWarning : DashboardPalette.quotaSuccess
    }

    @ViewBuilder
    private var panelSurface: some View {
        if usesDarkGlass {
            DashboardLayout.popoverShape
                .fill(.regularMaterial)
                .overlay {
                    DashboardLayout.popoverShape
                        .fill(AppColors.background.opacity(0.16))
                        .allowsHitTesting(false)
                }
        } else {
            // Keep the light material neutral: the surface adds depth without
            // introducing a blue cast that competes with metric status colors.
            DashboardLayout.popoverShape
                .fill(.thinMaterial)
                .overlay {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.52),
                            AppColors.card.opacity(0.26),
                            Color.primary.opacity(0.025)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(DashboardLayout.popoverShape)
                    .allowsHitTesting(false)
                }
                .overlay {
                    DashboardLayout.popoverShape
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.82),
                                    Color.white.opacity(0.38),
                                    Color.black.opacity(0.08)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                        .allowsHitTesting(false)
                }
        }
    }

    private var monitoringStatusMessage: String {
        if store.isAdaptiveLowFrequency {
            return StatsL10n.text("dashboard.low_impact_sampling")
        }
        return store.monitoringPauseMessage ?? StatsL10n.text("dashboard.monitoring_paused")
    }

    private var layoutBlocks: [DashboardLayoutBlock] {
        var blocks: [DashboardLayoutBlock] = []
        var metricBuffer: [DashboardModule] = []

        func flushMetrics() {
            guard !metricBuffer.isEmpty else { return }
            blocks.append(.metrics(metricBuffer))
            metricBuffer.removeAll()
        }

        for module in settings.dashboardModuleOrder where module.dashboardTabID == activeTab && isModuleVisible(module) {
            if module.isMetric {
                metricBuffer.append(module)
            } else {
                flushMetrics()
                blocks.append(.module(module))
            }
        }
        flushMetrics()
        return blocks
    }

    private func isModuleVisible(_ module: DashboardModule) -> Bool {
        switch module {
        case .cpu: return settings.showCPUCard
        case .gpu: return settings.showGPUCard
        case .memory: return settings.showMemoryCard
        case .disk: return settings.showDiskCard
        case .network: return settings.showNetworkCard
        case .networkApplications: return settings.showNetworkApplicationsCard
        case .fan: return settings.showFanCard
        case .typing: return settings.showTypingCard && settings.typingStatsEnabled
        case .power: return settings.showPowerCard
        case .codex:
            return settings.showCodexCard && codexUsageStore.accounts.contains(where: \.isDashboardVisible)
        case .wakatime:
            return settings.showWakaTimeCard && settings.wakaTimeEnabled
        case .feature(let id): return features.feature(id)?.isEnabled ?? false
        case .processes: return settings.showProcessesCard
        }
    }

    @ViewBuilder
    private func metricCard(for module: DashboardModule) -> some View {
        switch module {
        case .cpu:
            MetricCard(title: "CPU", icon: "cpu", value: "\(Int(store.cpu))%", badge: StatsL10n.format("dashboard.cpu_cores", store.cpuPerCore.count), density: settings.dashboardDensity, valueColor: highUsageColor(store.cpu, warning: 70, critical: 90),
                       badgeAction: (.cpu, { selectedDetail = .cpu })) {
                CPUBarChart(values: store.cpuPerCore)
            } footer: {
                if settings.showTemperatureTags {
                    TemperatureTag(value: settings.sensorHelperEnabled ? store.cpuTemperature : nil)
                }
            }
        case .gpu:
            MetricCard(title: "GPU", icon: "display", value: store.gpu.map { "\(Int($0))%" } ?? "—", badge: store.deviceInfo.gpuCores.map { StatsL10n.format("dashboard.gpu_cores", $0) } ?? "—", density: settings.dashboardDensity,
                       badgeAction: (.gpu, { selectedDetail = .gpu })) {
                Sparkline(values: store.gpuHistory, color: AppColors.warning)
            } footer: {
                HStack(spacing: 6) {
                    Text(store.deviceInfo.gpuModel)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if settings.showTemperatureTags {
                        TemperatureTag(value: settings.sensorHelperEnabled ? store.gpuTemperature : nil)
                    }
                }
            }
        case .memory:
            MetricCard(
                title: StatsL10n.text("dashboard.memory"),
                icon: "memorychip",
                value: "\(Int(store.memory))%",
                badge: memoryPressureTitle,
                density: settings.dashboardDensity,
                valueColor: highUsageColor(store.memory, warning: 75, critical: 90),
                badgeColor: memoryPressureColor,
                badgeAction: (.memory, { selectedDetail = .memory })
            ) {
                Sparkline(values: store.memoryHistory, color: AppColors.caution)
            } footer: {
                Text(StatsL10n.format("dashboard.memory_usage", store.memoryUsed, store.memoryTotal))
                    .help(StatsL10n.text("dashboard.memory_usage_help"))
            }
        case .disk:
            let disk = store.disk
            let usage = disk?.usage ?? 0
            MetricCard(
                title: StatsL10n.text("dashboard.disk"), icon: "internaldrive",
                value: disk.map { StatsL10n.format("dashboard.available_space", DiskReader.formatBytes($0.free)) } ?? "—",
                badge: disk.map { DiskReader.formatBytes($0.total) } ?? "—",
                density: settings.dashboardDensity,
                valueColor: highUsageColor(usage, warning: 80, critical: 90),
                badgeAction: (.disk, { selectedDetail = .disk })
            ) {
                DashboardProgressBar(value: usage / 100, tint: DashboardPalette.diskProgress)
            } footer: {
                Text(disk.map { StatsL10n.format("disk.used", DiskReader.formatBytes($0.used), Int($0.usage)) } ?? "—")
            }
        case .network:
            MetricCard(
                title: StatsL10n.text("dashboard.network"),
                icon: "network",
                value: formatRate(store.download),
                badge: network.connection?.kind.title ?? "…",
                density: settings.dashboardDensity,
                badgeAction: (.network, { selectedDetail = .network }),
                speedAction: { selectedDetail = .speedTest }, testing: speedTest.running
            ) {
                NetworkChart(download: store.networkDownloadHistory, upload: store.networkUploadHistory)
            } footer: {
                if speedTest.running {
                    Text(StatsL10n.text("speed.traffic")).minimumScaleFactor(0.72)
                } else {
                    HStack(spacing: 14) {
                        Text("↑  \(formatRate(store.upload))")
                        Text("↓  \(formatRate(store.download))")
                    }
                }
            }
        case .fan:
            let useCompactFanLayout = settings.dashboardDensity == .compact
            let hasFanData = settings.sensorHelperEnabled && store.fanRPM != nil
            // The badge and progress ring always describe the measured fan
            // speed, rather than a selected control strategy or its target.
            let fanFraction: Double? = {
                guard let rpm = store.fanRPM, let maximum = store.fanMaxRPM, maximum > 0 else { return nil }
                return min(1, Double(rpm) / Double(maximum))
            }()
            let fanPercentage = fanFraction.map { $0 * 100 }
            MetricCard(
                title: StatsL10n.text("dashboard.fan"),
                icon: "fanblades.fill",
                value: useCompactFanLayout ? (store.fanRPM.map(String.init) ?? "—") : "",
                badge: (settings.fanControlApplying || settings.fanControlTransitioning)
                    ? StatsL10n.text("fan.control.transitioning")
                    : fanPercentage.map { StatsL10n.format("dashboard.fan_percent", $0) } ?? (useCompactFanLayout ? "RPM" : (hasFanData ? "—" : "")),
                density: settings.dashboardDensity,
                badgeAction: hasFanData ? (.fan, { selectedDetail = .fan }) : nil,
                contentHeight: useCompactFanLayout ? nil : (hasFanData ? 54 : 66)
            ) {
                if !settings.sensorHelperEnabled || store.fanRPM == nil {
                    DashboardEmptyState(
                        icon: "fanblades.fill",
                        message: settings.sensorHelperEnabled
                            ? StatsL10n.text("dashboard.sensor_unavailable")
                            : StatsL10n.text("dashboard.authorize_fan"),
                        action: { onOpenSettings(.monitoring) },
                        actionHelp: StatsL10n.text("sensor.settings.title")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if let rpm = store.fanRPM {
                    let maximum = store.fanMaxRPM ?? 0
                    let fraction = fanFraction ?? (maximum > 0 ? min(1, Double(rpm) / Double(maximum)) : 0)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 9) {
                            DashboardFanRotor(
                                fraction: fraction,
                                tint: maximum > 0 ? fanProgressColor(fraction) : .secondary
                            )
                            HStack(alignment: .lastTextBaseline, spacing: 6) {
                                Text(String(rpm))
                                    .font(.system(size: 25, weight: .bold, design: .rounded))
                                    .contentTransition(.numericText())
                                Text("RPM")
                                    .font(AppTypography.metadata.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, 2)
                        HStack(spacing: 1) {
                            fanModeButton(.automatic, labelKey: "fan.control.automatic")
                            fanModeButton(.cooling, labelKey: "fan.control.cooling")
                            fanModeButton(.maximumCooling, labelKey: "fan.control.maximum_cooling")
                        }
                        .padding(1)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
                        }
                        .disabled(!settings.sensorHelperEnabled || !settings.sensorFanAvailable || settings.fanControlApplying)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } footer: {
                if settings.sensorHelperEnabled,
                   store.fanRPM != nil,
                   let maximum = store.fanMaxRPM,
                   maximum > 0 {
                    Text(StatsL10n.format("dashboard.fan_summary", maximum.formatted()))
                } else {
                    Text(settings.sensorHelperEnabled
                        ? (store.fanRPM == nil ? StatsL10n.text("dashboard.rpm_unavailable") : StatsL10n.text("dashboard.fan_speed"))
                        : StatsL10n.text("dashboard.authorize_fan"))
                }
            }
        case .typing:
            MetricCard(
                title: StatsL10n.text("dashboard.typing"),
                icon: "keyboard",
                value: compactNumber(typingStats.todayKeyCount),
                badge: typingTrendBadge,
                density: settings.dashboardDensity,
                valueColor: typingStats.permissionStatus == .monitoring ? .primary : .secondary,
                isInteractive: true
            ) {
                if settings.dashboardDensity == .standard || settings.dashboardDensity == .detailed {
                    if typingStats.permissionStatus == .monitoring {
                        if let statistics = FeatureRegistry.shared.statistics {
                            statistics.typingTrend(records: typingStats.records(forLastDays: 14))
                        } else {
                            Text(StatisticsFormatting.compactDuration(typingStats.activeSeconds))
                                .font(.title3.bold()).foregroundStyle(.secondary)
                        }
                    } else {
                        DashboardEmptyState(
                            icon: "keyboard",
                            message: typingStats.permissionStatus.description,
                            tint: typingStats.permissionStatus == .needsPermission
                                ? DashboardPalette.quotaWarning
                                : .secondary,
                            action: typingStats.permissionStatus == .needsPermission ? onTypingPermission : nil,
                            actionHelp: StatsL10n.text("settings.system.open_input_monitoring")
                        )
                    }
                }
            } footer: {
                HStack(spacing: 4) {
                    Text(typingStats.permissionStatus == .monitoring
                        ? StatsL10n.format("dashboard.typing_summary", compactNumber(typingStats.todayKeyCount), formatTypingDuration(typingStats.activeSeconds))
                        : typingStats.permissionStatus.description)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(.secondary)
            }
            .contentShape(DashboardLayout.cardShape)
            .onTapGesture(perform: onTypingDetails)
            .help(StatsL10n.text("dashboard.typing_details"))
        case .power, .codex, .wakatime, .feature, .processes, .networkApplications:
            EmptyView()
        }
    }

    @ViewBuilder
    private func moduleView(for module: DashboardModule) -> some View {
        switch module {
        case .power:
            PowerStatusView(
                battery: store.battery,
                bluetoothBatteries: store.bluetoothBatteries,
                isPrivacyMode: settings.privacyMode,
                density: settings.dashboardDensity,
                showDetails: { selectedDetail = $0 }
            )
        case .codex:
            CodexUsageView(
                store: codexUsageStore,
                activityService: codexTokenActivityService,
                showsTokenActivity: settings.codexTokenActivityEnabled,
                isPrivacyMode: settings.privacyMode,
                density: settings.dashboardDensity,
                onDisplayCountChange: onCodexDisplayCountChange,
                onOpenSettings: onOpenSettings
            )
        case .wakatime:
            WakaTimeUsageView(
                store: wakaTimeUsageStore,
                range: settings.wakaTimeRange,
                density: settings.dashboardDensity,
                onDetails: onWakaTimeDetails
            )
        case .feature(let id):
            if let feature = features.feature(id) {
                feature.dashboardView(privacyMode: settings.privacyMode) { onOpenSettings(.feature(id)) }
            }
        case .processes:
            ProcessListView(
                processes: store.processes,
                density: settings.dashboardDensity,
                displayMode: settings.processSort,
                showPID: settings.showProcessPID,
                onDisplayModeChange: { settings.processSort = $0 }
            )
        case .networkApplications:
            NetworkApplicationListView(
                applications: store.networkApplications,
                hasSample: store.hasNetworkApplicationSample,
                density: settings.dashboardDensity
            )
        case .cpu, .gpu, .memory, .disk, .network, .fan, .typing:
            EmptyView()
        }
    }

    static func preferredHeight(for settings: AppSettings, codexAccountCount: Int = 1) -> CGFloat {
        let requested = UserDefaults.standard.string(forKey: "dashboardSelectedTab") ?? "monitoring"
        let tab = DashboardTab.available.contains(where: { $0.id == requested }) ? requested : "monitoring"
        return preferredTabHeight(for: settings, codexAccountCount: codexAccountCount, tab: tab)
    }

    private static func preferredTabHeight(for settings: AppSettings, codexAccountCount: Int, tab: String) -> CGFloat {
        let monitoring = tab == "monitoring"
        let statistics = tab == "statistics"
        let metricCount = [
            monitoring && settings.showCPUCard,
            monitoring && settings.showGPUCard,
            monitoring && settings.showMemoryCard,
            monitoring && settings.showDiskCard,
            monitoring && settings.showNetworkCard,
            monitoring && settings.showFanCard,
            monitoring && settings.showTypingCard && settings.typingStatsEnabled
        ].filter { $0 }.count
        let metricRows = CGFloat((metricCount + 1) / 2)

        let metricCardHeight = DashboardLayout.metricCardHeight(for: settings.dashboardDensity)

        let powerHeight: CGFloat
        let codexBaseHeight: CGFloat
        let processRowCount: Int
        switch settings.dashboardDensity {
        case .compact:
            powerHeight = 68
            codexBaseHeight = 84
            processRowCount = min(settings.processLimit, 3)
        case .standard:
            powerHeight = 92
            codexBaseHeight = 88
            processRowCount = settings.processLimit
        case .detailed:
            powerHeight = 102
            codexBaseHeight = 88
            processRowCount = settings.processLimit
        }

        var blockHeights: [CGFloat] = [32]
        if settings.showDashboardDeviceInfo { blockHeights.append(48) }
        if metricRows > 0 {
            blockHeights.append(
                metricRows * metricCardHeight
                    + max(0, metricRows - 1) * DashboardLayout.moduleSpacing(for: settings.dashboardDensity)
            )
        }
        if monitoring && settings.showPowerCard { blockHeights.append(powerHeight) }
        if statistics && settings.showCodexCard && codexAccountCount > 0 {
            var codexHeight = codexBaseHeight + CGFloat(max(0, (codexAccountCount + 1) / 2 - 1)) * 56
            if settings.codexTokenActivityEnabled { codexHeight += 175 }
            blockHeights.append(codexHeight)
        }
        if statistics && settings.showWakaTimeCard && settings.wakaTimeEnabled {
            if FeatureRegistry.shared.statistics == nil {
                blockHeights.append(95)
            } else {
            switch settings.dashboardDensity {
            case .compact: blockHeights.append(95)
            case .standard: blockHeights.append(210)
            case .detailed: blockHeights.append(280)
            }
            }
        }
        if monitoring && settings.showProcessesCard {
            let processSpacing = processRowCount > 0 ? CGFloat(processRowCount) * 4 : 0
            blockHeights.append(42 + CGFloat(processRowCount) * 20 + processSpacing)
        }
        if monitoring && settings.showNetworkApplicationsCard {
            let rowCount = settings.dashboardDensity == .compact ? 3 : 5
            let rowSpacing = CGFloat(rowCount) * 4
            blockHeights.append(42 + CGFloat(rowCount) * 20 + rowSpacing)
        }

        let padding = settings.dashboardDensity == .compact ? AppMetrics.compactPadding : AppMetrics.contentPadding
        let spacing = CGFloat(max(0, blockHeights.count - 1)) * DashboardLayout.moduleSpacing(for: settings.dashboardDensity)
        var height = CGFloat(padding * 2) + blockHeights.reduce(0, +) + spacing

        // The popover height follows the enabled modules and process count;
        // only the minimum keeps an empty or partially loaded panel usable.
        for feature in FeatureRegistry.shared.features where feature.isEnabled && tab == feature.dashboardTabID {
            height += feature.estimatedHeight + DashboardLayout.moduleSpacing(for: settings.dashboardDensity)
        }
        return max(height, 160)
    }

    private var memoryPressureTitle: String {
        switch store.memoryPressure {
        case .normal: return StatsL10n.text("dashboard.memory_pressure.normal")
        case .warning: return StatsL10n.text("dashboard.memory_pressure.warning")
        case .critical: return StatsL10n.text("dashboard.memory_pressure.critical")
        case .unknown: return StatsL10n.text("dashboard.memory_pressure.unknown")
        }
    }

    private var memoryPressureColor: Color {
        switch store.memoryPressure {
        case .normal: return AppColors.success
        case .warning: return AppColors.warning
        case .critical: return AppColors.critical
        case .unknown: return .secondary
        }
    }

    private func highUsageColor(_ value: Double, warning: Int, critical: Int) -> Color {
        if value >= Double(max(warning, critical)) { return AppColors.critical }
        if value >= Double(min(warning, critical)) { return AppColors.warning }
        return .primary
    }

    private func fanProgressColor(_ fraction: Double) -> Color {
        if fraction >= 0.85 { return AppColors.critical }
        if fraction >= 0.65 { return AppColors.warning }
        return AppColors.success
    }

    private func fanModeButton(_ mode: FanControlMode, labelKey: String) -> some View {
        let selected = settings.fanControlMode == mode
        let tint = fanModeTint(mode)
        return Button { settings.applyFanControl(mode: mode) } label: {
            Text(StatsL10n.text(labelKey))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? tint : .secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        }
        .buttonStyle(AppSelectionButtonStyle(
            isSelected: selected,
            tint: tint,
            cornerRadius: 5,
            horizontalPadding: 3
        ))
    }

    private func fanModeTint(_ mode: FanControlMode) -> Color {
        switch mode {
        case .automatic: return AppColors.accent
        case .cooling, .coolingWarm, .coolingHot: return AppColors.success
        case .maximumCooling: return AppColors.critical
        }
    }

    private func formatRate(_ bytes: Double) -> String {
        if bytes >= 1024 * 1024 { return String(format: "%.1f MB/s", bytes / 1024 / 1024) }
        return String(format: "%.0f KB/s", bytes / 1024)
    }

    private var typingTrendBadge: String {
        let speed = typingStats.keysPerMinute > 0 ? "\(typingStats.keysPerMinute) KPM" : "— KPM"
        return settings.dashboardDensity == .compact ? StatsL10n.format("dashboard.typing_today_badge", speed) : speed
    }

    private func compactNumber(_ value: Int) -> String {
        value >= 1_000 ? String(format: "%.1fk", Double(value) / 1_000) : String(value)
    }

    private func formatTypingDuration(_ value: TimeInterval) -> String {
        let minutes = Int(value) / 60
        return minutes >= 60 ? StatsL10n.format("statistics.duration", minutes / 60, minutes % 60) : StatsL10n.format("statistics.minutes", minutes)
    }
}

struct DashboardStatusSurface<Content: View>: View {
    let tint: Color
    let content: Content

    init(tint: Color = .secondary, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.026))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(0.035))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.34),
                                tint.opacity(0.10),
                                Color.black.opacity(0.07)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
            }
    }
}

struct DashboardEmptyState: View {
    let icon: String
    let message: String
    var tint: Color = .secondary
    var action: (() -> Void)?
    var actionHelp: String?

    var body: some View {
        DashboardStatusSurface(tint: tint) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(message)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if let action, let actionHelp {
                    Button(action: action) {
                        Image(systemName: "arrow.up.right")
                    }
                    .buttonStyle(DashboardIconButtonStyle())
                    .help(actionHelp)
                    .accessibilityLabel(actionHelp)
                }
            }
        }
    }
}

enum DashboardLayout {
    // Keep the SwiftUI background aligned with the native NSPopover mask;
    // larger radii leave a second, visible curve inside the outer bezel.
    // Keep the panel's outer curve visibly softer than its inner cards while
    // the custom borderless panel defines the final bezel.
    static let popoverCornerRadius = AppMetrics.panelCornerRadius
    static let cardCornerRadius = AppMetrics.dashboardCardCornerRadius
    static let progressBarHeight: CGFloat = 4
    static let codexProgressBarHeight: CGFloat = 5
    static let sectionSpacing = AppMetrics.sectionSpacing

    static func metricCardHeight(for density: DashboardDensity) -> CGFloat {
        switch density {
        case .compact: return 58
        // Leave enough room for the footer chip (for example the CPU
        // temperature tag) without letting it draw past the card boundary.
        case .standard: return 120
        case .detailed: return 134
        }
    }

    static var popoverShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: popoverCornerRadius, style: .continuous)
    }

    static var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
    }

    static func moduleSpacing(for density: DashboardDensity) -> CGFloat {
        density == .compact ? AppMetrics.compactPadding : sectionSpacing
    }
}

private struct DashboardCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    private let isInteractive: Bool
    @State private var isHovered = false

    init(isInteractive: Bool) {
        self.isInteractive = isInteractive
    }

    private var cardTint: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.05)
            : Color.white.opacity(0.20)
    }

    private var border: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.14), Color.white.opacity(0.035)]
                : [Color.white.opacity(0.78), Color.black.opacity(0.12)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    func body(content: Content) -> some View {
        content
            .background {
                DashboardLayout.cardShape
                    .fill(.thinMaterial)
                    .overlay {
                        DashboardLayout.cardShape
                            .fill(cardTint)
                            .allowsHitTesting(false)
                    }
            }
            .overlay {
                DashboardLayout.cardShape
                    .stroke(border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .clipShape(DashboardLayout.cardShape)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.14 : 0.105),
                radius: isInteractive && isHovered ? 8 : 6,
                y: isInteractive && isHovered ? 2 : 1.5
            )
            .brightness(isInteractive && isHovered ? 0.012 : 0)
            .onHover { hovering in
                guard isInteractive else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    isHovered = hovering
                }
            }
    }
}

extension View {
    public func dashboardCardSurface(interactive: Bool = false) -> some View {
        modifier(DashboardCardSurfaceModifier(isInteractive: interactive))
    }
}

/// Evaluate metric reads in the child body so each card tracks only its own dependencies.
private struct MetricObservationContent<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View { content() }
}
