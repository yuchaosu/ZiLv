import XCTest
@testable import ZiLv

/// 成分健康度的三种标准：中国（GB 28050 + 每日参考量 20%）、FDA（每份 %DV）、欧盟（FSA 交通灯 + Nutri-Score）
@MainActor
final class HealthStandardTests: XCTestCase {

    private func lv(_ n: HealthNutrition, _ s: HealthStandard, _ k: String) -> TrafficLevel? {
        ProductHealth.lights(n, standard: s).first { $0.nutrient == k }?.level
    }
    private func food(fat: Double? = nil, sat: Double? = nil, sugar: Double? = nil, na: Double? = nil, kcal: Double? = nil,
                      protein: Double? = nil, fiber: Double? = nil, added: Double? = nil, serving: Double? = nil, ml: Bool = false) -> HealthNutrition {
        HealthNutrition(perML: ml, fat: fat, saturatedFat: sat, sugar: sugar, sodiumMg: na, kcal: kcal, protein: protein,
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
        let r = ProductHealth.analyze(ingredients: nil, nutrition: food(fat: 1, sat: 0.5, sugar: 3, na: 100, kcal: 60), standard: .china)
        XCTAssertTrue(r.reasons.contains { $0.id == "claims" && $0.severity == .positive })
        XCTAssertNil(r.nutriScore, "营养评分只在欧盟标准下计算")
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
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 10, na: 140.0 / 0.3, serving: 30)), ["低脂", "低钠"])
        XCTAssertEqual(ProductHealth.fdaClaims(food(fat: 10.1, na: 141.0 / 0.3, serving: 30)), [])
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

    func testDefaultFollowsNutritionStandard() {
        XCTAssertEqual(HealthStandard.resolve(stored: nil, nutrition: .china), .china)
        XCTAssertEqual(HealthStandard.resolve(stored: nil, nutrition: .us), .fda)
        XCTAssertEqual(HealthStandard.resolve(stored: nil, nutrition: .both), .china)
        XCTAssertEqual(HealthStandard.resolve(stored: "", nutrition: .us), .fda)
        XCTAssertEqual(HealthStandard.resolve(stored: "eu", nutrition: .us), .eu)
        XCTAssertEqual(HealthStandard.resolve(stored: "bogus", nutrition: .china), .china)
    }

    func testPersistence() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "HealthStandardTests"))
        d.removePersistentDomain(forName: "HealthStandardTests")
        defer { d.removePersistentDomain(forName: "HealthStandardTests") }
        XCTAssertEqual(HealthStandard.current(in: d), .china, "都没设：中国")
        d.set(NutritionStandard.us.rawValue, forKey: NutritionStandard.storageKey)
        XCTAssertEqual(HealthStandard.current(in: d), .fda, "跟随饮食分析标准")
        HealthStandard.remember(.eu, in: d)
        XCTAssertEqual(d.string(forKey: HealthStandard.storageKey), "eu")
        XCTAssertEqual(HealthStandard.current(in: d), .eu, "记住用户的选择")
        d.set(NutritionStandard.china.rawValue, forKey: NutritionStandard.storageKey)
        XCTAssertEqual(HealthStandard.current(in: d), .eu, "选过之后不再跟随")
        HealthStandard.remember(nil, in: d)
        XCTAssertEqual(HealthStandard.current(in: d), .china)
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
}
