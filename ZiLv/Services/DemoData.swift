#if DEBUG
import Foundation
import SwiftData

/// 仅调试用：启动参数带 `-seedDemo YES` 时，为空数据库生成约 14 个月的模拟记录，方便预览日历。
/// 不会写入"健康"，Release 构建中不存在。
enum DemoData {
    @MainActor
    static func seedIfRequested(_ context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "seedDemo") else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<FoodEntry>())) ?? 0
        guard existing == 0 else { return }
        populate(context)
    }

    @MainActor
    static func populate(_ context: ModelContext) {

        let profile: UserProfile
        if let p = try? context.fetch(FetchDescriptor<UserProfile>()).first {
            profile = p
        } else {
            // 调试：`-demoFemale YES` 用女性资料（查看经期相关界面）
            let female = UserDefaults.standard.bool(forKey: "demoFemale")
            profile = UserProfile(name: "演示", sex: female ? .female : .male, heightCm: 176, weightKg: 78, targetWeightKg: 70, goal: .loseFat)
            context.insert(profile)
        }

        var rng = SystemRandomNumberGenerator()
        let meals: [(MealType, [String], ClosedRange<Double>)] = [
            (.breakfast, ["鸡蛋", "牛奶", "全麦面包", "燕麦片", "肉包子", "豆浆", "香蕉"], 2...3),
            (.lunch, ["米饭", "宫保鸡丁", "西红柿炒鸡蛋", "清炒时蔬", "鱼香肉丝", "黄焖鸡米饭", "牛肉拉面"], 2...3),
            (.dinner, ["米饭", "红烧肉", "麻婆豆腐", "鸡胸肉（熟）", "西兰花", "水煮鱼", "蔬菜沙拉"], 2...3),
            (.snack, ["苹果", "奶茶", "薯片", "混合坚果", "希腊酸奶", "可乐"], 0...1)
        ]
        let workouts = ["跑步", "力量训练（综合）", "深蹲", "卧推", "高位下拉", "椭圆机", "HIIT", "瑜伽", "羽毛球", "罗马尼亚硬拉"]
        let start = Date.now.adding(days: -420).startOfDay
        var weight = 82.0

        for offset in 0...420 {
            let day = start.adding(days: offset)
            if day > .now { break }
            let progress = Double(offset) / 420 // 越往后越自律
            if Calendar.current.isDateInToday(day) {
                // 今天用固定的一份完整食谱和一次跑步，截图里首页的「已摄入」更有代表性
                let menu: [(MealType, String, Double)] = [
                    (.breakfast, "鸡蛋", 100), (.breakfast, "牛奶", 250), (.breakfast, "全麦面包", 70),
                    (.lunch, "米饭", 200), (.lunch, "宫保鸡丁", 220), (.lunch, "清炒时蔬", 200),
                    (.snack, "苹果", 200),
                    (.dinner, "米饭", 150), (.dinner, "鸡胸肉（熟）", 150), (.dinner, "西兰花", 200)
                ]
                for (meal, name, grams) in menu {
                    guard let item = FoodDatabase.bestMatch(for: name) else { continue }
                    let n = item.nutrition(grams: grams)
                    let hour = [MealType.breakfast: 8, .lunch: 12, .dinner: 19, .snack: 16][meal]!
                    let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
                    context.insert(FoodEntry(date: date, meal: meal, name: item.name, grams: grams, calories: n.calories,
                                             protein: n.protein, carbs: n.carbs, fat: n.fat, source: .database))
                }
                if let run = ExerciseLibrary.named("跑步") {
                    let kcal = CalorieCalculator.exerciseCalories(met: run.met, minutes: 35, body: profile.body)
                    let date = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
                    context.insert(WorkoutRecord(date: date, exerciseName: "跑步", category: run.category,
                                                 durationMinutes: 35, met: run.met, calories: kcal))
                }
                continue
            }
            for (meal, pool, countRange) in meals where Double.random(in: 0...1, using: &rng) < 0.92 {
                let count = Int(Double.random(in: countRange.lowerBound...countRange.upperBound + 0.99, using: &rng))
                for _ in 0..<count {
                    let item = FoodDatabase.bestMatch(for: pool.randomElement(using: &rng)!)!
                    let grams = item.servingGrams * Double.random(in: 0.7...(1.5 - progress * 0.4), using: &rng)
                    let n = item.nutrition(grams: grams)
                    let hour = [MealType.breakfast: 8, .lunch: 12, .dinner: 19, .snack: 16][meal]!
                    let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
                    context.insert(FoodEntry(date: date, meal: meal, name: item.name, grams: grams, calories: n.calories,
                                             protein: n.protein, carbs: n.carbs, fat: n.fat, source: .database))
                }
            }
            if Double.random(in: 0...1, using: &rng) < 0.3 + progress * 0.35 {
                let names = Array(workouts.shuffled(using: &rng).prefix(Int.random(in: 1...2, using: &rng)))
                for name in names {
                    let ex = ExerciseLibrary.named(name)!
                    let minutes = Double(Int.random(in: 20...60, using: &rng))
                    let kcal = CalorieCalculator.exerciseCalories(met: ex.met, minutes: minutes, body: profile.body)
                    let date = Calendar.current.date(bySettingHour: 18, minute: 30, second: 0, of: day)!
                    context.insert(WorkoutRecord(date: date, exerciseName: name, category: ex.category,
                                                 durationMinutes: minutes, met: ex.met, calories: kcal))
                }
            }
            if offset % 3 == 0 {
                weight += Double.random(in: -0.35...0.25, using: &rng)
                context.insert(WeightRecord(date: Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: day)!,
                                            weightKg: (weight * 10).rounded() / 10))
            }
        }
        profile.weightKg = (weight * 10).rounded() / 10
        seedTraining(context, start: start)
        seedFood(context)
        context.insert(PlanGenerator.generate(
            options: PlanOptions(goal: profile.goal, experience: .intermediate, daysPerWeek: 4,
                                 minutesPerSession: 60, hasGym: true),
            profile: profile))
        CyclePreviewData.seed(context)
        context.insert(demoRoute())
        try? context.save()
    }

    /// 示例户外路线：北京香山一带的环线（合成数据，海拔先升后降）
    static func demoRoute() -> OutdoorRoute {
        let n = 120
        let pts = (0...n).map { i -> GeoPoint in
            let t = Double(i) / Double(n)
            let a = 2 * Double.pi * t
            let wobble = 0.0012 * sin(7 * a)
            return GeoPoint(lat: 39.9920 + 0.0095 * sin(a) + wobble, lon: 116.1880 + 0.0130 * (1 - cos(a)) + wobble,
                            ele: 130 + 420 * pow(sin(Double.pi * t), 2) + 8 * sin(11 * a))
        }
        return OutdoorRoute(name: "香山环线（示例）", path: pts, mode: .loop, source: .planned)
    }

    /// 力量训练历史：每周两练，重量逐步上升
    @MainActor
    private static func seedTraining(_ context: ModelContext, start: Date) {
        let plan: [(String, Double, Int)] = [("深蹲", 60, 8), ("卧推", 45, 8), ("高位下拉", 40, 10), ("罗马尼亚硬拉", 50, 10)]
        var day = start.adding(days: 300)
        var i = 0.0
        while day < Date.now.adding(days: -1) {
            let ex: [SessionExercise] = plan.map { name, base, reps in
                let w = (base + i * 1.25).rounded()
                var sets = [WorkoutSet(kind: .warmup, weight: (w * 0.5).rounded(), reps: 10, done: true)]
                sets += (0..<3).map { k in WorkoutSet(weight: w, reps: reps - k, done: true) }
                return SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: sets)
            }
            let start = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: day)!
            let s = WorkoutSession(title: "", exercises: ex, startedAt: start)
            s.endedAt = start.addingTimeInterval(55 * 60)
            context.insert(s)
            day = day.adding(days: Int(i) % 2 == 0 ? 3 : 4)
            i += 1
        }
        // 一个进行中的训练，方便预览训练模式
        if UserDefaults.standard.string(forKey: "debugScreen") == "session" {
            let ex = [SessionExercise(exercise: ExerciseLibrary.named("深蹲")!,
                                      sets: [WorkoutSet(kind: .warmup, weight: 40, reps: 10, done: true),
                                             WorkoutSet(weight: 80, reps: 8, done: true), WorkoutSet(), WorkoutSet()]),
                      SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(), WorkoutSet(), WorkoutSet()])]
            // `-sampleCardioFirst YES`：把有氧放在最前面，便于截图检查计时类动作
            let cardio = UserDefaults.standard.bool(forKey: "sampleCardioFirst")
                ? ["椭圆机", "划船机"].compactMap(ExerciseLibrary.named).map {
                    SessionExercise(exercise: $0, sets: [WorkoutSet(seconds: 1200, distanceKm: $0.recordType == .distanceTime ? 4 : 0)])
                } : []
            context.insert(WorkoutSession(title: "腿 + 胸", exercises: cardio + ex, startedAt: .now.addingTimeInterval(-18 * 60)))
        }
    }

    @MainActor
    private static func seedFood(_ context: ModelContext) {
        func ing(_ name: String, _ variant: String, _ amount: Double, grams: Bool = false) -> Ingredient {
            let f = FoodDatabase.named(name)!
            return f.ingredient(variant: f.variant(variant), amount: amount, inGrams: grams)
        }
        let items = [ing("牛肉（瘦）", "生", 500, grams: true), ing("番茄", "生", 3), ing("土豆", "生", 1),
                     ing("食用油", "", 2), ing("白糖", "", 1)]
        let r = Recipe(name: "番茄牛腩", ingredients: items, servings: 3)
        context.insert(r)
        for (k, d) in [(0.9, -9), (1.0, -2)] {
            let b = RecipeBatch(ingredients: items.map { var x = $0; x.amount = (x.amount * k).rounded(); return x },
                                cookedWeight: (1150 * k).rounded(), cookedAt: .now.adding(days: d))
            context.insert(b)
            b.recipe = r
        }
        context.insert(CustomFood(name: "鸡胸肉肠", brand: "某品牌", per100: Per100(kcal: 120, protein: 18, carbs: 4, fat: 3.5),
                                  sodiumMg: 680, sugar: 1.5, unit: "根", unitGrams: 60, source: .label))
    }
}
/// Xcode 预览用的内存数据库（不落盘），预览画布中修改代码会实时重绘
@MainActor
enum PreviewData {
    static let container: ModelContainer = {
        let c = try! ModelContainer(for: UserProfile.self, FoodEntry.self, WorkoutRecord.self,
                                    WeightRecord.self, WorkoutPlan.self, CustomFood.self, Recipe.self, RecipeBatch.self, CustomExercise.self, WorkoutSession.self, BarPathSession.self, PeriodDay.self, ExerciseGroup.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        DemoData.populate(c.mainContext)
        return c
    }()

    static var profile: UserProfile {
        try! container.mainContext.fetch(FetchDescriptor<UserProfile>()).first!
    }
}
#endif
