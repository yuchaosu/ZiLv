import Foundation
import SwiftData

@Model
final class UserProfile {
    var name: String
    var sexRaw: String
    var birthDate: Date
    var heightCm: Double
    var weightKg: Double
    var targetWeightKg: Double
    var goalRaw: String
    var activityRaw: String
    var experienceRaw: String
    var trainingDaysPerWeek: Int
    var minutesPerSession: Int
    var hasGymAccess: Bool
    /// 用户手动覆盖的每日摄入目标（0 表示使用自动计算）
    var customCalorieTarget: Double
    /// 最近一次体脂率（%），来自体脂秤；-1 表示未知
    var bodyFatPercent: Double = -1
    /// 每周体重变化速度（kg/周，减脂 / 减脂增肌为减重，增肌为增重）
    var weeklyRateKg: Double = 0.5

    // MARK: 饮食模式（减脂目的下可选；新字段都有默认值，旧数据轻量迁移后 = 普通限能量）
    /// DietMode.rawValue
    var dietModeRaw: String = "standard"
    /// 高蛋白开关（可与任何模式组合）
    var dietHighProtein: Bool = false
    /// 高蛋白时每公斤体重的蛋白质（1.6–2.2 g/kg）
    var dietProteinPerKg: Double = 1.8
    /// 限时进食方案 FastingSchedule.rawValue
    var fastingScheduleRaw: String = "16:8"
    /// 进食窗口开始时间（从 0 点起的分钟数）
    var eatingWindowStartMin: Int = 720
    /// 进食窗口开始 / 结束时提醒
    var fastingNotify: Bool = false
    /// 5:2 的轻断食日（0 = 周一 … 6 = 周日）
    var lowDayWeekdays: [Int] = [0, 3]
    /// 隔日断食的起始日（这一天是轻断食日）
    var adfStartDate: Date? = nil
    /// 轻断食日热量：按性别固定（女 500 / 男 600）或维持量的 25%
    var lowDayByMaintenance: Bool = false
    /// 低碳水每日碳水上限（g）
    var lowCarbLimitG: Double = 100
    /// 生酮每日净碳水上限（g，20–50）
    var ketoCarbLimitG: Double = 30
    /// 代餐：保存的代餐食品（MealReplacement JSON）与每天替代几餐
    var mealReplacementData: Data? = nil
    var mealReplacementCount: Int = 1
    /// 液断 / 极低热量：每日热量、开始日期、计划周数（最多 12 周）
    var vlcdKcal: Double = 800
    var vlcdStartDate: Date? = nil
    var vlcdPlannedWeeks: Int = 8
    /// 液断结束后复食指导显示到这一天
    var vlcdRefeedUntil: Date? = nil
    /// 断食类模式的禁忌情况自查做过了
    var fastingPrecheckDone: Bool = false
    /// 用户确认过低于建议下限（女 1200 / 男 1500 千卡）的每日目标
    var floorOverrideConfirmed: Bool = false
    /// 用户确认过的最快减重速度（kg/周）；提高速度后需要重新确认
    var rateConfirmedKg: Double = 0
    /// 饮食模式推荐问卷的回答（DietQuiz JSON）
    var dietQuizData: Data? = nil

    init(name: String = "我",
         sex: Sex = .male,
         birthDate: Date = Calendar.current.date(byAdding: .year, value: -28, to: .now)!,
         heightCm: Double = 170,
         weightKg: Double = 65,
         targetWeightKg: Double = 62,
         goal: FitnessGoal = .loseFat,
         activity: ActivityLevel = .sedentary,
         experience: ExperienceLevel = .beginner,
         trainingDaysPerWeek: Int = 3,
         minutesPerSession: Int = 45,
         hasGymAccess: Bool = true) {
        self.name = name
        self.sexRaw = sex.rawValue
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.targetWeightKg = targetWeightKg
        self.goalRaw = goal.rawValue
        self.activityRaw = activity.rawValue
        self.experienceRaw = experience.rawValue
        self.trainingDaysPerWeek = trainingDaysPerWeek
        self.minutesPerSession = minutesPerSession
        self.hasGymAccess = hasGymAccess
        self.customCalorieTarget = 0
    }

    var sex: Sex {
        get { Sex(rawValue: sexRaw) ?? .male }
        set { sexRaw = newValue.rawValue }
    }
    var goal: FitnessGoal {
        get { FitnessGoal(rawValue: goalRaw) ?? .keepFit }
        set { goalRaw = newValue.rawValue }
    }
    var activity: ActivityLevel {
        get { ActivityLevel(rawValue: activityRaw) ?? .sedentary }
        set { activityRaw = newValue.rawValue }
    }
    var experience: ExperienceLevel {
        get { ExperienceLevel(rawValue: experienceRaw) ?? .beginner }
        set { experienceRaw = newValue.rawValue }
    }
    var age: Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30
    }
    var body: BodyMetrics {
        BodyMetrics(sex: sex, age: age, heightCm: heightCm, weightKg: weightKg)
    }
}

@Model
final class FoodEntry {
    var date: Date
    var mealRaw: String
    var name: String
    var grams: Double
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var sourceRaw: String
    var note: String
    /// 写入"健康"后对应样本的 UUID，删除时一并从"健康"移除
    var healthSampleIDs: [String]
    /// 食材明细（规则化），可编辑；旧记录为空
    var ingredientsData: Data? = nil
    /// 来自某一锅菜时，吃了几份
    var portion: Double = 0
    var batch: RecipeBatch? = nil
    /// 详情页选的计量方式（EntryAmountMode.rawValue）；空 = 旧记录，按单位推断
    var amountModeRaw: String = ""
    /// 菜：1 份的克数（第一次改份量时记下）；0 = 还没设，按当前份量算 1 份
    var servingGrams: Double = 0
    /// 手动输入（没有食材明细）：记了几份；0 = 旧记录，按 1 份
    var servingCount: Double = 0

    init(date: Date = .now, meal: MealType, name: String, grams: Double,
         calories: Double, protein: Double, carbs: Double, fat: Double,
         source: FoodSource, note: String = "") {
        self.date = date
        self.mealRaw = meal.rawValue
        self.name = name
        self.grams = grams
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.sourceRaw = source.rawValue
        self.note = note
        self.healthSampleIDs = []
    }

    var meal: MealType {
        get { MealType(rawValue: mealRaw) ?? .snack }
        set { mealRaw = newValue.rawValue }
    }
    var source: FoodSource { FoodSource(rawValue: sourceRaw) ?? .manual }

    var ingredients: [Ingredient] {
        get { Ingredient.decode(ingredientsData) }
        set {
            ingredientsData = Ingredient.encode(newValue)
            let n = newValue.totalNutrition
            grams = newValue.totalGrams
            calories = n.calories; protein = n.protein; carbs = n.carbs; fat = n.fat
        }
    }

    /// 记一样食物：没填数量时不记录（nil）
    static func logging(_ i: Ingredient, date: Date, meal: MealType) -> FoodEntry? {
        guard i.hasAmount else { return nil }
        return FoodEntry(date: date, meal: meal, name: i.displayName, ingredients: [i], source: .database)
    }

    /// 由食材明细创建一条饮食记录
    convenience init(date: Date, meal: MealType, name: String, ingredients: [Ingredient],
                     source: FoodSource, note: String = "") {
        let n = ingredients.totalNutrition
        self.init(date: date, meal: meal, name: name, grams: ingredients.totalGrams, calories: n.calories,
                  protein: n.protein, carbs: n.carbs, fat: n.fat, source: source, note: note)
        self.ingredientsData = Ingredient.encode(ingredients)
    }
}

@Model
final class WorkoutRecord {
    var date: Date
    var exerciseName: String
    var categoryRaw: String
    var durationMinutes: Double
    var met: Double
    var calories: Double
    var sets: Int
    var reps: Int
    var weightKg: Double
    var distanceKm: Double
    var note: String
    /// 从"健康"导入的体能训练 UUID，或本 App 写入"健康"后的 UUID
    var healthWorkoutID: String?
    var importedFromHealth: Bool
    /// 自定义动作的目标肌群（Muscle.rawValue）；内置动作为空，按动作名查表
    var musclesRaw: [String] = []
    /// 用户手动改过消耗时为 true，之后编辑时长等不再自动重算
    var caloriesEdited: Bool = false
    /// 用户在记录里点了「记为有氧」（多用于从「健康」导入的、分类不是有氧的训练）：
    /// 计入有氧日，但仍要满足有氧日的单次时长标准（见 RollingPlanner.addOnDates）
    var countsAsCardio: Bool = false
    /// 由一次训练（WorkoutSession）生成时，对应会话的 uid
    var sessionUID: String? = nil
    /// 户外模式记录的轨迹（[GeoPoint] JSON）
    var trackData: Data? = nil
    /// 户外：累计爬升 / 下降（米）
    var ascentM: Double = 0
    var descentM: Double = 0
    /// 户外：按哪条路线走的
    var routeName: String? = nil
    /// 重量的输入原值（数值 + 单位）；weightKg 为它的精确公斤。旧数据没有 = nil，按公斤换算显示
    var weightEntryValue: Double? = nil
    var weightEntryUnitRaw: String? = nil
    /// 心率区间汇总（HeartRateZoneSummary JSON，见 HeartRateAnalysis）；旧数据没有 = nil
    var heartRateZoneData: Data? = nil
    /// 室内 / 户外（跑步、快走、骑行等有区分；没有区分或旧数据 = nil）
    var indoor: Bool? = nil
    /// 有氧的变体（「室内」「户外」「越野」；没有 = nil）
    var variant: String? = nil
    /// 距离来源（DistanceSource.rawValue：GPS / 手表估算 / 手动填写 / 来自健康；旧数据或没有距离 = nil）
    var distanceSourceRaw: String? = nil

    var distanceSource: DistanceSource? {
        get { distanceSourceRaw.flatMap(DistanceSource.init(rawValue:)) }
        set { distanceSourceRaw = newValue?.rawValue }
    }

    /// 显示名：按变体区分室内 / 户外（「跑步 · 室内」「跑步 · 户外」）
    var displayName: String { genericNameReplacement ?? LocationNaming.displayName(exerciseName, variant: variant, indoor: indoor) }

    /// 距离文字（带「估算」等来源；没有距离 = nil）
    var distanceText: String? {
        guard distanceKm > 0 else { return nil }
        let tag = distanceSource == .estimated || distanceSource == .health ? distanceSource?.label.map { "（\($0)）" } : nil
        return String(format: "%.2f km", distanceKm) + (tag ?? "")
    }

    var weightEntry: WeightAmount? {
        get { WeightEntryStorage.get(weightEntryValue, weightEntryUnitRaw, kg: weightKg) }
        set { (weightEntryValue, weightEntryUnitRaw) = WeightEntryStorage.set(newValue) }
    }

    var track: [GeoPoint] {
        get { trackData.flatMap { try? JSONDecoder().decode([GeoPoint].self, from: $0) } ?? [] }
        set { trackData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    init(date: Date = .now, exerciseName: String, category: ExerciseCategory,
         durationMinutes: Double, met: Double, calories: Double,
         sets: Int = 0, reps: Int = 0, weightKg: Double = 0, distanceKm: Double = 0,
         note: String = "", healthWorkoutID: String? = nil, importedFromHealth: Bool = false) {
        self.date = date
        self.exerciseName = exerciseName
        self.categoryRaw = category.rawValue
        self.durationMinutes = durationMinutes
        self.met = met
        self.calories = calories
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.distanceKm = distanceKm
        self.note = note
        self.healthWorkoutID = healthWorkoutID
        self.importedFromHealth = importedFromHealth
    }

    var category: ExerciseCategory { ExerciseCategory(rawValue: categoryRaw) ?? .cardio }
    /// 算有氧（有氧日用）：分类是有氧（含旧数据里的球类），或用户点了「记为有氧」
    var isAerobic: Bool { category.isAerobic || countsAsCardio }
}

@Model
final class WeightRecord {
    var date: Date
    var weightKg: Double
    var healthSampleID: String?
    /// 体脂率（%），体脂秤经「健康」同步时有，-1 表示无
    var bodyFatPercent: Double = -1
    /// 去脂体重（kg），-1 表示无
    var leanMassKg: Double = -1
    /// 来源（如 RENPHO Health）；本 App 手动记录为空
    var sourceName: String = ""
    /// 从「健康」导入：删除时不删除「健康」中的原始数据
    var importedFromHealth: Bool = false
    /// 体重的输入原值（数值 + 单位）；weightKg 为它的精确公斤。旧数据、从「健康」导入的没有 = nil，按公斤换算显示
    var enteredValue: Double? = nil
    var enteredUnitRaw: String? = nil

    var entry: WeightAmount? {
        get { WeightEntryStorage.get(enteredValue, enteredUnitRaw, kg: weightKg) }
        set { (enteredValue, enteredUnitRaw) = WeightEntryStorage.set(newValue) }
    }

    init(date: Date = .now, weightKg: Double) {
        self.date = date
        self.weightKg = weightKg
    }

    /// 按输入的数值 + 单位记录（公斤精确换算）
    convenience init(date: Date = .now, entered a: WeightAmount) {
        self.init(date: date, weightKg: a.kg)
        entry = a
    }

    /// 按体重单位显示："72.5 kg" / "160 lb"（单位相同用输入原值）
    var text: String { WeightUnit.body.text(weightKg, entry: entry) }
}

@Model
final class WorkoutPlan {
    var createdAt: Date
    var goalRaw: String
    var title: String
    var summary: String
    var daysData: Data
    /// 已完成训练的日期（yyyy-MM-dd）
    var completedDays: [String]
    var isActive: Bool
    /// 安排方式、休息预算、有氧附加、出行等（RollingSettings JSON）；旧计划没有 = 按星期固定
    var scheduleData: Data? = nil
    /// 滚动计划的记录：完成 / 跳过 / 休息 / 额外训练（[CycleEvent] JSON）
    var cycleLogData: Data? = nil

    init(goal: FitnessGoal, title: String, summary: String, days: [PlanDay]) {
        self.createdAt = .now
        self.goalRaw = goal.rawValue
        self.title = title
        self.summary = summary
        self.daysData = (try? JSONEncoder().encode(days)) ?? Data()
        self.completedDays = []
        self.isActive = true
    }

    var goal: FitnessGoal { FitnessGoal(rawValue: goalRaw) ?? .keepFit }

    var days: [PlanDay] {
        get { (try? JSONDecoder().decode([PlanDay].self, from: daysData)) ?? [] }
        set { daysData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    /// 某天按计划练什么。按星期固定：看星期几；滚动计划：今天 / 未来 7 天看排程，其他日子返回 nil
    func day(for date: Date) -> PlanDay? {
        if rollingSettings.mode != .weekday { return rollingDay(for: date) }
        let idx = Weekday.index(of: date)
        return days.first { $0.weekdayIndex == idx }
    }

    func isCompleted(_ date: Date) -> Bool {
        completedDays.contains(DayKey.string(from: date))
    }
}

/// 训练日类型
enum DayKind: String, Codable, CaseIterable, Identifiable {
    case strength, cardio, rest, hiit, mobility
    var id: String { rawValue }
    var title: String {
        switch self {
        case .strength: return "力量日"
        case .cardio: return "有氧日"
        case .rest: return "休息日"
        case .hiit: return "HIIT 日"
        case .mobility: return "柔韧日"
        }
    }
    var shortTitle: String {
        switch self {
        case .strength: return "力量"
        case .cardio: return "有氧"
        case .rest: return "休息"
        case .hiit: return "HIIT"
        case .mobility: return "柔韧"
        }
    }
    var symbol: String {
        switch self {
        case .strength: return "dumbbell.fill"
        case .cardio: return "figure.run"
        case .rest: return "bed.double.fill"
        case .hiit: return "bolt.heart.fill"
        case .mobility: return "figure.flexibility"
        }
    }
    /// 循环里可以用的类型（休息由每周休息预算决定，不放进循环）
    static let cycleKinds: [DayKind] = [.strength, .cardio, .hiit, .mobility]
}

struct PlanDay: Codable, Identifiable, Hashable {
    var id = UUID()
    /// 0 = 周一 … 6 = 周日
    var weekdayIndex: Int
    var title: String
    var focus: String
    var isRest: Bool
    var exercises: [PlanExercise]
    /// 用户选择的类型；旧数据没有这个字段时按动作推断
    var kindRaw: String? = nil

    /// 力量日 / 有氧日 / 休息日：休息日以 isRest 为准；未指定时有力量动作算力量日，只有有氧等动作算有氧日
    var kind: DayKind {
        get {
            if isRest { return .rest }
            if let k = kindRaw.flatMap(DayKind.init(rawValue:)), k != .rest { return k }
            if exercises.isEmpty || exercises.contains(where: { $0.category == .strength }) { return .strength }
            return .cardio
        }
        set {
            kindRaw = newValue.rawValue
            isRest = newValue == .rest
        }
    }
}

struct PlanExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var categoryRaw: String
    var met: Double
    var sets: Int
    var reps: String
    var durationMinutes: Double
    var restSeconds: Int
    var tip: String
    /// 训练方式（旧数据没有 = 常规组）
    var schemeRaw: String? = nil
    /// 旧版单侧模式覆盖（nil = 按动作库默认）。新数据写 sideModeRaw；true 迁移为「逐边」
    var unilateralRaw: Bool? = nil
    /// 左右记录方式覆盖（SideMode 原始值；nil = 按旧开关，再按动作库默认 / 按动作记住的）。旧数据没有这个键
    var sideModeRaw: String? = nil
    /// 变体（nil = 标准；旧数据没有这个键）
    var variant: String? = nil
    /// 从动作组加入的：动作组 id、这一次加入的「块」id（同一天加两次同一个组是两块）、加入时的组名。
    /// 普通动作都是 nil；旧数据没有这些键
    var groupID: UUID? = nil
    var groupBlock: UUID? = nil
    var groupName: String? = nil
    /// 计划重量（公斤；nil = 没填）。只对「重量 × 次数」的力量动作有意义；旧数据没有这个键
    var weightKg: Double? = nil
    /// 计划重量的输入原值（数值 + 单位）；weightKg 为它的精确公斤。旧数据没有 = nil，按公斤换算显示
    var weightEntry: WeightAmount? = nil
    /// 滚动计划附加的有氧 / HIIT：不预设具体项目，开始前选（见 CardioPick）。普通动作和旧数据都是 nil
    var addOnPick: AddOnKind? = nil
    /// 逐组安排（每组类型、重量、次数 / 时长）。nil = 旧数据：按 sets / reps / weightKg 换算（见 plannedSets）。
    /// 设了它时 sets、reps、weightKg 同步写成对应的旧格式，旧版本仍能读
    var setPlans: [PlannedSet]? = nil

    var category: ExerciseCategory { ExerciseCategory(rawValue: categoryRaw) ?? .strength }
    /// 实际的变体：选过的；没选过看名字本身是不是变体全名
    var effectiveVariant: String? { variant ?? ExerciseLibrary.impliedVariant(name) }
    /// 显示名，如「坐姿划船 · V把」
    var displayName: String { ExerciseRef.display(ExerciseLibrary.canonicalName(name), effectiveVariant) }
    /// 左右记录方式：计划里单独设的 → 旧版单侧开关 → 按动作记住的 / 动作库默认
    var sideMode: SideMode {
        get {
            sideModeRaw.flatMap(SideMode.init(rawValue:)) ?? SideMode.legacy(unilateralRaw)
                ?? ExerciseLibrary.named(name)?.sideMode(variant: effectiveVariant)
                ?? SideMode.infer(name: name, variant: variant, equipment: nil)
        }
        set { sideModeRaw = newValue.rawValue; unilateralRaw = newValue.legacyUnilateral }
    }
    /// 在计划 / 动作组里改方式：同时按动作记住
    mutating func changeSideMode(_ m: SideMode) {
        sideMode = m
        SideModePrefs.set(m, for: name, variant: effectiveVariant)
    }
    /// 是否左右分开记录次数（交替、逐边）
    var isUnilateral: Bool { sideMode.recordsSides }
    var scheme: TrainingScheme {
        get { schemeRaw.flatMap(TrainingScheme.init) ?? .straight }
        set { schemeRaw = newValue == .straight ? nil : newValue.rawValue }
    }
    /// 这个动作用不用重量：按组的「重量 × 次数」动作（自重、计时、有氧不用）
    var usesWeight: Bool { sets > 0 && Self.weightApplies(name) }
    static func weightApplies(_ name: String) -> Bool { ExerciseLibrary.named(name)?.recordType == .weightReps }
    /// 实际生效的计划重量（不用重量的动作、没填或 0 都是 nil）
    var plannedWeightKg: Double? {
        guard usesWeight, let w = weightKg, w > 0 else { return nil }
        return w
    }
    /// 实际生效的计划重量的输入原值（与 weightKg 对不上时为 nil）
    var plannedWeightEntry: WeightAmount? {
        plannedWeightKg.flatMap { WeightAmount.valid(weightEntry, for: $0) }
    }
    /// 设置计划重量（公斤 + 输入原值）；nil / 0 = 没填。有逐组表时同时改正式组 / 力竭组的重量
    mutating func setPlannedWeight(kg: Double?, entry: WeightAmount?) {
        setLegacyWeight(kg: kg, entry: entry)
        guard var list = setPlans else { return }
        for i in list.indices where list[i].kind == .working || list[i].kind == .failure {
            list[i].setWeight(kg: kg, entry: entry)
        }
        setPlans = list
    }
    /// 只写旧字段 weightKg / weightEntry
    private mutating func setLegacyWeight(kg: Double?, entry: WeightAmount?) {
        guard let kg, kg > 0 else { weightKg = nil; weightEntry = nil; return }
        weightKg = kg
        weightEntry = WeightAmount.valid(entry, for: kg)
    }
    /// 计划重量的显示单位（按动作 → 器械 → 训练单位）
    var weightUnit: WeightUnit { WeightUnit.forExercise(name) }
    /// 每组记录什么（按动作库；找不到按「重量 × 次数」）
    var setRecordType: WatchRecordType {
        ExerciseLibrary.named(name).flatMap { WatchRecordType(rawValue: $0.recordType.rawValue) } ?? .weightReps
    }
    /// 逐组安排：设过的原样；旧数据按「组数 × 每组文字」换算（范围取中间值向下取整，重量用原来的计划重量）
    var plannedSets: [PlannedSet] {
        guard sets > 0 else { return [] }   // 按时长的动作
        if let setPlans, let last = setPlans.last {
            // 只改了旧字段「组数」的代码（旧版本、旧逻辑）：多的去掉，少的按最后一组补
            return setPlans.count >= sets ? Array(setPlans.prefix(sets))
                : setPlans + Array(repeating: last, count: sets - setPlans.count)
        }
        let type = setRecordType
        return PlannedSet.legacy(count: sets, repsText: reps, type: type,
                                 weightKg: type == .weightReps ? weightKg.flatMap { $0 > 0 ? $0 : nil } : nil,
                                 entry: weightEntry)
    }
    /// 设逐组安排：组数由表决定；旧字段（组数、每组文字、计划重量）同步成对应的值，旧版本 / 旧代码照样能读
    mutating func setPlannedSets(_ list: [PlannedSet]) {
        let type = setRecordType
        var list = list
        if type != .weightReps { for i in list.indices { list[i].setWeight(kg: nil, entry: nil) } }
        setPlans = list
        sets = list.count
        reps = PlannedSet.legacyRepsText(list, type: type)
        let w = (list.first { $0.kind == .working && $0.plannedWeight != nil } ?? list.first { $0.plannedWeight != nil })
        setLegacyWeight(kg: w?.plannedWeight, entry: w?.weightEntry)
        if sets > 0 { durationMinutes = CalorieCalculator.strengthMinutes(sets: sets, restSeconds: restSeconds).rounded() }
    }
    /// 计划原文：「3 × 60kg×10 · 休息 90 秒」「60kg×10 · 65kg×8 · 70kg×6 · 休息 90 秒」「3 × 12次（每边） · 休息 60 秒」
    var prescription: String {
        if sets > 0 {
            let mode = sideMode
            let body = PlannedSet.summary(plannedSets, type: setRecordType, unit: weightUnit,
                                          perHand: mode.perHand, perSide: mode.perSide)
            return (scheme == .straight ? "" : scheme.title + " · ") + body + " · 休息 \(restSeconds) 秒"
        }
        return "\(Int(durationMinutes)) 分钟 · \(reps)"
    }
}

enum Weekday {
    static let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    /// 0 = 周一 … 6 = 周日
    static func index(of date: Date) -> Int {
        let wd = Calendar.current.component(.weekday, from: date) // 1 = 周日
        return (wd + 5) % 7
    }
}

enum DayKey {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func string(from date: Date) -> String { formatter.string(from: date) }
}

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
    var endOfDay: Date { Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)! }
    func adding(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: self)! }
    /// 把 `self` 的年月日与当前时刻的时分合并，用于给过去的某天补记录
    func withCurrentTime() -> Date {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return .now }
        let t = cal.dateComponents([.hour, .minute], from: .now)
        return cal.date(bySettingHour: t.hour ?? 12, minute: t.minute ?? 0, second: 0, of: self) ?? self
    }
}

/// SwiftData 里把输入原值拆成两个可选列存（新增可选列，旧数据库自动迁移）
enum WeightEntryStorage {
    static func get(_ v: Double?, _ u: String?, kg: Double) -> WeightAmount? {
        guard let v, let unit = u.flatMap(WeightUnit.init) else { return nil }
        return WeightAmount.valid(WeightAmount(value: v, unit: unit), for: kg)
    }
    static func set(_ a: WeightAmount?) -> (Double?, String?) { (a?.value, a?.unit.rawValue) }
}
