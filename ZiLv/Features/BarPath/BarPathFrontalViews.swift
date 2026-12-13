import SwiftUI
import Charts

// MARK: - 正面拍摄的结果卡片：左右平衡数据、倾斜曲线、画面叠加

/// 整个动作 + 每次动作的左右平衡数据
struct BarPathBalanceCard: View {
    let frontal: BarPathFrontal.Result
    let implement: BarPathImplement
    var onSelectRep: ((Int) -> Void)?

    private func value(_ m: BarPathFrontal.Metric, _ v: Double?) -> String {
        guard let v else { return "—" }
        let lower = m != .shift
        let dir = lower ? (v >= 0 ? "左低" : "右低") : (v >= 0 ? "偏左" : "偏右")
        return "\(dir) " + magnitude(m, v)
    }

    private func magnitude(_ m: BarPathFrontal.Metric, _ v: Double) -> String {
        if isAngle(m) { return String(format: "%.1f°", abs(v)) }
        return frontal.metres ? String(format: "%.1f cm", abs(v) * 100) : String(format: "%.0f px", abs(v))
    }

    private func isAngle(_ m: BarPathFrontal.Metric) -> Bool {
        m == .shoulder || m == .hip || (m == .hands && frontal.handsAsTilt == true)
    }

    private func title(_ m: BarPathFrontal.Metric) -> String {
        switch m {
        case .shoulder: "肩线倾斜"
        case .hip: "髋线倾斜"
        case .hands: frontal.handsAsTilt == true ? "杠铃倾斜" : "两手高度差"
        case .shift: "重心左右偏移"
        }
    }

    private var metrics: [BarPathFrontal.Metric] {
        BarPathFrontal.Metric.allCases.filter { frontal.overall[$0] != nil }
    }

    var body: some View {
        Card {
            Text("左右平衡（整个动作）").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("指标").gridColumnAlignment(.leading)
                    Text("平均"); Text("最大")
                }
                .font(.caption2).foregroundStyle(.secondary)
                ForEach(metrics, id: \.self) { m in
                    let s = frontal.overall[m]!
                    GridRow {
                        Text(title(m))
                        Text(value(m, s.mean))
                        Text(value(m, s.peak))
                    }
                    .font(.caption.monospacedDigit())
                }
            }
            .frame(maxWidth: .infinity)

            if !frontal.reps.isEmpty {
                Divider()
                Text("每次动作").font(.subheadline.bold())
                let showKnee = frontal.reps.contains { $0.valgusLeft != nil || $0.valgusRight != nil }
                Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("次").gridColumnAlignment(.leading)
                        ForEach(metrics, id: \.self) { m in Text(shortTitle(m)) }
                        if showKnee { Text("膝内扣 左/右") }
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    ForEach(frontal.reps) { rep in
                        GridRow {
                            HStack(spacing: 4) {
                                Circle().fill(BarPathFormat.color(forRep: rep.index)).frame(width: 8, height: 8)
                                Text("\(rep.index)")
                            }
                            ForEach(metrics, id: \.self) { m in
                                Text(value(m, rep.stats[m]?.peak))
                                    .foregroundStyle(flagged(m, rep.stats[m]?.peak) ? .orange : .primary)
                            }
                            if showKnee {
                                Text("\(rep.valgusLeft.map { String(format: "%.0f°", $0) } ?? "—")/\(rep.valgusRight.map { String(format: "%.0f°", $0) } ?? "—")")
                            }
                        }
                        .font(.caption.monospacedDigit())
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectRep?(rep.index) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Text("左右指训练者本人的左右。倾斜：「左低」= 左侧比右侧低；重心：相对两脚中点偏向哪侧。每次动作列出的是该次中绝对值最大的值，橙色为超过提示阈值（肩 / 髋 / 杠铃 \(Int(BarPathFrontal.tiltPeak))°，长度 \(Int(BarPathFrontal.lengthPeak * 100)) cm）。膝内扣为最低点髋-膝-踝的正面投影角，正 = 膝盖向内。由人体姿态估计，阈值为经验值。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func shortTitle(_ m: BarPathFrontal.Metric) -> String {
        switch m {
        case .shoulder: "肩"
        case .hip: "髋"
        case .hands: frontal.handsAsTilt == true ? "杠铃" : "两手"
        case .shift: "重心"
        }
    }

    private func flagged(_ m: BarPathFrontal.Metric, _ v: Double?) -> Bool {
        guard let v else { return false }
        if isAngle(m) { return abs(v) > BarPathFrontal.tiltPeak }
        return frontal.metres && abs(v) > BarPathFrontal.lengthPeak
    }
}

/// 肩线 / 髋线 / 杠铃倾斜随时间变化（度，正 = 左侧低）
struct BarPathTiltChart: View {
    let frontal: BarPathFrontal.Result
    let analysis: BarPathMetrics.Result
    var time: Double?

    private struct P: Identifiable {
        var id: String { "\(series)-\(t)" }
        var t: Double
        var v: Double
        var series: String
    }

    private var points: [P] {
        let step = max(1, frontal.frames.count / 300)
        var out: [P] = []
        for i in stride(from: 0, to: frontal.frames.count, by: step) {
            let f = frontal.frames[i]
            if let v = f.shoulderTilt { out.append(P(t: f.t, v: v, series: "肩线")) }
            if let v = f.hipTilt { out.append(P(t: f.t, v: v, series: "髋线")) }
            if frontal.handsAsTilt == true, let v = f.handTilt { out.append(P(t: f.t, v: v, series: "杠铃")) }
        }
        return out
    }

    var body: some View {
        Card {
            Text("倾斜角（°，正 = 左侧低）").font(.headline)
            Chart {
                RectangleMark(yStart: .value("下限", -BarPathFrontal.tiltGood), yEnd: .value("上限", BarPathFrontal.tiltGood))
                    .foregroundStyle(.green.opacity(0.08))
                ForEach(analysis.reps) { r in
                    RuleMark(x: .value("开始", r.start))
                        .foregroundStyle(BarPathFormat.color(forRep: r.index).opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                ForEach(points) { p in
                    LineMark(x: .value("时间", p.t), y: .value("倾斜", p.v), series: .value("部位", p.series))
                        .foregroundStyle(by: .value("部位", p.series))
                }
                RuleMark(y: .value("零", 0)).foregroundStyle(.secondary.opacity(0.5))
                if let time { RuleMark(x: .value("当前", time)).foregroundStyle(.primary.opacity(0.6)) }
            }
            .chartForegroundStyleScale(["肩线": Color.cyan, "髋线": Color.pink, "杠铃": Color.yellow])
            .chartXAxisLabel("秒")
            .frame(height: 180)
            Text("绿色带为 ±\(Int(BarPathFrontal.tiltGood))°（基本水平）；虚线为每次动作开始。\(frontal.roll.map { String(format: "已按录像时手机倾斜 %.1f° 修正。", $0) } ?? "没有手机水平数据，未修正。")")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

/// 正面画面叠加：当前帧的肩线、髋线、两手连线和两脚中点竖线
struct BarPathFrontalOverlay: View {
    var pose: PoseFrame?
    var feetMidX: Double?

    static let shoulderColor = Color.cyan
    static let hipColor = Color.pink
    static let handColor = Color.yellow

    var body: some View {
        Canvas { ctx, size in
            if let feetMidX {
                var line = Path()
                line.move(to: CGPoint(x: feetMidX * size.width, y: 0))
                line.addLine(to: CGPoint(x: feetMidX * size.width, y: size.height))
                ctx.stroke(line, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
            }
            guard let pose else { return }
            func pt(_ j: PoseJoint) -> CGPoint? {
                pose.point(j).map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            }
            for (l, r, color) in [(PoseJoint.leftShoulder, PoseJoint.rightShoulder, Self.shoulderColor),
                                  (.leftHip, .rightHip, Self.hipColor), (.leftWrist, .rightWrist, Self.handColor)] {
                guard let a = pt(l), let b = pt(r) else { continue }
                var p = Path()
                p.move(to: a); p.addLine(to: b)
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                for c in [a, b] {
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(color))
                }
            }
            // 身体中线：两髋中点 → 两脚中点
            if let lh = pt(.leftHip), let rh = pt(.rightHip), let la = pt(.leftAnkle), let ra = pt(.rightAnkle) {
                var p = Path()
                p.move(to: CGPoint(x: (lh.x + rh.x) / 2, y: (lh.y + rh.y) / 2))
                p.addLine(to: CGPoint(x: (la.x + ra.x) / 2, y: (la.y + ra.y) / 2))
                ctx.stroke(p, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .allowsHitTesting(false)
    }
}
