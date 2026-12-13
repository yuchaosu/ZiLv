import SwiftUI

/// 结果页顶部的总结：一句话概览 + 逐条结论 + 建议（本地规则生成）
struct LiftSummaryCard: View {
    let summary: LiftSummary
    /// 姿态分析进行中
    var analyzingPose = false
    /// 姿态分析的进度 0–1（nil = 不显示数字）
    var poseProgress: Double?

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("总结").font(.headline)
                Spacer()
                if let badge = summary.badge {
                    Text(badge.text)
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(color(badge.rating))
                        .background(color(badge.rating).opacity(0.15), in: Capsule())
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
            // 建议：智能建议（轨迹分析）在前，本地规则建议在后
            let suggestions = CoachAdvice.merged(rules: summary.suggestions, surface: .barPath)
            if !suggestions.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("建议").font(.caption.bold())
                    AdviceLinesView(lines: suggestions) { s in
                        Label { Text(s).font(.caption).fixedSize(horizontal: false, vertical: true) } icon: {
                            Image(systemName: "lightbulb").foregroundStyle(Color.brand)
                        }
                    }
                }
            }
            if analyzingPose {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在识别人体姿态，估计重心、脚掌位置和躯干前倾…" + (poseProgress.map { " \(Int($0 * 100))%" } ?? ""))
                        .font(.caption2).foregroundStyle(.secondary)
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
