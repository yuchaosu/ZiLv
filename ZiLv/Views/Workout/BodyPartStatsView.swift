import SwiftUI
import SwiftData
import Charts

/// 部位训练统计：每周组数、容量趋势、训练频率（训记式）
struct BodyPartStatsView: View {
    let sessions: [WorkoutSession]
    @Query(sort: \WorkoutRecord.date, order: .reverse) private var records: [WorkoutRecord]
    @State private var part: BodyPart = .chest
    /// 使用指南「训练记录与统计」：心率区间也显示示例
    private var tourStats: Bool { TutorialCenter.shared.progress?.chapter == TourChapter.trainingStatsID }

    private struct WeekPoint: Identifiable {
        var id: String { "\(week.timeIntervalSince1970)-\(part.rawValue)" }
        let week: Date
        let part: BodyPart
        let sets: Int
        let volume: Double
    }

    private var finished: [WorkoutSession] { sessions.filter { !$0.isActive } }

    var body: some View {
        let cal = Calendar.mondayFirst
        let thisWeek = cal.interval(.week, containing: .now).start
        let weeks = (0..<8).reversed().map { cal.date(byAdding: .weekOfYear, value: -$0, to: thisWeek)! }
        let points = weeks.flatMap { w in BodyPart.allCases.filter(\.isStrength).map { p in point(week: w, part: p) } }

        List {
            Section {
                let current = points.filter { $0.week == thisWeek && $0.sets > 0 }
                if current.isEmpty {
                    Text("本周还没有力量训练").foregroundStyle(.secondary).tourAnchor("stats.week")
                } else {
                    Chart(current) { p in
                        BarMark(x: .value("组数", p.sets), y: .value("部位", p.part.title))
                            .foregroundStyle(Color.brand)
                            .annotation(position: .trailing) { Text("\(p.sets)").font(.caption2) }
                    }
                    .frame(height: CGFloat(current.count) * 32 + 20)
                    .tourAnchor("stats.week")
                }
            } header: { Text("本周各部位组数") } footer: {
                Text("一般建议每个大肌群每周 10-20 个正式组（热身组不计）。")
            }

            Section("近 8 周") {
                Picker("部位", selection: $part) {
                    ForEach(BodyPart.allCases.filter(\.isStrength)) { Text($0.title).tag($0) }
                }
                .tourAnchor("stats.trend")
                let series = points.filter { $0.part == part }
                Chart(series) { p in
                    BarMark(x: .value("周", p.week, unit: .weekOfYear), y: .value("组数", p.sets))
                        .foregroundStyle(Color.brand.opacity(0.6))
                }
                .frame(height: 120)
                Chart(series) { p in
                    LineMark(x: .value("周", p.week, unit: .weekOfYear), y: .value("容量", WeightUnit.training.fromKg(p.volume)))
                        .foregroundStyle(Color.exerciseRing)
                    PointMark(x: .value("周", p.week, unit: .weekOfYear), y: .value("容量", WeightUnit.training.fromKg(p.volume)))
                        .foregroundStyle(Color.exerciseRing)
                }
                .frame(height: 140)
                Text("上图：每周组数；下图：每周容量（\(WeightUnit.training.symbol) = 重量 × 次数）").font(.caption2).foregroundStyle(.secondary)
            }

            Section("近 30 天训练频率") {
                let since = Date.now.adding(days: -30)
                ForEach(BodyPart.allCases.filter(\.isStrength)) { p in
                    let days = Set(finished.filter { $0.startedAt >= since && trains($0, p) }.map { $0.startedAt.startOfDay }).count
                    LabeledContent(p.title, value: days == 0 ? "未练" : "\(days) 天")
                }
            }

            HeartRateTotalsSection(records: records, demo: tourStats ? TourDemo.heartRateHistory : nil)
        }
        .navigationTitle("部位统计")
        .tourScreen("bodyPartStats")
    }

    private func trains(_ s: WorkoutSession, _ p: BodyPart) -> Bool {
        s.exercises.contains { ExerciseLibrary.named($0.name)?.bodyPart == p && !$0.doneSets.isEmpty }
    }

    private func point(week: Date, part: BodyPart) -> WeekPoint {
        let end = Calendar.mondayFirst.date(byAdding: .weekOfYear, value: 1, to: week)!
        var sets = 0
        var volume = 0.0
        for s in finished where s.startedAt >= week && s.startedAt < end {
            for e in s.exercises where ExerciseLibrary.named(e.name)?.bodyPart == part {
                sets += e.doneSets.filter { $0.kind != .warmup }.count
                volume += e.volume
            }
        }
        return WeekPoint(week: week, part: part, sets: sets, volume: volume)
    }
}
