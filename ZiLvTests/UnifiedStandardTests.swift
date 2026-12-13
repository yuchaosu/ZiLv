import XCTest
@testable import ZiLv

/// App 统一的营养标准（中国 / 美国 FDA / 欧盟）：欧盟参考值、欧盟声称边界、成品营养分析与成分健康度卡片一致、各处都读同一个设置
final class UnifiedStandardTests: XCTestCase {
    private func food(fat: Double? = nil, sat: Double? = nil, sugar: Double? = nil, na: Double? = nil, kcal: Double? = nil,
                      protein: Double? = nil, fiber: Double? = nil, added: Double? = nil, serving: Double? = nil, ml: Bool = false,
                      trans: Double? = nil) -> HealthNutrition {
        HealthNutrition(perML: ml, fat: fat, saturatedFat: sat, sugar: sugar, sodiumMg: na, transFat: trans, kcal: kcal, protein: protein,
                        fiber: fiber, addedSugar: added, serving: serving)
    }

    /// 临时改全局设置，结束后恢复
    private func withStandard(_ s: HealthStandard, _ body: () throws -> Void) rethrows {
        let d = UserDefaults.standard
        let old = d.string(forKey: HealthStandard.storageKey)
        HealthStandard.set(s, in: d)
        defer { if let old { d.set(old, forKey: HealthStandard.storageKey) } else { d.removeObject(forKey: HealthStandard.storageKey) } }
        try body()
    }

    // MARK: 欧盟每日参考摄入量（EFSA）

    func testEFSAAdultValues() {
        let m = MicroReference.targets(sex: .male, age: 30, kcal: 2000, standard: .eu)
        let f = MicroReference.targets(sex: .female, age: 30, kcal: 2000, standard: .eu)
        XCTAssertEqual(m[.vitaminA]?.value, 750); XCTAssertEqual(f[.vitaminA]?.value, 650)
        XCTAssertEqual(m[.vitaminC]?.value, 110); XCTAssertEqual(f[.vitaminC]?.value, 95)
        XCTAssertEqual(m[.vitaminD]?.value, 15); XCTAssertEqual(m[.vitaminD]?.upper, 100)
        XCTAssertEqual(m[.vitaminE]?.value, 13); XCTAssertEqual(f[.vitaminE]?.value, 11); XCTAssertEqual(m[.vitaminE]?.upper, 300)
        XCTAssertEqual(m[.vitaminK]?.value, 70)
        XCTAssertEqual(m[.thiamin]!.value, 0.8, accuracy: 0.001, "0.1 mg/MJ × 8.37 MJ")
        XCTAssertEqual(m[.riboflavin]?.value, 1.6)
        XCTAssertEqual(m[.niacin]?.value, 13, "1.6 mg NE/MJ × 8.37 MJ")
        XCTAssertEqual(m[.vitaminB6]?.value, 1.7); XCTAssertEqual(f[.vitaminB6]?.value, 1.6); XCTAssertEqual(m[.vitaminB6]?.upper, 12)
        XCTAssertEqual(m[.folate]?.value, 330); XCTAssertNil(m[.folate]?.upper, "UL 只针对合成叶酸")
        XCTAssertEqual(m[.vitaminB12]?.value, 4)
        XCTAssertEqual(m[.pantothenicAcid]?.value, 5); XCTAssertEqual(m[.biotin]?.value, 40); XCTAssertEqual(m[.choline]?.value, 400)
        XCTAssertEqual(m[.calcium]?.value, 950); XCTAssertEqual(m[.calcium]?.upper, 2500)
        XCTAssertEqual(MicroReference.targets(sex: .male, age: 20, kcal: 2000, standard: .eu)[.calcium]?.value, 1000, "18–24 岁")
        XCTAssertEqual(m[.phosphorus]?.value, 550); XCTAssertEqual(m[.potassium]?.value, 3500)
        XCTAssertEqual(m[.magnesium]?.value, 350); XCTAssertEqual(f[.magnesium]?.value, 300); XCTAssertNil(m[.magnesium]?.upper)
        XCTAssertEqual(m[.chloride]?.value, 3100)
        XCTAssertEqual(m[.iron]?.value, 11); XCTAssertEqual(f[.iron]?.value, 16)
        XCTAssertEqual(MicroReference.targets(sex: .female, age: 55, kcal: 1800, standard: .eu)[.iron]?.value, 11, "绝经后")
        XCTAssertEqual(m[.zinc]?.value, 11.7); XCTAssertEqual(f[.zinc]?.value, 9.3); XCTAssertEqual(m[.zinc]?.upper, 25)
        XCTAssertEqual(m[.selenium]?.value, 70); XCTAssertEqual(m[.selenium]?.upper, 255)
        XCTAssertEqual(m[.iodine]?.value, 150); XCTAssertEqual(m[.iodine]?.upper, 600)
        XCTAssertEqual(m[.copper]?.value, 1.6); XCTAssertEqual(f[.copper]?.value, 1.3); XCTAssertEqual(m[.copper]?.upper, 5)
        XCTAssertEqual(m[.manganese]?.value, 3); XCTAssertNil(m[.manganese]?.upper)
        XCTAssertEqual(m[.fluoride]?.value, 3.4); XCTAssertEqual(f[.fluoride]?.value, 2.9); XCTAssertNil(m[.fluoride]?.upper, "EFSA 2025 取消成人 UL")
        XCTAssertEqual(m[.molybdenum]?.value, 65); XCTAssertEqual(m[.molybdenum]?.upper, 600)
        XCTAssertNil(m[.chromium], "EFSA 没有铬的 DRV")
        XCTAssertEqual(m[.fiber]?.value, 25)
        XCTAssertEqual(m[.sodium]?.value, 2000); XCTAssertEqual(m[.sodium]?.isLimit, true)
    }

    func testSodiumLimitPerStandard() {
        XCTAssertEqual(HealthStandard.china.sodiumLimitMg, 2000)
        XCTAssertEqual(HealthStandard.fda.sodiumLimitMg, 2300)
        XCTAssertEqual(HealthStandard.eu.sodiumLimitMg, 2000)
    }

    // MARK: 欧盟标签参考摄入量（1169/2011 附录 XIII）

    func testEURIValues() {
        let ri = MicroLabelReference.euRI
        let expected: [Micro: Double] = [
            .vitaminA: 800, .vitaminD: 5, .vitaminE: 12, .vitaminK: 75, .vitaminC: 80, .thiamin: 1.1, .riboflavin: 1.4, .niacin: 16,
            .vitaminB6: 1.4, .folate: 200, .vitaminB12: 2.5, .biotin: 50, .pantothenicAcid: 6, .potassium: 2000, .chloride: 800,
            .calcium: 800, .phosphorus: 700, .magnesium: 375, .iron: 14, .zinc: 10, .copper: 1, .manganese: 2, .fluoride: 3.5,
            .selenium: 55, .chromium: 40, .molybdenum: 50, .iodine: 150,
        ]
        XCTAssertEqual(ri, expected)
        typealias R = HealthReference
        XCTAssertEqual([R.riKcal, R.riKJ, R.riFat, R.riSatFat, R.riCarbs, R.riSugar, R.riProtein, R.riSalt], [2000, 8400, 70, 20, 260, 90, 50, 6])
        XCTAssertEqual(MicroLabelReference.forFormat("欧盟营养声明"), ri)
        XCTAssertEqual(MicroLabelReference.forFormat("美国 Nutrition Facts"), MicroLabelReference.fdaDV)
        XCTAssertEqual(MicroLabelReference.forFormat("中国营养成分表"), MicroLabelReference.chinaNRV)
        XCTAssertEqual(MicroLabelReference.forStandard(.eu), ri)
    }

    // MARK: 欧盟营养声明的识别（百分比按标签本身的格式换算）

    func testEULabelParsing() {
        let lines = ["Nutrition declaration", "Typical values per 100g", "Energy 1046kJ / 250kcal", "Fat 9.0g", "of which saturates 1.2g",
                     "Carbohydrate 30g", "of which sugars 4.0g", "Fibre 6.5g", "Protein 9.5g", "Salt 0.50g", "Iron 21%"]
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.format, "欧盟营养声明")
        XCTAssertEqual(r.saturatedFat ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(r.sodiumMg ?? -1, 200, accuracy: 0.01, "盐 0.5 g = 钠 200 mg")
        XCTAssertEqual(r.micros[.iron] ?? -1, 14 * 0.21, accuracy: 0.001, "按欧盟 RI 14 mg 换算，与设置无关")
        XCTAssertTrue(r.warnings.contains { $0.contains("参考摄入量百分比（欧盟）") })
        XCTAssertFalse(ChinaLabelRules.appliesTo(format: r.format, rawLines: lines))
        // 设置改成美国也不影响换算
        withStandard(.fda) {
            XCTAssertEqual(NutritionLabelParser.parse(lines: lines).micros[.iron] ?? -1, 14 * 0.21, accuracy: 0.001)
        }
        // 美国、中国标签不受影响
        XCTAssertEqual(NutritionLabelParser.parse(lines: ["Nutrition Facts", "Serving size 1 bar (40g)", "Calories 200", "Total Fat 8g", "Sodium 150mg"]).format,
                       "美国 Nutrition Facts")
        XCTAssertEqual(NutritionLabelParser.parse(lines: ["营养成分表", "项目 每100克 NRV%", "能量 1500千焦 18%", "钠 300毫克 15%"]).format, "中国营养成分表")
    }

    // MARK: 欧盟声称（1924/2006 附录）边界

    func testEUClaimBoundaries() {
        func has(_ n: HealthNutrition, _ c: String) -> Bool { ProductHealth.euClaims(n).contains(c) }
        // 能量
        XCTAssertTrue(has(food(kcal: 40), "低能量")); XCTAssertFalse(has(food(kcal: 40.1), "低能量"))
        XCTAssertTrue(has(food(kcal: 20, ml: true), "低能量")); XCTAssertFalse(has(food(kcal: 20.1, ml: true), "低能量"))
        XCTAssertTrue(has(food(kcal: 4, ml: true), "无能量")); XCTAssertFalse(has(food(kcal: 4.1, ml: true), "无能量"))
        XCTAssertFalse(has(food(kcal: 3), "无能量"), "无能量只适用于液体")
        // 脂肪
        XCTAssertTrue(has(food(fat: 0.5), "无脂")); XCTAssertTrue(has(food(fat: 0.6), "低脂"))
        XCTAssertTrue(has(food(fat: 3), "低脂")); XCTAssertFalse(has(food(fat: 3.1), "低脂"))
        XCTAssertTrue(has(food(fat: 1.5, ml: true), "低脂")); XCTAssertFalse(has(food(fat: 1.6, ml: true), "低脂"))
        // 饱和脂肪（含反式）且供能 ≤10%
        XCTAssertTrue(has(food(sat: 0.1), "无饱和脂肪")); XCTAssertFalse(has(food(sat: 0.08, trans: 0.03), "无饱和脂肪"))
        XCTAssertTrue(has(food(sat: 1.5, kcal: 200), "低饱和脂肪")); XCTAssertFalse(has(food(sat: 1.4, kcal: 200, trans: 0.2), "低饱和脂肪"))
        XCTAssertFalse(has(food(sat: 1.5, kcal: 130), "低饱和脂肪"), "13.5 kcal / 130 kcal > 10%")
        XCTAssertTrue(has(food(sat: 0.75, kcal: 70, ml: true), "低饱和脂肪")); XCTAssertFalse(has(food(sat: 0.76, kcal: 70, ml: true), "低饱和脂肪"))
        // 糖
        XCTAssertTrue(has(food(sugar: 0.5), "无糖")); XCTAssertTrue(has(food(sugar: 5), "低糖")); XCTAssertFalse(has(food(sugar: 5.1), "低糖"))
        XCTAssertTrue(has(food(sugar: 2.5, ml: true), "低糖")); XCTAssertFalse(has(food(sugar: 2.6, ml: true), "低糖"))
        // 钠
        XCTAssertTrue(has(food(na: 5), "无钠")); XCTAssertTrue(has(food(na: 5.1), "极低钠")); XCTAssertTrue(has(food(na: 40), "极低钠"))
        XCTAssertTrue(has(food(na: 40.1), "低钠")); XCTAssertTrue(has(food(na: 120), "低钠")); XCTAssertEqual(ProductHealth.euClaims(food(na: 121)), [])
        // 蛋白质供能比
        XCTAssertTrue(has(food(kcal: 100, protein: 3), "蛋白质来源"), "12%")
        XCTAssertFalse(has(food(kcal: 100, protein: 2.9), "蛋白质来源"))
        XCTAssertTrue(has(food(kcal: 100, protein: 5), "高蛋白"), "20%")
        // 纤维：每 100 g 或每 100 kcal
        XCTAssertTrue(has(food(kcal: 400, fiber: 3), "膳食纤维来源")); XCTAssertFalse(has(food(kcal: 400, fiber: 2.9), "膳食纤维来源"))
        XCTAssertTrue(has(food(kcal: 400, fiber: 6), "高膳食纤维"))
        XCTAssertTrue(has(food(kcal: 50, fiber: 1.5), "高膳食纤维"), "3 g/100 kcal")
        XCTAssertTrue(has(food(kcal: 100, fiber: 1.5), "膳食纤维来源"), "1.5 g/100 kcal")
        // 每个声称都有条件文字
        let all = ProductHealth.euClaims(food(fat: 0.6, sat: 0.05, sugar: 0.4, na: 3, kcal: 30, protein: 2, fiber: 2))
            + ProductHealth.euClaims(food(fat: 0.3, sat: 1, sugar: 3, na: 30, kcal: 100, protein: 25, fiber: 7))
            + ProductHealth.euClaims(food(na: 100, kcal: 3, protein: 0.1, ml: true))
        for c in all { XCTAssertFalse(ProductHealth.euClaimCondition(c, liquid: false).isEmpty, c) }
    }

    func testFDAClaimsCalorieAndProtein() {
        XCTAssertEqual(ProductHealth.fdaClaims(food(kcal: 100, serving: 40)), ["低能量"])
        XCTAssertEqual(ProductHealth.fdaClaims(food(kcal: 101, serving: 40)), [])
        XCTAssertEqual(ProductHealth.fdaClaims(food(kcal: 10, serving: 40)), ["无能量"], "4 kcal/份 <5")
        XCTAssertEqual(ProductHealth.fdaClaims(food(kcal: 100, serving: 30)), [], "小份量：每 50 g 50 kcal > 40")
        XCTAssertEqual(ProductHealth.fdaClaims(food(protein: 25, serving: 40)), ["高蛋白"], "10 g = 20% DV")
        XCTAssertEqual(ProductHealth.fdaClaims(food(protein: 12.5, serving: 40)), ["蛋白质良好来源"], "5 g = 10% DV")
        for c in ["无能量", "低能量", "低脂", "低钠", "高蛋白", "蛋白质良好来源", "高膳食纤维"] {
            XCTAssertFalse(ProductHealth.fdaClaimCondition(c, small: true).isEmpty, c)
        }
        XCTAssertTrue(ProductHealth.fdaClaimCondition("低脂", small: true).contains("每 50 g"))
    }

    // MARK: 成品营养分析与成分健康度卡片同一套规则（三种标准）

    func testLabelAnalysisParityAllStandards() {
        var edit = LabelEdit()
        edit.kcal = 120; edit.protein = 7; edit.fat = 2.5; edit.carbs = 15; edit.saturatedFat = 1.6; edit.sugar = 4; edit.sodiumMg = 650
        edit.fiber = 3.5; edit.transFat = 0; edit.addedSugar = 2; edit.servingGrams = 40
        let p = edit.per100Values
        let n = LabelAnalysisView.nutrition(per100: Per100(kcal: p.kcal, protein: p.protein, carbs: p.carbs, fat: p.fat),
                                            extras: p.extras, liquidDensity: nil, servingGrams: 40)
        XCTAssertEqual(n, edit.healthNutrition!)
        for s in HealthStandard.allCases {
            let report = edit.healthReport(standard: s)
            let claims = ProductHealth.claims(n, standard: s)
            XCTAssertEqual(LabelAnalysisView.claimTexts(n, standard: s).count, claims.count, s.title)
            for (t, c) in zip(LabelAnalysisView.claimTexts(n, standard: s), claims) { XCTAssertTrue(t.hasPrefix(c), "\(s) \(t)") }
            let cardClaims = report.reasons.first { $0.id == "claims" }?.title ?? ""
            for c in claims { XCTAssertTrue(cardClaims.contains(c), "\(s.title) 卡片没有 \(c)") }
            let highs = report.lights.filter { $0.level == .high }.map(\.nutrient)
            let cautions = LabelAnalysisView.cautions(n, standard: s).filter { !$0.contains("反式") }
            XCTAssertEqual(cautions.count, highs.count, s.title)
            for (c, h) in zip(cautions, highs) { XCTAssertTrue(c.hasPrefix(h + "偏高"), "\(s.title) \(c)") }
        }
        // 这组数据三种标准都有声称和“偏高”，确实覆盖到
        XCTAssertFalse(ProductHealth.claims(n, standard: .eu).isEmpty)
        XCTAssertFalse(ProductHealth.claims(n, standard: .fda).isEmpty)
        XCTAssertFalse(LabelAnalysisView.cautions(n, standard: .china).isEmpty)
        XCTAssertTrue(LabelAnalysisView.cautions(n, standard: .eu).contains { $0.hasPrefix("盐偏高") }, "1.6 g 盐 / 100 g > 1.5")
    }

    // MARK: 各处读同一个设置

    func testServicesReadSingleStandard() {
        let avg = Nutrition(calories: 2000, protein: 50, carbs: 175, fat: 100)  // 脂肪 45%、碳水 35%
        var s = PeriodStats(interval: DateInterval(start: .now, duration: 86400))
        s.loggedDays = 1; s.elapsedDays = 1; s.intake = avg
        let targets = MacroTargets(calories: 2000, protein: 50, carbs: 175, fat: 100)
        for std in HealthStandard.allCases {
            withStandard(std) {
                XCTAssertEqual(HealthStandard.current, std)
                XCTAssertEqual(MicroReference.targets(sex: .female, age: 30, kcal: 1800).mapValues(\.value),
                               MicroReference.targets(sex: .female, age: 30, kcal: 1800, standard: std).mapValues(\.value))
                XCTAssertEqual(LabelEdit().healthReport.standard, std)
                let findings = DietAnalyzer.findings(s, targets: targets).map(\.title)
                let label = std == .china ? "中国" : std == .fda ? "美国" : "欧盟"
                XCTAssertTrue(findings.contains("脂肪供能比偏高（\(label)）"), "\(std) \(findings)")
                XCTAssertFalse(findings.contains { $0.contains("供能比") && !$0.contains(label) }, "只按一个标准")
                let tips = DietAnalyzer.suggestions(s, targets: targets, goal: .keepFit, kind: .week)
                XCTAssertEqual(tips.contains { $0.contains("EFSA") }, std == .eu)
                XCTAssertEqual(tips.contains { $0.contains("DGA") }, std == .fda)
                let ctx = SuggestionOptimizer.dietContext(s, targets: targets, profile: UserProfile(), kind: .week, findings: [], rules: [])
                XCTAssertTrue(ctx.contains("营养标准：\(std.title)"))
                XCTAssertTrue(HealthStandard.current.intakeSource.count > 0)
            }
        }
        // 餐次占比（中国膳食指南）只在中国标准下判断；欧盟没有蛋白质供能比范围
        XCTAssertFalse(DietAnalyzer.macroShareFindings(Nutrition(calories: 2000, protein: 200, carbs: 150, fat: 44), standard: .eu)
            .contains { $0.title.contains("蛋白质") })
    }

    /// 源码里不再有旧的两个设置键（只在 HealthStandard 里用于迁移）
    func testNoLegacyStandardKeysInSources() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try swiftFiles(under: root.appendingPathComponent("ZiLv"))
        XCTAssertGreaterThan(files.count, 50)
        for f in files where f.lastPathComponent != "HealthStandard.swift" {
            let text = try String(contentsOf: f, encoding: .utf8)
            for bad in ["NutritionStandard.", "\"nutrition_standard\"", "\"product_health_standard\"", "legacyHealthKey", "legacyNutritionKey"] {
                XCTAssertFalse(text.contains(bad), "\(f.lastPathComponent) 还在用 \(bad)")
            }
        }
    }

    /// 设置、关于以外的界面文字不出现“2025”（不特别说明新版的改动），也不写“2011 版”
    func testNo2025InUserFacingStrings() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try swiftFiles(under: root.appendingPathComponent("ZiLv/Views"))
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#)
        for f in files where !["SettingsView.swift", "AboutView.swift"].contains(f.lastPathComponent) {
            for line in try String(contentsOf: f, encoding: .utf8).components(separatedBy: .newlines) {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("//") { continue }
                let ns = code as NSString
                for m in literal.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
                    let s = ns.substring(with: m.range)
                    XCTAssertFalse(s.contains("2025") || s.contains("2011 版"), "\(f.lastPathComponent)：\(s)")
                }
            }
        }
        // 服务层生成、显示在卡片上的文字
        for s in HealthStandard.allCases {
            XCTAssertFalse(s.method.contains("2025"), s.title)
            let r = ProductHealth.analyze(ingredients: "配料：小麦粉、白砂糖、食用盐", nutrition: food(fat: 3, sat: 1, sugar: 5, na: 100, kcal: 300, protein: 12, serving: 30),
                                          standard: s)
            for reason in r.reasons { XCTAssertFalse((reason.title + reason.detail).contains("2025"), reason.title) }
        }
        XCTAssertFalse(ChinaLabelRules.missingHint(LabelEdit())?.contains("2025") ?? false)
    }

    /// 完整名称只在设置、关于：欧盟法规写双语名称
    func testFullNames() {
        let eu = HealthStandard.eu.fullTitle
        XCTAssertTrue(eu.contains("欧盟食品营养与健康声称法规（Regulation (EC) No 1924/2006 on nutrition and health claims made on foods）"))
        XCTAssertTrue(eu.contains("欧盟食品信息法规（Regulation (EU) No 1169/2011"))
        XCTAssertTrue(eu.contains("欧洲食品安全局膳食参考值（EFSA Dietary Reference Values）"))
        XCTAssertTrue(HealthStandard.fda.fullTitle.contains("美国食品药品监督管理局（FDA, U.S. Food and Drug Administration）"))
        XCTAssertTrue(HealthStandard.china.fullTitle.contains("GB 28050-2025《预包装食品营养标签通则》"))
        XCTAssertEqual(HealthStandard.allCases.map(\.title), ["中国标准", "美国 FDA", "欧盟"])
        for s in HealthStandard.allCases { XCTAssertFalse(s.intakeSource.contains("Regulation"), "页脚用短名") }
    }

    private func swiftFiles(under dir: URL) throws -> [URL] {
        let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)
        return (e?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
    }
}
