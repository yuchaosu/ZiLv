import XCTest
import SwiftData
@testable import ZiLv

/// 配料表解析、添加剂词典匹配、成分健康度评级、交通灯、旧数据兼容
@MainActor
final class ProductHealthTests: XCTestCase {

    private func names(_ text: String) -> [String] { IngredientParser.parse(text).ingredients.map(\.name) }
    private func additiveIDs(_ text: String) -> Set<String> {
        Set(ProductHealth.analyze(ingredients: text, nutrition: nil).additives.compactMap { $0.entry?.id })
    }

    // MARK: 解析

    func testChineseListWithNestedParentheses() {
        let list = IngredientParser.parse("配料表：小麦粉、白砂糖、植物油（棕榈油、大豆油）、食品添加剂（山梨酸钾、柠檬黄、焦糖色（亚硫酸铵法））、食用盐")
        let n = list.ingredients.map(\.name)
        XCTAssertEqual(Array(n.prefix(3)), ["小麦粉", "白砂糖", "植物油"])
        XCTAssertTrue(n.contains("棕榈油") && n.contains("大豆油"))
        XCTAssertTrue(n.contains("山梨酸钾") && n.contains("柠檬黄"))
        XCTAssertTrue(n.contains("焦糖色亚硫酸铵法"), "制法括注并入名称：\(n)")
        XCTAssertFalse(n.contains("食品添加剂"), "总称不算一样配料")
        XCTAssertEqual(list.topLevelCount, 5)
        let sorbate = list.items.first { $0.name == "山梨酸钾" }!
        XCTAssertEqual(sorbate.depth, 1)
        XCTAssertEqual(sorbate.topIndex, 3)
        XCTAssertTrue(sorbate.inAdditiveGroup)
    }

    func testEnglishListWithECodesAndClassLabels() {
        let list = IngredientParser.parse("INGREDIENTS: Sugar, Wheat Flour, Palm Oil, Preservative (E211), Sweetener: Aspartame, Colour (Tartrazine), Contains 2% or less of: Salt, Natural Flavor.")
        let n = list.ingredients.map(\.name)
        XCTAssertEqual(n.first, "Sugar")
        XCTAssertTrue(n.contains("Aspartame"))
        XCTAssertTrue(n.contains("Tartrazine"))
        XCTAssertTrue(n.contains("Salt"))
        let pres = list.ingredients.first { $0.codes.contains("211") }
        XCTAssertNotNil(pres)
        XCTAssertEqual(pres?.classHint, .preservative)
        let ids = additiveIDs("Ingredients: Sugar, Preservative (E211), Sweetener: Aspartame, Colour (Tartrazine), Natural Flavor")
        XCTAssertEqual(ids, ["benzoate", "aspartame", "tartrazine", "flavoring"])
    }

    func testINSNumbersAndFullWidthAndTraditional() {
        // 全角括号 / 逗号、繁体（台湾标签）、INS 编号括注
        let text = "成分：水，果糖，檸檬酸（330），苯甲酸鈉（211），三氯蔗糖（INS 955）"
        let list = IngredientParser.parse(text)
        let n = list.ingredients.map(\.name)
        XCTAssertTrue(n.contains("柠檬酸"), "繁体转简体：\(n)")
        XCTAssertEqual(list.ingredients.first { $0.name == "柠檬酸" }?.codes, ["330"])
        XCTAssertEqual(additiveIDs(text), ["citric", "benzoate", "sucralose"])
    }

    func testOCRNoise() {
        // 汉字之间的空格、换行断词、百分比、E 编号里的 O / l、错一个字
        let text = "配料:饮用水、白砂 糖、浓缩苹\n果汁(≥5%)、山梨酸钟、E2l1、三氯蔗糠、二氧化钦、*"
        let n = names(text)
        XCTAssertTrue(n.contains("白砂糖"), "\(n)")
        XCTAssertTrue(n.contains("浓缩苹果汁"), "\(n)")
        XCTAssertFalse(n.contains(where: { $0.contains("%") }))
        XCTAssertFalse(n.contains("*"))
        XCTAssertEqual(additiveIDs(text), ["sorbate", "benzoate", "sucralose"], "二氧化钦 可能是钛也可能是硫：不猜")
    }

    func testCommaInsideNamesAndDigits() {
        let n = names("配料：植物油、单,双甘油脂肪酸酯、1,2-丙二醇、阿斯巴甜（含苯丙氨酸）")
        XCTAssertTrue(n.contains("单双甘油脂肪酸酯"), "\(n)")
        XCTAssertTrue(n.contains("1,2-丙二醇"), "\(n)")
        XCTAssertTrue(n.contains("阿斯巴甜"))
        XCTAssertFalse(n.contains("含苯丙氨酸"), "说明性括注不算配料")
    }

    func testExtractSectionFromWholeLabelPhoto() {
        // 一张照片里同时有营养成分表和配料表
        let lines = ["产品名称：苏打饼干", "配料：小麦粉、植物油、食用盐、", "碳酸氢钠、酵母", "致敏物质提示：含有麸质",
                     "营养成分表", "项目 每100克 NRV%", "能量 1900千焦 23%", "产品标准号：GB/T 20980", "保质期：12个月"]
        let s = IngredientParser.extractSection(lines: lines)
        XCTAssertNotNil(s)
        XCTAssertTrue(s!.hasPrefix("小麦粉、植物油、食用盐、碳酸氢钠、酵母"), s!)
        XCTAssertTrue(s!.contains("致敏物质提示"))
        XCTAssertFalse(s!.contains("能量"))
        XCTAssertFalse(s!.contains("保质期"))
        let list = IngredientParser.parse(s!)
        XCTAssertEqual(list.topLevelCount, 5)
        XCTAssertEqual(list.allergenStatement, "含有麸质")
        // 没有“配料”字样
        XCTAssertNil(IngredientParser.extractSection(lines: ["营养成分表", "能量 100千焦"]))
        // 英文
        let en = IngredientParser.extractSection(lines: ["Nutrition Facts", "Ingredients: water, sugar,", "citric acid.", "Best before: see cap"])
        XCTAssertEqual(en, "water, sugar, citric acid.")
    }

    func testPastedWholeLabelCutsAtStopWords() {
        let n = names("配料：水、白砂糖\n产品标准号：Q/ABC 0001S\n贮存条件：常温")
        XCTAssertEqual(n, ["水", "白砂糖"])
    }

    // MARK: 词典

    func testCatalogSynonymsAndCodes() {
        let cases: [(String, String)] = [
            ("乙酰磺胺酸钾", "acesulfame"), ("安赛蜜", "acesulfame"), ("Acesulfame K", "acesulfame"),
            ("环己基氨基磺酸钠", "cyclamate"), ("甜菊糖苷", "steviol"), ("罗汉果提取物", "mogroside"), ("D-阿洛酮糖", "allulose"),
            ("赤藓糖醇", "erythritol"), ("麦芽糖醇液", "maltitol"), ("山梨糖醇", "sorbitol"),
            ("山梨酸", "sorbate"), ("Potassium Sorbate", "sorbate"), ("苯甲酸钠", "benzoate"), ("脱氢乙酸钠", "dehydroacetate"),
            ("丙酸钙", "propionate"), ("尼泊金乙酯", "paraben"), ("亚硝酸钠", "nitrite"), ("焦亚硫酸钠", "sulfite"),
            ("乳酸链球菌素", "nisin"), ("纳他霉素", "natamycin"), ("日落黄铝色淀", "sunsetyellow"), ("胭脂红", "ponceau4r"),
            ("诱惑红", "allurared"), ("亮蓝", "brilliantblue"), ("焦糖色", "caramel"), ("二氧化钛", "tio2"), ("味精", "msg"),
            ("5'-呈味核苷酸二钠", "nucleotides"), ("卡拉胶", "carrageenan"), ("三聚磷酸钠", "phosphate"), ("TBHQ", "tbhq"),
            ("特丁基对苯二酚", "tbhq"), ("丁基羟基茴香醚", "bha"), ("聚山梨酯80", "polysorbate"), ("羧甲基纤维素钠", "cmc"),
            ("单双甘油脂肪酸酯", "monoglycerides"), ("Mono- and Diglycerides", "monoglycerides"), ("纽甜", "neotame"),
        ]
        for (name, id) in cases { XCTAssertEqual(AdditiveCatalog.entry(name: name)?.id, id, name) }
        XCTAssertEqual(AdditiveCatalog.entry(code: "E211")?.id, "benzoate")
        XCTAssertEqual(AdditiveCatalog.entry(code: "ins 950")?.id, "acesulfame")
        XCTAssertEqual(AdditiveCatalog.entry(code: "150d")?.id, "caramel34")
        XCTAssertEqual(AdditiveCatalog.entry(code: "160a(ii)")?.id, "naturalcolor")
        XCTAssertEqual(AdditiveCatalog.entry(name: "焦糖色亚硫酸铵法")?.id, "caramel34", "长的同义词优先")
        // 不该误配
        XCTAssertNil(AdditiveCatalog.entry(name: "白砂糖"))
        XCTAssertNil(AdditiveCatalog.entry(name: "小麦粉"))
        XCTAssertNil(AdditiveCatalog.entry(name: "pecan"))
        XCTAssertGreaterThanOrEqual(AdditiveCatalog.entries.count, 90)
        // 编号不重复
        var seen: [String: String] = [:]
        for e in AdditiveCatalog.entries { for c in e.codes {
            XCTAssertNil(seen[c], "编号 \(c) 同时属于 \(seen[c] ?? "") 和 \(e.id)"); seen[c] = e.id
        } }
        XCTAssertEqual(Set(AdditiveCatalog.entries.map(\.id)).count, AdditiveCatalog.entries.count)
    }

    func testIngredientFlagsAndAllergens() {
        XCTAssertEqual(IngredientFlags.flags(for: "果葡糖浆"), [.addedSugar])
        XCTAssertEqual(IngredientFlags.flags(for: "蜂蜜"), [.addedSugar])
        XCTAssertTrue(IngredientFlags.flags(for: "低聚果糖").isEmpty, "膳食纤维不算添加糖")
        XCTAssertTrue(IngredientFlags.flags(for: "部分氢化植物油").contains(.hydrogenatedOil))
        XCTAssertTrue(IngredientFlags.flags(for: "植脂末").contains(.transFatRisk))
        XCTAssertTrue(IngredientFlags.flags(for: "代可可脂").contains(.transFatRisk))
        XCTAssertTrue(IngredientFlags.flags(for: "Partially Hydrogenated Soybean Oil").contains(.hydrogenatedOil))
        XCTAssertTrue(IngredientFlags.flags(for: "食用盐").contains(.salt))
        XCTAssertTrue(IngredientFlags.flags(for: "小麦粉").contains(.refinedCarb))
        XCTAssertFalse(IngredientFlags.flags(for: "全麦粉").contains(.refinedCarb))

        XCTAssertEqual(IngredientFlags.allergens(in: "全脂乳粉"), [.milk])
        XCTAssertTrue(IngredientFlags.allergens(in: "乳化剂").isEmpty, "乳化剂与乳无关")
        XCTAssertTrue(IngredientFlags.allergens(in: "乳酸").isEmpty)
        XCTAssertTrue(IngredientFlags.allergens(in: "大豆油").isEmpty, "精炼大豆油不算")
        XCTAssertEqual(IngredientFlags.allergens(in: "大豆分离蛋白"), [.soy])
        XCTAssertEqual(IngredientFlags.allergens(in: "鱿鱼"), [.mollusc])
        XCTAssertEqual(IngredientFlags.allergens(in: "虾仁"), [.crustacean])
        XCTAssertEqual(IngredientFlags.allergens(in: "Peanut Butter"), [.peanut])
        XCTAssertEqual(IngredientFlags.allergens(in: "含有小麦、蛋、乳制品、芝麻"), [.gluten, .egg, .milk, .sesame])
        XCTAssertTrue(IngredientFlags.allergens(in: "麦芽糊精").isEmpty)
    }

    // MARK: 评级

    func testSimpleProductIsGood() {
        let r = ProductHealth.analyze(ingredients: "配料：生牛乳", nutrition: HealthNutrition(fat: 3.6, saturatedFat: 2.3, sugar: 4.8, sodiumMg: 60))
        XCTAssertEqual(r.nova, 1)
        XCTAssertTrue(r.reasons.contains { $0.id == "simple" })
        XCTAssertEqual(r.allergens, [.milk])
        // 饱和脂肪 2.3 是黄灯，其余绿灯
        XCTAssertEqual(r.lights.first { $0.nutrient == "饱和脂肪" }?.level, .medium)
        XCTAssertEqual(r.grade, .good)
    }

    func testSweetenedDrinkIsFair() {
        let text = "配料：水、二氧化碳、焦糖色、磷酸、阿斯巴甜（含苯丙氨酸）、安赛蜜、苯甲酸钠、食用香精、咖啡因"
        let r = ProductHealth.analyze(ingredients: text, nutrition: HealthNutrition(perML: true, fat: 0, saturatedFat: 0, sugar: 0, sodiumMg: 10))
        XCTAssertEqual(r.sweeteners.map(\.name), ["阿斯巴甜", "安赛蜜"])
        XCTAssertEqual(r.counts.first { $0.group == "代糖" }?.count, 2)
        XCTAssertEqual(r.counts.first { $0.group == "防腐剂" }?.count, 1)
        XCTAssertEqual(r.nova, 4)
        XCTAssertTrue(r.reasons.contains { $0.id == "nss" && $0.severity == .minor })
        XCTAssertTrue(r.reasons.contains { $0.id == "nova4" })
        XCTAssertTrue(r.reasons.contains { $0.id == "preservative" && $0.severity == .info }, "许可的防腐剂只作提示")
        XCTAssertEqual(r.grade, .fair)
        // 每条理由都有说明
        for x in r.reasons { XCTAssertFalse(x.detail.isEmpty, x.title) }
    }

    func testHydrogenatedOilAndSugarFirstIsCaution() {
        let text = "配料：白砂糖、小麦粉、部分氢化植物油、可可粉、食用盐、食品添加剂（柠檬黄、日落黄、二氧化钛）"
        let r = ProductHealth.analyze(ingredients: text, nutrition: HealthNutrition(fat: 25, saturatedFat: 12, sugar: 40, sodiumMg: 200))
        XCTAssertTrue(r.reasons.contains { $0.id == "hydrogenated" && $0.severity == .major })
        XCTAssertTrue(r.reasons.contains { $0.id == "sugar.top" }, "白砂糖在第 1 位")
        XCTAssertTrue(r.reasons.contains { $0.id == "caution.tio2" })
        XCTAssertEqual(r.counts.first { $0.group == "色素" }?.count, 3)
        XCTAssertEqual(r.lights.filter { $0.level == .high }.map(\.nutrient), ["脂肪", "饱和脂肪", "糖"])
        XCTAssertEqual(r.grade, .caution)
        // 严重的排在前面
        XCTAssertEqual(r.reasons.first?.severity, .major)
    }

    func testTransFatZeroSoftensCreamerFlag() {
        let r = ProductHealth.analyze(ingredients: "配料：植脂末、白砂糖、速溶咖啡",
                                      nutrition: HealthNutrition(fat: 10, saturatedFat: 4, sugar: 10, sodiumMg: 50, transFat: 0))
        XCTAssertEqual(r.reasons.first { $0.id == "transrisk" }?.severity, .info)
        XCTAssertTrue(r.reasons.contains { $0.id == "sugar.top" })
    }

    func testNoDataNoGrade() {
        XCTAssertNil(ProductHealth.analyze(ingredients: nil, nutrition: nil).grade)
        XCTAssertNil(ProductHealth.analyze(ingredients: "  ", nutrition: HealthNutrition(fat: 3, saturatedFat: nil, sugar: nil, sodiumMg: nil)).grade)
        // 只有营养（两项以上）也能评
        XCTAssertNotNil(ProductHealth.analyze(ingredients: nil, nutrition: HealthNutrition(fat: 3, saturatedFat: 1, sugar: nil, sodiumMg: nil)).grade)
    }

    func testUnknownAdditiveInGroupStillCounted() {
        let r = ProductHealth.analyze(ingredients: "配料：大米、食品添加剂（某某新型稳定剂、防腐剂）", nutrition: nil)
        XCTAssertEqual(r.additives.count, 2)
        XCTAssertTrue(r.additives.allSatisfy { $0.entry == nil })
        XCTAssertTrue(r.additives.contains { $0.category == .preservative })
    }

    // MARK: 交通灯（FSA 每 100 g / 100 mL）

    func testTrafficLightThresholds() {
        func lv(_ n: HealthNutrition, _ k: String) -> TrafficLevel? { ProductHealth.lights(n).first { $0.nutrient == k }?.level }
        XCTAssertEqual(lv(HealthNutrition(fat: 3, saturatedFat: nil, sugar: nil, sodiumMg: nil), "脂肪"), .low)
        XCTAssertEqual(lv(HealthNutrition(fat: 3.1, saturatedFat: nil, sugar: nil, sodiumMg: nil), "脂肪"), .medium)
        XCTAssertEqual(lv(HealthNutrition(fat: 17.6, saturatedFat: nil, sugar: nil, sodiumMg: nil), "脂肪"), .high)
        XCTAssertEqual(lv(HealthNutrition(fat: nil, saturatedFat: 5.1, sugar: nil, sodiumMg: nil), "饱和脂肪"), .high)
        XCTAssertEqual(lv(HealthNutrition(fat: nil, saturatedFat: nil, sugar: 22.5, sodiumMg: nil), "糖"), .medium)
        XCTAssertEqual(lv(HealthNutrition(fat: nil, saturatedFat: nil, sugar: 22.6, sodiumMg: nil), "糖"), .high)
        // 盐 = 钠 × 2.5：120 mg 钠 = 0.3 g 盐（低）；601 mg = 1.5 g 以上（高）
        XCTAssertEqual(lv(HealthNutrition(fat: nil, saturatedFat: nil, sugar: nil, sodiumMg: 120), "盐"), .low)
        XCTAssertEqual(lv(HealthNutrition(fat: nil, saturatedFat: nil, sugar: nil, sodiumMg: 601), "盐"), .high)
        // 饮料阈值更低：糖 11.25 g/100 mL 以上为高
        XCTAssertEqual(lv(HealthNutrition(perML: true, fat: nil, saturatedFat: nil, sugar: 11.3, sodiumMg: nil), "糖"), .high)
        XCTAssertEqual(lv(HealthNutrition(perML: true, fat: nil, saturatedFat: nil, sugar: 2.5, sodiumMg: nil), "糖"), .low)
        XCTAssertTrue(ProductHealth.lights(HealthNutrition(fat: nil, saturatedFat: nil, sugar: nil, sodiumMg: nil)).isEmpty)
        // 液体：每 100 g × 密度 = 每 100 mL
        let liquid = HealthNutrition(per100g: 0, extras: NutrientExtras(sugar: 10), liquidDensity: 1.05)
        XCTAssertTrue(liquid.perML)
        XCTAssertEqual(liquid.sugar!, 10.5, accuracy: 0.001)
        XCTAssertNil(liquid.sodiumMg)
    }

    // MARK: 数据：保存、旧数据、来源合并

    func testCustomFoodRoundTripAndLegacyDefault() throws {
        let c = try ModelContainer(for: CustomFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let old = CustomFood(name: "旧饼干", per100: Per100(kcal: 450, protein: 6, carbs: 70, fat: 15), source: .label)
        c.mainContext.insert(old)
        XCTAssertNil(old.ingredientsText, "旧数据没有配料表")
        XCTAssertEqual(LabelEdit(food: old).ingredientsText, "")
        XCTAssertNil(old.healthReport.list.items.first)

        var e = LabelEdit(food: old)
        e.ingredientsText = "  配料：小麦粉、白砂糖  "
        e.apply(to: old, kind: .product)
        XCTAssertEqual(old.ingredientsText, "配料：小麦粉、白砂糖")
        XCTAssertTrue(old.healthReport.hasIngredients)
        e.ingredientsText = "   "
        e.apply(to: old, kind: .product)
        XCTAssertNil(old.ingredientsText, "清空后存 nil")

        // 记一餐时配料表随记录带上（详情页显示）；食材不带
        old.ingredientsText = "配料：小麦粉"
        XCTAssertEqual(old.ingredient(for: .meal).ingredientsText, "配料：小麦粉")
        old.kind = .ingredient
        XCTAssertNil(old.ingredient(for: .meal).ingredientsText)
    }

    func testLegacyIngredientJSONDecodes() throws {
        // 旧版本记录里的食材 JSON 没有 ingredientsText 键
        let i = Ingredient(name: "饼干", variant: "", amount: 1, unit: "份", unitGrams: 30,
                           per100: Per100(kcal: 450, protein: 6, carbs: 70, fat: 15), source: .label)
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(i)) as! [String: Any]
        obj.removeValue(forKey: "ingredientsText")
        let data = try JSONSerialization.data(withJSONObject: [obj])
        let decoded = Ingredient.decode(data)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertNil(decoded[0].ingredientsText)
    }

    func testBarcodeIngredientsOnlyFillWhenEmpty() throws {
        let json = """
        {"status":1,"product":{"product_name":"Cola","nutriments":{"energy-kcal_100g":42,"sugars_100g":10.6},
         "ingredients_text":"Carbonated water, sugar, colour (caramel E150d), phosphoric acid","additives_tags":["en:e150d","en:e338"]}}
        """
        let r = try OpenFoodFacts.parse(Data(json.utf8), barcode: "12345678")
        XCTAssertTrue(r.ingredientsText.hasPrefix("Carbonated water"))
        let ids = additiveIDs(r.ingredientsText)
        XCTAssertTrue(ids.contains("caramel34") && ids.contains("phosphate"), "\(ids)")

        // 只有添加剂编号
        let tagsOnly = OpenFoodFacts.ingredientsText(["additives_tags": ["en:e330", "en:e211"]])
        XCTAssertEqual(additiveIDs(tagsOnly), ["citric", "benzoate"])

        // 包装上拍的优先：表单已有配料表时不覆盖
        var mine = LabelEdit(); mine.kcal = 40; mine.ingredientsText = "配料：水、白砂糖"
        var sources: [NutritionSource] = []
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: LabelEdit(source: r)), to: &sources, edit: &mine, ownName: "手填")
        XCTAssertEqual(mine.ingredientsText, "配料：水、白砂糖")
        var empty = LabelEdit(); empty.kcal = 40
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: LabelEdit(source: r)), to: &sources, edit: &empty, ownName: "手填")
        XCTAssertEqual(empty.ingredientsText, r.ingredientsText)
    }

    func testDemoDataHasIngredients() {
        XCTAssertFalse(TourDemo.labelReading.ingredientsText.isEmpty)
        let demo = ProductHealthDemo.edit.healthReport
        XCTAssertEqual(demo.grade, .caution)
        XCTAssertTrue(demo.hasIngredients)
        XCTAssertFalse(demo.allergens.isEmpty)
    }
}
