import AppKit
import SwiftUI

enum UpdateWindowLayout {
    static let promptSize = NSSize(width: 400, height: 140)
}

private struct UpdateAppIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

private struct UpdatePrompt<Content: View, Actions: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                UpdateAppIcon(size: 42)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    content()
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 10) {
                actions()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct UpdateCheckView: View {
    @ObservedObject var controller: UpdateCheckController

    var body: some View {
        UpdatePrompt(title: controller.result?.title ?? StatsL10n.text("update.checking")) {
            if let result = controller.result {
                ScrollView {
                    Text(verbatim: result.detail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
        } actions: {
            Spacer()
            Button(StatsL10n.text(controller.result == nil ? "update.install.cancel" : "update.check.close")) {
                controller.close()
            }
            .keyboardShortcut(.cancelAction)
        }
    }
}

// Only block structure is interpreted. Text is always verbatim: release content
// cannot load images, execute HTML, or create actionable embedded links.
struct UpdateReleaseNoteLine: Equatable {
    enum Kind: Equatable {
        case heading
        case bullet
        case paragraph
        case code
    }

    let kind: Kind
    let text: String

    static func parse(_ notes: String) -> [Self] {
        var result: [Self] = []
        var fence: String?
        var languageLevel: Int?
        var includeSection = true
        for rawLine in notes.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let marker = String(line.prefix(3))
                if fence == marker {
                    fence = nil
                } else if fence == nil {
                    fence = marker
                } else if includeSection {
                    result.append(Self(kind: .code, text: String(rawLine)))
                }
                continue
            }
            if fence != nil {
                if includeSection { result.append(Self(kind: .code, text: String(rawLine))) }
                continue
            }
            let hashes = line.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), line.dropFirst(hashes).first?.isWhitespace == true {
                let title = String(line.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
                if title.lowercased() == "english" || title == "中文" {
                    // Discard the release preamble only once a language section exists.
                    if languageLevel == nil { result.removeAll() }
                    languageLevel = hashes
                    includeSection = true
                } else if let languageLevel, hashes <= languageLevel {
                    includeSection = false
                }
                if includeSection { result.append(Self(kind: .heading, text: title)) }
                continue
            }
            guard includeSection else { continue }
            if let first = line.first, "-*+".contains(first), line.dropFirst().first?.isWhitespace == true {
                result.append(Self(kind: .bullet, text: String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else if !isReleaseMetadata(line) {
                result.append(Self(kind: .paragraph, text: line))
            }
        }
        return result
    }

    // Older releases have bilingual paragraphs without language headings.
    private static func isReleaseMetadata(_ line: String) -> Bool {
        line.hasPrefix("Core revision / 基础提交") || line.hasPrefix("Changes / 提交范围")
            || line.hasPrefix("Changes / 基础提交范围")
            || (line.hasPrefix("[Community ") && line.contains(" / 基础版 "))
            || line == "Pro-specific features are unchanged." || line == "Pro 专属功能保持不变。"
    }
}

private struct UpdateReleaseNotesView: View {
    let state: UpdateInstallationController.NotesState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch state {
                case .loading:
                    Text(StatsL10n.text("update.notes.loading"))
                        .foregroundStyle(.secondary)
                case let .loaded(lines):
                    if lines.isEmpty {
                        Text(StatsL10n.text("update.notes.empty"))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(lines.indices, id: \.self) { index in
                            lineView(lines[index])
                        }
                    }
                case .failed:
                    Text(StatsL10n.text("update.notes.failed"))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .textSelection(.enabled)
        }
        .background(Color.primary.opacity(0.025))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private func lineView(_ line: UpdateReleaseNoteLine) -> some View {
        switch line.kind {
        case .heading:
            Text(verbatim: line.text)
                .font(.headline)
                .padding(.top, 4)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: "•")
                Text(verbatim: line.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .paragraph:
            Text(verbatim: line.text)
        case .code:
            Text(verbatim: line.text)
                .font(.system(.body, design: .monospaced))
        }
    }
}

struct UpdatePreparationView: View {
    let progress: UpdatePreparationProgress
    let onCancel: () -> Void

    private var title: String {
        switch progress {
        case .preparing: return StatsL10n.text("update.install.preparing")
        case .downloading: return StatsL10n.text("update.install.downloading")
        case .verifying: return StatsL10n.text("update.install.verifying")
        case .homebrew: return StatsL10n.text("update.install.homebrew")
        }
    }

    private var fraction: Double? {
        guard case let .downloading(received, total) = progress, let total, total > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(total)))
    }

    private var detail: String? {
        guard case let .downloading(received, total) = progress else { return nil }
        let receivedText = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
        if let total, total > 0 {
            let totalText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            let percent = Int(min(1, max(0, Double(received) / Double(total))) * 100)
            return StatsL10n.format("update.install.download_progress", receivedText, totalText, Int64(percent))
        }
        return StatsL10n.format("update.install.download_received", receivedText)
    }

    var body: some View {
        UpdatePrompt(title: title) {
            VStack(alignment: .leading, spacing: 2) {
                if let fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                if let detail {
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } actions: {
            Spacer()
            Button(StatsL10n.text("update.install.cancel"), action: onCancel)
                .keyboardShortcut(.cancelAction)
        }
    }
}

struct UpdateInstallationView: View {
    @ObservedObject var controller: UpdateInstallationController

    var body: some View {
        Group {
            switch controller.state {
            case .details:
                details
                    .padding(18)
            case .confirming:
                UpdatePrompt(title: StatsL10n.text("update.confirm.title")) {
                    ScrollView {
                        Text(StatsL10n.text("update.alert.message"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } actions: {
                    Spacer()
                    Button(StatsL10n.text("update.install.confirm_cancel")) {
                        controller.cancelConfirmation()
                    }
                    .keyboardShortcut(.cancelAction)
                    Button(StatsL10n.text("update.install.action")) { controller.install() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            case .preparing:
                UpdatePreparationView(progress: controller.progress, onCancel: controller.cancel)
            case .prepared:
                ready
            case let .failed(message):
                failure(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            header(
                title: StatsL10n.format("update.alert.title", controller.release.version),
                subtitle: StatsL10n.format("update.version.transition", controller.currentVersion, controller.release.version),
                iconSize: 46
            )
            Text(StatsL10n.text("update.notes.title"))
                .font(.subheadline.weight(.semibold))
            UpdateReleaseNotesView(state: controller.notesState)
                .frame(minHeight: 100, maxHeight: .infinity)
            actions(showReleaseLink: true)
        }
    }

    private var ready: some View {
        UpdatePrompt(title: StatsL10n.text(controller.usesHomebrew ? "update.install.homebrew_ready" : "update.install.ready")) {
            ScrollView {
                Text(StatsL10n.text(controller.usesHomebrew ? "update.install.homebrew_ready_detail" : "update.install.ready_detail"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } actions: {
            actions(showReleaseLink: false)
        }
    }

    private func failure(_ message: String) -> some View {
        UpdatePrompt(title: StatsL10n.text("update.install.failed_title")) {
            ScrollView {
                Text(verbatim: StatsL10n.format("update.install.failed", message))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        } actions: {
            actions(showReleaseLink: true)
        }
    }

    private func header(title: String, subtitle: String? = nil, iconSize: CGFloat = 42) -> some View {
        HStack(alignment: .top, spacing: 14) {
            UpdateAppIcon(size: iconSize)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func actions(showReleaseLink: Bool) -> some View {
        HStack(spacing: 10) {
            if showReleaseLink && PrivateUpdateChannel.current == nil {
                Link(StatsL10n.text("update.alert.download"), destination: controller.release.downloadURL)
            }
            Spacer(minLength: 0)
            Button(StatsL10n.text("update.alert.later")) { controller.cancel() }
                .keyboardShortcut(.cancelAction)
            Button(controller.actionTitle) { controller.install() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}
