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
    /// 由一次训练（WorkoutSession）生成时，对应会话的 uid
    var sessionUID: String? = nil
    /// 户外模式记录的轨迹（[GeoPoint] JSON）
    var trackData: Data? = nil
    /// 户外：累计爬升 / 下降（米）
    var ascentM: Double = 0
    var descentM: Double = 0
    /// 户外：按哪条路线走的
    var routeName: String? = nil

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

    init(date: Date = .now, weightKg: Double) {
        self.date = date
        self.weightKg = weightKg
    }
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

    func day(for date: Date) -> PlanDay? {
        let idx = Weekday.index(of: date)
        return days.first { $0.weekdayIndex == idx }
    }

    func isCompleted(_ date: Date) -> Bool {
        completedDays.contains(DayKey.string(from: date))
    }
}

/// 训练日类型
enum DayKind: String, Codable, CaseIterable, Identifiable {
    case strength, cardio, rest
    var id: String { rawValue }
    var title: String {
        switch self {
        case .strength: return "力量日"
        case .cardio: return "有氧日"
        case .rest: return "休息日"
        }
    }
    var shortTitle: String {
        switch self {
        case .strength: return "力量"
        case .cardio: return "有氧"
        case .rest: return "休息"
        }
    }
    var symbol: String {
        switch self {
        case .strength: return "dumbbell.fill"
        case .cardio: return "figure.run"
        case .rest: return "bed.double.fill"
        }
    }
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
    /// 单侧模式覆盖（nil = 按动作库默认）
    var unilateralRaw: Bool? = nil

    var category: ExerciseCategory { ExerciseCategory(rawValue: categoryRaw) ?? .strength }
    /// 是否左右分开记录
    var isUnilateral: Bool { unilateralRaw ?? ExerciseLibrary.named(name)?.isUnilateral ?? UnilateralNames.matches(name) }
    var scheme: TrainingScheme {
        get { schemeRaw.flatMap(TrainingScheme.init) ?? .straight }
        set { schemeRaw = newValue == .straight ? nil : newValue.rawValue }
    }
    var prescription: String {
        if sets > 0 {
            return (scheme == .straight ? "" : scheme.title + " · ") + "\(sets) 组 × \(reps)  · 休息 \(restSeconds) 秒"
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
