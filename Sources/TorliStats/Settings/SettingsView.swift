import AppKit
import SwiftUI

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var selectedCategory: SettingsCategory = .appearance
    @Published var speedHistoryRequest: UUID?
    @Published var selectedStatisticsTab: StatisticsDetailTab = .typing
}

struct SettingsView: View {
    // Section extensions share this state so sheet and input lifetimes stay unchanged.
    @ObservedObject var settings: AppSettings
    @ObservedObject var codexUsageStore: CodexAccountsUsageStore
    let codexTokenActivityService: CodexTokenActivityService
    @ObservedObject var wakaTimeUsageStore: WakaTimeUsageStore
    @ObservedObject var typingStats: TypingStatsService
    @ObservedObject var updateChecker: AppUpdateChecker
    @State var codexAccountMessage: String?
    @State var pendingCodexAccountRemovalID: UUID?
    @State var pendingCodexAccountRemovalName = ""
    @State var testingCodexAccountIDs = Set<UUID>()
    @State var isAddingCodexAccount = false
    @State var newCodexAccountName = ""
    @State var wakaTimeOAuthToken = ""
    @State var wakaTimeCredentialHint: WakaTimeCredentialHint
    var hasWakaTimeOAuthToken: Bool { wakaTimeCredentialHint != .notConfigured }
    @State var hasLegacyWakaTimeKey = WakaTimeKeychain.hasLegacyAPIKey
    @State var wakaTimeMessage: String?
    @State var languageRestartRequired = false
    @State var initialLanguage: AppLanguage
    @ObservedObject var features = FeatureRegistry.shared
    @ObservedObject private var navigation = SettingsNavigation.shared
    @StateObject var notesSettings = SettingsModel()
    let onCodexRefresh: () -> Void
    let onWakaTimeRefresh: () -> Void
    let onRequestTypingStatsPermission: () -> Void
    let onCheckForUpdates: () -> Void

    init(
        settings: AppSettings,
        codexUsageStore: CodexAccountsUsageStore,
        codexTokenActivityService: CodexTokenActivityService,
        wakaTimeUsageStore: WakaTimeUsageStore,
        typingStats: TypingStatsService,
        updateChecker: AppUpdateChecker,
        onCodexRefresh: @escaping () -> Void,
        onWakaTimeRefresh: @escaping () -> Void,
        onRequestTypingStatsPermission: @escaping () -> Void,
        onCheckForUpdates: @escaping () -> Void
    ) {
        self.settings = settings
        self._initialLanguage = State(initialValue: settings.appLanguage)
        self.codexUsageStore = codexUsageStore
        self.codexTokenActivityService = codexTokenActivityService
        self.wakaTimeUsageStore = wakaTimeUsageStore
        self._wakaTimeCredentialHint = State(initialValue: WakaTimeKeychain.configurationHint)
        self.typingStats = typingStats
        self.updateChecker = updateChecker
        self.onCodexRefresh = onCodexRefresh
        self.onWakaTimeRefresh = onWakaTimeRefresh
        self.onRequestTypingStatsPermission = onRequestTypingStatsPermission
        self.onCheckForUpdates = onCheckForUpdates
    }

    var visibleStatusBarGroups: [StatusBarMetricGroup] {
        settings.statusBarMetricOrder.filter { group in
            switch group {
            case .system:
                return settings.showCPU || settings.showMemory || settings.showGPUStatusItem
                    || settings.showDiskStatusItem || settings.showFanStatusItem
            case .network: return settings.showDownload || settings.showUpload
            case .cpuTemperature: return settings.showCPUTemperatureStatusItem
            case .gpuTemperature: return settings.showGPUTemperatureStatusItem
            case .typing: return settings.showTypingStatusItem && settings.typingStatsEnabled
            case .codex: return settings.showCodexStatusItem
            case .logo: return settings.showStatusBarLogo
            }
        }
    }

    var visibleDashboardModules: [DashboardModule] {
        settings.dashboardModuleOrder.filter { module in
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
            case .codex: return settings.showCodexCard && codexUsageStore.accounts.contains(where: \.isDashboardVisible)
            case .wakatime: return settings.showWakaTimeCard && settings.wakaTimeEnabled
            case .feature(let id): return features.feature(id)?.isEnabled ?? false
            case .processes: return settings.showProcessesCard
            }
        }
    }

    var body: some View {
        ZStack {
            SettingsWindowBackground()
                .ignoresSafeArea()

            HStack(spacing: 0) {
                sidebar

                Divider()

                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.sectionSpacing) {
                            settingsContent
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(AppMetrics.windowContentPadding)
                        .background(ThinScrollViewConfigurator())
                    }
                    .id(navigation.selectedCategory == .speedTest)
                    .task(id: navigation.speedHistoryRequest) {
                        guard navigation.selectedCategory == .speedTest, navigation.speedHistoryRequest != nil else { return }
                        if features.speedTest == nil { proxy.scrollTo("speed.history", anchor: .top) }
                        navigation.speedHistoryRequest = nil
                    }
                    .scrollIndicators(.hidden)
                    .background(.clear)
                }
            }
        }
        .sheet(isPresented: $isAddingCodexAccount) {
            addCodexAccountSheet
        }
        .confirmationDialog(
            StatsL10n.format("codex.settings.remove_confirmation_title", pendingCodexAccountRemovalName),
            isPresented: Binding(
                get: { pendingCodexAccountRemovalID != nil },
                set: { if !$0 { pendingCodexAccountRemovalID = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(StatsL10n.text("codex.settings.remove"), role: .destructive) {
                if let accountID = pendingCodexAccountRemovalID {
                    settings.removeCodexManagedAccount(id: accountID)
                }
                pendingCodexAccountRemovalID = nil
                pendingCodexAccountRemovalName = ""
            }
            Button(StatsL10n.text("common.cancel"), role: .cancel) {
                pendingCodexAccountRemovalID = nil
                pendingCodexAccountRemovalName = ""
            }
        } message: {
            Text(StatsL10n.text("codex.settings.remove_confirmation_message"))
        }
        .frame(minWidth: 900, idealWidth: 940, minHeight: 680, idealHeight: 760)
        .background(.clear)
        .preferredColorScheme(settings.theme.colorScheme)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(SettingsCategory.allCases) { category in
                SettingsSidebarItem(
                    title: category.title,
                    systemImage: category.systemImage,
                    isSelected: navigation.selectedCategory == category
                ) {
                    selectCategory(category)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 176)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.clear)
    }

    func selectCategory(_ category: SettingsCategory) {
        withAnimation(.easeInOut(duration: 0.16)) {
            navigation.selectedCategory = category
        }
    }

    @ViewBuilder
    private var settingsContent: some View {
        switch navigation.selectedCategory {
        case .appearance:
            settingsPage {
                appearanceSection
                displaySettingsSection
            }
        case .statusBar:
            settingsPage {
                statusBarSection
                statusBarStyleSection
                statusBarLogoSection
                statusBarOrderSection
            }
        case .dashboard:
            settingsPage {
                dashboardDisplaySection
                dashboardSection
                dashboardOrderSection
            }
        case .monitoring:
            settingsPage {
                refreshIntervalSection
                monitoringSection
                sensorsSection
            }
        case .speedTest:
            if let provider = features.speedTest {
                provider.settingsView(service: .shared)
            } else {
                SpeedTestSettings(service: .shared)
            }
        case .development:
            settingsPage {
                codexSection
                wakaTimeSection
            }
        case .statistics:
            StatisticsSettingsPage(
                typingStats: typingStats,
                wakaTimeUsageStore: wakaTimeUsageStore,
                codexTokenActivityService: codexTokenActivityService,
                selectedTab: $navigation.selectedStatisticsTab,
                typingEnabled: $settings.typingStatsEnabled,
                requestTypingPermission: onRequestTypingStatsPermission
            )
        case .notes:
            settingsPage {
                NotesSettingsView(model: notesSettings)
            }
        case .feature(let id):
            if let feature = features.feature(id) {
                settingsPage { feature.settingsView() }
            }
        case .system:
            settingsPage { systemSection }
        }
    }

    private func settingsPage<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.sectionSpacing) { content() }
    }

}

enum SettingsCategory: Hashable, CaseIterable, Identifiable {
    case appearance
    case statusBar
    case dashboard
    case monitoring
    case speedTest
    case development
    case statistics
    case notes
    case feature(String)
    case system

    static var allCases: [SettingsCategory] {
        [.appearance, .statusBar, .dashboard, .monitoring, .speedTest, .development, .statistics, .notes]
            + FeatureRegistry.shared.features.map { .feature($0.id) } + [.system]
    }
    var id: Self { self }

    var title: String {
        switch self {
        case .appearance: return StatsL10n.text("settings.category.appearance")
        case .statusBar: return StatsL10n.text("settings.category.status_bar")
        case .dashboard: return StatsL10n.text("settings.category.dashboard")
        case .speedTest: return StatsL10n.text("speed.title")
        case .monitoring: return StatsL10n.text("settings.category.monitoring")
        case .development: return StatsL10n.text("settings.category.development")
        case .statistics: return StatsL10n.text("settings.category.statistics")
        case .feature(let id): return FeatureRegistry.shared.feature(id)?.title ?? id
        case .notes: return StatsL10n.text("settings.category.notes")
        case .system: return StatsL10n.text("settings.category.system")
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: return "paintpalette"
        case .statusBar: return "menubar.rectangle"
        case .dashboard: return "rectangle.grid.2x2"
        case .monitoring: return "waveform.path.ecg"
        case .speedTest: return "speedometer"
        case .development: return "chevron.left.forwardslash.chevron.right"
        case .statistics: return "chart.bar.xaxis"
        case .feature(let id): return FeatureRegistry.shared.feature(id)?.systemImage ?? "puzzlepiece.extension"
        case .notes: return "note.text"
        case .system: return "gearshape"
        }
    }
}
