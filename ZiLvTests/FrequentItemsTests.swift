import XCTest
import SwiftData
@testable import ZiLv

/// 食物库 / 动作库最上面的「常用」：按次数排前 5，同次数最近的在前
@MainActor
final class FrequentItemsTests: XCTestCase {
    func day(_ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))! }

    // MARK: 通用排名

    func testRankingByCountThenRecency() {
        let occ: [(keys: Set<String>, date: Date)] = [
            (["a", "b"], day(1)), (["a"], day(2)), (["b"], day(5)), (["c"], day(9)), (["a", "c"], day(3))
        ]
        // a 3 次；b、c 各 2 次，c 最近一次（9 日）比 b（5 日）近
        XCTAssertEqual(FrequentRanking.ranked(occ), ["a", "c", "b"])
        XCTAssertEqual(FrequentRanking.ranked([(keys: Set<String>(), date: day(1))]), [])
        XCTAssertEqual(FrequentRanking.ranked([(keys: Set<String>, date: Date)]()), [])
    }

    func testSectionVisibility() {
        XCTAssertTrue(FrequentRanking.shows(query: "", touring: false))
        XCTAssertFalse(FrequentRanking.shows(query: "鸡", touring: false), "搜索时让位给搜索结果")
        XCTAssertFalse(FrequentRanking.shows(query: "", touring: true), "使用指南进行中不显示")
        XCTAssertFalse(FrequentRanking.shows(query: "", demo: true, touring: false), "示例数据不显示")
    }

    // MARK: 食物

    func egg(_ variant: String, amount: Double = 2) -> Ingredient {
        let f = FoodDatabase.named("鸡蛋")!
        return f.ingredient(variant: f.variant(variant), amount: amount)
    }

    func testFoodCountsEntriesAndSeparatesStates() {
        let rice = FoodDatabase.named("米饭").map { $0.ingredient(amount: 1) }
        var entries: [(ingredients: [Ingredient], date: Date)] = [
            ([egg("水煮")], day(1)),
            ([egg("水煮"), egg("水煮", amount: 1)], day(2)),   // 同一条里两次只算一次
            ([egg("生")], day(8)),
        ]
        if let rice { entries.append(([rice, egg("水煮")], day(3))) }   // 一道菜里的食材也算
        let ranked = FrequentFoods.ranked(entries)
        XCTAssertEqual(ranked.first, FoodRef(builtIn: true, name: "鸡蛋", variant: "水煮"))
        XCTAssertTrue(ranked.contains(FoodRef(builtIn: true, name: "鸡蛋", variant: "生")), "状态不同分开算")
        let top = FrequentFoods.resolve(ranked, customFoods: [])
        guard case .builtIn(let f, let v) = top.first else { return XCTFail() }
        XCTAssertEqual(f.name, "鸡蛋"); XCTAssertEqual(v.label, "水煮")
        // 点它：按这个状态、列表里的默认单位，数量留空
        let picked = f.pickedIngredient(variant: v)
        XCTAssertEqual(picked.unit, "颗"); XCTAssertEqual(picked.amount, 0)
    }

    func testFoodCustomIdentityAndMissingSkipped() throws {
        let c = try ModelContainer(for: CustomFood.self, FoodEntry.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let bar = CustomFood(name: "蛋白棒", brand: "示例", per100: Per100(kcal: 380, protein: 33, carbs: 38, fat: 12),
                             unit: "根", unitGrams: 60, source: .label)
        bar.kind = .product
        // 从内置复制的自定义鸡蛋：和内置那条分开算
        let copy = CustomFood(name: "鸡蛋", variant: "水煮", per100: Per100(kcal: 143, protein: 13, carbs: 1, fat: 9.5))
        copy.kind = .ingredient; copy.basedOnBuiltInKey = "鸡蛋|水煮"
        ctx.insert(bar); ctx.insert(copy)
        var barIng = bar.ingredient(for: .meal); barIng.amount = 1
        var copyIng = copy.ingredient(for: .meal); copyIng.amount = 50
        var gone = barIng; gone.name = "已删除的成品"
        var ai = egg("水煮"); ai.source = .photoAI
        for (i, d) in [1, 2, 3].enumerated() {
            ctx.insert(FoodEntry(date: day(d), meal: .snack, name: "x\(i)", ingredients: [barIng], source: .database))
        }
        ctx.insert(FoodEntry(date: day(4), meal: .snack, name: "copy", ingredients: [copyIng], source: .database))
        ctx.insert(FoodEntry(date: day(5), meal: .snack, name: "egg", ingredients: [egg("水煮")], source: .database))
        for d in 6...9 { ctx.insert(FoodEntry(date: day(d), meal: .snack, name: "gone", ingredients: [gone], source: .database)) }
        for d in 10...14 { ctx.insert(FoodEntry(date: day(d), meal: .snack, name: "ai", ingredients: [ai], source: .photo)) }
        // 手动输入（没有食材明细）不计
        ctx.insert(FoodEntry(date: day(15), meal: .snack, name: "手动", grams: 100, calories: 100, protein: 0, carbs: 0, fat: 0, source: .manual))
        try ctx.save()

        let ranked = FrequentFoods.ranked(context: ctx)
        // 拍照识别没对上库的（5 次）不计；已删除的自建食物（4 次）排在前面但选不回来
        XCTAssertEqual(ranked.first?.name, "已删除的成品")
        let top = FrequentFoods.resolve(ranked, customFoods: [bar, copy])
        XCTAssertEqual(top.count, 3, "已删除的自建食物跳过")
        guard case .custom(let first) = top[0] else { return XCTFail() }
        XCTAssertEqual(first.name, "蛋白棒")
        // 副本（4 日）和内置鸡蛋（5 日）都是 1 次：内置更近在前
        guard case .builtIn(let f, _) = top[1], case .custom(let c2) = top[2] else { return XCTFail() }
        XCTAssertEqual(f.name, "鸡蛋"); XCTAssertEqual(c2.basedOnBuiltInKey, "鸡蛋|水煮")
    }

    func testFoodTopFiveAndEmpty() {
        XCTAssertTrue(FrequentFoods.resolve([], customFoods: []).isEmpty, "没有记录：不显示")
        let names = ["米饭", "鸡蛋", "鸡胸肉", "牛奶", "苹果", "香蕉", "燕麦"].filter { FoodDatabase.named($0) != nil }
        XCTAssertGreaterThan(names.count, 5)
        var entries: [(ingredients: [Ingredient], date: Date)] = []
        for (i, n) in names.enumerated() {
            for k in 0...(names.count - i) { entries.append(([FoodDatabase.named(n)!.ingredient(amount: 1)], day(1 + k))) }
        }
        let top = FrequentFoods.resolve(FrequentFoods.ranked(entries), customFoods: [])
        XCTAssertEqual(top.count, 5)
        XCTAssertEqual(top.compactMap { if case .builtIn(let f, _) = $0 { return f.name } else { return nil } }, Array(names.prefix(5)))
    }

    // MARK: 动作

    func ex(_ name: String, variant: String? = nil, done: Bool = true, warmupOnly: Bool = false) -> SessionExercise {
        let e = ExerciseLibrary.named(name)!.withVariant(variant)
        var s = WorkoutSet(); s.done = done
        if warmupOnly { s.kind = .warmup }
        return SessionExercise(exercise: e, sets: [s])
    }

    func testExerciseCountsSessionsWithWorkingSets() {
        let sessions: [(exercises: [SessionExercise], date: Date)] = [
            ([ex("深蹲"), ex("卧推")], day(1)),
            ([ex("深蹲"), ex("卧推", done: false)], day(2)),   // 没完成的不算
            ([ex("卧推", warmupOnly: true), ex("硬拉")], day(3)), // 只做了热身组不算
            ([ex("硬拉")], day(6)),
        ]
        // 深蹲 2、硬拉 2（最近 6 日）、卧推 1
        let ranked = FrequentExercises.ranked(sessions)
        XCTAssertEqual(ranked, [ExerciseRef(base: "硬拉", variant: nil), ExerciseRef(base: "深蹲", variant: nil),
                                ExerciseRef(base: "卧推", variant: nil)])
    }

    func testExerciseIdentityCanonicalNameAndVariants() {
        // 旧数据用变体全名「宽距卧推」= 卧推 · 宽距；和选了「宽距」变体的卧推是同一个，和标准卧推分开
        var legacy = ex("卧推"); legacy.name = "宽距卧推"; legacy.variant = nil
        let sessions: [(exercises: [SessionExercise], date: Date)] = [
            ([legacy], day(1)), ([ex("卧推", variant: "宽距")], day(2)), ([ex("卧推")], day(3))
        ]
        let ranked = FrequentExercises.ranked(sessions)
        XCTAssertEqual(ranked.first, ExerciseRef(base: "卧推", variant: "宽距"))
        XCTAssertEqual(ranked.count, 2)
        let top = FrequentExercises.resolve(ranked, customs: [])
        XCTAssertEqual(top.map(\.name), ["卧推", "卧推"])
        XCTAssertEqual(top.map(\.pickedVariant), ["宽距", nil], "点它时带上这个变体")
        // 跟随部位筛选
        XCTAssertTrue(FrequentExercises.resolve(ranked, customs: [], filter: { $0.bodyPart == .legs }).isEmpty)
    }

    func testExerciseFromDatabaseOnlyFinishedAndEmpty() throws {
        let c = try ModelContainer(for: WorkoutSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        XCTAssertTrue(FrequentExercises.ranked(context: ctx).isEmpty, "没有训练：不显示")
        for d in 1...3 {
            let s = WorkoutSession(title: "t", exercises: [ex("深蹲")], startedAt: day(d)); s.endedAt = day(d).addingTimeInterval(3600)
            ctx.insert(s)
        }
        let s = WorkoutSession(title: "t", exercises: [ex("硬拉")], startedAt: day(4)); s.endedAt = day(4).addingTimeInterval(3600)
        ctx.insert(s)
        // 进行中的训练不算
        for d in 5...9 { ctx.insert(WorkoutSession(title: "live", exercises: [ex("卧推")], startedAt: day(d))) }
        try ctx.save()
        XCTAssertEqual(FrequentExercises.ranked(context: ctx), [ExerciseRef(base: "深蹲", variant: nil), ExerciseRef(base: "硬拉", variant: nil)])
    }
}
