import Foundation
import SwiftData

/// 滚动计划与 App 数据之间的衔接：从计划 / 运动记录 / 训练构造排程输入，记录完成 / 休息 / 跳过等操作
enum RollingPlanner {

    // MARK: - 排程输入

    /// 一个计划日主要练到的部位：同一部位有 ≥2 个力量动作才算；胸、背、腿都练到算全身
    static func muscles(of day: PlanDay) -> Set<String> {
        var counts: [String: Int] = [:]
        for e in day.exercises where e.sets > 0 {
            guard let ex = ExerciseLibrary.named(e.name) else { continue }
            let key: String
            switch ex.bodyPart {
            case .glutes, .legs: key = "legs"
            case .chest, .back, .shoulders, .arms, .fullBody: key = ex.bodyPart.rawValue
            default: continue
            }
            counts[key, default: 0] += 1
        }
        var set = Set(counts.filter { $0.value >= 2 }.keys)
        let majors = Set(counts.keys).intersection(["chest", "back", "legs"])
        if majors.count >= 3 || counts["fullBody"] != nil {
            set.formUnion(["chest", "back", "legs", "shoulders"])
        }
        set.remove("fullBody")
        if set.isEmpty, let top = counts.filter({ $0.key != "fullBody" }).max(by: { $0.value < $1.value })?.key { set = [top] }
        return set
    }

    static func cycleInfos(_ plan: WorkoutPlan) -> [TrainingCycleDay] {
        plan.cycleDays.map { TrainingCycleDay(id: $0.id, title: $0.title, kind: $0.kind, muscles: muscles(of: $0)) }
    }

    /// 一次有氧算「做了」的最少时长（分钟）：计划里给有氧填了时长按它，没填按 45 分钟（排除日常走路等）
    static let defaultCardioMinimum = 45.0
    static func cardioMinimum(_ settings: RollingSettings) -> Double {
        settings.rule(.cardio).minutes.map(Double.init).flatMap { $0 > 0 ? $0 : nil } ?? defaultCardioMinimum
    }

    /// 每天最长的一次有氧（分钟）：单次训练算，不累加（零碎的走路不算有氧日）。训练生成的记录按训练算，不重复
    static func longestCardioByDay(records: [WorkoutRecord], sessions: [WorkoutSession]) -> [Date: Double] {
        let cal = Calendar.current
        var out: [Date: Double] = [:]
        func put(_ d: Date, _ m: Double) { let k = cal.startOfDay(for: d); out[k] = max(out[k] ?? 0, m) }
        let sessionUIDs = Set(sessions.map(\.uid))
        for r in records where r.category == .cardio {
            if let uid = r.sessionUID, sessionUIDs.contains(uid) { continue }
            put(r.date, r.durationMinutes)
        }
        for s in sessions where !s.isActive {
            let done = s.exercises.filter { !$0.doneSets.isEmpty }
            let cardio = done.filter { ExerciseLibrary.named($0.name)?.category == .cardio }
            guard !cardio.isEmpty else { continue }
            // 一次训练里的有氧：按做完的组记的时长；组没记时长、整场都是有氧时按训练时长
            var minutes = cardio.flatMap(\.doneSets).reduce(0) { $0 + $1.seconds } / 60
            if minutes <= 0, cardio.count == done.count { minutes = s.duration / 60 }
            put(s.startedAt, minutes)
        }
        return out
    }

    /// 实际做过附加项目的日期：有氧（单次达到 cardioMinimum 分钟才算，nil = 不限）；标题带 HIIT 的；柔韧记录
    static func addOnDates(records: [WorkoutRecord], sessions: [WorkoutSession], cardioMinimum: Double? = nil) -> [AddOnKind: [Date]] {
        var out: [AddOnKind: [Date]] = [:]
        for r in records {
            if cardioMinimum == nil, r.category == .cardio { out[.cardio, default: []].append(r.date) }
            if r.category == .flexibility { out[.mobility, default: []].append(r.date) }
            if r.exerciseName.uppercased().contains("HIIT") { out[.hiit, default: []].append(r.date) }
        }
        for s in sessions where !s.isActive {
            let done = s.exercises.filter { !$0.doneSets.isEmpty }
            if cardioMinimum == nil, done.contains(where: { ExerciseLibrary.named($0.name)?.category == .cardio }) {
                out[.cardio, default: []].append(s.startedAt)
            }
            if s.title.uppercased().contains("HIIT") { out[.hiit, default: []].append(s.startedAt) }
        }
        if let min = cardioMinimum {
            for (day, m) in longestCardioByDay(records: records, sessions: sessions) where m + 0.5 >= min {
                out[.cardio, default: []].append(day)
            }
        }
        return out
    }

    static func input(plan: WorkoutPlan, records allRecords: [WorkoutRecord], sessions allSessions: [WorkoutSession], today: Date) -> RollingInput {
        let cal = Calendar.mondayFirst
        // 随时练不参与排程（不算当天练过、不算附加项目、不算完成今天的安排），见 QuickWorkout
        let (records, sessions) = QuickWorkout.excluding(records: allRecords, sessions: allSessions)
        let days = Set(records.filter { $0.category != .daily }.map { cal.startOfDay(for: $0.date) })
            .union(sessions.filter { !$0.isActive && $0.doneSetCount > 0 }.map { cal.startOfDay(for: $0.startedAt) })
        return RollingInput(cycle: cycleInfos(plan), settings: plan.rollingSettings, events: plan.cycleEvents,
                            workoutDays: days, addOnDates: addOnDates(records: records, sessions: sessions, cardioMinimum: cardioMinimum(plan.rollingSettings)),
                            start: plan.createdAt, today: today)
    }

    /// 这天做过的运动类型（含从「健康」导入的；不含随时练、日常活动）
    /// cardioMinimum：单次有氧达到这么多分钟才算（nil = 不限）
    static func kindsDone(records allRecords: [WorkoutRecord], sessions allSessions: [WorkoutSession], on day: Date,
                          cardioMinimum: Double? = nil) -> Set<DayKind> {
        let cal = Calendar.current
        let (records, sessions) = QuickWorkout.excluding(records: allRecords, sessions: allSessions)
        var out = Set<DayKind>()
        func add(_ c: ExerciseCategory?, name: String) {
            if name.uppercased().contains("HIIT") { out.insert(.hiit); return }
            switch c {
            case .strength: out.insert(.strength)
            case .cardio, .ball: out.insert(.cardio)
            case .flexibility: out.insert(.mobility)
            default: break
            }
        }
        for r in records where cal.isDate(r.date, inSameDayAs: day) && r.category != .daily { add(r.category, name: r.exerciseName) }
        for s in sessions where !s.isActive && cal.isDate(s.startedAt, inSameDayAs: day) {
            for e in s.exercises where !e.doneSets.isEmpty { add(ExerciseLibrary.named(e.name)?.category, name: s.title) }
        }
        // 没有一次有氧达到时长：不算
        if let min = cardioMinimum, out.contains(.cardio),
           (longestCardioByDay(records: records, sessions: sessions)[cal.startOfDay(for: day)] ?? 0) + 0.5 < min {
            out.remove(.cardio)
        }
        return out
    }

    /// 今天有安排、并且做了同类型的运动（力量日练了力量、有氧日练了有氧…，「健康」导入的也算，随时练不算）：直接算完成，不再问。
    /// 计划休息的日子练了同类型的：按原来的提示问过后才算（needsMatchPrompt）。类型不同仍然问
    static func autoCompletion(_ r: RollingResult, plan: WorkoutPlan, records: [WorkoutRecord], sessions: [WorkoutSession],
                               today: Date = .now) -> PlanDay? {
        let id: UUID?
        switch r.today.status {
        case .train: id = r.today.dayID
        case .rest(.planned): id = r.needsMatchPrompt ? r.nextDayID : nil
        default: id = nil
        }
        guard let id, let d = plan.cycleDays.first(where: { $0.id == id }) else { return nil }
        guard kindsDone(records: records, sessions: sessions, on: today,
                        cardioMinimum: cardioMinimum(plan.rollingSettings)).contains(d.kind) else { return nil }
        // 力量日：做的力量动作要和当天计划完全一样（每个都做了、没有计划外的）才不问
        if d.kind == .strength, !strengthMatchesPlan(d, sessions: sessions, on: today) { return nil }
        return d
    }

    /// 动作的比较键：规范名 + 变体（「哑铃卧推 · 上斜」和「哑铃卧推」算不同）
    private static func key(_ name: String, _ variant: String?) -> String {
        ExerciseLibrary.canonicalName(name) + "|" + (variant ?? "")
    }

    /// 这天做完的力量动作和计划这一天的力量动作完全一样（有氧等附加项目不比）。
    /// 只有记录、看不出做了哪些动作（例如从「健康」导入的力量训练）：算不一样，让用户确认
    static func strengthMatchesPlan(_ d: PlanDay, sessions allSessions: [WorkoutSession], on day: Date) -> Bool {
        let isStrength = { (n: String) in ExerciseLibrary.named(n)?.category == .strength }
        let planned = Set(d.exercises.filter { isStrength($0.name) }.map { key($0.name, $0.effectiveVariant) })
        guard !planned.isEmpty else { return true }
        let cal = Calendar.current
        let (_, sessions) = QuickWorkout.excluding(records: [], sessions: allSessions)
        let done = Set(sessions.filter { !$0.isActive && cal.isDate($0.startedAt, inSameDayAs: day) }
            .flatMap(\.exercises).filter { !$0.doneSets.isEmpty && isStrength($0.name) }
            .map { key($0.name, $0.effectiveVariant) })
        return done == planned
    }

    static func result(plan: WorkoutPlan, records: [WorkoutRecord], sessions: [WorkoutSession], today: Date = .now) -> RollingResult {
        RollingScheduler.compute(input(plan: plan, records: records, sessions: sessions, today: today))
    }

    /// 从计划所在的数据库取记录
    static func result(plan: WorkoutPlan, today: Date = .now) -> RollingResult? {
        guard let ctx = plan.modelContext else { return nil }
        let start = Calendar.current.date(byAdding: .day, value: -400, to: today) ?? today
        let records = (try? ctx.fetch(FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.date >= start }))) ?? []
        let sessions = (try? ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.startedAt >= start }))) ?? []
        return result(plan: plan, records: records, sessions: sessions, today: today)
    }

    /// 「第 3 天 · 腿 + 有氧」
    static func label(_ day: ScheduledDay, plan: WorkoutPlan) -> String {
        let cycle = plan.cycleDays
        switch day.status {
        case .travel: return "出行中"
        case .rest(let r): return r == .explicit ? "今天休息" : "休息" + (day.addOns.isEmpty ? "" : " · 低强度" + day.addOns.map(\.title).joined(separator: " / "))
        case .recovery: return "恢复日 · 低强度"
        case .addOnDay(let k): return k.title + "日" + (day.isAddOnDayDone ? " · 已完成" : "")
        case .cardioOnly: return "只做有氧"
        case .deferred: return "顺延"
        case .extra: return "额外训练"
        case .train, .done:
            guard let id = day.dayID, let i = cycle.firstIndex(where: { $0.id == id }) else { return "训练" }
            let extra = day.addOns.map(\.title)
            return "第 \(i + 1) 天 · " + ([cycle[i].title] + extra).joined(separator: " + ")
        }
    }

    /// 附加项目对应的计划动作（时长只用用户自己填的，没填就留空）
    static func addOnExercise(_ k: AddOnKind, settings: RollingSettings, low: Bool = false) -> PlanExercise? {
        let r = settings.rule(k)
        // 有氧 / HIIT：只放一个待选的「有氧」，开始时再选这次做什么（CardioPick）
        let picks = CardioPick.applies(k)
        guard let ex = picks ? CardioPick.placeholder(k) : (ExerciseLibrary.named(r.effectiveExerciseName) ?? ExerciseLibrary.named("拉伸"))
        else { return nil }
        var pe = PlanExercise(from: ex)
        if picks { pe.addOnPick = k }
        if pe.sets == 0 {
            pe.durationMinutes = Double(r.minutes ?? 0)
            pe.reps = low ? "低强度" : (k == .hiit ? "间歇" : "持续")
        }
        pe.tip = PlanHints.text(.addOn(k, low: low))
        return pe
    }

    // MARK: - 生成

    /// 由目标 / 每周天数生成循环（复用周计划的训练内容，去掉重复的半周）
    static func generate(options: PlanOptions, profile: UserProfile, mode: SchedulingMode, cardio: AddOnRule) -> WorkoutPlan {
        let weekly = PlanGenerator.generate(options: options, profile: profile)
        guard mode != .weekday else {
            var s = RollingSettings(); s.mode = .weekday
            weekly.rollingSettings = s
            return weekly
        }
        var sessions = weekly.days.filter { !$0.isRest }.sorted { $0.weekdayIndex < $1.weekdayIndex }
        // PPL PPL → PPL
        if sessions.count % 2 == 0 {
            let half = sessions.count / 2
            if zip(sessions.prefix(half), sessions.suffix(half)).allSatisfy({ $0.title == $1.title }) { sessions = Array(sessions.prefix(half)) }
        }
        let cycle = sessions.enumerated().map { i, d -> PlanDay in
            var d = d
            d.id = UUID()
            d.weekdayIndex = i
            d.kindRaw = inferredKind(d).rawValue
            return d
        }
        let days = max(2, min(6, options.daysPerWeek))
        var s = RollingSettings.rollingDefault(restBudget: 7 - days)
        if mode == .fixedDays || 7 - days > 3 {
            s.mode = .fixedDays
            s.trainingWeekdays = PlanGenerator.weekdayIndices(days)
            s.restBudget = 0
            s.restWeekdays = []
        } else {
            s.mode = .rolling
        }
        s.cardio = cardio
        s.cardio.kind = .cardio
        let plan = WorkoutPlan(goal: options.goal, title: "\(options.goal.title) · \(cycle.count) 天循环",
                               summary: weekly.summary, days: cycle)
        plan.rollingSettings = s
        return plan
    }

    static func inferredKind(_ d: PlanDay) -> DayKind {
        if d.title.uppercased().contains("HIIT") { return .hiit }
        if d.title.contains("柔韧") { return .mobility }
        return d.kind == .rest ? .strength : d.kind
    }

    /// 空白滚动计划：一个力量日
    static func blank(goal: FitnessGoal) -> WorkoutPlan {
        var day = PlanDay(weekdayIndex: 0, title: "训练日 A", focus: "", isRest: false, exercises: [])
        day.kind = .strength
        let plan = WorkoutPlan(goal: goal, title: "我的训练计划", summary: "", days: [day])
        plan.rollingSettings = .rollingDefault()
        return plan
    }

    // MARK: - 切换安排方式

    /// 按星期固定 ↔ 滚动：按星期的计划去掉休息日成为循环；回到按星期时把循环依次排到非休息的星期几
    static func convert(_ plan: WorkoutPlan, to mode: SchedulingMode) {
        var s = plan.rollingSettings
        let old = s.mode
        guard old != mode else { return }
        if old == .weekday {
            let week = plan.days.sorted { $0.weekdayIndex < $1.weekdayIndex }
            let restIdx = week.filter(\.isRest).map(\.weekdayIndex)
            let training = week.filter { !$0.isRest }
            plan.days = training.enumerated().map { i, d in var d = d; d.weekdayIndex = i; return d }
            if mode == .fixedDays {
                s.trainingWeekdays = training.map(\.weekdayIndex)
            }
            if mode == .rolling {
                s.restBudget = max(0, min(3, restIdx.count))
                s.restWeekdays = Array(restIdx.suffix(s.restBudget))
            }
        } else if mode == .weekday {
            let cycle = plan.cycleDays
            let rest = Set(s.restWeekdays)
            var trainingWeekdays = old == .fixedDays ? s.trainingWeekdays.sorted() : (0..<7).filter { !rest.contains($0) }
            if trainingWeekdays.isEmpty { trainingWeekdays = Array(0..<7) }
            var week: [PlanDay] = []
            var k = 0
            for i in 0..<7 {
                if trainingWeekdays.contains(i), !cycle.isEmpty {
                    var d = cycle[k % cycle.count]
                    if k >= cycle.count { d.id = UUID() }
                    d.weekdayIndex = i
                    week.append(d)
                    k += 1
                } else {
                    week.append(PlanDay(weekdayIndex: i, title: "休息日", focus: "", isRest: true, exercises: []))
                }
            }
            plan.days = week
        } else if mode == .fixedDays {
            let rest = Set(s.restWeekdays)
            s.trainingWeekdays = (0..<7).filter { !rest.contains($0) }
        }
        s.mode = mode
        plan.rollingSettings = s
    }

    /// 循环日重新编号（增删 / 排序后）
    static func renumber(_ days: [PlanDay]) -> [PlanDay] {
        days.enumerated().map { i, d in var d = d; d.weekdayIndex = i; return d }
    }
}

// MARK: - 记录操作

extension WorkoutPlan {
    func logEvent(_ kind: CycleEvent.Kind, dayID: UUID? = nil, date: Date = .now, note: String? = nil) {
        var all = cycleEvents
        if kind == .completed, let dayID,
           all.contains(where: { $0.kind == .completed && $0.dayID == dayID && Calendar.current.isDate($0.date, inSameDayAs: date) }) {
            return
        }
        all.append(CycleEvent(kind: kind, date: date, dayID: dayID, note: note))
        cycleEvents = all
    }

    /// 撤销某天的标记（休息 / 跳过 / 只做有氧 / 额外）
    func removeEvents(on date: Date, kinds: Set<CycleEvent.Kind>) {
        cycleEvents = cycleEvents.filter { !(kinds.contains($0.kind) && Calendar.current.isDate($0.date, inSameDayAs: date)) }
    }

    /// 完成了计划里的一天（手机或手表）：滚动计划记一次完成，按星期的计划记日期
    func recordCompletion(dayID: UUID?, date: Date) {
        let key = DayKey.string(from: date)
        if !completedDays.contains(key) { completedDays.append(key) }
        if isRolling, let dayID, cycleDays.contains(where: { $0.id == dayID }) {
            logEvent(.completed, dayID: dayID, date: date)
        }
    }

    /// 滚动计划某天练什么（今天及以后 7 天内）；休息 / 出行等返回 nil
    func rollingDay(for date: Date) -> PlanDay? {
        guard let r = RollingPlanner.result(plan: self) else { return nil }
        let cal = Calendar.mondayFirst
        guard let d = (r.projection + r.history).first(where: { cal.isDate($0.date, inSameDayAs: date) }),
              d.status == .train || d.status == .done, let id = d.dayID else { return nil }
        return days.first { $0.id == id }
    }

    /// 训练的星期几（饮食模式等按星期推算时用）
    var trainingWeekdaySet: Set<Int> {
        let s = rollingSettings
        switch s.mode {
        case .weekday: return Set(days.filter { !$0.isRest }.map(\.weekdayIndex))
        case .fixedDays: return Set(s.trainingWeekdays)
        case .rolling: return Set((0..<7).filter { !s.restWeekdays.contains($0) })
        }
    }
}

// MARK: - 提示文字（以后可由智能建议替换）

enum PlanHintKey: Hashable {
    case intensity(QuickIntensity)
    case duration(QuickWorkoutType)
    case addOn(AddOnKind, low: Bool)
}

enum PlanHints {
    /// 钩子：返回非 nil 时替换内置提示（例如 LLM 生成的建议）
    static var override: ((PlanHintKey) -> String?)? = nil

    static func text(_ key: PlanHintKey) -> String {
        override?(key) ?? builtIn(key)
    }

    /// 被钩子替换的提示（没有替换时为 nil）
    static func overridden(_ key: PlanHintKey) -> String? { override?(key) }

    /// 内置的规则提示
    static func builtIn(_ key: PlanHintKey) -> String {
        switch key {
        case .intensity(let i): return i.guide
        case .duration(let t):
            switch t {
            case .cardio: return "按自己的状态定；有氧一般 20–45 分钟"
            case .bodyweight: return "自重循环一般 15–30 分钟"
            case .hotelGym: return "酒店器械有限，按实际练的时间填"
            case .custom: return "按实际时长填"
            }
        case .addOn(let k, let low):
            if low { return "低强度：轻松到能完整说话，约 50–60% 最大心率" }
            switch k {
            case .cardio: return "中等强度：能说话但不能唱歌，约 65–75% 最大心率"
            case .hiit: return "高强度间歇：全力段约 85–95% 最大心率，间歇充分恢复"
            case .mobility: return "动作放慢，每个拉伸保持 30 秒左右"
            }
        }
    }
}

/// 快速记录（出行 / 只做有氧）的类型
enum QuickWorkoutType: String, CaseIterable, Identifiable, Codable {
    case cardio, bodyweight, hotelGym, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cardio: return "有氧"
        case .bodyweight: return "自重"
        case .hotelGym: return "酒店健身房"
        case .custom: return "自定义"
        }
    }
    var category: ExerciseCategory { self == .cardio ? .cardio : .strength }
    /// 低 / 中 / 高强度的 MET
    func met(_ i: QuickIntensity) -> Double {
        switch (self, i) {
        case (.cardio, .low): return 4
        case (.cardio, .moderate): return 6.5
        case (.cardio, .high): return 9
        case (.bodyweight, .low): return 3.5
        case (.bodyweight, .moderate): return 5
        case (.bodyweight, .high): return 8
        case (.hotelGym, .low): return 3.5
        case (.hotelGym, .moderate): return 5
        case (.hotelGym, .high): return 6
        case (.custom, .low): return 3
        case (.custom, .moderate): return 5
        case (.custom, .high): return 7
        }
    }
}

enum QuickIntensity: String, CaseIterable, Identifiable, Codable {
    case low, moderate, high
    var id: String { rawValue }
    var title: String {
        switch self {
        case .low: return "低"
        case .moderate: return "中"
        case .high: return "高"
        }
    }
    var guide: String {
        switch self {
        case .low: return "低强度：轻松，能完整说话，约 50–60% 最大心率"
        case .moderate: return "中等强度：能说话但不能唱歌，约 65–75% 最大心率"
        case .high: return "高强度：只能说几个字，约 80–90% 最大心率"
        }
    }
}
