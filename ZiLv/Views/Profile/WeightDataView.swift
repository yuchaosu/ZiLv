import SwiftUI
import SwiftData
import Charts

/// 体重 + 体脂率合在一张图里：左轴体重，右轴体脂率。
/// 体脂率只在有体脂数据的称重之间画橙色实线；缺数据的地方按前后数值连成灰色虚线，一条体脂数据都没有时画一条灰色虚线。
struct WeightFatChart: View {
    let weights: [WeightRecord]
    var target: Double?
    var height: CGFloat = 200

    private struct FatPoint { var date: Date; var value: Double; var measured: Bool }
    private struct Segment: Identifiable { var id: Int; var a: FatPoint; var b: FatPoint; var measured: Bool }

    private var unit: WeightUnit { WeightUnit.body }
    private var sorted: [WeightRecord] { weights.sorted { $0.date < $1.date } }

    /// 体重轴范围（含目标体重时一起算进去）
    private var weightDomain: ClosedRange<Double> {
        var values = sorted.map { unit.fromKg($0.weightKg) }
        if let target, target > 0 { values.append(unit.fromKg(target)) }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 0.5)
        return (lo - pad)...(hi + pad)
    }

    private var fatValues: [Double] { sorted.map(\.bodyFatPercent).filter { $0 > 0 } }
    private var hasFat: Bool { !fatValues.isEmpty }

    private var fatDomain: ClosedRange<Double> {
        guard let lo = fatValues.min(), let hi = fatValues.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 1)
        return (lo - pad)...(hi + pad)
    }

    /// 把体脂率换算到体重轴上画
    private func toWeightAxis(_ fat: Double) -> Double {
        let w = weightDomain, f = fatDomain
        return w.lowerBound + (fat - f.lowerBound) / (f.upperBound - f.lowerBound) * (w.upperBound - w.lowerBound)
    }

    private func toFat(_ y: Double) -> Double {
        let w = weightDomain, f = fatDomain
        return f.lowerBound + (y - w.lowerBound) / (w.upperBound - w.lowerBound) * (f.upperBound - f.lowerBound)
    }

    /// 每次称重一个体脂点：有数据用实测值，没有就按前后实测值线性插值（两端取最近值）
    private var fatPoints: [FatPoint] {
        let rs = sorted
        let known = rs.enumerated().filter { $0.element.bodyFatPercent > 0 }
        guard !known.isEmpty else { return [] }
        return rs.enumerated().map { i, r in
            if r.bodyFatPercent > 0 { return FatPoint(date: r.date, value: r.bodyFatPercent, measured: true) }
            let prev = known.last { $0.offset < i }
            let next = known.first { $0.offset > i }
            let v: Double
            switch (prev, next) {
            case let (p?, n?):
                let t = r.date.timeIntervalSince(p.element.date) / max(n.element.date.timeIntervalSince(p.element.date), 1)
                v = p.element.bodyFatPercent + t * (n.element.bodyFatPercent - p.element.bodyFatPercent)
            case let (p?, nil): v = p.element.bodyFatPercent
            case let (nil, n?): v = n.element.bodyFatPercent
            default: v = 0
            }
            return FatPoint(date: r.date, value: v, measured: false)
        }
    }

    private var segments: [Segment] {
        let ps = fatPoints
        guard ps.count >= 2 else { return [] }
        return (0..<(ps.count - 1)).map { i in
            Segment(id: i, a: ps[i], b: ps[i + 1], measured: ps[i].measured && ps[i + 1].measured)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            chart.frame(height: height)
            legend
        }
    }

    private var chart: some View {
        let trend = WeightTrend.smoothed(sorted.map { ($0.date, $0.weightKg) })
        let dates = sorted.map(\.date)
        return Chart {
            if let target, target > 0 {
                RuleMark(y: .value("目标", unit.fromKg(target)))
                    .foregroundStyle(Color.green.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            // 体脂率
            if hasFat {
                ForEach(segments) { s in
                    ForEach([s.a, s.b], id: \.date) { p in
                        LineMark(x: .value("日期", p.date), y: .value("体脂", toWeightAxis(p.value)),
                                 series: .value("体脂段", "fat-\(s.id)"))
                    }
                    .foregroundStyle(s.measured ? Color.orange : Color.gray.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: s.measured ? 2 : 1.5, dash: s.measured ? [] : [4, 3]))
                }
                ForEach(fatPoints.filter(\.measured), id: \.date) { p in
                    PointMark(x: .value("日期", p.date), y: .value("体脂", toWeightAxis(p.value)))
                        .symbolSize(14).foregroundStyle(Color.orange)
                }
            } else if let first = dates.first, let last = dates.last {
                // 没有体脂数据：一条灰色虚线占位
                let y = weightDomain.lowerBound + (weightDomain.upperBound - weightDomain.lowerBound) * 0.1
                ForEach([first, last], id: \.self) { d in
                    LineMark(x: .value("日期", d), y: .value("体脂", y), series: .value("体脂段", "fat-none"))
                }
                .foregroundStyle(Color.gray.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            // 体重
            ForEach(sorted) { w in
                PointMark(x: .value("日期", w.date), y: .value("体重", unit.fromKg(w.weightKg)))
                    .symbolSize(18).foregroundStyle(Color.brand.opacity(0.45))
            }
            ForEach(trend, id: \.date) { p in
                LineMark(x: .value("日期", p.date), y: .value("趋势", unit.fromKg(p.trend)),
                         series: .value("体重", "weight"))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
        }
        .chartYScale(domain: weightDomain)
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(String(format: "%.0f", d)) } }
            }
            if hasFat {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisValueLabel {
                        if let d = v.as(Double.self) {
                            Text(String(format: "%.0f%%", toFat(d))).foregroundStyle(Color.orange)
                        }
                    }
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendItem(Color.brand, "体重（\(unit.symbol)，趋势线）")
            if hasFat {
                legendItem(.orange, "体脂率")
                if fatPoints.contains(where: { !$0.measured }) { legendItem(.gray, "无体脂数据", dashed: true) }
            } else {
                legendItem(.gray, "体脂率：无数据", dashed: true)
            }
            if let target, target > 0 { legendItem(.green, "目标 \(target.bodyWeightText)", dashed: true) }
        }
        .font(.caption2).foregroundStyle(.secondary)
    }

    private func legendItem(_ color: Color, _ text: String, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            Capsule().stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                .frame(width: 14, height: 2)
            Text(text)
        }
    }
}

/// 体重 / 体脂数据：图表 + 全部记录
struct WeightDataView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \WeightRecord.date, order: .reverse) private var stored: [WeightRecord]
    @State private var range: Range = .quarter
    @State private var showWeight = false
    /// 使用指南「体重与身体数据」：没有体重记录时显示的示例（不保存）
    @State private var tourWeights: [WeightRecord]?

    private var weights: [WeightRecord] {
        (TourChapter.isRunning(TourChapter.bodyDataID) ? tourWeights : nil) ?? stored
    }

    enum Range: String, CaseIterable, Identifiable {
        case month = "30 天", quarter = "90 天", year = "1 年", all = "全部"
        var id: String { rawValue }
        var days: Double? {
            switch self {
            case .month: 30
            case .quarter: 90
            case .year: 365
            case .all: nil
            }
        }
    }

    private var inRange: [WeightRecord] {
        guard let d = range.days else { return weights }
        let since = Date.now.addingTimeInterval(-d * 86400)
        return weights.filter { $0.date >= since }
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                Picker("范围", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .tourAnchor("weightData.range")
                if inRange.count >= 2 {
                    WeightFatChart(weights: inRange, target: profile.targetWeightKg, height: 240)
                } else {
                    Text("这段时间的记录少于 2 次，换个范围看看。").font(.footnote).foregroundStyle(.secondary)
                }
                summary
            }

            Section {
                ForEach(weights) { w in
                    LabeledContent {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(w.weightKg.bodyWeightText)
                            Text(w.bodyFatPercent > 0 ? String(format: "体脂 %.1f%%", w.bodyFatPercent) : "无体脂数据")
                                .font(.caption).foregroundStyle(w.bodyFatPercent > 0 ? Color.orange : Color.secondary)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.date.formatted(date: .abbreviated, time: .shortened))
                            if !w.sourceName.isEmpty { Text(w.sourceName).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    .tourAnchor(w === weights.first ? "weightData.list" : nil)
                }
                .onDelete { idx in
                    guard !TutorialCenter.isActive else { return }
                    for i in idx { RecordStore.deleteWeight(weights[i], context: context, health: health) }
                }
            } header: {
                Text("全部记录（\(weights.count)）")
            } footer: {
                Text("左滑删除。从「健康」导入的记录只在本 App 删除，不影响「健康」里的原始数据。")
            }
        }
        // 使用指南：没有体重记录时换成示例；滚到记录列表
        .onTourRequest("weightData.demo") { if stored.count < 2 { tourWeights = TourDemo.weights().reversed() } }
        .onTourRequest("weightData.scroll.list") { if let first = weights.first { proxy.scrollTo(first.id, anchor: .center) } }
        }
        .tourScreen("weightData")
        .navigationTitle("体重 / 体脂")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showWeight = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("记录体重")
            }
        }
        .sheet(isPresented: $showWeight) {
            WeightEntryView(initial: profile.weightKg) { kg, date in
                guard !TutorialCenter.isActive else { return }
                RecordStore.addWeight(kg, date: date, profile: profile, context: context, health: health)
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder private var summary: some View {
        let rs = inRange.sorted { $0.date < $1.date }
        if let first = rs.first, let last = rs.last, rs.count >= 2 {
            let trend = WeightTrend.smoothed(rs.map { ($0.date, $0.weightKg) })
            let change = (trend.last?.trend ?? last.weightKg) - (trend.first?.trend ?? first.weightKg)
            LabeledContent("趋势变化", value: String(format: "%+.1f %@", WeightUnit.body.fromKg(change), WeightUnit.body.symbol))
            // 趋势解读：智能建议（体重）
            ForEach(CoachAdvice.lines(for: .weight)) { CoachLineView(line: $0, font: .subheadline) }
            let fats = rs.filter { $0.bodyFatPercent > 0 }
            if let f0 = fats.first, let f1 = fats.last, fats.count >= 2 {
                LabeledContent("体脂率变化", value: String(format: "%.1f%% → %.1f%%", f0.bodyFatPercent, f1.bodyFatPercent))
            }
        }
    }
}
