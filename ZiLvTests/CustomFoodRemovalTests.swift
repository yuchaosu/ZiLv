import XCTest
import SwiftData
@testable import ZiLv

/// 在「食材」「成品」某一栏删除：两栏都有的只从这一栏移走
@MainActor
final class CustomFoodRemovalTests: XCTestCase {
    private func ctx() throws -> ModelContext {
        ModelContext(try ModelContainer(for: CustomFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }
    private func food(_ kind: FoodKind, usable: Bool, in c: ModelContext) -> CustomFood {
        let f = CustomFood(name: "番茄罐头", per100: Per100(kcal: 22, protein: 1, carbs: 4, fat: 0.2))
        f.kind = kind; f.usableAsIngredient = usable
        c.insert(f); return f
    }

    func testDeleteFromIngredientTabKeepsProduct() throws {
        let c = try ctx(); let f = food(.product, usable: true, in: c)
        f.remove(from: .ingredient, in: c)
        let all = try c.fetch(FetchDescriptor<CustomFood>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].kind, .product)
        XCTAssertFalse(all[0].showsAsIngredient)
    }

    func testDeleteFromProductTabKeepsIngredient() throws {
        let c = try ctx(); let f = food(.product, usable: true, in: c)
        f.remove(from: .product, in: c)
        let all = try c.fetch(FetchDescriptor<CustomFood>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].kind, .ingredient)
        XCTAssertTrue(CustomFood.managed(all, tab: .product).isEmpty)
        XCTAssertEqual(CustomFood.managed(all, tab: .ingredient).count, 1)
    }

    func testSingleRoleIsDeleted() throws {
        let c = try ctx()
        food(.product, usable: false, in: c).remove(from: .product, in: c)
        food(.ingredient, usable: false, in: c).remove(from: .ingredient, in: c)
        XCTAssertEqual(try c.fetch(FetchDescriptor<CustomFood>()).count, 0)
    }
}
