import XCTest
@testable import ZiLv

final class FuzzySearchTests: XCTestCase {
    private func top(_ q: String, _ n: Int = 1) -> [String] {
        FoodSearch.sharedIndex.search(q).prefix(n).map(\.element.name)
    }

    // MARK: 规范化

    func testNormalization() {
        XCTAssertEqual(SearchText.normalize("  Big Mac® "), "bigmac")
        XCTAssertEqual(SearchText.normalize("ＢＩＧ　ＭＡＣ１２"), "bigmac12", "全角 → 半角")
        XCTAssertEqual(SearchText.normalize("牛肉（瘦）"), "牛肉瘦", "去掉括号")
        XCTAssertEqual(SearchText.normalize("Café·Latte"), "cafelatte", "去声调、去间隔号")
        XCTAssertEqual(SearchText.normalize("雞胸肉"), "鸡胸肉", "繁体 → 简体")
        XCTAssertEqual(SearchText.normalize("蕃茄"), "番茄", "异体字")
        XCTAssertEqual(SearchText.normalizedScalars("Chicken Sandwich").wordStarts, [0, 7])
    }

    func testTraditionalQueryFindsSimplified() {
        XCTAssertEqual(top("雞胸肉"), ["鸡胸肉"])
        XCTAssertEqual(top("麵條"), ["面条"])
        XCTAssertEqual(top("蕃茄"), ["番茄"])
    }

    // MARK: 拼音

    func testPinyinFullInitialsMixed() {
        XCTAssertEqual(SearchText.fullPinyin("鸡胸肉"), "jixiongrou")
        XCTAssertEqual(SearchText.initials("鸡胸肉"), "jxr")
        for q in ["jxr", "jixiongrou", "鸡xr", "jixr", "JXR"] {
            XCTAssertEqual(top(q), ["鸡胸肉"], q)
        }
        // 「jix」同时是鸡胸肉、鸡心（成分表）的拼音开头：同一等级按名字短的在前，不按来源
        XCTAssertTrue(top("jix", 10).contains("鸡胸肉"))
        let hit = FoodSearch.sharedIndex.search("jxr").first!
        XCTAssertEqual(hit.tier, .pinyinExact)
        let one = FuzzyIndex(["鸡胸肉"]) { [.name($0)] }
        XCTAssertEqual(one.search("jixi").first?.tier, .pinyinPrefix, "ji+xi 只覆盖前两个字")
        XCTAssertEqual(one.search("xr").first?.tier, .pinyinSubstring, "从中间开始")
        XCTAssertTrue(top("xhs", 3).contains("西红柿炒鸡蛋"))
        XCTAssertTrue(top("mifan", 2).contains("米饭"))
    }

    // MARK: 错字

    func testTypoThresholds() {
        XCTAssertEqual(FuzzyMatcher.typoBudget(latinLength: 3), 0)
        XCTAssertEqual(FuzzyMatcher.typoBudget(latinLength: 4), 1)
        XCTAssertEqual(FuzzyMatcher.typoBudget(latinLength: 7), 1)
        XCTAssertEqual(FuzzyMatcher.typoBudget(latinLength: 8), 2)
        XCTAssertEqual(top("brocoli"), ["西兰花"], "少一个 c（7 个字母，1 处）")
        XCTAssertEqual(top("bananna"), ["香蕉"], "多一个 n")
        XCTAssertEqual(top("chiken brest"), ["鸡胸肉"], "12 个字母允许 2 处")
        XCTAssertEqual(top("jixongrou"), ["鸡胸肉"], "拼音少一个字母")
        XCTAssertEqual(top("aplpe"), ["苹果"], "相邻换位算一处")
        let broccoli = FuzzyKey.of("broccoli")
        XCTAssertEqual(FuzzyMatcher.typoDistance(FuzzyQuery("brocoli"), broccoli), 1)
        XCTAssertNil(FuzzyMatcher.typoDistance(FuzzyQuery("brxcxli"), broccoli), "7 个字母只允许 1 处，差 2 处不算")
        XCTAssertEqual(FuzzyMatcher.typoDistance(FuzzyQuery("brocxoli"), broccoli), 1, "8 个字母允许 2 处")
        XCTAssertNil(FuzzyMatcher.typoDistance(FuzzyQuery("brox"), broccoli).flatMap { $0 > 1 ? $0 : nil })
        XCTAssertNil(FuzzyMatcher.typoDistance(FuzzyQuery("bro"), broccoli), "3 个字母不做错字容忍")
        XCTAssertEqual(top("西兰化"), ["西兰花"], "中文 ≥3 字允许错一个字")
        XCTAssertTrue(FoodSearch.sharedIndex.search("兰化").isEmpty || top("兰化") != ["西兰花"], "2 个字不做错字容忍")
        XCTAssertEqual(FuzzyMatcher.substringDistance(Array("abcd".unicodeScalars.map(\.value)), Array("xxbacdxx".unicodeScalars.map(\.value)), budget: 1), 1)
    }

    func testSubsequence() {
        let hits = FoodSearch.sharedIndex.search("鸡肉")
        XCTAssertTrue(hits.contains { $0.element.name == "鸡胸肉" && $0.tier == .subsequence }, "鸡…肉 按顺序出现")
    }

    // MARK: 同义词

    func testSynonyms() {
        XCTAssertEqual(top("西红柿"), ["番茄"], "内置别名")
        XCTAssertEqual(top("马铃薯"), ["土豆"])
        XCTAssertEqual(top("地瓜"), ["红薯"], "同义词表")
        XCTAssertEqual(top("芝士"), ["奶酪"])
        XCTAssertEqual(top("西蓝花"), ["西兰花"])
        XCTAssertEqual(top("鳄梨"), ["牛油果"])
        XCTAssertTrue(FoodSynonyms.expansions("面包").isEmpty, "单字同义词不拆进长词")
        XCTAssertEqual(top("Greek Yogurt"), ["希腊酸奶"], "英文名")
    }

    // MARK: 排序

    func testRankingOrder() {
        let names = FoodSearch.sharedIndex.search("鸡蛋").map(\.element.name)
        XCTAssertEqual(names.first, "鸡蛋", "完全一致最前")
        XCTAssertLessThan(names.firstIndex(of: "鸡蛋白")!, names.firstIndex(of: "西红柿炒鸡蛋")!, "开头一致 > 包含")
        // 等级顺序
        let tiers: [FuzzyTier] = [.exact, .aliasExact, .prefix, .wordPrefix, .pinyinExact, .pinyinPrefix, .substring, .subsequence, .typo]
        XCTAssertEqual(tiers.map(\.baseScore), tiers.map(\.baseScore).sorted(by: >))
        XCTAssertEqual(top("西红柿", 2), ["番茄", "西红柿炒鸡蛋"], "别名完全一致 > 别的名字开头一致")
        // 同分：优先级高的在前，再短的在前
        let idx = FuzzyIndex(["牛肉面条", "牛肉饼", "牛肉"], priority: { $0 == "牛肉面条" ? 1 : 0 }) { [.name($0)] }
        XCTAssertEqual(idx.search("牛肉").map(\.element), ["牛肉", "牛肉面条", "牛肉饼"])
        // 词首一致排在包含之前
        let en = FuzzyIndex(["Spicy Chicken Sandwich", "Sandwich Combo", "Grilled Sandwiches"]) { [.name($0)] }
        XCTAssertEqual(en.search("sandwich").first?.element, "Sandwich Combo")
        XCTAssertEqual(en.search("sandw").map(\.tier), [.prefix, .wordPrefix, .wordPrefix])
    }

    func testExerciseVariantsAndAliases() {
        let idx = ExerciseSearch.index(ExerciseLibrary.all)
        let row = idx.search("宽握").first { $0.element.name == "坐姿划船" }
        XCTAssertEqual(row?.tag, "宽握", "变体名预选变体")
        XCTAssertNil(idx.search("坐姿").first { $0.element.name == "坐姿划船" }?.tag, "名字直接匹配不预选变体")
        XCTAssertEqual(idx.search("杠铃卧推").first?.element.name, "卧推", "别名完全一致")
        XCTAssertEqual(idx.search("wotui").first?.element.name, "卧推", "拼音")
        XCTAssertEqual(idx.search("sd").first?.element.name, "深蹲", "首字母")
    }

    func testSuggestions() {
        // 「番杏」的别名「新西兰菠菜」也含「西兰」，名字更短排在前面
        XCTAssertTrue(FoodSearch.sharedIndex.suggestions("西兰").map(\.name).contains("西兰花"))
        XCTAssertTrue(FoodSearch.sharedIndex.suggestions("").isEmpty)
    }

    // MARK: 性能

    func testPerformance5k() {
        // 约 5000 条：内置食物名 × 前后缀
        let base = FoodDatabase.all.map(\.name) + ExerciseLibrary.all.map(\.name)
        let mods = ["", "低脂", "有机", "家常", "即食", "进口", "冷冻", "香辣", "原味", "小份", "大份", "Lite", "经典", "特级", "无盐", "精选", "鲜", "烤", "卤", "迷你", "手工", "混合", "全麦", "老式", "新式"]
        var names: [String] = []
        for m in mods { for b in base { names.append(m + b) } }
        names = Array(names.prefix(5000))
        XCTAssertEqual(names.count, 5000)
        var t0 = Date()
        let idx = FuzzyIndex(names) { [.name($0)] }
        let buildMs = Date().timeIntervalSince(t0) * 1000
        _ = idx.search("jxr")
        var worst = 0.0
        var report: [String] = []
        for q in ["鸡", "鸡胸肉", "jxr", "jixiongrou", "鸡xr", "brocoli", "西兰化", "卧推", "zzzzqqq", "Lite"] {
            t0 = Date()
            let r = idx.search(q)
            let ms = Date().timeIntervalSince(t0) * 1000
            worst = max(worst, ms)
            report.append("\(q)=\(String(format: "%.1f", ms))ms(\(r.count))")
        }
        print("FUZZY-PERF build=\(String(format: "%.0f", buildMs))ms(5k, 首次含拼音) " + report.joined(separator: " "))
        XCTAssertLessThan(worst, 20, "单次查询 < 20 ms：\(report)")
    }
}
