import XCTest
import SwiftData
@testable import ZiLv

/// 检查条码更新：数值变了才标待选，不改用户的数值；同一来源没变化不重复打扰
@MainActor
final class BarcodeUpdateCheckerTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(for: FoodEntry.self, Recipe.self, RecipeBatch.self, CustomFood.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func reading(kcal: Double, fat: Double = 18) -> LabelReading {
        var r = LabelReading()
        r.source = .barcode; r.barcode = "6901234567890"
        r.per100 = Per100(kcal: kcal, protein: 9, carbs: 60, fat: fat)
        r.found = ["energy", "protein", "fat", "carbs"]
        return r
    }

    private func food() -> CustomFood {
        let f = CustomFood(name: "饼干", barcode: "6901234567890",
                           per100: Per100(kcal: 480, protein: 9, carbs: 60, fat: 18), source: .barcode)
        context.insert(f)
        return f
    }

    func testSameValuesNoConflict() async {
        let f = food()
        let r = await BarcodeUpdateChecker.run(context: context) { _ in self.reading(kcal: 480) }
        XCTAssertEqual(r.checked, 1); XCTAssertEqual(r.changed, 0)
        XCTAssertNil(f.pendingSourcesData)
        XCTAssertNotNil(f.barcodeCheckedAt)
        XCTAssertTrue(f.hasBarcodeCheck)
    }

    func testChangedValuesMarkedPendingWithoutTouchingFood() async {
        let f = food()
        let r = await BarcodeUpdateChecker.run(context: context) { _ in self.reading(kcal: 500) }
        XCTAssertEqual(r.changed, 1)
        XCTAssertTrue(f.hasPendingSourceConflict)
        XCTAssertEqual(f.kcal, 480, "不自动改用户的数值")
        let back = SourceCompare.decodePending(f.pendingSourcesData, liquid: false)
        XCTAssertEqual(back?.sources.map(\.name), ["原来的", "条码数据库"])
    }

    func testResolvedFieldNotReopenedWhenCloudUnchanged() {
        let f = food()
        XCTAssertTrue(BarcodeUpdateChecker.apply(reading(kcal: 500), to: f))
        // 用户选定保留自己的 480
        guard let p = SourceCompare.decodePending(f.pendingSourcesData, liquid: false) else { return XCTFail() }
        var e = LabelEdit(food: f); e.resolvedFields = p.resolved
        SourceCompare.pick(.kcal, per100: 480, into: &e)
        f.pendingSourcesData = SourceCompare.encodePending(current: e, sources: p.sources)
        XCTAssertNil(f.pendingSourcesData)
        // 为了继续检查，保留已选定状态的来源（模拟下次打开前仍有其他项待选的情况）
        var e2 = LabelEdit(food: f); e2.resolvedFields = ["kcal"]
        var sources = p.sources
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: LabelEdit(source: reading(kcal: 500))), to: &sources, edit: &e2, ownName: "原来的")
        XCTAssertTrue(e2.resolvedFields.contains("kcal"), "云端没变：不重新提醒")
        SourceCompare.add(NutritionSource(name: "条码数据库", edit: LabelEdit(source: reading(kcal: 520))), to: &sources, edit: &e2, ownName: "原来的")
        XCTAssertFalse(e2.resolvedFields.contains("kcal"), "云端变了：重新待选")
    }

    func testNotFoundAndNetworkCounted() async {
        _ = food()
        let r = await BarcodeUpdateChecker.run(context: context) { _ in throw OpenFoodFacts.LookupError.notFound }
        XCTAssertEqual(r.notFound, 1); XCTAssertEqual(r.changed, 0)
        let r2 = await BarcodeUpdateChecker.run(context: context) { _ in throw OpenFoodFacts.LookupError.network("x") }
        XCTAssertEqual(r2.failed, 1)
        XCTAssertTrue(r2.summary.contains("没查成"))
    }

    func testAutoCheckOffByDefault() async {
        let d = UserDefaults(suiteName: "BarcodeUpdateCheckerTests")!
        d.removePersistentDomain(forName: "BarcodeUpdateCheckerTests")
        _ = food()
        await BarcodeUpdateChecker.runIfDue(context, defaults: d)
        XCTAssertEqual(d.double(forKey: BarcodeUpdateChecker.lastRunKey), 0, "默认关：不联网")
    }
}
