import AppKit
import SwiftUI

extension SettingsView {
    @ViewBuilder
    var systemSection: some View {
        SettingsSection(title: "settings.system.general") {
            SettingsLabeledSwitch(title: StatsL10n.text("settings.system.launch_at_login"), isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            .frame(minHeight: SettingsLayoutMetrics.rowHeight)

            Divider()

            SettingsLabeledSwitch(title: StatsL10n.text("menu.privacy_mode"), isOn: $settings.privacyMode)
                .frame(minHeight: SettingsLayoutMetrics.rowHeight)
            SettingsInlineHint(text: StatsL10n.text("settings.system.privacy_hint"), icon: "eye.slash")
        }

        SettingsSection(title: "settings.system.about_updates") {
            aboutRow
            Divider()
            SettingsLabeledSwitch(
                title: StatsL10n.text("settings.system.automatic_updates"),
                isOn: $settings.automaticUpdateChecks
            )
            .frame(minHeight: SettingsLayoutMetrics.rowHeight)
            .disabled(!updateChecker.checksAvailable)

            PrivateUpdateChannel.current?.credentialSettings()
            SettingsActionRow {
                SettingsInlineHint(text: updateChecker.status.description, icon: "arrow.triangle.2.circlepath")
            } actions: {
                Button(StatsL10n.text("settings.system.check_updates"), action: onCheckForUpdates)
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .disabled(!updateChecker.checksAvailable || updateChecker.status == .checking)
            }
        }

        SettingsSection(title: "settings.backup.title") {
            SettingsActionRow {
                Label(StatsL10n.text("settings.backup.encrypted"), systemImage: "lock.doc")
            } actions: {
                Button(StatsL10n.text("settings.backup.export")) { exportSettingsBackup() }
                Button(StatsL10n.text("settings.backup.import")) { importSettingsBackup() }
            }
            SettingsInlineHint(text: StatsL10n.text("settings.backup.summary"))
            DisclosureGroup(StatsL10n.text("settings.backup.scope")) {
                Text(StatsL10n.text("settings.backup.description"))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, SettingsLayoutMetrics.rowSpacing)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Divider()
            SettingsActionRow {
                Label {
                    Text(StatsL10n.text("settings.system.reset_hint"))
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } actions: {
                SettingsDestructiveButton(
                    title: StatsL10n.text("settings.system.restore_defaults"),
                    confirmation: StatsL10n.text("settings.system.reset_title"),
                    message: StatsL10n.text("settings.system.reset_message")
                ) {
                    settings.resetToDefaults()
                }
            }
        }
    }

    private var aboutRow: some View {
        let info = AppAboutInfo(sensorHelperEnabled: settings.sensorHelperEnabled)
        return SettingsActionRow {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.name).font(.system(size: 15, weight: .semibold))
                    Text(StatsL10n.format("settings.system.version", info.version, info.architecture))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } actions: {
            Button(StatsL10n.text("about.copy_diagnostics"), action: info.copyDiagnostics)
            Button(StatsL10n.text("about.third_party_licenses"), action: info.openLicenses)
        }
    }
}
