import SwiftUI

extension SettingsView {
    var refreshIntervalSection: some View {
        SettingsSection(title: "monitoring.frequency") {
            Grid(alignment: .trailing, horizontalSpacing: SettingsLayoutMetrics.columnSpacing, verticalSpacing: SettingsLayoutMetrics.rowSpacing) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text(StatsL10n.text("monitoring.network_ac"))
                    Text(StatsL10n.text("monitoring.network_battery"))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                GridRow {
                    Text(StatsL10n.text("monitoring.system_interval"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .gridColumnAlignment(.leading)
                    intervalPicker("monitoring.plugged_in_interval", selection: $settings.refreshInterval)
                    intervalPicker("monitoring.battery_interval", selection: $settings.batteryRefreshInterval)
                }
                GridRow {
                    Text(StatsL10n.text("monitoring.network_interval"))
                    intervalPicker("monitoring.network_plugged_in", selection: $settings.networkRefreshInterval, network: true)
                    intervalPicker("monitoring.network_on_battery", selection: $settings.networkBatteryRefreshInterval, network: true)
                }
            }
            SettingsInlineHint(text: StatsL10n.text("settings.refresh_interval_hint"))
        }
    }

    private func intervalPicker(_ label: String, selection: Binding<Int>, network: Bool = false) -> some View {
        Picker(StatsL10n.text(label), selection: selection) {
            ForEach(network ? NetworkSamplingPolicy.choices : AppSettings.supportedRefreshIntervals, id: \.self) { seconds in
                if seconds == 0 {
                    Text(StatsL10n.text("monitoring.network_follow_short"))
                        .accessibilityLabel(StatsL10n.text("monitoring.network_follow"))
                        .tag(seconds)
                } else {
                    Text(StatsL10n.format("monitoring.seconds", seconds)).tag(seconds)
                }
            }
        }
        .labelsHidden()
        .settingsMenuPicker()
        .help(StatsL10n.text(selection.wrappedValue == 0 ? "monitoring.network_follow" : label))
        .frame(maxWidth: .infinity, minHeight: SettingsLayoutMetrics.rowHeight, alignment: .trailing)
    }

    var monitoringSection: some View {
        SettingsSection(title: "monitoring.power_and_activity") {
            VStack(alignment: .leading, spacing: SettingsLayoutMetrics.groupSpacing) {
                SettingsFieldGroup {
                    SettingsSubsectionTitle(StatsL10n.text("settings.category.monitoring"))
                } content: {
                    SettingsToggleRow(StatsL10n.text("monitoring.manual_pause"), isOn: $settings.manualMonitoringPaused)
                    if settings.manualMonitoringPaused {
                        SettingsInlineHint(text: StatsL10n.text("monitoring.manual_pause_hint"), icon: "pause.circle")
                    }
                    SettingsToggleRow(StatsL10n.text("monitoring.background_refresh"), isOn: $settings.backgroundMonitoringEnabled)
                    if !settings.backgroundMonitoringEnabled {
                        SettingsInlineHint(text: StatsL10n.text("monitoring.background_refresh_hint"), icon: "moon")
                    }
                }
                Divider()
                powerSavingSettings
                Divider()
                nightPauseSettings
                Divider()
                processSettings
            }
        }
    }

    private var powerSavingSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle(StatsL10n.text("monitoring.energy"))
        } content: {
            SettingsToggleRow(StatsL10n.text("monitoring.always_save_power"), isOn: $settings.powerSavingMode)
            SettingsToggleRow(StatsL10n.text("monitoring.low_battery_saving"), isOn: $settings.lowBatterySavingEnabled)
            if settings.lowBatterySavingEnabled {
                SettingsRow(StatsL10n.text("monitoring.low_battery_threshold")) {
                    Picker("", selection: $settings.lowBatteryThreshold) {
                        ForEach([10, 20, 30], id: \.self) { threshold in
                            Text("\(threshold)%").tag(threshold)
                        }
                    }
                    .settingsMenuPicker()
                }
                SettingsInlineHint(text: StatsL10n.text("monitoring.low_battery_hint"))
            }
            SettingsToggleRow(StatsL10n.text("monitoring.adaptive_sampling"), isOn: $settings.adaptiveSamplingEnabled)
            if settings.adaptiveSamplingEnabled {
                SettingsInlineHint(text: StatsL10n.text("monitoring.adaptive_sampling_hint"), icon: "waveform.path.ecg")
            }
        }
    }

    private var nightPauseSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle(StatsL10n.text("monitoring.schedule"))
        } content: {
            SettingsToggleRow(StatsL10n.text("monitoring.night_pause"), isOn: $settings.nightMonitoringPauseEnabled)
            if settings.nightMonitoringPauseEnabled {
                SettingsFieldLine {
                    Text(StatsL10n.text("monitoring.pause_schedule"))
                } value: {
                    HStack {
                        DatePicker(StatsL10n.text("monitoring.start"), selection: timeBinding(\.nightMonitoringPauseStartSeconds), displayedComponents: .hourAndMinute)
                        Text(StatsL10n.text("monitoring.until")).foregroundStyle(.secondary)
                        DatePicker(StatsL10n.text("monitoring.end"), selection: timeBinding(\.nightMonitoringPauseEndSeconds), displayedComponents: .hourAndMinute)
                    }
                    .labelsHidden()
                }
                SettingsInlineHint(text: StatsL10n.text("monitoring.pause_hint"), icon: "moon.zzz")
            }
        }
    }

    private var processSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle(StatsL10n.text("monitoring.process_settings"))
        } content: {
            HStack(spacing: SettingsLayoutMetrics.columnSpacing) {
                let counts = [3, 5, 8, 10, 15]
                processPicker("monitoring.process_count", selection: $settings.processLimit, options: counts) {
                    StatsL10n.format("monitoring.items", $0)
                }
                processPicker("monitoring.process_display", selection: $settings.processSort,
                              options: ProcessSortOption.allCases, title: \.title)
            }
            .frame(minHeight: SettingsLayoutMetrics.rowHeight)
        }
    }

    private func processPicker<Value: Hashable>(
        _ key: String, selection: Binding<Value>, options: [Value], title: @escaping (Value) -> String
    ) -> some View {
        let label = StatsL10n.text(key)
        return HStack(spacing: 8) {
            Text(label).accessibilityHidden(true)
            Picker(label, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(title(option)).tag(option)
                }
            }
            .labelsHidden()
            .settingsMenuPicker(fitting: options.map(title))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func timeBinding(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let seconds = settings[keyPath: keyPath]
                let calendar = Calendar.autoupdatingCurrent
                let day = calendar.startOfDay(for: Date())
                return calendar.date(byAdding: .second, value: seconds, to: day) ?? Date()
            },
            set: { date in
                let calendar = Calendar.autoupdatingCurrent
                settings[keyPath: keyPath] = calendar.component(.hour, from: date) * 3_600
                    + calendar.component(.minute, from: date) * 60
            }
        )
    }
}
