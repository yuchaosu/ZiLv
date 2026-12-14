import XCTest
@testable import ZiLv

/// 量词：度量衡 / 计数量词的判定、按整份加减、中文显示
final class FoodMeasureTests: XCTestCase {
    func testClassification() {
        for u in ["g", "克", "mL", "ml", "毫升", "oz", "盎司", "fl oz", "液量盎司", "lb", "磅", "kg", "千克", "公斤"] {
            XCTAssertTrue(FoodMeasure.isMeasure(u), u)
        }
        for u in ["份", "颗", "个", "杯", "碗", "勺", "片", "盒", "小包", "我的量词", ""] {
            XCTAssertFalse(FoodMeasure.isMeasure(u), u)
        }
        XCTAssertEqual(FoodMeasure(unit: Ingredient.ml), .milliliter)
        XCTAssertEqual(FoodMeasure(unit: VolumeUnit.flOz.symbol), .fluidOunce)
    }

    func testCountStepping() {
        XCTAssertEqual(FoodMeasure.countUp(1.3), 2)
        XCTAssertEqual(FoodMeasure.countUp(2), 3)
        XCTAssertEqual(FoodMeasure.countUp(0.5), 1)
        XCTAssertEqual(FoodMeasure.countUp(0), 1)
        XCTAssertEqual(FoodMeasure.countDown(1.3), 1)
        XCTAssertEqual(FoodMeasure.countDown(3), 2)
        XCTAssertEqual(FoodMeasure.countDown(2.7), 2)
        XCTAssertEqual(FoodMeasure.countDown(1), 1, "最少到 1")
        XCTAssertEqual(FoodMeasure.countDown(0.5), 0.5, "手动输入的小于 1 不被 − 改大")
        // 餐厅：可以减到 0（份数未选）
        XCTAssertEqual(FoodMeasure.countDown(1, minimum: 0), 0)
        XCTAssertEqual(FoodMeasure.countDown(0.5, minimum: 0), 0)
        XCTAssertEqual(FoodMeasure.countDown(0, minimum: 0), 0)
        // 浮点误差：2.0000001 仍按 2
        XCTAssertEqual(FoodMeasure.countUp(2.0000000001), 3)
        XCTAssertEqual(FoodMeasure.countDown(2.0000000001), 1)
    }

    func testIngredientStepping() {
        // 计数量词：按整份
        XCTAssertEqual(Ingredient.stepped(1.3, unit: "颗", up: true), 2)
        XCTAssertEqual(Ingredient.stepped(1.3, unit: "颗", up: false), 1)
        XCTAssertEqual(Ingredient.stepped(1, unit: "自定义", up: false), 1)
        XCTAssertEqual(Ingredient.stepped(0, unit: "碗", up: true), 1)
        // 度量衡：保持细步长
        XCTAssertEqual(Ingredient.stepped(50, unit: "g", up: true), 55)
        XCTAssertEqual(Ingredient.stepped(150, unit: "g", up: false), 140)
        XCTAssertEqual(Ingredient.stepped(200, unit: Ingredient.ml, up: true), 210)
        XCTAssertEqual(Ingredient.stepped(1.5, unit: "oz", up: true), 2)
        XCTAssertEqual(Ingredient.stepped(8, unit: "fl oz", up: false), 7.5)
        XCTAssertEqual(Ingredient.stepped(0.2, unit: "lb", up: false), 0)
    }

    func testDisplayNames() {
        XCTAssertEqual(FoodMeasure.name("g"), "克")
        XCTAssertEqual(FoodMeasure.name(Ingredient.ml), "毫升")
        XCTAssertEqual(FoodMeasure.name("fl oz"), "液量盎司")
        XCTAssertEqual(FoodMeasure.name("颗"), "颗")
        XCTAssertEqual(FoodMeasure.name("mg"), "mg", "不在度量衡列表的单位不变")
        XCTAssertEqual(FoodMeasure.title("g"), "克（g）")
        XCTAssertEqual(FoodMeasure.title("oz"), "盎司（oz）")
        XCTAssertEqual(FoodMeasure.title("lb"), "磅（lb）")
        XCTAssertEqual(FoodMeasure.title("kg"), "千克（kg）")
        XCTAssertEqual(FoodMeasure.text(250, "g"), "250 克")
        XCTAssertEqual(FoodMeasure.text(1.5, "个"), "1.5 个")
        XCTAssertEqual(VolumeUnit.ml.title, "毫升（mL）")
        XCTAssertEqual(VolumeUnit.flOz.title, "液量盎司（fl oz）")
        XCTAssertEqual(VolumeUnit.flOz.text(8 * VolumeUnit.mlPerFlOz), "8 液量盎司")
        XCTAssertEqual(VolumeUnit.ml.text(100), "100 毫升")
        XCTAssertEqual(VolumeUnit.ml.referenceText, "100 毫升")
        // 存储值不变
        XCTAssertEqual(VolumeUnit.ml.symbol, "mL")
        XCTAssertEqual(Ingredient.ml, "mL")
        let egg = Ingredient(name: "鸡蛋", variant: "", amount: 2, unit: "颗", unitGrams: 50,
                             per100: Per100(kcal: 140, protein: 13, carbs: 1, fat: 10), source: .database)
        XCTAssertEqual(egg.amountText, "2 颗")
        var rice = egg; rice.unit = "g"; rice.amount = 150
        XCTAssertEqual(rice.amountText, "150 克")
    }
}
