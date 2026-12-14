import XCTest
import SwiftData
@testable import ZiLv

/// 食物库的「菜谱」分类、扫描过的绿色对钩、营养成分的层级排版
@MainActor
final class FoodLibraryExtrasTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(for: FoodEntry.self, Recipe.self, RecipeBatch.self, CustomFood.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private var items: [Ingredient] {
        let beef = FoodDatabase.named("牛肉（瘦）")!, tomato = FoodDatabase.named("番茄")!
        return [beef.ingredient(variant: beef.variant("生"), amount: 300, inGrams: true),
                tomato.ingredient(variant: tomato.variant("生"), amount: 200, inGrams: true)]
    }

    // MARK: 菜谱分类

    func testRecipeKcalPer100UsesLatestWeighedBatch() {
        let r = Recipe(name: "番茄牛肉", ingredients: items, servings: 1)
        context.insert(r)
        let total = items.totalNutrition.calories
        XCTAssertEqual(RecipeLibrary.kcalPer100(r), total * 100 / 500, accuracy: 0.01, "没做过：按生重")
        let b = RecipeBatch(ingredients: items, cookedWeight: 400)
        context.insert(b); b.recipe = r
        XCTAssertEqual(RecipeLibrary.kcalPer100(r), total * 100 / 400, accuracy: 0.01, "称了熟重：按熟重")
        XCTAssertEqual(RecipeLibrary.kcalPer100(Recipe(name: "空", ingredients: [], servings: 1)), 0)
    }

    func testRecipeSearchByIngredientAndFrequentOrder() {
        let a = Recipe(name: "番茄牛肉", ingredients: items, servings: 1)
        let egg = FoodDatabase.named("鸡蛋")!.ingredient(amount: 2)
        let b = Recipe(name: "蒸蛋羹", ingredients: [egg], servings: 1)
        [a, b].forEach(context.insert)
        let hits = RecipeLibrary.search("番茄", recipes: [a, b]).elements
        XCTAssertEqual(hits.first?.name, "番茄牛肉")
        XCTAssertTrue(RecipeLibrary.search("鸡蛋", recipes: [a, b]).elements.contains { $0.name == "蒸蛋羹" }, "按食材名也能搜到")
        // 常用：记得多的在前；同次数最近的在前；已删除的不出现
        let now = Date.now
        let ranked = RecipeLibrary.ranked([("蒸蛋羹", now), ("番茄牛肉", now.addingTimeInterval(-10)), ("蒸蛋羹", now.addingTimeInterval(-20)),
                                           ("已删的菜", now), (nil, now)])
        XCTAssertEqual(ranked.first, "蒸蛋羹")
        XCTAssertEqual(RecipeLibrary.resolve(ranked, recipes: [a, b]).map(\.name), ["蒸蛋羹", "番茄牛肉"])
    }

    func testDeleteRecipeKeepsEntries() throws {
        let r = Recipe(name: "番茄牛肉", ingredients: items, servings: 1)
        let b = RecipeBatch(ingredients: items, cookedWeight: 400)
        context.insert(r); context.insert(b); b.recipe = r
        let e = FoodEntry(date: .now, meal: .lunch, name: "番茄牛肉", ingredients: items.map { $0.scaled(0.5) }, source: .recipe)
        context.insert(e); e.batch = b; e.portion = 200
        try context.save()
        let kcal = e.calories
        RecipeLibrary.delete(r, context: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Recipe>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<RecipeBatch>()), 0, "做过的每一锅一起删")
        let left = try context.fetch(FetchDescriptor<FoodEntry>())
        XCTAssertEqual(left.count, 1, "饮食记录保留")
        XCTAssertNil(left[0].batch)
        XCTAssertEqual(left[0].calories, kcal, accuracy: 0.001)
        XCTAssertEqual(left[0].detailKind, .dish)
        XCTAssertNotNil(FoodAnalysisInput.entry(left[0]), "删了菜谱也能分析这条记录")
    }

    func testRecipeInfoSheetContents() {
        let r = Recipe(name: "番茄牛肉", ingredients: items, servings: 1)
        context.insert(r)
        let info = FoodInfo.make(.recipe(r))
        XCTAssertEqual(info.origin, .recipe)
        XCTAssertEqual(info.tags, ["自制菜谱"])
        XCTAssertEqual(info.recipeIngredients.count, 2)
        XCTAssertEqual(info.per100.kcal, RecipeLibrary.kcalPer100(r), accuracy: 0.01)
        for s in HealthStandard.allCases {
            XCTAssertFalse(info.analysis.model(primary: s, showAll: true).isEmpty, "\(s)")
        }
        // 食材都对上内置库：每样有 ⓘ
        XCTAssertTrue(info.recipeIngredients.allSatisfy { FoodInfoResolver.resolve($0, customFoods: []) != nil })
    }

    // MARK: 扫描过的绿色对钩

    func testScanMarksInferredFromSource() {
        let label = CustomFood(name: "饼干", per100: Per100(kcal: 450, protein: 6, carbs: 60, fat: 20), source: .label)
        let barcode = CustomFood(name: "牛奶", barcode: "6901234567890", per100: Per100(kcal: 60, protein: 3, carbs: 5, fat: 3), source: .barcode)
        let manual = CustomFood(name: "鸡胸", per100: Per100(kcal: 120, protein: 23, carbs: 0, fat: 2), source: .custom)
        XCTAssertTrue(label.hasLabelScan); XCTAssertFalse(label.hasBarcodeCheck)
        XCTAssertTrue(barcode.hasBarcodeCheck); XCTAssertFalse(barcode.hasLabelScan)
        XCTAssertFalse(manual.hasBarcodeCheck || manual.hasLabelScan || manual.hasIngredientsScan)
        XCTAssertFalse(label.hasIngredientsScan, "配料表可能是粘贴的：旧数据不推断")
        let e = LabelEdit(food: label)
        XCTAssertTrue(e.labelScanned)
        XCTAssertFalse(e.barcodeChecked)
    }

    func testScanMarksPersistOnSave() throws {
        let f = CustomFood(name: "鸡胸", per100: Per100(kcal: 120, protein: 23, carbs: 0, fat: 2), source: .custom)
        context.insert(f)
        var e = LabelEdit(food: f)
        XCTAssertFalse(e.barcodeChecked || e.labelScanned || e.ingredientsScanned)
        e.barcode = "6901234567890"
        e.barcodeChecked = true
        e.ingredientsText = "鸡胸肉"
        e.ingredientsScanned = true
        e.apply(to: f, kind: .ingredient)
        try context.save()
        let first = try XCTUnwrap(f.barcodeCheckedAt)
        XCTAssertNotNil(f.ingredientsScannedAt)
        XCTAssertNil(f.labelScannedAt)
        // 再存一次：保留第一次的时间
        var again = LabelEdit(food: f)
        XCTAssertTrue(again.barcodeChecked && again.ingredientsScanned)
        again.labelScanned = true
        again.apply(to: f, kind: .ingredient)
        XCTAssertEqual(f.barcodeCheckedAt, first)
        XCTAssertNotNil(f.labelScannedAt)
        let fetched = try XCTUnwrap(context.fetch(FetchDescriptor<CustomFood>()).first)
        XCTAssertTrue(fetched.hasBarcodeCheck && fetched.hasLabelScan && fetched.hasIngredientsScan)
    }

    func testScanMarksFromReadingAndCreation() {
        var r = LabelReading()
        r.name = "饼干"; r.source = .label; r.ingredientsText = "配料：小麦粉、白砂糖"
        r.found = ["energy"]; r.per100 = Per100(kcal: 450, protein: 6, carbs: 60, fat: 20)
        let e = LabelEdit(r)
        XCTAssertTrue(e.labelScanned)
        XCTAssertTrue(e.ingredientsScanned)
        XCTAssertFalse(e.barcodeChecked)
        let made = e.makeFood(kind: .product, source: .label)
        XCTAssertNotNil(made.labelScannedAt, "从拍成分表新建：保存时记下")
        XCTAssertNotNil(made.ingredientsScannedAt)
        var b = LabelReading()
        b.source = .barcode; b.barcode = "6901234567890"; b.ingredientsText = "配料：生牛乳"
        let be = LabelEdit(b)
        XCTAssertTrue(be.barcodeChecked)
        XCTAssertFalse(be.labelScanned)
        XCTAssertFalse(be.ingredientsScanned, "条码数据库带来的配料不算拍过")
    }

    // MARK: 营养成分层级

    func testNutritionFactsHierarchy() {
        let rows = NutritionFactsLayout.rows(withMacros: true)
        XCTAssertEqual(rows.map(\.item), [.energy, .protein, .fat, .micro(.saturatedFat), .micro(.cholesterol),
                                          .carbs, .micro(.sugar), .micro(.fiber), .micro(.sodium)], "中国营养成分表顺序")
        XCTAssertEqual(rows.filter(\.indent).map(\.item), [.micro(.saturatedFat), .micro(.sugar), .micro(.fiber)],
                       "膳食纤维、糖缩进在碳水下，饱和脂肪在脂肪下")
        let carbs = rows.firstIndex { $0.item == .carbs }!, fiber = rows.firstIndex { $0.item == .micro(.fiber) }!
        XCTAssertEqual(fiber, carbs + 2)
        // 没有三大营养素：同样顺序，不缩进；常见营养素都在
        let plain = NutritionFactsLayout.rows(withMacros: false)
        XCTAssertEqual(Set(plain.compactMap { if case .micro(let m) = $0.item { return m } else { return nil } }),
                       Set(Micro.Group.general.members))
        XCTAssertFalse(plain.contains(where: \.indent))
        XCTAssertEqual(NutritionFactsLayout.title("膳食纤维", indent: true), "　膳食纤维")
    }

    func testMicroCountExcludesMacroSubRows() {
        var e = LabelEdit()
        e.fiber = 3; e.sugar = 2; e.sodiumMg = 100; e.saturatedFat = 1
        XCTAssertEqual(e.filledMicroCount, 0, "膳食纤维、糖等在营养成分里，不算「微量营养素」")
        e.moreMicros[.calcium] = 120
        e.gi = 50
        XCTAssertEqual(e.filledMicroCount, 2)
    }
}
