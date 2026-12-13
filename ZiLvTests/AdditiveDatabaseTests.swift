import XCTest
@testable import ZiLv

/// 生成的添加剂 / 配料词典（Data/Additives/additives.json）与它在成分健康度里的用法
final class AdditiveDatabaseTests: XCTestCase {
    private var db: AdditiveDatabase { AdditiveDatabase.shared }

    private func rawFile() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "additives", withExtension: "json"), "数据文件要打进 App")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    // MARK: 数据文件

    func testSchemaIsValid() throws {
        let f = try rawFile()
        XCTAssertEqual(f["version"] as? Int, 1)
        let items = try XCTUnwrap(f["items"] as? [[String: Any]])
        XCTAssertGreaterThan(items.count, 700, "GB 2760 + E 编号 + FDA 至少几百种")
        let kinds: Set<String> = ["a", "p", "e"]
        let codeRe = try NSRegularExpression(pattern: "^[0-9]{3,4}[a-z]?(i{1,3}|iv|v|vi)?$")
        for i in items {
            let k = try XCTUnwrap(i["k"] as? String)
            XCTAssertTrue(kinds.contains(i["t"] as? String ?? ""), k)
            XCTAssertTrue(i["cn"] is String || i["en"] is String, "\(k) 至少要有中文或英文名")
            let st = try XCTUnwrap(i["st"] as? String, k)
            XCTAssertNotNil(st.range(of: "^[pnxu]{3}$", options: .regularExpression), "\(k) 状态格式")
            XCTAssertNotNil(AdditiveCategory(rawValue: i["cat"] as? String ?? ""), "\(k) 类别")
            for c in i["c"] as? [String] ?? [] {
                XCTAssertEqual(codeRe.numberOfMatches(in: c, range: NSRange(location: 0, length: (c as NSString).length)), 1, "\(k) 编号 \(c)")
            }
            if let cn = i["cn"] as? String { XCTAssertFalse(cn.contains(" "), "\(k) 中文名不应有空格") }
        }
        let flavors = try XCTUnwrap(f["flavors"] as? [[String]])
        XCTAssertGreaterThan(flavors.count, 1000, "GB 2760 附录 B 香料")
        for fl in flavors { XCTAssertGreaterThanOrEqual(fl.count, 2); XCTAssertTrue(["p", "n", "x", "u"].contains(fl[1])) }
        let lex = try XCTUnwrap(f["lexicon"] as? [String: [String]])
        for g in lex.keys { XCTAssertNotNil(IngredientGroup(rawValue: g), "配料类别 \(g)") }
        XCTAssertGreaterThan(lex.values.map(\.count).reduce(0, +), 1500)
        XCTAssertEqual(db.records.count, items.count + flavors.count, "全部加载")
    }

    func testNoDuplicateKeys() throws {
        let items = try XCTUnwrap(try rawFile()["items"] as? [[String: Any]])
        let keys = items.compactMap { $0["k"] as? String }
        XCTAssertEqual(keys.count, Set(keys).count, "条目键不重复")
        XCTAssertEqual(Set(db.records.map(\.id)).count, db.records.count, "加载后的 id 不重复（香料以 fl: 开头）")
        // 同一个 GB 2760 名称只出现在一条主名里
        let cn = items.compactMap { $0["cn"] as? String }
        XCTAssertEqual(cn.count, Set(cn).count, "中文主名不重复")
    }

    func testRegionalStatusFacts() throws {
        func rec(_ code: String) throws -> AdditiveRecord { try XCTUnwrap(db.record(code: code), code) }
        XCTAssertEqual(try rec("102").china, .permitted)
        XCTAssertEqual(try rec("102").eu, .permitted)
        XCTAssertEqual(try rec("102").us, .permitted)
        XCTAssertEqual(try rec("123").us, .banned, "苋菜红（FD&C Red No. 2）美国已撤销")
        XCTAssertEqual(try rec("171").eu, .banned, "二氧化钛欧盟 2022 年起禁用")
        XCTAssertEqual(try rec("171").us, .permitted)
        XCTAssertEqual(try rec("952").us, .banned, "甜蜜素：21 CFR 189.135")
        XCTAssertEqual(try rec("212").china, .notListed, "苯甲酸钾不在 GB 2760")
        XCTAssertEqual(try rec("212").eu, .permitted)
        XCTAssertEqual(try rec("960d").eu, .permitted, "E960d 只在欧盟（北爱尔兰）许可")
        XCTAssertTrue(try rec("950").cfr.contains("21 CFR 172.800"))
    }

    // MARK: 匹配

    private func additive(_ s: String) -> AdditiveRecord? { db.additive(s) }

    func testSynonymsSaltFormsAndCodes() {
        XCTAssertEqual(additive("司盘60")?.codes, ["491"], "又名")
        XCTAssertEqual(additive("吐温80")?.codes, ["433"])
        XCTAssertEqual(additive("聚氧乙烯（20）山梨醇酐单油酸酯")?.codes, ["433"], "全角括号")
        XCTAssertEqual(additive("磷酸三钙")?.codes.first, "341iii", "“包括”拆出的单项")
        XCTAssertEqual(additive("L-苹果酸钠盐")?.cn, "L-苹果酸钠", "钠盐 → 钠")
        XCTAssertEqual(additive("一水柠檬酸钾")?.cn, "柠檬酸钾", "结晶水")
        XCTAssertEqual(additive("柠檬酸亚锡二钠")?.category, .thickener)
        XCTAssertEqual(additive("食品级乙酰化二淀粉磷酸酯")?.codes, ["1414"], "前缀")
        XCTAssertEqual(additive("Acetylated distarch adipate")?.cn, "乙酰化双淀粉己二酸酯", "英文名")
        XCTAssertEqual(additive("calcium disodium EDTA")?.codes.first, "385")
        XCTAssertEqual(db.record(code: "E1422")?.cn, "乙酰化双淀粉己二酸酯")
        XCTAssertEqual(db.record(code: "INS 952(ii)")?.cn, "环己基氨基磺酸钙", "罗马数字后缀")
        XCTAssertEqual(db.record(code: "150d")?.cn, "焦糖色(亚硫酸铵法)")
        XCTAssertEqual(db.record(code: "E160b(ii)")?.cn, "胭脂树橙", "子编号并入 GB 的上一级编号")
        XCTAssertEqual(db.record(code: "e 553a")?.en, "Magnesium silicate")
        XCTAssertNotNil(db.record(code: "E-1520"))
        XCTAssertEqual(additive("乙基香兰素")?.kind, .flavoring, "GB 2760 附录 B 香料")
        XCTAssertEqual(additive("Glyceryl Behenate")?.us, .permitted, "FDA 名单里的英文名")
        XCTAssertEqual(additive("Glyceryl Behenate")?.china, .unknown)
    }

    func testCommonIngredientsAreNotAdditives() {
        let cases: [(String, IngredientGroup)] = [
            ("白砂糖", .sugar), ("果葡糖浆", .sugar), ("部分氢化植物油", .oil), ("精炼棕榈油", .oil), ("代可可脂", .oil),
            ("小麦粉", .grain), ("马铃薯淀粉", .starch), ("大豆分离蛋白", .protein), ("全脂乳粉", .dairy), ("鲜鸡蛋", .egg),
            ("低聚果糖", .novel), ("菊粉", .novel), ("硫酸锌", .fortifier), ("维生素B1", .fortifier), ("鲜鸡肉", .meat),
            ("辣椒红油", .oil), ("浓缩苹果汁", .fruit), ("饮用水", .water), ("嗜热链球菌", .microbe), ("whole wheat flour", .grain),
            ("organic cane sugar", .sugar), ("sunflower oil", .oil), ("natural vanilla extract", .extract), ("香草荚", .spice), ("乙醇", .alcohol),
        ]
        for (name, g) in cases {
            XCTAssertEqual(db.match(name), .ingredient(g), name)
        }
    }

    func testOCRNoise() {
        XCTAssertEqual(additive("乙酰化二淀粉磷酸脂")?.codes, ["1414"], "错一个字")
        XCTAssertEqual(additive("辛烯基琥珀酸淀粉纳")?.codes, ["1450"], "钠 → 纳")
        XCTAssertEqual(additive("羟丙基二淀粉 磷酸酯")?.codes, ["1442"], "字间空格")
        XCTAssertEqual(additive("柠檬酸亚锡二钠钠")?.cn, "柠檬酸亚锡二钠", "多一个字")
        // 对不上唯一一种时不猜
        XCTAssertNil(additive("磷酸氢二某"))
    }

    // MARK: 和手写词典一起用

    func testHandWrittenEntriesTakePrecedence() throws {
        let r = ProductHealth.analyze(ingredients: "配料：水、苯甲酸钠、二氧化钛、乙氧基喹", nutrition: nil, standard: .eu)
        let benzoate = try XCTUnwrap(r.additives.first { $0.printed == "苯甲酸钠" })
        XCTAssertEqual(benzoate.entry?.id, "benzoate", "手写条目优先")
        XCTAssertEqual(benzoate.note, AdditiveCatalog.entries.first { $0.id == "benzoate" }?.note, "手写说明不被覆盖")
        XCTAssertEqual(benzoate.info?.en, "Sodium benzoate", "同时带上生成词典的英文名")
        XCTAssertEqual(benzoate.info?.codes, ["211"], "按名称对上具体的编号")
        let tio2 = try XCTUnwrap(r.additives.first { $0.printed == "二氧化钛" })
        XCTAssertEqual(tio2.entry?.id, "tio2")
        XCTAssertEqual(tio2.note, AdditiveCatalog.regional["tio2"]?[.eu]?.note, "手写地区说明优先")
        let starch = try XCTUnwrap(r.additives.first { $0.printed == "乙氧基喹" })
        XCTAssertEqual(starch.entry?.id.hasPrefix("db:"), true, "手写词典没有的用生成词典")
        XCTAssertEqual(starch.category, .preservative)
        XCTAssertEqual(starch.info?.eu, .notListed)
        XCTAssertEqual(starch.tier, .note, "乙氧基喹（INS 324）不在欧盟 E 编号表：按欧盟标准提示留意")
        XCTAssertFalse(starch.note.isEmpty)
        XCTAssertEqual(r.unrecognized, [])
    }

    func testStatusDrivesTierForGeneratedEntries() throws {
        // 聚乙烯吡咯烷酮（E1201）：欧盟、美国许可，但不在 GB 2760 表 A.1
        for (std, tier) in [(HealthStandard.china, AdditiveTier.note), (.eu, .permitted)] {
            let r = ProductHealth.analyze(ingredients: "配料：水、E1201", nutrition: nil, standard: std)
            let a = try XCTUnwrap(r.additives.first)
            XCTAssertEqual(a.info?.codes, ["1201"])
            XCTAssertEqual(a.tier, tier, std.rawValue)
        }
    }

    func testUnrecognizedCount() {
        let r = ProductHealth.analyze(ingredients: "配料：小麦粉、白砂糖、阿巴阿巴、哔哩哔哩", nutrition: nil)
        XCTAssertEqual(r.unrecognized, ["阿巴阿巴", "哔哩哔哩"])
    }

    // MARK: 覆盖率：30 份常见配料表

    static let labels: [String] = [
        "配料：小麦粉、白砂糖、植物油（棕榈油）、全脂乳粉、鸡蛋、食用盐、食品添加剂（碳酸氢钠、碳酸氢铵、单,双甘油脂肪酸酯、大豆磷脂）、食用香精",
        "配料：饮用水、白砂糖、果葡糖浆、浓缩橙汁、食品添加剂（柠檬酸、柠檬酸钠、苯甲酸钠、三氯蔗糖、安赛蜜、日落黄、柠檬黄）、食用香精",
        "配料：生牛乳、白砂糖、乳清蛋白粉、稀奶油、食品添加剂（双乙酰酒石酸单双甘油酯、蔗糖脂肪酸酯、卡拉胶、微晶纤维素、羧甲基纤维素钠）、嗜热链球菌、保加利亚乳杆菌",
        "配料：猪肉、水、淀粉、白砂糖、食用盐、大豆分离蛋白、味精、香辛料、食品添加剂（三聚磷酸钠、焦磷酸钠、六偏磷酸钠、D-异抗坏血酸钠、卡拉胶、红曲红、亚硝酸钠、乳酸链球菌素）",
        "配料：小麦粉、精炼植物油、白砂糖、玉米淀粉、麦芽糊精、食用盐、酵母、食品添加剂（碳酸钙、磷酸氢钙、焦磷酸二氢二钠、柠檬酸钾）、香葱、洋葱粉、鸡肉粉、白胡椒粉、维生素E",
        "配料：水、大豆、食用盐、白砂糖、谷氨酸钠、酵母抽提物、5'-呈味核苷酸二钠、焦糖色、苯甲酸钠、三氯蔗糖",
        "配料：马铃薯、植物油、调味料（白砂糖、食用盐、麦芽糊精、番茄粉、洋葱粉、大蒜粉、辣椒粉、5'-呈味核苷酸二钠、柠檬酸、食用香精、辣椒红）",
        "配料：代可可脂、白砂糖、全脂乳粉、可可粉、乳清粉、食品添加剂（大豆磷脂、聚甘油蓖麻醇酸酯）、食用香精香料",
        "配料：糯米粉、白砂糖、麦芽糖、红豆、植物油、食品添加剂（山梨糖醇液、单,双甘油脂肪酸酯、脱氢乙酸钠）",
        "配料：小麦粉、鸡蛋、白砂糖、大豆油、低聚异麦芽糖、全脂乳粉、食用盐、食品添加剂（丙二醇、山梨酸钾、双乙酸钠、β-胡萝卜素、丙酸钙）",
        "配料：饮用水、赤藓糖醇、二氧化碳、柠檬酸、柠檬酸钠、食用香精、三氯蔗糖、苯甲酸钠、咖啡因",
        "配料：生牛乳、白砂糖、牛奶蛋白、果胶、结冷胶、维生素A、维生素D3、碳酸钙",
        "配料：大米、糙米、燕麦片、葡萄干、蔓越莓干、南瓜籽仁、白砂糖、葵花籽油、食用盐",
        "配料：鸡肉、水、玉米淀粉、面包屑（小麦粉、酵母、食用盐）、大豆蛋白、食用盐、白砂糖、香辛料、复合磷酸盐、谷氨酰胺转氨酶",
        "配料：魔芋精粉、水、氢氧化钙、辣椒、食用植物油、花椒、食用盐、白砂糖、味精、山梨酸钾",
        "配料：绿茶、水、白砂糖、维生素C、碳酸氢钠、茶多酚",
        "配料：全麦粉、小麦粉、燕麦、亚麻籽、葵花籽、黑芝麻、酵母、食用盐、谷朊粉、麦芽粉、食品添加剂（抗坏血酸、α-淀粉酶、木聚糖酶）",
        "配料：水、鱼糜、木薯淀粉、白砂糖、食用盐、大豆蛋白、蟹肉提取物、山梨糖醇、三聚磷酸钠、胭脂虫红",
        "配料：白砂糖、葡萄糖浆、明胶、浓缩苹果汁、柠檬酸、苹果酸、食用香精、诱惑红、亮蓝、巴西棕榈蜡",
        "配料：生牛乳、食用盐、凝乳酶、发酵剂、氯化钙、纳他霉素",
        "配料：黄豆、水、葡萄糖酸-δ-内酯、氯化镁",
        "配料：番茄、白砂糖、白醋、食用盐、洋葱、变性淀粉、黄原胶、香辛料",
        "配料：大豆油、水、蛋黄、白砂糖、酿造食醋、食用盐、黄原胶、乙二胺四乙酸二钠钙、山梨酸钾、β-胡萝卜素",
        "配料：可可液块、白砂糖、可可脂、香草荚",
        "Ingredients: Enriched flour (wheat flour, niacin, reduced iron, thiamine mononitrate, riboflavin, folic acid), sugar, soybean oil, high fructose corn syrup, salt, baking soda, soy lecithin, natural flavor.",
        "Ingredients: Carbonated water, high fructose corn syrup, caramel color, phosphoric acid, natural flavors, caffeine.",
        "Ingredients: Whole grain oats, sugar, modified corn starch, honey, brown sugar syrup, salt, tripotassium phosphate, canola oil, vitamin E (mixed tocopherols).",
        "Ingredients: Milk chocolate (sugar, cocoa butter, chocolate, skim milk, lactose, milkfat, soy lecithin, PGPR, artificial flavor), peanuts, corn syrup, salt, egg whites.",
        "INGREDIENTS: WATER, SOYBEAN OIL, VINEGAR, SUGAR, EGG YOLKS, SALT, XANTHAN GUM, POTASSIUM SORBATE, CALCIUM DISODIUM EDTA, SPICE, PAPRIKA EXTRACT.",
        "配料：水、白砂糖、脱脂乳粉、植脂末（葡萄糖浆、氢化植物油、酪蛋白酸钠、磷酸氢二钾、硅铝酸钠）、红茶粉、食用香精、磷酸三钠、乙酰磺胺酸钾",
    ]

    func testCoverageOnRealisticLabels() {
        XCTAssertEqual(Self.labels.count, 30)
        var total = 0, missed: [String] = []
        for text in Self.labels {
            let r = ProductHealth.analyze(ingredients: text, nutrition: nil)
            total += r.list.ingredients.count
            missed += r.unrecognized
        }
        let coverage = Double(total - missed.count) / Double(max(total, 1))
        print("配料归类覆盖率 \(String(format: "%.1f", coverage * 100))%（\(total - missed.count)/\(total)），未识别：\(missed)")
        XCTAssertGreaterThanOrEqual(coverage, 0.95, "未识别：\(missed)")
    }

    func testLoadIsQuick() {
        let start = Date()
        let fresh = AdditiveDatabase(bundle: .main)
        let ms = Date().timeIntervalSince(start) * 1000
        print("词典加载耗时 \(String(format: "%.1f", ms)) ms（\(fresh.records.count) 条、配料名 \(fresh.lexiconCount) 个）")
        XCTAssertEqual(fresh.records.count, db.records.count)
        XCTAssertLessThan(ms, 1000)
    }

    func testLongListIsFast() {
        _ = ProductHealth.analyze(ingredients: Self.labels[0], nutrition: nil)  // 预热：加载词典
        let long = Self.labels.joined(separator: "、").replacingOccurrences(of: "配料：", with: "")
            .replacingOccurrences(of: "Ingredients:", with: "、").replacingOccurrences(of: "INGREDIENTS:", with: "、")
        let text = "配料：" + long.prefix(1200)
        let start = Date()
        let r = ProductHealth.analyze(ingredients: text, nutrition: nil)
        let ms = Date().timeIntervalSince(start) * 1000
        print("长配料表（\(r.list.ingredients.count) 项）分析耗时 \(String(format: "%.1f", ms)) ms")
        XCTAssertGreaterThan(r.list.ingredients.count, 60)
        XCTAssertLessThan(ms, 50)
    }
}
