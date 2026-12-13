import XCTest
@testable import ZiLv

/// 成分表里的维生素、矿物质：中国 NRV% / 美国 %DV、各种单位与 OCR 噪声
final class LabelMicroTests: XCTestCase {
    /// 中国营养成分表：含量 + NRV%（按每 100 克，不换算）
    func testChinaWithAmounts() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每100克 NRV%",
            "能量 1800千焦 21%", "蛋白质 20.0克 33%", "脂肪 8.0克 13%", "碳水化合物 60.0克 20%",
            "膳食纤维 3.0克 12%", "钠 300毫克 15%",
            "维生素A 240μgRE 30%", "维生素D 2.5微克 50%", "维生素E 7.0mg α-TE 50%", "维生素B1 0.70毫克 50%",
            "维生素B12 1.2μg 50%", "叶酸 200μg DFE 50%", "维生素C 50毫克 50%",
            "钙 400毫克 50%", "铁 7.5毫克 50%", "锌 3.0毫克 20%", "钾 500毫克 25%", "镁 60毫克 20%", "磷 350毫克 50%",
        ])
        XCTAssertEqual(r.per100.protein, 20)
        XCTAssertEqual(r.sodiumMg, 300)
        XCTAssertEqual(r.fiber, 3)
        let m = r.micros
        XCTAssertEqual(m[.vitaminA], 240)
        XCTAssertEqual(m[.vitaminD], 2.5)
        XCTAssertEqual(m[.vitaminE], 7)
        XCTAssertEqual(m[.vitaminB12], 1.2)
        XCTAssertEqual(m[.folate], 200)
        XCTAssertEqual(m[.vitaminC], 50)
        XCTAssertEqual(m[.calcium], 400)
        XCTAssertEqual(m[.iron], 7.5)
        XCTAssertEqual(m[.zinc], 3)
        XCTAssertEqual(m[.potassium], 500)
        XCTAssertEqual(m[.magnesium], 60)
        XCTAssertTrue(r.microsFromPercent.isEmpty)
        XCTAssertFalse(r.warnings.contains { $0.contains("推算含量") })
    }

    /// 中国标签只印了 NRV%：按 GB 28050-2025 参考值换算，并提示核对
    func testChinaNRVOnly() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每100克 营养素参考值%",
            "能量 1500千焦 18%", "蛋白质 10.0克 17%", "脂肪 5.0克 8%", "碳水化合物 70.0克 23%", "钠 200毫克 10%",
            "钙 25%", "铁 20%", "维生素C 30%", "维生素A 10%", "锌 15%",
        ])
        XCTAssertEqual(r.micros[.calcium]!, 200, accuracy: 0.001)     // 25% × 800
        XCTAssertEqual(r.micros[.iron]!, 3, accuracy: 0.001)          // 20% × 15
        XCTAssertEqual(r.micros[.vitaminC]!, 30, accuracy: 0.001)     // 30% × 100
        XCTAssertEqual(r.micros[.vitaminA]!, 80, accuracy: 0.001)     // 10% × 800
        XCTAssertEqual(r.micros[.zinc]!, 1.65, accuracy: 0.001)       // 15% × 11（GB 28050-2025）
        XCTAssertEqual(r.microsFromPercent, [.calcium, .iron, .vitaminC, .vitaminA, .zinc])
        XCTAssertTrue(r.warnings.contains { $0.contains("营养素参考值") && $0.contains("钙") })
        // 三大营养素、钠不受影响
        XCTAssertEqual(r.sodiumMg, 200)
        XCTAssertEqual(r.per100.carbs, 70)
    }

    /// 中国标签按每份标注：微量营养素同样换算成每 100 g，表单里显示回每份
    func testChinaPerServing() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每份(25克) NRV%",
            "能量 400千焦 5%", "蛋白质 2.0克 3%", "脂肪 4.0克 7%", "碳水化合物 13.0克 4%", "钠 50毫克 3%", "钙 100毫克 13%",
        ])
        XCTAssertEqual(r.micros[.calcium]!, 400, accuracy: 0.001)
        let e = LabelEdit(r)
        XCTAssertEqual(e.moreMicros[.calcium]!, 100, accuracy: 0.001)
    }

    /// 美国 Nutrition Facts 全表：含量 + %DV（按每份，存每 100 g）
    func testUSFullLabel() {
        let r = NutritionLabelParser.parse(lines: [
            "Nutrition Facts", "8 servings per container", "Serving size 2/3 cup (55g)",
            "Amount per serving", "Calories 230", "% Daily Value*",
            "Total Fat 8g 10%", "Saturated Fat 1g 5%", "Trans Fat 0g", "Cholesterol 0mg 0%", "Sodium 160mg 7%",
            "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%", "Total Sugars 12g", "Includes 10g Added Sugars 20%",
            "Protein 3g",
            "Vitamin D 2mcg 10%", "Calcium 260mg 20%", "Iron 8mg 45%", "Potassium 235mg 6%",
            "Vitamin A 90mcg 10%", "Vitamin C 9mg 10%", "Vitamin E 1.5mg 10%", "Thiamin 0.1mg 8%",
            "Folate 40mcg DFE 10%", "(24mcg folic acid)", "Vitamin B12 0.24mcg 10%", "Magnesium 42mg 10%", "Zinc 1.1mg 10%",
            "* The % Daily Value (DV) tells you how much a nutrient in a serving of food contributes to a daily diet.",
        ])
        XCTAssertEqual(r.format, "美国 Nutrition Facts")
        XCTAssertEqual(r.servingGrams, 55)
        let k = 100.0 / 55
        let m = r.micros
        XCTAssertEqual(m[.vitaminD]!, 2 * k, accuracy: 0.001)
        XCTAssertEqual(m[.calcium]!, 260 * k, accuracy: 0.001)
        XCTAssertEqual(m[.iron]!, 8 * k, accuracy: 0.001)
        XCTAssertEqual(m[.potassium]!, 235 * k, accuracy: 0.001)
        XCTAssertEqual(m[.vitaminA]!, 90 * k, accuracy: 0.001)
        XCTAssertEqual(m[.vitaminC]!, 9 * k, accuracy: 0.001)
        XCTAssertEqual(m[.vitaminE]!, 1.5 * k, accuracy: 0.001)
        XCTAssertEqual(m[.folate]!, 40 * k, accuracy: 0.001)
        XCTAssertEqual(m[.vitaminB12]!, 0.24 * k, accuracy: 0.001)
        XCTAssertEqual(m[.magnesium]!, 42 * k, accuracy: 0.001)
        XCTAssertEqual(m[.zinc]!, 1.1 * k, accuracy: 0.001)
        XCTAssertTrue(r.microsFromPercent.isEmpty)
        // 主要数值不受影响
        XCTAssertEqual(r.per100.kcal, 230 * k, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg!, 160 * k, accuracy: 0.01)
        XCTAssertEqual(r.fiber!, 4 * k, accuracy: 0.01)
        // 表单里按每份显示
        let e = LabelEdit(r)
        XCTAssertEqual(e.moreMicros[.calcium]!, 260, accuracy: 0.001)
        XCTAssertEqual(e.moreMicros[.vitaminD]!, 2, accuracy: 0.001)
    }

    /// 美国旧版标签只印 %DV：按 FDA 2016 DV 换算
    func testUSPercentOnly() {
        let r = NutritionLabelParser.parse(lines: [
            "Nutrition Facts", "Serving Size 1 bar (40g)", "Calories 190",
            "Total Fat 7g 11%", "Sodium 95mg 4%", "Total Carbohydrate 29g 10%", "Protein 4g",
            "Vitamin A 10% • Vitamin C 20%", "Calcium 15% • Iron 25%", "Vitamin D 400IU",
        ])
        let k = 100.0 / 40
        XCTAssertEqual(r.micros[.vitaminA]!, 0.10 * 900 * k, accuracy: 0.01)
        XCTAssertEqual(r.micros[.vitaminC]!, 0.20 * 90 * k, accuracy: 0.01)
        XCTAssertEqual(r.micros[.calcium]!, 0.15 * 1300 * k, accuracy: 0.01)
        XCTAssertEqual(r.micros[.iron]!, 0.25 * 18 * k, accuracy: 0.01)
        // 维生素 D 400 IU = 10 μg
        XCTAssertEqual(r.micros[.vitaminD]!, 10 * k, accuracy: 0.01)
        XCTAssertFalse(r.microsFromPercent.contains(.vitaminD))
        XCTAssertTrue(r.warnings.contains { $0.contains("每日参考值") })
    }

    /// OCR 噪声：全角数字和％、µ（微符号）、下标、按列读出
    func testNoisyChinese() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目 每100克 NRV％",
            "能量 １６００千焦 １９％", "蛋白质 ８.０克 １３％", "脂肪 ５.０克 ８％", "碳水化合物 ７５.０克 ２５％", "钠 １２０毫克 ６％",
            "鈣 ３２０ｍｇ ４０％", "维生素B₁₂ 0.6µg 25%", "维生素 D 1.5 ug 30%", "鐵 ４.５毫克 ３０％",
        ])
        XCTAssertEqual(r.per100.protein, 8)
        XCTAssertEqual(r.micros[.calcium], 320)
        XCTAssertEqual(r.micros[.vitaminB12], 0.6)
        XCTAssertEqual(r.micros[.vitaminD], 1.5)
        XCTAssertEqual(r.micros[.iron], 4.5)
    }

    /// 按列读出（名称一列、含量一列、NRV% 一列）
    func testColumnOrderWithMicros() {
        let r = NutritionLabelParser.parse(lines: [
            "营养成分表", "项目", "能量", "蛋白质", "脂肪", "碳水化合物", "钠", "钙",
            "每100克", "1520千焦", "6.5克", "20.1克", "55.0克", "400毫克", "120毫克",
            "NRV%", "18%", "11%", "34%", "18%", "20%", "15%",
        ])
        XCTAssertEqual(r.sodiumMg, 400)
        XCTAssertEqual(r.micros[.calcium], 120)
    }

    /// 没有的项不编造；配料表里的"碳酸钙""乳酸亚铁"不是营养素
    func testIngredientsNotMicros() {
        let r = NutritionLabelParser.parse(lines: [
            "配料：小麦粉、白砂糖、碳酸钙、乳酸亚铁、维生素C",
            "营养成分表", "项目 每100克 NRV%", "能量 1700千焦 20%", "蛋白质 9.0克 15%", "脂肪 12.0克 20%",
            "碳水化合物 70.0克 23%", "钠 250毫克 13%",
        ])
        XCTAssertNil(r.micros[.calcium])
        XCTAssertNil(r.micros[.iron])
        XCTAssertNil(r.micros[.vitaminC])
        XCTAssertNil(r.micros[.potassium])
        XCTAssertEqual(r.sodiumMg, 250)
    }

    /// 单位换算
    func testUnitConversion() {
        typealias X = NutrientKeywordExtractor
        XCTAssertEqual(X.microAmount(.calcium, .init(number: 0.5, unit: .g)), 500)
        XCTAssertEqual(X.microAmount(.vitaminD, .init(number: 0.01, unit: .mg)), 10)
        XCTAssertEqual(X.microAmount(.vitaminD, .init(number: 400, unit: .iu)), 10)
        XCTAssertNil(X.microAmount(.vitaminA, .init(number: 5000, unit: .iu)))
        XCTAssertNil(X.microAmount(.vitaminE, .init(number: 30, unit: .iu)))
        XCTAssertEqual(X.microAmount(.iron, .init(number: 1500, unit: .ug)), 1.5)
        XCTAssertEqual(X.microAmount(.folate, .init(number: 400, unit: .ug)), 400)
        XCTAssertNil(X.microAmount(.calcium, .init(number: 10, unit: .none)))
    }

    /// 维生素 A 按 IU、同时印了 %DV：IU 不换算，改用 %DV
    func testVitaminAIUFallsBackToPercent() {
        let x = NutrientKeywordExtractor.extract(lines: ["Vitamin A 500IU 10%", "Vitamin D 100 IU 25%"])
        XCTAssertNil(x.micros[.vitaminA])
        XCTAssertEqual(x.microPercents[.vitaminA], 10)
        XCTAssertEqual(x.micros[.vitaminD], 2.5)
    }

    /// 识别结果带回表单：维生素、矿物质也只补空着的项
    func testMergeFillsMicros() {
        var form = LabelEdit()
        form.kcal = 100; form.moreMicros = [.calcium: 50]
        var label = LabelEdit(); label.kcal = 100; label.moreMicros = [.calcium: 80, .iron: 2]
        var sources: [NutritionSource] = []
        SourceCompare.add(NutritionSource(name: "成分表", edit: label), to: &sources, edit: &form, ownName: "手填")
        XCTAssertEqual(form.moreMicros[.calcium], 50)
        XCTAssertEqual(form.moreMicros[.iron], 2)
    }

    /// 扫条码：和已填的相同 → 提示「相同」而不是悄悄什么都不做
    func testBarcodeScanResult() {
        var b = "6901234567892"
        XCTAssertEqual(BarcodeScanResult.apply("6901234567892", to: &b), .same)
        XCTAssertTrue(BarcodeScanResult.same.note.contains("相同"))
        XCTAssertEqual(BarcodeScanResult.apply("4006381333931", to: &b), .replaced(old: "6901234567892"))
        XCTAssertEqual(b, "4006381333931")
        var empty = ""
        XCTAssertEqual(BarcodeScanResult.apply("12345678", to: &empty), .filled)
        XCTAssertEqual(empty, "12345678")
    }
}
