import XCTest
import SwiftData
@testable import ZiLv

/// 饮食记录详情页：成品 / 菜分开，份数 / 克 / 毫升三种计量
@MainActor
final class EntryDetailTests: XCTestCase {
    private var keep: ModelContainer?
    private func context() throws -> ModelContext {
        let c = try ModelContainer(for: CustomFood.self, Recipe.self, RecipeBatch.self, FoodEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c.mainContext
    }

    /// 成品饮料：每 100 g 42 千卡，1 瓶 = 520 g（500 mL，密度 1.04），另有 1 罐 = 343 g
    private var cola: Ingredient {
        var i = Ingredient(name: "可乐", variant: "", amount: 1, unit: "瓶", unitGrams: 520,
                           per100: Per100(kcal: 42, protein: 0, carbs: 10.6, fat: 0), source: .label, density: 1.04)
        i.unitOptions = [FoodUnit(name: "瓶", grams: 520), FoodUnit(name: "罐", grams: 343)]
        return i
    }

    private var dishItems: [Ingredient] {
        let beef = FoodDatabase.named("牛肉（瘦）")!, tomato = FoodDatabase.named("番茄")!
        return [beef.ingredient(variant: beef.variant("生"), amount: 500, inGrams: true),
                tomato.ingredient(variant: tomato.variant("生"), amount: 300, inGrams: true)]
    }

    // MARK: 类型分流

    func testRoutingProductVsDish() throws {
        let ctx = try context()
        let product = FoodEntry(date: .now, meal: .lunch, name: "可乐", ingredients: [cola], source: .database)
        let manual = FoodEntry(meal: .lunch, name: "手填", grams: 200, calories: 300, protein: 10, carbs: 40, fat: 10, source: .manual)
        let photoDish = FoodEntry(date: .now, meal: .lunch, name: "番茄牛肉", ingredients: dishItems, source: .photo)
        let recipeOne = FoodEntry(date: .now, meal: .lunch, name: "白粥", ingredients: [dishItems[1]], source: .recipe)
        let b = RecipeBatch(ingredients: dishItems, cookedWeight: 1000)
        let batchDish = FoodEntry(date: .now, meal: .dinner, name: "炖牛肉", ingredients: dishItems.map { $0.scaled(0.2) }, source: .recipe)
        [product, manual, photoDish, recipeOne, batchDish].forEach(ctx.insert)
        ctx.insert(b)
        batchDish.batch = b
        XCTAssertEqual(product.detailKind, .product)
        XCTAssertEqual(manual.detailKind, .product, "手动输入没有食材，按成品")
        XCTAssertEqual(photoDish.detailKind, .dish, "多样食材组成 → 菜")
        XCTAssertEqual(recipeOne.detailKind, .dish, "菜谱来源 → 菜")
        XCTAssertEqual(batchDish.detailKind, .dish)
    }

    // MARK: 成品：份数 → 营养

    func testProductServingsScaleNutrition() throws {
        let ctx = try context()
        let e = FoodEntry(date: .now, meal: .lunch, name: "可乐", ingredients: [cola], source: .database)
        ctx.insert(e)
        XCTAssertEqual(e.amountMode, .servings, "按瓶记的旧记录默认份数")
        XCTAssertEqual(e.servingUnits.map(\.name), ["瓶", "罐"])
        XCTAssertEqual(e.amount(in: .servings), 1, accuracy: 0.001)
        let one = e.calories
        XCTAssertEqual(one, 520 * 0.42, accuracy: 0.1)
        e.setAmount(1.5, in: .servings)
        XCTAssertEqual(e.calories, one * 1.5, accuracy: 0.1)
        XCTAssertEqual(e.grams, 780, accuracy: 0.1)
        XCTAssertEqual(e.carbs, 780 * 0.106, accuracy: 0.1)
        // 换成罐：克数不变
        let can = e.servingUnits[1]
        e.setAmount(e.grams / can.grams, in: .servings, unit: can)
        XCTAssertEqual(e.grams, 780, accuracy: 0.1)
        XCTAssertEqual(e.currentServingUnit?.name, "罐")
        XCTAssertEqual(e.amount(in: .servings), 780 / 343, accuracy: 0.001)
        // ≤ 0 不处理
        e.setAmount(0, in: .servings)
        XCTAssertEqual(e.grams, 780, accuracy: 0.1)
    }

    func testProductModesGramsAndMilliliters() throws {
        let ctx = try context()
        let e = FoodEntry(date: .now, meal: .lunch, name: "可乐", ingredients: [cola], source: .database)
        ctx.insert(e)
        XCTAssertEqual(e.availableAmountModes, [.servings, .grams, .milliliters])
        XCTAssertEqual(e.amount(in: .milliliters), 500, accuracy: 0.1, "520 g ÷ 1.04")
        e.setAmount(250, in: .milliliters)
        XCTAssertEqual(e.grams, 260, accuracy: 0.1)
        XCTAssertEqual(e.amountMode, .milliliters, "计量方式随记录保存")
        XCTAssertEqual(e.ingredients.first?.unit, Ingredient.ml)
        XCTAssertEqual(e.amount(in: .servings), 0.5, accuracy: 0.001)
        e.setAmount(100, in: .grams)
        XCTAssertEqual(e.calories, 42, accuracy: 0.1)
        XCTAssertEqual(e.amountMode, .grams)

        // 固体成品没有密度：不提供毫升（不按 1 g ≈ 1 mL 编）
        var bar = cola
        bar.density = nil; bar.unit = "根"; bar.unitOptions = [FoodUnit(name: "根", grams: 40)]; bar.unitGrams = 40
        let solid = FoodEntry(date: .now, meal: .snack, name: "能量棒", ingredients: [bar], source: .database)
        ctx.insert(solid)
        XCTAssertEqual(solid.availableAmountModes, [.servings, .grams])
    }

    func testDatabaseFoodLoggedInGramsOffersItsUnit() throws {
        let ctx = try context()
        let egg = FoodDatabase.named("鸡蛋")!
        let i = egg.ingredient(amount: 100, inGrams: true)
        let e = FoodEntry(date: .now, meal: .breakfast, name: i.displayName, ingredients: [i], source: .database)
        ctx.insert(e)
        XCTAssertEqual(e.amountMode, .grams, "按克记的默认仍是克")
        XCTAssertTrue(e.availableAmountModes.contains(.servings))
        XCTAssertEqual(e.servingUnits.first?.name, egg.servingUnit)
        XCTAssertEqual(e.amount(in: .servings), 100 / egg.servingGrams, accuracy: 0.001)
    }

    func testManualEntryServingsAndGrams() throws {
        let ctx = try context()
        let e = FoodEntry(meal: .lunch, name: "手填", grams: 200, calories: 300, protein: 10, carbs: 40, fat: 10, source: .manual)
        ctx.insert(e)
        XCTAssertEqual(e.availableAmountModes, [.servings, .grams])
        XCTAssertEqual(e.amount(in: .servings), 1)
        e.setAmount(2, in: .servings)
        XCTAssertEqual(e.calories, 600, accuracy: 0.01)
        XCTAssertEqual(e.grams, 400, accuracy: 0.01)
        e.setAmount(100, in: .grams)
        XCTAssertEqual(e.calories, 150, accuracy: 0.01)
        XCTAssertEqual(e.amount(in: .servings), 0.5, accuracy: 0.001)

        let noWeight = FoodEntry(meal: .lunch, name: "代餐", grams: 0, calories: 200, protein: 20, carbs: 20, fat: 5, source: .manual)
        ctx.insert(noWeight)
        XCTAssertEqual(noWeight.availableAmountModes, [.servings], "没有重量就只能按份")
    }

    // MARK: 菜：份数 / 克 / 毫升

    func testDishModeSwitching() throws {
        let ctx = try context()
        let e = FoodEntry(date: .now, meal: .lunch, name: "番茄牛肉", ingredients: dishItems, source: .photo)
        ctx.insert(e)
        XCTAssertEqual(e.availableAmountModes, [.servings, .grams, .milliliters])
        XCTAssertEqual(e.amountMode, .grams)
        let total = e.calories
        XCTAssertEqual(e.amount(in: .servings), 1, accuracy: 0.001, "1 份 = 记录时的份量")
        e.setAmount(0.5, in: .servings)
        XCTAssertEqual(e.servingGrams, 800, accuracy: 0.1)
        XCTAssertEqual(e.grams, 400, accuracy: 0.1)
        XCTAssertEqual(e.calories, total / 2, accuracy: 1)
        XCTAssertEqual(e.amountMode, .servings)
        e.setAmount(600, in: .milliliters)
        XCTAssertEqual(e.grams, 600, accuracy: 0.1, "菜按 1 g ≈ 1 mL")
        XCTAssertEqual(e.amount(in: .servings), 0.75, accuracy: 0.001, "1 份仍是 800 g")
        XCTAssertEqual(e.calories, total * 0.75, accuracy: 1)
        XCTAssertEqual(e.ingredients.count, 2, "菜的食材跟着按比例换算")
        e.amountMode = .grams
        XCTAssertEqual(e.amountModeRaw, "grams")
    }

    func testBatchDishCappedByPot() throws {
        let ctx = try context()
        let b = RecipeBatch(ingredients: dishItems, cookedWeight: 1000)
        ctx.insert(b)
        RecipeLogger.eat(batch: b, grams: 200, meal: .lunch, date: .now, context: ctx, health: HealthKitManager.shared)
        let e = try XCTUnwrap(b.entries.first)
        XCTAssertEqual(e.detailKind, .dish)
        XCTAssertEqual(e.maxGrams ?? 0, 1000, accuracy: 0.1)
        e.setAmount(2, in: .servings)
        XCTAssertEqual(e.portion, 400, accuracy: 0.1, "1 份 = 第一次改前的 200 g")
        XCTAssertEqual(e.calories, b.total.calories * 0.4, accuracy: 1)
        e.setAmount(5000, in: .grams)
        XCTAssertEqual(e.portion, 1000, accuracy: 0.1, "最多吃完这一锅")
        XCTAssertEqual(b.gramsLeft, 0, accuracy: 0.1)
    }

    // MARK: 旧记录

    func testOldEntriesDefaults() throws {
        let ctx = try context()
        let e = FoodEntry(meal: .lunch, name: "旧", grams: 150, calories: 200, protein: 5, carbs: 30, fat: 5, source: .database)
        ctx.insert(e)
        try ctx.save()
        let fetched = try XCTUnwrap(ctx.fetch(FetchDescriptor<FoodEntry>()).first)
        XCTAssertEqual(fetched.amountModeRaw, "")
        XCTAssertEqual(fetched.servingGrams, 0)
        XCTAssertEqual(fetched.servingCount, 0)
        XCTAssertEqual(fetched.amountMode, .servings)
        XCTAssertEqual(fetched.amount(in: .servings), 1)
        // 存了一个不可用的计量方式：退回推断的
        fetched.amountModeRaw = "milliliters"
        XCTAssertEqual(fetched.amountMode, .servings)
        fetched.amountModeRaw = "garbage"
        XCTAssertEqual(fetched.amountMode, .servings)
        // 旧食材 JSON（没有 density / unitOptions 等键）照常解码
        let json = #"[{"id":"\#(UUID().uuidString)","name":"米饭","variant":"","amount":150,"unit":"g","unitGrams":150,"per100":{"kcal":116,"protein":2.6,"carbs":25.9,"fat":0.3},"source":"database"}]"#
        fetched.ingredientsData = Data(json.utf8)
        XCTAssertEqual(fetched.ingredients.count, 1)
        XCTAssertEqual(fetched.detailKind, .product)
        XCTAssertEqual(fetched.amountMode, .grams)
        XCTAssertFalse(fetched.availableAmountModes.contains(.milliliters))
    }
}
