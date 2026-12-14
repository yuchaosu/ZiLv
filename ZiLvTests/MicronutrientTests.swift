import XCTest
@testable import ZiLv

final class MicronutrientTests: XCTestCase {
    private func ing(_ grams: Double, extras: [Double?]? = nil, source: IngredientSource = .custom, name: String = "测试") -> Ingredient {
        Ingredient(name: name, variant: "", amount: grams, unit: "g", unitGrams: 100,
                   per100: Per100(kcal: 100, protein: 5, carbs: 10, fat: 3), source: source, extras: extras)
    }

    func testPartialExtrasScaleAndSum() {
        let a = ing(200, extras: Micros.partial([(.sodium, 400), (.fiber, 2)]))
        let b = ing(50, extras: Micros.partial([(.sodium, 100), (.calcium, 120)]))
        let m = [a, b].totalMicros
        XCTAssertEqual(m[.sodium]!, 850, accuracy: 0.001)   // 800 + 50
        XCTAssertEqual(m[.fiber]!, 4, accuracy: 0.001)
        XCTAssertEqual(m[.calcium]!, 60, accuracy: 0.001)
        XCTAssertNil(m[.vitaminC])
        XCTAssertEqual(m.unknownGrams, 0)
    }

    func testUnknownIngredientCountsGramsNotZeros() {
        let known = ing(100, extras: Micros.partial([(.sodium, 300)]))
        let unknown = ing(80, source: .photoAI)
        let m = [known, unknown].totalMicros
        XCTAssertEqual(m[.sodium]!, 300, accuracy: 0.001)
        XCTAssertEqual(m.unknownGrams, 80, accuracy: 0.001)
    }

    func testNegativeExtrasMeanUnknown() {
        let food = CustomFood(name: "饼干", per100: Per100(kcal: 433, protein: 9, carbs: 68, fat: 14), sodiumMg: 720, sugar: -1)
        let m = food.ingredient(amount: 1).micros100!
        XCTAssertEqual(m[.sodium], 720)
        XCTAssertNil(m[.sugar])
    }

    func testOldEncodedIngredientsStillDecode() throws {
        // 1.0 / 1.1 存下来的食材没有 extras 字段
        let json = #"[{"id":"7C0D0E2A-1F6B-4E4B-9C6E-1D1E2F3A4B5C","name":"鸡蛋","variant":"水煮","amount":2,"unit":"颗","unitGrams":50,"per100":{"kcal":151,"protein":12.8,"carbs":1.1,"fat":10.5},"source":"database"}]"#
        let list = Ingredient.decode(Data(json.utf8))
        XCTAssertEqual(list.count, 1)
        XCTAssertNil(list[0].extras)
        XCTAssertEqual(list[0].grams, 100)
    }

    func testDatabaseIngredientsUseGeneratedTable() throws {
        guard let (key, row) = MicronutrientTable.per100.first else { throw XCTSkip("营养素表为空") }
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let i = Ingredient(name: parts[0], variant: parts[1], amount: 200, unit: "g", unitGrams: 100,
                           per100: Per100(kcal: 1, protein: 0, carbs: 0, fat: 0), source: .database)
        XCTAssertEqual(i.micros[.sodium]!, row[Micro.sodium.rawValue]! * 2, accuracy: 0.001)
    }

    func testEveryDatabaseVariantHasMicronutrients() throws {
        try XCTSkipIf(MicronutrientTable.per100.isEmpty, "营养素表为空")
        var missing: [String] = []
        // 原有条目查营养素表；成分表导入的条目自带数值（见 CFCTImportTests）
        for f in FoodDatabase.original {
            for v in f.variants where MicronutrientTable.per100["\(f.name)|\(v.label)"] == nil { missing.append("\(f.name)|\(v.label)") }
        }
        XCTAssertTrue(missing.isEmpty, "缺少：\(missing)")
        for (k, row) in MicronutrientTable.per100 {
            XCTAssertEqual(row.count, Micro.allCases.count, k)
            XCTAssertTrue(row.allSatisfy { $0.map { $0 >= 0 && $0.isFinite } ?? true }, k)
            // 原有 16 项（成分表 / USDA 都有）每个食物都有数据
            XCTAssertTrue(row.prefix(16).allSatisfy { $0 != nil }, k)
        }
    }

    func testReferenceValues() {
        let cnM = MicroReference.targets(sex: .male, age: 30, kcal: 2400, standard: .china)
        XCTAssertEqual(cnM[.calcium]?.value, 800)
        XCTAssertEqual(cnM[.iron]?.value, 12)
        XCTAssertEqual(cnM[.sodium]?.isLimit, true)
        let usF = MicroReference.targets(sex: .female, age: 30, kcal: 1800, standard: .fda)
        XCTAssertEqual(usF[.iron]?.value, 18)
        XCTAssertEqual(usF[.fiber]?.value, 25)   // 14 g / 1000 千卡
        let usF60 = MicroReference.targets(sex: .female, age: 60, kcal: 1800, standard: .fda)
        XCTAssertEqual(usF60[.calcium]?.value, 1200)
        XCTAssertEqual(usF60[.iron]?.value, 8)
        XCTAssertEqual(Set(cnM.keys), Set(Micro.allCases))
    }

    @MainActor
    func testEntryMicrosFollowPortion() throws {
        let e = FoodEntry(date: .now, meal: .lunch, name: "测试", ingredients: [ing(100, extras: Micros.partial([(.calcium, 50)]))], source: .recipe)
        XCTAssertEqual(e.micros[.calcium]!, 50, accuracy: 0.001)
        e.ingredients = e.ingredients.map { var i = $0; i.amount *= 3; return i }
        XCTAssertEqual(e.micros[.calcium]!, 150, accuracy: 0.001)
        XCTAssertEqual(e.calories, 300, accuracy: 0.001)
        let manual = FoodEntry(meal: .lunch, name: "手动", grams: 250, calories: 300, protein: 0, carbs: 0, fat: 0, source: .manual)
        XCTAssertEqual(manual.micros.unknownGrams, 250)
    }

    func testGlycemicKeysMatchBuiltInFoods() {
        for key in GlycemicIndex.table.keys {
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard let food = FoodDatabase.named(parts[0]), food.name == parts[0] else { XCTFail("没有这个食物：\(key)"); continue }
            if parts.count == 2 { XCTAssertNotNil(food.variant(parts[1]), "没有这个状态：\(key)") }
        }
        for v in GlycemicIndex.table.values { XCTAssertTrue((10...110).contains(v.gi), v.reference) }
    }

    func testGlycemicLoad() throws {
        let rice = try XCTUnwrap(FoodDatabase.named("米饭")).ingredient(amount: 150, inGrams: true)   // 熟米饭 150 g
        XCTAssertEqual(rice.glycemic?.gi, 82)
        let load = GlycemicLoad([rice])
        // 碳水 25.9 × 1.5 ≈ 38.9 g（减去纤维），GL ≈ 82 × 38.9 / 100 ≈ 31.9
        XCTAssertEqual(load.gl, 82 * rice.availableCarbs / 100, accuracy: 0.01)
        XCTAssertGreaterThan(load.gl, 25)
        XCTAssertEqual(GlycemicIndex.glLevel(load.gl), .high)
        // 胡萝卜按状态区分
        let carrot = try XCTUnwrap(FoodDatabase.named("胡萝卜"))
        XCTAssertEqual(carrot.ingredient(variant: carrot.variant("水煮")).glycemic?.gi, 39)
        XCTAssertEqual(carrot.ingredient(variant: carrot.variant("生")).glycemic?.gi, 71)
        // 没有 GI 的高碳水食材单独统计，不计入 GL
        let other = Ingredient(name: "自制饼", variant: "", amount: 100, unit: "g", unitGrams: 100,
                               per100: Per100(kcal: 300, protein: 5, carbs: 60, fat: 5), source: .custom)
        let mixed = GlycemicLoad([rice, other])
        XCTAssertEqual(mixed.gl, load.gl, accuracy: 0.01)
        XCTAssertEqual(mixed.uncoveredCarbs, 60, accuracy: 0.01)
        XCTAssertNil(GlycemicLoad([other]).gi)
    }
}
