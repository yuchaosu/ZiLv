import SwiftUI
import Charts

/// 今日阶段卡片：阶段名、周期第 N 天、距下次月经天数，以及表示周期位置的彩色圆环
struct CycleTodayCard: View {
    var predictor: CyclePredictor

    var body: some View {
        Card {
            if let info = predictor.info(on: predictor.today) {
                HStack(spacing: 18) {
                    VStack(spacing: 6) {
                        CycleRing(predictor: predictor, info: info)
                            .frame(width: 132, height: 132)
                        // 圆环上的圆点 = 今天在这个周期里的位置
                        HStack(spacing: 4) {
                            Circle().fill(info.phase.color)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                                .frame(width: 9, height: 9)
                            Text("今天").font(.caption2).foregroundStyle(.secondary)
                        }
                        .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Label(info.phase.title, systemImage: info.phase.symbol)
                            .font(.title3.bold())
                            .foregroundStyle(info.phase.color)
                        if info.isOvulationDay {
                            Text("今天是预测排卵日").font(.subheadline).foregroundStyle(Color.cycleOvulation)
                        } else {
                            Text(info.phase.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Divider()
                        Text(countdownText).font(.subheadline.weight(.semibold))
                        if let next = predictor.nextPeriodStart {
                            Text("预计 \(Self.shortDate(next)) 来潮").font(.caption).foregroundStyle(.secondary)
                        }
                        if let ov = predictor.nextOvulationDay {
                            Text("下次排卵日 \(Self.shortDate(ov))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("还没有经期记录", systemImage: "drop")
                        .font(.headline)
                        .foregroundStyle(Color.cycleMenstrual)
                    Text("点击「月经来了」或在日历中点选日期记录经期，记录 1 次后即可开始预测；记录越多，预测越准确。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var countdownText: String {
        if predictor.isPeriodOngoing, let last = predictor.lastPeriod {
            let n = (Calendar.current.dateComponents([.day], from: last.start, to: predictor.today).day ?? 0) + 1
            return "经期第 \(n) 天"
        }
        if predictor.daysLate > 0 { return "月经已推迟 \(predictor.daysLate) 天" }
        guard let d = predictor.daysUntilNextPeriod else { return "" }
        return d == 0 ? "预计今天来月经" : "距下次月经 \(d) 天"
    }

    static func shortDate(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0) 月 \(c.day ?? 0) 日"
    }
}

/// 以圆环表示整个周期：各阶段着色，阶段颜色的圆点标出今天所在位置
struct CycleRing: View {
    var predictor: CyclePredictor
    var info: CycleDayInfo
    var lineWidth: CGFloat = 14

    private struct Segment: Identifiable {
        var id: Int { start }
        var start: Int
        var end: Int
        var color: Color
    }

    private var segments: [Segment] {
        let length = max(info.cycleLength, 1)
        let frameStart = predictor.today.adding(days: -(info.cycleDay - 1))
        var result: [Segment] = []
        var lastPhase: CyclePhase?
        for i in 0..<length {
            let phase = predictor.info(on: frameStart.adding(days: i))?.phase ?? .follicular
            if phase == lastPhase {
                result[result.count - 1].end = i
            } else {
                result.append(Segment(start: i, end: i, color: phase.color))
                lastPhase = phase
            }
        }
        return result
    }

    var body: some View {
        let length = Double(max(info.cycleLength, 1))
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = (size - lineWidth) / 2
            let angle = Angle.degrees((Double(info.cycleDay) - 0.5) / length * 360 - 90)
            ZStack {
                // 线条画在框内（inset 半个线宽）：不超出给定的大小，圆点也正好落在线条中间
                Circle().inset(by: lineWidth / 2).stroke(Color.secondary.opacity(0.12), lineWidth: lineWidth)
                ForEach(segments) { s in
                    Circle().inset(by: lineWidth / 2)
                        .trim(from: Double(s.start) / length + 0.004, to: Double(s.end + 1) / length - 0.004)
                        .stroke(s.color.opacity(0.85), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                // 今天的位置：当前阶段颜色的圆点，白边和环区分（比环略细）
                Circle()
                    .fill(info.phase.color)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .frame(width: lineWidth - 2, height: lineWidth - 2)
                    .shadow(color: .black.opacity(0.2), radius: 1.5)
                    .offset(x: radius * cos(angle.radians), y: radius * sin(angle.radians))
                VStack(spacing: 0) {
                    Text("周期第").font(.caption2).foregroundStyle(.secondary)
                    Text("\(info.cycleDay)")
                        .font(.system(size: size * 0.24, weight: .bold, design: .rounded).monospacedDigit())
                    Text("天 / 共 \(info.cycleLength) 天").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("周期第 \(info.cycleDay) 天，共 \(info.cycleLength) 天，\(info.phase.title)")
    }
}

/// 阶段建议卡片
struct CycleTipsCard: View {
    var phase: CyclePhase

    var body: some View {
        let tip = CycleTips.tip(for: phase)
        Card {
            HStack {
                Text("\(phase.title)建议").font(.headline)
                Spacer()
                Image(systemName: phase.symbol).foregroundStyle(phase.color)
            }
            section("训练", "figure.strengthtraining.traditional", tip.training)
            section("饮食", "fork.knife", tip.diet)
        }
    }

    private func section(_ title: String, _ symbol: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(phase.color)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(.secondary)
                    Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// 统计：平均周期、平均经期、最近 6 个周期长度
struct CycleStatsCard: View {
    var predictor: CyclePredictor

    private struct Bar: Identifiable {
        var id: Int
        var label: String
        var length: Int
        var valid: Bool
    }

    private var bars: [Bar] {
        let starts = predictor.periods.map(\.start)
        let lengths = predictor.allCycleLengths
        let n = lengths.count
        return (max(0, n - CyclePredictor.maxSamples)..<n).map { i in
            let c = Calendar.current.dateComponents([.month, .day], from: starts[i])
            return Bar(id: i, label: "\(c.month ?? 0)/\(c.day ?? 0)", length: lengths[i],
                       valid: CyclePredictor.validCycleRange.contains(lengths[i]))
        }
    }

    var body: some View {
        Card {
            Text("周期统计").font(.headline)
            HStack {
                stat("平均周期", "\(predictor.averageCycleLength)", "天",
                     predictor.usedCycleLengths.isEmpty ? "默认值" : "近 \(predictor.usedCycleLengths.count) 个周期")
                Divider()
                stat("平均经期", "\(predictor.averagePeriodLength)", "天",
                     predictor.periods.isEmpty ? "默认值" : "近 \(min(predictor.periods.count, 6)) 次")
                Divider()
                stat("波动", predictor.cycleLengthStdDev.map { String(format: "±%.1f", $0) } ?? "—", "天",
                     predictor.isIrregular ? "不规律" : (predictor.cycleLengthStdDev == nil ? "数据不足" : "较规律"))
            }
            .fixedSize(horizontal: false, vertical: true)

            if bars.isEmpty {
                Text("记录 2 次以上经期后显示周期长度图表").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("最近周期长度（天）").font(.caption).foregroundStyle(.secondary)
                Chart {
                    ForEach(bars) { b in
                        BarMark(x: .value("开始", b.label), y: .value("天数", b.length), width: .ratio(0.55))
                            .foregroundStyle(b.valid ? Color.cycleLuteal.gradient : Color.gray.gradient)
                            .cornerRadius(4)
                            .annotation(position: .top) {
                                Text("\(b.length)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                    }
                    RuleMark(y: .value("平均", predictor.averageCycleLength))
                        .foregroundStyle(Color.cycleMenstrual.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .chartYScale(domain: 0...max(50, (bars.map(\.length).max() ?? 0) + 5))
                .chartYAxis { AxisMarks(position: .leading, values: [0, 14, 28, 42]) }
                .frame(height: 150)
                if bars.contains(where: { !$0.valid }) {
                    Text("灰色为 21–45 天以外的异常周期（可能漏记），不计入平均值")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ unit: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title2.bold().monospacedDigit())
                Text(unit).font(.caption)
            }
            Text(caption).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
