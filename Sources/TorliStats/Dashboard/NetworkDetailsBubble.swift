import SwiftUI

struct NetworkBadgeAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct NetworkBubblePlacement {
    static let arrow: CGFloat = 7
    let frame: CGRect
    let arrowX: CGFloat
    let above: Bool

    init(anchor: CGRect, panel: CGSize, rows: Int) {
        let margin: CGFloat = 6
        let gap: CGFloat = 5
        let width = min(264, panel.width - 2 * margin)
        let height = CGFloat(rows) * 26 + 22 + Self.arrow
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

private struct NetworkBubbleShape: Shape {
    let arrowX: CGFloat
    let above: Bool

    func path(in rect: CGRect) -> Path {
        let top = NetworkBubblePlacement.arrow
        let radius: CGFloat = 15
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

struct NetworkDetailsBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    let connection: NetworkConnection
    let store: NetworkConnectionStore
    let privacy: Bool
    let autoLookup: Bool

    @State private var local = NetworkDetails()
    @State private var info: PublicNetworkInfo?
    @State private var failed = false
    @State private var loading = false
    @State private var attempts = 0
    @State private var copied: String?
    @Environment(\.colorScheme) private var scheme

    private var wifi: Bool { connection.kind == .wifi }
    private var offline: Bool { connection.kind == .offline }
    private var hidden: String { StatsL10n.text("network.hidden") }

    var body: some View {
        let placement = NetworkBubblePlacement(anchor: anchor, panel: panelSize, rows: wifi ? 7 : 6)
        let shape = NetworkBubbleShape(arrowX: placement.arrowX, above: placement.above)
        ScrollView(.vertical) {
            rows
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .padding(placement.above ? .bottom : .top, NetworkBubblePlacement.arrow)
        .frame(width: placement.frame.width, height: placement.frame.height)
        .background {
            shape.fill(.regularMaterial)
                .overlay(shape.fill(AppColors.card))
                .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.15), radius: 9, y: 3)
        }
        .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.6))
        .contentShape(shape)
        .position(x: placement.frame.midX, y: placement.frame.midY)
        .task(id: privacy) {
            repeat {
                let sample = await NetworkDetailsReader.read(connection, hideAddress: privacy)
                guard !Task.isCancelled else { return }
                local = sample
                guard wifi else { return }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            } while !Task.isCancelled
        }
        .task(id: LookupID(privacy: privacy, automatic: autoLookup, attempts: attempts)) {
            failed = false
            info = nil
            let requested = autoLookup || attempts > 0
            loading = requested && !privacy && !offline
            do {
                let result = try await store.lookup(privacyMode: privacy, requested: requested)
                guard !Task.isCancelled else { return }
                info = result
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            loading = false
        }
        .task(id: copied) {
            guard copied != nil else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            copied = nil
        }
    }

    private struct LookupID: Equatable {
        let privacy: Bool
        let automatic: Bool
        let attempts: Int
    }

    private var rows: some View {
        VStack(spacing: 0) {
            row("IPv4") { address(local.ipv4) }
            row(StatsL10n.text("network.public")) {
                if privacy || offline || info != nil {
                    address(info?.ip)
                } else if loading {
                    Text(StatsL10n.text("network.loading")).foregroundStyle(.secondary)
                } else {
                    Button(StatsL10n.text(failed ? "network.retry" : "network.query")) { attempts += 1 }
                        .buttonStyle(.link)
                        .help(StatsL10n.text("network.lookup_help"))
                }
            }
            row(StatsL10n.text("network.location")) { value(privacy ? hidden : info?.location?.displayName) }
            row(StatsL10n.text("network.isp")) { value(privacy ? hidden : info?.isp?.displayName) }
            row(StatsL10n.text("network.proxy")) { value(local.proxy.title) }
            if wifi {
                row(StatsL10n.text("network.signal")) { value(local.signal, mono: true) }
            }
            row(StatsL10n.text("network.link")) { value(local.link, mono: true) }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(.primary.opacity(0.68))
                .frame(width: 51, alignment: .leading)
            content()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.83)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    private func value(_ text: String?, mono: Bool = false) -> some View {
        Text(text ?? "—")
            .fontDesign(mono ? .monospaced : .rounded)
            .help(text ?? "")
    }

    @ViewBuilder private func address(_ text: String?) -> some View {
        if privacy {
            Text(hidden)
        } else if let text {
            value(text, mono: true).truncationMode(.middle)
            Button {
                NSPasteboard.general.clearContents()
                if NSPasteboard.general.setString(text, forType: .string) { copied = text }
            } label: {
                Image(systemName: copied == text ? "checkmark" : "square.on.square")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(StatsL10n.text("network.copy"))
            .accessibilityLabel(StatsL10n.text("network.copy") + " " + text)
        } else {
            Text("—")
        }
    }
}
