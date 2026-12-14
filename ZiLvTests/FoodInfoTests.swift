import XCTest
import SwiftData
@testable import ZiLv

/// 食物详情（只读）、记录详情的标题 / 改名、各种来源的三种标准分析
@MainActor
final class FoodInfoTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(for: FoodEntry.self, Recipe.self, RecipeBatch.self, CustomFood.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private var dishItems: [Ingredient] {
        let beef = FoodDatabase.named("牛肉（瘦）")!, tomato = FoodDatabase.named("番茄")!
        return [beef.ingredient(variant: beef.variant("生"), amount: 300, inGrams: true),
                tomato.ingredient(variant: tomato.variant("生"), amount: 200, inGrams: true)]
    }

    private func product(_ name: String = "燕麦奶", text: String? = nil) -> CustomFood {
        let c = CustomFood(name: name, brand: "示例", barcode: "6900000000017", per100: Per100(kcal: 60, protein: 1, carbs: 7, fat: 3),
                           sodiumMg: 40, sugar: 3, unit: "瓶", unitGrams: 258, source: .label)
        c.kind = .product
        c.ingredientsText = text
        context.insert(c)
        return c
    }

    /// 每种标准都有判断（至少脂肪的高低），不是空卡片
    private func assertAnalyzable(_ input: FoodAnalysisInput?, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let input else { return XCTFail("\(what)：没有分析输入", file: file, line: line) }
        XCTAssertTrue(input.hasData, what, file: file, line: line)
        for s in HealthStandard.allCases {
            let m = input.model(primary: s, showAll: true)
            XCTAssertFalse(m.isEmpty, "\(what)：\(s) 是空卡片", file: file, line: line)
            XCTAssertEqual(m.rows.count, 3, "\(what)：三种标准各一行", file: file, line: line)
        }
    }

    // MARK: 标题 = 记录名称，仍可改名

    func testTitleIsEntryNameAndRename() {
        let e = FoodEntry(date: .now, meal: .lunch, name: "番茄炖牛肉", ingredients: dishItems, source: .photo)
        context.insert(e)
        XCTAssertEqual(FoodEntryEditView.title(for: e), "番茄炖牛肉", "标题是实际名称，不是「菜」")
        let p = FoodEntry(date: .now, meal: .breakfast, name: "示例 燕麦奶", ingredients: [product().ingredient(amount: 1)], source: .database)
        context.insert(p)
        XCTAssertEqual(FoodEntryEditView.title(for: p), "示例 燕麦奶", "标题是实际名称，不是「成品」")
        // 改名：去掉首尾空白；空名、同名不改
        XCTAssertTrue(FoodEntryEditView.rename(e, to: "  番茄牛腩 "))
        XCTAssertEqual(e.name, "番茄牛腩")
        XCTAssertEqual(FoodEntryEditView.title(for: e), "番茄牛腩")
        XCTAssertFalse(FoodEntryEditView.rename(e, to: "   "))
        XCTAssertFalse(FoodEntryEditView.rename(e, to: "番茄牛腩"))
        XCTAssertEqual(e.name, "番茄牛腩")
        // 名称空着（旧数据）：退回种类
        e.name = ""
        XCTAssertEqual(FoodEntryEditView.title(for: e), "菜")
        p.name = " "
        XCTAssertEqual(FoodEntryEditView.title(for: p), "成品")
    }

    // MARK: 食物库条目的识别

    func testResolveBuiltIn() throws {
        let egg = try XCTUnwrap(FoodDatabase.all.first { $0.hasVariants })
        let v = egg.variants[1]
        let i = egg.ingredient(variant: v, amount: 2)
        guard case .builtIn(let f, let label)? = FoodInfoResolver.resolve(i, customFoods: []) else { return XCTFail("内置没对上") }
        XCTAssertEqual(f.name, egg.name)
        XCTAssertEqual(label, v.label, "保留记录里的状态")
        // 状态已不在库里：用默认状态
        var old = i; old.variant = "不存在的状态"
        guard case .builtIn(_, let fallback)? = FoodInfoResolver.resolve(old, customFoods: []) else { return XCTFail() }
        XCTAssertEqual(fallback, egg.defaultVariant.label)
    }

    func testResolveCustomSurvivesRenameAndOldRecords() throws {
        let c = product()
        let i = c.ingredient(for: .meal)
        XCTAssertNotNil(i.foodCreatedAt)
        c.name = "改了名的燕麦奶"
        guard case .custom(let found)? = FoodInfoResolver.resolve(i, customFoods: [c]) else { return XCTFail("改名后按新建时间仍能找到") }
        XCTAssertTrue(found === c)
        // 旧记录没有新建时间：按名称 + 状态
        var old = c.ingredient(amount: 1); old.foodCreatedAt = nil
        guard case .custom? = FoodInfoResolver.resolve(old, customFoods: [c]) else { return XCTFail("按名称") }
        // 删掉了 → 没有 ⓘ
        XCTAssertNil(FoodInfoResolver.resolve(i, customFoods: []))
        // 旧数据（JSON 里没有这个键）照常解码
        let data = try JSONEncoder().encode([old])
        var json = try XCTUnwrap(String(data: data, encoding: .utf8))
        json = json.replacingOccurrences(of: "\"foodCreatedAt\":[^,}]*,?", with: "", options: .regularExpression)
        let decoded = Ingredient.decode(Data(json.utf8))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertNil(decoded[0].foodCreatedAt)
    }

    func testResolveRestaurantAndUnlinked() throws {
        let menu = try XCTUnwrap(RestaurantMenus.all.first)
        let item = try XCTUnwrap(menu.items.first)
        let i = item.ingredient(restaurant: menu, servings: 1)
        guard case .restaurant(let r, let it)? = FoodInfoResolver.resolve(i, customFoods: []) else { return XCTFail("快餐没对上") }
        XCTAssertEqual(r.id, menu.id)
        XCTAssertEqual(it.name, item.name)
        // 拍照识别没对上库的：没有 ⓘ
        let ai = Ingredient(name: "神秘炖菜", variant: "", amount: 200, unit: "g", unitGrams: 100,
                            per100: Per100(kcal: 120, protein: 8, carbs: 6, fat: 7), source: .photoAI)
        XCTAssertNil(FoodInfoResolver.resolve(ai, customFoods: []))
        // 手动输入没有明细：没有食物库行
        let manual = FoodEntry(meal: .lunch, name: "外卖", grams: 300, calories: 600, protein: 20, carbs: 60, fat: 30, source: .manual)
        context.insert(manual)
        XCTAssertTrue(FoodInfoResolver.rows(for: manual, customFoods: []).isEmpty)
        // 菜：每样食材一行，都对上内置
        let dish = FoodEntry(date: .now, meal: .lunch, name: "番茄牛肉", ingredients: dishItems + [ai], source: .photo)
        context.insert(dish)
        let rows = FoodInfoResolver.rows(for: dish, customFoods: [])
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.filter { $0.target != nil }.count, 2)
    }

    // MARK: 食物详情的内容

    func testFoodInfoContents() throws {
        let milk = try XCTUnwrap(FoodDatabase.named("牛奶"))
        let b = FoodInfo.make(.builtIn(milk, variant: milk.defaultVariant.label))
        XCTAssertEqual(b.origin, .builtIn)
        XCTAssertTrue(b.tags.contains("内置"))
        XCTAssertTrue(b.tags.contains("液体"))
        XCTAssertFalse(b.micros.isEmpty, "内置食物有维生素矿物质")
        XCTAssertEqual(b.analysisTitle, "营养分析")
        assertAnalyzable(b.analysis, "内置食物")

        let c = product(text: "配料：水、燕麦、菜籽油、碳酸钙、食用盐")
        let ci = FoodInfo.make(.custom(c))
        XCTAssertEqual(ci.origin, .custom)
        XCTAssertEqual(ci.kind, .product)
        XCTAssertTrue(ci.tags.contains("自定义"))
        XCTAssertEqual(ci.barcode, "6900000000017")
        XCTAssertEqual(ci.analysisTitle, "成分健康度")
        XCTAssertNotNil(ci.ingredientsText)
        XCTAssertEqual(ci.analysis.nutrition.serving, 258, "成品每份按 1 瓶")
        XCTAssertTrue(ci.analysis.report(standard: .china).hasIngredients)
        assertAnalyzable(ci.analysis, "自建成品")

        let menu = try XCTUnwrap(RestaurantMenus.all.first)
        let item = try XCTUnwrap(menu.items.first)
        let ri = FoodInfo.make(.restaurant(menu, item))
        XCTAssertEqual(ri.kind, .product)
        XCTAssertTrue(ri.tags.contains("快餐"))
        assertAnalyzable(ri.analysis, "快餐菜品")
    }

    /// 每一样内置食物的每个状态、每个快餐菜品都能分析（三种标准都不是空卡片）
    func testEveryBuiltInVariantAndRestaurantItemAnalyzable() {
        for f in FoodDatabase.all {
            for v in f.variants {
                let input = FoodInfo.builtIn(f, variant: v.label).analysis
                // 成分表导入的条目：表里钠是「—」的不补 0，少一盏灯
                if !f.isFromCFCT { XCTAssertNotNil(input.nutrition.sodiumMg, "\(f.name)|\(v.label) 缺钠") }
                let minLights = f.isFromCFCT && input.nutrition.sodiumMg == nil ? 1 : 2
                for s in HealthStandard.allCases {
                    XCTAssertGreaterThanOrEqual(input.report(standard: s).lights.count, minLights, "\(f.name)|\(v.label) \(s)")
                }
            }
        }
        for r in RestaurantMenus.all {
            for item in r.items {
                XCTAssertFalse(FoodInfo.restaurant(r, item).analysis.model(primary: .china, showAll: true).isEmpty, item.name)
            }
        }
    }

    // MARK: 记录详情的分析：菜、成品、快餐、手动、拍照识别

    func testEntryAnalysisForEveryKind() throws {
        // 菜（拍照识别 / 多样食材）
        let dish = FoodEntry(date: .now, meal: .lunch, name: "番茄牛肉", ingredients: dishItems, source: .photo)
        context.insert(dish)
        let d = FoodAnalysisInput.entry(dish)
        assertAnalyzable(d, "菜")
        XCTAssertEqual(d?.nutrition.serving ?? 0, 500, accuracy: 0.01, "每份 = 这一顿")
        XCTAssertTrue(d?.note?.contains("这一顿的食材合计 500 克") ?? false)

        // 一锅：按整锅熟重，每份 = 这一顿吃的克数
        let b = RecipeBatch(ingredients: dishItems, cookedWeight: 400)
        let r = Recipe(name: "炖牛肉", ingredients: dishItems, servings: 1)
        context.insert(r); context.insert(b); b.recipe = r
        let eat = FoodEntry(date: .now, meal: .dinner, name: "炖牛肉", ingredients: dishItems.map { $0.scaled(0.5) }, source: .recipe)
        context.insert(eat)
        eat.batch = b; eat.portion = 200
        let be = try XCTUnwrap(FoodAnalysisInput.entry(eat))
        assertAnalyzable(be, "一锅")
        XCTAssertEqual(be.nutrition.serving, 200)
        XCTAssertTrue(be.note?.contains("熟重 400 克") ?? false)
        let total = dishItems.totalNutrition
        XCTAssertEqual(be.nutrition.kcal ?? 0, total.calories / 4, accuracy: 0.01)

        // 成品（拍成分表，没有配料表）也有分析
        let c = product()
        let p = FoodEntry(date: .now, meal: .breakfast, name: c.displayName, ingredients: [c.ingredient(amount: 1)], source: .database)
        context.insert(p)
        let pi = FoodAnalysisInput.entry(p, customFoods: [c])
        assertAnalyzable(pi, "成品（无配料表）")
        XCTAssertNil(pi?.ingredientsText)
        // 旧记录没带配料表：按同名的我的成品补上
        c.ingredientsText = "配料：水、燕麦、白砂糖"
        var oldIng = c.ingredient(amount: 1); oldIng.ingredientsText = nil
        let old = FoodEntry(date: .now, meal: .breakfast, name: c.displayName, ingredients: [oldIng], source: .database)
        context.insert(old)
        XCTAssertEqual(FoodAnalysisInput.entry(old, customFoods: [c])?.ingredientsText, c.ingredientsText)

        // 快餐
        let menu = try XCTUnwrap(RestaurantMenus.all.first), item = try XCTUnwrap(menu.items.first)
        let ri = item.ingredient(restaurant: menu, servings: 1)
        let re = FoodEntry(date: .now, meal: .lunch, name: ri.name, ingredients: [ri], source: .database)
        context.insert(re)
        assertAnalyzable(FoodAnalysisInput.entry(re), "快餐记录")

        // 单样内置食物
        let egg = try XCTUnwrap(FoodDatabase.named("鸡蛋"))
        let ee = FoodEntry(date: .now, meal: .breakfast, name: "鸡蛋", ingredients: [egg.ingredient(amount: 2)], source: .database)
        context.insert(ee)
        assertAnalyzable(FoodAnalysisInput.entry(ee), "内置食物记录")

        // 手动输入：按重量和三大营养素；缺糖、钠 → 注明，不隐藏
        let manual = FoodEntry(meal: .lunch, name: "外卖", grams: 300, calories: 600, protein: 20, carbs: 60, fat: 30, source: .manual)
        context.insert(manual)
        let mi = try XCTUnwrap(FoodAnalysisInput.entry(manual))
        assertAnalyzable(mi, "手动输入")
        XCTAssertEqual(mi.nutrition.fat ?? 0, 10, accuracy: 0.001)
        XCTAssertTrue(mi.missingDataNote?.contains("钠") ?? false)
        // 没有重量：无法按每 100 g 判断
        let noWeight = FoodEntry(meal: .lunch, name: "一碗面", grams: 0, calories: 500, protein: 15, carbs: 80, fat: 12, source: .manual)
        context.insert(noWeight)
        XCTAssertNil(FoodAnalysisInput.entry(noWeight))
    }

    func testPhotoAIResultAnalysis() {
        let items = FoodAIAnalyzer.toIngredients(TourDemo.photoResult.ingredients)
        XCTAssertFalse(items.isEmpty)
        assertAnalyzable(FoodAnalysisInput.meal(name: TourDemo.photoResult.dishName, ingredients: items), "拍照识别结果")
        // 没对上库的也能算（缺营养素时注明）
        let ai = Ingredient(name: "神秘炖菜", variant: "", amount: 200, unit: "g", unitGrams: 100,
                            per100: Per100(kcal: 120, protein: 8, carbs: 6, fat: 7), source: .photoAI)
        let only = FoodAnalysisInput.meal(name: "神秘炖菜", ingredients: [ai])
        assertAnalyzable(only, "未对上库的识别结果")
        XCTAssertTrue(only?.note?.contains("缺少营养素数据") ?? false)
        XCTAssertNotNil(only?.missingDataNote)
    }

    // MARK: ⓘ 和整行是两个动作

    func testInfoTapDoesNotTriggerRowAction() {
        var primary = 0, info = 0
        FoodRowTap.dispatch(.info, primary: { primary += 1 }, info: { info += 1 })
        XCTAssertEqual(primary, 0, "点 ⓘ 不选中 / 不编辑这一行")
        XCTAssertEqual(info, 1)
        FoodRowTap.dispatch(.row, primary: { primary += 1 }, info: { info += 1 })
        XCTAssertEqual(primary, 1)
        XCTAssertEqual(info, 1, "点整行不打开详情")
    }
}
