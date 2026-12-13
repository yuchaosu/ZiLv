import Foundation

// MARK: - 滚动训练计划的设置与记录（都存在 WorkoutPlan 的 JSON 字段里，新字段一律 decodeIfPresent）

/// 计划的安排方式
enum SchedulingMode: String, Codable, CaseIterable, Identifiable {
    /// 滚动：下一次练循环里下一个没练的日子，与星期几无关
    case rolling
    /// 固定训练日 + 滚动内容：固定星期几训练，内容按循环轮换
    case fixedDays
    /// 按星期固定：每个星期几练固定内容（旧计划都是这种）
    case weekday

    var id: String { rawValue }
    var title: String {
        switch self {
        case .rolling: return "滚动"
        case .fixedDays: return "固定训练日 + 滚动内容"
        case .weekday: return "按星期固定"
        }
    }
    var detail: String {
        switch self {
        case .rolling: return "按循环依次练，练完一天才往下走；错过不会跳过内容，休息按每周预算浮动。"
        case .fixedDays: return "只在选定的星期几训练，每次练循环里的下一天；错过的训练日顺延到下一个训练日。"
        case .weekday: return "每个星期几练固定内容（传统周计划）。"
        }
    }
}

/// 附加项目：有氧 / HIIT / 柔韧
enum AddOnKind: String, Codable, CaseIterable, Identifiable {
    case cardio, hiit, mobility
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cardio: return "有氧"
        case .hiit: return "HIIT"
        case .mobility: return "柔韧"
        }
    }
    var symbol: String {
        switch self {
        case .cardio: return "figure.run"
        case .hiit: return "bolt.heart.fill"
        case .mobility: return "figure.flexibility"
        }
    }
    var dayKind: DayKind {
        switch self {
        case .cardio: return .cardio
        case .hiit: return .hiit
        case .mobility: return .mobility
        }
    }
}

enum AddOnFrequency: String, Codable, CaseIterable, Identifiable {
    case off, daily, everyNDays, perWeek
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "不安排"
        case .daily: return "每天"
        case .everyNDays: return "隔 N 天"
        case .perWeek: return "每周 N 次"
        }
    }
}

enum AddOnPlacement: String, Codable, CaseIterable, Identifiable {
    case afterStrength, separateDay, restDayLow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .afterStrength: return "力量后"
        case .separateDay: return "单独一天"
        case .restDayLow: return "休息日低强度"
        }
    }
}

/// 一个附加项目的安排
struct AddOnRule: Codable, Hashable {
    var kind: AddOnKind
    var frequency: AddOnFrequency = .off
    /// 隔 n 天 / 每周 n 次
    var n: Int = 1
    var placement: AddOnPlacement = .afterStrength
    /// 用哪个动作（空 = 按类型默认）。只有柔韧用；有氧 / HIIT 不预设项目，旧数据里存的忽略（字段保留以便兼容）
    var exerciseName: String = ""
    /// 用户自己定的时长（分钟）；没填 = nil，不替用户估
    var minutes: Int? = nil

    init(kind: AddOnKind, frequency: AddOnFrequency = .off, n: Int = 1, placement: AddOnPlacement = .afterStrength,
         exerciseName: String = "", minutes: Int? = nil) {
        self.kind = kind; self.frequency = frequency; self.n = n; self.placement = placement
        self.exerciseName = exerciseName; self.minutes = minutes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(AddOnKind.self, forKey: .kind) ?? .cardio
        frequency = (try? c.decodeIfPresent(AddOnFrequency.self, forKey: .frequency)) ?? .off
        n = try c.decodeIfPresent(Int.self, forKey: .n) ?? 1
        placement = (try? c.decodeIfPresent(AddOnPlacement.self, forKey: .placement)) ?? .afterStrength
        exerciseName = try c.decodeIfPresent(String.self, forKey: .exerciseName) ?? ""
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
    }

    var isOn: Bool { frequency != .off }

    /// 「隔 1 天 · 力量后」
    var summary: String {
        let f: String
        switch frequency {
        case .off: return "不安排"
        case .daily: f = "每天"
        case .everyNDays: f = "隔 \(n) 天"
        case .perWeek: f = "每周 \(n) 次"
        }
        return f + " · " + placement.title
    }

    /// 计划里显示的动作：有氧 / HIIT 不预设具体项目（每次开始时选），只写「有氧」「HIIT」；柔韧默认拉伸
    var effectiveExerciseName: String {
        if CardioPick.applies(kind) { return CardioPick.title(kind) }
        return exerciseName.isEmpty ? "拉伸" : exerciseName
    }
}

/// 出行（日期都按当天 0 点存）
struct TravelRange: Codable, Hashable, Identifiable {
    var id = UUID()
    var start: Date
    var end: Date
    var note: String = ""

    func contains(_ day: Date, calendar: Calendar) -> Bool {
        let d = calendar.startOfDay(for: day)
        return d >= calendar.startOfDay(for: start) && d <= calendar.startOfDay(for: end)
    }

    /// 开始日改到结束日之后时，结束日跟着挪到开始日（否则这段出行一天都不算）
    var normalized: TravelRange {
        var r = self
        if r.end < r.start { r.end = r.start }
        return r
    }
}

/// 滚动计划的设置
struct RollingSettings: Codable, Hashable {
    var mode: SchedulingMode = .weekday
    /// 每周休息预算（0–3 天）
    var restBudget: Int = 1
    /// 默认休息日（0 = 周一 … 6 = 周日）
    var restWeekdays: [Int] = [6]
    /// 固定训练日模式下的训练日
    var trainingWeekdays: [Int] = [0, 2, 4]
    var cardio = AddOnRule(kind: .cardio, placement: .separateDay)
    var hiit = AddOnRule(kind: .hiit)
    var mobility = AddOnRule(kind: .mobility)
    /// 每几周安排一次减量周（训练量 60%）；0 = 关
    var deloadEveryWeeks: Int = 0
    var travel: [TravelRange] = []
    /// 循环从哪天开始算（nil = 计划创建日）
    var cycleStart: Date? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decodeIfPresent(SchedulingMode.self, forKey: .mode)) ?? .weekday
        restBudget = try c.decodeIfPresent(Int.self, forKey: .restBudget) ?? 1
        restWeekdays = try c.decodeIfPresent([Int].self, forKey: .restWeekdays) ?? [6]
        trainingWeekdays = try c.decodeIfPresent([Int].self, forKey: .trainingWeekdays) ?? [0, 2, 4]
        cardio = try c.decodeIfPresent(AddOnRule.self, forKey: .cardio) ?? AddOnRule(kind: .cardio, placement: .separateDay)
        hiit = try c.decodeIfPresent(AddOnRule.self, forKey: .hiit) ?? AddOnRule(kind: .hiit)
        mobility = try c.decodeIfPresent(AddOnRule.self, forKey: .mobility) ?? AddOnRule(kind: .mobility)
        deloadEveryWeeks = try c.decodeIfPresent(Int.self, forKey: .deloadEveryWeeks) ?? 0
        travel = try c.decodeIfPresent([TravelRange].self, forKey: .travel) ?? []
        cycleStart = try c.decodeIfPresent(Date.self, forKey: .cycleStart)
    }

    var addOns: [AddOnRule] { [cardio, hiit, mobility] }

    func rule(_ k: AddOnKind) -> AddOnRule {
        switch k {
        case .cardio: return cardio
        case .hiit: return hiit
        case .mobility: return mobility
        }
    }

    /// 休息预算对应的默认休息日：1 天 = 周日；2 天 = 周三、周日；3 天 = 周二、周四、周日
    static func defaultRestWeekdays(_ n: Int) -> [Int] {
        switch n {
        case ...0: return []
        case 1: return [6]
        case 2: return [2, 6]
        default: return [1, 3, 6]
        }
    }

    /// 新建滚动计划的默认值
    static func rollingDefault(restBudget: Int = 1) -> RollingSettings {
        var s = RollingSettings()
        s.mode = .rolling
        s.restBudget = max(0, min(3, restBudget))
        s.restWeekdays = defaultRestWeekdays(s.restBudget)
        return s
    }
}

/// 滚动计划的一条记录
struct CycleEvent: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        /// 完成循环里的某一天（推进循环）
        case completed
        /// 明确跳过循环里的某一天
        case skipped
        /// 今天休息（占用本周休息预算）
        case rest
        /// 练了别的，不算循环里的日子（不推进）
        case extra
        /// 今天只做有氧（不推进）
        case cardioOnly
        /// 这天出行（补记过去的日子用；循环暂停，不占预算）
        case travel
        /// 做了附加项目（addOn 指明哪种），只用于算「隔 N 天」等间隔，不影响循环
        case addOn
        /// 从这天起，循环从 dayID 这一天继续（「从第 N 天继续」/ 接入现在的进度），不虚构训练
        case anchor
    }
    var id = UUID()
    var kind: Kind
    var date: Date
    var dayID: UUID? = nil
    var note: String? = nil
    var addOn: AddOnKind? = nil
}

/// 解码时跳过认不出的记录（以后新增的种类不会让整份记录读不出来）
private struct LossyCycleEvent: Decodable {
    let value: CycleEvent?
    init(from decoder: Decoder) throws { value = try? CycleEvent(from: decoder) }
}

extension WorkoutPlan {
    var rollingSettings: RollingSettings {
        get { scheduleData.flatMap { try? JSONDecoder().decode(RollingSettings.self, from: $0) } ?? RollingSettings() }
        set { scheduleData = try? JSONEncoder().encode(newValue) }
    }

    var cycleEvents: [CycleEvent] {
        get {
            cycleLogData.flatMap { try? JSONDecoder().decode([LossyCycleEvent].self, from: $0) }?.compactMap(\.value) ?? []
        }
        set { cycleLogData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var isRolling: Bool { rollingSettings.mode != .weekday }

    /// 循环里的日子（按顺序；滚动模式下 weekdayIndex 存的是在循环里的位置）
    var cycleDays: [PlanDay] {
        days.filter { !$0.isRest }.sorted { $0.weekdayIndex < $1.weekdayIndex }
    }
}
