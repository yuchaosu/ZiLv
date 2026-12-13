import XCTest
import NaturalLanguage
@testable import ZiLv

final class SemanticSearchTests: XCTestCase {
    override func tearDown() {
        SemanticEmbedder.shared.forceUnavailable = false
        super.tearDown()
    }

    private func food(_ n: String) -> FoodFacts { FoodFacts.builtIn(FoodDatabase.named(n)!) }

    // MARK: 食物意图解析

    func testFoodIntentParsing() {
        let a = FoodIntent.parse("高蛋白 低脂 早餐")
        XCTAssertEqual(a.attributes, [.highProtein, .lowFat])
        XCTAssertTrue(a.breakfast)
        XCTAssertEqual(a.residual, "")
        XCTAssertEqual(a.chips.map(\.title), ["高蛋白", "低脂", "早餐"])

        let b = FoodIntent.parse("不含乳糖的饮料")
        XCTAssertEqual(b.attributes, [.lactoseFree])
        XCTAssertEqual(b.categories, [.drink])

        let c = FoodIntent.parse("不要海鲜 高蛋白")
        XCTAssertEqual(c.excludedCategories, [.seafood])
        XCTAssertEqual(c.attributes, [.highProtein])

        let d = FoodIntent.parse("鸡胸肉 水煮")
        XCTAssertEqual(d.state, "水煮")
        XCTAssertEqual(d.residual, "鸡胸肉")
        XCTAssertEqual(d.preferredVariant(FoodDatabase.named("鸡胸肉")!.variants.map(\.label)), "水煮/蒸")

        let e = FoodIntent.parse("低卡零食")
        XCTAssertEqual(e.attributes, [.lowCalorie])
        XCTAssertEqual(e.categories, [.snack])

        XCTAssertEqual(FoodIntent.parse("肉").categories, [.poultry, .redMeat], "单字类别词：整个词才算")
        XCTAssertTrue(FoodIntent.parse("牛肉").isEmpty, "「牛肉」里的「肉」不当类别")
        XCTAssertEqual(FoodIntent.parse("无糖").attributes, [.sugarFree])
        XCTAssertEqual(FoodIntent.parse("低碳 高纤维").attributes, [.lowCarb, .highFiber])
    }

    func testFoodAttributeThresholds() {
        XCTAssertEqual(FoodIntent.Attribute.highProtein.check(food("鸡胸肉")), true)
        XCTAssertEqual(FoodIntent.Attribute.highProtein.check(food("米饭")), false)
        XCTAssertEqual(FoodIntent.Attribute.lowFat.check(food("鸡胸肉")), true)
        XCTAssertEqual(FoodIntent.Attribute.lowFat.check(food("五花肉")), false)
        XCTAssertEqual(FoodIntent.Attribute.lowCalorie.check(food("黄瓜")), true)
        XCTAssertEqual(FoodIntent.Attribute.sugarFree.check(food("无糖可乐")), true)
        XCTAssertEqual(FoodIntent.Attribute.lactoseFree.check(food("牛奶")), false)
        XCTAssertEqual(FoodIntent.Attribute.lactoseFree.check(food("豆浆")), true)
        XCTAssertEqual(FoodIntent.Attribute.highProtein.check(food("牛奶")), false, "液体按每 100 mL ≥ 6 g")
        // 液体低脂阈值 1.5 g/100 mL
        var milk = food("脱脂牛奶"); milk.isLiquid = true
        XCTAssertEqual(FoodIntent.Attribute.lowFat.check(milk), true)
    }

    func testFoodIntentSearch() {
        let r = FoodSearch.builtIn("高蛋白 低脂")
        let names = r.elements.map(\.name)
        XCTAssertTrue(names.contains("鸡胸肉"))
        XCTAssertFalse(names.contains("五花肉"))
        XCTAssertFalse(names.contains("米饭"))
        XCTAssertEqual(r.chips.map(\.title), ["高蛋白", "低脂"])
        XCTAssertTrue(r.hits.allSatisfy { $0.kind != .intent || FoodIntent.parse("高蛋白 低脂").accepts(FoodFacts.builtIn($0.element)) })

        let fruit = FoodSearch.builtIn("水果").hits.filter { $0.kind == .intent }.map(\.element.name)
        XCTAssertTrue(fruit.contains("苹果"))
        XCTAssertFalse(fruit.contains("鸡胸肉"))

        let drinks = FoodSearch.builtIn("不含乳糖 饮料").hits.filter { $0.kind == .intent }.map(\.element.name)
        XCTAssertTrue(drinks.contains("豆浆"))
        XCTAssertFalse(drinks.contains("牛奶"))
        XCTAssertFalse(drinks.contains("拿铁"))

        let bf = FoodSearch.builtIn("高蛋白 早餐").elements.map(\.name)
        XCTAssertTrue(bf.contains("鸡蛋"))
        XCTAssertFalse(bf.contains("鸡胸肉"), "鸡胸肉不算常见早餐")

        // 名字完全一致时不当作意图
        let exact = FoodSearch.builtIn("无糖可乐")
        XCTAssertEqual(exact.hits.first?.element.name, "无糖可乐")
        XCTAssertTrue(exact.chips.isEmpty)
        XCTAssertTrue(exact.hasExact)
        XCTAssertFalse(exact.offersCreate)

        // 名字部分 + 意图
        let chicken = FoodSearch.builtIn("高蛋白 鸡")
        XCTAssertTrue(chicken.elements.contains { $0.name == "鸡胸肉" })
        XCTAssertFalse(chicken.elements.contains { $0.name == "鸡蛋炒饭" || $0.name == "宫保鸡丁" && !FoodIntent.Attribute.highProtein.check(FoodFacts.builtIn($0))! })
    }

    // MARK: 动作意图

    func testExerciseIntentParsing() {
        let a = ExerciseIntent.parse("胸 哑铃")
        XCTAssertEqual(a.parts, [.chest])
        XCTAssertEqual(a.equipment, [.dumbbell])
        XCTAssertEqual(a.chips.map(\.title).sorted(), ["哑铃", "胸"].sorted())

        let b = ExerciseIntent.parse("徒手练腿")
        XCTAssertEqual(b.parts, [.legs])
        XCTAssertEqual(b.equipment, [.bodyweight, .none])

        XCTAssertEqual(ExerciseIntent.parse("拉类 背").patterns, [.pull])
        XCTAssertEqual(ExerciseIntent.parse("单侧 臀").patterns, [.unilateral])
        XCTAssertEqual(ExerciseIntent.parse("居家减脂").goals, [.fatLoss, .home])
        XCTAssertEqual(ExerciseIntent.parse("新手 器械").difficulty, .beginner)
        XCTAssertEqual(ExerciseIntent.parse("练二头").muscles, [.biceps])
        XCTAssertEqual(ExerciseIntent.parse("杠铃划船").equipment, [.barbell])
        XCTAssertEqual(ExerciseIntent.parse("杠铃划船").residual, "划船")
    }

    func testExerciseIntentSearch() {
        let idx = ExerciseSearch.index(ExerciseLibrary.all)
        let r = ExerciseSearch.run("胸 哑铃", index: idx)
        XCTAssertFalse(r.hits.isEmpty)
        for h in r.hits where h.kind == .intent {
            XCTAssertEqual(h.element.equipment, .dumbbell, h.element.name)
            XCTAssertTrue(h.element.bodyPart == .chest || h.element.muscles.first == .chest, h.element.name)
        }
        XCTAssertTrue(r.elements.contains { $0.name == "哑铃卧推" })

        let legs = ExerciseSearch.run("徒手 腿", index: idx).hits.filter { $0.kind == .intent }
        XCTAssertFalse(legs.isEmpty)
        XCTAssertTrue(legs.allSatisfy { [.bodyweight, .none].contains($0.element.equipment) })

        let pull = ExerciseSearch.run("拉类 背", index: idx).hits.filter { $0.kind == .intent }.map(\.element.name)
        XCTAssertTrue(pull.contains("杠铃划船"))
        XCTAssertFalse(pull.contains("硬拉"))

        let cardio = ExerciseSearch.run("减脂", index: idx).hits.filter { $0.kind == .intent }.prefix(5)
        XCTAssertTrue(cardio.allSatisfy { $0.element.met >= 6 }, "减脂按 MET 从高到低")

        // 名字 + 意图
        let row = ExerciseSearch.run("杠铃划船", index: idx)
        XCTAssertEqual(row.hits.first?.element.name, "杠铃划船")
    }

    // MARK: 领域隔离

    func testDomainIsolation() {
        let foods = Set(FoodDatabase.all.map(\.name))
        let exercises = Set(ExerciseLibrary.all.map(\.name))
        for q in ["卧推", "胸", "跑步", "练胸"] {
            XCTAssertTrue(FoodSearch.builtIn(q).elements.allSatisfy { foods.contains($0.name) && !exercises.contains($0.name) }, q)
        }
        let idx = ExerciseSearch.index(ExerciseLibrary.all)
        for q in ["鸡胸肉", "高蛋白", "水果"] {
            XCTAssertTrue(ExerciseSearch.run(q, index: idx).elements.allSatisfy { exercises.contains($0.name) }, q)
        }
        XCTAssertTrue(FoodIntent.parse("胸 哑铃").isEmpty, "食物意图不认动作词")
        XCTAssertTrue(ExerciseIntent.parse("高蛋白 低脂").isEmpty, "动作意图不认营养词")
    }

    // MARK: 排序组合 + 向量

    func testRankingBlendOrder() {
        SemanticEmbedder.shared.prewarm(FoodDatabase.all.map(\.name))
        for q in ["鸡肉", "高蛋白 鸡", "海鲜", "绿叶菜", "甜点"] {
            let kinds = FoodSearch.builtIn(q).hits.map(\.kind)
            XCTAssertEqual(kinds, kinds.sorted(by: >), "名称 > 意图 > 相近：\(q)")
        }
    }

    func testEmbeddingNeighbours() throws {
        let e = SemanticEmbedder.shared
        guard e.isAvailable else { throw XCTSkip("本机没有中文向量") }
        let t0 = Date()
        e.prewarm(FoodDatabase.all.map(\.name) + ExerciseLibrary.all.map(\.name))
        let ms = Date().timeIntervalSince(t0) * 1000
        let n = FoodDatabase.all.count + ExerciseLibrary.all.count
        print("EMBED backend=\(e.backend.rawValue) load=\(String(format: "%.0f", e.loadMillis))ms precompute=\(String(format: "%.0f", ms))ms/\(n) items "
              + "≈\(String(format: "%.2f", ms / Double(n)))ms/item")
        // 「海鲜」名字里没有，但向量能找到虾 / 三文鱼
        let r = FoodSearch.builtIn("海鲜")
        let names = r.elements.map(\.name)
        XCTAssertTrue(names.contains("虾") || names.contains("三文鱼"), "\(names)")
        let t1 = Date()
        _ = FoodSearch.builtIn("鱼")
        _ = ExerciseSearch.run("胸肌", index: ExerciseSearch.index(ExerciseLibrary.all))
        let qms = Date().timeIntervalSince(t1) * 1000 / 2
        print("EMBED query=\(String(format: "%.1f", qms))ms")
        XCTAssertLessThan(qms, 50)
    }

    /// 报告本机（模拟器 / 真机）哪些 NaturalLanguage 向量可用
    func testReportEmbeddingAvailability() {
        let t0 = Date()
        let word = NLEmbedding.wordEmbedding(for: .simplifiedChinese)
        let sentence = NLEmbedding.sentenceEmbedding(for: .simplifiedChinese)
        let ctx = NLContextualEmbedding(language: .simplifiedChinese)
        print("EMBED-AVAIL word=\(word != nil)(dim \(word?.dimension ?? 0)) sentence=\(sentence != nil) contextual=\(ctx != nil) "
              + "contextualAssets=\(ctx?.hasAvailableAssets ?? false) chosen=\(SemanticEmbedder.shared.load().rawValue) "
              + "probe=\(String(format: "%.0f", Date().timeIntervalSince(t0) * 1000))ms")
    }

    func testDegradeWithoutEmbeddings() {
        SemanticEmbedder.shared.forceUnavailable = true
        XCTAssertFalse(SemanticEmbedder.shared.isAvailable)
        let r = FoodSearch.builtIn("高蛋白 低脂")
        XCTAssertFalse(r.hits.isEmpty, "仍有意图结果")
        XCTAssertFalse(r.hits.contains { $0.kind == .similar })
        XCTAssertEqual(FoodSearch.builtIn("jxr").hits.first?.element.name, "鸡胸肉", "仍有模糊匹配")
        let ex = ExerciseSearch.run("胸 哑铃", index: ExerciseSearch.index(ExerciseLibrary.all))
        XCTAssertFalse(ex.hits.isEmpty)
        XCTAssertFalse(ex.hits.contains { $0.kind == .similar })
    }

    // MARK: 没有完全一致 + 新建底稿

    func testNoExactMatchPathExercise() {
        let idx = ExerciseSearch.index(ExerciseLibrary.all)
        let r = ExerciseSearch.run("器械 胸 推", index: idx)
        XCTAssertFalse(r.hasExact)
        XCTAssertTrue(r.offersCreate)
        let typo = ExerciseSearch.run("wotiu", index: idx)
        XCTAssertTrue(typo.showsSimilarHeader, "只有错字匹配：显示「最相似的」")
        XCTAssertEqual(typo.hits.first?.element.name, "卧推")
        XCTAssertTrue(typo.offersCreate)
        let pinyin = ExerciseSearch.run("wotui", index: idx)
        XCTAssertFalse(pinyin.offersCreate, "拼音完全对上算找到了")
        XCTAssertFalse(pinyin.showsSimilarHeader)
        let intent = FoodSearch.builtIn("高蛋白 低脂")
        XCTAssertEqual(intent.headerText, "符合「高蛋白 · 低脂」的：")
        XCTAssertTrue(intent.hits.filter { $0.kind == .intent }.allSatisfy { $0.reason == "高蛋白 · 低脂" }, "意图结果保留意图说明")
        let exact = ExerciseSearch.run("深蹲", index: idx)
        XCTAssertFalse(exact.showsSimilarHeader)
        XCTAssertFalse(exact.offersCreate, "有完全一致的不提示新建")
        // 相似原因
        let a = ExerciseLibrary.named("哑铃卧推")!, b = ExerciseLibrary.named("上斜哑铃卧推")!
        XCTAssertEqual(ExerciseSearch.similarReason(a, b), "同部位 · 同器械")
    }

    func testExercisePrefillRules() {
        let row = ExerciseLibrary.named("哑铃划船")!
        let p = ExerciseSearch.prefill(name: " 跪姿哑铃划船 ", similar: row, intent: ExerciseIntent.parse("跪姿哑铃划船"))
        XCTAssertEqual(p.name, "跪姿哑铃划船")
        XCTAssertEqual(p.part, row.bodyPart)
        XCTAssertEqual(p.equipment, .dumbbell)
        XCTAssertEqual(p.recordType, row.recordType)
        XCTAssertEqual(p.muscles, row.muscles)
        // 查询里说了的器械 / 部位优先
        let q = ExerciseSearch.prefill(name: "绳索 胸 新动作", similar: ExerciseLibrary.named("哑铃卧推"), intent: ExerciseIntent.parse("绳索 胸 新动作"))
        XCTAssertEqual(q.equipment, .cable)
        XCTAssertEqual(q.part, .chest)
        // 徒手：按次数记
        let r = ExerciseSearch.prefill(name: "徒手新动作", similar: ExerciseLibrary.named("哑铃卧推"), intent: ExerciseIntent.parse("徒手"))
        XCTAssertEqual(r.recordType, .reps)
        // 没有相似动作也能新建
        let s = ExerciseSearch.prefill(name: "某某", similar: nil, intent: ExerciseIntent())
        XCTAssertEqual(s.name, "某某")
        // 单侧
        let u = ExerciseSearch.prefill(name: "新动作", similar: nil, intent: ExerciseIntent.parse("单侧"))
        XCTAssertEqual(u.unilateral, true)
    }

    func testFoodNoExactAndPrefillRules() {
        let r = FoodSearch.builtIn("鸡胸肉沙拉碗")
        XCTAssertFalse(r.hasExact)
        XCTAssertTrue(r.offersCreate)
        XCTAssertTrue(r.elements.contains { $0.name == "鸡胸肉" }, "查询包含已有名字")

        // 底稿只有名字、种类、是否液体，没有任何营养数值
        let p = FoodSearch.prefill(name: "燕麦拿铁", similar: food("拿铁"), intent: FoodIntent.parse("燕麦拿铁"), context: .ingredient)
        XCTAssertEqual(Mirror(reflecting: p).children.compactMap(\.label), ["name", "kind", "isLiquid"])
        XCTAssertTrue(p.isLiquid, "最相似的是液体")
        XCTAssertEqual(p.kind, .ingredient, "奶类饮品按入口（做菜谱时是食材）")
        let soda = FoodSearch.prefill(name: "气泡水", similar: food("可乐"), intent: FoodIntent(), context: .ingredient)
        XCTAssertEqual(soda.kind, .product, "汽水类按成品")
        XCTAssertTrue(soda.isLiquid)
        let veg = FoodSearch.prefill(name: "羽衣甘蓝", similar: food("菠菜"), intent: FoodIntent(), context: .product)
        XCTAssertEqual(veg.kind, .ingredient, "最相似的是生鲜食材：按食材")
        XCTAssertFalse(veg.isLiquid)
        let ctx = FoodSearch.prefill(name: "某某", similar: nil, intent: FoodIntent(), context: .product)
        XCTAssertEqual(ctx.kind, .product, "没有线索按入口")
    }

    func testChipRemoval() {
        let r = FoodSearch.builtIn("高蛋白 低脂 鸡")
        let chip = r.chips.first { $0.title == "低脂" }!
        XCTAssertEqual(chip.removed(from: "高蛋白 低脂 鸡"), "高蛋白 鸡")
    }

    func testIntentQueryPerformance() {
        let idx = ExerciseSearch.index(ExerciseLibrary.all)
        SemanticEmbedder.shared.prewarm(FoodDatabase.all.map(\.name) + ExerciseLibrary.all.map(\.name))
        var worst = 0.0
        for q in ["高蛋白 低脂 早餐", "不含乳糖 饮料", "海鲜", "鸡肉"] {
            let t0 = Date(); _ = FoodSearch.builtIn(q); worst = max(worst, Date().timeIntervalSince(t0) * 1000)
        }
        for q in ["胸 哑铃", "居家减脂", "拉类 背", "划船"] {
            let t0 = Date(); _ = ExerciseSearch.run(q, index: idx); worst = max(worst, Date().timeIntervalSince(t0) * 1000)
        }
        print("SEMANTIC-PERF worst=\(String(format: "%.1f", worst))ms")
        XCTAssertLessThan(worst, 50)
    }
}
