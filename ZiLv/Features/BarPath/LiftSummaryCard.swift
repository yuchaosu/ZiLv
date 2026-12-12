import SwiftUI

/// 结果页顶部的总结：一句话概览 + 逐条结论 + 建议（本地规则生成）
struct LiftSummaryCard: View {
    let summary: LiftSummary
    /// 姿态分析进行中
    var analyzingPose = false

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("总结").font(.headline)
                Spacer()
                if let s = summary.stability {
                    Text("水平 " + s.rawValue)
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(color(s))
                        .background(color(s).opacity(0.15), in: Capsule())
                }
            }
            Text(summary.headline).font(.subheadline.bold().monospacedDigit())
            VStack(alignment: .leading, spacing: 6) {
                ForEach(summary.lines, id: \.self) { line in
                    Label {
                        Text(line.text).font(.caption).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: icon(line.level)).foregroundStyle(tint(line.level))
                    }
                }
            }
            if !summary.suggestions.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("建议").font(.caption.bold())
                    ForEach(summary.suggestions, id: \.self) { s in
                        Label { Text(s).font(.caption).fixedSize(horizontal: false, vertical: true) } icon: {
                            Image(systemName: "lightbulb").foregroundStyle(Color.brand)
                        }
                    }
                }
            }
            if analyzingPose {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在识别人体姿态，估计躯干前倾…").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func color(_ s: LiftStability) -> Color {
        switch s {
        case .stable: .green
        case .fair: .orange
        case .shaky: .red
        }
    }

    private func icon(_ l: LiftSummary.Level) -> String {
        switch l {
        case .good: "checkmark.circle.fill"
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private func tint(_ l: LiftSummary.Level) -> Color {
        switch l {
        case .good: .green
        case .info: .secondary
        case .warning: .orange
        }
    }
}
