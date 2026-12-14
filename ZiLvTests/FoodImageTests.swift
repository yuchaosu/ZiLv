import XCTest
@testable import ZiLv

final class FoodImageTests: XCTestCase {
    func testEveryFoodHasBundledImageWithLicense() {
        XCTAssertFalse(FoodImages.credits.isEmpty)
        for c in FoodImages.credits {
            XCTAssertNotNil(FoodImages.image(file: c.file), "缺少图片文件：\(c.file)")
            XCTAssertNotNil(c.license, "\(c.key) 缺少许可证")
            XCTAssertNotNil(c.author, "\(c.key) 缺少作者")
        }
        // 原有条目都有配图；成分表导入的条目没有专门配图，按类别显示图标（见 CFCTImportTests）
        for food in FoodDatabase.original {
            XCTAssertNotNil(FoodImages.image(forFood: food.name), "\(food.name) 没有配图")
        }
    }

    func testFastFoodDishesMatchGenericImages() {
        XCTAssertNotNil(FoodImages.genericImage(forDish: "Cajun Fries (Large)"))
        XCTAssertNotNil(FoodImages.genericImage(forDish: "Little Cheeseburger"))
        XCTAssertNotNil(FoodImages.genericImage(forDish: "Signature Chicken Thigh"))
        var missing: [String] = []
        for r in RestaurantMenus.all {
            for item in r.items where FoodImages.genericImage(forDish: item.name, category: item.category) == nil {
                missing.append("\(r.id): \(item.name)")
            }
        }
        // 允许少量冷门菜品用占位图，但大部分应有配图
        let total = RestaurantMenus.all.reduce(0) { $0 + $1.items.count }
        XCTAssertLessThan(Double(missing.count), Double(total) * 0.2, "未匹配配图：\(missing)")
    }
}
