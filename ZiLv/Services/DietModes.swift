import Foundation
import SwiftData

// MARK: - 饮食模式

/// 减脂目的下可选的饮食模式；默认「普通限能量」= 原有计算方式
enum DietMode: String, CaseIterable, Identifiable, Codable {
    case standard, timeRestricted, fiveTwo, alternateDay, lowCarb, keto, carbCycling, highProtein, plate211, mealReplacement, vlcd

    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: return "普通限能量"
        case .timeRestricted: return "限时进食"
        case .fiveTwo: return "5:2 轻断食"
        case .alternateDay: return "隔日断食"
        case .lowCarb: return "低碳水"
        case .keto: return "生酮"
        case .carbCycling: return "碳循环"
        case .highProtein: return "高蛋白"
        case .plate211: return "211 餐盘"
        case .mealReplacement: return "代餐"
        case .vlcd: return "液断 / 极低热量"
        }
    }
    var symbol: String {
        switch self {
        case .standard: return "chart.pie"
        case .timeRestricted: return "clock"
        case .fiveTwo: return "calendar.badge.minus"
        case .alternateDay: return "calendar"
        case .lowCarb: return "leaf"
        case .keto: return "drop.triangle"
        case .carbCycling: return "arrow.triangle.2.circlepath"
        case .highProtein: return "fish"
        case .plate211: return "circle.grid.2x2"
        case .mealReplacement: return "takeoutbag.and.cup.and.straw"
        case .vlcd: return "exclamationmark.triangle"
        }
    }
    /// 一句话说明
    var summary: String {
        switch self {
        case .standard: return "每天固定热量缺口，三大营养素均衡"
        case .timeRestricted: return "每天只在固定时间段内吃（16:8、18:6、20:4、一日一餐）"
        case .fiveTwo: return "每周 2 天吃约 500–600 千卡，其余 5 天正常"
        case .alternateDay: return "一天轻断食、一天正常，交替进行"
        case .lowCarb: return "碳水 ≤ 约 100 克或 26% 热量，蛋白质和脂肪补足"
        case .keto: return "净碳水 20–50 克，脂肪为主要能量来源"
        case .carbCycling: return "训练日多吃碳水，休息日少吃，每周总热量不变"
        case .highProtein: return "蛋白质 1.6–2.2 克/千克，饱腹、帮助保留肌肉"
        case .plate211: return "每餐蔬菜 2 : 蛋白质 1 : 主食 1，少算热量"
        case .mealReplacement: return "每天用代餐替代 1–2 餐，其余正常吃"
        case .vlcd: return "每天 ≤ 800 千卡，仅限医生指导下、最多 12 周"
        }
    }
    /// 断食类模式：开启前需要做一次禁忌情况自查
    var isFasting: Bool { [.timeRestricted, .fiveTwo, .alternateDay, .vlcd].contains(self) }
}

/// 限时进食方案
enum FastingSchedule: String, CaseIterable, Identifiable, Codable {
    case h16 = "16:8", h18 = "18:6", h20 = "20:4", omad = "OMAD"
    var id: String { rawValue }
    var title: String { self == .omad ? "一日一餐" : rawValue }
    /// 进食窗口小时数
    var eatingHours: Double {
        switch self {
        case .h16: return 8
        case .h18: return 6
        case .h20: return 4
        case .omad: return 1
        }
    }
}

/// 当天的类型（首页、日历显示）
enum DietDayKind: String, Equatable {
    case normal, low, highCarb, lowCarb, vlcd
    var title: String {
        switch self {
        case .normal: return "正常日"
        case .low: return "轻断食日"
        case .highCarb: return "高碳日"
        case .lowCarb: return "低碳日"
        case .vlcd: return "液断"
        }
    }
}

/// 保存的代餐食品
struct MealReplacement: Codable, Equatable {
    var name: String = "代餐奶昔"
    var grams: Double = 50
    var calories: Double = 200
    var protein: Double = 20
    var carbs: Double = 20
    var fat: Double = 5

    static func decode(_ d: Data?) -> MealReplacement? { d.flatMap { try? JSONDecoder().decode(MealReplacement.self, from: $0) } }
    func encoded() -> Data? { try? JSONEncoder().encode(self) }
}

/// 饮食模式相关的设置（值类型，便于纯函数计算和测试）
struct DietSettings: Equatable {
    var mode: DietMode = .standard
    var highProtein = false
    var proteinPerKg = 1.8
    var fasting: FastingSchedule = .h16
    var windowStartMinutes = 720
    var lowWeekdays: [Int] = [0, 3]
    var adfStart: Date? = nil
    var lowDayByMaintenance = false
    var lowCarbLimitG = 100.0
    var ketoCarbLimitG = 30.0
    var vlcdKcal = 800.0
    var vlcdStart: Date? = nil
    var vlcdPlannedWeeks = 8

    var window: EatingWindow { EatingWindow(startMinutes: windowStartMinutes, hours: fasting.eatingHours) }
}

extension UserProfile {
    var dietMode: DietMode {
        get { DietMode(rawValue: dietModeRaw) ?? .standard }
        set { dietModeRaw = newValue.rawValue }
    }
    var fastingSchedule: FastingSchedule {
        get { FastingSchedule(rawValue: fastingScheduleRaw) ?? .h16 }
        set { fastingScheduleRaw = newValue.rawValue }
    }
    var mealReplacement: MealReplacement? {
        get { MealReplacement.decode(mealReplacementData) }
        set { mealReplacementData = newValue?.encoded() }
    }
    var dietSettings: DietSettings {
        DietSettings(mode: dietMode, highProtein: dietHighProtein, proteinPerKg: dietProteinPerKg,
                     fasting: fastingSchedule, windowStartMinutes: eatingWindowStartMin, lowWeekdays: lowDayWeekdays,
                     adfStart: adfStartDate, lowDayByMaintenance: lowDayByMaintenance, lowCarbLimitG: lowCarbLimitG,
                     ketoCarbLimitG: ketoCarbLimitG, vlcdKcal: vlcdKcal, vlcdStart: vlcdStartDate,
                     vlcdPlannedWeeks: vlcdPlannedWeeks)
    }
    /// 实际生效的模式：只在「减脂」目的下生效；液断过期或未开始时按普通限能量
    var effectiveDietMode: DietMode {
        guard goal == .loseFat else { return .standard }
        let m = dietMode
        if m == .vlcd, case .active = VLCDPlan.status(start: vlcdStartDate, plannedWeeks: vlcdPlannedWeeks) { return .vlcd }
        return m == .vlcd ? .standard : m
    }
}

// MARK: - 进食窗口（限时进食）

struct EatingWindow: Equatable {
    /// 开始时间（从 0 点起的分钟数）
    var startMinutes: Int
    var hours: Double

    enum State: Equatable {
        /// 进食中，窗口在 endsAt 结束
        case eating(endsAt: Date)
        /// 断食中，下一次窗口在 opensAt 开始
        case fasting(opensAt: Date)
    }

    /// 以某天为起点的进食窗口（可能跨过午夜）
    func interval(onDayOf day: Date, calendar cal: Calendar = .current) -> DateInterval {
        let base = cal.startOfDay(for: day)
        let start = cal.date(bySettingHour: startMinutes / 60 % 24, minute: startMinutes % 60, second: 0, of: base) ?? base
        return DateInterval(start: start, duration: hours * 3600)
    }

    func state(at now: Date, calendar cal: Calendar = .current) -> State {
        // 窗口可能从前一天开始、跨过午夜
        for offset in [-1, 0] {
            let i = interval(onDayOf: cal.date(byAdding: .day, value: offset, to: now)!, calendar: cal)
            if now >= i.start && now < i.end { return .eating(endsAt: i.end) }
        }
        let today = interval(onDayOf: now, calendar: cal)
        if today.start > now { return .fasting(opensAt: today.start) }
        return .fasting(opensAt: interval(onDayOf: cal.date(byAdding: .day, value: 1, to: now)!, calendar: cal).start)
    }

    func contains(_ date: Date, calendar cal: Calendar = .current) -> Bool {
        if case .eating = state(at: date, calendar: cal) { return true }
        return false
    }

    var startText: String { String(format: "%02d:%02d", startMinutes / 60 % 24, startMinutes % 60) }
    var endText: String {
        let end = (startMinutes + Int(hours * 60)) % (24 * 60)
        return String(format: "%02d:%02d", end / 60, end % 60)
    }

    /// 倒计时显示「2:13」（时:分，向上取整到分钟）
    static func countdown(_ seconds: TimeInterval) -> String {
        let m = max(0, Int((seconds / 60).rounded(.up)))
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    /// 首页显示的一行状态：「进食中 剩 2:13」/「断食中 还有 5:40 开饭」
    static func statusText(_ s: State, now: Date) -> String {
        switch s {
        case .eating(let end): return "进食中 剩 \(countdown(end.timeIntervalSince(now)))"
        case .fasting(let open): return "断食中 还有 \(countdown(open.timeIntervalSince(now))) 开饭"
        }
    }
}

// MARK: - 液断计划

enum VLCDPlan {
    /// 硬性上限：12 周
    static let maxWeeks = 12
    static let maxKcal = 800.0
    static let minKcal = 400.0

    enum Status: Equatable {
        case inactive
        case active(day: Int, total: Int)
        /// 到期（计划周数或 12 周上限）
        case finished
    }

    static func totalDays(plannedWeeks: Int) -> Int { min(max(plannedWeeks, 1), maxWeeks) * 7 }

    static func status(start: Date?, plannedWeeks: Int, now: Date = .now, calendar cal: Calendar = .current) -> Status {
        guard let start else { return .inactive }
        let total = totalDays(plannedWeeks: plannedWeeks)
        let elapsed = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: now)).day ?? 0
        if elapsed < 0 { return .inactive }
        let day = elapsed + 1
        return day > total ? .finished : .active(day: day, total: total)
    }

    /// 到期自动切回普通限能量，并显示 2 周复食指导。返回是否切换了
    @discardableResult
    static func autoExitIfNeeded(_ p: UserProfile, now: Date = .now) -> Bool {
        guard p.dietMode == .vlcd else { return false }
        switch status(start: p.vlcdStartDate, plannedWeeks: p.vlcdPlannedWeeks, now: now) {
        case .active: return false
        case .finished:
            stop(p, now: now)
            return true
        case .inactive:
            // 没有开始日期（例如没完成警示确认）：直接回到普通限能量
            p.dietMode = .standard
            return true
        }
    }

    /// 停止液断：回到普通限能量，开始复食指导（14 天）
    static func stop(_ p: UserProfile, now: Date = .now) {
        let wasActive = p.vlcdStartDate != nil
        p.dietMode = .standard
        p.vlcdStartDate = nil
        if wasActive { p.vlcdRefeedUntil = now.startOfDay.adding(days: 14) }
    }

    /// 每日蛋白质最低值（g）：1.0 g/kg，但不超过当天热量的 60%
    static func proteinMinimum(weightKg: Double, kcal: Double) -> Double {
        min(weightKg * 1.0, kcal * 0.6 / 4).rounded()
    }
}

// MARK: - 计算每天的目标

enum DietPlanner {
    struct Inputs {
        var sex: Sex
        var weightKg: Double
        /// 维持体重的日常消耗
        var maintenance: Double
        /// 普通限能量的目标（每周平均要达到的热量；已含建议下限）
        var base: MacroTargets
        /// 按性别的建议下限（用户确认过低于下限时为放宽后的值）
        var floor: Double
        /// 训练日（0 = 周一 … 6 = 周日）
        var trainingWeekdays: Set<Int>
        /// 是否减脂目的（其他目的不启用饮食模式）
        var loseFat: Bool = true
    }

    struct Day: Equatable {
        var mode: DietMode
        var kind: DietDayKind
        var targets: MacroTargets
    }

    /// 轻断食日热量：女 500 / 男 600，或维持量的 25%
    static func lowDayKcal(sex: Sex, maintenance: Double, byMaintenance: Bool) -> Double {
        byMaintenance ? (maintenance * 0.25).rounded() : (sex == .female ? 500 : 600)
    }

    /// 是否 5:2 / 隔日断食的轻断食日
    static func isLowDay(_ s: DietSettings, date: Date, calendar cal: Calendar = .current) -> Bool {
        switch s.mode {
        case .fiveTwo:
            return s.lowWeekdays.contains(Weekday.index(of: date))
        case .alternateDay:
            let start = cal.startOfDay(for: s.adfStart ?? defaultADFStart)
            let d = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: date)).day ?? 0
            return ((d % 2) + 2) % 2 == 0
        default:
            return false
        }
    }
    /// 没有设置起始日时的参考起点（2024-01-01）
    static let defaultADFStart = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1))!

    /// 5:2 的两天应当不相邻（含周日→周一）
    static func validFiveTwoDays(_ days: [Int]) -> Bool {
        let s = Set(days)
        guard s.count == 2, let a = s.min(), let b = s.max(), a >= 0, b <= 6 else { return false }
        return b - a != 1 && !(a == 0 && b == 6)
    }

    /// 宏量营养素：给定热量、蛋白质，以及可选的碳水上限（否则脂肪按比例、碳水补足）
    static func macros(kcal: Double, protein: Double, carbs fixedCarbs: Double? = nil, fatRatio: Double = 0.27) -> MacroTargets {
        let protein = min(protein, kcal * 0.6 / 4)   // 蛋白质最多占 60% 热量
        if let c = fixedCarbs {
            let carbs = min(c, max(0, (kcal - protein * 4) / 4))
            let fat = max(0, (kcal - protein * 4 - carbs * 4) / 9)
            return MacroTargets(calories: kcal.rounded(), protein: protein.rounded(), carbs: carbs.rounded(), fat: fat.rounded())
        }
        let fat = kcal * fatRatio / 9
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)
        return MacroTargets(calories: kcal.rounded(), protein: protein.rounded(), carbs: carbs.rounded(), fat: fat.rounded())
    }

    static func day(_ s: DietSettings, _ i: Inputs, date: Date, training: Bool? = nil, calendar cal: Calendar = .current) -> Day {
        let mode = i.loseFat ? s.mode : .standard
        let T = i.base.calories
        // 蛋白质：高蛋白开关 / 高蛋白模式按设置的 g/kg，否则沿用普通目标
        let perKg = min(max(s.proteinPerKg, 1.6), 2.2)
        let protein = (i.loseFat && (s.highProtein || mode == .highProtein)) ? perKg * i.weightKg : i.base.protein
        let standard = macros(kcal: T, protein: protein)

        switch mode {
        case .standard, .timeRestricted, .highProtein, .plate211, .mealReplacement:
            return Day(mode: mode, kind: .normal, targets: protein == i.base.protein ? i.base : standard)

        case .fiveTwo, .alternateDay:
            let low = lowDayKcal(sex: i.sex, maintenance: i.maintenance, byMaintenance: s.lowDayByMaintenance)
            guard T > low else { return Day(mode: mode, kind: .normal, targets: standard) }
            if isLowDay(s, date: date, calendar: cal) {
                // 轻断食日：蛋白质约占一半热量
                return Day(mode: mode, kind: .low, targets: macros(kcal: low, protein: min(protein, low * 0.45 / 4), fatRatio: 0.35))
            }
            // 正常日：让一周（隔日断食为两天一个循环）的平均热量等于普通目标
            let normal: Double
            if mode == .fiveTwo {
                let n = Double(Set(s.lowWeekdays).count)
                normal = n >= 7 ? T : (7 * T - n * low) / (7 - n)
            } else {
                normal = 2 * T - low
            }
            return Day(mode: mode, kind: .normal, targets: macros(kcal: normal, protein: protein))

        case .lowCarb:
            let carbs = min(s.lowCarbLimitG, 0.26 * T / 4)
            return Day(mode: mode, kind: .normal, targets: macros(kcal: T, protein: protein, carbs: carbs))

        case .keto:
            let carbs = min(max(s.ketoCarbLimitG, 20), 50)
            return Day(mode: mode, kind: .normal, targets: macros(kcal: T, protein: protein, carbs: carbs))

        case .carbCycling:
            let isTraining = training ?? i.trainingWeekdays.contains(Weekday.index(of: date))
            let (high, rest) = carbCycleKcal(T: T, trainingDays: i.trainingWeekdays.count, floor: i.floor)
            if isTraining {
                return Day(mode: mode, kind: .highCarb, targets: macros(kcal: high, protein: protein, fatRatio: 0.20))
            }
            // 低碳日：碳水约 1 g/kg（至少 50 g），脂肪补足
            let carbs = max(50, i.weightKg * 1.0)
            return Day(mode: mode, kind: .lowCarb, targets: macros(kcal: rest, protein: protein, carbs: carbs))

        case .vlcd:
            let kcal = min(max(s.vlcdKcal, VLCDPlan.minKcal), VLCDPlan.maxKcal)
            let p = VLCDPlan.proteinMinimum(weightKg: i.weightKg, kcal: kcal)
            return Day(mode: mode, kind: .vlcd, targets: macros(kcal: kcal, protein: p, fatRatio: 0.2))
        }
    }

    /// 碳循环：训练日热量 +10%，休息日补齐，使一周总热量 = 7 × 普通目标；休息日不低于建议下限
    static func carbCycleKcal(T: Double, trainingDays n: Int, floor: Double) -> (high: Double, rest: Double) {
        let n = Double(min(max(n, 0), 7))
        guard n > 0, n < 7 else { return (T, T) }
        var high = T * 1.1
        var rest = (7 * T - n * high) / (7 - n)
        if rest < floor {
            rest = min(T, floor)
            high = (7 * T - (7 - n) * rest) / n
        }
        return (high, rest)
    }

    /// 按每周星期几算 7 天平均热量（用于测试和说明）
    static func weeklyAverage(_ s: DietSettings, _ i: Inputs, weekStart: Date, days: Int = 7) -> Double {
        let total = (0..<days).reduce(0.0) { sum, k in
            sum + day(s, i, date: weekStart.adding(days: k)).targets.calories
        }
        return total / Double(days)
    }

    // MARK: 从档案计算

    /// 训练日：优先用当前训练计划，没有计划时按「每周训练天数」均匀分布
    static func trainingWeekdays(for p: UserProfile) -> Set<Int> {
        if let ctx = p.modelContext,
           let plan = ((try? ctx.fetch(FetchDescriptor<WorkoutPlan>(predicate: #Predicate { $0.isActive }))) ?? [])
            .max(by: { $0.createdAt < $1.createdAt }) {
            return plan.trainingWeekdaySet
        }
        return defaultTrainingWeekdays(p.trainingDaysPerWeek)
    }

    static func defaultTrainingWeekdays(_ n: Int) -> Set<Int> {
        switch n {
        case ...0: return []
        case 1: return [2]
        case 2: return [0, 3]
        case 3: return [0, 2, 4]
        case 4: return [0, 1, 3, 4]
        case 5: return [0, 1, 2, 3, 4]
        case 6: return [0, 1, 2, 3, 4, 5]
        default: return Set(0..<7)
        }
    }

    static func inputs(for p: UserProfile, trainingWeekdays: Set<Int>? = nil) -> Inputs {
        let plan = CalorieCalculator.targetPlan(for: p)
        let floor = p.floorOverrideConfirmed ? CalorieCalculator.absoluteMinimum : CalorieCalculator.sexFloor(p.sex)
        let needsTraining = p.effectiveDietMode == .carbCycling
        return Inputs(sex: p.sex, weightKg: p.weightKg, maintenance: plan.baseline,
                      base: CalorieCalculator.standardTargets(for: p), floor: floor,
                      trainingWeekdays: trainingWeekdays ?? (needsTraining ? self.trainingWeekdays(for: p) : []),
                      loseFat: p.goal == .loseFat)
    }

    static func settings(for p: UserProfile) -> DietSettings {
        var s = p.dietSettings
        s.mode = p.effectiveDietMode
        return s
    }

    /// 某天的目标。碳循环时 training 为 nil 则按计划 + 当天是否记录了力量训练判断
    static func day(for p: UserProfile, on date: Date, training: Bool? = nil) -> Day {
        let s = settings(for: p)
        var t = training
        if s.mode == .carbCycling, t == nil, let ctx = p.modelContext {
            let start = date.startOfDay, end = date.endOfDay
            let logged = (try? ctx.fetch(FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.date >= start && $0.date < end }))) ?? []
            if logged.contains(where: { $0.category == .strength }) { t = true }
        }
        return day(s, inputs(for: p), date: date, training: t)
    }

    /// 记录饮食时是否在进食窗口外（只在限时进食模式下）
    static func isOutsideWindow(_ s: DietSettings, date: Date) -> Bool {
        s.mode == .timeRestricted && !s.window.contains(date)
    }
}

// MARK: - 安全检查

enum DietSafety {
    /// 每周减重速度的警告级别
    enum RateLevel: Int, Comparable {
        case ok, caution, danger
        static func < (a: RateLevel, b: RateLevel) -> Bool { a.rawValue < b.rawValue }
    }

    /// 减脂速度：> 1%/周 或 > 1 kg/周 → 注意；> 1.5%/周 或目标低于建议下限 → 警告
    static func rateLevel(rateKg: Double, weightKg: Double, belowFloor: Bool = false) -> RateLevel {
        let pct = weightKg > 0 ? rateKg / weightKg * 100 : 0
        if pct > WeightRateAdvice.lossDangerPct || belowFloor { return .danger }
        if pct > WeightRateAdvice.lossCautionPct || rateKg > WeightRateAdvice.lossCautionKg { return .caution }
        return .ok
    }

    /// 按速度算出的目标是否会低于建议下限（不考虑封顶）
    static func rateBelowFloor(_ p: UserProfile, rateKg: Double) -> Bool {
        guard p.goal == .loseFat || p.goal == .recomp else { return false }
        let baseline = WeightTrend.calibratedBaseline(formula: CalorieCalculator.dailyBaseline(p.body, activity: p.activity),
                                                      bmr: CalorieCalculator.bmr(p.body))
        return baseline - rateKg * CalorieCalculator.kcalPerKgPerDay < CalorieCalculator.sexFloor(p.sex)
    }

    /// 保存这个速度是否需要二次确认（之前确认过同样或更快的速度则不再询问）
    static func needsRateConfirmation(level: RateLevel, rateKg: Double, confirmedKg: Double) -> Bool {
        level != .ok && rateKg > confirmedKg + 0.0001
    }

    /// 近期每周体重下降占体重的百分比（取最近 28 天内首尾两次称重，至少相隔 7 天）
    static func weeklyLossPercent(_ weights: [(date: Date, kg: Double)], now: Date = .now, window: Int = 28) -> Double? {
        let since = now.addingTimeInterval(-Double(window) * 86400)
        let recent = weights.filter { $0.date >= since && $0.date <= now }.sorted { $0.date < $1.date }
        guard let first = recent.first, let last = recent.last, first.kg > 0 else { return nil }
        let days = last.date.timeIntervalSince(first.date) / 86400
        guard days >= 7 else { return nil }
        return (first.kg - last.kg) / first.kg * 100 / days * 7
    }

    /// 最近 window 天（不含今天）里，有记录且摄入低于下限的天数
    static func lowIntakeDays(_ foods: [(date: Date, kcal: Double)], floor: Double, now: Date = .now, window: Int = 14) -> Int {
        let cal = Calendar.current
        let end = cal.startOfDay(for: now)
        let start = end.adding(days: -window)
        var perDay: [Date: Double] = [:]
        for f in foods where f.date >= start && f.date < end { perDay[cal.startOfDay(for: f.date), default: 0] += f.kcal }
        return perDay.values.filter { $0 < floor }.count
    }

    /// 首页显示的安全提醒
    static func warnings(mode: DietMode, sex: Sex, weights: [(date: Date, kg: Double)],
                         foods: [(date: Date, kcal: Double)], now: Date = .now) -> [String] {
        var out: [String] = []
        if let pct = weeklyLossPercent(weights, now: now), pct > 1.5 {
            out.append(String(format: "最近体重每周下降约 %.1f%%，超过 1.5%%。下降过快会增加肌肉流失和胆结石的风险，建议适当增加摄入", pct)
                       + (mode == .vlcd ? "，并与医生沟通。" : "。"))
        }
        if mode != .vlcd {
            let floor = CalorieCalculator.sexFloor(sex)
            let n = lowIntakeDays(foods, floor: floor, now: now)
            // 5:2 / 隔日断食本来就有计划内的轻断食日（两周 4–7 天），门槛相应提高
            let limit = (mode == .fiveTwo || mode == .alternateDay) ? 10 : 7
            if n >= limit {
                out.append("最近两周有 \(n) 天摄入低于 \(Int(floor)) 千卡。长期吃得过少会掉肌肉、更容易反弹，建议回到目标附近。")
            }
        }
        return out
    }
}
