import AppKit
import SwiftUI

extension SettingsView {
    var appearanceSection: some View {
        SettingsSection(title: "settings.appearance.title") {
            HStack(spacing: SettingsLayoutMetrics.groupSpacing) {
                ForEach(ThemePreference.allCases) { theme in
                    let selected = settings.theme == theme
                    Button {
                        if !selected { settings.theme = theme }
                    } label: {
                        ThemePreviewCard(theme: theme, selected: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(StatsL10n.text("settings.appearance.theme"))
            .padding(.bottom, 5)

            Divider()

            SettingsActionRow {
                Text(StatsL10n.text("settings.language.title"))
                    .accessibilityHidden(true)
            } actions: {
                Picker(StatsL10n.text("settings.language.title"), selection: $settings.appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.localizedName).tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                if languageRestartRequired {
                    Button(StatsL10n.text("settings.language.restart")) {
                        relaunchForLanguageChange()
                    }
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                }
            }
            SettingsInlineHint(text: StatsL10n.text("settings.language.help"))
        }
        .onChange(of: settings.appLanguage) { _, language in
            languageRestartRequired = language != initialLanguage
        }
    }

    var displaySettingsSection: some View {
        SettingsSection(title: "settings.appearance.display") {
            displayLink(.statusBar, color: .blue, summary: statusBarSummary)
            Divider()
            displayLink(.dashboard, color: .indigo, summary: StatsL10n.format(
                "settings.appearance.density", settings.dashboardDensity.title
            ))
            Divider()
            let scale = Int((notesSettings.deckScale * 100).rounded())
            displayLink(.notes, color: .orange, summary: "\(notesSettings.deckStyle.title) · \(scale)%")
        }
    }

    private var statusBarSummary: String {
        var parts = [
            settings.systemStatusBarStyle.title,
            StatsL10n.format("settings.appearance.font", settings.statusBarFontSize.title)
        ]
        if settings.showStatusBarLogo {
            parts.append(settings.statusBarLogoAnimated ? settings.statusBarRunner.title : settings.statusBarStaticLogo.title)
        }
        return parts.joined(separator: " · ")
    }

    private func displayLink(_ category: SettingsCategory, color: Color, summary: String) -> some View {
        Button {
            selectCategory(category)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: category.systemImage)
                    .symbolVariant(.fill)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 27, height: 27)
                    .foregroundStyle(.white)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 7))
                Text(category.title)
                    .fixedSize()
                Spacer(minLength: 0)
                Text(summary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category.title)
        .accessibilityValue(summary)
    }

    private func relaunchForLanguageChange() {
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        launcher.arguments = ["-n", Bundle.main.bundleURL.path]
        do {
            try launcher.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NSApp.terminate(nil)
            }
        } catch {
            // Keep the button available so the user can retry if macOS cannot
            // launch a replacement process.
        }
    }
}

private struct ThemePreviewCard: View {
    let theme: ThemePreference
    let selected: Bool

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                ThemeSample(dark: theme == .dark)
                if theme == .system {
                    ThemeSample(dark: true)
                        .mask {
                            HStack(spacing: 0) {
                                Color.clear
                                Color.black
                            }
                        }
                }
            }
            .frame(height: 145)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.09)))
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(
                selected ? Color.accentColor : .clear, lineWidth: 2.5
            ))

            HStack(spacing: 5) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.62))
                Text(theme.title)
                    .fontWeight(selected ? .semibold : .regular)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private struct ThemeSample: View {
    let dark: Bool

    // Keep the same trace in all three previews, independent of live monitoring.
    private static let usage: [Double] = [
        22, 25, 24, 35, 19, 22, 24, 46, 29, 34, 64, 54, 87, 50, 39, 48,
        33, 22, 25, 19, 34, 25, 32, 64, 43, 39, 68, 35, 31, 29, 25, 24
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "apple.logo")
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(verbatim: "9:41")
            }
            .font(.system(size: 8, weight: .semibold))
            .padding(.horizontal, 9)
            .frame(height: 18)
            .background(dark ? Color.black.opacity(0.44) : Color.white.opacity(0.57))

            Spacer()
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "cpu").foregroundStyle(dark ? Color.cyan : .blue)
                    Text("CPU")
                    Spacer()
                    Text(verbatim: "24%")
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                Sparkline(values: Self.usage, color: dark ? .cyan : .blue)
                    .frame(height: 20)
                    .padding(.vertical, 4)
                Divider()
                HStack(spacing: 5) {
                    Image(systemName: "memorychip").foregroundStyle(dark ? Color.mint : .teal)
                    Text(StatsL10n.text("module.memory"))
                    Spacer()
                    Text(verbatim: "62%")
                }
                .font(.system(size: 10, weight: .medium))
            }
            .padding(11)
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(white: dark ? 0.14 : 0.99).opacity(0.97))
                    .shadow(color: .black.opacity(0.23), radius: 5, y: 3)
            }
            .padding(.horizontal, 17)
            Spacer()
        }
        .background { wallpaper }
        .environment(\.colorScheme, dark ? .dark : .light)
        .accessibilityHidden(true)
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(
                colors: dark ? [Color(red: 0.06, green: 0.1, blue: 0.26), .indigo] :
                    [Color(red: 0.56, green: 0.76, blue: 1), Color(red: 0.28, green: 0.44, blue: 0.85)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            GeometryReader { geometry in
                let w = geometry.size.width, h = geometry.size.height
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h * 0.33))
                    path.addCurve(
                        to: CGPoint(x: w, y: h * 0.77),
                        control1: CGPoint(x: w * 0.44, y: h * 1.02),
                        control2: CGPoint(x: w * 0.71, y: h * 0.42)
                    )
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h))
                }
                .fill(LinearGradient(
                    colors: [dark ? .purple.opacity(0.6) : Color(red: 0.8, green: 0.76, blue: 1), .indigo],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            }
        }
    }
}
