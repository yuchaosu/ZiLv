import XCTest
@testable import ZiLv

/// 真实标签图片经 Apple Vision 识别出的文字（只保存文字，不保存图片），防止解析退化。
/// 来源：
/// - 中国 2025 版营养成分表实拍（罐装粥，曲面上数值比名称低半行）：Wikimedia Commons
///   「Chinese nutrition facts label 2025 version (sample)」，Shwangtianyuan，CC BY-SA 4.0
/// - 中国营养成分表示例图：Wikimedia Commons「China nutrition facts label」，Khu'hamgaba Kitap，CC BY-SA 4.0
/// - 美国 FDA「Nutrition Facts Label Images for Download」带说明文字的标签（美国政府作品）
final class RealLabelOCRTests: XCTestCase {
    /// 曲面罐身：按行归并会错位，按块顺序配对才对
    func testChina2025CanPhoto() {
        let lines = ["项目 营养成分表",
            "能量 每100克 NRV%.",
            "脂肪 蛋白贡 221千焦 1.5克 3% 3%",
            "一饱和脂肪 碳水化合物 0.6克 0克 0% 1%",
            "10.2克 3%",
            "5.8克",
            "儿童青少年应避免过量摄入盐海糖。 0毫克 0%"]
        let blocks = ["营养成分表",
            "项目",
            "每100克",
            "能量",
            "NRV%.",
            "蛋白贡",
            "221千焦",
            "3%",
            "脂肪",
            "3%",
            "1.5克",
            "一饱和脂肪",
            "1%",
            "0.6克",
            "0%",
            "碳水化合物",
            "0克",
            "3%",
            "10.2克",
            "5.8克",
            "0%",
            "0毫克",
            "儿童青少年应避免过量摄入盐海糖。"]
        let r = NutritionLabelParser.parse(lines: lines, blocks: blocks)
        XCTAssertEqual(r.energyKJ, 221)
        XCTAssertEqual(r.per100.protein, 1.5, accuracy: 0.001)
        XCTAssertEqual(r.per100.fat, 0.6, accuracy: 0.001)
        XCTAssertEqual(r.saturatedFat ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(r.per100.carbs, 10.2, accuracy: 0.001)
        XCTAssertTrue(r.warnings.allSatisfy { !$0.contains("相差较大") }, "\(r.warnings)")
    }

    func testChinaLabelSample() {
        let r = NutritionLabelParser.parse(lines: ["项目 每100ml NRV%",
            "能量 284kJ 3%",
            "蛋白质 3.1g 5%",
            "脂肪 3.7g 6%",
            "碳水化合物 4.8g 2%",
            "钠 62mg 3%",
            "钙 100mg 13%"], blocks: ["每100ml",
            "NRV%",
            "项目",
            "3%",
            "能量",
            "284kJ",
            "5%",
            "蛋白质",
            "3.1g",
            "6%",
            "脂肪",
            "3.7g",
            "2%",
            "碳水化合物",
            "4.8g",
            "3%",
            "钠",
            "62mg",
            "13%",
            "钙",
            "100mg"])
        XCTAssertEqual(r.basis, "每100毫升")
        XCTAssertEqual(r.energyKJ, 284)
        XCTAssertEqual(r.per100.protein, 3.1, accuracy: 0.001)
        XCTAssertEqual(r.per100.fat, 3.7, accuracy: 0.001)
        XCTAssertEqual(r.per100.carbs, 4.8, accuracy: 0.001)
        XCTAssertEqual(r.sodiumMg ?? -1, 62, accuracy: 0.001)
    }

    /// FDA 带大段说明文字的标签：说明里的序号不能当成热量，"8g %" 不能当成百分比
    func testFDALabelWithExplanations() {
        let r = NutritionLabelParser.parse(lines: ["1. Serving Size",
            "FDA",
            "U.S. FOOD & DRUG",
            "This section is the basis for determining the number of calories, amount of each ADMINISTRATION",
            "nutrient, and percent Daily Value （%DV） of a food. Use it to compare a serving size to",
            "how much you actually eat. Serving sizes are given in familiar units, such as cups or",
            "pieces, followed by the metric amount, e.g.， number of grams. The serving size reflects much to eat.",
            "the amount people typically eat and drink today. It is not a recommendation of how",
            "2. Amount of Calories",
            "Nutrition Facts",
            "body uses. If you want to manage your weight （lose, gain, or maintain）， this section is especially 8 servings per container Serving size",
            "helpful. The key is to balance how many calories you eat with how many calories your 2/3 cup （55g）",
            "3. Nutrients Amount per servina",
            "Calories",
            "230",
            "You can use the label to support your personal dietary needs-look for foods that want to limit. Total Fat 8g % Daily Value*",
            "contain more of the nutrients you want to get more of and less of the nutrients you may Saturated Fat 1g 10%",
            "Trans Fat 0g 5%",
            "Cholesterol 0mg",
            "• Nutrients to get more of: Dietary Fiber, Vitamin D, Calcium, Iron and Potassium. nutrients each day. Sodium 160mg 0%",
            "The recommended goal is to consume at least 100% Daily Value for each of these Total Carbohydrate 37g 7%",
            "Dietary Fiber 4g 13%",
            "• Nutrients to get less of: Saturated fat, Sodium, and Added Sugars. The each day. Total Sugars 12g 14%",
            "recommended goal is to stay below 100% Daily Value for each of these nutrients Protein 3g Includes 10g Added Sugars",
            "4. Percent Daily Value 20%",
            "Vitamin D 2mcg",
            "Calcium 260mg",
            "Iron 8mg 10%",
            "This section tells you whether the nutrients （for example, saturated fat, sodium, dietary 20%",
            "or less is low and 20%DV or more is high. fiber, etc.） in one serving of food contribute a little or a lot to your total daily diet: 5%DV Potassium 240mg 45%",
            "5. Footnote * The % Daily Value （DV） tells you how much a nutrient in 6%",
            "a serving of food contributes to a daily diet. 2.000 calories",
            "a cav Is used tor eneral nutriton aavice",
            "nutrition advice. The footnote explains that the %Daily Value （DV） tells you how much a nutrient in a （For educational purposes only. These labels do not meet",
            "serving of food contributes to a daily diet. 2,000 calories a day is used for general the labeling requirements described in 21 CFR 101.9.）",
            "www.fda.gov",
            "November 2019"], blocks: ["1. Serving Size",
            "FDA",
            "U.S. FOOD & DRUG",
            "ADMINISTRATION",
            "This section is the basis for determining the number of calories, amount of each",
            "nutrient, and percent Daily Value （%DV） of a food. Use it to compare a serving size to",
            "how much you actually eat. Serving sizes are given in familiar units, such as cups or",
            "much to eat.",
            "pieces, followed by the metric amount, e.g.， number of grams. The serving size reflects",
            "the amount people typically eat and drink today. It is not a recommendation of how",
            "2. Amount of Calories",
            "Nutrition Facts",
            "8 servings per container",
            "body uses.",
            "If you want to manage your weight （lose, gain, or maintain）， this section is especially",
            "Serving size",
            "helpful. The key is to balance how many calories you eat with how many calories your",
            "2/3 cup （55g）",
            "Amount per servina",
            "3. Nutrients",
            "Calories",
            "230",
            "Total Fat 8g",
            "You can use the label to support your personal dietary needs-look for foods that",
            "% Daily Value*",
            "want to limit.",
            "Saturated Fat 1g",
            "contain more of the nutrients you want to get more of and less of the nutrients you may",
            "10%",
            "Trans Fat 0g",
            "5%",
            "Cholesterol 0mg",
            "• Nutrients to get more of: Dietary Fiber, Vitamin D, Calcium, Iron and Potassium.",
            "nutrients each day.",
            "Sodium 160mg",
            "0%",
            "The recommended goal is to consume at least 100% Daily Value for each of these",
            "Total Carbohydrate 37g",
            "7%",
            "Dietary Fiber 4g",
            "13%",
            "• Nutrients to get less of: Saturated fat, Sodium, and Added Sugars. The",
            "each day.",
            "Total Sugars 12g",
            "14%",
            "recommended goal is to stay below 100% Daily Value for each of these nutrients",
            "Includes 10g Added Sugars",
            "Protein 3g",
            "20%",
            "4. Percent Daily Value",
            "Vitamin D 2mcg",
            "Calcium 260mg",
            "10%",
            "Iron 8mg",
            "This section tells you whether the nutrients （for example, saturated fat, sodium, dietary",
            "20%",
            "Potassium 240mg",
            "or less is low and 20%DV or more is high.",
            "fiber, etc.） in one serving of food contribute a little or a lot to your total daily diet: 5%DV",
            "45%",
            "6%",
            "5. Footnote",
            "* The % Daily Value （DV） tells you how much a nutrient in",
            "a serving of food contributes to a daily diet. 2.000 calories",
            "a cav Is used tor eneral nutriton aavice",
            "（For educational purposes only. These labels do not meet",
            "The footnote explains that the %Daily Value （DV） tells you how much a nutrient in a",
            "nutrition advice.",
            "the labeling requirements described in 21 CFR 101.9.）",
            "serving of food contributes to a daily diet. 2,000 calories a day is used for general",
            "www.fda.gov",
            "November 2019"])
        XCTAssertEqual(r.servingGrams, 55)
        XCTAssertEqual(r.printed(r.per100.kcal), 230, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.fat), 8, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.saturatedFat ?? -1), 1, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sodiumMg ?? -1), 160, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.carbs), 37, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.fiber ?? -1), 4, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sugar ?? -1), 12, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.addedSugar ?? -1), 10, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.protein), 3, accuracy: 0.01)
    }

    /// 台湾营养标示（繁体、公克 / 大卡、「每一份量」、每份与每100公克两栏），按官方格式填入数值
    func testTaiwanTableFormat() {
        let lines = ["營養標示", "每一份量 30 公克", "本包裝含 10 份", "每份 每100公克",
                     "熱量 150 大卡 500 大卡", "蛋白質 3.0 公克 10.0 公克", "脂肪 6.0 公克 20.0 公克",
                     "飽和脂肪 2.4 公克 8.0 公克", "反式脂肪 0 公克 0 公克", "碳水化合物 21.0 公克 70.0 公克",
                     "糖 6.0 公克 20.0 公克", "鈉 120 毫克 400 毫克"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.servingGrams, 30)
        XCTAssertTrue(r.isPerServing)
        XCTAssertEqual(r.per100.kcal, 500, accuracy: 0.01)
        XCTAssertEqual(r.per100.protein, 10, accuracy: 0.01)
        XCTAssertEqual(r.per100.fat, 20, accuracy: 0.01)
        XCTAssertEqual(r.saturatedFat ?? -1, 8, accuracy: 0.01)
        XCTAssertEqual(r.per100.carbs, 70, accuracy: 0.01)
        XCTAssertEqual(r.sugar ?? -1, 20, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sodiumMg ?? -1), 120, accuracy: 0.01)
    }

    /// 台湾小包装的文字式营养标示（一段话，带每日参考值百分比）
    func testTaiwanTextFormat() {
        let lines = ["營養標示", "每一份量20公克，本包裝含1份。每份（每日參考值百分", "比）：熱量100大卡（5%）、蛋白質2公克（3%）、脂肪5公克（8",
                     "%），飽和脂肪2公克（11%）、反式脂肪0公克（*）、碳水化合物", "12公克（4%）、糖6公克（*）、鈉80毫克（4%）"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.servingGrams, 20)
        XCTAssertEqual(r.printed(r.per100.kcal), 100, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.protein), 2, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.fat), 5, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.saturatedFat ?? -1), 2, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.per100.carbs), 12, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sugar ?? -1), 6, accuracy: 0.01)
        XCTAssertEqual(r.printed(r.sodiumMg ?? -1), 80, accuracy: 0.01)
    }
}
