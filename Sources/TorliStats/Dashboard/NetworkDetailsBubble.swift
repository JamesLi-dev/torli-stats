import SwiftUI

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

    private var wifi: Bool { connection.kind == .wifi }
    private var offline: Bool { connection.kind == .offline }
    private var hidden: String { StatsL10n.text("network.hidden") }

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: wifi ? 7 : 6, width: 264) {
            rows
        }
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
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: MetricBubbleStyle.spacing) {
            Text(title)
                .font(MetricBubbleStyle.labelFont)
                .foregroundStyle(.primary.opacity(0.68))
                .frame(width: 45, alignment: .leading)
            content()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.83)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: MetricBubbleStyle.rowHeight)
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
                    .frame(width: 18, height: MetricBubbleStyle.rowHeight)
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
