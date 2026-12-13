import XCTest
import SwiftData
@testable import ZiLv

/// 自建食物的多个常用单位、复制内置食物时带上全部营养素与 GI
@MainActor
final class FoodUnitsNutrientsTests: XCTestCase {
    private var keep: ModelContainer?
    private func context() throws -> ModelContext {
        let c = try ModelContainer(for: CustomFood.self, Recipe.self, RecipeBatch.self, FoodEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c.mainContext
    }
    private let p = Per100(kcal: 150, protein: 12, carbs: 2, fat: 10)

    // MARK: 多个单位

    func testMultipleUnitsRoundTrip() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "土鸡蛋"; e.kcal = 150; e.protein = 12; e.carbs = 2; e.fat = 10
        e.commonUnits = [UnitDraft(name: "个", amount: 50), UnitDraft(name: "勺", amount: 15),
                         UnitDraft(name: "碗", amount: 200), UnitDraft(name: " ", amount: 30), UnitDraft(name: "g", amount: 1),
                         UnitDraft(name: "个", amount: 60)]
        let f = e.makeFood(kind: .ingredient, source: .custom)
        ctx.insert(f)
        XCTAssertEqual(f.commonUnits, [FoodUnit(name: "个", grams: 50), FoodUnit(name: "勺", grams: 15), FoodUnit(name: "碗", grams: 200)],
                       "空名、与 g 重名、重复的单位不保存")
        XCTAssertEqual(f.commonUnit, "个", "第一个同步回旧字段")
        XCTAssertEqual(f.commonUnitGrams, 50)

        // 重新打开编辑：三个都在，顺序不变；调整顺序后默认单位跟着变
        var again = LabelEdit(food: f)
        XCTAssertEqual(again.commonUnits.map(\.name), ["个", "勺", "碗"])
        XCTAssertEqual(again.commonUnits.map(\.amount), [50, 15, 200])
        again.commonUnits.move(fromOffsets: [2], toOffset: 0)
        again.apply(to: f, kind: .ingredient)
        XCTAssertEqual(f.commonUnit, "碗")
        XCTAssertEqual(f.ingredient(for: .meal).unit, "碗", "记一餐默认第一个单位")

        // 单位菜单里全都有，换单位时克数不变
        var i = f.ingredient(for: .meal)
        XCTAssertEqual(i.unitOptions?.map(\.name), ["碗", "个", "勺"])
        i.amount = 1                                   // 1 碗 = 200 g
        XCTAssertEqual(i.grams, 200, accuracy: 0.001)
        i.switchUnit(to: "个")
        XCTAssertEqual(i.amount, 4, accuracy: 0.001)
        XCTAssertEqual(i.grams, 200, accuracy: 0.001)
        i.switchUnit(to: "勺")
        XCTAssertEqual(i.grams, 15 * i.amount, accuracy: 0.001)
        i.amount = 2
        XCTAssertEqual(i.nutrition.calories, 45, accuracy: 0.01)

        // 菜谱默认按克，单位菜单里仍有全部单位
        var r = f.ingredient(for: .recipe)
        XCTAssertEqual(r.unit, "g")
        XCTAssertEqual(r.unitOptions?.count, 3)
        r.amount = 100
        r.switchUnit(to: "个")
        XCTAssertEqual(r.amount, 2, accuracy: 0.001)

        // 存进记录后再读出：单位列表还在
        let entry = FoodEntry(date: .now, meal: .lunch, name: "鸡蛋", ingredients: [i], source: .database)
        ctx.insert(entry)
        XCTAssertEqual(entry.ingredients.first?.unitOptions?.map(\.name), ["碗", "个", "勺"])
        var back = try XCTUnwrap(entry.ingredients.first)
        back.switchUnit(to: "个")
        XCTAssertEqual(back.grams, 30, accuracy: 0.001)
    }

    func testLiquidUnitsUseDensity() throws {
        var e = LabelEdit()
        e.name = "山茶油"; e.kcal = 827; e.fat = 92
        e.liquid = true; e.density = 0.92
        e.commonUnits = [UnitDraft(name: "勺", amount: 15), UnitDraft(name: "杯", amount: 240)]
        let f = e.makeFood(kind: .ingredient, source: .custom)
        XCTAssertEqual(f.commonUnits[0].grams, 13.8, accuracy: 0.001, "1 勺 = 15 mL × 0.92")
        XCTAssertEqual(f.commonUnits[1].grams, 220.8, accuracy: 0.001)
        XCTAssertEqual(LabelEdit(food: f).commonUnits.map(\.amount)[0], 15, accuracy: 0.001, "编辑时按毫升显示")
        var i = f.ingredient(for: .recipe)
        XCTAssertEqual(i.unit, Ingredient.ml)
        i.amount = 30
        i.switchUnit(to: "勺")
        XCTAssertEqual(i.amount, 2, accuracy: 0.001)
    }

    func testMigrationFromSingleUnit() throws {
        let ctx = try context()
        // 上一版：只有一个常用单位
        let egg = CustomFood(name: "土鸡蛋", per100: p)
        egg.kind = .ingredient; egg.commonUnit = "个"; egg.commonUnitGrams = 50
        // 更早的旧数据：没有种类，常用单位在 unit / unitGrams
        let legacy = CustomFood(name: "玉米", per100: p, unit: "根", unitGrams: 200)
        // 成品：每份 + 其他份量单位
        let chips = CustomFood(name: "薯片", brand: "某", per100: p, unit: "袋", unitGrams: 70, source: .label)
        chips.kind = .product
        [egg, legacy, chips].forEach(ctx.insert)

        XCTAssertTrue(egg.commonUnitsData.isEmpty)
        XCTAssertEqual(egg.commonUnits, [FoodUnit(name: "个", grams: 50)])
        XCTAssertEqual(legacy.commonUnits, [FoodUnit(name: "根", grams: 200)])
        XCTAssertEqual(legacy.ingredient(for: .meal).unit, "根")
        XCTAssertEqual(chips.servingUnits, [FoodUnit(name: "袋", grams: 70)])

        // 编辑旧数据：单个单位变成列表的第一项，加一个后两个都在
        var e = LabelEdit(food: egg)
        XCTAssertEqual(e.commonUnits.map(\.name), ["个"])
        e.commonUnits.append(UnitDraft(name: "盒", amount: 600))
        e.apply(to: egg, kind: .ingredient)
        XCTAssertEqual(egg.commonUnits.map(\.name), ["个", "盒"])
        XCTAssertEqual(egg.commonUnit, "个")

        // 成品加其他份量单位：每份仍是第一项
        var pe = LabelEdit(food: chips)
        pe.extraServingUnits = [UnitDraft(name: "片", amount: 2), UnitDraft(name: "袋", amount: 99)]
        pe.apply(to: chips, kind: .product)
        XCTAssertEqual(chips.servingUnits, [FoodUnit(name: "袋", grams: 70), FoodUnit(name: "片", grams: 2)], "和每份同名的不重复")
        XCTAssertEqual(chips.unit, "袋"); XCTAssertEqual(chips.unitGrams, 70)
        var i = chips.ingredient(for: .meal)
        XCTAssertEqual(i.unit, "袋")
        XCTAssertEqual(i.unitOptions?.map(\.name), ["袋", "片"])
        i.amount = 1
        i.switchUnit(to: "片")
        XCTAssertEqual(i.amount, 35, accuracy: 0.001)
        XCTAssertEqual(LabelEdit(food: chips).extraServingUnits.map(\.name), ["片"])
        // 删掉全部常用单位：不再回落到旧字段
        var none = LabelEdit(food: egg)
        none.commonUnits = []
        none.apply(to: egg, kind: .ingredient)
        XCTAssertEqual(egg.commonUnits, [])
        XCTAssertEqual(egg.ingredient(for: .meal).unit, "g")
    }

    // MARK: 旧记录兼容

    func testOldIngredientSnapshotDecodes() throws {
        let old = """
        [{"id":"0F5B5B54-6E2A-4C4B-9C61-2B7C7A0B0C11","name":"鸡蛋","variant":"水煮","amount":2,"unit":"个",
          "unitGrams":50,"per100":{"kcal":143,"protein":13,"carbs":1,"fat":9.5},"source":"database"},
         {"id":"1F5B5B54-6E2A-4C4B-9C61-2B7C7A0B0C11","name":"土鸡蛋","variant":"","amount":100,"unit":"g",
          "unitGrams":50,"per100":{"kcal":150,"protein":12,"carbs":2,"fat":10},"source":"custom",
          "extras":[0,null,null,null,131,null,null,null,null,null,null,null,null,null,null,null],"altUnit":"个"}]
        """
        let list = Ingredient.decode(Data(old.utf8))
        XCTAssertEqual(list.count, 2, "旧记录照常解码")
        XCTAssertNil(list[0].unitOptions); XCTAssertNil(list[0].gi)
        XCTAssertEqual(list[0].grams, 100, accuracy: 0.001)
        XCTAssertEqual(list[0].glycemic?.gi, GlycemicIndex.value(name: "鸡蛋", variant: "水煮")?.gi, "内置食物仍查 GI 表")
        XCTAssertEqual(list[1].altUnit, "个")
        var i = list[1]
        i.switchUnit(to: "个")
        XCTAssertEqual(i.amount, 2, accuracy: 0.001, "没有单位列表时按 unitGrams")
        XCTAssertEqual(list[1].micros100?[.sodium], 131)

        // 新字段写入后再读回
        var n = list[1]
        n.unitOptions = [FoodUnit(name: "个", grams: 50), FoodUnit(name: "盒", grams: 600)]
        n.gi = 40; n.giReference = "测试"
        let back = Ingredient.decode(Ingredient.encode([n]))
        XCTAssertEqual(back.first?.unitOptions, n.unitOptions)
        XCTAssertEqual(back.first?.glycemic, GlycemicIndex.Value(gi: 40, reference: "测试"))
    }

    // MARK: 复制内置食物：全部营养素 + GI

    func testBuiltInCopyCarriesAllNutrientsAndGI() throws {
        let ctx = try context()
        let rice = try XCTUnwrap(FoodDatabase.named("米饭"))
        let v = try XCTUnwrap(rice.variant("熟"))
        let row = try XCTUnwrap(MicronutrientTable.per100["米饭|熟"])
        let copy = LabelEdit(builtIn: rice, variant: v).makeFood(kind: .ingredient, source: .custom)
        copy.basedOnBuiltInKey = CustomFood.builtInKey(rice.name, v.label)
        ctx.insert(copy)

        // 全部营养素都在（表里没有的项两边都是 nil），数值和内置一致
        for m in Micro.allCases {
            XCTAssertEqual(copy.allMicros[m.rawValue] ?? -99, row[m.rawValue] ?? -99, accuracy: 1e-9, m.title)
        }
        XCTAssertEqual(copy.giValue, 82)
        XCTAssertEqual(copy.giReference, "大米饭（籼米，精米）")

        // 分析：副本和内置那条结果一样，不显示缺少数据
        var mine = copy.ingredient(for: .recipe); mine.amount = 150
        let builtIn = rice.ingredient(variant: v, amount: 150, inGrams: true)
        XCTAssertEqual(mine.source, .custom)
        XCTAssertEqual(mine.micros.unknownGrams, 0)
        for m in Micro.allCases {
            XCTAssertEqual(mine.micros[m] ?? -99, builtIn.micros[m] ?? -99, accuracy: 1e-9, m.title)   // 都没有数据时两边都是 nil
            XCTAssertEqual(mine.micros[m] == nil, builtIn.micros[m] == nil, m.title)
        }
        XCTAssertEqual(mine.glycemic?.gi, 82)
        let gl = GlycemicLoad([mine]), glBuiltIn = GlycemicLoad([builtIn])
        XCTAssertEqual(gl.gi ?? 0, 82, accuracy: 0.001)
        XCTAssertEqual(gl.gl, glBuiltIn.gl, accuracy: 1e-9)
        XCTAssertEqual(gl.uncoveredCarbs, 0)

        // 记一餐后（记录里保存的快照）仍能分析
        let entry = FoodEntry(date: .now, meal: .lunch, name: copy.displayName, ingredients: [mine], source: .database)
        ctx.insert(entry)
        XCTAssertEqual(entry.micros.unknownGrams, 0)
        XCTAssertEqual(entry.micros[.calcium] ?? 0, row[Micro.calcium.rawValue]! * 1.5, accuracy: 1e-9)
        XCTAssertEqual(GlycemicLoad(entry.analysisIngredients).gi ?? 0, 82, accuracy: 0.001)

        // 编辑副本：改钙、改 GI，其余不变
        var e = LabelEdit(food: copy)
        XCTAssertEqual(e.moreMicros[.vitaminE] ?? -1, row[Micro.vitaminE.rawValue]!, accuracy: 1e-9)
        e.moreMicros[.calcium] = 20
        e.gi = 75
        e.apply(to: copy, kind: .ingredient)
        XCTAssertEqual(copy.moreMicros[.calcium], 20)
        XCTAssertEqual(copy.moreMicros[.iron] ?? 0, row[Micro.iron.rawValue]!, accuracy: 1e-9)
        XCTAssertEqual(copy.ingredient(for: .meal).glycemic?.gi, 75)
        // 清空 GI：不再有 GI
        e.gi = nil
        e.apply(to: copy, kind: .ingredient)
        XCTAssertNil(copy.glycemic)
        XCTAssertNil(copy.ingredient(for: .meal).glycemic)
    }

    func testLiquidBuiltInCopyKeepsPer100g() throws {
        let milk = try XCTUnwrap(FoodDatabase.named("牛奶"))
        let row = try XCTUnwrap(MicronutrientTable.per100["牛奶|"])
        let copy = LabelEdit(builtIn: milk, variant: milk.defaultVariant).makeFood(kind: .ingredient, source: .custom)
        XCTAssertTrue(copy.isLiquid)
        XCTAssertEqual(copy.moreMicros[.calcium] ?? 0, row[Micro.calcium.rawValue]!, accuracy: 1e-9, "存储仍是每 100 g")
        XCTAssertEqual(copy.sodiumMg, row[Micro.sodium.rawValue]!, accuracy: 1e-9)
    }

    func testFoodWithoutExtraNutrientsUnchanged() throws {
        let f = CustomFood(name: "自制酱", per100: p, sodiumMg: 800)
        XCTAssertTrue(f.moreMicros.isEmpty)
        XCTAssertNil(f.glycemic)
        let i = f.ingredient(amount: 1)
        XCTAssertNil(i.gi)
        XCTAssertEqual(i.micros100?[.sodium], 800)
        XCTAssertNil(i.micros100?[.calcium], "没填的仍是未知，不当成 0")
    }

    // MARK: 数量留空，填了才记录

    /// 扫成分表 / 条码存好的成品：不自动记 1 份，数量页带全部单位、数量留空
    func testScannedFoodOpensEmptyAmountInsteadOfLogging() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "全麦饼干"; e.unit = "袋"; e.perServing = true; e.servingGrams = 30
        e.kcal = 135; e.protein = 3; e.carbs = 20; e.fat = 4.5
        e.extraServingUnits = [UnitDraft(name: "片", amount: 5)]
        let food = e.makeFood(kind: .product, source: .label)
        ctx.insert(food)

        let pending = food.ingredient(for: .meal)
        XCTAssertEqual(pending.amount, 0, "数量留空")
        XCTAssertFalse(pending.hasAmount)
        XCTAssertEqual(pending.unit, "袋", "默认每份单位")
        XCTAssertEqual(pending.unitOptions?.map(\.name), ["袋", "片"])
        XCTAssertNil(FoodEntry.logging(pending, date: .now, meal: .snack), "没填数量不记录")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<FoodEntry>()), 0)

        var filled = pending
        filled.switchUnit(to: "片")
        filled.amount = 3
        let entry = try XCTUnwrap(FoodEntry.logging(filled, date: .now, meal: .snack))
        XCTAssertEqual(entry.grams, 15, accuracy: 0.001)
        XCTAssertEqual(entry.calories, 67.5, accuracy: 0.01)
    }

    /// 选任何食物（内置也一样）数量都留空；保存前必须填
    func testPickedFoodsStartEmpty() throws {
        let egg = try XCTUnwrap(FoodDatabase.named("鸡蛋"))
        let picked = egg.pickedIngredient()
        XCTAssertEqual(picked.amount, 0)
        XCTAssertEqual(picked.unit, egg.servingUnit, "默认单位不变")
        XCTAssertFalse(picked.hasAmount)
        XCTAssertNil(FoodEntry.logging(picked, date: .now, meal: .breakfast))
        let boiled = try XCTUnwrap(egg.variant("水煮"))
        XCTAssertEqual(egg.pickedIngredient(variant: boiled).amount, 0)

        let custom = CustomFood(name: "土鸡蛋", per100: p)
        custom.kind = .ingredient; custom.commonUnits = [FoodUnit(name: "个", grams: 50)]
        for use in [FoodUse.meal, .recipe] { XCTAssertEqual(custom.ingredient(for: use).amount, 0) }

        // 菜谱 / 识别结果：有一样没填数量就不能保存
        var list = [picked, custom.ingredient(for: .recipe)]
        XCTAssertFalse(list.allHaveAmounts)
        list[0].amount = 2
        XCTAssertFalse(list.allHaveAmounts)
        list[1].amount = 100
        XCTAssertTrue(list.allHaveAmounts)
        XCTAssertNotNil(FoodEntry.logging(list[0], date: .now, meal: .breakfast))
    }
}
