import SwiftUI

struct MetricCard<Content: View, Footer: View>: View {
    let title: String
    let icon: String
    let value: String
    let badge: String
    let density: DashboardDensity
    let valueColor: Color
    let badgeColor: Color
    let badgeAction: (detail: MetricDetail, perform: () -> Void)?
    let speedAction: (() -> Void)?
    let testing: Bool
    let isInteractive: Bool
    let contentHeight: CGFloat?
    let content: Content
    let footer: Footer

    init(title: String, icon: String, value: String, badge: String, density: DashboardDensity = .standard, valueColor: Color = .primary, badgeColor: Color = Color.primary.opacity(0.78), badgeAction: (detail: MetricDetail, perform: () -> Void)? = nil, speedAction: (() -> Void)? = nil, testing: Bool = false, isInteractive: Bool = false, contentHeight: CGFloat? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title
        self.icon = icon
        self.value = value
        self.badge = badge
        self.density = density
        self.valueColor = valueColor
        self.badgeColor = badgeColor
        self.badgeAction = badgeAction
        self.speedAction = speedAction
        self.testing = testing
        self.isInteractive = isInteractive
        self.contentHeight = contentHeight
        self.content = content()
        self.footer = footer()
    }

    private var chartHeight: CGFloat {
        switch density {
        case .compact: return 0
        case .standard: return 24
        case .detailed: return 38
        }
    }

    private var cardHeight: CGFloat {
        DashboardLayout.metricCardHeight(for: density)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: density == .compact ? 3 : 6) {
            HStack(alignment: .center, spacing: speedAction == nil ? nil : 4) {
                Group {
                    if speedAction != nil {
                        ViewThatFits(in: .horizontal) {
                            Label(title, systemImage: icon).fixedSize()
                            Text(title).minimumScaleFactor(0.8)
                        }
                    } else {
                        Label(title, systemImage: icon)
                    }
                }
                .font(AppTypography.cardTitle)
                .lineLimit(1)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                Spacer(minLength: speedAction == nil ? nil : 0)
                if let speedAction {
                    Button(action: speedAction) {
                        Image(systemName: "speedometer")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(testing ? Color.accentColor : Color.primary.opacity(0.78))
                            .frame(width: 22, height: 20)
                            .background((testing ? Color.accentColor : Color.primary).opacity(0.09),
                                        in: RoundedRectangle(cornerRadius: 6))
                            .overlay(alignment: .topTrailing) {
                                if testing { Circle().fill(Color.accentColor).frame(width: 5, height: 5) }
                            }
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help(StatsL10n.text(testing ? "speed.traffic" : "speed.quick"))
                    .accessibilityLabel(StatsL10n.text(testing ? "speed.traffic" : "speed.quick"))
                    .anchorPreference(key: MetricBadgeAnchors.self, value: .bounds) { [.speedTest: $0] }
                }
                if let badgeAction {
                    let help = StatsL10n.text(badgeAction.detail.rawValue + ".details")
                    Button(action: badgeAction.perform) {
                        DashboardChip(text: badge, tint: badgeColor, fontSize: 10, weight: .semibold, verticalPadding: 4)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help(help)
                    .accessibilityLabel(help + ", " + badge)
                    .anchorPreference(key: MetricBadgeAnchors.self, value: .bounds) { [badgeAction.detail: $0] }
                } else if !badge.isEmpty {
                    DashboardChip(
                        text: badge,
                        tint: badgeColor,
                        verticalPadding: 4
                    )
                    // Footer chips can squeeze the header vertically; keep badge text at its intended size.
                    .fixedSize(horizontal: true, vertical: true)
                }
            }

            if !value.isEmpty {
                HStack(spacing: 4) {
                    Text(value)
                        .font(AppTypography.metricValue)
                        .foregroundStyle(valueColor)
                        .contentTransition(.numericText())
                    if testing && density == .compact {
                        Text(StatsL10n.text("speed.included"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .help(StatsL10n.text("speed.traffic"))
                    }
                }
            }

            if density != .compact {
                content
                    .font(AppTypography.metadata)
                    .frame(height: contentHeight ?? chartHeight)

                Spacer(minLength: 0)

                footer
                    .font(AppTypography.compactMetadata)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, AppMetrics.compactPadding)
        .padding(.top, AppMetrics.compactPadding)
        .padding(.bottom, AppMetrics.compactPadding + 2)
        .frame(height: cardHeight, alignment: .top)
        .dashboardCardSurface(interactive: isInteractive)
    }
}
