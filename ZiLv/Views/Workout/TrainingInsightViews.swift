import SwiftUI
import SwiftData

/// 训练页：本周训练量（按目的标出偏少 / 合适 / 偏多）
struct WeeklyVolumeCard: View {
    let sessions: [WorkoutSession]
    let goal: FitnessGoal

    var body: some View {
        let sets = WeeklyVolume.sets(in: sessions)
        let parts = WeeklyVolume.trainedParts(sessions)
        let band = WeeklyVolume.band(goal)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本周训练量").font(.headline)
                Spacer()
                Text("每部位 \(band.lowerBound)–\(band.upperBound) 组（\(goal.title)）").font(.caption).foregroundStyle(.secondary)
            }
            if parts.isEmpty {
                Text("最近 4 周还没有力量训练").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(parts) { p in
                let n = sets[p] ?? 0
                let st = WeeklyVolume.status(n, goal: goal)
                HStack(spacing: 8) {
                    Text(p.title).font(.subheadline).frame(width: 36, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.15))
                            // 合适范围
                            Capsule().fill(Color.green.opacity(0.18))
                                .frame(width: g.size.width * Double(band.upperBound - band.lowerBound) / Double(band.upperBound + 4))
                                .offset(x: g.size.width * Double(band.lowerBound) / Double(band.upperBound + 4))
                            Capsule().fill(color(st))
                                .frame(width: max(6, g.size.width * min(1, Double(n) / Double(band.upperBound + 4))))
                        }
                    }
                    .frame(height: 10)
                    Text("\(n) 组 · \(st.title)").font(.caption.monospacedDigit()).foregroundStyle(color(st)).frame(width: 76, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func color(_ s: WeeklyVolume.Status) -> Color {
        switch s {
        case .low: return .orange
        case .good: return .brand
        case .high: return .red
        }
    }
}

/// 训练页：减量周建议 / 进行中
struct DeloadBanner: View {
    let sessions: [WorkoutSession]
    let goal: FitnessGoal
    @State private var refresh = 0

    var body: some View {
        let _ = refresh
        // 训练中的智能建议（没有针对某个动作的那句也显示在这里）
        let coach = CoachAdvice.lines(for: .workoutExercise)
        if let until = DeloadPlanner.activeUntil {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(coach) { CoachLineView(line: $0) }
                Label("减量周进行中（到 \(until.addingTimeInterval(-1).formatted(.dateTime.month().day()))）", systemImage: "leaf")
                    .font(.headline).foregroundStyle(.green)
                Text("从计划开始的训练组数约减 40%、重量约 90%，手表同步。").font(.caption).foregroundStyle(.secondary)
                Button("提前结束减量周") { DeloadPlanner.cancel(); WatchSync.shared.pushPlanIfPossible(); refresh += 1 }
                    .font(.caption).buttonStyle(.bordered)
            }
        } else if let text = DeloadPlanner.suggestion(sessions, goal: goal) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(coach) { CoachLineView(line: $0) }
                Label("建议本周减量", systemImage: "leaf").font(.headline).foregroundStyle(.green)
                Text(text).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("套用减量周") { DeloadPlanner.start(); WatchSync.shared.pushPlanIfPossible(); refresh += 1 }
                        .buttonStyle(.borderedProminent).tint(.green)
                    Button("这周不用") { DeloadPlanner.dismiss(); refresh += 1 }.buttonStyle(.bordered)
                    Spacer()
                    Text("只是建议").font(.caption2).foregroundStyle(.tertiary)
                }
                .font(.subheadline)
            }
        } else if !coach.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(coach) { CoachLineView(line: $0) }
            }
        }
    }
}

/// 个人纪录墙
struct PersonalRecordsView: View {
    /// 使用指南的示例历史（nil = 自己的训练）
    var demo: [WorkoutSession]? = nil
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @State private var query = ""

    var body: some View {
        // 个人纪录也按动作领域搜：名字、别名、拼音、错字，以及「胸」「哑铃」这类意图
        let records = PersonalRecords.all(demo ?? sessions)
        let byName = Dictionary(records.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let exercises = records.map { r in ExerciseLibrary.named(r.name).map { $0.name == r.name ? $0 : Exercise(name: r.name, category: $0.category, met: $0.met, healthType: $0.healthType, bodyPart: $0.bodyPart, equipment: $0.equipment, builtinMuscles: $0.muscles) }
            ?? Exercise(name: r.name, category: .strength, met: 5, healthType: .traditionalStrengthTraining) }
        let search = ExerciseSearch.run(query, index: FuzzyIndex(exercises) { e in
            [.name(e.name)] + (ExerciseLibrary.named(e.name)?.aliases ?? []).map { .alias($0) }
        })
        let all = search.hits.compactMap { byName[$0.element.name] }
        List {
            IntentChipsRow(chips: search.chips, query: $query)
            if search.showsSimilarHeader { Text(search.headerText).font(.footnote).foregroundStyle(.secondary) }
            if all.isEmpty && !query.isEmpty && !search.suggestions.isEmpty {
                SearchSuggestionsRow(suggestions: search.suggestions.map(\.name), query: $query)
            }
            if all.isEmpty && query.isEmpty { Text("完成训练后，这里会记录每个动作的最好成绩。").foregroundStyle(.secondary) }
            ForEach(all) { r in
                let unit = WeightUnit.forExercise(r.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.name).font(.headline)
                    if r.maxWeight > 0 {
                        HStack(spacing: 12) {
                            stat("最大重量", unit.text(r.maxWeight, entry: r.maxWeightEntry), r.maxWeightDate)
                            stat("估算 1RM", unit.text(r.best1RM), r.best1RMDate)
                            stat("单次容量", "\(Int(unit.fromKg(r.bestVolume))) \(unit.symbol)", r.bestVolumeDate)
                        }
                    } else {
                        stat("单组最多", "\(r.maxReps) 次", r.maxRepsDate)
                    }
                }
                .padding(.vertical, 2)
                .tourAnchor(r.id == all.first?.id ? "prs.first" : nil)
            }
        }
        .searchable(text: $query, prompt: "搜索动作")
        .navigationTitle("个人纪录")
        .tourScreen("personalRecords")
    }

    private func stat(_ t: String, _ v: String, _ d: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.subheadline.monospacedDigit().bold())
            Text(d.formatted(.dateTime.year().month().day())).font(.caption2).foregroundStyle(.tertiary)
        }
    }
}
