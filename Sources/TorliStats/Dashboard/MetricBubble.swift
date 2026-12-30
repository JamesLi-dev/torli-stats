import SwiftUI

enum MetricDetail: String {
    case network, speedTest, memory, disk, cpu, gpu, fan, power, cycles
}

enum MetricBubbleStyle {
    static let labelFont = AppTypography.metadata
    static let valueFont = Font.system(size: 11, weight: .semibold, design: .rounded)
    static let rowHeight: CGFloat = 22
    static let verticalPadding: CGFloat = 9
    static let spacing: CGFloat = 6
}

struct MetricBadgeAnchors: PreferenceKey {
    static var defaultValue: [MetricDetail: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [MetricDetail: Anchor<CGRect>], nextValue: () -> [MetricDetail: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct MetricBubblePlacement {
    static let arrow: CGFloat = 7
    let frame: CGRect
    let arrowX: CGFloat
    let above: Bool

    init(anchor: CGRect, panel: CGSize, rows: Int, width preferredWidth: CGFloat = 264, contentHeight: CGFloat? = nil) {
        let margin: CGFloat = 6
        let gap: CGFloat = 5
        let width = min(preferredWidth, panel.width - 2 * margin)
        let height = (contentHeight ?? CGFloat(rows) * MetricBubbleStyle.rowHeight)
            + 2 * MetricBubbleStyle.verticalPadding + Self.arrow
        let below = panel.height - margin - anchor.maxY - gap
        let top = anchor.minY - gap - margin
        above = below < height && top > below
        let available = max(0, min(height, above ? top : below))
        let x = max(margin, min(anchor.midX - width / 2, panel.width - margin - width))
        let y = above ? anchor.minY - gap - available : anchor.maxY + gap
        frame = CGRect(x: x, y: y, width: width, height: available)
        arrowX = min(max(anchor.midX - x, 22), width - 22)
    }
}

private struct MetricBubbleShape: Shape {
    let arrowX: CGFloat
    let above: Bool

    func path(in rect: CGRect) -> Path {
        let top = MetricBubblePlacement.arrow
        let radius: CGFloat = 12
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: radius, y: top))
        path.addLine(to: CGPoint(x: arrowX - 7, y: top))
        path.addLine(to: CGPoint(x: arrowX, y: 0))
        path.addLine(to: CGPoint(x: arrowX + 7, y: top))
        path.addArc(tangent1End: CGPoint(x: w, y: top), tangent2End: CGPoint(x: w, y: h), radius: radius)
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: 0, y: h), radius: radius)
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: 0, y: top), tangent2End: CGPoint(x: w, y: top), radius: radius)
        path.closeSubpath()
        return above ? path.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)) : path
    }
}

struct MetricBubble<Content: View>: View {
    let anchor: CGRect
    let panelSize: CGSize
    let rowCount: Int
    let width: CGFloat
    var contentHeight: CGFloat? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let placement = MetricBubblePlacement(anchor: anchor, panel: panelSize, rows: rowCount, width: width, contentHeight: contentHeight)
        let shape = MetricBubbleShape(arrowX: placement.arrowX, above: placement.above)
        ScrollView(.vertical) {
            content()
                .font(MetricBubbleStyle.valueFont)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, 10)
        .padding(.vertical, MetricBubbleStyle.verticalPadding)
        .padding(placement.above ? .bottom : .top, MetricBubblePlacement.arrow)
        .frame(width: placement.frame.width, height: placement.frame.height)
        .background {
            shape.fill(.regularMaterial)
                .overlay(shape.fill(AppColors.card))
                .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.15), radius: 9, y: 3)
        }
        .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.6))
        .contentShape(shape)
        .position(x: placement.frame.midX, y: placement.frame.midY)
    }
}
