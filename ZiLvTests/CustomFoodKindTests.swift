import XCTest
import SwiftData
@testable import ZiLv

/// 自建食物：食材 / 成品两种、编辑、使用场景、基于内置的自定义副本
@MainActor
final class CustomFoodKindTests: XCTestCase {
    private var keep: ModelContainer?
    private func context() throws -> ModelContext {
        let c = try ModelContainer(for: CustomFood.self, Recipe.self, RecipeBatch.self, FoodEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c.mainContext
    }
    private let p = Per100(kcal: 400, protein: 20, carbs: 50, fat: 10)

    // MARK: 旧数据推断种类

    func testLegacyKindInference() throws {
        let ctx = try context()
        let label = CustomFood(name: "饼干", per100: p, source: .label)
        let barcode = CustomFood(name: "薯片", per100: p, source: .barcode)
        let branded = CustomFood(name: "肉肠", brand: "某品牌", per100: p)
        let withCode = CustomFood(name: "面包", barcode: "690123", per100: p)
        let plain = CustomFood(name: "土鸡蛋", per100: p)
        let blankBrand = CustomFood(name: "红薯", brand: "  ", per100: p)
        [label, barcode, branded, withCode, plain, blankBrand].forEach(ctx.insert)
        for f in [label, barcode, branded, withCode, plain, blankBrand] { XCTAssertEqual(f.kindRaw, "", "旧数据没有种类") }
        XCTAssertEqual(label.kind, .product)
        XCTAssertEqual(barcode.kind, .product)
        XCTAssertEqual(branded.kind, .product)
        XCTAssertEqual(withCode.kind, .product)
        XCTAssertEqual(plain.kind, .ingredient)
        XCTAssertEqual(blankBrand.kind, .ingredient)
        XCTAssertTrue(label.usableAsIngredient, "旧成品默认也能当食材，什么都不消失")
        // 明确设置后不再推断
        label.kind = .ingredient
        XCTAssertEqual(label.kindRaw, "ingredient")
        XCTAssertEqual(label.kind, .ingredient)
        XCTAssertEqual(label.displayName, "饼干")
        branded.kind = .product
        XCTAssertEqual(branded.displayName, "某品牌 肉肠", "成品显示品牌")
    }

    // MARK: 成品表单：每份 ↔ 每 100

    func testProductPerServingToPer100() throws {
        var e = LabelEdit()
        e.name = "蛋白棒"; e.unit = "根"
        e.perServing = true; e.servingGrams = 60
        e.kcal = 228; e.protein = 20; e.carbs = 22.8; e.fat = 7.2; e.sodiumMg = 180
        let v = e.per100Values
        XCTAssertEqual(v.kcal, 380, accuracy: 0.001)
        XCTAssertEqual(v.protein, 33.333, accuracy: 0.001)
        XCTAssertEqual(v.extras.sodiumMg, 300, accuracy: 0.001)
        XCTAssertEqual(v.extras.sugar, -1, "没填 = 未知")

        let f = e.makeFood(kind: .product, source: .custom)
        XCTAssertEqual(f.kcal, 380, accuracy: 0.001)
        XCTAssertEqual(f.unit, "根"); XCTAssertEqual(f.unitGrams, 60)
        XCTAssertTrue(f.labelPerServing)
        // 再打开：按每份显示，数字和包装一致
        let back = LabelEdit(food: f)
        XCTAssertTrue(back.perServing)
        XCTAssertEqual(back.kcal ?? 0, 228, accuracy: 0.001)
        XCTAssertEqual(back.sodiumMg ?? 0, 180, accuracy: 0.001)
        XCTAssertNil(back.sugar)

        // 编辑时改基准：数值换算，营养不变
        var conv = back
        conv.setPerServing(false, keepNutrition: true)
        XCTAssertEqual(conv.kcal ?? 0, 380, accuracy: 0.001)
        // 核对标签时改基准：数字不变（是标签基准选错了）
        var keepNumbers = back
        keepNumbers.setPerServing(false, keepNutrition: false)
        XCTAssertEqual(keepNumbers.kcal ?? 0, 228, accuracy: 0.001)
        // 改份量：编辑已保存的 → 每份数值跟着变；核对标签 → 数值不变
        var s1 = back; s1.setServing(30, keepNutrition: true)
        XCTAssertEqual(s1.kcal ?? 0, 114, accuracy: 0.001)
        var s2 = back; s2.setServing(30, keepNutrition: false)
        XCTAssertEqual(s2.per100Values.kcal, 760, accuracy: 0.001)
    }

    func testLiquidProductPerServing() throws {
        var e = LabelEdit()
        e.name = "燕麦奶"; e.unit = "瓶"; e.liquid = true; e.density = 1.03
        e.perServing = true; e.servingGrams = 250          // 毫升
        e.kcal = 115; e.protein = 2.5; e.carbs = 16.5; e.fat = 3.75
        let f = e.makeFood(kind: .product, source: .custom)
        XCTAssertTrue(f.isLiquid)
        XCTAssertEqual(f.unitGrams, 257.5, accuracy: 0.001, "1 瓶 250 mL × 1.03")
        XCTAssertEqual(f.kcal, 115 * 100 / 257.5, accuracy: 0.001, "存每 100 g")
        XCTAssertEqual(f.unitML, 250, accuracy: 0.001)
        // 1 瓶的热量 = 标签每份
        XCTAssertEqual(f.ingredient(amount: 1).nutrition.calories, 115, accuracy: 0.01)
        var back = LabelEdit(food: f)
        XCTAssertEqual(back.servingGrams, 250, accuracy: 0.001)
        XCTAssertEqual(back.kcal ?? 0, 115, accuracy: 0.001)
        back.setPerServing(false, keepNutrition: true)
        XCTAssertEqual(back.kcal ?? 0, 46, accuracy: 0.001, "每 100 mL")
        // 每 100 mL 标注：每 100 g = 每 100 mL ÷ 密度
        var per100ml = LabelEdit()
        per100ml.liquid = true; per100ml.density = 0.92; per100ml.kcal = 828
        XCTAssertEqual(per100ml.per100Values.kcal, 900, accuracy: 0.001)
    }

    // MARK: 编辑不影响已记录

    func testEditDoesNotChangeLoggedEntriesOrRecipes() throws {
        let ctx = try context()
        let f = CustomFood(name: "鸡胸肉", per100: Per100(kcal: 120, protein: 24, carbs: 0, fat: 2))
        ctx.insert(f)
        var i = f.ingredient(for: .meal); i.amount = 200
        let entry = FoodEntry(date: .now, meal: .lunch, name: i.displayName, ingredients: [i], source: .database)
        ctx.insert(entry)
        var r = f.ingredient(for: .recipe); r.amount = 300
        let recipe = Recipe(name: "鸡胸沙拉", ingredients: [r], servings: 1)
        ctx.insert(recipe)

        var e = LabelEdit(food: f)
        e.kcal = 165; e.protein = 31; e.name = "鸡胸肉（新）"
        e.apply(to: f, kind: .ingredient)
        XCTAssertEqual(f.kcal, 165)
        XCTAssertEqual(entry.calories, 240, accuracy: 0.001, "已记录的保持快照")
        XCTAssertEqual(entry.ingredients[0].per100.kcal, 120)
        XCTAssertEqual(entry.name, "鸡胸肉")
        XCTAssertEqual(recipe.ingredients[0].per100.kcal, 120, "菜谱存的是快照")
        ctx.delete(f)
        XCTAssertEqual(entry.calories, 240, accuracy: 0.001, "删除也不影响")
    }

    // MARK: 切换种类保留隐藏字段

    func testSwitchingKindKeepsHiddenFields() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "豆腐"; e.brand = "某品牌"; e.barcode = "6901234567892"; e.unit = "盒"
        e.perServing = true; e.servingGrams = 300; e.kcal = 246; e.protein = 24; e.carbs = 6; e.fat = 14.4
        e.variant = "北豆腐"; e.commonUnit = "块"; e.commonAmount = 100
        let f = e.makeFood(kind: .product, source: .custom)
        ctx.insert(f)

        // 成品 → 食材：表单显示每 100 g，营养不变；品牌、条码、份量、每份标注都留着
        var asIngredient = LabelEdit(food: f)
        asIngredient.prepare(for: .ingredient)
        XCTAssertFalse(asIngredient.perServing)
        XCTAssertEqual(asIngredient.kcal ?? 0, 82, accuracy: 0.001)
        asIngredient.apply(to: f, kind: .ingredient)
        XCTAssertEqual(f.kind, .ingredient)
        XCTAssertEqual(f.kcal, 82, accuracy: 0.001)
        XCTAssertEqual(f.brand, "某品牌"); XCTAssertEqual(f.barcode, "6901234567892")
        XCTAssertEqual(f.unit, "盒"); XCTAssertEqual(f.unitGrams, 300)
        XCTAssertTrue(f.labelPerServing)
        XCTAssertEqual(f.variant, "北豆腐")
        XCTAssertEqual(f.commonUnit, "块"); XCTAssertEqual(f.commonUnitGrams, 100)
        XCTAssertEqual(f.displayName, "豆腐", "食材不显示品牌")

        // 食材 → 成品：还原每份显示
        var asProduct = LabelEdit(food: f)
        XCTAssertFalse(asProduct.perServing)
        asProduct.prepare(for: .product)
        XCTAssertTrue(asProduct.perServing)
        XCTAssertEqual(asProduct.kcal ?? 0, 246, accuracy: 0.001)
        asProduct.apply(to: f, kind: .product)
        XCTAssertEqual(f.kind, .product)
        XCTAssertEqual(f.displayName, "某品牌 豆腐")
        XCTAssertEqual(f.commonUnit, "块", "食材的常用单位也保留")
        XCTAssertEqual(f.kcal, 82, accuracy: 0.001)
    }

    // MARK: 在哪里出现

    func testWhereFoodsAppear() throws {
        let ctx = try context()
        let egg = CustomFood(name: "土鸡蛋", per100: p); egg.kind = .ingredient
        let tomato = CustomFood(name: "番茄罐头", brand: "甲", per100: p, source: .barcode)
        tomato.kind = .product; tomato.usableAsIngredient = true
        let bar = CustomFood(name: "蛋白棒", brand: "乙", per100: p, source: .label)
        bar.kind = .product; bar.usableAsIngredient = false
        let legacy = CustomFood(name: "饼干", per100: p, source: .label)   // 旧成品：默认可当食材
        let all = [egg, tomato, bar, legacy]
        all.forEach(ctx.insert)

        let meal = CustomFood.sections(all, use: .meal)
        XCTAssertEqual(meal.map(\.kind), [.product, .ingredient], "记一餐：成品在前")
        XCTAssertEqual(Set(meal[0].foods.map(\.name)), ["番茄罐头", "蛋白棒", "饼干"])
        XCTAssertEqual(meal[1].foods.map(\.name), ["土鸡蛋"], "食材也能直接记一餐")

        let recipe = CustomFood.sections(all, use: .recipe)
        XCTAssertEqual(recipe.map(\.kind), [.ingredient])
        XCTAssertEqual(Set(recipe[0].foods.map(\.name)), ["土鸡蛋", "番茄罐头", "饼干"], "不能当食材的蛋白棒不出现在菜谱里")

        XCTAssertEqual(Set(CustomFood.managed(all, tab: .ingredient).map(\.name)), ["土鸡蛋", "番茄罐头", "饼干"])
        XCTAssertEqual(Set(CustomFood.managed(all, tab: .product).map(\.name)), ["番茄罐头", "蛋白棒", "饼干"])

        bar.usableAsIngredient = true
        XCTAssertTrue(CustomFood.sections(all, use: .recipe)[0].foods.contains { $0 === bar })
    }

    // MARK: 默认单位

    func testDefaultUnitPerUse() throws {
        let ctx = try context()
        let cola = CustomFood(name: "可乐", brand: "某", per100: Per100(kcal: 43, protein: 0, carbs: 10.6, fat: 0),
                              unit: "罐", unitGrams: 330, source: .label)
        cola.isLiquid = true
        let chips = CustomFood(name: "薯片", brand: "某", per100: p, unit: "袋", unitGrams: 70, source: .label)
        let egg = CustomFood(name: "土鸡蛋", per100: p); egg.kind = .ingredient
        egg.commonUnit = "个"; egg.commonUnitGrams = 50
        let rice = CustomFood(name: "糙米", per100: p); rice.kind = .ingredient
        [cola, chips, egg, rice].forEach(ctx.insert)

        // 记一餐：成品按每份；食材按常用单位，没有就按克
        XCTAssertEqual(chips.ingredient(for: .meal).unit, "袋")
        XCTAssertEqual(cola.ingredient(for: .meal).unit, "罐")
        XCTAssertEqual(egg.ingredient(for: .meal).unit, "个")
        XCTAssertEqual(rice.ingredient(for: .meal).unit, "g")
        // 菜谱：一律克（液体毫升），份量 / 常用单位放在单位菜单里
        XCTAssertEqual(chips.ingredient(for: .recipe).unit, "g")
        XCTAssertEqual(chips.ingredient(for: .recipe).altUnit, "袋")
        XCTAssertEqual(cola.ingredient(for: .recipe).unit, Ingredient.ml)
        XCTAssertEqual(egg.ingredient(for: .recipe).unit, "g")
        XCTAssertEqual(egg.ingredient(for: .recipe).altUnit, "个")
        // 数量留空，不给建议值
        for f in [cola, chips, egg, rice] {
            XCTAssertEqual(f.ingredient(for: .meal).amount, 0)
            XCTAssertEqual(f.ingredient(for: .recipe).amount, 0)
        }
        // 换成份量单位时按份量克数换算
        var i = chips.ingredient(for: .recipe); i.amount = 140
        i.switchUnit(to: "袋")
        XCTAssertEqual(i.amount, 2, accuracy: 0.001)
    }

    // MARK: 编辑内置食物 = 复制一份自定义

    func testBuiltInCopyAppearsNextToOriginal() throws {
        let ctx = try context()
        let builtIn = try XCTUnwrap(FoodDatabase.named("鸡蛋"))
        let v = try XCTUnwrap(builtIn.variant("水煮"))
        let original = v.per100

        var e = LabelEdit(builtIn: builtIn, variant: v)
        XCTAssertEqual(e.kcal ?? 0, original.kcal, accuracy: 0.001, "按内置数据预填")
        XCTAssertEqual(e.commonUnit, builtIn.unit(for: v))
        e.kcal = 143
        let copy = e.makeFood(kind: .ingredient, source: .custom)
        copy.basedOnBuiltInKey = CustomFood.builtInKey(builtIn.name, v.label)
        ctx.insert(copy)
        XCTAssertEqual(copy.name, "鸡蛋"); XCTAssertEqual(copy.variant, "水煮")

        // 两条都在：内置原样、自定义放在它上方
        let results = FoodDatabase.search("鸡蛋")
        XCTAssertTrue(results.contains { $0.name == "鸡蛋" })
        XCTAssertEqual(FoodDatabase.named("鸡蛋")?.variant("水煮")?.per100, original, "内置数据不变")
        let foods = try ctx.fetch(FetchDescriptor<CustomFood>())
        let grouped = CustomFood.copiesByBuiltIn(foods, shown: results)
        XCTAssertEqual(grouped.byName["鸡蛋"]?.map(\.kcal), [143])
        XCTAssertTrue(grouped.placed.contains(copy.persistentModelID))
        XCTAssertEqual(CustomFood.managed(foods, tab: .ingredient).count, 1, "管理页食材里也列出自定义副本")
        // 原条目不在结果里时副本不放进食物库（由「我的食材」显示）
        XCTAssertTrue(CustomFood.copiesByBuiltIn(foods, shown: FoodDatabase.search("米饭")).byName.isEmpty)

        // 选哪条就按哪条算
        var mine = copy.ingredient(for: .recipe); mine.amount = 100   // 菜谱默认按克
        XCTAssertEqual(mine.nutrition.calories, 143, accuracy: 0.01)
        XCTAssertEqual(builtIn.ingredient(variant: v, amount: 100, inGrams: true).nutrition.calories, original.kcal, accuracy: 0.01)

        // 删掉副本：内置仍在
        ctx.delete(copy)
        let left = try ctx.fetch(FetchDescriptor<CustomFood>())
        XCTAssertTrue(CustomFood.copiesByBuiltIn(left, shown: FoodDatabase.search("鸡蛋")).byName.isEmpty)
        XCTAssertNotNil(FoodDatabase.named("鸡蛋"))
    }
}
