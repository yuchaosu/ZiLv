import XCTest
@testable import ZiLv

/// 1.2 起的全部维生素、矿物质：模型、单位、参考值、成分表识别、nil 与 0、旧数据兼容
final class AllMicronutrientsTests: XCTestCase {
    private let newOnes: [Micro] = [.thiamin, .riboflavin, .niacin, .vitaminB6, .pantothenicAcid, .biotin, .choline, .vitaminK,
                                    .phosphorus, .selenium, .iodine, .copper, .manganese, .chromium, .molybdenum, .fluoride, .chloride]

    // MARK: 模型

    func testStorageOrderIsAppendOnly() {
        // 旧数据（数组下标）依赖这个顺序：前 16 项不能动
        XCTAssertEqual(Micro.folate.rawValue, 15)
        XCTAssertEqual(Micro.thiamin.rawValue, 16)
        XCTAssertEqual(Micro.chloride.rawValue, Micro.allCases.count - 1)
        XCTAssertEqual(Micro.allCases.count, 33)
    }

    func testEveryNutrientHasNamesUnitsAndGroup() {
        for m in Micro.allCases {
            XCTAssertFalse(m.title.isEmpty)
            XCTAssertFalse(m.englishName.isEmpty)
            XCTAssertTrue(["g", "mg", "μg"].contains(m.unit), m.title)
        }
        XCTAssertEqual(Set(Micro.allCases.map(\.key)).count, Micro.allCases.count)
        // 维生素、矿物质各 14 项，不重不漏
        XCTAssertEqual(Micro.vitamins.count, 14)
        XCTAssertEqual(Micro.minerals.count, 14)
        XCTAssertEqual(Set(Micro.additional).count, Micro.additional.count)
        XCTAssertEqual(Set(Micro.additional), Set(Micro.allCases.filter { !Micro.dedicatedOnCustomFood.contains($0) }))
        XCTAssertTrue(Micro.vitamins.allSatisfy { $0.group == .vitamin })
        XCTAssertTrue(Micro.minerals.allSatisfy { $0.group == .mineral })
        XCTAssertEqual(Set(Micro.displayOrder), Set(Micro.allCases))
        XCTAssertEqual(Micro.displayOrder.count, Micro.allCases.count)
        // 单位
        for m in [Micro.biotin, .vitaminK, .selenium, .iodine, .chromium, .molybdenum] { XCTAssertEqual(m.unit, "μg", m.title) }
        for m in [Micro.thiamin, .riboflavin, .niacin, .vitaminB6, .pantothenicAcid, .choline, .phosphorus, .copper,
                  .manganese, .fluoride, .chloride] { XCTAssertEqual(m.unit, "mg", m.title) }
        XCTAssertEqual(Micro.thiamin.formTitle, "维生素 B1（硫胺素）")
        XCTAssertEqual(Micro.selenium.formTitle, "硒")
    }

    // MARK: 参考摄入量

    func testReferenceCoversEverything() {
        for std in HealthStandard.allCases {
            for sex in [Sex.male, .female] {
                for age in [20, 35, 55, 68, 80] {
                    let t = MicroReference.targets(sex: sex, age: age, kcal: 2000, standard: std)
                    XCTAssertEqual(Set(t.keys), Set(Micro.allCases).subtracting(std == .eu ? [.chromium] : []), "\(std) \(sex) \(age)")  // EFSA 没有铬的 DRV
                    for (m, x) in t {
                        XCTAssertGreaterThan(x.value, 0, m.title)
                        if let u = x.upper { XCTAssertGreaterThan(u, x.value, "\(m.title) UL 应高于推荐量") }
                    }
                }
            }
        }
    }

    func testUSReferenceValues() {
        let m = MicroReference.targets(sex: .male, age: 30, kcal: 2400, standard: .fda)
        XCTAssertEqual(m[.thiamin]?.value, 1.2)
        XCTAssertEqual(m[.riboflavin]?.value, 1.3)
        XCTAssertEqual(m[.niacin]?.value, 16)
        XCTAssertNil(m[.niacin]?.upper, "烟酸 UL 只针对补充剂")
        XCTAssertEqual(m[.vitaminB6]?.value, 1.3)
        XCTAssertEqual(m[.choline]?.value, 550)
        XCTAssertEqual(m[.choline]?.upper, 3500)
        XCTAssertEqual(m[.vitaminK]?.value, 120)
        XCTAssertEqual(m[.phosphorus]?.upper, 4000)
        XCTAssertEqual(m[.selenium]?.value, 55)
        XCTAssertEqual(m[.iodine]?.upper, 1100)
        XCTAssertEqual(m[.copper]?.value, 0.9)
        XCTAssertEqual(m[.chromium]?.value, 35)
        XCTAssertEqual(m[.molybdenum]?.value, 45)
        XCTAssertEqual(m[.fluoride]?.value, 4)
        XCTAssertEqual(m[.chloride]?.value, 2300)
        let f75 = MicroReference.targets(sex: .female, age: 75, kcal: 1800, standard: .fda)
        XCTAssertEqual(f75[.vitaminB6]?.value, 1.5)
        XCTAssertEqual(f75[.chromium]?.value, 20)
        XCTAssertEqual(f75[.chloride]?.value, 1800)
        XCTAssertEqual(f75[.phosphorus]?.upper, 3000)
        XCTAssertEqual(f75[.vitaminK]?.value, 90)
    }

    func testChinaReferenceValues() {
        let m = MicroReference.targets(sex: .male, age: 30, kcal: 2400, standard: .china)
        XCTAssertEqual(m[.thiamin]?.value, 1.4)
        XCTAssertEqual(m[.riboflavin]?.value, 1.4)
        XCTAssertEqual(m[.vitaminB6]?.value, 1.4)
        XCTAssertEqual(m[.pantothenicAcid]?.value, 5)
        XCTAssertEqual(m[.biotin]?.value, 40)
        XCTAssertEqual(m[.vitaminK]?.value, 80)
        XCTAssertEqual(m[.selenium]?.value, 60)
        XCTAssertEqual(m[.selenium]?.upper, 400)
        XCTAssertEqual(m[.iodine]?.value, 120)
        XCTAssertEqual(m[.iodine]?.upper, 600)
        XCTAssertEqual(m[.copper]?.value, 0.8)
        XCTAssertEqual(m[.fluoride]?.value, 1.5)
        let f = MicroReference.targets(sex: .female, age: 30, kcal: 1800, standard: .china)
        XCTAssertEqual(f[.thiamin]?.value, 1.2)
        XCTAssertEqual(f[.riboflavin]?.value, 1.2)
        XCTAssertEqual(f[.choline]?.value, 380)
        XCTAssertEqual(m[.molybdenum]?.value, 25)
        XCTAssertEqual(m[.manganese]?.value, 4.5)
        XCTAssertEqual(f[.manganese]?.value, 4.0)
        XCTAssertEqual(m[.chromium]?.value, 35)
        XCTAssertEqual(m[.phosphorus]?.value, 710)
        XCTAssertEqual(m[.niacin]?.value, 15)
        XCTAssertNil(m[.niacin]?.upper)
        let m70 = MicroReference.targets(sex: .male, age: 70, kcal: 2000, standard: .china)
        XCTAssertEqual(m70[.phosphorus]?.value, 680)
        XCTAssertEqual(m70[.phosphorus]?.upper, 3000)
        XCTAssertEqual(m70[.chloride]?.value, 2200)
        XCTAssertEqual(m70[.vitaminA]?.value, 730)
        XCTAssertEqual(m70[.vitaminB6]?.value, 1.6)
        XCTAssertEqual(m70[.chromium]?.value, 30)
        let f80 = MicroReference.targets(sex: .female, age: 80, kcal: 1600, standard: .china)
        XCTAssertEqual(f80[.copper]?.value, 0.7)
        XCTAssertEqual(f80[.magnesium]?.value, 300)
        XCTAssertEqual(f80[.vitaminA]?.value, 600)
    }

    // MARK: 单位换算、NRV / DV

    func testUnitConversionForNewItems() {
        typealias X = NutrientKeywordExtractor
        XCTAssertEqual(X.microAmount(.selenium, .init(number: 0.05, unit: .mg))!, 50, accuracy: 1e-9)
        XCTAssertEqual(X.microAmount(.copper, .init(number: 900, unit: .ug))!, 0.9, accuracy: 1e-9)
        XCTAssertEqual(X.microAmount(.chloride, .init(number: 0.5, unit: .g))!, 500, accuracy: 1e-9)
        XCTAssertEqual(X.microAmount(.vitaminK, .init(number: 80, unit: .ug))!, 80, accuracy: 1e-9)
        XCTAssertEqual(X.microAmount(.biotin, .init(number: 0.03, unit: .mg))!, 30, accuracy: 1e-9)
        XCTAssertNil(X.microAmount(.vitaminK, .init(number: 100, unit: .iu)))
    }

    func testLabelReferenceTables() {
        let nrv = MicroLabelReference.chinaNRV, dv = MicroLabelReference.fdaDV
        // GB 28050-2025 附录 A：铬、钼、氯没有 NRV；FDA 2016：氟没有 DV
        XCTAssertEqual(Set(nrv.keys), Set(Micro.additional).subtracting([.chromium, .molybdenum, .chloride]))
        XCTAssertEqual(Set(dv.keys), Set(Micro.additional).subtracting([.fluoride]))
        XCTAssertEqual(nrv[.thiamin], 1.4); XCTAssertEqual(nrv[.phosphorus], 700); XCTAssertEqual(nrv[.selenium], 60)
        XCTAssertEqual(nrv[.copper], 0.8); XCTAssertEqual(nrv[.manganese], 3); XCTAssertEqual(nrv[.choline], 500)
        XCTAssertEqual(dv[.thiamin], 1.2); XCTAssertEqual(dv[.phosphorus], 1250); XCTAssertEqual(dv[.chromium], 35)
        XCTAssertEqual(dv[.chloride], 2300); XCTAssertEqual(dv[.copper], 0.9); XCTAssertEqual(dv[.vitaminK], 120)
    }

    func testChinaNRVPercentOnlyForNewItems() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每100克 营养素参考值%",
            "能量 1500千焦 18%", "蛋白质 10.0克 17%", "脂肪 5.0克 8%", "碳水化合物 70.0克 23%", "钠 200毫克 10%",
            "维生素B1 50%", "维生素B2 25%", "烟酸 10%", "磷 20%", "硒 10%", "锰 30%",
        ])
        XCTAssertEqual(r.micros[.thiamin]!, 0.7, accuracy: 1e-9)       // 50% × 1.4 mg
        XCTAssertEqual(r.micros[.riboflavin]!, 0.35, accuracy: 1e-9)   // 25% × 1.4 mg
        XCTAssertEqual(r.micros[.niacin]!, 1.4, accuracy: 1e-9)        // 10% × 14 mg
        XCTAssertEqual(r.micros[.phosphorus]!, 140, accuracy: 1e-9)    // 20% × 700 mg
        XCTAssertEqual(r.micros[.selenium]!, 6, accuracy: 1e-9)        // 10% × 60 μg（GB 28050-2025）
        XCTAssertEqual(r.micros[.manganese]!, 0.9, accuracy: 1e-9)     // 30% × 3 mg
        XCTAssertTrue(r.microsFromPercent.isSuperset(of: [.thiamin, .phosphorus, .selenium]))
        XCTAssertEqual(r.sodiumMg, 200)
    }

    func testUSPercentOnlyForNewItems() {
        let r = NutritionLabelParser.parse(lines: [
            "Nutrition Facts", "Serving size 1 bar (50g)", "Calories 200",
            "Total Fat 8g 10%", "Sodium 100mg 4%", "Total Carbohydrate 25g 9%", "Protein 8g",
            "Thiamin 25%", "Niacin 10%", "Vitamin B6 20%", "Choline 10%", "Chromium 50%", "Molybdenum 20%", "Chloride 5%",
        ])
        let k = 100.0 / 50
        XCTAssertEqual(r.micros[.thiamin]!, 0.25 * 1.2 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.niacin]!, 0.10 * 16 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.vitaminB6]!, 0.20 * 1.7 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.choline]!, 0.10 * 550 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.chromium]!, 0.50 * 35 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.molybdenum]!, 0.20 * 45 * k, accuracy: 1e-9)
        XCTAssertEqual(r.micros[.chloride]!, 0.05 * 2300 * k, accuracy: 1e-9)
        XCTAssertTrue(r.warnings.contains { $0.contains("每日参考值") })
    }

    // MARK: 成分表识别

    func testChineseLabelAllNewItems() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每100克 NRV%",
            "能量 1800千焦 21%", "蛋白质 20.0克 33%", "脂肪 8.0克 13%", "碳水化合物 60.0克 20%", "钠 300毫克 15%",
            "维生素B1 0.70毫克 50%", "维生素B2 0.70mg 50%", "烟酸 7.0mg 50%", "维生素B6 0.70毫克 50%",
            "泛酸 2.5毫克 50%", "生物素 15微克 50%", "胆碱 90毫克 20%", "维生素K1 40μg 50%",
            "磷 350毫克 50%", "硒 25微克 50%", "碘 75μg 50%", "铜 0.45毫克 30%", "锰 0.9mg 30%", "氟 0.3毫克 30%",
            "铬 10微克", "钼 15μg", "氯 400毫克",
        ])
        let m = r.micros
        XCTAssertEqual(m[.thiamin], 0.7)
        XCTAssertEqual(m[.riboflavin], 0.7)
        XCTAssertEqual(m[.niacin], 7)
        XCTAssertEqual(m[.vitaminB6], 0.7)
        XCTAssertEqual(m[.pantothenicAcid], 2.5)
        XCTAssertEqual(m[.biotin], 15)
        XCTAssertEqual(m[.choline], 90)
        XCTAssertEqual(m[.vitaminK], 40)
        XCTAssertEqual(m[.phosphorus], 350)
        XCTAssertEqual(m[.selenium], 25)
        XCTAssertEqual(m[.iodine], 75)
        XCTAssertEqual(m[.copper], 0.45)
        XCTAssertEqual(m[.manganese], 0.9)
        XCTAssertEqual(m[.fluoride], 0.3)
        XCTAssertEqual(m[.chromium], 10)
        XCTAssertEqual(m[.molybdenum], 15)
        XCTAssertEqual(m[.chloride], 400)
        XCTAssertTrue(r.microsFromPercent.isEmpty)
        XCTAssertEqual(r.sodiumMg, 300)
        XCTAssertEqual(r.per100.protein, 20)
        // 保存到表单：全部带过去
        let e = LabelEdit(r)
        for x in newOnes { XCTAssertNotNil(e.moreMicros[x], x.title) }
    }

    func testChineseSynonyms() {
        let x = NutrientKeywordExtractor.extract(lines: [
            "硫胺素 0.3mg", "核黄素 0.2mg", "尼克酸 3.0mg", "烟酰胺 9mg",
        ])
        XCTAssertEqual(x.micros[.thiamin], 0.3)
        XCTAssertEqual(x.micros[.riboflavin], 0.2)
        XCTAssertEqual(x.micros[.niacin], 3, "取第一个")
    }

    func testUSLabelAllNewItems() {
        let r = NutritionLabelParser.parse(lines: [
            "Nutrition Facts", "Serving size 1 cup (100g)", "Calories 120",
            "Total Fat 2g 3%", "Sodium 50mg 2%", "Total Carbohydrate 20g 7%", "Protein 5g",
            "Thiamin 0.3mg 25%", "Riboflavin 0.26mg 20%", "Niacin 3.2mg 20%", "Vitamin B6 0.34mg 20%",
            "Pantothenic Acid 1mg 20%", "Biotin 6mcg 20%", "Choline 55mg 10%", "Vitamin K 24mcg 20%",
            "Phosphorus 250mg 20%", "Selenium 11mcg 20%", "Iodine 30mcg 20%", "Copper 0.18mg 20%",
            "Manganese 0.46mg 20%", "Chromium 7mcg 20%", "Molybdenum 9mcg 20%", "Chloride 115mg 5%",
        ])
        XCTAssertEqual(r.format, "美国 Nutrition Facts")
        let m = r.micros
        XCTAssertEqual(m[.thiamin]!, 0.3, accuracy: 1e-9)
        XCTAssertEqual(m[.riboflavin]!, 0.26, accuracy: 1e-9)
        XCTAssertEqual(m[.niacin]!, 3.2, accuracy: 1e-9)
        XCTAssertEqual(m[.vitaminB6]!, 0.34, accuracy: 1e-9)
        XCTAssertEqual(m[.pantothenicAcid]!, 1, accuracy: 1e-9)
        XCTAssertEqual(m[.biotin]!, 6, accuracy: 1e-9)
        XCTAssertEqual(m[.choline]!, 55, accuracy: 1e-9)
        XCTAssertEqual(m[.vitaminK]!, 24, accuracy: 1e-9)
        XCTAssertEqual(m[.phosphorus]!, 250, accuracy: 1e-9)
        XCTAssertEqual(m[.selenium]!, 11, accuracy: 1e-9)
        XCTAssertEqual(m[.iodine]!, 30, accuracy: 1e-9)
        XCTAssertEqual(m[.copper]!, 0.18, accuracy: 1e-9)
        XCTAssertEqual(m[.manganese]!, 0.46, accuracy: 1e-9)
        XCTAssertEqual(m[.chromium]!, 7, accuracy: 1e-9)
        XCTAssertEqual(m[.molybdenum]!, 9, accuracy: 1e-9)
        XCTAssertEqual(m[.chloride]!, 115, accuracy: 1e-9)
        XCTAssertTrue(r.microsFromPercent.isEmpty)
    }

    /// 配料表里的「氯化钠」「磷酸氢钙」「磷脂」「泛酸钙」不是营养素
    func testIngredientSaltsNotNutrients() {
        let r = NutritionLabelParser.parse(lines: [
            "配料：小麦粉、氯化钠、磷酸氢钙、大豆磷脂、D-泛酸钙",
            "营养成分表", "项目 每100克 NRV%", "能量 1700千焦 20%", "蛋白质 9.0克 15%", "脂肪 12.0克 20%",
            "碳水化合物 70.0克 23%", "钠 250毫克 13%",
        ])
        XCTAssertNil(r.micros[.chloride])
        XCTAssertNil(r.micros[.phosphorus])
        XCTAssertNil(r.micros[.pantothenicAcid])
        XCTAssertNil(r.micros[.calcium])
        XCTAssertEqual(r.sodiumMg, 250)
    }

    /// 不合理的数值（远超参考值）去掉；没有 NRV 的项按 FDA DV 判断
    func testSanitizeNewItems() {
        var r = LabelReading()
        r.micros = [.selenium: 50_000, .chromium: 100_000, .copper: 1]
        NutritionLabelParser.sanitize(&r)
        XCTAssertNil(r.micros[.selenium])
        XCTAssertNil(r.micros[.chromium])
        XCTAssertEqual(r.micros[.copper], 1)
    }

    // MARK: nil 与 0、合计

    private func ing(_ grams: Double, _ pairs: [(Micro, Double?)]) -> Ingredient {
        Ingredient(name: "测试", variant: "", amount: grams, unit: "g", unitGrams: 100,
                   per100: Per100(kcal: 100, protein: 5, carbs: 10, fat: 3), source: .custom, extras: Micros.partial(pairs))
    }

    func testNilIsNotZero() {
        let a = ing(100, [(.selenium, 0), (.calcium, 10)])
        let b = ing(100, [(.calcium, 20)])
        let m = [a, b].totalMicros
        XCTAssertEqual(m[.selenium], 0, "标了 0 就是 0")
        XCTAssertNil(m[.iodine], "都没有数据 = nil，不是 0")
        XCTAssertEqual(m[.calcium]!, 30, accuracy: 1e-9)
        let c = ing(200, [(.choline, 50), (.vitaminK, 10)])
        let total = [a, c].totalMicros
        XCTAssertEqual(total[.choline]!, 100, accuracy: 1e-9)
        XCTAssertEqual(total[.vitaminK]!, 20, accuracy: 1e-9)
        XCTAssertNil(total[.chromium])
    }

    @MainActor
    func testRecipeBatchSumsNewItems() {
        let batch = RecipeBatch(ingredients: [ing(300, [(.phosphorus, 100)]), ing(200, [(.phosphorus, 50), (.selenium, 10)])],
                                cookedWeight: 400, cookedAt: .now)
        // 吃 100 g = 整锅 1/4
        let eaten = batch.ingredients.map { $0.scaled(100 / batch.weight) }
        let m = eaten.totalMicros
        XCTAssertEqual(m[.phosphorus]!, (300 + 100) / 4, accuracy: 1e-9)
        XCTAssertEqual(m[.selenium]!, 20 / 4, accuracy: 1e-9)
    }

    // MARK: 内置表

    func testBuiltInTableHasNewNutrients() throws {
        let rice = try XCTUnwrap(MicronutrientTable.per100["米饭|熟"])
        XCTAssertEqual(rice.count, Micro.allCases.count)
        XCTAssertNotNil(rice[Micro.thiamin.rawValue])
        XCTAssertNotNil(rice[Micro.phosphorus.rawValue])
        XCTAssertNotNil(rice[Micro.selenium.rawValue])
        // 来源里没有的（生物素、碘、铬、钼、氯）是 nil，不是 0
        for m in [Micro.biotin, .iodine, .chromium, .molybdenum, .chloride] { XCTAssertNil(rice[m.rawValue], m.title) }
        let i = Ingredient(name: "米饭", variant: "熟", amount: 200, unit: "g", unitGrams: 100,
                           per100: Per100(kcal: 1, protein: 0, carbs: 0, fat: 0), source: .database)
        XCTAssertEqual(i.micros[.phosphorus]!, rice[Micro.phosphorus.rawValue]! * 2, accuracy: 1e-9)
        XCTAssertNil(i.micros[.iodine])
    }

    // MARK: 旧数据

    func testOldExtrasArrayDecodesWithNewItemsNil() throws {
        // 1.1 存的食材：extras 只有 16 项
        let old = (0..<16).map { _ in "null" }.enumerated().map { $0.offset == 6 ? "120" : $0.element }.joined(separator: ",")
        let json = #"[{"id":"7C0D0E2A-1F6B-4E4B-9C6E-1D1E2F3A4B5C","name":"自制","variant":"","amount":100,"unit":"g","unitGrams":100,"per100":{"kcal":100,"protein":1,"carbs":1,"fat":1},"source":"custom","extras":["#
            + old + "]}]"
        let list = Ingredient.decode(Data(json.utf8))
        XCTAssertEqual(list.count, 1)
        let m = list[0].micros
        XCTAssertEqual(m[.calcium], 120)
        for x in newOnes { XCTAssertNil(m[x], x.title) }
        // 重新保存后再读：新项仍是 nil
        let back = Ingredient.decode(Ingredient.encode(list))
        XCTAssertEqual(back[0].micros[.calcium], 120)
        XCTAssertNil(back[0].micros[.selenium])
    }

    func testOldMicrosDataDecodesAndNewKeysRoundTrip() {
        let f = CustomFood(name: "旧食物", per100: Per100(kcal: 100, protein: 1, carbs: 1, fat: 1))
        f.microsData = Data(#"{"calcium":50,"vitaminC":12}"#.utf8)
        XCTAssertEqual(f.moreMicros, [.calcium: 50, .vitaminC: 12])
        var m = f.moreMicros
        m[.selenium] = 8; m[.iodine] = 0
        f.moreMicros = m
        XCTAssertEqual(f.moreMicros[.selenium], 8)
        XCTAssertEqual(f.moreMicros[.iodine], 0)
        XCTAssertNil(f.moreMicros[.chromium])
        let row = f.ingredient(amount: 1).micros100!
        XCTAssertEqual(row[.selenium], 8)
        XCTAssertEqual(row[.iodine], 0)
        XCTAssertNil(row[.chromium])
    }

    // MARK: 导出

    @MainActor
    func testFoodsCSVIncludesAllMicros() {
        let e = FoodEntry(date: .now, meal: .lunch, name: "测试", ingredients: [ing(100, [(.selenium, 12), (.calcium, 30)])], source: .recipe)
        let csv = BackupService.foodsCSV([e])
        let lines = csv.split(separator: "\n").map(String.init)
        XCTAssertTrue(lines[0].contains("硒(μg)"))
        XCTAssertTrue(lines[0].contains("维生素 B1(mg)"))
        XCTAssertTrue(lines[0].contains("氯(mg)"))
        let header = lines[0].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let row = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(header.count, row.count)
        XCTAssertEqual(row[header.firstIndex(of: "硒(μg)")!], "12")
        XCTAssertEqual(row[header.firstIndex(of: "碘(μg)")!], "", "没有数据留空")
    }
}
