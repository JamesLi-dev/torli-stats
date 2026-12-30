import SwiftUI

public enum StatisticsDetailTab: String, CaseIterable, Identifiable {
    case typing
    case development

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .typing: return StatsL10n.text("statistics.tab.typing")
        case .development: return StatsL10n.text("statistics.tab.development")
        }
    }

    var systemImage: String {
        switch self {
        case .typing: return "keyboard"
        case .development: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct StatisticsSettingsPage: View {
    @ObservedObject var typingStats: TypingStatsService
    @ObservedObject var wakaTimeUsageStore: WakaTimeUsageStore
    let codexTokenActivityService: CodexTokenActivityService
    @Binding var selectedTab: StatisticsDetailTab
    @Binding var typingEnabled: Bool
    let requestTypingPermission: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.sectionSpacing) {
            HStack(spacing: 8) {
                ForEach(StatisticsDetailTab.allCases) { tab in
                    SettingsTabItem(
                        title: tab.title,
                        systemImage: tab.systemImage,
                        isSelected: selectedTab == tab
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selectedTab = tab
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if selectedTab == .typing {
                TypingSettingsCard(
                    enabled: $typingEnabled,
                    status: typingStats.permissionStatus,
                    openSettings: typingStats.openInputMonitoringSettings,
                    requestPermission: requestTypingPermission
                )
            }
            StatisticsContent(
                tab: selectedTab, typing: typingStats, development: wakaTimeUsageStore,
                codexActivity: codexTokenActivityService, showsPermissionStatus: false
            )
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if selectedTab == .typing {
                SettingsActionRow {
                    Text(StatsL10n.text("settings.typing.history_hint"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } actions: {
                    SettingsDestructiveButton(
                        title: StatsL10n.text("settings.system.clear_typing"),
                        confirmation: StatsL10n.text("settings.typing.clear_title"),
                        message: StatsL10n.text("settings.typing.clear_message")
                    ) {
                        typingStats.clearHistory()
                    }
                    .disabled(typingStats.totalKeyCount == 0)
                }
                .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct TypingSettingsCard: View {
    @Binding var enabled: Bool
    let status: TypingStatsPermissionStatus
    let openSettings: () -> Void
    let requestPermission: () -> Void

    private var indicator: (text: String, color: Color) {
        switch status {
        case .monitoring: return (StatsL10n.text("settings.typing.active"), .green)
        case .disabled: return (StatsL10n.text("settings.typing.off"), .secondary)
        case .needsPermission, .paused, .unavailable: return (status.description, .orange)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppMetrics.sectionSpacing) {
            SettingsLabeledSwitch(
                title: StatsL10n.text("settings.system.enable_typing"),
                isOn: Binding(
                    get: { enabled },
                    set: { value in
                        enabled = value
                        if value { requestPermission() }
                    }
                ),
                status: indicator
            )
            .frame(minHeight: SettingsLayoutMetrics.rowHeight)
            if !enabled || status == .needsPermission || status == .unavailable {
                SettingsInlineHint(text: StatsL10n.text("settings.system.typing_privacy"), icon: "hand.raised")
            }
            if enabled && (status == .needsPermission || status == .unavailable) {
                HStack(spacing: 8) {
                    Button(StatsL10n.text("settings.system.open_input_monitoring"), action: openSettings)
                        .buttonStyle(.borderedProminent)
                    Button(StatsL10n.text("settings.system.recheck"), action: requestPermission)
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(AppMetrics.sectionPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCardSurface()
    }
}

struct StatisticsDetailView: View {
    @ObservedObject var typingStats: TypingStatsService
    @ObservedObject var wakaTimeUsageStore: WakaTimeUsageStore
    let codexTokenActivityService: CodexTokenActivityService

    @State private var selectedTab: StatisticsDetailTab

    init(
        typingStats: TypingStatsService,
        wakaTimeUsageStore: WakaTimeUsageStore,
        codexTokenActivityService: CodexTokenActivityService,
        initialTab: StatisticsDetailTab
    ) {
        self.typingStats = typingStats
        self.wakaTimeUsageStore = wakaTimeUsageStore
        self.codexTokenActivityService = codexTokenActivityService
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        ZStack {
            SettingsWindowBackground()
                .ignoresSafeArea()

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(StatisticsDetailTab.allCases) { tab in
                        SettingsSidebarItem(
                            title: tab.title,
                            systemImage: tab.systemImage,
                            isSelected: selectedTab == tab
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                selectedTab = tab
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(width: 160)
                .frame(maxHeight: .infinity, alignment: .topLeading)

                Divider()

                ScrollView(.vertical, showsIndicators: true) {
                    Group {
                        switch selectedTab {
                        case .typing:
                            StatisticsContent(tab: .typing, typing: typingStats, development: wakaTimeUsageStore, codexActivity: codexTokenActivityService)
                        case .development:
                            StatisticsContent(tab: .development, typing: typingStats, development: wakaTimeUsageStore, codexActivity: codexTokenActivityService)
                        }
                    }
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(24)
                }
                .background(ThinScrollViewConfigurator(verticalInset: 6))
            }
        }
        .frame(width: 780, height: 640, alignment: .topLeading)
        .background(.clear)
    }
}

private struct StatisticsContent: View {
    let tab: StatisticsDetailTab
    @ObservedObject var typing: TypingStatsService
    @ObservedObject var development: WakaTimeUsageStore
    let codexActivity: CodexTokenActivityService
    var showsPermissionStatus = true
    var body: some View {
        if let provider = FeatureRegistry.shared.statistics {
            provider.details(tab: tab, typing: typing, development: development, codexActivity: codexActivity)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                if tab == .typing {
                    DetailSection(title: StatsL10n.text("statistics.today_input"), subtitle: showsPermissionStatus ? typing.permissionStatus.description : nil) {
                        DetailMetricGrid(items: [
                            (StatsL10n.text("statistics.typing.key_count"), StatisticsFormatting.compactNumber(typing.todayKeyCount)),
                            (StatsL10n.text("statistics.active_time"), StatisticsFormatting.compactDuration(typing.activeSeconds)),
                            ("KPM", String(typing.keysPerMinute))
                        ])
                        if showsPermissionStatus || typing.permissionStatus == .monitoring || typing.permissionStatus == .paused {
                            Text(StatsL10n.text("statistics.typing.privacy")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    DetailSection(title: StatsL10n.text("statistics.today_development"), subtitle: development.state.statusText) {
                        Text(development.todayPeriod.map { StatisticsFormatting.compactDuration($0.totalSeconds) } ?? "—")
                            .font(.title.bold())
                        Button(StatsL10n.text("wakatime.refresh")) { development.refresh() }
                    }
                }
                Text(StatsL10n.text("statistics.pro_history_hint"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
