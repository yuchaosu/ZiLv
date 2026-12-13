import XCTest
import SwiftData
@testable import ZiLv

/// 自建食材 / 成品的微量营养素：可不填；空 = 没有数据（不是 0）；编辑时预填
@MainActor
final class CustomFoodMicrosTests: XCTestCase {
    private var keep: ModelContainer?
    private func context() throws -> ModelContext {
        let c = try ModelContainer(for: CustomFood.self, FoodEntry.self, Recipe.self, RecipeBatch.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        keep = c
        return c.mainContext
    }

    func testSaveWithNoMicrosFilled() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "自家腊肉"; e.kcal = 400
        XCTAssertTrue(e.canSave, "微量营养素都不填也能保存")
        let f = e.makeFood(kind: .ingredient, source: .custom)
        ctx.insert(f)
        XCTAssertEqual(f.fiber, -1); XCTAssertEqual(f.sodiumMg, -1)
        XCTAssertTrue(f.moreMicros.isEmpty)
        XCTAssertEqual(f.giValue, -1)
        XCTAssertNil(f.glycemic)
        // 记一餐 200 g：营养素是"缺数据"，不是 0
        var i = f.ingredient(for: .meal); i.unit = "g"; i.amount = 200
        XCTAssertNil(i.micros100)
        XCTAssertNil(i.micros[.iron])
        XCTAssertNil(i.micros[.fiber])
        XCTAssertEqual(i.micros.unknownGrams, 200, accuracy: 0.01, "整条计入缺少数据的克数")
        XCTAssertNil(i.glycemic)
    }

    func testZeroIsKeptDistinctFromEmpty() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "魔芋"; e.kcal = 10
        e.fiber = 0                 // 填了 0
        e.moreMicros = [.iron: 0, .calcium: 45]
        let f = e.makeFood(kind: .ingredient, source: .custom)
        ctx.insert(f)
        XCTAssertEqual(f.fiber, 0)
        XCTAssertEqual(f.moreMicros[.iron], 0)
        XCTAssertEqual(f.moreMicros[.calcium] ?? -1, 45, accuracy: 0.001)
        XCTAssertNil(f.moreMicros[.zinc], "没填的不存")
        var i = f.ingredient(for: .meal); i.unit = "g"; i.amount = 200
        let m = i.micros
        XCTAssertEqual(m[.fiber], 0, "填 0 就是 0")
        XCTAssertEqual(m[.iron], 0)
        XCTAssertEqual(m[.calcium] ?? -1, 90, accuracy: 0.01)
        XCTAssertNil(m[.zinc], "没填 = 没有数据")
        XCTAssertNil(m[.sodium])
        // 和有数据的食物合计：缺的那项只算有数据的部分，不被 0 拉低成"已知"
        let egg = FoodDatabase.named("鸡蛋")!.ingredient(amount: 100, inGrams: true)
        let total = [i, egg].totalMicros
        XCTAssertEqual(total[.calcium] ?? -1, 90 + (egg.micros[.calcium] ?? 0), accuracy: 0.01)
    }

    func testEditPrefillsExistingMicros() throws {
        let ctx = try context()
        // 成品：按每份（1 瓶 = 250 g）标注；铁 1.5 mg/瓶，GI 40
        var e = LabelEdit()
        e.name = "燕麦饮"; e.kcal = 150; e.perServing = true; e.servingGrams = 250; e.unit = "瓶"
        e.fiber = 2.5
        e.moreMicros = [.iron: 1.5]
        e.gi = 40; e.giReference = "包装"
        let f = e.makeFood(kind: .product, source: .label)
        ctx.insert(f)
        XCTAssertEqual(f.moreMicros[.iron] ?? -1, 0.6, accuracy: 0.0001, "存每 100 g")
        XCTAssertEqual(f.fiber, 1, accuracy: 0.0001)
        let again = LabelEdit(food: f)
        XCTAssertTrue(again.perServing)
        XCTAssertEqual(again.moreMicros[.iron] ?? -1, 1.5, accuracy: 0.0001, "编辑时按每份预填")
        XCTAssertEqual(again.fiber ?? -1, 2.5, accuracy: 0.0001)
        XCTAssertEqual(again.gi, 40)
        XCTAssertEqual(again.giReference, "包装")
        XCTAssertNil(again.sodiumMg, "没填的仍是空")
        XCTAssertNil(again.moreMicros[.zinc])

        // 复制内置食物：内置的营养素全部预填
        let rice = FoodDatabase.named("米饭")!
        let copy = LabelEdit(builtIn: rice, variant: rice.variant("熟") ?? rice.defaultVariant)
        XCTAssertFalse(copy.moreMicros.isEmpty)
    }

    func testClearingAMicroRemovesIt() throws {
        let ctx = try context()
        var e = LabelEdit()
        e.name = "菠菜"; e.kcal = 28; e.moreMicros = [.iron: 2.9]
        let f = e.makeFood(kind: .ingredient, source: .custom)
        ctx.insert(f)
        var edit = LabelEdit(food: f)
        edit.moreMicros[.iron] = nil
        edit.apply(to: f, kind: .ingredient)
        XCTAssertNil(f.moreMicros[.iron], "清空 = 回到没有数据")
        XCTAssertTrue(f.microsData.isEmpty)
    }
}
