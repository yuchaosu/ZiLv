import XCTest
import SwiftData
@testable import ZiLv

/// 自制菜谱按克：整锅重量、每顿克数、旧数据按份换算
@MainActor
final class RecipeGramsTests: XCTestCase {
    /// 容器必须活到测试结束（局部变量可能被提前释放，模型随之失效）
    private var keep: ModelContainer?
    private func container() throws -> ModelContainer {
        let c = try ModelContainer(for: Recipe.self, RecipeBatch.self, FoodEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c
    }

    private var items: [Ingredient] {
        let beef = FoodDatabase.named("牛肉（瘦）")!, tomato = FoodDatabase.named("番茄")!
        return [beef.ingredient(variant: beef.variant("生"), amount: 500, inGrams: true),
                tomato.ingredient(variant: tomato.variant("生"), amount: 300, inGrams: true)]
    }

    func testWeightDefaultsToRawGramsAndEatingByGrams() throws {
        let c = try container(), ctx = c.mainContext
        let b = RecipeBatch(ingredients: items)
        ctx.insert(b)
        XCTAssertEqual(b.weight, 800, accuracy: 0.01, "没称熟重时按生食材合计")
        XCTAssertFalse(b.isWeighed)
        let health = HealthKitManager.shared
        RecipeLogger.eat(batch: b, grams: 200, meal: .lunch, date: .now, context: ctx, health: health)
        XCTAssertEqual(b.gramsEaten, 200, accuracy: 0.01)
        XCTAssertEqual(b.gramsLeft, 600, accuracy: 0.01)
        let e = try XCTUnwrap(b.entries.first)
        XCTAssertEqual(e.calories, b.total.calories / 4, accuracy: 0.5, "吃了 1/4 锅")

        // 称了熟重（炖完 600 克）：已经吃的 200 克按新重量重算，变成 1/3 锅
        b.setWeight(cooked: 600)
        XCTAssertTrue(b.isWeighed)
        XCTAssertEqual(b.gramsLeft, 400, accuracy: 0.01)
        XCTAssertEqual(e.calories, b.total.calories / 3, accuracy: 0.5)
        XCTAssertEqual(e.grams, 200, accuracy: 0.01)
    }

    func testMigrateOldPortionsToGrams() throws {
        let c = try container(), ctx = c.mainContext
        // 模拟 1.0 的数据：整锅 4 份、称了熟重 1000 克，吃了 1.5 份
        let b = RecipeBatch(ingredients: items, cookedWeight: 1000)
        b.servings = 4
        b.gramsMode = false
        ctx.insert(b)
        let e = FoodEntry(date: .now, meal: .dinner, name: "番茄牛腩", ingredients: items.map { $0.scaled(1.5 / 4) }, source: .recipe)
        e.portion = 1.5
        ctx.insert(e)
        e.batch = b
        let kcal = e.calories

        // 没称熟重的旧锅：按生食材合计换算
        let b2 = RecipeBatch(ingredients: items)
        b2.servings = 2
        b2.gramsMode = false
        ctx.insert(b2)
        let e2 = FoodEntry(date: .now, meal: .lunch, name: "番茄牛腩", ingredients: items.map { $0.scaled(0.5) }, source: .recipe)
        e2.portion = 1
        ctx.insert(e2)
        e2.batch = b2

        RecipeBatch.migrateToGrams(ctx)
        XCTAssertTrue(b.gramsMode)
        XCTAssertEqual(b.weight, 1000, accuracy: 0.01)
        XCTAssertEqual(e.portion, 375, accuracy: 0.01, "1.5 份 × 250 克/份")
        XCTAssertEqual(b.gramsLeft, 625, accuracy: 0.01)
        XCTAssertEqual(e.calories, kcal, accuracy: 0.01, "换算不改热量")
        XCTAssertEqual(b2.weight, 800, accuracy: 0.01)
        XCTAssertEqual(e2.portion, 400, accuracy: 0.01)

        // 再执行一次不变
        RecipeBatch.migrateToGrams(ctx)
        XCTAssertEqual(e.portion, 375, accuracy: 0.01)
    }

    /// 最近一锅没吃完：点菜谱默认接着吃；点了"全吃了"或吃到不剩就结束，下次新做一锅
    func testOpenBatchUntilFinished() throws {
        let c = try container(), ctx = c.mainContext
        let r = Recipe(name: "番茄牛腩", ingredients: items, servings: 800)
        ctx.insert(r)
        let b = RecipeBatch(ingredients: items, cookedAt: .now.addingTimeInterval(-3600))
        ctx.insert(b)
        b.recipe = r
        XCTAssertTrue(r.openBatch() === b)

        RecipeLogger.eat(batch: b, grams: 300, meal: .lunch, date: .now, context: ctx, health: HealthKitManager.shared)
        XCTAssertTrue(r.openBatch() === b, "还剩 500 克，接着吃")

        b.finished = true
        XCTAssertNil(r.openBatch(), "点了全吃了：下次新做一锅")
        XCTAssertFalse(b.isOpen)

        // 吃到不剩也算结束
        let b2 = RecipeBatch(ingredients: items)
        ctx.insert(b2)
        b2.recipe = r
        RecipeLogger.eat(batch: b2, grams: 800, meal: .dinner, date: .now, context: ctx, health: HealthKitManager.shared)
        XCTAssertNil(r.openBatch())

        // 一周前的剩菜不再默认接着吃
        let old = RecipeBatch(ingredients: items, cookedAt: .now.addingTimeInterval(-8 * 86_400))
        let r2 = Recipe(name: "旧菜", ingredients: items, servings: 800)
        ctx.insert(r2); ctx.insert(old); old.recipe = r2
        XCTAssertNil(r2.openBatch())
    }
}
