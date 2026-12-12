import Foundation
import SwiftData

enum IngredientSource: String, Codable {
    case database, custom, photoAI, label, barcode
}

/// 规则化的食材条目：食材 + 状态 + 数量 + 单位
struct Ingredient: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// 状态，如"水煮"、"去皮·熟"；空字符串表示无区分
    var variant: String
    var amount: Double
    /// "g"、"mL"（液体）或份量单位（颗、个、碗…）
    var unit: String
    /// 1 个单位对应的可食部克数
    var unitGrams: Double
    var per100: Per100
    var source: IngredientSource
    /// 每 100 g 的其他营养素（顺序见 Micro）；内置食物为空（查表），自建食物 / 快餐记录已知的几项
    var extras: [Double?]? = nil
    /// 液体的密度（g/mL）；nil = 固体。液体按毫升录入/显示，内部仍换算成克计算营养。
    /// 可选字段：旧数据里没有这个键，解码为 nil（固体），不影响已有记录
    var density: Double? = nil

    /// 毫升单位
    static let ml = "mL"
    /// 1 美制液量盎司的毫升数
    static let flOzML = 29.5735

    var isLiquid: Bool { density != nil }
    /// 液体的毫升数（固体为 nil）
    var milliliters: Double? { density.map { grams / max($0, 0.01) } }

    var grams: Double { amount * gramsPerUnit(unit) }

    /// 公制克和美制单位的换算
    static let usUnits: [String: Double] = ["oz": 28.3495, "lb": 453.592]

    func gramsPerUnit(_ u: String) -> Double {
        if u == "g" { return 1 }
        // 毫升 / 液量盎司按密度换算成克；固体没有密度时按水（1 g/mL）近似
        if u == Ingredient.ml { return density ?? 1 }
        if u == "fl oz" { return Ingredient.flOzML * (density ?? 1) }
        if let us = Ingredient.usUnits[u] { return us }
        return unitGrams
    }
    /// 克 / 毫升这类"连续"单位：数量取整、步进按 5/10
    static func isMetric(_ u: String) -> Bool { u == "g" || u == ml }
    /// 体积单位（毫升 / 液量盎司）
    static func isVolume(_ u: String) -> Bool { u == ml || u == "fl oz" }
    var nutrition: Nutrition { per100.nutrition(grams: grams) }
    var displayName: String { variant.isEmpty ? name : "\(name)·\(variant)" }
    var amountText: String { "\(amount.cleanString) \(unit)" }

    /// 换单位时保持克数不变
    mutating func switchUnit(to newUnit: String) {
        guard newUnit != unit else { return }
        let g = grams
        unit = newUnit
        let per = gramsPerUnit(newUnit)
        amount = Ingredient.isMetric(newUnit) ? (g / max(per, 0.01)).rounded() : ((g / max(per, 0.1)) * 10).rounded() / 10
    }

    /// 按比例缩放（吃了一锅中的一部分）
    func scaled(_ k: Double) -> Ingredient {
        var c = self
        c.amount = (amount * k * 10).rounded() / 10
        return c
    }

    static func encode(_ list: [Ingredient]) -> Data { (try? JSONEncoder().encode(list)) ?? Data() }
    static func decode(_ data: Data?) -> [Ingredient] {
        guard let data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([Ingredient].self, from: data)) ?? []
    }
}

extension Array where Element == Ingredient {
    var totalNutrition: Nutrition { reduce(Nutrition()) { $0 + $1.nutrition } }
    var totalGrams: Double { reduce(0) { $0 + $1.grams } }
}

/// 用户自建食物：成品（扫营养成分表/条码）或库里没有的食材
@Model
final class CustomFood {
    var name: String
    var variant: String
    var brand: String
    var barcode: String
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    /// 每 100 g 的钠（毫克）与糖（克），成分表提供时记录；-1 表示未知
    var sodiumMg: Double
    var sugar: Double
    var unit: String
    var unitGrams: Double
    var sourceRaw: String
    var createdAt: Date
    /// 每 100 g 的其他营养素（美国 Nutrition Facts 常见项），-1 表示未知
    var saturatedFat: Double = -1
    var transFat: Double = -1
    var cholesterolMg: Double = -1
    var fiber: Double = -1
    var addedSugar: Double = -1
    /// 液体（饮料、奶、油、酱油…）：份量和营养按毫升录入/显示；营养仍存每 100 g，unitGrams 仍是克
    var isLiquid: Bool = false
    /// 液体密度（g/mL），默认按水 1.0
    var density: Double = 1

    init(name: String, variant: String = "", brand: String = "", barcode: String = "",
         per100: Per100, sodiumMg: Double = -1, sugar: Double = -1,
         unit: String = "份", unitGrams: Double = 100, source: IngredientSource = .custom) {
        self.name = name
        self.variant = variant
        self.brand = brand
        self.barcode = barcode
        self.kcal = per100.kcal
        self.protein = per100.protein
        self.carbs = per100.carbs
        self.fat = per100.fat
        self.sodiumMg = sodiumMg
        self.sugar = sugar
        self.unit = unit
        self.unitGrams = unitGrams
        self.sourceRaw = source.rawValue
        self.createdAt = .now
    }

    var per100: Per100 { Per100(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
    var extras: NutrientExtras {
        NutrientExtras(sugar: sugar, sodiumMg: sodiumMg, saturatedFat: saturatedFat, transFat: transFat,
                       cholesterolMg: cholesterolMg, fiber: fiber, addedSugar: addedSugar)
    }
    var source: IngredientSource { IngredientSource(rawValue: sourceRaw) ?? .custom }
    var displayName: String { brand.isEmpty ? name : "\(brand) \(name)" }
    /// 液体的有效密度（g/mL）；固体为 nil
    var liquidDensity: Double? { isLiquid ? max(density, 0.01) : nil }
    /// 1 份的毫升数（液体）
    var unitML: Double { unitGrams / max(density, 0.01) }
    /// 列表里的份量说明：1瓶 ≈ 330 mL（或 fl oz，按设置）/ 1根 ≈ 50 g
    var servingText: String { isLiquid ? "1\(unit) ≈ \(VolumeUnit.current.text(unitML))" : "1\(unit) ≈ \(Int(unitGrams)) g" }

    func ingredient(amount: Double = 1) -> Ingredient {
        Ingredient(name: displayName, variant: variant, amount: amount, unit: unit, unitGrams: unitGrams,
                   per100: per100, source: source,
                   extras: Micros.partial([(.sugar, sugar), (.sodium, sodiumMg), (.saturatedFat, saturatedFat),
                                           (.cholesterol, cholesterolMg), (.fiber, fiber)]),
                   density: liquidDensity)
    }
}

/// 自定义菜谱：保存的是"最近一次"的食材组合，下次做饭时自动带出
@Model
final class Recipe {
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var ingredientsData: Data
    var servings: Double
    @Relationship(deleteRule: .cascade, inverse: \RecipeBatch.recipe)
    var batches: [RecipeBatch] = []

    init(name: String, ingredients: [Ingredient], servings: Double) {
        self.name = name
        self.createdAt = .now
        self.updatedAt = .now
        self.ingredientsData = Ingredient.encode(ingredients)
        self.servings = servings
    }

    var ingredients: [Ingredient] {
        get { Ingredient.decode(ingredientsData) }
        set { ingredientsData = Ingredient.encode(newValue) }
    }
    var sortedBatches: [RecipeBatch] { batches.sorted { $0.cookedAt > $1.cookedAt } }
    /// 最近（7 天内）做的、还没吃完的那一锅：点这道菜时默认接着吃它
    func openBatch(now: Date = .now) -> RecipeBatch? {
        guard let b = sortedBatches.first, b.isOpen, now.timeIntervalSince(b.cookedAt) < 7 * 86_400 else { return nil }
        return b
    }
}

/// 一次实际做饭（一锅）。同一锅可以分多顿吃完，每顿对应一条 FoodEntry。
/// 1.1 起整锅按克计：servings 存整锅熟重（克），每顿 FoodEntry.portion 存吃了多少克。
/// 旧数据（按份）在启动时由 migrateToGrams 一次性换算（gramsMode 标记是否已换算）
@Model
final class RecipeBatch {
    var cookedAt: Date
    var ingredientsData: Data
    /// 整锅重量（克）。旧版本里是份数
    var servings: Double
    /// 熟重（整锅称重，克），0 表示没称（按生食材合计估算）
    var cookedWeight: Double
    /// servings / portion 已经是克
    var gramsMode: Bool = false
    /// 点过"剩下的全吃了"（或吃到没剩）：这一锅结束，下次点这道菜就新做一锅
    var finished: Bool = false
    var recipe: Recipe?
    @Relationship(deleteRule: .nullify, inverse: \FoodEntry.batch)
    var entries: [FoodEntry] = []

    /// cookedWeight：称了的熟重，0 = 没称（整锅重量按生食材合计）
    init(ingredients: [Ingredient], cookedWeight: Double = 0, cookedAt: Date = .now) {
        self.cookedAt = cookedAt
        self.ingredientsData = Ingredient.encode(ingredients)
        self.cookedWeight = cookedWeight
        self.servings = cookedWeight > 0 ? cookedWeight : max(ingredients.totalGrams, 1)
        self.gramsMode = true
    }

    var ingredients: [Ingredient] {
        get { Ingredient.decode(ingredientsData) }
        set { ingredientsData = Ingredient.encode(newValue) }
    }
    var total: Nutrition { ingredients.totalNutrition }
    /// 整锅重量（克）
    var weight: Double { max(servings, 1) }
    /// 称过熟重
    var isWeighed: Bool { cookedWeight > 0 }
    var per100g: Nutrition { total.scaled(100 / weight) }
    var gramsEaten: Double { entries.reduce(0) { $0 + $1.portion } }
    var gramsLeft: Double { max(0, weight - gramsEaten) }
    /// 还有剩、没标记吃完
    var isOpen: Bool { !finished && gramsLeft >= 1 }

    /// 修改整锅重量（称了熟重 / 改了食材）后，按新重量重算从这锅记下的每一顿（吃的克数不变）
    func setWeight(cooked: Double) {
        cookedWeight = cooked
        servings = cooked > 0 ? cooked : max(ingredients.totalGrams, 1)
        let k = 1 / weight
        for e in entries {
            e.ingredients = ingredients.map { $0.scaled(e.portion * k) }
            e.grams = e.portion
        }
    }

    /// 旧数据按份 → 按克：份数 × (整锅重量 ÷ 总份数)；热量不变
    @MainActor
    static func migrateToGrams(_ context: ModelContext) {
        guard let all = try? context.fetch(FetchDescriptor<RecipeBatch>(predicate: #Predicate { !$0.gramsMode })),
              !all.isEmpty else { return }
        for b in all {
            let w = b.cookedWeight > 0 ? b.cookedWeight : max(b.ingredients.totalGrams, 1)
            let perPortion = w / max(b.servings, 0.5)
            for e in b.entries {
                e.portion *= perPortion
                e.grams = e.portion
                e.note = ""
            }
            b.servings = w
            b.gramsMode = true
        }
        try? context.save()
    }
}

/// 三大营养素之外的营养素（每 100 g），-1 表示未知
struct NutrientExtras: Equatable {
    var sugar: Double = -1
    var sodiumMg: Double = -1
    var saturatedFat: Double = -1
    var transFat: Double = -1
    var cholesterolMg: Double = -1
    var fiber: Double = -1
    var addedSugar: Double = -1
}
