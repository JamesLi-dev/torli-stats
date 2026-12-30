import SwiftUI

extension SettingsView {
    var dashboardDisplaySection: some View {
        SettingsSection(title: "settings.dashboard.display") {
            SettingsActionRow {
                Text(StatsL10n.text("dashboard.density"))
                    .accessibilityHidden(true)
            } actions: {
                Picker(StatsL10n.text("dashboard.density"), selection: $settings.dashboardDensity) {
                    ForEach(DashboardDensity.allCases) { density in
                        Text(density.title).tag(density)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: SettingsLayoutMetrics.controlColumnWidth, alignment: .trailing)
            }
            Divider()
            SettingsOptionGrid {
                Toggle(StatsL10n.text("settings.dashboard.show_device_info"), isOn: $settings.showDashboardDeviceInfo)
                Toggle(StatsL10n.text("settings.dashboard.show_temperature_tags"), isOn: $settings.showTemperatureTags)
                Toggle(StatsL10n.text("settings.dashboard.show_process_pid"), isOn: $settings.showProcessPID)
            }
        }
    }

    var dashboardSection: some View {
        SettingsSection(title: "settings.dashboard_modules") {
            SettingsOptionGrid {
                Toggle("CPU", isOn: $settings.showCPUCard)
                Toggle("GPU", isOn: $settings.showGPUCard)
                Toggle(StatsL10n.text("module.memory"), isOn: $settings.showMemoryCard)
                Toggle(StatsL10n.text("module.disk"), isOn: $settings.showDiskCard)
                Toggle(StatsL10n.text("module.network"), isOn: $settings.showNetworkCard)
                Toggle(StatsL10n.text("module.network_applications"), isOn: $settings.showNetworkApplicationsCard)
                Toggle(StatsL10n.text("module.fan"), isOn: $settings.showFanCard)
                Toggle(StatsL10n.text("module.typing"), isOn: $settings.showTypingCard)
                Toggle(StatsL10n.text("module.power"), isOn: $settings.showPowerCard)
                Toggle(StatsL10n.text("module.processes"), isOn: $settings.showProcessesCard)
                Toggle("Codex", isOn: $settings.showCodexCard)
                Toggle("WakaTime", isOn: $settings.showWakaTimeCard)
                ForEach(features.features, id: \.id) { feature in
                    Toggle(feature.title, isOn: Binding(get: { feature.isEnabled }, set: feature.setEnabled))
                        .disabled(!feature.canEnable)
                }
            }
            Divider()
            SettingsFieldGroup {
                SettingsSubsectionTitle(StatsL10n.text("settings.dashboard.details"))
            } content: {
                SettingsToggleRow(StatsL10n.text("network.auto_lookup"), isOn: $settings.publicNetworkLookupEnabled)
                    .help(StatsL10n.text("network.auto_lookup_help"))
                    .disabled(!settings.showNetworkCard)
                SettingsToggleRow(StatsL10n.text("settings.dashboard.codex_token_activity"), isOn: $settings.codexTokenActivityEnabled)
                    .help(StatsL10n.text("settings.dashboard.codex_token_activity_help"))
            }
        }
    }

    var dashboardOrderSection: some View {
        SettingsSection(title: "settings.dashboard.order") {
            SettingsInlineHint(text: StatsL10n.text("dashboard.order_hint"), icon: "arrow.up.and.down")
            SettingsReorderGrid(visibleItems: visibleDashboardModules, order: $settings.dashboardModuleOrder) { module in
                SettingsReorderRow(title: module.title)
            }
        } headerAction: {
            Button(StatsL10n.text("common.restore_default_order")) {
                settings.resetDashboardModuleOrder()
            }
            .buttonStyle(.link)
            .font(.callout)
        }
    }
}
