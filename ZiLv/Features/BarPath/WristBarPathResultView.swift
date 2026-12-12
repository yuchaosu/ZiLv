import SwiftUI
import Charts

/// 一条杠铃轨迹记录的详情：视频分析或手表腕部轨迹
struct BarPathSessionDetailView: View {
    let session: BarPathSession

    var body: some View {
        if session.isWrist {
            if let p = session.wristPayload {
                WristBarPathResultView(payload: p)
            } else {
                ContentUnavailableView("数据已损坏", systemImage: "exclamationmark.triangle")
            }
        } else {
            BarPathResultView(recording: BarPathRecording(session: session), title: session.exerciseName)
        }
    }
}

/// Apple Watch 加速度计测得的腕部轨迹：轨迹图、每次动作的速度 / 行程 / 水平偏移
struct WristBarPathResultView: View {
    let payload: WatchBarPathPayload
    private var result: WristBarPath.Result { payload.result }

    enum Projection: String, CaseIterable, Identifiable {
        case side = "侧视", top = "俯视", front = "正视"
        var id: String { rawValue }
    }
    @State private var projection = Projection.side
    @State private var exaggerate = false
    @State private var selectedRep: Int?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LiftSummaryCard(summary: LiftPathReport.summarize(exerciseName: payload.exerciseName, source: .watch, metres: true,
                                                                  directionKnown: false, reps: result.liftMetrics))
                summaryCard
                pathCard
                if !result.reps.isEmpty { repsCard }
                velocityCard
                Label("测量的是戴表手腕的运动，不是杠铃中心；由加速度二次积分得到，数值为估计值。竖直行程和速度较可靠，水平偏移只供参考。",
                      systemImage: "applewatch")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(payload.exerciseName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cm(_ m: Double) -> String { String(format: "%.1f cm", m * 100) }
    private func signedCm(_ m: Double) -> String { String(format: "%+.1f", m * 100) }
    private func mps(_ v: Double?) -> String { v.map { String(format: "%.2f m/s", $0) } ?? "—" }

    // MARK: 摘要

    private var summaryCard: some View {
        Card {
            HStack {
                Text("数据").font(.headline)
                Spacer()
                Label("Apple Watch", systemImage: "applewatch").font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                stat("次数", "\(result.reps.count)")
                stat("平均行程", result.meanROM.map(cm) ?? "—")
                stat("速度损失", BarPathFormat.percent(result.velocityLoss))
                stat("平均速度", mps(result.meanVelocity))
                stat("最快一次", mps(result.bestVelocity))
                stat("最大前后偏移", result.reps.isEmpty ? "—" : cm(result.maxForward))
            }
            if result.reps.isEmpty {
                Text("没有识别到完整的动作次数（竖直行程至少 10 cm）。请把表戴在握杠的手腕上，开始和结束时保持静止。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if result.stillCount < result.reps.count {
                Label("动作之间几乎没有停顿，积分误差会累积，水平偏移可能不准。每次在顶端稍停一下效果更好。",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            Text("\(payload.weightKg > 0 ? payload.weightKg.weightText + " · " : "")\(payload.sensor) · \(String(format: "%.0f s", result.duration))")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 轨迹图

    private struct PlotPoint: Identifiable {
        var id: Int
        var rep: Int
        var x: Double
        var y: Double
    }

    /// 每次动作的轨迹，以该次开始位置为原点（厘米）
    private var plotPoints: [PlotPoint] {
        let k = exaggerate ? 3.0 : 1.0
        var out: [PlotPoint] = []
        for rep in result.reps where selectedRep == nil || selectedRep == rep.index {
            let pts = result.path(of: rep)
            guard let o = pts.first else { continue }
            for p in pts {
                let f = (p.forward - o.forward) * 100, s = (p.side - o.side) * 100, z = (p.z - o.z) * 100
                let (x, y): (Double, Double)
                switch projection {
                case .side: (x, y) = (f * k, z)
                case .top: (x, y) = (f, s)
                case .front: (x, y) = (s * k, z)
                }
                out.append(PlotPoint(id: out.count, rep: rep.index, x: x, y: y))
            }
        }
        return out
    }

    /// 横纵同比例：取两轴中较大的范围
    private func domains(_ pts: [PlotPoint]) -> (ClosedRange<Double>, ClosedRange<Double>) {
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let xr = (xs.min() ?? -5)...(xs.max() ?? 5), yr = (ys.min() ?? -5)...(ys.max() ?? 5)
        let span = max(xr.upperBound - xr.lowerBound, yr.upperBound - yr.lowerBound, 10) * 1.1
        func centered(_ r: ClosedRange<Double>) -> ClosedRange<Double> {
            let c = (r.lowerBound + r.upperBound) / 2
            return (c - span / 2)...(c + span / 2)
        }
        return (centered(xr), centered(yr))
    }

    private var axisLabels: (String, String) {
        switch projection {
        case .side: ("水平主方向（前后）cm", "竖直 cm")
        case .top: ("水平主方向（前后）cm", "侧向 cm")
        case .front: ("侧向 cm", "竖直 cm")
        }
    }

    private var pathCard: some View {
        Card {
            HStack {
                Text("腕部轨迹").font(.headline)
                Spacer()
                Picker("视角", selection: $projection) {
                    ForEach(Projection.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
            let pts = plotPoints
            let (xd, yd) = domains(pts)
            Chart(pts) { p in
                LineMark(x: .value("x", p.x), y: .value("y", p.y), series: .value("次", p.rep))
                    .foregroundStyle(BarPathFormat.color(forRep: p.rep))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .chartXScale(domain: xd)
            .chartYScale(domain: yd)
            .chartXAxisLabel(axisLabels.0)
            .chartYAxisLabel(axisLabels.1)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if pts.isEmpty { Text("没有可显示的动作").font(.caption).foregroundStyle(.secondary) }
            }
            if projection != .top {
                Toggle("水平放大 3 倍", isOn: $exaggerate).font(.caption)
            }
            Text("每次动作以开始位置为原点；颜色与下表一致，点按表格中的一行只看这一次。水平主方向由整组运动自动确定（通常是前后），正负方向不代表前或后。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    // MARK: 每次动作

    private var repsCard: some View {
        Card {
            Text("每次动作（向心阶段）").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("次").gridColumnAlignment(.leading)
                    Text("行程"); Text("均速"); Text("峰速"); Text("前后"); Text("侧向"); Text("晃动")
                }
                .font(.caption2).foregroundStyle(.secondary)
                ForEach(result.reps) { rep in
                    GridRow {
                        HStack(spacing: 4) {
                            Circle().fill(BarPathFormat.color(forRep: rep.index)).frame(width: 8, height: 8)
                            Text("\(rep.index)")
                        }
                        Text(String(format: "%.1f", rep.rom * 100))
                        Text(String(format: "%.2f", rep.meanVelocity))
                        Text(String(format: "%.2f", rep.peakVelocity))
                        Text(signedCm(rep.forwardMax))
                        Text(signedCm(rep.sideMax))
                        Text(String(format: "%.1f", rep.horizontal.rms * 100))
                    }
                    .font(.caption.monospacedDigit())
                    .opacity(selectedRep == nil || selectedRep == rep.index ? 1 : 0.4)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedRep = selectedRep == rep.index ? nil : rep.index }
                }
            }
            .frame(maxWidth: .infinity)
            Text("行程 cm，速度 m/s。前后 / 侧向：该次动作中相对开始位置的最大水平偏移（cm）；晃动：前后方向偏离起始竖线的均方根（cm）。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    // MARK: 速度曲线

    private struct VPoint: Identifiable {
        var id: Int
        var t: Double
        var v: Double
        var run: Int
        var rep: Int?
    }

    private var velocityPoints: [VPoint] {
        var run = 0, lastRep: Int?? = .none
        return result.path.enumerated().map { i, p in
            let rep = result.rep(at: p.t)?.index
            if let last = lastRep, last != rep { run += 1 }
            lastRep = .some(rep)
            return VPoint(id: i, t: p.t, v: p.vz, run: run, rep: rep)
        }
    }

    private var velocityCard: some View {
        Card {
            Text("竖直速度（m/s）").font(.headline)
            Chart {
                ForEach(velocityPoints) { p in
                    LineMark(x: .value("时间", p.t), y: .value("速度", p.v), series: .value("段", p.run))
                        .foregroundStyle(BarPathFormat.color(forRep: p.rep))
                }
                RuleMark(y: .value("零", 0)).foregroundStyle(.secondary.opacity(0.5))
            }
            .chartXAxisLabel("秒")
            .frame(height: 200)
            Text("向上为正。彩色段为识别出的各次动作。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}
