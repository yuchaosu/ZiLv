import Foundation

/// 快餐店官方营养数据（打包在 App 内的 JSON，来自各家官网；App 运行时不联网抓取）
struct RestaurantMenu: Codable, Identifiable {
    let id: String
    let name: String
    let nameZh: String
    let source: String
    let retrieved: String
    let note: String?
    let items: [RestaurantItem]

    var categories: [String] {
        var seen = Set<String>()
        return items.map(\.category).filter { seen.insert($0).inserted }
    }
}

struct RestaurantItem: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let nameZh: String?
    let category: String
    let serving: String?
    let servingGrams: Double?
    let calories: Double
    let fat: Double?
    let saturatedFat: Double?
    let transFat: Double?
    let cholesterol: Double?
    let sodium: Double?
    let carbs: Double?
    let fiber: Double?
    let sugars: Double?
    let addedSugars: Double?
    let protein: Double?
    /// 官网图片地址（只在运行时加载并缓存在本机，不打包进 App）
    let imageURL: String?

    var displayName: String { nameZh.map { "\(name)（\($0)）" } ?? name }

    /// 每份的营养
    var nutrition: Nutrition {
        Nutrition(calories: calories, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
    }

    /// 1 份的克数：官方给出时用官方值；没有时用 100 g 作为"1 份"的计算基准（不影响热量与营养素）
    var gramsPerServing: Double { servingGrams.flatMap { $0 > 0 ? $0 : nil } ?? 100 }

    var per100: Per100 {
        let k = 100 / gramsPerServing
        return Per100(kcal: calories * k, protein: (protein ?? 0) * k, carbs: (carbs ?? 0) * k, fat: (fat ?? 0) * k)
    }

    var extras: NutrientExtras {
        let k = 100 / gramsPerServing
        func v(_ x: Double?) -> Double { x.map { $0 * k } ?? -1 }
        return NutrientExtras(sugar: v(sugars), sodiumMg: v(sodium), saturatedFat: v(saturatedFat), transFat: v(transFat),
                              cholesterolMg: v(cholesterol), fiber: v(fiber), addedSugar: v(addedSugars))
    }

    func ingredient(restaurant: RestaurantMenu, servings: Double) -> Ingredient {
        Ingredient(name: "\(restaurant.name) \(name)", variant: "", amount: servings, unit: "份",
                   unitGrams: gramsPerServing, per100: per100, source: .database,
                   extras: Micros.partial([(.sugar, extras.sugar), (.sodium, extras.sodiumMg),
                                           (.saturatedFat, extras.saturatedFat), (.cholesterol, extras.cholesterolMg),
                                           (.fiber, extras.fiber)]))
    }
}

enum RestaurantMenus {
    /// 内置的餐厅数据文件（Data/Restaurants/*.json）
    static let fileNames = ["mcdonalds", "popeyes", "fiveguys", "canes"]

    static let all: [RestaurantMenu] = fileNames.compactMap { load($0) }

    static func load(_ name: String, bundle: Bundle = .main) -> RestaurantMenu? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RestaurantMenu.self, from: data)
    }

    static func search(_ q: String, in menu: RestaurantMenu) -> [RestaurantItem] {
        let t = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return menu.items }
        return menu.items.filter {
            $0.name.lowercased().contains(t) || ($0.nameZh?.contains(t) ?? false) || $0.category.lowercased().contains(t)
        }
    }
}
