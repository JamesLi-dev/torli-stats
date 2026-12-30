import SwiftUI

private func label(_ key: String) -> String { StatsL10n.text("speed." + key) }

private extension SpeedNode {
    var title: String { label("node." + rawValue) }
}

private extension SpeedTestRecord {
    var source: String { SpeedNode(rawValue: node)?.title ?? "—" }

    var note: String? {
        var notes = [String]()
        if shortSample { notes.append(label("short")) }
        else if upload == nil { notes.append(label("downOnly")) }
        if downloadRamping == true { notes.append(label("ramping")) }
        if let latency, latency > 300 { notes.append(label("unreliable")) }
        else if let latency, latency > 80 { notes.append(label("highLatency")) }
        if let jitter, jitter > 40 { notes.append(label("highJitter")) }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    var headline: String {
        if let tier {
            return tier == 1000 ? label("gigabit") : StatsL10n.format("speed.tier", tier)
        }
        return download.map { StatsL10n.format("speed.measured", $0) } ?? label("quick")
    }

    var grade: String {
        guard let rating else { return label("unrated") }
        let text = label(rating.rawValue)
        return score.map { text + " " + StatsL10n.format("speed.score", $0) } ?? text
    }

    var variation: String { jitter.map { String(format: "%.1f ms", $0) } ?? "—" }

    var tint: Color {
        switch rating {
        case .exceptional, .excellent: return AppColors.success
        case .good: return AppColors.accent
        case .fair: return AppColors.warning
        case .poor: return AppColors.critical
        case nil: return .secondary
        }
    }

    var down: String { download.map { String(format: "%.2f Mbps", $0) } ?? "—" }
    var peak: String { downloadPeak.map { String(format: "%.2f Mbps", $0) } ?? "—" }
    var usage: String { StatsL10n.format("speed.usage", downloadedMB + uploadedMB) }
    var up: String { upload.map { String(format: "%.2f Mbps", $0) } ?? "—" }
    var ping: String { latency.map { String(format: "%.1f ms", $0) } ?? "—" }
}

struct SpeedTestBubble: View {
    let anchor: CGRect
    let panelSize: CGSize
    @ObservedObject var service: SpeedTestService
    let openHistory: () -> Void
    @State private var height: CGFloat?

    var body: some View {
        MetricBubble(anchor: anchor, panelSize: panelSize, rowCount: service.result == nil ? 4 : 8, width: 278, contentHeight: height) {
            VStack(spacing: MetricBubbleStyle.spacing) {
                if let record = service.result {
                    HStack {
                        Text(label("quality")).font(MetricBubbleStyle.labelFont).foregroundStyle(.secondary)
                        Spacer()
                        DashboardChip(text: record.grade, tint: record.tint, fontSize: 11, weight: .semibold)
                            .help(label("weights"))
                    }
                    Text(record.headline)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    VStack(spacing: 0) {
                        row("download", record.down)
                        row("peak", record.peak)
                        row("upload", record.up)
                        row("latency", record.ping)
                        row("jitter", record.variation)
                        row("node", record.source)
                    }.monospacedDigit()
                    if let note = record.note { Text(note).font(MetricBubbleStyle.labelFont).foregroundStyle(.secondary) }
                } else {
                    HStack {
                        Label(label("quick"), systemImage: "speedometer")
                            .font(MetricBubbleStyle.labelFont)
                        Spacer()
                        Text(service.node?.title ?? label("auto")).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                SpeedTestControls(service: service, compact: true)
                Divider()
                Button(action: openHistory) {
                    HStack {
                        Text(FeatureRegistry.shared.speedTest?.dashboardLinkTitle ?? label("history"))
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .frame(minHeight: MetricBubbleStyle.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height = $0 }
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(label(key)).font(MetricBubbleStyle.labelFont).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .frame(minHeight: MetricBubbleStyle.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

private struct SpeedTestControls: View {
    @ObservedObject var service: SpeedTestService
    let compact: Bool
    private var captionFont: Font { compact ? MetricBubbleStyle.labelFont : .caption }
    private var spacing: CGFloat { compact ? MetricBubbleStyle.spacing : 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if let phase = service.phase {
                HStack(spacing: spacing) {
                    ProgressView().controlSize(.small)
                    Text(label(service.stopping ? "stopping" : phase.rawValue))
                    Text(String(format: "%.1f s", Double(service.elapsedMS) / 1000)).monospacedDigit()
                    Spacer(minLength: 0)
                    Button(StatsL10n.text("common.cancel")) { service.cancel() }
                        .disabled(service.stopping)
                }
                if !compact, let node = service.node { Text(node.title).foregroundStyle(.secondary) }
                Text(label("traffic")).font(captionFont).foregroundStyle(.secondary)
            } else if service.privacy {
                Label(label("privacy"), systemImage: "eye.slash")
                    .foregroundStyle(.secondary)
            } else {
                if let issue = service.issue {
                    Text(label(issue.rawValue)).foregroundStyle(AppColors.warning)
                }
                if compact {
                    Text(label(service.result == nil ? "disclosure" : "budget"))
                        .foregroundStyle(.secondary).font(captionFont)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        if let record = service.result {
                            Text(record.usage).monospacedDigit()
                                .help(record.date.formatted())
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        startButton
                    }
                } else {
                    HStack(spacing: SettingsLayoutMetrics.columnSpacing) {
                        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.rowSpacing) {
                            Text(label("disclosure"))
                            Text(label("estimate"))
                        }
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        startButton
                    }
                }
            }
            if let warning = service.historyWarning {
                Text(StatsL10n.text(warning)).font(captionFont).foregroundStyle(AppColors.warning)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .controlSize(compact ? .small : .regular)
    }

    private var startButton: some View {
        Button {
            service.startQuick()
        } label: {
            Label(label(service.issue != nil ? "retry" : service.result == nil ? "start" : "again"),
                  systemImage: "speedometer")
        }
        .buttonStyle(.borderedProminent)
        .fixedSize()
    }
}

struct SpeedTestSettings: View {
    @ObservedObject var service: SpeedTestService
    @State private var confirmingClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.sectionSpacing) {
            SettingsSection(title: "speed.quick") {
                SpeedTestControls(service: service, compact: false)
                if let last = service.result ?? service.records.first {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label("latest") + " · " + last.source).font(.caption).foregroundStyle(.secondary)
                            Text(last.headline).font(.title2.bold())
                        }
                        DashboardChip(text: last.grade, tint: last.tint, fontSize: 11)
                            .help(last.score == nil ? last.grade : label("weights"))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(last.date, format: .dateTime.year().month().day().hour().minute())
                            Text(last.usage).font(.caption).monospacedDigit()
                        }.foregroundStyle(.secondary)
                    }
                    HStack(spacing: SettingsLayoutMetrics.groupSpacing) {
                        metric("download", last.down, "arrow.down")
                        metric("peak", last.peak, "chart.line.uptrend.xyaxis")
                        metric("upload", last.up, "arrow.up")
                        metric("latency", last.ping, "timer")
                        metric("jitter", last.variation, "waveform")
                    }
                    if let note = last.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }
            SettingsSection(title: "speed.history") {
                HStack {
                    Text(label("local")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(label("clear"), role: .destructive) { confirmingClear = true }
                        .disabled(service.records.isEmpty && service.historyWarning != "speed.damaged")
                        .confirmationDialog(label("confirm"), isPresented: $confirmingClear, titleVisibility: .visible) {
                            Button(label("clear"), role: .destructive) { service.clearHistory() }
                            Button(StatsL10n.text("common.cancel"), role: .cancel) {}
                        }
                }
                if service.records.isEmpty {
                    Text(label("empty")).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 22)
                } else {
                    Divider()
                    LazyVStack(spacing: SettingsLayoutMetrics.rowSpacing) {
                        historyHeader
                        ForEach(service.records) { record in
                            Divider()
                            historyRow(record)
                        }
                    }
                }
            }.id("speed.history")
        }
    }

    // Keep lazy rows aligned even when a record has no peak, rating or jitter.
    private enum HistoryLayout {
        static let dateWidth: CGFloat = 168
        static let ratingWidth: CGFloat = 128
        static let actionWidth: CGFloat = 22
        static let spacing: CGFloat = 10
    }

    private var historyHeader: some View {
        HStack(spacing: HistoryLayout.spacing) {
            Text(label("time_source"))
                .frame(width: HistoryLayout.dateWidth, alignment: .leading)
            ForEach(["download", "upload", "latency"], id: \.self) { key in
                Text(label(key) + (key == "latency" ? " (ms)" : " (Mbps)"))
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
            }
            Text(label("rating"))
                .frame(width: HistoryLayout.ratingWidth, alignment: .center)
            Color.clear.frame(width: HistoryLayout.actionWidth, height: 1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private func historyRow(_ record: SpeedTestRecord) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HistoryLayout.spacing) {
            VStack(alignment: .leading, spacing: 3) {
                Text(record.date, format: .dateTime.year().month().day().hour().minute())
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(StatsL10n.text("network." + record.connection) + " · " + record.source)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: HistoryLayout.dateWidth, alignment: .leading)

            historyValue("download", record.download, detail: record.downloadPeak, detailKey: "peak_short")
            historyValue("upload", record.upload)
            historyValue("latency", record.latency, detail: record.jitter, detailKey: "jitter")
            DashboardChip(text: record.grade, tint: record.tint, fontSize: 10)
                .frame(width: HistoryLayout.ratingWidth)
                .help(record.score == nil ? record.grade : label("weights"))
            Button(role: .destructive) { service.delete(record.id) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .frame(width: HistoryLayout.actionWidth)
            .accessibilityLabel(label("delete") + " " + record.date.formatted())
            .help(label("delete"))
        }
        .font(.callout)
    }

    private func historyValue(_ key: String, _ value: Double?, detail: Double? = nil, detailKey: String? = nil) -> some View {
        let format = key == "latency" ? "%.1f" : "%.2f"
        let unit = key == "latency" ? "ms" : "Mbps"
        let number = value.map { String(format: format, $0) } ?? "—"
        return VStack(alignment: .trailing, spacing: 3) {
            Text(number)
                .fontWeight(.medium)
                .accessibilityLabel(label(key) + " " + number + " " + unit)
            if let detail, let detailKey {
                Text(label(detailKey) + " " + String(format: format, detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    private func metric(_ key: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label(key), systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).monospacedDigit().fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
