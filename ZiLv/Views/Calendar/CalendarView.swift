import SwiftUI
import SwiftData

struct CalendarView: View {
    @Bindable var profile: UserProfile
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    @Query(sort: \WorkoutRecord.date) private var workouts: [WorkoutRecord]
    @Query(sort: \WeightRecord.date) private var weights: [WeightRecord]
    @AppStorage("exercise_goal_kcal") private var exerciseGoal: Double = 300
    /// 切换配色后整页重建，圆环立即换色
    @AppStorage(RingPalette.storageKey) private var ringPalette = RingPalette.zilv.rawValue
    @State private var kind: PeriodKind = PeriodKind(rawValue: UserDefaults.standard.string(forKey: "calendarKind") ?? "") ?? .week
    @State private var anchor = Date.now
    /// 使用指南「日历与统计」：开始前的视图和日期，走完切回去
    @State private var tourSaved: (PeriodKind, Date)?

    private let cal = Calendar.mondayFirst

    var body: some View {
        let engine = StatsEngine(foods: foods, workouts: workouts, weights: weights,
                                 profile: profile, exerciseGoal: exerciseGoal)
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    Picker("视图", selection: $kind) {
                        ForEach(PeriodKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .tourAnchor("calendar.kind")
                    .id("calendar.top")

                    header

                    switch kind {
                    case .day:
                        DaySummaryView(engine: engine, date: anchor)
                    case .week:
                        Card {
                            WeekGrid(engine: engine, interval: cal.interval(.week, containing: anchor)) { select(day: $0) }
                            RingLegend()
                        }
                        .tourAnchor("calendar.week")
                        periodParts(engine)
                    case .month:
                        Card {
                            MonthGrid(engine: engine, month: cal.interval(.month, containing: anchor)) { select(day: $0) }
                            RingLegend()
                        }
                        .tourAnchor("calendar.month")
                        periodParts(engine)
                    case .year:
                        Card {
                            YearGrid(engine: engine, year: cal.interval(.year, containing: anchor)) { m in
                                anchor = m; kind = .month
                            }
                            RingLegend()
                        }
                        periodParts(engine)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            // 使用指南「日历与统计」：换视图、打开今天、滚到建议框，走完切回原来的视图
            .onTourRequest("calendar.showWeek") { tourShow(.week, proxy) }
            .onTourRequest("calendar.showMonth") { tourShow(.month, proxy) }
            .onTourRequest("calendar.showDay") { tourShow(.day, proxy) }
            .onTourRequest("calendar.scroll.trainAdvice") {
                proxy.scrollTo("calendar.trainAdvice", anchor: .center)
            }
            .onTourRequest("calendar.scroll.dietAdvice") {
                proxy.scrollTo("calendar.dietAdvice", anchor: .center)
            }
            .onTourRequest("calendar.restore") {
                if let s = tourSaved { kind = s.0; anchor = s.1; tourSaved = nil }
                proxy.scrollTo("calendar.top", anchor: .top)
            }
            // 使用指南：回到本周，滚到训练建议下方的「用…优化建议」
            .onTourRequest("calendar.showOptimize") {
                if kind == .day { kind = .week }
                anchor = .now
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    proxy.scrollTo("calendar.optimize", anchor: .center)
                }
            }
            #if DEBUG
            .task {
                // 调试：启动参数 `-calendarScrollTo diet` 直接滚动到饮食部分
                if let target = UserDefaults.standard.string(forKey: "calendarScrollTo") {
                    try? await Task.sleep(for: .milliseconds(500))
                    proxy.scrollTo(target, anchor: .top)
                }
            }
            #endif
            }
            .background(Color(.systemGroupedBackground))
            .id(ringPalette)
            .navigationTitle("日历")
            .navigationBarTitleDisplayMode(.inline)
            .tabRootChrome()
        }
    }

    private func tourShow(_ k: PeriodKind, _ proxy: ScrollViewProxy) {
        if tourSaved == nil { tourSaved = (kind, anchor) }
        kind = k
        anchor = .now
        proxy.scrollTo("calendar.top", anchor: .top)
    }

    private var header: some View {
        HStack {
            Button { step(-1) } label: { Image(systemName: "chevron.left").padding(8) }
            Spacer()
            Text(title).font(.headline)
            // 原来在标题栏上，标题栏去掉后放在这里（和首页、饮食页日期条的「今天」一样）
            if !isCurrent {
                Button("回到今天") { anchor = .now }.font(.footnote)
            }
            Spacer()
            Button { step(1) } label: { Image(systemName: "chevron.right").padding(8) }
                .disabled(isCurrent)
        }
    }

    private var isCurrent: Bool { cal.interval(kind, containing: anchor).contains(.now) }

    private var title: String {
        let i = cal.interval(kind, containing: anchor)
        switch kind {
        case .day: return anchor.formatted(.dateTime.year().month().day().weekday().locale(.zhCN))
        case .week:
            let last = i.end.adding(days: -1)
            return "\(i.start.formatted(.dateTime.month().day().locale(.zhCN))) – \(last.formatted(.dateTime.month().day().locale(.zhCN)))"
        case .month: return anchor.formatted(.dateTime.year().month(.wide).locale(.zhCN))
        case .year: return anchor.formatted(.dateTime.year().locale(.zhCN))
        }
    }

    private func step(_ n: Int) {
        let comp: Calendar.Component = [.day: .day, .week: .weekOfYear, .month: .month, .year: .year][kind]!
        let next = cal.date(byAdding: comp, value: n, to: anchor)!
        anchor = min(next, .now)
    }

    private func select(day: Date) {
        guard day <= .now else { return }
        anchor = day
        kind = .day
    }

    @ViewBuilder
    private func periodParts(_ engine: StatsEngine) -> some View {
        let current = cal.interval(kind, containing: anchor)
        let comparisons = makeComparisons(engine, current: current)
        ExercisePart(engine: engine, kind: kind, interval: current, comparisons: comparisons).id("exercise")
        DietPart(engine: engine, kind: kind, interval: current, comparisons: comparisons).id("diet")
    }

    private func makeComparisons(_ engine: StatsEngine, current: DateInterval) -> [PeriodComparison] {
        let comp: Calendar.Component = [.week: .weekOfYear, .month: .month, .year: .year][kind] ?? .day
        let previous = cal.interval(kind, containing: cal.date(byAdding: comp, value: -1, to: current.start)!)
        let prevLabel = ["week": "上周", "month": "上月", "year": "去年"][kind.rawValue] ?? "之前"
        let curLabel = isCurrent ? kind.current : ["week": "当周", "month": "当月", "year": "当年"][kind.rawValue]!
        var comparisons = [PeriodComparison(cur: engine.stats(current), prev: engine.stats(previous),
                                            curLabel: curLabel, prevLabel: prevLabel)]
        if kind == .year {
            let refDate = min(Date.now, current.end.addingTimeInterval(-1))
            let half = cal.halfYear(containing: refDate)
            let prevHalf = cal.halfYear(containing: half.start.addingTimeInterval(-1))
            let isH2 = cal.component(.month, from: half.start) > 6
            comparisons.append(PeriodComparison(cur: engine.stats(half), prev: engine.stats(prevHalf),
                                                curLabel: isH2 ? "下半年" : "上半年",
                                                prevLabel: isH2 ? "上半年" : "去年下半年"))
        }
        return comparisons
    }
}

struct PeriodComparison: Identifiable {
    let id = UUID()
    var cur: PeriodStats
    var prev: PeriodStats
    var curLabel: String
    var prevLabel: String
}

// MARK: - 周 / 月 / 年 日历格

struct WeekGrid: View {
    let engine: StatsEngine
    let interval: DateInterval
    var onSelect: (Date) -> Void

    var body: some View {
        let days = Calendar.mondayFirst.days(in: interval)
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { d in
                let future = d > .now
                Button { onSelect(d) } label: {
                    VStack(spacing: 4) {
                        Text(Weekday.names[Weekday.index(of: d)].suffix(1))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text("\(Calendar.current.component(.day, from: d))")
                            .font(.caption.bold())
                            .foregroundStyle(Calendar.current.isDateInToday(d) ? Color.exerciseRing : .primary)
                        DayRingCell(exercise: engine.exerciseProgress(d), diet: engine.dietProgress(d))
                            .opacity(future ? 0.3 : 1)
                        if engine.showsDietDayKinds { DietDayMark(kind: engine.dietDay(d).kind) }
                    }
                }
                .buttonStyle(.plain)
                .disabled(future)
            }
        }
    }
}

struct MonthGrid: View {
    let engine: StatsEngine
    let month: DateInterval
    var onSelect: (Date) -> Void

    var body: some View {
        let days = Calendar.mondayFirst.days(in: month)
        let lead = Weekday.index(of: month.start)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Weekday.names, id: \.self) { Text($0.suffix(1)).font(.caption2).foregroundStyle(.secondary) }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(days, id: \.self) { d in
                let future = d > .now
                Button { onSelect(d) } label: {
                    VStack(spacing: 2) {
                        Text("\(Calendar.current.component(.day, from: d))")
                            .font(.caption2.bold())
                            .foregroundStyle(Calendar.current.isDateInToday(d) ? Color.exerciseRing : .primary)
                        DayRingCell(exercise: engine.exerciseProgress(d), diet: engine.dietProgress(d), lineWidth: 3.5)
                            .opacity(future ? 0.25 : 1)
                            .overlay(alignment: .topTrailing) {
                                if engine.dietDay(d).kind == .low {
                                    Circle().fill(Color.orange).frame(width: 6, height: 6).accessibilityLabel("轻断食日")
                                }
                            }
                    }
                }
                .buttonStyle(.plain)
                .disabled(future)
            }
        }
    }
}

struct YearGrid: View {
    let engine: StatsEngine
    let year: DateInterval
    var onSelectMonth: (Date) -> Void

    var body: some View {
        let cal = Calendar.mondayFirst
        let months = (0..<12).map { cal.date(byAdding: .month, value: $0, to: year.start)! }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 14) {
            ForEach(months, id: \.self) { m in
                Button { onSelectMonth(m) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.formatted(.dateTime.month(.abbreviated).locale(.zhCN)))
                            .font(.caption.bold())
                            .foregroundStyle(cal.isDate(m, equalTo: .now, toGranularity: .month) ? Color.exerciseRing : .primary)
                        MiniMonth(engine: engine, month: cal.interval(.month, containing: m))
                    }
                }
                .buttonStyle(.plain)
                .disabled(m > .now)
            }
        }
    }
}

/// 年视图中的迷你月历，用 Canvas 绘制以保证 365 个圆环的性能
struct MiniMonth: View {
    let engine: StatsEngine
    let month: DateInterval

    var body: some View {
        let days = Calendar.mondayFirst.days(in: month)
        let lead = Weekday.index(of: month.start)
        let rows = Int(ceil(Double(lead + days.count) / 7))
        Canvas { ctx, size in
            let cell = size.width / 7
            for (i, d) in days.enumerated() {
                let pos = lead + i
                let rect = CGRect(x: CGFloat(pos % 7) * cell, y: CGFloat(pos / 7) * cell, width: cell, height: cell)
                    .insetBy(dx: cell * 0.08, dy: cell * 0.08)
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let lw = max(1.2, cell * 0.14)
                let r = rect.width / 2 - lw / 2
                let future = d > .now
                let ex = engine.exerciseProgress(d), diet = engine.dietProgress(d)

                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: lw / 2, dy: lw / 2)),
                           with: .color(Color.exerciseRing.opacity(future ? 0.06 : 0.18)), lineWidth: lw)
                if ex > 0 { ctx.stroke(arc(center, r, min(ex, 1)), with: .color(.exerciseRing), lineWidth: lw) }
                let inner = r - lw
                if diet > 0 {
                    ctx.fill(sector(center, inner, min(diet, 1)), with: .color(dietColor(diet)))
                    if diet > 1 { ctx.fill(sector(center, inner, min(diet - 1, 1)), with: .color(.overflow)) }
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)),
                             with: .color(Color.dietRing.opacity(future ? 0.04 : 0.12)))
                }
            }
        }
        .aspectRatio(7 / CGFloat(rows), contentMode: .fit)
    }

    private func arc(_ c: CGPoint, _ r: CGFloat, _ f: Double) -> Path {
        var p = Path()
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * f), clockwise: false)
        return p
    }

    private func sector(_ c: CGPoint, _ r: CGFloat, _ f: Double) -> Path {
        var p = Path()
        if f >= 0.9999 { p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); return p }
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * f), clockwise: false)
        p.closeSubpath()
        return p
    }
}

extension Locale {
    static let zhCN = Locale(identifier: "zh_CN")
}

#if DEBUG
#Preview("日历") {
    CalendarView(profile: PreviewData.profile)
        .modelContainer(PreviewData.container)
        .environment(HealthKitManager.shared)
}
#endif

/// 日历周视图：饮食模式的当天类型（轻断食日 / 高碳 / 低碳），普通日不显示
struct DietDayMark: View {
    let kind: DietDayKind
    var body: some View {
        switch kind {
        case .low: tag("轻断", .orange)
        case .highCarb: tag("高碳", .carbsColor)
        case .lowCarb: tag("低碳", .secondary)
        default: Text(" ").font(.system(size: 9))
        }
    }
    private func tag(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 9, weight: .semibold)).foregroundStyle(c)
    }
}
