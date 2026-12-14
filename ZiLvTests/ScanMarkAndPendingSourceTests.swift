import XCTest
@testable import ZiLv

/// 扫码对钩跟着条码走；来源差异没选定前随食物保存
final class ScanMarkAndPendingSourceTests: XCTestCase {
    private func food(source: IngredientSource = .custom, barcode: String = "") -> CustomFood {
        CustomFood(name: "饼干", barcode: barcode, per100: Per100(kcal: 480, protein: 9, carbs: 60, fat: 18), source: source)
    }

    func testBarcodeCheckFollowsBarcodeValue() {
        var e = LabelEdit()
        e.barcode = "6901234567890"
        e.barcodeChecked = true
        XCTAssertTrue(e.barcodeChecked)
        e.barcode = ""
        XCTAssertFalse(e.barcodeChecked, "条码删掉后不再显示对钩")
        e.barcode = "6900000000000"
        XCTAssertFalse(e.barcodeChecked, "换了号也不算查过")
    }

    func testSavingClearedBarcodeRemovesCheck() {
        let f = food(source: .barcode, barcode: "6901234567890")
        XCTAssertTrue(f.hasBarcodeCheck)
        var e = LabelEdit(food: f)
        XCTAssertTrue(e.barcodeChecked)
        e.barcode = ""
        e.apply(to: f, kind: .product)
        XCTAssertFalse(f.hasBarcodeCheck)
        // 再填回一个号（没扫过）也不显示对钩，即便原来是扫条码建的
        f.barcode = "6901234567890"
        XCTAssertFalse(f.hasBarcodeCheck)
    }

    func testRemovedLabelScanStaysRemoved() {
        let f = food(source: .label)
        XCTAssertTrue(f.hasLabelScan)
        var e = LabelEdit(food: f)
        e.labelScanned = false
        e.apply(to: f, kind: .product)
        XCTAssertFalse(f.hasLabelScan)
        XCTAssertFalse(LabelEdit(food: f).labelScanned)
    }

    func testClearingIngredientsTextRemovesCheck() {
        var e = LabelEdit()
        e.ingredientsText = "小麦粉、白砂糖"
        e.ingredientsScanned = true
        e.ingredientsText = ""
        XCTAssertFalse(e.ingredientsScanned)
    }

    private func twoSources() -> (LabelEdit, [NutritionSource]) {
        var e = LabelEdit(); e.name = "饼干"; e.kcal = 480; e.protein = 9; e.fat = 18
        var other = LabelEdit(); other.kcal = 500; other.protein = 9; other.fat = 20
        var sources: [NutritionSource] = []
        SourceCompare.add(NutritionSource(name: "成分表", edit: other), to: &sources, edit: &e, ownName: "手填")
        return (e, sources)
    }

    func testPendingConflictPersistsUntilEveryFieldPicked() {
        var (e, sources) = twoSources()
        XCTAssertEqual(Set(SourceCompare.unresolved(current: e, sources: sources).map(\.field)), [.kcal, .fat])
        let data = SourceCompare.encodePending(current: e, sources: sources)
        XCTAssertNotNil(data)
        let back = SourceCompare.decodePending(data, liquid: false)
        XCTAssertEqual(back?.sources.map(\.name), ["手填", "成分表"])
        XCTAssertEqual(back?.sources[1].per100(.kcal), 500)

        SourceCompare.pick(.kcal, per100: 500, into: &e)
        XCTAssertNotNil(SourceCompare.encodePending(current: e, sources: sources), "还有一项没选")
        // 部分选定也保存下来
        XCTAssertEqual(SourceCompare.decodePending(SourceCompare.encodePending(current: e, sources: sources), liquid: false)?.resolved, ["kcal"])
        SourceCompare.pick(.fat, per100: 18, into: &e)
        XCTAssertNil(SourceCompare.encodePending(current: e, sources: sources), "都选定了就不再提醒")
    }

    func testNewDifferingSourceReopensResolvedField() {
        var (e, sources) = twoSources()
        SourceCompare.pick(.kcal, per100: 500, into: &e)
        var third = LabelEdit(); third.kcal = 450
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: third), to: &sources, edit: &e, ownName: "手填")
        XCTAssertFalse(e.resolvedFields.contains("kcal"))
    }

    func testRemovingSourceDropsComparison() {
        var (e, sources) = twoSources()
        SourceCompare.remove(named: ["成分表"], from: &sources, edit: &e)
        XCTAssertTrue(sources.isEmpty)
        XCTAssertNil(SourceCompare.encodePending(current: e, sources: sources))
        XCTAssertEqual(e.kcal, 480, "已填的数值保留")
    }

    func testCompareUsesLabelServingBasis() {
        var e = LabelEdit(); e.perServing = true; e.servingGrams = 30; e.kcal = 150
        let b = CompareBasis(e)
        XCTAssertEqual(b.title, "每份（30 克）")
        XCTAssertEqual(b.factor, 0.3, accuracy: 1e-9)
        // 每份 150 千卡 = 每 100 g 500 千卡，显示回每份
        XCTAssertEqual(e.per100Unit(.kcal)! * b.factor, 150, accuracy: 1e-9)
        var plain = LabelEdit(); plain.kcal = 480
        XCTAssertEqual(CompareBasis(plain).title, "每 100 克")
        XCTAssertEqual(CompareBasis(plain).factor, 1)
    }
}
