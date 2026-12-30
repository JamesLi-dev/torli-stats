import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension SettingsView {
    var codexSection: some View {
        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.sectionSpacing) {
            codexDefaultDirectorySection
            codexManagedAccountsSection
        }
    }

    private var codexDefaultDirectorySection: some View {
        SettingsSection(title: "codex.settings.default_directory") {
            SettingsFieldGroup {
                SettingsSubsectionTitle(StatsL10n.text("codex.settings.default_account"))
            } content: {
                SettingsRow(StatsL10n.text("codex.settings.display_name")) {
                    TextField(StatsL10n.text("codex.settings.display_name"), text: $settings.codexDefaultAccountName)
                        .textFieldStyle(.roundedBorder)
                }
                SettingsFieldLine {
                    Text("Codex Home")
                } value: {
                    HStack {
                        codexPath(defaultCodexAccount.homePath)
                            .help(CodexUsageClient.validate(homePath: defaultCodexAccount.homePath).resolvedPath)
                        Button(StatsL10n.text("codex.settings.choose")) {
                            chooseCodexHome()
                        }
                        .fixedSize()
                    }
                }
            }

            HStack(spacing: SettingsLayoutMetrics.groupSpacing) {
                CodexHomeStatusView(account: defaultCodexAccount, codexUsageStore: codexUsageStore)
                testConnectionButton(defaultCodexAccount)
            }

            Divider()

            SettingsFieldGroup {
                SettingsSubsectionTitle(StatsL10n.text("codex.settings.auto_refresh"))
            } content: {
                SettingsToggleRow(StatsL10n.text("codex.settings.enable_auto_refresh"), isOn: $settings.codexAutoRefresh)
                SettingsRow(StatsL10n.text("codex.settings.interval")) {
                    Picker("", selection: $settings.codexRefreshInterval) {
                        ForEach(AppSettings.supportedCodexRefreshIntervals, id: \.self) { interval in
                            Text(StatsL10n.format("codex.settings.refresh_interval", interval)).tag(interval)
                        }
                    }
                    .settingsMenuPicker(fitting: AppSettings.supportedCodexRefreshIntervals.map {
                        StatsL10n.format("codex.settings.refresh_interval", $0)
                    })
                }
                .disabled(!settings.codexAutoRefresh)
            }

            Divider()
            SettingsToggleRow(StatsL10n.text("codex.settings.token_activity"), isOn: $settings.codexTokenActivityEnabled)
            SettingsInlineHint(text: StatsL10n.text("codex.settings.token_activity_help"))
        }
    }

    private var codexManagedAccountsSection: some View {
        SettingsSection(title: "codex.settings.managed_accounts") {
            if settings.codexManagedAccounts.isEmpty {
                SettingsStatusMessage(
                    text: StatsL10n.text("codex.settings.no_managed_accounts"),
                    icon: "person.crop.circle.badge.plus"
                )
            }

            ForEach($settings.codexManagedAccounts) { $account in
                VStack(alignment: .leading, spacing: SettingsLayoutMetrics.rowSpacing) {
                    HStack(spacing: SettingsLayoutMetrics.groupSpacing) {
                        TextField(StatsL10n.text("codex.settings.display_name"), text: $account.displayName)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 320)
                        Spacer(minLength: 0)
                        Toggle(StatsL10n.text("codex.settings.dashboard"), isOn: $account.isDashboardVisible)
                        Toggle(StatsL10n.text("codex.settings.status_bar"), isOn: $account.isStatusBarIncluded)
                    }
                    .toggleStyle(.checkbox)
                    codexPath(account.homePath)
                        .help(account.homePath)
                    CodexHomeStatusView(account: account, codexUsageStore: codexUsageStore)

                    SettingsActionRow {
                        Button(StatsL10n.text("codex.settings.remove"), role: .destructive) {
                            pendingCodexAccountRemovalID = account.id
                            pendingCodexAccountRemovalName = account.resolvedDisplayName
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    } actions: {
                        testConnectionButton(account)
                        Button(StatsL10n.text("codex.settings.login_or_relogin")) {
                            let didStart = settings.startCodexLogin(for: account)
                            codexAccountMessage = didStart
                                ? StatsL10n.format("codex.settings.login_started", account.displayName)
                                : StatsL10n.text("codex.settings.login_failed")
                        }
                    }
                }
                Divider()
            }
            SettingsInlineHint(text: codexAccountMessage ?? StatsL10n.text("codex.settings.managed_accounts_help"))
        } headerAction: {
            Button(StatsL10n.text("codex.settings.refresh_all")) {
                onCodexRefresh()
            }
            Button(StatsL10n.text("codex.settings.add_account")) {
                newCodexAccountName = ""
                isAddingCodexAccount = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func codexPath(_ path: String) -> some View {
        Text(displayCodexHomePath(path))
            .font(.caption2.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func testConnectionButton(_ account: CodexAccountConfiguration) -> some View {
        Button(StatsL10n.text("codex.settings.test_connection")) {
            testCodexConnection(for: account)
        }
        .fixedSize()
        .disabled(testingCodexAccountIDs.contains(account.id))
    }

    var addCodexAccountSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(StatsL10n.text("codex.settings.add_account"))
                .font(.headline)
            Text(StatsL10n.text("codex.settings.add_account_help"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(StatsL10n.text("codex.settings.account_name_placeholder"), text: $newCodexAccountName)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(StatsL10n.text("common.cancel")) {
                    isAddingCodexAccount = false
                }
                Button(StatsL10n.text("codex.settings.create_and_login")) {
                    guard let account = settings.addCodexManagedAccount(named: newCodexAccountName) else {
                        codexAccountMessage = StatsL10n.text("codex.settings.create_failed")
                        isAddingCodexAccount = false
                        return
                    }
                    let didStart = settings.startCodexLogin(for: account)
                    codexAccountMessage = didStart
                        ? StatsL10n.format("codex.settings.created_and_login_started", account.displayName)
                        : StatsL10n.format("codex.settings.created_cli_missing", account.displayName)
                    isAddingCodexAccount = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 390)
    }

    private var defaultCodexAccount: CodexAccountConfiguration {
        settings.codexAccounts.first { $0.id == CodexAccountConfiguration.defaultAccountID }
            ?? CodexAccountConfiguration.defaultAccount(
                homePath: settings.codexHomePath,
                displayName: settings.codexDefaultAccountName,
                isDashboardVisible: settings.showCodexCard,
                isStatusBarIncluded: settings.showCodexStatusItem
            )
    }

    private func testCodexConnection(for account: CodexAccountConfiguration) {
        let validation = CodexUsageClient.validate(homePath: account.homePath)
        guard validation.isReady else {
            codexAccountMessage = StatsL10n.format("codex.settings.connection_validation_failed", account.resolvedDisplayName, validation.summary)
            return
        }

        testingCodexAccountIDs.insert(account.id)
        codexAccountMessage = StatsL10n.format("codex.settings.testing_connection", account.resolvedDisplayName)
        codexUsageStore.testConnection(for: account) { result in
            DispatchQueue.main.async {
                testingCodexAccountIDs.remove(account.id)
                switch result {
                case .success:
                    codexAccountMessage = StatsL10n.format("codex.settings.connection_succeeded", account.resolvedDisplayName)
                case let .failure(error):
                    codexAccountMessage = StatsL10n.format("codex.settings.connection_failed", account.resolvedDisplayName, error.localizedDescription)
                }
            }
        }
    }

    private func displayCodexHomePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return StatsL10n.text("codex.settings.home_path_automatic") }

        let home = NSHomeDirectory()
        if trimmed == home { return "~" }
        if trimmed.hasPrefix(home + "/") {
            return "~/" + String(trimmed.dropFirst(home.count + 1))
        }
        return trimmed
    }

    private func chooseCodexHome() {
        let panel = NSOpenPanel()
        panel.title = StatsL10n.text("codex.settings.choose_home_title")
        panel.message = StatsL10n.text("codex.settings.choose_home_message")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: settings.codexHomePath.isEmpty ? NSHomeDirectory() : settings.codexHomePath)
        if panel.runModal() == .OK, let url = panel.url {
            settings.codexHomePath = url.path
        }
    }
}
