import XCTest
import SwiftData
@testable import ZiLv

/// 液体按毫升：换算、旧数据兼容、标签每 100 毫升 → 液体
@MainActor
final class LiquidUnitTests: XCTestCase {
    private var keep: ModelContainer?
    /// 这些测试按默认的公制毫升
    override func setUp() async throws { UserDefaults.standard.removeObject(forKey: VolumeUnit.defaultsKey) }

    private func ing(_ amount: Double, _ unit: String, density: Double?, kcal: Double = 899) -> Ingredient {
        Ingredient(name: "测试", variant: "", amount: amount, unit: unit, unitGrams: 10,
                   per100: Per100(kcal: kcal, protein: 0, carbs: 0, fat: 99.9), source: .custom, density: density)
    }

    // MARK: 换算

    func testMillilitresConvertWithDensity() {
        let oil = ing(100, Ingredient.ml, density: 0.92)
        XCTAssertTrue(oil.isLiquid)
        XCTAssertEqual(oil.grams, 92, accuracy: 0.001)
        XCTAssertEqual(oil.milliliters ?? 0, 100, accuracy: 0.001)
        XCTAssertEqual(oil.nutrition.calories, 899 * 0.92, accuracy: 0.01)
        XCTAssertEqual(oil.amountText, "100 mL")

        let water = ing(250, Ingredient.ml, density: 1)
        XCTAssertEqual(water.grams, 250, accuracy: 0.001)
    }

    func testSwitchUnitKeepsGrams() {
        var oil = ing(100, Ingredient.ml, density: 0.92)
        oil.switchUnit(to: "g")
        XCTAssertEqual(oil.amount, 92)
        oil.switchUnit(to: Ingredient.ml)
        XCTAssertEqual(oil.amount, 100)
        oil.switchUnit(to: "勺")          // 1 勺 = 10 g
        XCTAssertEqual(oil.amount, 9.2, accuracy: 0.001)
        oil.switchUnit(to: "fl oz")
        XCTAssertEqual(oil.grams, 92, accuracy: 0.6)
        XCTAssertEqual(oil.gramsPerUnit("fl oz"), 29.5735 * 0.92, accuracy: 0.001)
    }

    func testSolidFlOzUnchanged() {
        // 固体（没有密度）的 fl oz 仍按水近似，和以前一致
        let s = ing(1, "fl oz", density: nil)
        XCTAssertFalse(s.isLiquid)
        XCTAssertNil(s.milliliters)
        XCTAssertEqual(s.grams, 29.5735, accuracy: 0.001)
    }

    // MARK: 旧数据兼容

    func testOldIngredientDataDecodesAsSolid() throws {
        // 1.x 版本存下来的 JSON：没有 density 键
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"牛奶","variant":"","amount":1,"unit":"盒","unitGrams":250,
          "per100":{"kcal":61,"protein":3.2,"carbs":4.8,"fat":3.3},"source":"database"},
         {"id":"7F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"米饭","variant":"熟","amount":150,"unit":"g","unitGrams":150,
          "per100":{"kcal":116,"protein":2.6,"carbs":25.9,"fat":0.3},"source":"database","extras":[null,1.5]}]
        """
        let list = Ingredient.decode(Data(json.utf8))
        XCTAssertEqual(list.count, 2)
        XCTAssertNil(list[0].density)
        XCTAssertFalse(list[0].isLiquid)
        XCTAssertEqual(list[0].grams, 250)
        XCTAssertEqual(list[1].grams, 150)
        XCTAssertEqual(list[1].extras?.count, 2)
    }

    func testLiquidRoundTrip() {
        let a = [ing(330, Ingredient.ml, density: 1.04)]
        let b = Ingredient.decode(Ingredient.encode(a))
        XCTAssertEqual(b, a)
        XCTAssertEqual(b[0].density ?? 0, 1.04, accuracy: 0.0001)
    }

    func testRecipeWithLiquidIngredientStoresGrams() throws {
        let c = try ModelContainer(for: Recipe.self, RecipeBatch.self, FoodEntry.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        let oil = ing(20, Ingredient.ml, density: 0.92)
        let rice = FoodDatabase.named("米饭")!.ingredient(amount: 300, inGrams: true)
        let b = RecipeBatch(ingredients: [oil, rice])
        c.mainContext.insert(b)
        // 整锅重量仍是克：20 mL 油 = 18.4 g
        XCTAssertEqual(b.weight, 318.4, accuracy: 0.01)
        XCTAssertEqual(b.ingredients[0].amountText, "20 mL")
    }

    // MARK: 自建食物 / 内置库

    func testCustomFoodLiquid() throws {
        let c = try ModelContainer(for: CustomFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        let f = CustomFood(name: "燕麦奶", per100: Per100(kcal: 46, protein: 1, carbs: 6.6, fat: 1.5), unit: "瓶", unitGrams: 250)
        c.mainContext.insert(f)
        XCTAssertFalse(f.isLiquid, "新属性默认固体（轻量迁移）")
        XCTAssertEqual(f.density, 1)
        XCTAssertNil(f.ingredient().density)
        f.isLiquid = true
        f.density = 1.25
        XCTAssertEqual(f.unitML, 200, accuracy: 0.001)
        XCTAssertEqual(f.servingText, "1瓶 ≈ 200 mL")
        let i = f.ingredient()
        XCTAssertEqual(i.density ?? 0, 1.25, accuracy: 0.001)
        XCTAssertEqual(i.grams, 250)
        XCTAssertEqual(i.milliliters ?? 0, 200, accuracy: 0.001)
    }

    func testBuiltInDrinksAreLiquid() throws {
        let milk = try XCTUnwrap(FoodDatabase.named("牛奶"))
        XCTAssertEqual(milk.density, 1)
        XCTAssertEqual(milk.servingText, "1盒 ≈ 250 mL")
        XCTAssertTrue(milk.ingredient().isLiquid)
        XCTAssertEqual(FoodDatabase.named("食用油")?.density, 0.92)
        XCTAssertNil(FoodDatabase.named("鸡蛋")?.density)
        XCTAssertEqual(FoodDatabase.named("鸡蛋")?.servingText.hasSuffix(" g"), true)
        // 液体表里的名字都要在库里（防止改名后失效）
        for name in FoodDatabase.liquidDensity.keys { XCTAssertNotNil(FoodDatabase.named(name), name) }
    }

    func testAIMillilitreMapping() {
        let mapped = FoodAIAnalyzer.toIngredients([
            AIIngredient(name: "神秘饮料", state: "", amount: 300, unit: "ml", grams: 312,
                         kcalPer100: 40, proteinPer100: 0, carbsPer100: 10, fatPer100: 0),
            AIIngredient(name: "牛奶", state: "", amount: 0, unit: "g", grams: 200,
                         kcalPer100: 0, proteinPer100: 0, carbsPer100: 0, fatPer100: 0)
        ])
        XCTAssertEqual(mapped[0].unit, Ingredient.ml)
        XCTAssertEqual(mapped[0].grams, 312, accuracy: 0.01)
        XCTAssertEqual(mapped[1].unit, Ingredient.ml, "库里的液体按毫升显示")
        XCTAssertEqual(mapped[1].grams, 200, accuracy: 0.01)
    }

    // MARK: 营养标签

    func testLabelPer100mlBecomesLiquid() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表", "项目 每100毫升 NRV%", "能量 284千焦 3%",
                                                   "蛋白质 3.1克 5%", "脂肪 3.7克 6%", "碳水化合物 4.8克 2%", "钠 62毫克 3%"])
        XCTAssertEqual(r.basis, "每100毫升")
        XCTAssertTrue(r.isLiquid)
        let e = LabelEdit(r)
        XCTAssertTrue(e.liquid)
        XCTAssertFalse(e.perServing)
        XCTAssertEqual(e.basisTitle, "每 100 mL")
        // 密度按 1：每 100 mL 的数 = 每 100 g 存储值
        XCTAssertEqual(e.per100Values.protein, 3.1, accuracy: 0.001)

        var solid = LabelReading()
        solid.basis = "每100克"
        XCTAssertFalse(solid.isLiquid)
        solid.basis = "每份 240mL"
        XCTAssertTrue(solid.isLiquid)
    }
}

/// 液体单位设置：公制毫升（默认）/ 美制液量盎司
final class VolumeUnitTests: XCTestCase {
    override func tearDown() { UserDefaults.standard.removeObject(forKey: VolumeUnit.defaultsKey) }

    func testDefaultIsMetric() {
        UserDefaults.standard.removeObject(forKey: VolumeUnit.defaultsKey)
        XCTAssertEqual(VolumeUnit.current, .ml)
        UserDefaults.standard.set("garbage", forKey: VolumeUnit.defaultsKey)
        XCTAssertEqual(VolumeUnit.current, .ml)
        UserDefaults.standard.set(VolumeUnit.flOz.rawValue, forKey: VolumeUnit.defaultsKey)
        XCTAssertEqual(VolumeUnit.current, .flOz)
    }

    func testConversions() {
        XCTAssertEqual(VolumeUnit.flOz.fromML(29.5735), 1, accuracy: 1e-9)
        XCTAssertEqual(VolumeUnit.flOz.toML(8), 236.588, accuracy: 0.001)
        XCTAssertEqual(VolumeUnit.ml.fromML(250), 250)
        XCTAssertEqual(VolumeUnit.ml.text(250), "250 mL")
        XCTAssertEqual(VolumeUnit.flOz.text(355), "12 fl oz")
        XCTAssertEqual(VolumeUnit.flOz.text(250), "8.5 fl oz")
        XCTAssertEqual(VolumeUnit.flOz.symbol, "fl oz")
        XCTAssertEqual(VolumeUnit.ml.symbol, Ingredient.ml)
        // 体积单位名和 Ingredient 的换算一致：1 fl oz 牛奶 = 29.57 mL × 密度
        let milk = Ingredient(name: "奶", variant: "", amount: 1, unit: VolumeUnit.flOz.symbol, unitGrams: 250,
                              per100: Per100(kcal: 61, protein: 3, carbs: 5, fat: 3), source: .custom, density: 1.03)
        XCTAssertEqual(milk.milliliters ?? 0, 29.5735, accuracy: 0.001)
    }

    func testDisplayFollowsSetting() {
        UserDefaults.standard.set(VolumeUnit.flOz.rawValue, forKey: VolumeUnit.defaultsKey)
        XCTAssertEqual(FoodDatabase.named("可乐")?.servingText, "1罐 ≈ 11.2 fl oz")
        // AI 给克数的库内液体按设置的体积单位显示，克数不变
        let mapped = FoodAIAnalyzer.toIngredients([
            AIIngredient(name: "牛奶", state: "", amount: 0, unit: "g", grams: 240,
                         kcalPer100: 0, proteinPer100: 0, carbsPer100: 0, fatPer100: 0)])
        XCTAssertEqual(mapped[0].unit, "fl oz")
        XCTAssertEqual(mapped[0].grams, 240, accuracy: 1.5)
        UserDefaults.standard.removeObject(forKey: VolumeUnit.defaultsKey)
        XCTAssertEqual(FoodDatabase.named("可乐")?.servingText, "1罐 ≈ 330 mL")
    }
}
