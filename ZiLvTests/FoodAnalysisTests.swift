import XCTest
@testable import ZiLv

/// 食材、成品、自制菜的营养分析（三种标准共用 ProductHealth 的规则）
final class FoodAnalysisTests: XCTestCase {
    private func ing(_ name: String, _ grams: Double, _ p: Per100, _ pairs: [(Micro, Double?)]) -> Ingredient {
        Ingredient(name: name, variant: "", amount: grams, unit: "g", unitGrams: 100, per100: p, source: .custom,
                   extras: Micros.partial(pairs))
    }

    // MARK: 自制菜：食材相加，按熟重折算每 100 g

    func testDishAggregationPer100Cooked() throws {
        let rice = ing("米", 200, Per100(kcal: 350, protein: 7, carbs: 77, fat: 1), [(.sodium, 5), (.sugar, 0.5), (.saturatedFat, 0.2), (.iron, 1)])
        let pork = ing("猪肉", 100, Per100(kcal: 250, protein: 20, carbs: 0, fat: 18), [(.sodium, 60), (.sugar, 0), (.saturatedFat, 6), (.iron, 2)])
        let input = try XCTUnwrap(FoodAnalysisInput.dish(name: "肉饭", ingredients: [rice, pork], cookedWeight: 600))
        let n = input.nutrition
        // 合计：热量 700 + 250 = 950；脂肪 2 + 18 = 20；钠 10 + 60 = 70；饱和脂肪 0.4 + 6 = 6.4 → 每 100 g（熟重 600）
        XCTAssertEqual(n.kcal ?? 0, 950 / 6, accuracy: 0.01)
        XCTAssertEqual(n.fat ?? 0, 20 / 6.0, accuracy: 0.001)
        XCTAssertEqual(n.protein ?? 0, 34 / 6.0, accuracy: 0.001)
        XCTAssertEqual(n.sodiumMg ?? 0, 70 / 6.0, accuracy: 0.001)
        XCTAssertEqual(n.saturatedFat ?? 0, 6.4 / 6, accuracy: 0.001)
        XCTAssertEqual(input.micros[.iron] ?? 0, 4 / 6.0, accuracy: 0.001)
        XCTAssertNil(n.fiber, "都没有纤维数据：不按 0")
        XCTAssertNil(n.serving)
        XCTAssertTrue(input.note?.contains("熟重 600 g") ?? false)
        // 没称熟重：按生食材总重 300 g
        let raw = try XCTUnwrap(FoodAnalysisInput.dish(name: "肉饭", ingredients: [rice, pork], cookedWeight: nil, serving: 250))
        XCTAssertEqual(raw.nutrition.kcal ?? 0, 950 / 3, accuracy: 0.01)
        XCTAssertEqual(raw.nutrition.serving, 250)
        XCTAssertTrue(raw.note?.contains("生食材总重 300 g") ?? false)
        XCTAssertTrue(raw.note?.contains("这一顿 250 g") ?? false)
        // 缺数据的食材提示
        let oil = Ingredient(name: "油", variant: "", amount: 10, unit: "g", unitGrams: 100, per100: Per100(kcal: 900, protein: 0, carbs: 0, fat: 100), source: .custom)
        let partial = try XCTUnwrap(FoodAnalysisInput.dish(name: "x", ingredients: [rice, oil], cookedWeight: nil))
        XCTAssertTrue(partial.note?.contains("部分食材缺少营养素数据") ?? false)
        XCTAssertNil(FoodAnalysisInput.dish(name: "空", ingredients: [], cookedWeight: nil))
        // 三种标准都能分析，规则同成品
        for s in HealthStandard.allCases {
            let r = input.report(standard: s)
            XCTAssertEqual(r.standard, s)
            XCTAssertEqual(r.lights.map(\.nutrient), ProductHealth.lights(n, standard: s).map(\.nutrient))
            XCTAssertFalse(r.hasIngredients)
        }
        XCTAssertNotNil(input.report(standard: .eu).nutriScore)
    }

    // MARK: 内置食物

    func testBuiltInFoodCard() throws {
        let names = ["鸡蛋", "牛奶", "菠菜", "三文鱼", "鸡胸肉", "燕麦"]
        var anyHighlight = false
        for name in names {
            guard let food = FoodDatabase.named(name) else { continue }
            let i = food.ingredient(amount: 100, inGrams: true)
            let input = FoodAnalysisInput.of(i)
            XCTAssertNil(input.ingredientsText)
            for s in HealthStandard.allCases {
                let r = input.report(standard: s)
                XCTAssertFalse(r.lights.isEmpty, "\(name) \(s)")
                if !r.microHighlights.isEmpty { anyHighlight = true }
                for h in r.microHighlights {
                    let ref = try XCTUnwrap(MicroLabelReference.forStandard(s)[h.micro])
                    XCTAssertGreaterThan(h.share, 0)
                    XCTAssertEqual(h.high, h.share >= (s == .fda ? 0.2 : (i.isLiquid ? 0.15 : 0.3)) - 1e-9, "\(name) \(h.micro) \(ref)")
                }
            }
        }
        XCTAssertTrue(anyHighlight, "常见食物至少有一项维生素 / 矿物质达到“来源”")
        // 营养评分类别：按名称判断（油脂）
        if let oil = FoodDatabase.named("橄榄油") {
            XCTAssertEqual(FoodAnalysisInput.of(oil.ingredient(amount: 100, inGrams: true)).report(standard: .eu).nutriCategory, .fats)
        }
    }

    func testMicroHighlightThresholds() {
        var m = Micros()
        m[.calcium] = 120   // 中国 NRV 800 → 15%；欧盟 RI 800 → 15%
        m[.iron] = 4.2      // 中国 15 → 28%；欧盟 14 → 30%
        let n = HealthNutrition(fat: 1, saturatedFat: nil, sugar: nil, sodiumMg: nil, kcal: 100)
        let cn = ProductHealth.microHighlights(m, nutrition: n, standard: .china)
        XCTAssertEqual(cn.map(\.micro), [.calcium, .iron])
        XCTAssertEqual(cn.map(\.high), [false, false])
        XCTAssertEqual(ProductHealth.microHighlights(m, nutrition: n, standard: .eu).map(\.high), [false, true])
        // 液体减半
        var liquid = n; liquid.perML = true
        m[.calcium] = 60
        XCTAssertEqual(ProductHealth.microHighlights(m, nutrition: liquid, standard: .china).first { $0.micro == .calcium }?.share ?? 0, 0.075, accuracy: 1e-9)
        // FDA 按每份：钙 DV 1300，每份 50 g 含 65 mg = 5% 不够；每份 200 g = 20% 为高
        var perServing = n; perServing.serving = 50
        m[.calcium] = 130
        XCTAssertFalse(ProductHealth.microHighlights(m, nutrition: perServing, standard: .fda).contains { $0.micro == .calcium })
        perServing.serving = 200
        XCTAssertEqual(ProductHealth.microHighlights(m, nutrition: perServing, standard: .fda).first { $0.micro == .calcium }?.high, true)
        XCTAssertEqual(ProductHealth.microHighlights(nil, nutrition: n, standard: .eu), [])
    }

    // MARK: 与成品卡片一致

    func testParityWithProductCard() {
        let f = CustomFood(name: "燕麦饼干", per100: Per100(kcal: 450, protein: 8, carbs: 65, fat: 18))
        f.kind = .product
        f.sugar = 22; f.sodiumMg = 400; f.saturatedFat = 8; f.fiber = 6
        f.moreMicros = [.iron: 4, .calcium: 200]
        f.unit = "包"; f.unitGrams = 40
        f.ingredientsText = "配料：燕麦、小麦粉、白砂糖、植物油、食用盐"
        let i = f.ingredient(amount: 1)
        let input = FoodAnalysisInput.of(i)
        XCTAssertEqual(input.nutrition.serving, 40, "当前单位“包”= 40 g")
        for s in HealthStandard.allCases {
            let card = f.healthReport(standard: s)
            let shared = input.report(standard: s)
            XCTAssertEqual(card.lights, shared.lights, s.title)
            XCTAssertEqual(card.reasons.map(\.title), shared.reasons.map(\.title), s.title)
            XCTAssertEqual(card.microHighlights, shared.microHighlights, s.title)
            XCTAssertEqual(card.nutriScore, shared.nutriScore)
            // 中国 / 欧盟按每 100 g：铁 4 mg ≥ 15% 参考值 → 至少是来源；
            // FDA 按每份（这里 1 包 = 40 g）：铁 1.6 mg ≈ 9% DV、钙 80 mg ≈ 6% DV，都不到 10%，不算来源
            if s == .fda { XCTAssertTrue(card.microHighlights.isEmpty, s.title) }
            else { XCTAssertFalse(card.microHighlights.isEmpty, "\(s.title)：铁 4 mg / 100 g 至少是来源") }
        }
        // 记录详情页（成品记录）用同一个输入
        XCTAssertEqual(EntryProductHealthSection.nutrition(i), input.nutrition)
    }
}
