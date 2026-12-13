import SwiftUI
import SwiftData
import Charts

/// 区间颜色（Z1 灰蓝 → Z5 红，与常见心率区间配色一致）
enum HeartRateZoneStyle {
    static func color(_ zone: Int) -> Color {
        switch zone {
        case 1: return Color(red: 0.55, green: 0.67, blue: 0.80)
        case 2: return .blue
        case 3: return .green
        case 4: return .orange
        case 5: return .red
        default: return Color(.systemGray3)
        }
    }
}

/// 一次训练的心率区间分析：区间柱状图、心率曲线（带区间色带）、平均 / 最高、Z4 以上时间、解读
struct HeartRateZoneCard: View {
    let zones: HeartRateZoneSummary
    var kind: HeartRateWorkoutKind = .strength
    var anchors: [Date] = []
    /// 训练完成弹窗里只显示柱状图和要点
    var compact = false

    private struct ZoneBar: Identifiable {
        var id: Int { zone }
        let zone: Int
        let seconds: Double
        let pct: Int
    }

    private var bars: [ZoneBar] {
        (1...5).reversed().map { z in
            ZoneBar(zone: z, seconds: zones.seconds(inZones: z...z), pct: Int((zones.fraction(z) * 100).rounded()))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("心率区间", systemImage: "heart.text.square").font(.headline)
                Spacer()
                Text(zones.method.title).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                stat("\(Int(zones.averageHR.rounded()))", "平均")
                stat("\(Int(zones.maxObservedHR.rounded()))", "最高")
                stat(HeartRateInsight.minutes(zones.seconds(inZones: 4...5)), "Z4 以上")
            }
            zoneChart
            if !compact {
                lineChart
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(HeartRateInsight.lines(zones, kind: kind, anchors: anchors), id: \.self) { line in
                        Label { Text(line) } icon: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                            .font(.footnote)
                    }
                }
                .accessibilityIdentifier("hrzone.insight")
                Text(footnote).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hrzone.card")
    }

    private var footnote: String {
        var parts = ["最大心率 \(Int(zones.maxHR.rounded()))"]
        if let r = zones.restingHR, zones.method == .reserve { parts.append("静息 \(Int(r.rounded()))") }
        let src: String = switch zones.source {
        case .health: "数据来自「健康」"
        case .live: "数据来自训练中实时心率"
        case .watch: "数据来自 Apple Watch"
        case .demo: "示例数据"
        }
        parts.append(src)
        if zones.energyFromHeartRate == true { parts.append("消耗" + HeartRateEnergy.sourceText) }
        return parts.joined(separator: " · ")
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.title3.bold().monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// 区间条：每个区间一行（区间名 + 心率范围、按时间比例的条、时间和占比）
    private var zoneChart: some View {
        let m = zones.model
        let below = zones.seconds(inZones: 0...0)
        let rows = bars + (below >= 30 ? [ZoneBar(zone: 0, seconds: below, pct: Int((below / max(zones.coveredSeconds, 1) * 100).rounded()))] : [])
        let longest = max(1, rows.map(\.seconds).max() ?? 1)
        return VStack(spacing: 6) {
            ForEach(rows) { b in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.zone == 0 ? "以下" : "Z\(b.zone)").font(.caption.bold())
                        Text(b.zone == 0 ? "< \(m.range(1).low)" : "\(m.range(b.zone).low)–\(m.range(b.zone).high)")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(width: 62, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(HeartRateZoneStyle.color(b.zone))
                            .frame(width: max(b.seconds > 0 ? 4 : 0, g.size.width * b.seconds / longest), height: 12)
                            .frame(maxHeight: .infinity)
                    }
                    Text(b.seconds > 0 ? "\(HeartRateInsight.minutes(b.seconds)) · \(b.pct)%" : "—")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 96, alignment: .trailing)
                }
                .frame(height: 28)
            }
        }
        .accessibilityIdentifier("hrzone.bars")
    }

    private struct LinePoint: Identifiable {
        let id: Int
        let time: Date
        let bpm: Int
        let segment: Int
    }

    /// 曲线点：没有数据的段断开
    private var linePoints: [LinePoint] {
        var seg = 0, last = -1
        var out: [LinePoint] = []
        for (i, v) in zones.series.enumerated() where v > 0 {
            if last >= 0, i - last > 1 { seg += 1 }
            last = i
            out.append(LinePoint(id: i, time: zones.start.addingTimeInterval((Double(i) + 0.5) * zones.bucketSeconds), bpm: v, segment: seg))
        }
        return out
    }

    private var lineChart: some View {
        let m = zones.model
        let pts = linePoints
        let lo = min(Double(pts.map(\.bpm).min() ?? 60), m.lowerBounds[0]) - 5
        let hi = max(Double(pts.map(\.bpm).max() ?? 150), m.maxHR) + 3
        let end = zones.start.addingTimeInterval(zones.durationSeconds)
        return Chart {
            ForEach(1...5, id: \.self) { z in
                RectangleMark(xStart: .value("开始", zones.start), xEnd: .value("结束", end),
                              yStart: .value("下界", max(lo, m.lowerBounds[z - 1])),
                              yEnd: .value("上界", z < 5 ? m.lowerBounds[z] : hi))
                    .foregroundStyle(HeartRateZoneStyle.color(z).opacity(0.13))
            }
            ForEach(pts) { p in
                LineMark(x: .value("时间", p.time), y: .value("心率", p.bpm), series: .value("段", p.segment))
                    .foregroundStyle(Color.red)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("平均", zones.averageHR))
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Date.self) { Text("\(Int(d.timeIntervalSince(zones.start) / 60)) 分").font(.caption2) }
                }
            }
        }
        .frame(height: 170)
        .accessibilityIdentifier("hrzone.line")
    }
}

/// 运动记录 / 已结束训练里的心率区间：打开时从「健康」补算（之后同步到的心率、别的设备的心率）
struct HeartRateZoneRecordSection: View {
    let record: WorkoutRecord?
    let profile: UserProfile
    var kind: HeartRateWorkoutKind
    var anchors: [Date] = []
    /// 示例（使用指南）：直接显示，不读「健康」
    var demo: HeartRateZoneSummary? = nil
    /// 放在卡片背景里（训练页）；Form 里不加
    var boxed = false
    @Environment(HealthKitManager.self) private var health
    @State private var loaded: HeartRateZoneSummary?

    var body: some View {
        Group {
            if let z = demo ?? loaded ?? record?.heartRateZones {
                if boxed {
                    HeartRateZoneCard(zones: z, kind: kind, anchors: anchors)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    HeartRateZoneCard(zones: z, kind: kind, anchors: anchors)
                }
            }
        }
        .task(id: record?.persistentModelID) {
            guard demo == nil, let record else { return }
            loaded = await HeartRateAnalysis.backfillIfNeeded(record, profile: profile, health: health)
        }
    }
}

// MARK: - 设置 → 训练 → 心率区间

struct HeartRateZoneSettingsSection: View {
    let profile: UserProfile?
    @Environment(HealthKitManager.self) private var health
    @State private var maxText = HeartRateSettings.maxOverride.map { "\(Int($0))" } ?? ""
    @State private var restText = HeartRateSettings.restingOverride.map { "\(Int($0))" } ?? ""
    @State private var healthRest = HeartRateSettings.healthResting
    @FocusState private var focused: Bool

    private var age: Int { profile?.age ?? 30 }
    private var model: HeartRateZoneModel {
        HeartRateSettings.model(age: age, maxOverride: Double(maxText).flatMap { $0 >= 100 && $0 <= 230 ? $0 : nil },
                                restingOverride: Double(restText).flatMap { $0 >= 30 && $0 <= 110 ? $0 : nil },
                                healthResting: healthRest)
    }

    var body: some View {
        Section {
            LabeledContent("最大心率") {
                TextField("自动 \(Int(HeartRateZoneModel.tanakaMax(age: age).rounded()))", text: $maxText)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($focused)
                    .accessibilityIdentifier("hrzone.max")
            }
            LabeledContent("静息心率") {
                TextField(healthRest.map { "自动 \(Int($0.rounded()))（健康）" } ?? "自动（健康里没有）", text: $restText)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($focused)
                    .accessibilityIdentifier("hrzone.rest")
            }
            let m = model
            LabeledContent("方法", value: m.method.title)
            ForEach(1...5, id: \.self) { z in
                let r = m.range(z)
                HStack {
                    Circle().fill(HeartRateZoneStyle.color(z)).frame(width: 10, height: 10)
                    Text(HeartRateInsight.zoneNames[z])
                    Spacer()
                    Text("\(r.low)–\(r.high)").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            if !maxText.isEmpty || !restText.isEmpty {
                Button("恢复自动") { maxText = ""; restText = ""; save() }
            }
        } header: {
            Text("心率区间")
        } footer: {
            Text("留空 = 自动：最大心率按年龄估算（Tanaka：208 − 0.7 × 年龄，你 \(age) 岁）；静息心率取「健康」近 30 天的中位数。"
                 + "有静息心率时按心率储备法（Karvonen，和 Apple Watch 相同）分 5 区：50/60/70/80/90% 心率储备；"
                 + "没有时按最大心率的 50/60/70/80/90%。如果做过实测（跑步机测试、比赛冲刺的最高心率），填实测值更准。")
        }
        .onChange(of: focused) { _, f in if !f { save() } }
        .onSubmit { save() }
        .task {
            guard !TutorialCenter.isActive else { return }
            healthRest = await health.refreshRestingHeartRate()
        }
    }

    private func save() {
        let mx = Double(maxText).flatMap { $0 >= 100 && $0 <= 230 ? $0 : nil }
        let rs = Double(restText).flatMap { $0 >= 30 && $0 <= 110 ? $0 : nil }
        if mx == nil { maxText = "" }
        if rs == nil { restText = "" }
        HeartRateSettings.maxOverride = mx
        HeartRateSettings.restingOverride = rs
    }
}

// MARK: - 训练统计：每周 / 每月区间合计

struct HeartRateTotalsSection: View {
    let records: [WorkoutRecord]
    /// 使用指南：示例记录的区间
    var demo: [(date: Date, zones: HeartRateZoneSummary)]? = nil
    @State private var monthly = false

    private var periods: [HeartRatePeriodTotal] {
        let comp: Calendar.Component = monthly ? .month : .weekOfYear
        let n = monthly ? 6 : 8
        if let demo { return HeartRateTotals.periods(demo, component: comp, count: n) }
        return HeartRateTotals.periods(records: records, component: comp, count: n)
    }

    private struct Seg: Identifiable {
        var id: String { "\(start.timeIntervalSince1970)-\(name)" }
        let start: Date
        let name: String
        let minutes: Double
    }

    var body: some View {
        let ps = periods
        Section {
            Picker("周期", selection: $monthly) {
                Text("每周").tag(false)
                Text("每月").tag(true)
            }
            .pickerStyle(.segmented)
            if ps.allSatisfy({ $0.workouts == 0 }) {
                Text("还没有带心率的训练。戴 Apple Watch 或心率带训练后，这里会按周汇总各区间的时间。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                let segs = ps.flatMap { p in
                    [Seg(start: p.start, name: "Z2", minutes: p.z2Minutes),
                     Seg(start: p.start, name: "Z4–Z5", minutes: p.z45Minutes)]
                }
                Chart(segs) { s in
                    BarMark(x: .value("时段", s.start, unit: monthly ? .month : .weekOfYear), y: .value("分钟", s.minutes))
                        .foregroundStyle(by: .value("区间", s.name))
                        .position(by: .value("区间", s.name))
                }
                .chartForegroundStyleScale(["Z2": HeartRateZoneStyle.color(2), "Z4–Z5": HeartRateZoneStyle.color(5)])
                .frame(height: 150)
                .accessibilityIdentifier("hrzone.weekly")
                if let cur = ps.last {
                    let unit = monthly ? "本月" : "本周"
                    LabeledContent("\(unit) Z2", value: "\(Int(cur.z2Minutes.rounded())) 分钟")
                    LabeledContent("\(unit) Z4–Z5", value: "\(Int(cur.z45Minutes.rounded())) 分钟")
                    if !monthly {
                        Text(HeartRateTotals.whoText(cur)).font(.footnote)
                    }
                }
            }
        } header: {
            Text("心率区间")
        } footer: {
            Text("只统计有心率数据的训练。WHO 建议成年人每周 150–300 分钟中等强度，或 75–150 分钟高强度（1 分钟高强度 ≈ 2 分钟中等）。"
                 + "这里按 ACSM 的心率强度划分：心率储备 40–59% 算中等，60% 以上算高强度（没有静息心率时为最大心率的 64–76% / 77% 以上）。"
                 + "日常走路等不在训练里的活动没有算进来。")
        }
    }
}
