import SwiftUI

/// 补记表单里的距离一行：从「健康」取到时显示「来自健康」小字，用户可以改（改了以用户为准）
struct HealthDistanceField: View {
    @Binding var fill: HealthDistanceAutoFill
    var title = "距离（km）"

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(fill.source == .health ? "距离（km，来自健康）" : title) {
                TextField("可选", value: Binding(get: { fill.km }, set: { fill.userSet($0) }), format: .number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("health-distance-field")
            }
            if let f = fill.found, fill.source == .health {
                Text(f.note + "，可以修改").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
