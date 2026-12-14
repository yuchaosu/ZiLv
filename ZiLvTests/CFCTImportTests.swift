import XCTest
import UIKit
@testable import ZiLv

/// 《中国食物成分表》第 6 版导入：条目数、抽样数值、同义词搜索、排序不按来源、去重、nil 不当 0、旧数据不失效
final class CFCTImportTests: XCTestCase {
    private func food(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> FoodItem {
        try XCTUnwrap(FoodDatabase.named(name), "没有「\(name)」", file: file, line: line)
    }

    // MARK: 条目数

    func testImportedCounts() {
        let imported = FoodDatabase.all.filter(\.isFromCFCT)
        XCTAssertEqual(imported.count, 1439, "导入的食物数（见 tools/nutrition/CFCT_IMPORT_REPORT.md）")
        XCTAssertEqual(imported.reduce(0) { $0 + $1.variants.count }, 1563, "导入的状态数")
        XCTAssertEqual(FoodDatabase.original.count, 181, "原有条目一条不少")
        XCTAssertEqual(FoodDatabase.all.count, FoodDatabase.original.count + imported.count)
        XCTAssertEqual(Set(FoodDatabase.all.map(\.name)).count, FoodDatabase.all.count, "名称不重复")
        // 每个类别都有，水果从十几种变成一百多种
        let byGroup = Dictionary(grouping: imported, by: \.group).mapValues(\.count)
        for g: FoodGroup in [.grain, .tuber, .legume, .vegetable, .fungi, .fruit, .nut, .meat, .poultry, .egg, .dairy, .seafood, .oil, .other] {
            XCTAssertGreaterThan(byGroup[g] ?? 0, 0, g.title)
        }
        XCTAssertGreaterThan(byGroup[.fruit] ?? 0, 150)
        // 编码唯一
        let codes = imported.flatMap { $0.variants.compactMap(\.code) }
        XCTAssertEqual(Set(codes).count, codes.count)
        XCTAssertEqual(codes.count, 1563)
    }

    // MARK: 抽样数值（与原书一致）

    func testSampleValues() throws {
        func check(_ name: String, _ label: String = "", kcal: Double, p: Double, f: Double, c: Double,
                   file: StaticString = #filePath, line: UInt = #line) throws {
            let item = try food(name, file: file, line: line)
            let v = try XCTUnwrap(item.variant(label), "\(name) 没有状态「\(label)」", file: file, line: line)
            XCTAssertEqual(v.per100.kcal, kcal, accuracy: 0.01, name, file: file, line: line)
            XCTAssertEqual(v.per100.protein, p, accuracy: 0.01, name, file: file, line: line)
            XCTAssertEqual(v.per100.fat, f, accuracy: 0.01, name, file: file, line: line)
            XCTAssertEqual(v.per100.carbs, c, accuracy: 0.01, name, file: file, line: line)
        }
        try check("柿子", kcal: 74, p: 0.4, f: 0.1, c: 18.5)
        try check("柿饼", kcal: 255, p: 1.8, f: 0.2, c: 62.8)
        try check("荔枝", "鲜", kcal: 71, p: 0.9, f: 0.2, c: 16.6)
        try check("桂圆", "鲜", kcal: 71, p: 1.2, f: 0.1, c: 16.6)
        try check("枣", "干", kcal: 276, p: 3.2, f: 0.5, c: 67.8)
        try check("带鱼", kcal: 127, p: 17.7, f: 4.9, c: 3.1)
        try check("松花蛋（鸭蛋）", kcal: 171, p: 14.2, f: 10.7, c: 4.5)
        // 有依据的修正：碳水未含膳食纤维（11.3 g），加回后与能量、水分平衡一致 → 并入原有「藜麦」，不单列
        XCTAssertNil(FoodDatabase.all.first { $0.variants.contains { $0.code == "019014" } })
        // kJ 识别错误、kcal 与 Atwater 一致的，kcal 不变（桃的代表值并入原有「桃子」）
        let sesame = try food("芝麻油")
        XCTAssertEqual(sesame.defaultVariant.per100.fat, 99.7, accuracy: 0.01)
        XCTAssertEqual(sesame.density, 0.92, "植物油按密度换算毫升")
        XCTAssertEqual(try food("豆奶").density, 1.0)
    }

    /// 每一条：Atwater 推算能量与表中能量一致（检查过的才导入）、三大营养素之和 ≤ 100 g、各项非负
    func testEveryImportedVariantIsConsistent() {
        for f in FoodDatabase.all where f.isFromCFCT {
            for v in f.variants {
                let p = v.per100
                let key = "\(f.name)|\(v.label)"
                XCTAssertTrue(p.kcal >= 0 && p.kcal <= 900.5 && p.protein >= 0 && p.fat >= 0 && p.carbs >= 0, key)
                XCTAssertLessThanOrEqual(p.protein + p.fat + p.carbs, 100.5, key)
                let fiber = Micros(per100: v.micros ?? [])[.fiber]
                let lo = 4 * p.protein + 9 * p.fat + 2 * p.carbs, hi = 4 * p.protein + 9 * p.fat + 4 * p.carbs
                let est = fiber.map { 4 * p.protein + 9 * p.fat + 4 * (p.carbs - min($0, p.carbs)) + 2 * min($0, p.carbs) }
                let tol = max(0.1 * p.kcal, 10)
                if let est { XCTAssertEqual(est, p.kcal, accuracy: tol, key) } else {
                    XCTAssertTrue(p.kcal >= lo - tol && p.kcal <= hi + tol, key)
                }
                XCTAssertEqual(v.micros?.count ?? 0 <= Micro.allCases.count, true, key)
            }
        }
    }

    // MARK: nil 不当 0

    func testMissingNutrientsStayNil() throws {
        // 成分表没有糖、饱和脂肪、维生素 D / B12：一律 nil
        let persimmon = try food("柿子").ingredient(amount: 100, inGrams: true)
        let m = try XCTUnwrap(persimmon.micros100)
        XCTAssertNil(m[.sugar]); XCTAssertNil(m[.saturatedFat]); XCTAssertNil(m[.vitaminD]); XCTAssertNil(m[.vitaminB12])
        XCTAssertEqual(try XCTUnwrap(m[.vitaminC]), 30, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(m[.potassium]), 151, accuracy: 0.01)
        // 表中「—」→ nil
        let item = try food("伏苹果")   // 维生素 A「—」，维生素 E3「Tr」
        let am = Micros(per100: item.defaultVariant.micros ?? [])
        XCTAssertNil(am[.vitaminA], "「—」不补 0")
        XCTAssertEqual(am[.calcium], 15)
        // 维生素 E 取 α-生育酚列（伏苹果 0.13），不是总量 0.15
        XCTAssertEqual(try XCTUnwrap(am[.vitaminE]), 0.13, accuracy: 1e-9)
        // 可疑单项设为 nil（菠菜（脱水）维 A 与胡萝卜素不符）
        let spinach = try food("菠菜（脱水）")
        XCTAssertNil(Micros(per100: spinach.defaultVariant.micros ?? [])[.vitaminA])
        XCTAssertNotNil(Micros(per100: spinach.defaultVariant.micros ?? [])[.calcium])
        // 记一餐：没有的项不计入，并记作缺少数据
        let entry = persimmon.micros
        XCTAssertNil(entry[.sugar])
    }

    // MARK: 搜索

    func testSynonymSearch() {
        let cases: [(String, String)] = [
            ("柿子", "柿子"), ("柿", "柿子"), ("龙眼", "桂圆"), ("红枣", "枣"), ("山楂", "山楂"), ("凤梨", "菠萝"),
            ("车厘子", "樱桃"), ("皮蛋", "松花蛋（鸭蛋）"), ("黑木耳", "木耳"), ("豆干", "豆腐干"), ("刀鱼", "带鱼"),
            ("荔枝", "荔枝"), ("哈密瓜", "哈密瓜"), ("石榴", "石榴"), ("枇杷", "枇杷"), ("杨梅", "杨梅"), ("柠檬", "柠檬"),
            ("椰子", "椰子"), ("杏", "杏"), ("李子", "李子"), ("柿饼", "柿饼"), ("荞麦", "荞麦"), ("莜麦面", "莜麦面"),
            ("莜面", "莜麦面"), ("鲫鱼", "鲫鱼"), ("shizi", "柿子"), ("鸭肉", "鸭肉"), ("羊肉", "羊肉"), ("腐竹", "腐竹"),
            ("海带", "海带"), ("小米", "小米"), ("豆浆", "豆浆")
        ]
        for (q, want) in cases {
            let hits = FoodSearch.builtIn(q).elements.map(\.name)
            XCTAssertEqual(hits.first, want, "搜「\(q)」：\(hits.prefix(5))")
            if q.unicodeScalars.contains(where: { $0.value > 0x7F }) { XCTAssertEqual(FoodDatabase.bestMatch(for: q)?.name, want, q) }
        }
        // 旧的简单搜索也能搜到
        XCTAssertEqual(FoodDatabase.search("柿子").first?.name, "柿子")
    }

    /// 排序只按匹配程度，不按来源：同等匹配时按名字长短 / 拼音，导入的条目可以排在原有条目前面
    func testRankingIgnoresSource() {
        // 「牛肉」完全一致的是导入的「牛肉」，原有的「牛肉（瘦）」是开头一致
        let beef = FoodSearch.builtIn("牛肉").elements.map(\.name)
        XCTAssertEqual(beef.first, "牛肉")
        XCTAssertTrue(beef.contains("牛肉（瘦）"))
        // 「梨」：完全一致的是原有的「梨」，其后的开头一致按名字长短，原有、导入混排
        let pear = FoodSearch.builtIn("梨").hits
        XCTAssertEqual(pear.first?.element.name, "梨")
        let prefix = pear.filter { $0.tier == .prefix }.map(\.element)
        let lengths = prefix.map(\.name.count)
        XCTAssertEqual(lengths, lengths.sorted(), "同一等级按名字长短，不按来源")
        // 索引里没有来源优先级
        XCTAssertTrue(FoodSearch.sharedIndex.entries.allSatisfy { $0.priority == 0 })
    }

    // MARK: 去重与旧数据

    func testNoDuplicateOfOriginalFoods() {
        // 原有条目的名称 / 别名只指向原有那一条；导入的条目不会用这些词（成分表里几种鱼都叫「比目鱼」这类别名可以共用）
        var originalKeys: [String: String] = [:]
        for f in FoodDatabase.original { for k in [f.name] + f.aliases { originalKeys[k] = f.name } }
        let names = Set(FoodDatabase.all.map(\.name))
        for f in FoodDatabase.all where f.isFromCFCT {
            XCTAssertNil(originalKeys[f.name], "\(f.name) 与原有「\(originalKeys[f.name] ?? "")」重名")
            for a in f.aliases {
                XCTAssertNil(originalKeys[a], "\(f.name) 的别名「\(a)」已是原有「\(originalKeys[a] ?? "")」")
                XCTAssertFalse(names.contains(a), "\(f.name) 的别名「\(a)」是另一条的名称")
            }
        }
        // 合并进原有条目的成分表条目不再单列
        for name in ["苹果（代表值）", "鸡蛋（代表值）", "小米粥", "大白菜", "鳄梨", "纯牛奶（全脂）", "桃", "鸭", "猪肉（瘦）", "马铃薯"] {
            XCTAssertNil(FoodDatabase.named(name), name)
        }
        // 同一种食物的其他状态单独成条，名称带状态
        XCTAssertNotNil(FoodDatabase.named("苹果（罐头）"))
        XCTAssertNotNil(FoodDatabase.named("马铃薯（烤）"))
    }

    func testOriginalFoodsUnchanged() throws {
        // 原有条目的名称、状态、数值都不变（饮食记录、隐藏设置、自定义副本 basedOnBuiltInKey 都按「名称|状态」引用）
        let egg = try food("鸡蛋")
        XCTAssertFalse(egg.isFromCFCT)
        XCTAssertEqual(egg.variants.map(\.label), ["水煮", "生", "煎（含油）", "炒（含油）", "蒸蛋羹", "茶叶蛋/卤蛋"])
        XCTAssertEqual(egg.variant("水煮")?.per100, Per100(kcal: 155, protein: 12.6, carbs: 1.1, fat: 10.6))
        XCTAssertEqual(try food("苹果").variants.map(\.label), [""])
        XCTAssertEqual(try food("牛肉（瘦）").variants.map(\.label), ["生", "熟（炖/卤）"])
        XCTAssertEqual(FoodDatabase.named("鸡蛋")?.group, .egg)
        // 原有条目都有类别（除了蛋白粉归「其他」）
        XCTAssertEqual(FoodDatabase.original.filter { $0.group == .other }.map(\.name), ["蛋白粉"])
        // 旧记录：引用原有名称的饮食记录照样找到食物和营养素
        let e = FoodEntry(meal: .lunch, name: "鸡蛋·水煮", grams: 100, calories: 155, protein: 12.6, carbs: 1.1, fat: 10.6, source: .database)
        XCTAssertEqual(e.analysisIngredients.first?.variant, "水煮")
        XCTAssertFalse(e.micros.isEmpty)
        // 别名删掉了（成分表里有具体那种），原名本身不变：「香菇」现在是成分表的香菇，「蘑菇」仍在
        XCTAssertEqual(FoodDatabase.bestMatch(for: "香菇")?.name, "香菇")
        XCTAssertNotNil(FoodDatabase.named("蘑菇"))
        // 隐藏的内置食物：原有、导入的都能隐藏（按名称）
        let d = UserDefaults(suiteName: "CFCTImportTests-\(UUID().uuidString)")!
        MainActor.assumeIsolated {
            HiddenBuiltInFoods.hide("柿子", in: d)
            HiddenBuiltInFoods.hide("苹果", in: d)
        }
        XCTAssertEqual(HiddenBuiltInFoods.names(d), ["柿子", "苹果"])
        XCTAssertEqual(FoodLibrary.builtInCount(tab: .ingredient, hidden: HiddenBuiltInFoods.names(d)), FoodDatabase.all.count - 2)
        XCTAssertFalse(FoodSearch.builtIn("柿子").excludingHidden(HiddenBuiltInFoods.names(d)).elements.contains { $0.name == "柿子" })
    }

    // MARK: 详情、分析、图标

    func testInfoAnalysisAndIcons() throws {
        let p = try food("柿子")
        let info = FoodInfo.builtIn(p, variant: "")
        XCTAssertTrue(info.sources.first?.contains("063301") == true)
        XCTAssertFalse(info.micros.isEmpty)
        for s in HealthStandard.allCases {
            XCTAssertGreaterThanOrEqual(info.analysis.report(standard: s).lights.count, 2, "\(s)")
        }
        // 每个导入的条目的每个状态都能分析（三种标准都不是空卡片）
        for f in FoodDatabase.all where f.isFromCFCT {
            for v in f.variants {
                let a = FoodInfo.builtIn(f, variant: v.label).analysis
                for s in HealthStandard.allCases {
                    XCTAssertFalse(a.report(standard: s).lights.isEmpty, "\(f.name)|\(v.label) \(s)")
                }
            }
        }
        // 没有专门配图：按类别显示图标（系统里有这个图标）
        XCTAssertNil(FoodImages.image(forFood: "柿子"))
        for g in FoodGroup.allCases { XCTAssertNotNil(UIImage(systemName: g.symbol), g.symbol) }
        // 语义：导入的条目按成分表分类
        XCTAssertTrue(FoodFacts.builtIn(p).categories.contains(.fruit))
        XCTAssertEqual(FoodFacts.builtIn(p).fiber ?? -1, 1.4, accuracy: 0.01)
    }

    // MARK: 性能

    func testLoadAndSearchPerformance() {
        var t0 = Date()
        let items = CFCTFoods.load()
        let loadMs = Date().timeIntervalSince(t0) * 1000
        XCTAssertEqual(items.count, 1439)
        t0 = Date()
        let sorted = FoodDatabase.all.map { (FoodLibrary.sortKey($0.name), $0) }.sorted { $0.0 < $1.0 }
        let sections = FoodLibrary.sections(sorted.map(\.1))
        let sortMs = Date().timeIntervalSince(t0) * 1000
        XCTAssertEqual(sections.reduce(0) { $0 + $1.foods.count }, FoodDatabase.all.count)
        t0 = Date()
        let idx = FoodSearch.builtInIndex(FoodDatabase.all)
        let buildMs = Date().timeIntervalSince(t0) * 1000
        var worst = 0.0
        for q in ["柿", "柿子", "shizi", "苹果", "jxr", "牛肉", "鱼", "西兰化", "zzzqqq"] {
            t0 = Date()
            _ = idx.search(q)
            worst = max(worst, Date().timeIntervalSince(t0) * 1000)
        }
        print("CFCT-PERF load=\(String(format: "%.0f", loadMs))ms sort=\(String(format: "%.0f", sortMs))ms index=\(String(format: "%.0f", buildMs))ms worstQuery=\(String(format: "%.1f", worst))ms n=\(FoodDatabase.all.count)")
        XCTAssertLessThan(loadMs, 500)
        XCTAssertLessThan(sortMs, 1500)
        XCTAssertLessThan(worst, 30)
    }
}
