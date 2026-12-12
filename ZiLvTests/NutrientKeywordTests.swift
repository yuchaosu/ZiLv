import XCTest
@testable import ZiLv

/// 关键词提取：Vision 识别对了、但排版不是"一行一个营养素"时也要能取到数
final class NutrientKeywordTests: XCTestCase {
    /// 文字式：一句话里有多个营养素
    func testInlineTextChina() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表(每100g)：能量1500kJ，蛋白质10.0g，脂肪5.0g，碳水化合物60.0g，钠300mg"])
        XCTAssertEqual(r.per100.kcal, 1500 / 4.184, accuracy: 0.5)
        XCTAssertEqual(r.per100.protein, 10)
        XCTAssertEqual(r.per100.fat, 5)
        XCTAssertEqual(r.per100.carbs, 60)
        XCTAssertEqual(r.sodiumMg, 300)
        XCTAssertEqual(r.energyKJ, 1500)
    }

    /// 两列并排的表格被识别成一行
    func testTwoNutrientsPerLine() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表", "项目 每100克 NRV%",
                                                   "能量 2100千焦 25% 蛋白质 8.0克 13%",
                                                   "脂肪 30.0克 50% 碳水化合物 52.0克 17%", "钠 500毫克 25%"])
        XCTAssertEqual(r.per100.protein, 8)
        XCTAssertEqual(r.per100.fat, 30)
        XCTAssertEqual(r.per100.carbs, 52)
        XCTAssertEqual(r.sodiumMg, 500)
    }

    /// 按列读出：先是一列名称，再是一列数值，再是一列 NRV%
    func testColumnOrderOCR() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表", "项目", "能量", "蛋白质", "脂肪", "碳水化合物", "钠",
                                                   "每100克", "1520千焦", "6.5克", "20.1克", "55.0克", "400毫克",
                                                   "NRV%", "18%", "11%", "34%", "18%", "20%"])
        XCTAssertEqual(r.per100.kcal, 1520 / 4.184, accuracy: 0.5)
        XCTAssertEqual(r.per100.protein, 6.5)
        XCTAssertEqual(r.per100.fat, 20.1)
        XCTAssertEqual(r.per100.carbs, 55)
        XCTAssertEqual(r.sodiumMg, 400)
    }

    /// 名称和数值被拆成上下两行
    func testValueOnNextLine() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表 每100g", "蛋白质", "12.0g", "脂肪", "3.5g", "钠", "0.2g"])
        XCTAssertEqual(r.per100.protein, 12)
        XCTAssertEqual(r.per100.fat, 3.5)
        XCTAssertEqual(r.sodiumMg ?? 0, 200, accuracy: 0.001)
    }

    /// 饱和脂肪、添加糖不能被当成脂肪、糖；kJ 与 kcal 并列
    func testSubNutrientsAndDualEnergy() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表 每100克", "能量 1500kJ(359kcal)", "脂肪 12g 饱和脂肪 4g 反式脂肪 0g",
                                                   "碳水化合物 50g 糖 20g 添加糖 15g", "膳食纤维 3g", "蛋白质 10g", "钠 120mg"])
        XCTAssertEqual(r.per100.kcal, 359)
        XCTAssertEqual(r.energyKJ, 1500)
        XCTAssertEqual(r.per100.fat, 12)
        XCTAssertEqual(r.saturatedFat, 4)
        XCTAssertEqual(r.transFat, 0)
        XCTAssertEqual(r.sugar, 20)
        XCTAssertEqual(r.addedSugar, 15)
        XCTAssertEqual(r.fiber, 3)
    }

    /// 美国标签文字式（一段话）
    func testUSInline() {
        let r = NutritionLabelParser.parse(lines: ["Nutrition Facts Serving size 1 bar (40g) Calories 190 Total Fat 7g Saturated Fat 2g Sodium 150mg Total Carbohydrate 25g Dietary Fiber 3g Total Sugars 10g Includes 8g Added Sugars Protein 9g"])
        XCTAssertEqual(r.servingGrams, 40)
        XCTAssertTrue(r.isPerServing)
        XCTAssertEqual(r.printed(r.per100.kcal), 190, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.fat), 7, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.saturatedFat ?? 0), 2, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sodiumMg ?? 0), 150, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sugar ?? 0), 10, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.addedSugar ?? 0), 8, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.protein), 9, accuracy: 0.01)
    }

    /// 配料表、净含量在成分表上方：柠檬酸钠、白砂糖不能当成钠、糖，250ml 不能当成数值
    func testIngredientsAndNetContentIgnored() {
        let r = NutritionLabelParser.parse(lines: ["配料：水、白砂糖、柠檬酸钠、大豆分离蛋白", "净含量：250ml", "营养成分表",
                                                   "项目 每100毫升 NRV%", "能量 180kJ 2%", "蛋白质 0.5g 1%", "脂肪 0g 0%",
                                                   "碳水化合物 10.0g 3%", "糖 4.8g", "钠 60mg 3%"])
        XCTAssertEqual(r.sugar, 4.8)
        XCTAssertEqual(r.sodiumMg, 60)
        XCTAssertEqual(r.per100.protein, 0.5)
    }

    /// 双栏：每100克在前、每份在后，取第一栏，不能再按每份放大
    func testDualColumnPer100First() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表", "项目 每100克 每份(25克) NRV%", "能量 1500千焦 375千焦 18%",
                                                   "蛋白质 8.0克 2.0克 13%", "脂肪 20.0克 5.0克 33%", "碳水化合物 60.0克 15.0克 20%",
                                                   "钠 400毫克 100毫克 20%"])
        XCTAssertFalse(r.isPerServing)
        XCTAssertEqual(r.servingGrams, 25)
        XCTAssertEqual(r.per100.protein, 8, accuracy: 0.001)
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.001)
    }

    /// "每份 每100公克" 表头缺少每份克数：不能当成"每份 100 克"
    func testServingHeaderWithoutGrams() {
        let r = NutritionLabelParser.parse(lines: ["營養標示", "每份 每100公克", "熱量 150 大卡 500 大卡", "蛋白質 3.0 公克 10.0 公克",
                                                   "脂肪 6.0 公克 20.0 公克", "碳水化合物 21.0 公克 70.0 公克"])
        XCTAssertNotEqual(r.basis, "每份 100公克")
        XCTAssertNil(r.servingGrams)
    }

    /// 千位分隔符：1,200mg 是一千二百，不是 1.2
    func testThousandsSeparator() {
        let r = NutritionLabelParser.parse(lines: ["Nutrition Facts", "Serving size 1 cup (240g)", "Calories 1,010",
                                                   "Total Fat 40g", "Sodium 1,200mg 52%", "Total Carbohydrate 130g", "Protein 30g"])
        XCTAssertEqual(r.printed(r.per100.kcal), 1010, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sodiumMg ?? -1), 1200, accuracy: 0.01)
        // 小数逗号仍然支持
        XCTAssertEqual(NutritionLabelParser.normalize("脂肪 6,5g"), "脂肪 6.5g")
    }

    /// 不合理的数值被丢弃并提示
    func testImplausibleValuesDropped() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表 每100克", "能量 1500kJ", "蛋白质 10g", "脂肪 5g", "碳水化合物 20g", "糖 60g"])
        XCTAssertNil(r.sugar)
        XCTAssertTrue(r.warnings.contains { $0.contains("糖") && $0.contains("不合理") })
    }

    /// 能量那行没识别到：按三大营养素推算，并提示核对
    func testEnergyEstimatedWhenMissing() {
        let r = NutritionLabelParser.parse(lines: ["营养成分表 每100克", "蛋白质 10g", "脂肪 5g", "碳水化合物 20g", "钠 300mg"], blocks: [])
        XCTAssertTrue(r.energyEstimated)
        XCTAssertEqual(r.per100.kcal, 10 * 4 + 20 * 4 + 5 * 9, accuracy: 0.01)
        XCTAssertTrue(r.warnings.first?.contains("推算") ?? false)
        XCTAssertFalse(r.warnings.contains { $0.contains("没识别到能量，请") })
    }

    /// OCR 把单位认错：干焦 / k」 / kca1
    func testMisreadEnergyUnits() {
        XCTAssertEqual(NutritionLabelParser.parse(lines: ["营养成分表 每100克", "能量 1520干焦", "蛋白质 6.5克"]).energyKJ, 1520)
        XCTAssertEqual(NutritionLabelParser.parse(lines: ["营养成分表 每100克", "能量 1520k」 18%", "蛋白质 6.5克"]).energyKJ, 1520)
        XCTAssertEqual(NutritionLabelParser.parse(lines: ["营养成分表 每100克", "能量 363kca1", "蛋白质 6.5克"]).per100.kcal, 363, accuracy: 0.01)
    }

    /// 曲面标签：行是弯的（两侧下沉），按整体斜率归行会串行；沿每块自己的基线往右接能接对
    func testChainedRowsFollowCurve() {
        typealias B = TextRecognizer.TextBlock
        func block(_ t: String, x: CGFloat, w: CGFloat, row: Int) -> B {
            // 每行高度 0.05；越靠两边越低（弯曲 0.04），块自身的基线斜率跟着曲线走
            func y(_ x: CGFloat) -> CGFloat { 0.8 - CGFloat(row) * 0.05 - 0.04 * pow((x - 0.5) / 0.5, 2) }
            let h: CGFloat = 0.03
            let mid = x + w / 2
            return B(text: t, box: CGRect(x: x, y: y(mid) - h / 2, width: w, height: h),
                     bottomLeft: CGPoint(x: x, y: y(x) - h / 2), bottomRight: CGPoint(x: x + w, y: y(x + w) - h / 2))
        }
        let rows = [("能量", "1520千焦", "18%"), ("蛋白质", "6.5克", "11%"), ("脂肪", "20.1克", "34%"),
                    ("碳水化合物", "55.0克", "18%"), ("钠", "400毫克", "20%")]
        var blocks: [B] = []
        for (i, r) in rows.enumerated() {
            blocks += [block(r.0, x: 0.02, w: 0.2, row: i), block(r.1, x: 0.5, w: 0.18, row: i), block(r.2, x: 0.86, w: 0.1, row: i)]
        }
        let lines = TextRecognizer.chainedRows(blocks)
        XCTAssertEqual(lines, rows.map { "\($0.0) \($0.1) \($0.2)" })
        XCTAssertEqual(TextRecognizer.curvedAlternatives(blocks).first, rows.map { "\($0.0) \($0.1) \($0.2)" }, "按估计的弯曲拉平后归行")
        let r = NutritionLabelParser.parse(lines: TextRecognizer.groupIntoLines(blocks), blocks: TextRecognizer.orderedBlocks(blocks),
                                           rows: TextRecognizer.curvedAlternatives(blocks))
        XCTAssertEqual(r.energyKJ, 1520)
        XCTAssertEqual(r.per100.fat, 20.1, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.01)
    }

    /// 弯曲标签上 g 被认成 9：Total Fat 89 → 8g；Calories 后面的数不动
    func testGramReadAsNine() {
        XCTAssertEqual(NutritionLabelParser.normalize("Total Fat 89 10%"), "Total Fat 8g 10%")
        XCTAssertEqual(NutritionLabelParser.normalize("Protein 39"), "Protein 3g")
        XCTAssertEqual(NutritionLabelParser.normalize("Calories 229"), "Calories 229")
        XCTAssertEqual(NutritionLabelParser.normalize("Total Fat 9g"), "Total Fat 9g")
    }
}
