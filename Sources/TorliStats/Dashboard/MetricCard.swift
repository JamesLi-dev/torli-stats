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
    let isInteractive: Bool
    let contentHeight: CGFloat?
    let content: Content
    let footer: Footer

    init(title: String, icon: String, value: String, badge: String, density: DashboardDensity = .standard, valueColor: Color = .primary, badgeColor: Color = Color.primary.opacity(0.78), badgeAction: (detail: MetricDetail, perform: () -> Void)? = nil, isInteractive: Bool = false, contentHeight: CGFloat? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title
        self.icon = icon
        self.value = value
        self.badge = badge
        self.density = density
        self.valueColor = valueColor
        self.badgeColor = badgeColor
        self.badgeAction = badgeAction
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
            HStack(alignment: .center) {
                Label(title, systemImage: icon)
                    .font(AppTypography.cardTitle)
                    .lineLimit(1)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                Spacer()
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
                Text(value)
                    .font(AppTypography.metricValue)
                    .foregroundStyle(valueColor)
                    .contentTransition(.numericText())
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
