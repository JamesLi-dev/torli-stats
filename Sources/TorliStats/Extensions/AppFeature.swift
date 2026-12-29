import Combine
import SwiftUI

/// Extensions are registered by the application entry point before settings load.
/// Community builds have an empty registry and need no private dependencies.
public protocol TorliFeature: AnyObject {
    var id: String { get }
    var title: String { get }
    var dashboardTabTitle: String { get }
    var dashboardTabID: String { get }
    var showsDashboardTabWhenDisabled: Bool { get }
    var systemImage: String { get }
    var changes: AnyPublisher<Void, Never> { get }
    var isEnabled: Bool { get }
    var canEnable: Bool { get }
    var estimatedHeight: CGFloat { get }
    func setEnabled(_ enabled: Bool)
    func settingsView() -> AnyView
    func dashboardView(privacyMode: Bool, openSettings: @escaping () -> Void) -> AnyView
    func reset()
    func dashboardDidClose()
    func shutdown()
}

public extension TorliFeature {
    var dashboardTabTitle: String { title }
    var dashboardTabID: String { "feature:" + id }
    var showsDashboardTabWhenDisabled: Bool { true }
    func dashboardDidClose() {}
}

public protocol TorliStatisticsProvider {
    func details(tab: StatisticsDetailTab, typing: TypingStatsService, development: WakaTimeUsageStore, codexActivity: CodexTokenActivityService) -> AnyView
    func typingTrend(records: [TypingDailyRecord]) -> AnyView
    func developmentSummary(store: WakaTimeUsageStore) -> AnyView
    func developmentHeadline(store: WakaTimeUsageStore) -> AnyView?
}

public extension TorliStatisticsProvider {
    func developmentHeadline(store: WakaTimeUsageStore) -> AnyView? { nil }
}

@MainActor
public protocol TorliSpeedTestProvider {
    var dashboardLinkTitle: String { get }
    func settingsView(service: SpeedTestService) -> AnyView
}

final class FeatureRegistry: ObservableObject {
    static let shared = FeatureRegistry()
    var speedTest: (any TorliSpeedTestProvider)?
    var statistics: (any TorliStatisticsProvider)?
    private(set) var features: [any TorliFeature] = []
    private var subscriptions = Set<AnyCancellable>()

    func register(_ features: [any TorliFeature]) {
        precondition(Set(features.map(\.id)).count == features.count, "Duplicate feature IDs")
        precondition(features.allSatisfy { !$0.id.isEmpty && !$0.id.contains(":") }, "Invalid feature ID")
        self.features = features
        subscriptions.removeAll()
        for feature in features {
            feature.changes.receive(on: DispatchQueue.main).sink { [weak self] in
                self?.objectWillChange.send()
            }.store(in: &subscriptions)
        }
    }

    func feature(_ id: String) -> (any TorliFeature)? { features.first { $0.id == id } }
    func reset() { features.forEach { $0.reset() } }
    func dashboardDidClose() { features.forEach { $0.dashboardDidClose() } }
    func shutdown() { features.forEach { $0.shutdown() } }
}

public enum TorliApplication {
    static var instanceController: SingleInstanceController?

    public static func run(features: [any TorliFeature] = [], statistics: (any TorliStatisticsProvider)? = nil,
                           speedTest: (any TorliSpeedTestProvider)? = nil) {
        let controller = SingleInstanceController(identifier: Bundle.main.bundleIdentifier ?? "local.torli.stats")
        do {
            guard try controller.start() else { return }
        } catch {
            NSApplication.shared.setActivationPolicy(.accessory)
            let alert = NSAlert()
            alert.messageText = StatsL10n.text("startup.failed")
            alert.informativeText = StatsL10n.text("startup.instance_lock_failed") + "\n\n" + error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        instanceController = controller
        FeatureRegistry.shared.speedTest = speedTest
        FeatureRegistry.shared.statistics = statistics
        FeatureRegistry.shared.register(features)
        TorliStatsApp.main()
    }
}
