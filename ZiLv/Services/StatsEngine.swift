import Foundation

enum PeriodKind: String, CaseIterable, Identifiable {
    case day, week, month, year
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "日"
        case .week: return "周"
        case .month: return "月"
        case .year: return "年"
        }
    }
    var current: String {
        switch self {
        case .day: return "今天"
        case .week: return "本周"
        case .month: return "本月"
        case .year: return "今年"
        }
    }
    var next: String {
        switch self {
        case .day: return "明天"
        case .week: return "下周"
        case .month: return "下个月"
        case .year: return "接下来"
        }
    }
}

extension Calendar {
    /// 周一为一周第一天
    static let mondayFirst: Calendar = {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }()

    func interval(_ kind: PeriodKind, containing date: Date) -> DateInterval {
        switch kind {
        case .day: return DateInterval(start: date.startOfDay, end: date.endOfDay)
        case .week: return dateInterval(of: .weekOfYear, for: date)!
        case .month: return dateInterval(of: .month, for: date)!
        case .year: return dateInterval(of: .year, for: date)!
        }
    }

    func halfYear(containing date: Date) -> DateInterval {
        let year = dateInterval(of: .year, for: date)!
        let mid = self.date(byAdding: .month, value: 6, to: year.start)!
        return date < mid ? DateInterval(start: year.start, end: mid) : DateInterval(start: mid, end: year.end)
    }

    func days(in interval: DateInterval) -> [Date] {
        var out: [Date] = []
        var d = interval.start
        while d < interval.end {
            out.append(d)
            d = self.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }
}

struct DayData {
    var foods: [FoodEntry] = []
    var workouts: [WorkoutRecord] = []
    var intake = Nutrition()
    var burned: Double = 0
    var minutes: Double = 0
    var hasFood: Bool { !foods.isEmpty }
}

struct PeriodStats {
    var interval: DateInterval
    var elapsedDays = 0
    // 锻炼
    var trainingDays = 0
    var sessions = 0
    var strengthSessions = 0
    var minutes: Double = 0
    var burn: Double = 0
    var muscles: [Muscle: Double] = [:]
    var exerciseCounts: [String: Int] = [:]
    // 饮食
    var loggedDays = 0
    var intake = Nutrition()
    var onTargetDays = 0
    var overDays = 0
    var underDays = 0
    var proteinHitDays = 0
    var mealCalories: [MealType: Double] = [:]
    var foodCalories: [String: Double] = [:]
    // 体重
    var weightStart: Double?
    var weightEnd: Double?

    var avgIntake: Nutrition { loggedDays > 0 ? intake.scaled(1 / Double(loggedDays)) : Nutrition() }
    var trainingPerWeek: Double { elapsedDays > 0 ? Double(trainingDays) / Double(elapsedDays) * 7 : 0 }
    var avgDailyBurn: Double { elapsedDays > 0 ? burn / Double(elapsedDays) : 0 }
    var avgDailyMinutes: Double { elapsedDays > 0 ? minutes / Double(elapsedDays) : 0 }
    var onTargetRate: Double { loggedDays > 0 ? Double(onTargetDays) / Double(loggedDays) : 0 }
    var proteinRate: Double { loggedDays > 0 ? Double(proteinHitDays) / Double(loggedDays) : 0 }
    var logRate: Double { elapsedDays > 0 ? Double(loggedDays) / Double(elapsedDays) : 0 }
    var weightChange: Double? {
        guard let s = weightStart, let e = weightEnd else { return nil }
        return e - s
    }
    var topFoods: [(name: String, kcal: Double)] {
        foodCalories.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) }
    }
}

/// 汇总所有记录，按天建索引，供日历各视图快速查询
struct StatsEngine {
    let profile: UserProfile
    let targets: MacroTargets
    let exerciseGoal: Double
    private var byDay: [Date: DayData] = [:]
    private let weights: [WeightRecord]
    /// 饮食模式：每天的目标可能不同（5:2 轻断食日、碳循环…）
    private let dietSettings: DietSettings
    private let dietInputs: DietPlanner.Inputs

    init(foods: [FoodEntry], workouts: [WorkoutRecord], weights: [WeightRecord],
         profile: UserProfile, exerciseGoal: Double) {
        self.profile = profile
        self.targets = CalorieCalculator.targets(for: profile)
        self.dietSettings = DietPlanner.settings(for: profile)
        self.dietInputs = DietPlanner.inputs(for: profile)
        self.exerciseGoal = max(exerciseGoal, 1)
        self.weights = weights.sorted { $0.date < $1.date }
        for f in foods {
            let k = f.date.startOfDay
            byDay[k, default: DayData()].foods.append(f)
            byDay[k]!.intake = byDay[k]!.intake + Nutrition(calories: f.calories, protein: f.protein, carbs: f.carbs, fat: f.fat)
        }
        for w in workouts {
            let k = w.date.startOfDay
            byDay[k, default: DayData()].workouts.append(w)
            byDay[k]!.burned += w.calories
            byDay[k]!.minutes += w.durationMinutes
        }
    }

    func day(_ date: Date) -> DayData { byDay[date.startOfDay] ?? DayData() }

    func exerciseProgress(_ date: Date) -> Double { day(date).burned / exerciseGoal }
    func dietProgress(_ date: Date) -> Double { day(date).intake.calories / max(dayTargets(date).calories, 1) }

    /// 某天按饮食模式的目标（当天记录了力量训练时，碳循环按训练日算）
    func dietDay(_ date: Date) -> DietPlanner.Day {
        let trained = day(date).workouts.contains { $0.category == .strength }
        return DietPlanner.day(dietSettings, dietInputs, date: date, training: trained ? true : nil)
    }
    /// 有按天变化的饮食模式时，日历显示当天类型
    var showsDietDayKinds: Bool { [.fiveTwo, .alternateDay, .carbCycling].contains(dietSettings.mode) }
    func dayTargets(_ date: Date) -> MacroTargets {
        dietSettings.mode == .standard ? targets : dietDay(date).targets
    }

    func stats(_ interval: DateInterval) -> PeriodStats {
        var s = PeriodStats(interval: interval)
        let cal = Calendar.mondayFirst
        let end = min(interval.end, Date.now.endOfDay)
        guard interval.start < end else { return s }
        let days = cal.days(in: DateInterval(start: interval.start, end: end))
        s.elapsedDays = days.count
        var muscleMaps: [[Muscle: Double]] = []

        for d in days {
            let data = day(d)
            if !data.workouts.isEmpty {
                s.trainingDays += 1
                s.sessions += data.workouts.count
                s.strengthSessions += data.workouts.filter { $0.category == .strength }.count
                s.minutes += data.minutes
                s.burn += data.burned
                for w in data.workouts {
                    muscleMaps.append(MuscleMap.muscles(for: w))
                    s.exerciseCounts[w.exerciseName, default: 0] += 1
                }
            }
            if data.hasFood {
                s.loggedDays += 1
                s.intake = s.intake + data.intake
                let t = dayTargets(d)
                let ratio = data.intake.calories / max(t.calories, 1)
                if ratio > 1.1 { s.overDays += 1 } else if ratio < 0.9 { s.underDays += 1 } else { s.onTargetDays += 1 }
                if data.intake.protein >= t.protein * 0.9 { s.proteinHitDays += 1 }
                for f in data.foods {
                    s.mealCalories[f.meal, default: 0] += f.calories
                    s.foodCalories[f.name, default: 0] += f.calories
                }
            }
        }
        s.muscles = MuscleMap.merge(muscleMaps)
        let inRange = weights.filter { $0.date >= interval.start && $0.date < end }
        s.weightStart = inRange.first?.weightKg
        s.weightEnd = inRange.last?.weightKg
        return s
    }
}

// MARK: - 对比

struct CompareRow: Identifiable {
    let id = UUID()
    var title: String
    var current: String
    var previous: String
    /// true = 进步，false = 退步，nil = 持平/无法比较
    var better: Bool?
}

enum Comparator {
    static func exercise(_ c: PeriodStats, _ p: PeriodStats) -> [CompareRow] {
        guard p.elapsedDays > 0 else { return [] }
        return [
            row("训练频率", String(format: "%.1f 天/周", c.trainingPerWeek), String(format: "%.1f 天/周", p.trainingPerWeek),
                c.trainingPerWeek, p.trainingPerWeek, higherIsBetter: true, tolerance: 0.3),
            row("日均运动时长", "\(Int(c.avgDailyMinutes)) 分钟", "\(Int(p.avgDailyMinutes)) 分钟",
                c.avgDailyMinutes, p.avgDailyMinutes, higherIsBetter: true, tolerance: 2),
            row("日均运动消耗", "\(Int(c.avgDailyBurn)) 千卡", "\(Int(p.avgDailyBurn)) 千卡",
                c.avgDailyBurn, p.avgDailyBurn, higherIsBetter: true, tolerance: 10),
            row("练到的肌群", "\(c.muscles.count) 个", "\(p.muscles.count) 个",
                Double(c.muscles.count), Double(p.muscles.count), higherIsBetter: true, tolerance: 0.5)
        ]
    }

    static func diet(_ c: PeriodStats, _ p: PeriodStats, targets: MacroTargets, goal: FitnessGoal) -> [CompareRow] {
        guard p.elapsedDays > 0 else { return [] }
        var rows: [CompareRow] = []
        if c.loggedDays > 0 && p.loggedDays > 0 {
            let cDev = abs(c.avgIntake.calories - targets.calories)
            let pDev = abs(p.avgIntake.calories - targets.calories)
            rows.append(CompareRow(title: "日均摄入", current: "\(Int(c.avgIntake.calories)) 千卡",
                                   previous: "\(Int(p.avgIntake.calories)) 千卡",
                                   better: abs(cDev - pDev) < 30 ? nil : cDev < pDev))
            rows.append(row("热量达标率", pct(c.onTargetRate), pct(p.onTargetRate), c.onTargetRate, p.onTargetRate,
                            higherIsBetter: true, tolerance: 0.05))
            rows.append(row("蛋白质达标率", pct(c.proteinRate), pct(p.proteinRate), c.proteinRate, p.proteinRate,
                            higherIsBetter: true, tolerance: 0.05))
        }
        rows.append(row("记录完整度", pct(c.logRate), pct(p.logRate), c.logRate, p.logRate, higherIsBetter: true, tolerance: 0.05))
        if let cw = c.weightChange, let pw = p.weightChange {
            let better: Bool?
            switch goal {
            case .loseFat, .recomp: better = abs(cw - pw) < 0.2 ? nil : cw < pw
            case .gainMuscle: better = abs(cw - pw) < 0.2 ? nil : cw > pw
            default: better = abs(abs(cw) - abs(pw)) < 0.2 ? nil : abs(cw) < abs(pw)
            }
            rows.append(CompareRow(title: "体重变化", current: signed(WeightUnit.body.fromKg(cw)) + " " + WeightUnit.body.symbol,
                                   previous: signed(WeightUnit.body.fromKg(pw)) + " " + WeightUnit.body.symbol, better: better))
        }
        return rows
    }

    static func verdict(_ rows: [CompareRow], label: String) -> String {
        let up = rows.filter { $0.better == true }.count
        let down = rows.filter { $0.better == false }.count
        if rows.isEmpty { return "暂无可对比的数据" }
        if up > down { return "相比\(label)有进步：\(up) 项变好，\(down) 项变差" }
        if down > up { return "相比\(label)有所退步：\(down) 项变差，\(up) 项变好" }
        return "与\(label)基本持平"
    }

    private static func row(_ title: String, _ cur: String, _ prev: String, _ c: Double, _ p: Double,
                            higherIsBetter: Bool, tolerance: Double) -> CompareRow {
        let better: Bool? = abs(c - p) <= tolerance ? nil : (higherIsBetter ? c > p : c < p)
        return CompareRow(title: title, current: cur, previous: prev, better: better)
    }

    static func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    static func signed(_ v: Double) -> String { (v > 0 ? "+" : "") + String(format: "%.1f", v) }
}

// MARK: - 饮食分析

struct Finding: Identifiable {
    enum Level { case over, under, ok, info }
    let id = UUID()
    var title: String
    var detail: String
    var level: Level
}

enum DietAnalyzer {
    /// 推荐的餐次热量占比（中国居民膳食指南：早 25-30%，午 30-40%，晚 30-35%，加餐适量）
    static let mealRange: [MealType: ClosedRange<Double>] = [
        .breakfast: 0.20...0.35, .lunch: 0.30...0.40, .dinner: 0.25...0.38, .snack: 0...0.12
    ]

    static func findings(_ s: PeriodStats, targets: MacroTargets) -> [Finding] {
        guard s.loggedDays > 0 else { return [] }
        let avg = s.avgIntake
        var out: [Finding] = []
        let items: [(String, Double, Double, String)] = [
            ("热量", avg.calories, targets.calories, "千卡"),
            ("蛋白质", avg.protein, targets.protein, "g"),
            ("碳水", avg.carbs, targets.carbs, "g"),
            ("脂肪", avg.fat, targets.fat, "g")
        ]
        for (name, v, t, unit) in items {
            let r = v / max(t, 1)
            let level: Finding.Level = r > 1.1 ? .over : (r < 0.9 ? .under : .ok)
            let word = level == .over ? "偏多" : (level == .under ? "偏少" : "合适")
            out.append(Finding(title: "\(name)\(word)",
                               detail: "日均 \(Int(v)) / 目标 \(Int(t)) \(unit)（\(Comparator.pct(r))）", level: level))
        }

        out += macroShareFindings(avg, standard: HealthStandard.current)

        let total = s.mealCalories.values.reduce(0, +)
        if total > 0, HealthStandard.current == .china {
            for meal in MealType.allCases {
                let share = (s.mealCalories[meal] ?? 0) / total
                guard let range = mealRange[meal], !range.contains(share) else { continue }
                let over = share > range.upperBound
                out.append(Finding(title: "\(meal.title)\(over ? "占比偏高" : "占比偏低")",
                                   detail: "占全天 \(Comparator.pct(share))，中国膳食指南建议 \(Comparator.pct(range.lowerBound))-\(Comparator.pct(range.upperBound))",
                                   level: over ? .over : .under))
            }
        }
        return out
    }

    /// 三大营养素供能比：中国居民膳食营养素参考摄入量（AMDR）、美国膳食指南（DGA 2020–2025）、
    /// 欧盟 EFSA 参考摄入范围（脂肪 20–35%、碳水 45–60%，2010；EFSA 没有蛋白质供能比范围，只有 0.83 g/kg 的 PRI）
    static let chinaAMDR: [(String, ClosedRange<Double>)] = [("蛋白质", 0.10...0.20), ("脂肪", 0.20...0.30), ("碳水", 0.50...0.65)]
    static let usAMDR: [(String, ClosedRange<Double>)] = [("蛋白质", 0.10...0.35), ("脂肪", 0.20...0.35), ("碳水", 0.45...0.65)]
    static let euRI: [(String, ClosedRange<Double>)] = [("脂肪", 0.20...0.35), ("碳水", 0.45...0.60)]

    static func macroShareFindings(_ avg: Nutrition, standard: HealthStandard) -> [Finding] {
        let energy = avg.protein * 4 + avg.carbs * 4 + avg.fat * 9
        guard energy > 0 else { return [] }
        let shares = ["蛋白质": avg.protein * 4 / energy, "脂肪": avg.fat * 9 / energy, "碳水": avg.carbs * 4 / energy]
        var out: [Finding] = []
        func check(_ label: String, _ ranges: [(String, ClosedRange<Double>)]) {
            for (name, range) in ranges {
                let v = shares[name] ?? 0
                guard !range.contains(v) else { continue }
                let high = v > range.upperBound
                out.append(Finding(title: "\(name)供能比\(high ? "偏高" : "偏低")（\(label)）",
                                   detail: "占总热量 \(Comparator.pct(v))，建议 \(Comparator.pct(range.lowerBound))-\(Comparator.pct(range.upperBound))",
                                   level: high ? .over : .under))
            }
        }
        switch standard {
        case .china: check("中国", chinaAMDR)
        case .fda: check("美国", usAMDR)
        case .eu: check("欧盟", euRI)
        }
        return out
    }

    static func suggestions(_ s: PeriodStats, targets: MacroTargets, goal: FitnessGoal, kind: PeriodKind) -> [String] {
        guard s.loggedDays > 0 else { return ["\(kind.next)开始记录每一餐，才能给出有针对性的建议。"] }
        let avg = s.avgIntake
        var out: [String] = []
        let kcalGap = avg.calories - targets.calories
        let perDay = kind == .day ? "" : "每天"

        if kcalGap > targets.calories * 0.1 {
            let rice = kcalGap / 116 * 100 / 150
            out.append("\(kind.next)\(perDay)少吃约 \(Int(kcalGap)) 千卡，大约相当于 \(rice.cleanStringOne) 碗米饭或 \(Int(kcalGap / 90)) 勺油。")
        } else if kcalGap < -targets.calories * 0.1 {
            if (goal == .loseFat || goal == .recomp) && avg.calories < targets.calories * 0.8 {
                out.append("摄入明显低于目标，长期过低易掉肌肉、代谢下降，\(kind.next)\(perDay)可增加约 \(Int(-kcalGap)) 千卡，优先加蛋白质和蔬菜。")
            } else if goal != .loseFat && goal != .recomp {
                out.append("\(kind.next)\(perDay)多吃约 \(Int(-kcalGap)) 千卡，例如加一份燕麦牛奶（约 250 千卡）或一个香蕉 + 一把坚果。")
            }
        }

        let pGap = targets.protein - avg.protein
        if pGap > targets.protein * 0.1 {
            out.append("蛋白质\(perDay)还差约 \(Int(pGap)) g：可加 \(Int(pGap / 0.225)) g 鸡胸肉，或 \(Int((pGap / 6.5).rounded(.up))) 个鸡蛋，或 \(Int((pGap / 22).rounded(.up))) 勺蛋白粉。")
        }
        let fGap = avg.fat - targets.fat
        if fGap > targets.fat * 0.1 {
            var tip = "脂肪偏多约 \(Int(fGap)) g，少用烹调油（约 \(Int((fGap / 10).rounded(.up))) 勺），少吃油炸、肥肉、坚果零食"
            if let fatty = s.topFoods.first(where: { name, _ in
                FoodDatabase.bestMatch(for: name).map { $0.fat * 9 / max($0.kcal, 1) > 0.5 } ?? false
            }) {
                tip += "；\(fatty.name) 是主要来源之一"
            }
            out.append(tip + "。")
        }
        let cGap = avg.carbs - targets.carbs
        if cGap > targets.carbs * 0.15 {
            out.append("碳水偏多约 \(Int(cGap)) g，主食可减少约 \(Int(cGap / 0.259)) g 米饭，或把精白米面换成杂粮、薯类；少喝含糖饮料。")
        } else if -cGap > targets.carbs * 0.15 && (goal == .endurance || goal == .gainMuscle) {
            out.append("碳水不足会影响训练表现，训练日前后各加一份主食（如一碗米饭或一个红薯）。")
        }

        let total = s.mealCalories.values.reduce(0, +)
        if total > 0 {
            let dinner = (s.mealCalories[.dinner] ?? 0) / total
            let breakfast = (s.mealCalories[.breakfast] ?? 0) / total
            let snack = (s.mealCalories[.snack] ?? 0) / total
            if dinner > 0.38 { out.append("晚餐占比 \(Comparator.pct(dinner)) 偏高，把一部分主食或肉挪到早餐、午餐，睡前 3 小时不再进食。") }
            if breakfast < 0.2 { out.append("早餐吃得太少（\(Comparator.pct(breakfast))），加一个鸡蛋 + 一杯牛奶/豆浆 + 一份全谷物，有助于控制午晚餐食欲。") }
            if snack > 0.12 { out.append("加餐/零食占 \(Comparator.pct(snack))，换成水果、无糖酸奶或一小把坚果。") }
        }
        let energy = avg.protein * 4 + avg.carbs * 4 + avg.fat * 9
        let std = HealthStandard.current
        if energy > 0, std != .china, avg.fat * 9 / energy > 0.35 {
            let who = std == .fda ? "美国膳食指南（DGA）" : "欧洲食品安全局（EFSA）的参考范围"
            let sat = std == .fda ? "饱和脂肪控制在总热量 10% 以内" : "饱和脂肪越少越好"
            out.append("按\(who)，脂肪供能应在 20–35%，目前 \(Comparator.pct(avg.fat * 9 / energy))；\(sat)，少吃油炸和加工肉。")
        }
        if kind != .day && s.logRate < 0.7 {
            out.append("只有 \(Comparator.pct(s.logRate)) 的天数有饮食记录，\(kind.next)尽量每天记录，结论会更准。")
        }
        if out.isEmpty { out.append("热量和三大营养素都在目标范围内，\(kind.next)保持这个节奏就好。") }
        return out
    }
}

enum ExerciseAnalyzer {
    static let majorGroups: [Muscle] = [.chest, .lats, .shoulders, .quads, .hamstrings, .glutes, .abs]
    static let suggestionFor: [Muscle: String] = [
        .chest: "卧推或俯卧撑", .lats: "高位下拉、划船或引体向上", .shoulders: "推举、侧平举",
        .quads: "深蹲、弓步蹲", .hamstrings: "罗马尼亚硬拉", .glutes: "臀桥、硬拉", .abs: "平板支撑、卷腹"
    ]

    static func suggestions(_ s: PeriodStats, profile: UserProfile, kind: PeriodKind) -> [String] {
        var out: [String] = []
        if kind == .day {
            if s.sessions == 0 { out.append("今天没有运动记录。哪怕快走 30 分钟也能多消耗约 \(Int(CalorieCalculator.exerciseCalories(met: 4.3, minutes: 30, body: profile.body))) 千卡。") }
            let trained = s.muscles.filter { $0.value >= 1 }.map(\.key)
            if !trained.isEmpty { out.append("今天主要练了\(trained.map(\.title).joined(separator: "、"))，这些肌群建议休息 48 小时再进行大强度训练。") }
            return out
        }
        let target = Double(profile.trainingDaysPerWeek)
        if s.trainingPerWeek + 0.5 < target {
            out.append("训练频率 \(String(format: "%.1f", s.trainingPerWeek)) 天/周，低于计划的 \(profile.trainingDaysPerWeek) 天；\(kind.next)先把训练时间固定在日程里。")
        } else if s.trainingDays > 0 {
            out.append("训练频率达到计划（\(String(format: "%.1f", s.trainingPerWeek)) 天/周），\(kind.next)可以尝试小幅增加重量或时长（5-10%）。")
        }
        let missing = majorGroups.filter { (s.muscles[$0] ?? 0) == 0 }
        if s.sessions > 0, !missing.isEmpty, kind != .year {
            let list = missing.prefix(3).map { "\($0.title)（\(suggestionFor[$0] ?? "")）" }
            out.append("\(kind.current)未练到：\(list.joined(separator: "、"))，\(kind.next)补上以保持平衡。")
        }
        if (profile.goal == .loseFat || profile.goal == .recomp) && s.strengthSessions == 0 && s.sessions > 0 {
            out.append("减脂期只做有氧容易流失肌肉，每周至少安排 2 次力量训练。")
        }
        if (profile.goal == .gainMuscle || profile.goal == .recomp) && s.strengthSessions < s.sessions / 2 {
            out.append("增肌目标下力量训练占比偏低，有氧控制在每周 2-3 次、每次 20-30 分钟。")
        }
        if s.avgDailyMinutes * 7 < 150 {
            out.append("每周运动约 \(Int(s.avgDailyMinutes * 7)) 分钟，低于 WHO 建议的 150 分钟中等强度活动。")
        }
        return out
    }
}

extension Double {
    var cleanStringOne: String { String(format: "%.1f", self) }
}
