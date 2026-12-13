import XCTest
import SwiftData
@testable import ZiLv

/// 多来源（手填 / 营养成分表 / 条码数据库 / 我的食物）的合并与对比
@MainActor
final class NutritionSourceTests: XCTestCase {
    private var keep: ModelContainer?

    private func per100(_ kcal: Double?, _ p: Double? = nil, _ c: Double? = nil, _ f: Double? = nil) -> LabelEdit {
        var e = LabelEdit()
        e.kcal = kcal; e.protein = p; e.carbs = c; e.fat = f
        return e
    }

    // MARK: 阈值

    func testToleranceBoundaryOnePercent() {
        XCTAssertEqual(SourceTolerance.relative, 0.01)
        // 500 千卡：1% = 5 千卡
        XCTAssertFalse(SourceCompare.differs(500, 505, .kcal), "差 5（≤ 505 的 1% = 5.05）不算")
        XCTAssertTrue(SourceCompare.differs(500, 506, .kcal), "差 6 > 5.06 算不同")
        // 小数值靠绝对下限吸收取整：热量 1 千卡、营养素 0.1 g、钠 1 mg
        XCTAssertFalse(SourceCompare.differs(20, 21, .kcal))
        XCTAssertTrue(SourceCompare.differs(20, 21.5, .kcal))
        XCTAssertFalse(SourceCompare.differs(2.0, 2.05, .protein))
        XCTAssertTrue(SourceCompare.differs(2.0, 2.2, .protein))
        XCTAssertFalse(SourceCompare.differs(0, 0.1, .sugar))
        XCTAssertTrue(SourceCompare.differs(0, 0.3, .sugar))
        XCTAssertFalse(SourceCompare.differs(300, 301, .sodium))
        XCTAssertTrue(SourceCompare.differs(300, 305, .sodium))
    }

    // MARK: 换算到每 100 g 比较

    func testPerServingNormalizedBeforeCompare() {
        // 成分表按每份 30 g：150 千卡、蛋白 3 g；条码数据库每 100 g：500 千卡、蛋白 10 g → 一致
        var label = per100(150, 3)
        label.perServing = true; label.servingGrams = 30
        let db = per100(500, 10)
        let sources = [NutritionSource(name: "成分表", edit: label), NutritionSource(name: "条码数据库", edit: db)]
        let rows = SourceCompare.rows(current: label, sources: sources)
        XCTAssertEqual((rows.first { $0.field == .kcal }?.values.first ?? nil) ?? -1, 500, accuracy: 0.001)
        XCTAssertFalse(SourceCompare.hasDifferences(current: label, sources: sources))
        // 数据库写成 520：差 4%，列出
        let db2 = per100(520, 10)
        XCTAssertTrue(SourceCompare.hasDifferences(current: label, sources: [sources[0], NutritionSource(name: "条码数据库", edit: db2)]))
    }

    func testNilIsNotADifference() {
        let a = per100(100, nil, 20)
        let b = per100(100, 5, nil)
        let rows = SourceCompare.rows(current: a, sources: [NutritionSource(name: "A", edit: a), NutritionSource(name: "B", edit: b)])
        XCTAssertFalse(rows.contains(where: \.differs), "一边没有数据不算不同")
        let protein = try? XCTUnwrap(rows.first { $0.field == .protein })
        XCTAssertNil(protein?.values[0])
        XCTAssertEqual(protein?.values[1] ?? nil, 5)
        XCTAssertNil(rows.first { $0.field == .sodium }, "都没有的项不列")
    }

    // MARK: 合并：只补空项，不覆盖用户填的

    func testMergeFillsOnlyEmptyAndKeepsUserValues() {
        var form = LabelEdit()
        form.name = "我的饼干"; form.kcal = 480          // 用户手填
        var sources: [NutritionSource] = []
        var label = per100(150, 3, 20, 7)
        label.perServing = true; label.servingGrams = 30; label.name = "苏打饼干"; label.sodiumMg = 120
        SourceCompare.add(NutritionSource(name: "成分表", edit: label), to: &sources, edit: &form, ownName: "手填")
        XCTAssertEqual(sources.map(\.name), ["手填", "成分表"], "手填的值先存成一个来源")
        XCTAssertEqual(form.name, "我的饼干", "名称不覆盖")
        XCTAssertEqual(form.kcal, 480, "热量不覆盖")
        XCTAssertEqual(form.protein ?? -1, 10, accuracy: 0.001, "空项按表单基准（每 100 g）补上")
        XCTAssertEqual(form.sodiumMg ?? -1, 400, accuracy: 0.001)
        XCTAssertNil(form.sugar, "来源也没有的仍是空")
        // 480 vs 500：不同，列出；选成分表的值后这一行仍在（看得到选了哪个）
        XCTAssertTrue(SourceCompare.hasDifferences(current: form, sources: sources))
        SourceCompare.pick(.kcal, per100: 500, into: &form)
        XCTAssertEqual(form.kcal, 500)
        XCTAssertTrue(SourceCompare.rows(current: form, sources: sources).first { $0.field == .kcal }?.differs == true)
        // 自己输入第三个值
        SourceCompare.pick(.kcal, per100: 490, into: &form)
        XCTAssertEqual(form.kcal, 490)
        // 重拍同名来源：替换，不重复
        SourceCompare.add(NutritionSource(name: "成分表", edit: label), to: &sources, edit: &form, ownName: "手填")
        XCTAssertEqual(sources.map(\.name), ["手填", "成分表"])
        XCTAssertEqual(form.kcal, 490)
    }

    func testEmptyFormAdoptsSourceBasis() {
        var form = LabelEdit()
        var sources: [NutritionSource] = []
        var label = per100(150, 3)
        label.perServing = true; label.servingGrams = 30; label.barcode = "6901234567892"
        SourceCompare.add(NutritionSource(name: "成分表", edit: label), to: &sources, edit: &form, ownName: "手填")
        XCTAssertEqual(sources.count, 1, "表单原来是空的，不加「手填」")
        XCTAssertTrue(form.perServing)
        XCTAssertEqual(form.servingGrams, 30)
        XCTAssertEqual(form.kcal ?? -1, 150, accuracy: 0.001, "按来源的每份基准原样带入")
        XCTAssertEqual(form.barcode, "6901234567892")
    }

    func testMergeIntoPerServingForm() {
        var form = per100(nil)
        form.name = "x"; form.fat = 5; form.perServing = true; form.servingGrams = 50   // 每份 50 g
        var sources: [NutritionSource] = []
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: per100(400, 8)), to: &sources, edit: &form, ownName: "手填")
        XCTAssertEqual(form.kcal ?? -1, 200, accuracy: 0.001, "每 100 g 400 → 每份 50 g 200")
        XCTAssertEqual(form.protein ?? -1, 4, accuracy: 0.001)
        XCTAssertEqual(form.fat, 5)
    }

    // MARK: 条码

    func testOpenFoodFactsMissingMacrosStayNil() throws {
        let json = #"{"status":1,"product":{"product_name":"Test","nutriments":{"energy-kcal_100g":200,"fat_100g":5}}}"#
        let r = try OpenFoodFacts.parse(Data(json.utf8), barcode: "12345678")
        let e = LabelEdit(source: r)
        XCTAssertEqual(e.kcal ?? -1, 200, accuracy: 0.001)
        XCTAssertEqual(e.fat ?? -1, 5, accuracy: 0.001)
        XCTAssertNil(e.protein, "数据库没有蛋白质 = 没有数据，不是 0")
        XCTAssertNil(e.carbs)
        XCTAssertEqual(e.barcode, "12345678")
    }

    func testBarcodeAttachAndOwnFoodFirst() async throws {
        let c = try ModelContainer(for: CustomFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        var e = LabelEdit()
        e.name = "自家酸奶"; e.kcal = 90; e.barcode = "6901234567892"
        let mine = e.makeFood(kind: .product, source: .custom)
        let other = LabelEdit().makeFood(kind: .ingredient, source: .custom)
        c.mainContext.insert(mine); c.mainContext.insert(other)
        XCTAssertEqual(mine.barcode, "6901234567892", "手动录入的条码随食物保存")
        let foods = try c.mainContext.fetch(FetchDescriptor<CustomFood>())
        XCTAssertTrue(CustomFood.matching(barcode: " 690-1234567892 ", in: foods) === mine)
        XCTAssertNil(CustomFood.matching(barcode: "6901234567892", in: foods, excluding: mine), "编辑自己时不和自己比")
        XCTAssertNil(CustomFood.matching(barcode: "", in: foods))
        // 先找自己的：不联网
        let r = await SourceLookup.byBarcode("6901234567892", foods: foods)
        XCTAssertEqual(r.source?.name, "我的食物")
        XCTAssertEqual(r.source?.edit.kcal ?? -1, 90, accuracy: 0.001)
        let short = await SourceLookup.byBarcode("123", foods: foods)
        XCTAssertNil(short.source)
        XCTAssertNotNil(short.message)
    }
}
