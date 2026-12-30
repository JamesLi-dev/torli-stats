import SwiftUI

enum SettingsLayoutMetrics {
    static let sectionSpacing: CGFloat = AppMetrics.sectionSpacing + 8
    static let rowHeight: CGFloat = 26
    static let readingRowHeight: CGFloat = 20
    static let rowSpacing: CGFloat = 6
    static let groupSpacing: CGFloat = 12
    static let dependentIndent: CGFloat = 20
    static let columnSpacing: CGFloat = 20
    static let controlColumnWidth: CGFloat = 268
    static let menuWidth: CGFloat = 84
}

extension View {
    /// Size the button independently of the field column. Reserve room for the menu arrows
    /// and use the longest localized option so changing the selection never shifts the label.
    func settingsMenuPicker(fitting options: [String] = []) -> some View {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let textWidth = options.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let width = max(SettingsLayoutMetrics.menuWidth, ceil(textWidth) + 40)
        let picker = pickerStyle(.menu)
        return Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                picker.buttonSizing(.flexible)
            } else {
                picker
            }
            #else
            picker
            #endif
        }
        .frame(width: width)
    }
}

/// Keep related buttons together when the status or label needs its own line.
struct SettingsActionRow<Leading: View, Actions: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let actions: Actions

    private var actionGroup: some View {
        HStack(spacing: AppMetrics.contentPadding) { actions }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                leading
                Spacer(minLength: SettingsLayoutMetrics.groupSpacing)
                actionGroup
            }
            VStack(alignment: .leading, spacing: SettingsLayoutMetrics.rowSpacing) {
                leading
                actionGroup.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, minHeight: SettingsLayoutMetrics.rowHeight, alignment: .leading)
    }
}

struct SettingsFieldGroup<Heading: View, Content: View>: View {
    var rowHeight = SettingsLayoutMetrics.rowHeight
    @ViewBuilder let heading: Heading
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: SettingsLayoutMetrics.columnSpacing) {
            heading
                .frame(minHeight: rowHeight)
            VStack(alignment: .trailing, spacing: SettingsLayoutMetrics.rowSpacing) {
                content
            }
        }
    }
}

/// Only single-control rows should replace the control's accessibility label.
/// Compound values (such as two time pickers) keep their individual names.
struct SettingsFieldLine<Label: View, Value: View>: View {
    var rowHeight = SettingsLayoutMetrics.rowHeight
    @ViewBuilder let label: Label
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: SettingsLayoutMetrics.columnSpacing) {
            label
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
            value
                .frame(width: SettingsLayoutMetrics.controlColumnWidth, alignment: .trailing)
        }
        .frame(minHeight: rowHeight)
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    let onLabelTap: (() -> Void)?
    let control: Control

    init(_ title: String, onLabelTap: (() -> Void)? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.onLabelTap = onLabelTap
        self.control = control()
    }

    @ViewBuilder
    private var label: some View {
        if let onLabelTap {
            Button(title, action: onLabelTap)
                .buttonStyle(.plain)
                .focusable(false)
        } else {
            Text(title)
        }
    }

    var body: some View {
        SettingsFieldLine {
            label.accessibilityHidden(true)
        } value: {
            control.labelsHidden().accessibilityLabel(title)
        }
    }
}

struct SettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        self._isOn = isOn
    }

    var body: some View {
        SettingsRow(title, onLabelTap: { isOn.toggle() }) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
        }
    }
}

/// For switches outside the aligned field column. Only the switch participates in keyboard and VoiceOver navigation.
struct SettingsLabeledSwitch: View {
    let title: String
    @Binding var isOn: Bool
    var status: (text: String, color: Color)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Button(title) { isOn.toggle() }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            if let status {
                Circle().fill(status.color).frame(width: 7, height: 7)
                    .padding(.leading, 5)
                    .accessibilityHidden(true)
                Text(status.text).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

struct SettingsDependentGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayoutMetrics.rowSpacing) {
            content
        }
        .padding(.leading, SettingsLayoutMetrics.dependentIndent)
    }
}

/// Limit the column count even when the settings window is very wide.
private struct SettingsGrid<Content: View>: View {
    let columns: Int
    let minimumColumnWidth: CGFloat
    let content: Content

    var body: some View {
        let spacing = SettingsLayoutMetrics.columnSpacing
        ViewThatFits(in: .horizontal) {
            grid(columns, spacing: spacing)
                .frame(minWidth: minimumColumnWidth * CGFloat(columns) + spacing * CGFloat(columns - 1))
            grid(columns - 1, spacing: spacing)
        }
    }

    private func grid(_ count: Int, spacing: CGFloat) -> some View {
        let item = GridItem(.flexible(), spacing: spacing, alignment: .leading)
        return LazyVGrid(
            columns: Array(repeating: item, count: count),
            alignment: .leading,
            spacing: SettingsLayoutMetrics.rowSpacing
        ) {
            content
        }
    }
}

struct SettingsOptionGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        SettingsGrid(columns: 3, minimumColumnWidth: 180, content: content)
            .toggleStyle(.checkbox)
    }
}

struct SettingsReorderSlots<Item: Hashable> {
    let visibleItems: [Item]
    let frames: [Item: CGRect]

    func target(at point: CGPoint) -> Item? {
        visibleItems.first { item in
            guard let frame = frames[item], !frame.isEmpty else { return false }
            return frame.insetBy(
                dx: -SettingsLayoutMetrics.columnSpacing / 2,
                dy: -SettingsLayoutMetrics.rowSpacing / 2
            ).contains(point)
        }
    }

    func moving(_ item: Item, to point: CGPoint, in order: [Item]) -> [Item]? {
        guard visibleItems.contains(item), let target = target(at: point), target != item,
              let source = order.firstIndex(of: item),
              let destination = order.firstIndex(of: target) else { return nil }

        // Resolve the visible destination in the full order, including disabled items.
        var result = order
        result.remove(at: source)
        result.insert(item, at: destination)
        return result
    }
}

struct SettingsReorderGrid<Item: Hashable, Row: View>: View {
    let visibleItems: [Item]
    @Binding var order: [Item]
    @ViewBuilder let row: (Item) -> Row

    @Namespace private var gridSpace
    @State private var frames: [Item: CGRect] = [:]
    @GestureState private var drag: (item: Item, value: DragGesture.Value)?

    private var slots: SettingsReorderSlots<Item> {
        SettingsReorderSlots(visibleItems: visibleItems, frames: frames)
    }

    var body: some View {
        SettingsGrid(columns: 2, minimumColumnWidth: 276, content: rows)
            .coordinateSpace(name: gridSpace)
    }

    private var rows: some View {
        let target = drag.flatMap { slots.target(at: $0.value.location) }
        return ForEach(visibleItems, id: \.self) { item in
            let isDragging = drag?.item == item
            row(item)
                .background {
                    let shape = RoundedRectangle(cornerRadius: AppMetrics.compactCornerRadius)
                    if isDragging {
                        shape.fill(.regularMaterial)
                    } else if target == item {
                        shape.fill(Color.accentColor.opacity(0.15))
                    }
                }
                .offset(isDragging ? drag?.value.translation ?? .zero : .zero)
                // Measure the stationary slot outside the visual drag offset.
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(gridSpace))
                } action: { frame in
                    frames[item] = frame
                }
                .zIndex(isDragging ? 1 : 0)
                .gesture(reorderGesture(for: item))
        }
    }

    private func reorderGesture(for item: Item) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(gridSpace))
            .updating($drag) { value, state, _ in state = (item, value) }
            .onEnded { value in
                guard let updated = slots.moving(item, to: value.location, in: order) else { return }
                withAnimation(.easeInOut(duration: 0.15)) { order = updated }
            }
    }
}
