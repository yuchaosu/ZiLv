import SwiftUI
import SwiftData
import Charts

// MARK: - 日视图

struct DaySummaryView: View {
    let engine: StatsEngine
    let date: Date

    var body: some View {
        let data = engine.day(date)
        let interval = Calendar.mondayFirst.interval(.day, containing: date)
        let exP = engine.exerciseProgress(date), dietP = engine.dietProgress(date)
        VStack(spacing: 16) {
            Card {
                HStack(spacing: 20) {
                    DayRingCell(exercise: exP, diet: dietP, lineWidth: 14).frame(width: 140)
                    VStack(alignment: .leading, spacing: 12) {
                        ringStat("运动", "\(Int(data.burned)) / \(Int(engine.exerciseGoal)) 千卡", exP, .exerciseRing)
                        ringStat("饮食", "\(Int(data.intake.calories)) / \(Int(engine.targets.calories)) 千卡", dietP,
                                 dietP > 1 ? .overflow : .dietRing)
                        Text(verdict(exP, dietP)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if CycleSettings.isEnabled(for: engine.profile) {
                    CyclePhaseBadge(date: date)
                }
            }
            .tourAnchor("calendar.daySummary")
            ExercisePart(engine: engine, kind: .day, interval: interval, comparisons: []).id("exercise")
            DietPart(engine: engine, kind: .day, interval: interval, comparisons: []).id("diet")
        }
    }

    private func ringStat(_ title: String, _ value: String, _ p: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.monospacedDigit())
            Text(Comparator.pct(p)).font(.title3.bold().monospacedDigit()).foregroundStyle(color)
        }
    }

    private func verdict(_ ex: Double, _ diet: Double) -> String {
        if diet == 0 && ex == 0 { return "这天还没有记录" }
        var parts: [String] = []
        parts.append(ex >= 1 ? "运动达标" : "运动未达标")
        if diet == 0 { parts.append("未记录饮食") }
        else if diet > 1.1 { parts.append("饮食超出 \(Comparator.pct(diet - 1))") }
        else if diet < 0.9 { parts.append("饮食偏少") }
        else { parts.append("饮食达标") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 锻炼部分

struct ExercisePart: View {
    let engine: StatsEngine
    let kind: PeriodKind
    let interval: DateInterval
    let comparisons: [PeriodComparison]

    var body: some View {
        let s = comparisons.first?.cur ?? engine.stats(interval)
        Card {
            SectionTitle(title: "锻炼", symbol: "figure.run", color: .exerciseRing)
            HStack {
                if kind != .day { tile("\(s.trainingDays)", "训练天数") }
                tile("\(s.sessions)", "次数")
                tile("\(Int(s.minutes))", "分钟")
                tile("\(Int(s.burn))", "千卡")
            }

            BodyMapView(muscles: s.muscles)
                .padding(.vertical, 4)

            if kind == .day {
                let workouts = engine.day(interval.start).workouts
                ForEach(workouts) { w in
                    // 点开看具体项目、心率、区间分析（同训练页的记录）
                    WorkoutRecordLink(record: w, profile: engine.profile)
                    Divider()
                }
            } else {
                BurnChart(engine: engine, kind: kind, interval: interval)
            }

            ForEach(comparisons) { c in
                Divider()
                Text(Comparator.verdict(Comparator.exercise(c.cur, c.prev), label: c.prevLabel))
                    .font(.subheadline.bold())
                CompareTable(rows: Comparator.exercise(c.cur, c.prev), currentLabel: c.curLabel, previousLabel: c.prevLabel)
                if c.cur.elapsedDays < Calendar.mondayFirst.days(in: c.cur.interval).count {
                    Text("\(c.curLabel)尚未结束，已按已过的 \(c.cur.elapsedDays) 天折算日均值").font(.caption2).foregroundStyle(.secondary)
                }
            }

            Divider()
            let rules = ExerciseAnalyzer.suggestions(s, profile: engine.profile, kind: kind)
            // 包含今天的时段：智能建议（日历）放进同一个建议列表
            SuggestionList(title: "\(kind.next)训练建议", items: rules,
                           coach: interval.contains(.now) ? CoachAdvice.lines(for: .calendar) : [])
                .tourAnchor(kind == .day ? "calendar.trainAdvice" : nil)
                .id("calendar.trainAdvice")
            AISuggestionView(context: SuggestionOptimizer.trainingContext(s, profile: engine.profile, kind: kind, rules: rules), topic: .training)
        }
    }

    private func tile(_ v: String, _ t: String) -> some View {
        VStack {
            Text(v).font(.title3.bold().monospacedDigit())
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ChartPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var value: Double
}

/// 周/月按天，年按月
private func series(_ engine: StatsEngine, _ kind: PeriodKind, _ interval: DateInterval,
                    _ value: (PeriodStats) -> Double) -> [ChartPoint] {
    let cal = Calendar.mondayFirst
    if kind == .year {
        return (0..<12).map { i in
            let m = cal.date(byAdding: .month, value: i, to: interval.start)!
            return ChartPoint(date: m, value: value(engine.stats(cal.interval(.month, containing: m))))
        }
    }
    return cal.days(in: interval).map { d in
        ChartPoint(date: d, value: value(engine.stats(cal.interval(.day, containing: d))))
    }
}

struct BurnChart: View {
    let engine: StatsEngine
    let kind: PeriodKind
    let interval: DateInterval

    var body: some View {
        let points = series(engine, kind, interval) { kind == .year ? $0.avgDailyBurn : $0.burn }
        VStack(alignment: .leading, spacing: 4) {
            Text(kind == .year ? "每月日均运动消耗（千卡）" : "每日运动消耗（千卡）").font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(points) { p in
                    BarMark(x: .value("日期", p.date, unit: kind == .year ? .month : .day), y: .value("千卡", p.value))
                        .foregroundStyle(Color.exerciseRing.gradient)
                }
                RuleMark(y: .value("目标", engine.exerciseGoal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
            }
            .chartXAxis { axis }
            .frame(height: 140)
        }
    }

    private var axis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: kind == .year ? 12 : 7)) { v in
            AxisValueLabel(format: kind == .year ? .dateTime.month(.narrow).locale(.zhCN) : .dateTime.day(), centered: true)
        }
    }
}

// MARK: - 饮食部分

struct DietPart: View {
    let engine: StatsEngine
    let kind: PeriodKind
    let interval: DateInterval
    let comparisons: [PeriodComparison]

    var body: some View {
        let s = comparisons.first?.cur ?? engine.stats(interval)
        let t = engine.targets
        let avg = s.avgIntake
        Card {
            SectionTitle(title: "饮食", symbol: "fork.knife", color: .brand)
            if s.loggedDays == 0 {
                Text("没有饮食记录").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(kind == .day ? "当日摄入 / 目标" : "日均摄入 / 目标（\(s.loggedDays) 天有记录）")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    pie("热量", avg.calories, t.calories, "千卡", .brand)
                    pie("蛋白质", avg.protein, t.protein, "g", .proteinColor)
                    pie("碳水", avg.carbs, t.carbs, "g", .carbsColor)
                    pie("脂肪", avg.fat, t.fat, "g", .fatColor)
                }

                HStack(alignment: .top, spacing: 12) {
                    EnergySplitChart(intake: avg, targets: t)
                    MealSplitChart(meals: s.mealCalories)
                }

                if kind != .day {
                    IntakeChart(engine: engine, kind: kind, interval: interval)
                    HStack {
                        Text("达标 \(s.onTargetDays) 天").foregroundStyle(Color.brand)
                        Text("超出 \(s.overDays) 天").foregroundStyle(Color.overflow)
                        Text("偏少 \(s.underDays) 天").foregroundStyle(Color.carbsColor)
                    }
                    .font(.caption)
                }

                Divider()
                Text("吃多了 / 吃少了").font(.subheadline.bold())
                ForEach(DietAnalyzer.findings(s, targets: t)) { FindingRow(finding: $0) }

                if !s.topFoods.isEmpty {
                    let total = s.intake.calories
                    VStack(alignment: .leading, spacing: 4) {
                        Text("主要热量来源").font(.subheadline.bold())
                        ForEach(s.topFoods, id: \.name) { f in
                            HStack {
                                Text(f.name)
                                Spacer()
                                Text("\(Int(f.kcal)) 千卡 · \(Comparator.pct(f.kcal / max(total, 1)))")
                                    .foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.caption)
                        }
                    }
                }
            }

            ForEach(comparisons) { c in
                let rows = Comparator.diet(c.cur, c.prev, targets: t, goal: engine.profile.goal)
                Divider()
                Text(Comparator.verdict(rows, label: c.prevLabel)).font(.subheadline.bold())
                CompareTable(rows: rows, currentLabel: c.curLabel, previousLabel: c.prevLabel)
            }

            Divider()
            let rules = DietAnalyzer.suggestions(s, targets: t, goal: engine.profile.goal, kind: kind)
            SuggestionList(title: "\(kind.next)饮食建议", items: rules,
                           coach: interval.contains(.now) ? CoachAdvice.lines(for: .diet) : [])
                .tourAnchor(kind == .day ? "calendar.dietAdvice" : nil)
                .id("calendar.dietAdvice")
            if s.loggedDays > 0 {
                AISuggestionView(context: SuggestionOptimizer.dietContext(
                    s, targets: t, profile: engine.profile, kind: kind,
                    findings: DietAnalyzer.findings(s, targets: t), rules: rules), topic: .diet)
            }
        }
    }

    private func pie(_ name: String, _ v: Double, _ target: Double, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            OverflowPie(progress: v / max(target, 1), color: color)
            Text(name).font(.caption.bold())
            Text("\(Int(v))/\(Int(target))\(unit == "g" ? " 克" : "")").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 能量来源构成：实际 vs 目标
struct EnergySplitChart: View {
    let intake: Nutrition
    let targets: MacroTargets

    var body: some View {
        let parts = [("蛋白质", intake.protein * 4, Color.proteinColor),
                     ("碳水", intake.carbs * 4, Color.carbsColor),
                     ("脂肪", intake.fat * 9, Color.fatColor)]
        let total = max(parts.reduce(0) { $0 + $1.1 }, 1)
        let targetTotal = max(targets.protein * 4 + targets.carbs * 4 + targets.fat * 9, 1)
        let targetShares = [targets.protein * 4, targets.carbs * 4, targets.fat * 9].map { $0 / targetTotal }
        VStack(alignment: .leading, spacing: 4) {
            Text("能量来源").font(.caption).foregroundStyle(.secondary)
            Chart(parts, id: \.0) { p in
                SectorMark(angle: .value("千卡", p.1), innerRadius: .ratio(0.5), angularInset: 1)
                    .foregroundStyle(p.2)
            }
            .frame(height: 90)
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                HStack(spacing: 4) {
                    Circle().fill(p.2).frame(width: 6)
                    Text(p.0)
                    Spacer()
                    Text("\(Comparator.pct(p.1 / total))").monospacedDigit()
                    Text("(\(Comparator.pct(targetShares[i])))").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.caption2)
            }
            Text("括号内为目标占比").font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 餐次热量分布
struct MealSplitChart: View {
    let meals: [MealType: Double]
    private let colors: [MealType: Color] = [.breakfast: .yellow, .lunch: .orange, .dinner: .indigo, .snack: .pink]

    var body: some View {
        let total = max(meals.values.reduce(0, +), 1)
        let data = MealType.allCases.map { ($0, meals[$0] ?? 0) }
        VStack(alignment: .leading, spacing: 4) {
            Text("餐次分布").font(.caption).foregroundStyle(.secondary)
            Chart(data, id: \.0) { m in
                SectorMark(angle: .value("千卡", m.1), innerRadius: .ratio(0.5), angularInset: 1)
                    .foregroundStyle(colors[m.0] ?? .gray)
            }
            .frame(height: 90)
            ForEach(data, id: \.0) { m in
                HStack(spacing: 4) {
                    Circle().fill(colors[m.0] ?? .gray).frame(width: 6)
                    Text(m.0.title)
                    Spacer()
                    Text(Comparator.pct(m.1 / total)).monospacedDigit()
                }
                .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct IntakeChart: View {
    let engine: StatsEngine
    let kind: PeriodKind
    let interval: DateInterval

    var body: some View {
        let points = series(engine, kind, interval) { kind == .year ? $0.avgIntake.calories : $0.intake.calories }
        let target = engine.targets.calories
        VStack(alignment: .leading, spacing: 4) {
            Text(kind == .year ? "每月日均摄入（千卡）" : "每日摄入（千卡）").font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(points) { p in
                    BarMark(x: .value("日期", p.date, unit: kind == .year ? .month : .day), y: .value("千卡", p.value))
                        .foregroundStyle(p.value > target * 1.1 ? Color.overflow : (p.value < target * 0.9 ? RingPalette.current.dietLow : Color.dietRing))
                }
                RuleMark(y: .value("目标", target))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("目标 \(Int(target))").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: kind == .year ? 12 : 7)) { _ in
                    AxisValueLabel(format: kind == .year ? .dateTime.month(.narrow).locale(.zhCN) : .dateTime.day(), centered: true)
                }
            }
            .frame(height: 140)
        }
    }
}

/// 一条运动记录，点开看详情：训练生成的打开那次训练（项目、组、心率、区间分析），其余打开记录编辑页（也有心率分析）
struct WorkoutRecordLink: View {
    let record: WorkoutRecord
    let profile: UserProfile
    @Environment(\.modelContext) private var context
    @State private var openSession: WorkoutSession?

    var body: some View {
        Group {
            if let s = session {
                Button { openSession = s } label: { row }
            } else {
                NavigationLink { WorkoutEditView(record: record, profile: profile) } label: { row }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calendar-workout-row")
        .fullScreenCover(item: $openSession) { s in SessionView(session: s, profile: profile) }
    }

    private var row: some View {
        HStack {
            WorkoutRow(record: record)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private var session: WorkoutSession? {
        guard let uid = record.sessionUID else { return nil }
        var d = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.uid == uid })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }
}
