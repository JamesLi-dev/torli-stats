import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension SettingsView {
    var statusBarSection: some View {
        SettingsSection(title: StatsL10n.text("settings.category.status_bar")) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsSubsectionTitle(StatsL10n.text("settings.status_bar.displayed_content"))
                    LazyVGrid(columns: [
                        GridItem(.flexible(minimum: 130), alignment: .leading),
                        GridItem(.flexible(minimum: 130), alignment: .leading),
                        GridItem(.flexible(minimum: 130), alignment: .leading),
                        GridItem(.flexible(minimum: 130), alignment: .leading)
                    ], alignment: .leading, spacing: 10) {
                        Toggle("CPU", isOn: $settings.showCPU)
                        Toggle(StatsL10n.text("module.memory"), isOn: $settings.showMemory)
                        Toggle(StatsL10n.text("status_bar.gpu_usage"), isOn: $settings.showGPUStatusItem)
                        Toggle(StatsL10n.text("status_bar.disk_usage"), isOn: $settings.showDiskStatusItem)
                        Toggle(StatsL10n.text("status_bar.fan_speed"), isOn: $settings.showFanStatusItem)
                            .help(StatsL10n.text("status_bar.fan_help"))
                        Toggle(StatsL10n.text("settings.status_bar.download"), isOn: $settings.showDownload)
                        Toggle(StatsL10n.text("settings.status_bar.upload"), isOn: $settings.showUpload)
                        Toggle(StatsL10n.text("sensor.cpu_temperature_short"), isOn: $settings.showCPUTemperatureStatusItem)
                        Toggle(StatsL10n.text("sensor.gpu_temperature_short"), isOn: $settings.showGPUTemperatureStatusItem)
                        Toggle(StatsL10n.text("settings.status_bar.show_metric_icons"), isOn: $settings.showStatusBarMetricIcons)
                            .fixedSize(horizontal: true, vertical: false)
                        Toggle(StatsL10n.text("settings.status_bar.usage_colors"), isOn: $settings.statusBarUsageColorsEnabled)
                            .fixedSize(horizontal: true, vertical: false)
                        Toggle(StatsL10n.text("settings.status_bar.codex_progress"), isOn: $settings.showCodexStatusItem)
                            .fixedSize(horizontal: true, vertical: false)
                        Toggle(StatsL10n.text("settings.status_bar.typing"), isOn: $settings.showTypingStatusItem)
                            .fixedSize(horizontal: true, vertical: false)
                        Picker("", selection: $settings.codexStatusMetric) {
                            ForEach(CodexStatusMetric.allCases) { metric in
                                Text(metric.title).tag(metric)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 110)
                    }
                    HStack(spacing: 12) {
                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.codex_display"), width: 118)
                        Picker("", selection: $settings.codexStatusBarMode) {
                            ForEach(CodexStatusBarMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 210)

                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.codex_account_count"), width: 118)
                        Picker("", selection: $settings.codexStatusBarAccountLimit) {
                            ForEach([1, 2, 3], id: \.self) { count in
                                Text("\(count)").tag(count)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 96)
                        .disabled(settings.codexStatusBarMode != .eachAccount)
                    }

                    Divider()

                    SettingsSubsectionTitle(StatsL10n.text("settings.status_bar.system_metrics_style"))
                    HStack(spacing: 12) {
                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.display_style"))
                        Picker("", selection: $settings.systemStatusBarStyle) {
                            ForEach(SystemStatusBarStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 132)
                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.font_size"), width: 78)
                        Picker("", selection: $settings.statusBarFontSize) {
                            ForEach(StatusBarFontSize.allCases) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                    }

                    Divider()

                    SettingsSubsectionTitle(StatsL10n.text("settings.status_bar.network"))
                    HStack(spacing: 12) {
                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.network_unit"))
                        Picker("", selection: $settings.networkRateUnit) {
                            ForEach(NetworkRateUnit.allCases) { unit in
                                Text(unit.title).tag(unit)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                        SettingsFieldLabel(StatsL10n.text("settings.status_bar.decimal_places"), width: 84)
                        Picker("", selection: $settings.networkRateDecimalPlaces) {
                            ForEach([0, 1, 2], id: \.self) { places in
                                Text(StatsL10n.format("settings.status_bar.decimal_places_value", places)).tag(places)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 70)
                    }

                    Divider()

                    HStack(spacing: 14) {
                        Toggle(StatsL10n.text("settings.status_bar.show_logo"), isOn: $settings.showStatusBarLogo)
                            .fixedSize(horizontal: true, vertical: false)
                        Picker(StatsL10n.text("settings.status_bar.logo_mode"), selection: $settings.statusBarLogoAnimated) {
                            Text(StatsL10n.text("settings.status_bar.logo_static")).tag(false)
                            Text(StatsL10n.text("settings.status_bar.logo_animated")).tag(true)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                        .disabled(!settings.showStatusBarLogo)
                    }
                    if settings.statusBarLogoAnimated {
                        HStack(spacing: 14) {
                            Toggle(StatsL10n.text("settings.status_bar.animate_with_cpu"), isOn: $settings.statusBarLogoAnimation)
                                .toggleStyle(.switch)
                                .fixedSize(horizontal: true, vertical: false)
                            SettingsFieldLabel(StatsL10n.text("settings.status_bar.animation_style"), width: 92)
                            Picker(StatsL10n.text("settings.status_bar.animation_style"), selection: $settings.statusBarRunner) {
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
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(minWidth: 130, idealWidth: 210, maxWidth: 210)
                        }
                        .disabled(!settings.showStatusBarLogo)
                        SettingsInlineHint(text: StatsL10n.text("settings.status_bar.animation_hint"), icon: "figure.run")
                        SettingsInlineHint(text: StatsL10n.text("settings.status_bar.animation_credit"), icon: "heart")
                    } else {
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
                        .disabled(!settings.showStatusBarLogo)
                        SettingsInlineHint(text: StatsL10n.text("settings.status_bar.static_hint"), icon: "leaf")
                    }
            }
        }
    }

    var statusBarOrderSection: some View {
        SettingsSection(title: StatsL10n.text("settings.status_bar.item_order")) {
            VStack(alignment: .leading, spacing: 7) {
                    SettingsInlineHint(
                        text: StatsL10n.text("settings.status_bar.item_order_hint"),
                        icon: "arrow.up.and.down"
                    )

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 300), alignment: .leading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(visibleStatusBarGroups) { group in
                            SettingsReorderRow(
                                title: group.title,
                                systemImage: group == .logo ? "figure.run" : "line.3.horizontal"
                            )
                            .onDrag {
                                draggedStatusBarGroup = group
                                return NSItemProvider(object: group.rawValue as NSString)
                            }
                            .onDrop(
                                of: [UTType.text],
                                delegate: StatusBarMetricGroupDropDelegate(
                                    target: group,
                                    groups: $settings.statusBarMetricOrder,
                                    draggedGroup: $draggedStatusBarGroup
                                )
                            )
                        }
                    }

                    Button(StatsL10n.text("common.restore_default_order")) {
                        settings.resetStatusBarMetricOrder()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
    }
}
