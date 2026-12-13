import XCTest
@testable import ZiLv

/// 成分健康度的三种标准：中国（GB 28050 + 每日参考量 20%）、FDA（每份 %DV）、欧盟（FSA 交通灯 + Nutri-Score）
@MainActor
final class HealthStandardTests: XCTestCase {

    private func lv(_ n: HealthNutrition, _ s: HealthStandard, _ k: String) -> TrafficLevel? {
        ProductHealth.lights(n, standard: s).first { $0.nutrient == k }?.level
    }
    private func food(fat: Double? = nil, sat: Double? = nil, sugar: Double? = nil, na: Double? = nil, kcal: Double? = nil,
                      protein: Double? = nil, fiber: Double? = nil, added: Double? = nil, serving: Double? = nil, ml: Bool = false,
                      trans: Double? = nil) -> HealthNutrition {
        HealthNutrition(perML: ml, fat: fat, saturatedFat: sat, sugar: sugar, sodiumMg: na, transFat: trans, kcal: kcal, protein: protein,
                        fiber: fiber, addedSugar: added, serving: serving)
    }


    // MARK: 中国

    func testChinaThresholdBoundaries() {
        // 低：GB 28050 声称条件；高：每 100 g 达到每日参考量 20%（脂肪 12、饱和脂肪 4、糖 10 g、钠 400 mg）
        XCTAssertEqual(lv(food(fat: 3), .china, "脂肪"), .low)
        XCTAssertEqual(lv(food(fat: 3.1), .china, "脂肪"), .medium)
        XCTAssertEqual(lv(food(fat: 11.9), .china, "脂肪"), .medium)
        XCTAssertEqual(lv(food(fat: 12), .china, "脂肪"), .high)
        XCTAssertEqual(lv(food(fat: 1.5, ml: true), .china, "脂肪"), .low, "液体低脂 ≤1.5 g/100 mL")
        XCTAssertEqual(lv(food(fat: 1.6, ml: true), .china, "脂肪"), .medium)
        XCTAssertEqual(lv(food(sat: 1.5, kcal: 200), .china, "饱和脂肪"), .low, "供能 6.75% ≤ 10%")
        XCTAssertEqual(lv(food(sat: 1.5, kcal: 100), .china, "饱和脂肪"), .medium, "供能 13.5% > 10%，不算低")
        XCTAssertEqual(lv(food(sat: 3.9), .china, "饱和脂肪"), .medium)
        XCTAssertEqual(lv(food(sat: 4), .china, "饱和脂肪"), .high)
        XCTAssertEqual(lv(food(sugar: 5), .china, "糖"), .low)
        XCTAssertEqual(lv(food(sugar: 5.1), .china, "糖"), .medium)
        XCTAssertEqual(lv(food(sugar: 9.9), .china, "糖"), .medium)
        XCTAssertEqual(lv(food(sugar: 10), .china, "糖"), .high)
        XCTAssertEqual(lv(food(na: 120), .china, "钠"), .low)
        XCTAssertEqual(lv(food(na: 121), .china, "钠"), .medium)
        XCTAssertEqual(lv(food(na: 399), .china, "钠"), .medium)
        XCTAssertEqual(lv(food(na: 400), .china, "钠"), .high)
        XCTAssertEqual(ProductHealth.lights(food(na: 400), standard: .china).first?.caption, "参考值 20%")
        XCTAssertNil(ProductHealth.lights(food(na: 400), standard: .china).first { $0.nutrient == "盐" }, "中国标准显示钠，不换算盐")
    }

    func testChinaClaims() {
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 0.5, sugar: 0.5, na: 5)), ["无脂", "无糖", "无钠"])
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 3, sugar: 5, na: 40)), ["低脂", "低糖", "极低钠"])
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 3.1, sugar: 5.1, na: 121)), [])
        XCTAssertEqual(ProductHealth.chinaClaims(food(protein: 12, fiber: 3)), ["高蛋白", "膳食纤维来源"])
        XCTAssertEqual(ProductHealth.chinaClaims(food(protein: 6, fiber: 3, ml: true)), ["高蛋白", "高膳食纤维"], "液体阈值减半")
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 4, ml: true)), ["无能量"], "≤17 kJ/100 mL")
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 40)), ["低能量"], "≤170 kJ/100 g")
        // 无能量对固体也适用（≤17 kJ/100 g）：4 kcal = 16.7 kJ；4.1 kcal = 17.2 kJ → 低能量
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 4)), ["无能量"], "固体 ≤17 kJ/100 g 也是无能量")
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 4.1)), ["低能量"])
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 19.1, ml: true)), ["低能量"], "79.9 kJ ≤ 80 kJ/100 mL")
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 19.2, ml: true)), [], "80.3 kJ > 80 kJ/100 mL")
        // 无 / 低能量还要求脂肪供能 ≤50%：40 kcal = 167.36 kJ；脂肪 2.26 g × 37 = 83.6 kJ（49.96%）可以，2.3 g（50.8%）不行
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 2.26, kcal: 40)), ["低能量", "低脂"])
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 2.3, kcal: 40)), ["低脂"], "脂肪供能 > 50% 不算低能量")
        XCTAssertEqual(ProductHealth.chinaClaims(food(fat: 0, kcal: 0)), ["无能量", "无脂"])
        let r = ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 1, sat: 0.5, sugar: 3, na: 100, kcal: 60), standard: .china)
        XCTAssertTrue(r.reasons.contains { $0.id == "claims" && $0.severity == .positive })
        XCTAssertNil(r.nutriScore, "营养评分只在欧盟标准下计算")
    }

    func testChinaSaturatedFatIgnoresTrans2025() {
        // GB 28050-2025 删去了 2011 版“饱和脂肪指饱和 + 反式之和”的注：只按饱和脂肪判断
        let n = food(fat: 3, sat: 1.4, kcal: 300, trans: 0.2)
        XCTAssertEqual(ProductHealth.chinaClaims(n), ["低脂", "低饱和脂肪", "无反式脂肪酸"], "1.4 ≤ 1.5，反式 0.2 不计入")
        XCTAssertEqual(ProductHealth.chinaLights(n).first { $0.nutrient == "饱和脂肪" }?.level, .low)
        XCTAssertTrue(ProductHealth.chinaClaims(food(fat: 1, sat: 0.1, kcal: 300, trans: 0.1)).contains("无饱和脂肪"))
        XCTAssertFalse(ProductHealth.chinaClaims(food(fat: 1, sat: 0.11, kcal: 300)).contains("无饱和脂肪"))
        XCTAssertFalse(ProductHealth.chinaClaims(food(fat: 3, sat: 1.51, kcal: 300)).contains("低饱和脂肪"))
    }

    func testChinaNRV2025() {
        let nrv = MicroLabelReference.chinaNRV
        // 2025 版改的 7 项
        let changed: [Micro: Double] = [.vitaminD: 10, .zinc: 11, .iodine: 120, .selenium: 60, .copper: 0.8, .biotin: 40, .choline: 500]
        for (m, v) in changed { XCTAssertEqual(nrv[m], v, m.title) }
        // 未改的项
        let same: [Micro: Double] = [.vitaminA: 800, .vitaminE: 14, .vitaminK: 80, .thiamin: 1.4, .riboflavin: 1.4, .vitaminB6: 1.4,
                                     .vitaminB12: 2.4, .vitaminC: 100, .niacin: 14, .folate: 400, .pantothenicAcid: 5,
                                     .calcium: 800, .phosphorus: 700, .potassium: 2000, .magnesium: 300, .iron: 15, .fluoride: 1, .manganese: 3]
        for (m, v) in same { XCTAssertEqual(nrv[m], v, m.title) }
        XCTAssertEqual(Set(nrv.keys), Set(changed.keys).union(same.keys), "铬、钼、氯没有 NRV；胆固醇 NRV 已取消")
        XCTAssertTrue(HealthStandard.china.fullTitle.contains("GB 28050-2025"))

        // 标签只印了 NRV%：按 2025 版换算
        let lines = ["营养成分表", "项目 每100克 营养素参考值%", "能量 1500千焦 18%", "蛋白质 10.0克 17%", "脂肪 5.0克 8%",
                     "碳水化合物 70.0克 23%", "钠 200毫克 10%", "锌 15%", "维生素D 20%", "碘 50%", "硒 10%", "铜 10%", "生物素 10%", "胆碱 10%"]
        let m = NutritionLabelParser.parse(lines: lines).micros
        XCTAssertEqual(m[.zinc]!, 1.65, accuracy: 0.001)
        XCTAssertEqual(m[.vitaminD]!, 2, accuracy: 0.001)
        XCTAssertEqual(m[.iodine]!, 60, accuracy: 0.001); XCTAssertEqual(m[.selenium]!, 6, accuracy: 0.001)
        XCTAssertEqual(m[.copper]!, 0.08, accuracy: 0.001); XCTAssertEqual(m[.biotin]!, 4, accuracy: 0.001)
        XCTAssertEqual(m[.choline]!, 50, accuracy: 0.001)

        // 过敏原：8 类强制标示；卡片文字不出现标准编号
        XCTAssertTrue(ProductHealth.allergenDetail(.china).contains("必须标示的 8 类"))
        XCTAssertFalse(ProductHealth.allergenDetail(.china).contains("GB"))
    }

    // MARK: FDA

    func testFDAPerServingDV() {
        // 钠 460 mg/100 g：每份 30 g = 138 mg = 6% DV（中）；没有份量按每 100 g = 20% DV（高）
        XCTAssertEqual(lv(food(na: 460, serving: 30), .fda, "钠"), .medium)
        XCTAssertEqual(lv(food(na: 460), .fda, "钠"), .high)
        let l = ProductHealth.lights(food(na: 460, serving: 30), standard: .fda).first!
        XCTAssertEqual(l.value, 138, accuracy: 0.001)
        XCTAssertEqual(l.caption, "日参考值 6%")
        // 5% DV 边界：钠 115 mg/份
        XCTAssertEqual(lv(food(na: 115.0 / 0.3, serving: 30), .fda, "钠"), .low)
        XCTAssertEqual(lv(food(na: 116.0 / 0.3, serving: 30), .fda, "钠"), .medium)
        // 20% DV 边界：饱和脂肪 4 g/份
        XCTAssertEqual(lv(food(sat: 4.0 / 0.3, serving: 30), .fda, "饱和脂肪"), .high)
        XCTAssertEqual(lv(food(sat: 3.9 / 0.3, serving: 30), .fda, "饱和脂肪"), .medium)
        // 脂肪 DV 78 g、添加糖 DV 50 g
        XCTAssertEqual(lv(food(fat: 15.6), .fda, "脂肪"), .high)
        XCTAssertEqual(lv(food(added: 10), .fda, "添加糖"), .high)
        XCTAssertEqual(lv(food(added: 2.5), .fda, "添加糖"), .low)
        // 总糖没有 DV：没有添加糖时不显示糖，并说明
        XCTAssertNil(ProductHealth.lights(food(sugar: 30), standard: .fda).first { $0.nutrient.contains("糖") })
        let r = ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 1, sugar: 30, na: 50, serving: 30), standard: .fda)
        XCTAssertTrue(r.reasons.contains { $0.id == "fda.sugar" })
        XCTAssertEqual(r.lightsBasis, "每份 30 g")
        XCTAssertEqual(ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 1, na: 50), standard: .fda).lightsBasis, "每 100 g")
    }

    func testFDAClaimsNeedServing() {
        // 低钠 ≤140 mg/份；低脂 ≤3 g/份；低饱和脂肪 ≤1 g 且 ≤15% 热量
        // 份量 40 g（不是小份量）：只看每份
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 7.5, na: 350, serving: 40)), ["低脂", "低钠"], "3 g、140 mg/份")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 7.6, na: 351, serving: 40)), [])
        // 小份量（≤30 g）：每 50 g 也要满足。脂肪 10 g/100 g、30 g 一份 = 3 g/份，但每 50 g 5 g → 不算低脂；钠同理
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 10, na: 140.0 / 0.3, serving: 30)), [], "每 50 g：脂肪 5 g、钠 233 mg")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 6, na: 280, serving: 30)), ["低脂", "低钠"], "每 50 g 正好 3 g、140 mg")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 6.1, na: 281, serving: 30)), [])
        XCTAssertEqual(ProductHealth.fdaClaims(food(na: 70, serving: 15)), ["极低钠"], "每份 10.5 mg、每 50 g 35 mg")
        XCTAssertEqual(ProductHealth.fdaClaims(food(na: 71, serving: 15)), ["低钠"], "每 50 g 35.5 mg > 35，仍 ≤140")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 5, sat: 4, kcal: 500, serving: 20)), ["低脂", "低饱和脂肪"],
                       "低饱和脂肪没有每 50 g 条件：0.8 g/份、7.2% 热量")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 10, na: 140.0 / 0.3)), [], "没有份量不判断声称")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 5, sat: 2, kcal: 200, serving: 50)), ["低脂", "低饱和脂肪"], "1 g 饱和脂肪 = 9% 热量")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 5, sat: 2, kcal: 100, serving: 50)), ["低脂"], "1 g 饱和脂肪 = 18% 热量 > 15%")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fiber: 5.6 / 0.3, serving: 30)), ["高膳食纤维"], "5.6 g = 20% DV")
        XCTAssertEqual(ProductHealth.fdaClaims(food(fiber: 2.8 / 0.3, serving: 30)), ["膳食纤维良好来源"], "2.8 g = 10% DV")
    }

    func testServingFromLabelEditAndLiquid() {
        var e = LabelEdit(); e.kcal = 40; e.fat = 0; e.sodiumMg = 50; e.servingGrams = 30
        XCTAssertEqual(e.healthNutrition?.serving, 30)
        e.servingGrams = 0
        XCTAssertNil(e.healthNutrition?.serving)
        // 液体：每份 250 mL，密度 1.04 → 份量按毫升
        let n = HealthNutrition(per100g: 0, extras: NutrientExtras(sodiumMg: 10), liquidDensity: 1.04, servingGrams: 260)
        XCTAssertEqual(n.serving!, 250, accuracy: 0.001)
        XCTAssertEqual(ProductHealth.basis(n, standard: .fda), "每份 250 mL")
        XCTAssertEqual(ProductHealth.basis(n, standard: .china), "每 100 mL")
    }

    // MARK: 欧盟：Nutri-Score（2023 更新算法）
    //
    // 参考食品的数值取常见包装标签（每 100 g / mL），按 BLV《Nutri-Score FAQ》2023 点数表逐项计算：
    // - 燕麦片：372 kcal（1556 kJ → 4）、糖 1.1（0）、饱和脂肪 1.3（1）、钠 4 mg（0）；N = 5 < 11 计蛋白 13 g（5）、纤维 9.4 g（5）→ 5 − 10 = −5 → A
    // - 榛子可可酱（Nutella 标签）：539 kcal（2255 kJ → 6）、糖 56.3（15）、饱和脂肪 10.6（10）、钠 43 mg（盐 0.11 → 0）；N = 31 ≥ 11 不计蛋白 → 31 → E
    // - 可乐：42 kcal（176 kJ → 3）、糖 10.6（9）→ N = 12 → E（Open Food Facts 上可口可乐为 E）
    // - 零度可乐：~0 kcal（0）、糖 0（0）、含甜味剂 +4 → 4 → C
    // - 半脱脂奶：46 kcal（192 kJ → 3）、糖 4.8（3）、饱和脂肪 1.0（0）、盐 0.1（0）→ N = 6；蛋白 3.4（7）→ −1 → B
    // - 全脂奶：64 kcal（268 kJ → 5）、糖 4.8（3）、饱和脂肪 2.3（2）→ N = 10；蛋白 3.3（7）→ 3 → C
    //   （与 2023 饮料报告的结论一致：脱脂 / 半脱脂奶多为 B，全脂奶为 C）

    private func kJ(_ kcal: Double) -> Double { kcal * 4.184 }

    func testNutriScoreReferenceFoods() {
        let oats = NutriScore.food(kJ: kJ(372), sugar: 1.1, saturatedFat: 1.3, sodiumMg: 4, protein: 13, fiber: 9.4)!
        XCTAssertEqual(oats.score, -5); XCTAssertEqual(oats.letter, .A); XCTAssertTrue(oats.proteinCounted)

        let spread = NutriScore.food(kJ: kJ(539), sugar: 56.3, saturatedFat: 10.6, sodiumMg: 43, protein: 6.3, fiber: nil)!
        XCTAssertEqual(spread.negative, 31); XCTAssertFalse(spread.proteinCounted)
        XCTAssertEqual(spread.letter, .E)

        let cola = NutriScore.beverage(kJ: kJ(42), sugar: 10.6, saturatedFat: 0, sodiumMg: 0, protein: 0, fiber: nil, sweetened: false)!
        XCTAssertEqual(cola.score, 12); XCTAssertEqual(cola.letter, .E)

        let zero = NutriScore.beverage(kJ: kJ(0.3), sugar: 0, saturatedFat: 0, sodiumMg: 10, protein: 0, fiber: nil, sweetened: true)!
        XCTAssertEqual(zero.score, 4); XCTAssertEqual(zero.letter, .C)

        let semi = NutriScore.beverage(kJ: kJ(46), sugar: 4.8, saturatedFat: 1.0, sodiumMg: 40, protein: 3.4, fiber: nil, sweetened: false)!
        XCTAssertEqual(semi.score, -1); XCTAssertEqual(semi.letter, .B)

        let whole = NutriScore.beverage(kJ: kJ(64), sugar: 4.8, saturatedFat: 2.3, sodiumMg: 40, protein: 3.3, fiber: nil, sweetened: false)!
        XCTAssertEqual(whole.score, 3); XCTAssertEqual(whole.letter, .C)

        XCTAssertEqual(NutriScore.beverage(kJ: 0, sugar: 0, saturatedFat: 0, sodiumMg: 0, protein: nil, fiber: nil, sweetened: false, isWater: true)?.letter, .A)
        XCTAssertNil(NutriScore.food(kJ: 1000, sugar: nil, saturatedFat: 1, sodiumMg: 1, protein: nil, fiber: nil), "缺糖不计算")
    }

    func testNutriScorePointBoundaries() {
        let sugar: [Double] = [3.4, 6.8, 10, 14, 17, 20, 24, 27, 31, 34, 37, 41, 44, 48, 51]
        XCTAssertEqual(NutriScore.points(3.4, over: sugar), 0)
        XCTAssertEqual(NutriScore.points(3.41, over: sugar), 1)
        XCTAssertEqual(NutriScore.points(60, over: sugar), 15)
        // 一般食品分级界线：0 → A、1 → B、2 → B、3 → C、10 → C、11 → D、18 → D、19 → E
        func letter(n energyKJ: Double, sugar: Double) -> NutriScore.Letter? {
            NutriScore.food(kJ: energyKJ, sugar: sugar, saturatedFat: 0, sodiumMg: 0, protein: 0, fiber: 0)?.letter
        }
        XCTAssertEqual(letter(n: 335, sugar: 0), .A)
        XCTAssertEqual(letter(n: 336, sugar: 0), .B)
        XCTAssertEqual(letter(n: 336, sugar: 3.5), .B)   // 2 分
        XCTAssertEqual(letter(n: 671, sugar: 3.5), .C)   // 3 分
        XCTAssertEqual(letter(n: 3351, sugar: 0), .C)    // 10 分
        XCTAssertEqual(letter(n: 3351, sugar: 3.5), .D)  // 11 分
        XCTAssertEqual(letter(n: 3351, sugar: 31.1), .E) // 10 + 9 = 19
    }

    // MARK: 欧盟：FSA 每份规则

    func testFSAPerPortionRed() {
        func sugarLight(_ n: HealthNutrition) -> NutrientLight? { ProductHealth.lights(n, standard: .eu).first { $0.nutrient == "糖" } }
        // 食品每份 >100 g：每份糖 >27 g（30% × 90 g）判红
        XCTAssertEqual(sugarLight(food(sugar: 18, serving: 150))?.level, .medium, "每份 27.0 g，不超过")
        let big = sugarLight(food(sugar: 18.2, serving: 150))!
        XCTAssertEqual(big.level, .high); XCTAssertTrue(big.byPortion); XCTAssertEqual(big.caption, "每份 27.3 g")
        XCTAssertEqual(sugarLight(food(sugar: 20, serving: 100))?.level, .medium, "份量正好 100 g 不适用每份规则")
        XCTAssertEqual(sugarLight(food(sugar: 20))?.level, .medium, "没有份量只按每 100 g")
        XCTAssertFalse(sugarLight(food(sugar: 23, serving: 150))!.byPortion, "每 100 g 已经是红")
        // 盐：每份 >1.8 g；脂肪 >21 g；饱和脂肪 >6 g
        XCTAssertEqual(ProductHealth.lights(food(na: 500, serving: 200), standard: .eu).first?.level, .high, "盐 1.25 g/100 g、每份 2.5 g")
        XCTAssertEqual(ProductHealth.lights(food(fat: 15, serving: 140), standard: .eu).first?.level, .medium, "每份 21.0 g")
        XCTAssertEqual(ProductHealth.lights(food(fat: 15, serving: 141), standard: .eu).first?.level, .high)
        XCTAssertEqual(ProductHealth.lights(food(sat: 4, serving: 151), standard: .eu).first?.level, .high, "每份 6.04 g")
        // 饮料每份 >150 mL：每份糖 >13.5 g（15% × 90 g）判红
        XCTAssertEqual(sugarLight(food(sugar: 6, serving: 250, ml: true))?.level, .high, "每份 15 g")
        XCTAssertEqual(sugarLight(food(sugar: 5.4, serving: 250, ml: true))?.level, .medium, "每份 13.5 g")
        XCTAssertEqual(sugarLight(food(sugar: 10, serving: 150, ml: true))?.level, .medium, "150 mL 不适用每份规则")
        let r = ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 1, sat: 0.5, sugar: 18.2, na: 100, serving: 150), standard: .eu)
        XCTAssertEqual(r.lightsBasis, "每 100 g（每份 150 g）")
        let reason = r.reasons.first { $0.id == "high.糖" }!
        XCTAssertTrue(reason.detail.contains("30%") && reason.detail.contains("27 g"), reason.detail)
        XCTAssertEqual(reason.title, "糖偏高（每份 27.3 g）")
    }

    func testEUAnalyzeIncludesNutriScoreAndWater() {
        let water = ProductHealth.analyze(ingredients: "配料：饮用水", nutrition: food(fat: 0, sat: 0, sugar: 0, na: 2, kcal: 0, ml: true), standard: .eu)
        XCTAssertEqual(water.nutriScore?.letter, .A)
        XCTAssertTrue(water.reasons.contains { $0.id == "nutriscore" && $0.severity == .positive })
        let soda = ProductHealth.analyze(ingredients: "配料：水、白砂糖、二氧化碳、柠檬酸、食用香精",
                                         nutrition: food(fat: 0, sat: 0, sugar: 10.6, na: 0, kcal: 42, ml: true), standard: .eu)
        XCTAssertEqual(soda.nutriScore?.letter, .E)
        XCTAssertTrue(soda.reasons.contains { $0.id == "nutriscore" && $0.severity == .minor })
        let sweet = ProductHealth.analyze(ingredients: "配料：水、二氧化碳、阿斯巴甜、安赛蜜",
                                          nutrition: food(fat: 0, sat: 0, sugar: 0, na: 10, kcal: 0.3, ml: true), standard: .eu)
        XCTAssertEqual(sweet.nutriScore?.score, 4, "含非糖甜味剂 +4 分")
    }

    // MARK: 欧盟：Nutri-Score 其他类别（2023 更新算法）
    //
    // 油脂坚果种子：饱和脂肪供能（g × 37）每 120 kJ 1 分、饱和脂肪 / 总脂肪 ≥10% 起每 6 个百分点 1 分，糖、盐同一般食品；
    //   N ≥ 7 不计蛋白质；分级 A ≤ −6、B −5–2、C 3–10、D 11–18、E ≥ 19。
    // - 橄榄油：脂肪 100、饱和 14 → 518 kJ（4）、14%（1）；糖、盐 0 → N = 5；橄榄油计入果蔬豆类 100%（5）→ 0 → B
    //   （不计果蔬豆类时 5 → C）
    // - 菜籽油：饱和 7 → 259 kJ（2）、7%（0）→ N = 2；果蔬豆类 5 → −3 → B
    // - 黄油（无盐）：脂肪 82、饱和 52 → 1924 kJ（10）、63.4%（9）、糖 0.6（0）、钠 10 mg（0）→ N = 19 → E
    // - 核桃：脂肪 65、饱和 6.1 → 225.7 kJ（1）、9.4%（0）、糖 2.6（0）、钠 2 mg → N = 1；蛋白 15（6）、纤维 6.7（4）→ −9 → A
    // 奶酪（切达）：416 kcal = 1740 kJ（5）、糖 0.1（0）、饱和 21.7（10）、钠 650 mg = 盐 1.625（8）→ N = 23；
    //   奶酪总是计蛋白 25 g（7）→ 16 → D；按一般食品不计蛋白 → 23 → E
    // 红肉（5% 脂牛肉末）：137 kcal = 573 kJ（1）、糖 0、饱和 2.2（2）、钠 66 mg（0）→ N = 3；蛋白 21 g 一般食品 7 分 → −4 → A，
    //   红肉最多 2 分 → 1 → B
    // 番茄浓汤（每 100 mL）：40 kcal = 167 kJ、糖 4、饱和 0.3、钠 300 mg（盐 0.75）
    //   按一般食品：能量 0、糖 1、饱和 0、盐 3 → N = 4；蛋白 1（0）、纤维 0.8（0）→ 4 → C
    //   误按饮料：能量 3、糖 3、盐 3 → 9 → D

    func testNutriScoreFatsOilsNuts() {
        let olive = NutriScore.fats(sugar: 0, saturatedFat: 14, fat: 100, sodiumMg: 0, protein: 0, fiber: 0, fruitVegLegumePercent: 100)!
        XCTAssertEqual(olive.negative, 5); XCTAssertEqual(olive.score, 0); XCTAssertEqual(olive.letter, .B); XCTAssertEqual(olive.category, .fats)
        XCTAssertEqual(NutriScore.fats(sugar: 0, saturatedFat: 14, fat: 100, sodiumMg: 0, protein: 0, fiber: 0)?.letter, .C, "不计果蔬豆类")
        XCTAssertEqual(NutriScore.fats(sugar: 0, saturatedFat: 7, fat: 100, sodiumMg: 0, protein: 0, fiber: 0, fruitVegLegumePercent: 100)?.score, -3)
        let butter = NutriScore.fats(sugar: 0.6, saturatedFat: 52, fat: 82, sodiumMg: 10, protein: 0.7, fiber: 0)!
        XCTAssertEqual(butter.negative, 19); XCTAssertEqual(butter.letter, .E); XCTAssertFalse(butter.proteinCounted)
        let walnut = NutriScore.fats(sugar: 2.6, saturatedFat: 6.1, fat: 65, sodiumMg: 2, protein: 15, fiber: 6.7)!
        XCTAssertEqual(walnut.negative, 1); XCTAssertEqual(walnut.positive, 10); XCTAssertEqual(walnut.score, -9); XCTAssertEqual(walnut.letter, .A)
        // 比例边界：正好 10% 得 1 分，9.99% 得 0 分，≥64% 10 分
        XCTAssertEqual(NutriScore.ratioPoints(9.99), 0); XCTAssertEqual(NutriScore.ratioPoints(10), 1)
        XCTAssertEqual(NutriScore.ratioPoints(63.9), 9); XCTAssertEqual(NutriScore.ratioPoints(64), 10)
        // 分级界线：−6 → A、−5 → B
        XCTAssertEqual(NutriScore.fats(sugar: 0, saturatedFat: 0, fat: 50, sodiumMg: 0, protein: 0, fiber: 7.5)?.letter, .B, "−5")
        XCTAssertEqual(NutriScore.fats(sugar: 0, saturatedFat: 0, fat: 50, sodiumMg: 0, protein: 2.5, fiber: 7.5)?.letter, .A, "−6")
        // N ≥ 7 不计蛋白质（6 分时还计）
        XCTAssertTrue(NutriScore.fats(sugar: 0, saturatedFat: 6.5, fat: 100, sodiumMg: 0, protein: 20, fiber: 0)!.proteinCounted, "240.5 kJ（2）+ 6.5%（0）= 2 < 7")
        XCTAssertFalse(NutriScore.fats(sugar: 0, saturatedFat: 20, fat: 100, sodiumMg: 0, protein: 20, fiber: 0)!.proteinCounted, "740 kJ（6）+ 20%（2）= 8 ≥ 7")
    }

    func testNutriScoreCheeseAndRedMeat() {
        let cheddar = NutriScore.food(kJ: kJ(416), sugar: 0.1, saturatedFat: 21.7, sodiumMg: 650, protein: 25, fiber: 0, category: .cheese)!
        XCTAssertEqual(cheddar.negative, 23); XCTAssertTrue(cheddar.proteinCounted); XCTAssertEqual(cheddar.score, 16); XCTAssertEqual(cheddar.letter, .D)
        let asGeneral = NutriScore.food(kJ: kJ(416), sugar: 0.1, saturatedFat: 21.7, sodiumMg: 650, protein: 25, fiber: 0)!
        XCTAssertEqual(asGeneral.score, 23); XCTAssertEqual(asGeneral.letter, .E)
        let beef = NutriScore.food(kJ: kJ(137), sugar: 0, saturatedFat: 2.2, sodiumMg: 66, protein: 21, fiber: 0, category: .redMeat)!
        XCTAssertEqual(beef.negative, 3); XCTAssertEqual(beef.positive, 2); XCTAssertEqual(beef.letter, .B); XCTAssertEqual(beef.category, .redMeat)
        XCTAssertEqual(NutriScore.food(kJ: kJ(137), sugar: 0, saturatedFat: 2.2, sodiumMg: 66, protein: 21, fiber: 0)?.letter, .A)
    }

    func testNutriCategoryInferenceAndPicker() {
        func cat(_ name: String?, _ ingredients: String, ml: Bool = false) -> NutriCategory? {
            ProductHealth.inferNutriCategory(name: name, list: IngredientParser.parse(ingredients), perML: ml)
        }
        XCTAssertEqual(cat("特级初榨橄榄油", "配料：橄榄油", ml: true), .fats)
        XCTAssertEqual(cat(nil, "配料：花生油", ml: true), .fats, "按毫升标注的食用油不是饮料")
        XCTAssertEqual(cat("每日坚果", "配料：核桃仁、巴旦木、腰果"), .fats)
        XCTAssertEqual(cat("黄油", "配料：稀奶油"), .fats)
        XCTAssertEqual(cat("切达奶酪", "配料：巴氏杀菌乳、食用盐、凝乳酶"), .cheese)
        XCTAssertEqual(cat(nil, "配料：干酪、水、乳化盐"), .cheese)
        XCTAssertEqual(cat("台式香肠", "配料：猪肉、白砂糖、食用盐"), .redMeat)
        XCTAssertEqual(cat("番茄浓汤", "配料：水、番茄、洋葱", ml: true), .general, "汤按一般食品")
        XCTAssertEqual(cat(nil, "配料：饮用水", ml: true), .beverage)
        XCTAssertEqual(cat("纯牛奶", "配料：生牛乳", ml: true), .beverage)
        // 判断不出：交给默认 + 提示
        XCTAssertNil(cat("芝士味饼干", "配料：小麦粉、白砂糖、芝士粉"), "名称里有芝士但不是奶酪")
        XCTAssertNil(cat("牛肉味薯片", "配料：马铃薯、植物油、牛肉粉"))
        XCTAssertNil(cat("生抽酱油", "配料：水、大豆、小麦、食用盐", ml: true), "酱油不是油")
        XCTAssertNil(cat(nil, "配料：牛油果、柠檬汁"), "牛油果不是牛油")
        XCTAssertNil(cat(nil, "配料：水、白砂糖、柠檬酸", ml: true))

        // 汤：按毫升标注也用一般食品算法
        let soupN = food(fat: 0.8, sat: 0.3, sugar: 4, na: 300, kcal: 40, protein: 1, fiber: 0.8, ml: true)
        let soup = ProductHealth.analyze(ingredients: "配料：水、番茄、洋葱", nutrition: soupN, standard: .eu, name: "番茄浓汤")
        XCTAssertEqual(soup.nutriCategory, .general); XCTAssertEqual(soup.nutriCategorySource, .inferred)
        XCTAssertEqual(soup.nutriScore?.score, 4); XCTAssertEqual(soup.nutriScore?.letter, .C)
        // 没有名称：判断不出 → 液体按饮料，并提示可选类别
        let unknown = ProductHealth.analyze(ingredients: "配料：水、番茄、洋葱", nutrition: soupN, standard: .eu)
        XCTAssertEqual(unknown.nutriCategorySource, .fallback); XCTAssertEqual(unknown.nutriScore?.category, .beverage)
        XCTAssertEqual(unknown.nutriScore?.letter, .D)
        XCTAssertTrue(unknown.reasons.first { $0.id == "nutriscore" }!.detail.contains("可在卡片里选择类别"))
        // 用户在卡片里选了类别
        let picked = ProductHealth.analyze(ingredients: "配料：水、番茄、洋葱", nutrition: soupN, standard: .eu, nutriCategory: .general)
        XCTAssertEqual(picked.nutriCategorySource, .user); XCTAssertEqual(picked.nutriScore?.letter, .C)
        XCTAssertFalse(picked.reasons.first { $0.id == "nutriscore" }!.detail.contains("可在卡片里选择类别"))
        // 按毫升标注的橄榄油（密度 0.92）：换回每 100 g 后用油脂算法，橄榄油计入果蔬豆类 → 0 → B
        var oil = food(fat: 92, sat: 12.88, sugar: 0, na: 0, kcal: 828, protein: 0, ml: true)
        oil.density = 0.92
        let oilR = ProductHealth.analyze(ingredients: "配料：特级初榨橄榄油", nutrition: oil, standard: .eu, name: "特级初榨橄榄油")
        XCTAssertEqual(oilR.nutriScore?.category, .fats); XCTAssertEqual(oilR.nutriScore?.score, 0); XCTAssertEqual(oilR.nutriScore?.letter, .B)
        // 花生油不计果蔬豆类：N = 饱和 20 g（740 kJ → 6）+ 20%（2）= 8 → C
        let peanut = ProductHealth.analyze(ingredients: "配料：花生油", nutrition: food(fat: 100, sat: 20, sugar: 0, na: 0, kcal: 900, protein: 0),
                                           standard: .eu)
        XCTAssertEqual(peanut.nutriScore?.category, .fats); XCTAssertEqual(peanut.nutriScore?.score, 8); XCTAssertEqual(peanut.nutriScore?.letter, .C)
        // 从每 100 g + 液体密度构造时记住密度
        XCTAssertEqual(HealthNutrition(per100g: 100, extras: NutrientExtras(), liquidDensity: 0.92).density, 0.92)
    }

    // MARK: 添加剂的地区差异

    private func found(_ text: String, _ s: HealthStandard, _ id: String) -> FoundAdditive? {
        ProductHealth.analyze(ingredients: text, nutrition: nil, standard: s).additives.first { $0.entry?.id == id }
    }

    func testRegionalAdditiveStatus() {
        let tio2 = "配料：白砂糖、二氧化钛"
        XCTAssertEqual(found(tio2, .eu, "tio2")?.tier, .caution)
        XCTAssertEqual(found(tio2, .china, "tio2")?.tier, .note)
        XCTAssertEqual(found(tio2, .fda, "tio2")?.tier, .note)
        XCTAssertTrue(found(tio2, .eu, "tio2")!.note.contains("欧盟已禁用"))
        XCTAssertTrue(ProductHealth.analyze(ingredients: tio2, nutrition: nil, standard: .eu).reasons.contains { $0.id == "caution.tio2" })
        XCTAssertFalse(ProductHealth.analyze(ingredients: tio2, nutrition: nil, standard: .china).reasons.contains { $0.id == "caution.tio2" })

        let red3 = "Ingredients: Sugar, Corn Syrup, Red 3"
        XCTAssertEqual(found(red3, .fda, "erythrosine")?.tier, .caution)
        XCTAssertTrue(found(red3, .fda, "erythrosine")!.note.contains("FDA 已撤销批准"))
        XCTAssertEqual(found(red3, .china, "erythrosine")?.tier, .note)

        let bvo = "Ingredients: Water, Sugar, Brominated Vegetable Oil"
        for s in HealthStandard.allCases { XCTAssertEqual(found(bvo, s, "bvo")?.tier, .caution, s.rawValue) }

        let ada = "Ingredients: Enriched Flour, Azodicarbonamide"
        XCTAssertEqual(found(ada, .eu, "ada")?.tier, .caution)
        XCTAssertEqual(found(ada, .fda, "ada")?.tier, .note)
        XCTAssertEqual(found(ada, .china, "ada")?.tier, .caution, "中国 2025-02-08 起不得使用")
        XCTAssertTrue(found(ada, .china, "ada")!.note.contains("中国已不许可"))
        XCTAssertTrue(found(bvo, .china, "bvo")!.note.contains("中国未收录"))
        for id in ["brilliantblue", "indigotine"] {
            let text = id == "brilliantblue" ? "Ingredients: Sugar, Blue 1" : "Ingredients: Sugar, Blue 2"
            XCTAssertEqual(found(text, .fda, id)?.tier, .note, id)
            XCTAssertTrue(found(text, .fda, id)!.note.contains("逐步淘汰"), id)
            XCTAssertEqual(found(text, .china, id)?.tier, .permitted, id)
        }
        let carrageenan = AdditiveCatalog.entry(name: "卡拉胶")!.note
        XCTAssertTrue(carrageenan.contains("2001") && carrageenan.contains("婴儿配方"), carrageenan)
        XCTAssertNotNil(found("Ingredients: Flour, E927a", .eu, "ada"), "按 E 编号识别")

        let cyclamate = "配料：水、甜蜜素"
        XCTAssertEqual(found(cyclamate, .fda, "cyclamate")?.tier, .caution)
        XCTAssertEqual(found(cyclamate, .china, "cyclamate")?.tier, .note, "没有地区说明时用默认")

        // 词典里没有的：说明按标准
        let unknown = ProductHealth.analyze(ingredients: "配料：大米、食品添加剂（某某新型稳定剂）", nutrition: nil, standard: .fda).additives.first!
        XCTAssertTrue(unknown.note.contains("美国"))
        // 界面文字不出现标准编号
        for (_, m) in AdditiveCatalog.regional { for (_, r) in m { XCTAssertFalse(r.note.contains("GB") || r.note.contains("CFR") || r.note.contains("Reg"), r.note) } }
    }

    // MARK: 默认与记忆

    func testMigrationFromTwoSettings() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "HealthStandardTests"))
        func fresh(_ health: String?, _ nutrition: String?) -> HealthStandard {
            d.removePersistentDomain(forName: "HealthStandardTests")
            if let health { d.set(health, forKey: HealthStandard.legacyHealthKey) }
            if let nutrition { d.set(nutrition, forKey: HealthStandard.legacyNutritionKey) }
            XCTAssertEqual(HealthStandard.current(in: d), HealthStandard.legacy(in: d), "迁移前也按旧设置读")
            HealthStandard.migrateIfNeeded(d)
            XCTAssertNil(d.object(forKey: HealthStandard.legacyHealthKey), "旧键删掉")
            XCTAssertNil(d.object(forKey: HealthStandard.legacyNutritionKey))
            return HealthStandard(rawValue: d.string(forKey: HealthStandard.storageKey) ?? "")!
        }
        defer { d.removePersistentDomain(forName: "HealthStandardTests") }
        XCTAssertEqual(fresh(nil, nil), .china, "都没设：中国")
        XCTAssertEqual(fresh(nil, "china"), .china)
        XCTAssertEqual(fresh(nil, "us"), .fda)
        XCTAssertEqual(fresh(nil, "both"), .china, "中国 + 美国 → 中国")
        XCTAssertEqual(fresh("", "us"), .fda, "成分健康度“跟随”→ 按饮食分析标准")
        XCTAssertEqual(fresh("eu", "us"), .eu, "成分健康度选过的优先")
        XCTAssertEqual(fresh("fda", "china"), .fda)
        XCTAssertEqual(fresh("bogus", "china"), .china)
        // 已有新设置：不被旧键覆盖
        d.removePersistentDomain(forName: "HealthStandardTests")
        HealthStandard.set(.eu, in: d)
        d.set("us", forKey: HealthStandard.legacyNutritionKey)
        HealthStandard.migrateIfNeeded(d)
        XCTAssertEqual(HealthStandard.current(in: d), .eu)
    }

    // MARK: 评级随标准

    func testGradeAndReasonsPerStandard() {
        let demo = ProductHealthDemo.edit
        for s in HealthStandard.allCases {
            let r = demo.healthReport(standard: s)
            XCTAssertEqual(r.standard, s)
            XCTAssertEqual(r.grade, .caution, s.rawValue)
            XCTAssertFalse(r.lights.isEmpty)
            for x in r.reasons { XCTAssertFalse(x.detail.isEmpty, x.title) }
            // 卡片文字不出现标准编号或英文法规名
            for text in r.reasons.flatMap({ [$0.title, $0.detail] }) + [s.method] {
                for bad in ["GB ", "CFR", "Regulation", "FSA", "NRV", "%DV"] { XCTAssertFalse(text.contains(bad), "\(s): \(text)") }
            }
        }
        XCTAssertNotNil(demo.healthReport(standard: .eu).nutriScore)
        XCTAssertEqual(demo.healthReport(standard: .eu).nutriScore?.letter, .E)
        // 同一份营养数据，不同标准的高低不同：糖 8 g/100 g → 中国中、欧盟中（FSA 5–22.5）；钠 400 → 中国高、欧盟盐 1.0 g 中
        let n = food(sugar: 8, na: 400)
        XCTAssertEqual(lv(n, .china, "钠"), .high)
        XCTAssertEqual(lv(n, .eu, "盐"), .medium)
    }

    // MARK: GB 28050-2025 声称与标示要求

    func testChinaTransFreeClaim() {
        XCTAssertTrue(ProductHealth.chinaClaims(food(trans: 0.3)).contains("无反式脂肪酸"), "≤0.3 g/100 g")
        XCTAssertFalse(ProductHealth.chinaClaims(food(trans: 0.31)).contains("无反式脂肪酸"))
        XCTAssertFalse(ProductHealth.chinaClaims(food(fat: 5)).contains("无反式脂肪酸"), "不知道反式脂肪时不判断")
    }

    func testChinaProteinFiberPer420kJ() {
        // 50 kcal = 209.2 kJ：蛋白质 4 g → 8.0 g/420 kJ ≥6 → 高蛋白；2 g → 4.0 g/420 kJ ≥3 → 蛋白质来源
        XCTAssertTrue(ProductHealth.chinaClaims(food(kcal: 50, protein: 4)).contains("高蛋白"))
        XCTAssertTrue(ProductHealth.chinaClaims(food(kcal: 50, protein: 2)).contains("蛋白质来源"))
        XCTAssertEqual(ProductHealth.chinaClaims(food(kcal: 300, protein: 2)), [], "2 g/100 g、2.8 g/420 kJ 都不够")
        // 60 kcal = 251 kJ：膳食纤维 1 g → 1.67 g/420 kJ ≥1.5 → 膳食纤维来源
        XCTAssertTrue(ProductHealth.chinaClaims(food(kcal: 60, fiber: 1)).contains("膳食纤维来源"))
        XCTAssertTrue(ProductHealth.chinaClaims(food(kcal: 60, fiber: 2)).contains("高膳食纤维"))
        // “0”界限值以下不按能量折算（0.5 g 蛋白质、4 kcal 的饮料不算高蛋白）
        XCTAssertFalse(ProductHealth.chinaClaims(food(kcal: 4, protein: 0.5, ml: true)).contains { $0.contains("蛋白") })
        XCTAssertFalse(ProductHealth.chinaClaims(food(kcal: 3, protein: 1)).contains { $0.contains("蛋白") }, "能量 ≤17 kJ 不折算")
    }

    func testChinaNoLowProteinClaim2025() {
        // 2025 版删去了“低蛋白质”；所有声称里都不应出现
        for p in [0.0, 0.3, 1, 5] {
            XCTAssertFalse(ProductHealth.chinaClaims(food(kcal: 300, protein: p)).contains { $0.contains("低蛋白") })
        }
        XCTAssertEqual(ProductHealth.chinaClaimCondition("低蛋白质", liquid: false), "")
    }

    func testChinaClaimConditionsMatchClaims() {
        XCTAssertEqual(ProductHealth.chinaClaimCondition("低脂", liquid: false), "≤3 g/100 g")
        XCTAssertEqual(ProductHealth.chinaClaimCondition("低脂", liquid: true), "≤1.5 g/100 mL")
        XCTAssertEqual(ProductHealth.chinaClaimCondition("无能量", liquid: false), "≤17 kJ/100 g，脂肪供能 ≤50%")
        XCTAssertEqual(ProductHealth.chinaClaimCondition("低饱和脂肪", liquid: true), "≤0.75 g/100 mL，供能 ≤10%")
        // 每个可能出现的声称都有条件文字
        let all = ProductHealth.chinaClaims(food(fat: 0, sugar: 0.5, na: 5, kcal: 4, protein: 12, fiber: 6, trans: 0))
            + ProductHealth.chinaClaims(food(fat: 3, sat: 1.5, sugar: 5, na: 40, kcal: 300, protein: 6, fiber: 3))
            + ProductHealth.chinaClaims(food(fat: 0, na: 120, kcal: 40))
            + ProductHealth.chinaClaims(food(fat: 1, sat: 0.1))
        XCTAssertEqual(Set(all).count, 16, "\(Set(all))")
        for c in all { XCTAssertFalse(ProductHealth.chinaClaimCondition(c, liquid: false).isEmpty, c) }
    }

    /// 成品营养分析（LabelAnalysisView）与成分健康度卡片用同一套中国规则
    func testLabelAnalysisUsesSharedChinaRules() {
        func texts(_ p: Per100, _ e: NutrientExtras = NutrientExtras(), density: Double? = nil) -> [String] {
            LabelAnalysisView.claimTexts(LabelAnalysisView.nutrition(per100: p, extras: e, liquidDensity: density, servingGrams: 100), standard: .china)
        }
        // 固体也能“无能量”（旧版只对液体判断）
        XCTAssertTrue(texts(Per100(kcal: 4, protein: 0, carbs: 1, fat: 0)).contains("无能量（≤17 kJ/100 g，脂肪供能 ≤50%）"))
        // 脂肪供能 > 50% 不算低能量（旧版没有这一条）
        XCTAssertFalse(texts(Per100(kcal: 40, protein: 0, carbs: 4, fat: 2.3)).contains { $0.hasPrefix("低能量") })
        XCTAssertTrue(texts(Per100(kcal: 40, protein: 0, carbs: 4, fat: 2.26)).contains { $0.hasPrefix("低能量") })
        // 钠分无钠 / 极低钠 / 低钠三档（旧版只有低钠）
        XCTAssertTrue(texts(Per100(kcal: 200, protein: 0, carbs: 50, fat: 0), NutrientExtras(sodiumMg: 30)).contains("极低钠（≤40 mg/100 g）"))
        // 液体按每 100 mL（密度换算）
        let milk = texts(Per100(kcal: 60, protein: 3.1, carbs: 4.8, fat: 1.4), NutrientExtras(sugar: 4.8, sodiumMg: 40), density: 1.03)
        XCTAssertTrue(milk.contains("低脂（≤1.5 g/100 mL）"))
        XCTAssertTrue(milk.contains { $0.hasPrefix("蛋白质来源") }, "3.19 g/100 mL ≥3（液体高蛋白要 ≥6）；每 420 kJ 5.2 g 不到 6")

        // 与 LabelEdit → 成分健康度卡片的判断一致
        var edit = LabelEdit()
        edit.kcal = 40; edit.protein = 1; edit.fat = 2.3; edit.carbs = 5; edit.saturatedFat = 0.2; edit.sugar = 3; edit.sodiumMg = 30
        edit.fiber = 2; edit.transFat = 0
        let p = edit.per100Values
        let fromView = LabelAnalysisView.nutrition(per100: Per100(kcal: p.kcal, protein: p.protein, carbs: p.carbs, fat: p.fat),
                                                        extras: p.extras, liquidDensity: nil, servingGrams: 100)
        XCTAssertEqual(ProductHealth.chinaClaims(fromView), ProductHealth.chinaClaims(edit.healthNutrition!))
        XCTAssertEqual(ProductHealth.chinaLights(fromView).map(\.level), ProductHealth.chinaLights(edit.healthNutrition!).map(\.level))
        let report = edit.healthReport(standard: .china)
        let claimTitle = report.reasons.first { $0.id == "claims" }?.title ?? ""
        for c in ProductHealth.chinaClaims(fromView) { XCTAssertTrue(claimTitle.contains(c), c) }

        // “偏高”与卡片一致：每 100 g 达到参考量 20%
        let cautions = LabelAnalysisView.cautions(food(fat: 12, sugar: 9, na: 400), standard: .china)
        XCTAssertEqual(cautions.count, 2)
        XCTAssertTrue(cautions[0].hasPrefix("脂肪偏高（参考值 20%）"))
        XCTAssertTrue(cautions[1].hasPrefix("钠偏高（参考值 20%）"))
    }

    func testChinaMandatoryNutrients2025() {
        XCTAssertEqual(ChinaLabelRules.mandatory, ["能量", "蛋白质", "脂肪", "饱和脂肪", "碳水化合物", "糖", "钠"], "GB 28050-2025 4.1：1+6")
        var e = LabelEdit()
        XCTAssertEqual(ChinaLabelRules.missingMandatory(e), ChinaLabelRules.mandatory)
        e.kcal = 0; e.protein = 8; e.fat = 8.9; e.carbs = 66; e.sodiumMg = 320
        XCTAssertEqual(ChinaLabelRules.missingMandatory(e), ["饱和脂肪", "糖"], "数值 0 算已填")
        let hint = ChinaLabelRules.missingHint(e) ?? ""
        XCTAssertTrue(hint.contains("还空着：饱和脂肪、糖"))
        XCTAssertTrue(hint.hasPrefix("中国标准"), "设置、关于以外只用短名")
        XCTAssertFalse(hint.contains("GB"), "不写标准编号")
        e.saturatedFat = 1; e.sugar = 0
        XCTAssertNil(ChinaLabelRules.missingHint(e))
        // 只对中国大陆格式提示
        XCTAssertTrue(ChinaLabelRules.appliesTo(format: "中国营养成分表", rawLines: ["营养成分表", "能量 100千焦"]))
        XCTAssertFalse(ChinaLabelRules.appliesTo(format: "美国 Nutrition Facts", rawLines: ["Nutrition Facts"]))
        XCTAssertFalse(ChinaLabelRules.appliesTo(format: "中国营养成分表", rawLines: ["營養標示", "熱量 100大卡"]), "台湾标示的强制项不同")
    }

    func testSaltOilSugarStatementOnlyInSettings() {
        // 4.5 对所有须标营养标签的预包装食品都要求，不随产品高低：只写进标准说明
        XCTAssertEqual(ChinaLabelRules.saltOilSugarStatement, "儿童青少年应避免过量摄入盐油糖")
        XCTAssertTrue(ChinaLabelRules.settingsNote.contains("“儿童青少年应避免过量摄入盐油糖”"))
        XCTAssertTrue(ChinaLabelRules.settingsNote.hasPrefix("GB 28050-2025 "))
        XCTAssertFalse(ChinaLabelRules.settingsNote.contains("2011"), "不特别说明新旧版的改动")
        XCTAssertFalse(ChinaLabelRules.settingsNote.contains("2025 版"))
        let r = ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 30, sugar: 40, na: 2000, kcal: 500), standard: .china)
        XCTAssertFalse(r.reasons.contains { ($0.title + $0.detail).contains("盐油糖") }, "不当作产品提示")
    }

    func testShortNamesOutsideSettings() {
        // 卡片、成品营养分析用短名，不写标准编号
        for s in HealthStandard.allCases {
            XCTAssertFalse(s.method.contains("GB"), s.title)
            XCTAssertFalse(s.method.contains("食品安全国家标准"))
        }
        let r = ProductHealth.analyze(ingredients: "配料：小麦粉、白砂糖、食用盐、山梨酸钾", nutrition: food(fat: 3, sat: 1, sugar: 5, na: 100, kcal: 300, protein: 12),
                                      standard: .china)
        for reason in r.reasons { XCTAssertFalse((reason.title + reason.detail).contains("GB"), reason.title) }
        for c in ProductHealth.chinaClaims(food(fat: 3, sugar: 5, na: 100, kcal: 40)) {
            XCTAssertFalse(ProductHealth.chinaClaimCondition(c, liquid: false).contains("GB"))
        }
        // 设置里的完整名称不带“食品安全国家标准”
        XCTAssertEqual(ChinaNRV.fullName, "GB 28050-2025《预包装食品营养标签通则》")
        XCTAssertFalse(HealthStandard.china.fullTitle.contains("食品安全国家标准"))
    }
}
