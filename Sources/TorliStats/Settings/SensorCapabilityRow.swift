import SwiftUI

struct SensorCapabilityRow: View {
    let title: String
    let isAvailable: Bool
    let reason: String

    var body: some View {
        SettingsFieldLine(rowHeight: SettingsLayoutMetrics.readingRowHeight) {
            Text(title)
        } value: {
            Label {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: isAvailable ? "checkmark.circle.fill" : "minus.circle")
                    .foregroundStyle(isAvailable ? .green : .secondary)
            }
        }
        .help(reason)
    }
}
