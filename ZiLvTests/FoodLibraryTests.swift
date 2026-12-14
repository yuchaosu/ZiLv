import XCTest
import SwiftData
@testable import ZiLv

/// 管理食物库：内置 + 自己的食物一起列出、标签、隐藏 / 恢复内置、搜索、改名、备份与初始化覆盖
@MainActor
final class FoodLibraryTests: XCTestCase {
    private var keep: ModelContainer?
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "FoodLibraryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func context() throws -> ModelContext {
        let c = try ModelContainer(for: CustomFood.self, BuiltInFoodPhoto.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c.mainContext
    }

    private let p = Per100(kcal: 143, protein: 13, carbs: 1, fat: 9.5)

    // MARK: 列表

    func testBuiltInSectionsCoverWholeLibrarySorted() throws {
        let secs = FoodLibrary.builtInSections
        let all = secs.flatMap(\.foods)
        XCTAssertEqual(all.count, FoodDatabase.all.count, "内置食物一条不少")
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertGreaterThan(all.count, 100)
        // 按类别分节（FoodGroup 的顺序），节内按拼音排；原有条目和成分表导入的混排
        let groups = secs.map(\.group)
        XCTAssertEqual(groups, FoodGroup.allCases.filter { groups.contains($0) })
        for s in secs {
            let keys = s.foods.map { FoodLibrary.sortKey($0.name) }
            XCTAssertEqual(keys, keys.sorted(), "\(s.title) 节内按拼音排")
            XCTAssertTrue(s.foods.allSatisfy { $0.group == s.group })
        }
        XCTAssertEqual(FoodLibrary.sortKey("鸡蛋"), "ji dan")
        XCTAssertTrue(secs.first { $0.group == .egg }?.foods.contains { $0.name == "鸡蛋" } == true)
        let fruit = try XCTUnwrap(secs.first { $0.group == .fruit }).foods.map(\.name)
        XCTAssertTrue(fruit.contains("苹果") && fruit.contains("柿子"), "原有和导入的在同一节")
        // 按拼音混排，不按来源：导入的「荔枝」(li) 排在原有的「苹果」(ping) 前面
        XCTAssertLessThan(try XCTUnwrap(fruit.firstIndex(of: "荔枝")), try XCTUnwrap(fruit.firstIndex(of: "苹果")))
    }

    func testIngredientTabListsBuiltInAndCustomProductsTabOnlyCustom() throws {
        let ctx = try context()
        let copy = CustomFood(name: "鸡蛋", variant: "水煮", per100: p)
        copy.kind = .ingredient; copy.basedOnBuiltInKey = "鸡蛋|水煮"
        let own = CustomFood(name: "自酿酱油", per100: p); own.kind = .ingredient
        let bar = CustomFood(name: "蛋白棒", per100: p); bar.kind = .product; bar.usableAsIngredient = false
        [copy, own, bar].forEach(ctx.insert)
        let foods = [copy, own, bar]
        // 食材栏 = 自己的食材 + 全部内置；成品栏只有自己的成品（内置不进成品栏）
        XCTAssertEqual(FoodLibrary.builtInCount(tab: .ingredient, hidden: []), FoodDatabase.all.count)
        XCTAssertEqual(FoodLibrary.builtInCount(tab: .product, hidden: []), 0)
        XCTAssertEqual(CustomFood.managed(foods, tab: .ingredient).map(\.name), ["鸡蛋", "自酿酱油"])
        XCTAssertEqual(CustomFood.managed(foods, tab: .product).map(\.name), ["蛋白棒"])
        // 有自定义副本的内置食物仍然列出（两条都显示）
        XCTAssertTrue(FoodLibrary.visibleSections(hidden: []).flatMap(\.foods).contains { $0.name == "鸡蛋" })
    }

    func testRowsShowOnlyNameAndBrand() {
        // 食物列表一行只显示图片、名称、品牌（详情点 ⓘ）：不显示每 100 g 能量、条码、份量、评级、标签
        let src = source("ZiLv/Views/Diet/MyFoodsViews.swift")
        let row = src.components(separatedBy: "struct CustomFoodRow: View {")[1].components(separatedBy: "// MARK:")[0]
        XCTAssertTrue(row.contains("FoodNameBrand(name: food.displayName, brand: food.brand)"))
        for gone in ["千卡/100g", "条码", "ProductHealthBadge", "servingText", "FoodTag(text: \"自定义\""] {
            XCTAssertFalse(row.contains(gone), gone)
        }
        let builtIn = src.components(separatedBy: "struct BuiltInFoodRow: View {")[1].components(separatedBy: "/// 已隐藏")[0]
        XCTAssertFalse(builtIn.contains("千卡/100g"))
        XCTAssertFalse(builtIn.contains("FoodTag(text: \"内置\")"))
    }

    // MARK: 隐藏 / 恢复

    func testHideAndRestoreBuiltIn() {
        XCTAssertTrue(HiddenBuiltInFoods.names(defaults).isEmpty)
        HiddenBuiltInFoods.hide("鸡蛋", in: defaults)
        HiddenBuiltInFoods.hide("米饭", in: defaults)
        HiddenBuiltInFoods.hide("不存在的食物", in: defaults)
        XCTAssertEqual(HiddenBuiltInFoods.names(defaults), ["鸡蛋", "米饭"], "只记内置库里有的")
        let hidden = HiddenBuiltInFoods.names(defaults)
        let visible = FoodLibrary.visibleSections(hidden: hidden).flatMap(\.foods)
        XCTAssertEqual(visible.count, FoodDatabase.all.count - 2)
        XCTAssertFalse(visible.contains { $0.name == "鸡蛋" })
        XCTAssertEqual(FoodLibrary.builtInCount(tab: .ingredient, hidden: hidden), FoodDatabase.all.count - 2)
        XCTAssertEqual(Set(FoodLibrary.hiddenFoods(hidden).map(\.name)), ["鸡蛋", "米饭"])
        // 内置数据本身不动
        XCTAssertNotNil(FoodDatabase.named("鸡蛋"))

        HiddenBuiltInFoods.restore("鸡蛋", in: defaults)
        XCTAssertEqual(HiddenBuiltInFoods.names(defaults), ["米饭"])
        HiddenBuiltInFoods.restore(nil, in: defaults)
        XCTAssertTrue(HiddenBuiltInFoods.names(defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: HiddenBuiltInFoods.key))
        XCTAssertEqual(FoodLibrary.visibleSections(hidden: []), FoodLibrary.builtInSections)
    }

    func testStorageFormatRoundTrip() {
        let s: Set<String> = ["鸡蛋", "米饭", "牛奶"]
        XCTAssertEqual(HiddenBuiltInFoods.parse(HiddenBuiltInFoods.encode(s)), s)
        XCTAssertEqual(HiddenBuiltInFoods.parse(""), [])
        XCTAssertEqual(HiddenBuiltInFoods.parse("\n鸡蛋\n\n"), ["鸡蛋"])
    }

    // MARK: 搜索

    func testSearchAcrossBuiltInAndCustom() throws {
        let ctx = try context()
        let copy = CustomFood(name: "鸡蛋", variant: "水煮", per100: p)
        copy.kind = .ingredient; copy.basedOnBuiltInKey = "鸡蛋|水煮"
        let own = CustomFood(name: "土鸡蛋", per100: p); own.kind = .ingredient
        [copy, own].forEach(ctx.insert)
        let s = FoodLibrarySearch(query: "鸡蛋", custom: [copy, own], tab: .ingredient, hidden: [])
        XCTAssertTrue(s.builtIn.elements.contains { $0.name == "鸡蛋" }, "内置的搜得到")
        XCTAssertTrue(s.custom.elements.contains { $0 === own }, "自己的搜得到")
        XCTAssertTrue(s.custom.elements.contains { $0 === copy })
        XCTAssertFalse(s.offersCreate, "有完全一致的不再提示新建")
        // 拼音也能搜到内置
        XCTAssertTrue(FoodLibrarySearch(query: "jidan", custom: [], tab: .ingredient, hidden: []).builtIn.elements.contains { $0.name == "鸡蛋" })
        // 成品栏只搜自己的
        XCTAssertTrue(FoodLibrarySearch(query: "鸡蛋", custom: [], tab: .product, hidden: []).builtIn.hits.isEmpty)
        // 空查询不搜内置（列表直接用预先排好的分节）
        XCTAssertTrue(FoodLibrarySearch(query: "", custom: [own], tab: .ingredient, hidden: []).builtIn.hits.isEmpty)
    }

    func testHiddenExcludedFromSearchAndPicker() {
        let s = FoodLibrarySearch(query: "鸡蛋", custom: [], tab: .ingredient, hidden: ["鸡蛋"])
        XCTAssertFalse(s.builtIn.elements.contains { $0.name == "鸡蛋" })
        XCTAssertFalse(s.builtIn.hasExact, "隐藏的那条不算完全一致")
        XCTAssertTrue(s.offersCreate)
        let picker = FoodPickerSearch(query: "鸡蛋", customFoods: [], hidden: ["鸡蛋"])
        XCTAssertFalse(picker.builtIn.elements.contains { $0.name == "鸡蛋" }, "选择食材里也不出现")
        XCTAssertTrue(FoodPickerSearch(query: "鸡蛋", customFoods: [], hidden: []).builtIn.elements.contains { $0.name == "鸡蛋" })
        // 空查询（全部列出）同样去掉
        let all = FoodPickerSearch(query: "", customFoods: [], hidden: ["鸡蛋"]).builtIn.elements
        XCTAssertEqual(all.count, FoodDatabase.all.count - 1)
    }

    // MARK: 改名

    func testRenamedToFoodLibrary() throws {
        XCTAssertEqual(TourChapter.myFoods(.init())?.id, "myFoods", "章节 id 不变")
        let chapter = try XCTUnwrap(TourChapter.myFoods(.init()))
        XCTAssertEqual(chapter.title, "管理食物库")
        XCTAssertEqual(chapter.steps.first?.title, "点＋，管理食物库")
        XCTAssertTrue(source("ZiLv/Views/Diet/DietView.swift").contains("Label(\"管理食物库\""))
        let views = source("ZiLv/Views/Diet/MyFoodsViews.swift")
        XCTAssertTrue(views.contains(".navigationTitle(\"管理食物库\")"))
        XCTAssertTrue(views.contains("NavigationLink(\"管理食物库\")"))
        // 旧名字不再出现在界面文字里
        for f in ["ZiLv/Views/Diet/DietView.swift", "ZiLv/Views/Diet/MyFoodsViews.swift",
                  "ZiLv/Features/Tutorial/Chapters/MyFoodsChapter.swift", "ZiLv/Features/Tutorial/Chapters/BarcodeChapter.swift",
                  "ZiLv/Features/Tutorial/Chapters/LabelScanChapter.swift", "ZiLv/Views/Profile/StorageManagementView.swift"] {
            let s = source(f)
            XCTAssertFalse(s.contains("管理我的食材"), f)
            XCTAssertFalse(s.contains("我的食材 / 成品"), f)
            XCTAssertFalse(s.contains("管理食材/成品"), f)
        }
    }

    // MARK: 备份与初始化

    func testHiddenKeysLiveInAppSettingsCoveredByBackupAndReset() throws {
        // 存在 App 自己的设置域：备份导出的 settings.plist 就是这个域，初始化清空这个域
        let id = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let before = UserDefaults.standard.string(forKey: HiddenBuiltInFoods.key)
        defer { UserDefaults.standard.set(before, forKey: HiddenBuiltInFoods.key) }
        HiddenBuiltInFoods.hide("鸡蛋")
        let domain = UserDefaults.standard.persistentDomain(forName: id) ?? [:]
        XCTAssertNotNil(domain[HiddenBuiltInFoods.key], "在备份的设置域里")
        XCTAssertTrue(source("ZiLv/Services/BackupService.swift").contains("persistentDomain(forName: id)"))
        XCTAssertTrue(source("ZiLv/Services/AppReset.swift").contains("clearDefaults(.standard, domain: id)"))

        // 初始化清空设置域 → 全部恢复显示
        HiddenBuiltInFoods.hide("米饭", in: defaults)
        AppReset.clearDefaults(defaults, domain: suite)
        XCTAssertTrue(HiddenBuiltInFoods.names(defaults).isEmpty)
        // 不是数据库模型：AppSchema 不需要新表
        XCTAssertFalse(AppSchema.models.contains { String(describing: $0).contains("Hidden") })
    }

    private func source(_ path: String) -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? ""
    }
}
