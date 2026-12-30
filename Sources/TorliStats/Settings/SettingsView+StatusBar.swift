import SwiftUI

extension SettingsView {
    var statusBarSection: some View {
        SettingsSection(title: "settings.status_bar.displayed_content") {
            SettingsOptionGrid {
                Toggle("CPU", isOn: $settings.showCPU)
                Toggle(StatsL10n.text("status_bar.gpu_usage"), isOn: $settings.showGPUStatusItem)
                Toggle(StatsL10n.text("module.memory"), isOn: $settings.showMemory)
                Toggle(StatsL10n.text("status_bar.disk_usage"), isOn: $settings.showDiskStatusItem)
                Toggle(StatsL10n.text("status_bar.fan_speed"), isOn: $settings.showFanStatusItem)
                    .help(StatsL10n.text("status_bar.fan_help"))
                Toggle(StatsL10n.text("settings.status_bar.codex_progress"), isOn: $settings.showCodexStatusItem)
                Toggle(StatsL10n.text("sensor.cpu_temperature_short"), isOn: $settings.showCPUTemperatureStatusItem)
                Toggle(StatsL10n.text("sensor.gpu_temperature_short"), isOn: $settings.showGPUTemperatureStatusItem)
                Toggle(StatsL10n.text("settings.status_bar.typing"), isOn: $settings.showTypingStatusItem)
                Toggle(StatsL10n.text("settings.status_bar.download"), isOn: $settings.showDownload)
                Toggle(StatsL10n.text("settings.status_bar.upload"), isOn: $settings.showUpload)
            }
        }
    }

    var statusBarStyleSection: some View {
        SettingsSection(title: "settings.status_bar.appearance") {
            VStack(alignment: .leading, spacing: SettingsLayoutMetrics.groupSpacing) {
                systemMetricSettings
                Divider()
                networkRateSettings
                Divider()
                codexStatusSettings
            }
        }
    }

    private var systemMetricSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle(StatsL10n.text("status_group.system"))
        } content: {
            SettingsRow(StatsL10n.text("settings.status_bar.display_style")) {
                Picker("", selection: $settings.systemStatusBarStyle) {
                    ForEach(SystemStatusBarStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsRow(StatsL10n.text("settings.status_bar.font_size")) {
                Picker("", selection: $settings.statusBarFontSize) {
                    ForEach(StatusBarFontSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsToggleRow(StatsL10n.text("settings.status_bar.usage_colors"), isOn: $settings.statusBarUsageColorsEnabled)
        }
    }

    private var networkRateSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle(StatsL10n.text("settings.status_bar.network"))
        } content: {
            SettingsRow(StatsL10n.text("settings.status_bar.network_unit")) {
                Picker("", selection: $settings.networkRateUnit) {
                    ForEach(NetworkRateUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsRow(StatsL10n.text("settings.status_bar.decimal_places")) {
                Picker("", selection: $settings.networkRateDecimalPlaces) {
                    ForEach([0, 1, 2], id: \.self) { places in
                        Text(StatsL10n.format("settings.status_bar.decimal_places_value", places)).tag(places)
                    }
                }
                .settingsMenuPicker()
            }
            SettingsToggleRow(StatsL10n.text("settings.status_bar.show_metric_icons"), isOn: $settings.showStatusBarMetricIcons)
        }
    }

    private var codexStatusSettings: some View {
        SettingsFieldGroup {
            SettingsSubsectionTitle("Codex")
        } content: {
            SettingsRow(StatsL10n.text("settings.status_bar.codex_metric")) {
                Picker("", selection: $settings.codexStatusMetric) {
                    ForEach(CodexStatusMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .settingsMenuPicker(fitting: CodexStatusMetric.allCases.map(\.title))
            }
            SettingsRow(StatsL10n.text("settings.status_bar.codex_display")) {
                Picker("", selection: $settings.codexStatusBarMode) {
                    ForEach(CodexStatusBarMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsRow(StatsL10n.text("settings.status_bar.codex_account_count")) {
                Picker("", selection: $settings.codexStatusBarAccountLimit) {
                    ForEach([1, 2, 3], id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                .pickerStyle(.segmented)
            }
            .disabled(settings.codexStatusBarMode != .eachAccount)
        }
    }

    var statusBarLogoSection: some View {
        SettingsSection(title: "status_group.logo") {
            SettingsFieldGroup {
                SettingsLabeledSwitch(title: StatsL10n.text("settings.status_bar.show_logo"), isOn: $settings.showStatusBarLogo)
                    .fixedSize()
            } content: {
                SettingsRow(StatsL10n.text("settings.status_bar.logo_mode")) {
                    Picker("", selection: $settings.statusBarLogoAnimated) {
                        Text(StatsL10n.text("settings.status_bar.logo_static")).tag(false)
                        Text(StatsL10n.text("settings.status_bar.logo_animated")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                .disabled(!settings.showStatusBarLogo)
                if settings.statusBarLogoAnimated {
                    animatedLogoSettings
                        .disabled(!settings.showStatusBarLogo)
                }
            }
            if settings.statusBarLogoAnimated {
                SettingsInlineHint(text: StatsL10n.text("settings.status_bar.animation_hint"), icon: "figure.run")
                SettingsInlineHint(text: StatsL10n.text("settings.status_bar.animation_credit"), icon: "heart")
            } else {
                staticLogoGrid.disabled(!settings.showStatusBarLogo)
                SettingsInlineHint(text: StatsL10n.text("settings.status_bar.static_hint"), icon: "leaf")
            }
        }
    }

    @ViewBuilder
    private var animatedLogoSettings: some View {
        SettingsRow(StatsL10n.text("settings.status_bar.animation_style")) {
            Picker("", selection: $settings.statusBarRunner) {
                Section(StatsL10n.text("settings.status_bar.runner_monochrome")) {
                    ForEach(StatusBarRunner.allCases.filter(\.usesTemplateRendering)) { runner in
                        Text(runner.title).tag(runner)
                    }
                }
                Section(StatsL10n.text("settings.status_bar.runner_color")) {
                    ForEach(StatusBarRunner.allCases.filter { !$0.usesTemplateRendering }) { runner in
                        Text(runner.title).tag(runner)
                    }
                }
            }
            .settingsMenuPicker(fitting: StatusBarRunner.allCases.map(\.title))
        }
        SettingsToggleRow(StatsL10n.text("settings.status_bar.animate_with_cpu"), isOn: $settings.statusBarLogoAnimation)
    }

    private var staticLogoGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
            ForEach(StatusBarStaticLogo.allCases) { logo in
                Button {
                    settings.statusBarStaticLogo = logo
                } label: {
                    VStack(spacing: 7) {
                        if let image = logo.previewImage {
                            Image(nsImage: image)
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                                .frame(height: 28)
                        }
                        Text(logo.title).font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(settings.statusBarStaticLogo == logo ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(settings.statusBarStaticLogo == logo ? Color.accentColor : Color.clear, lineWidth: 1.5)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(logo.title)
                .accessibilityAddTraits(settings.statusBarStaticLogo == logo ? .isSelected : [])
            }
        }
    }

    var statusBarOrderSection: some View {
        SettingsSection(title: "settings.status_bar.item_order") {
            SettingsInlineHint(
                text: StatsL10n.text("settings.status_bar.item_order_hint"),
                icon: "arrow.up.and.down"
            )
            SettingsReorderGrid(visibleItems: visibleStatusBarGroups, order: $settings.statusBarMetricOrder) { group in
                SettingsReorderRow(
                    title: group.title,
                    systemImage: group == .logo ? "figure.run" : "line.3.horizontal"
                )
            }
        } headerAction: {
            Button(StatsL10n.text("common.restore_default_order")) {
                settings.resetStatusBarMetricOrder()
            }
            .buttonStyle(.link)
            .font(.callout)
        }
    }
}
