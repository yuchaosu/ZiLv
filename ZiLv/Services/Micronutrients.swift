import Foundation

/// 三大营养素之外的营养素（膳食纤维、钠、维生素、矿物质…）
enum Micro: Int, CaseIterable, Identifiable {
    case fiber, sugar, saturatedFat, cholesterol, sodium, potassium, calcium, iron, magnesium, zinc,
         vitaminA, vitaminC, vitaminD, vitaminE, vitaminB12, folate

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fiber: return "膳食纤维"
        case .sugar: return "糖"
        case .saturatedFat: return "饱和脂肪"
        case .cholesterol: return "胆固醇"
        case .sodium: return "钠"
        case .potassium: return "钾"
        case .calcium: return "钙"
        case .iron: return "铁"
        case .magnesium: return "镁"
        case .zinc: return "锌"
        case .vitaminA: return "维生素 A"
        case .vitaminC: return "维生素 C"
        case .vitaminD: return "维生素 D"
        case .vitaminE: return "维生素 E"
        case .vitaminB12: return "维生素 B12"
        case .folate: return "叶酸"
        }
    }

    var unit: String {
        switch self {
        case .fiber, .sugar, .saturatedFat: return "g"
        case .vitaminA, .vitaminD, .vitaminB12, .folate: return "μg"
        default: return "mg"
        }
    }

    /// 上限型（越少越好），其余是推荐摄入量（达到即可）
    var isLimit: Bool { [.sugar, .saturatedFat, .cholesterol, .sodium].contains(self) }

    func format(_ v: Double) -> String {
        let a = abs(v)
        if a >= 100 { return String(format: "%.0f", v) }
        if a >= 10 { return String(format: "%.0f", v) }
        return String(format: "%.1f", v)
    }

    /// 存储用的稳定键（自建食物的 microsData）
    var key: String { String(describing: self) }
    /// 自建食物上有单独字段的几项（其余存在 microsData）
    static let dedicatedOnCustomFood: Set<Micro> = [.fiber, .sugar, .saturatedFat, .cholesterol, .sodium]
    /// 自建食物表单「更多营养素」里另外列出的项（维生素、矿物质）
    static let additional: [Micro] = allCases.filter { !dedicatedOnCustomFood.contains($0) }

    /// 首页 / 饮食页优先显示的几项
    static let highlights: [Micro] = [.fiber, .sodium, .calcium, .iron, .potassium, .vitaminC]
}

/// 一组营养素数值；nil 表示没有数据（不是 0）
struct Micros: Equatable {
    var values: [Double?] = Array(repeating: nil, count: Micro.allCases.count)
    /// 有多少克的食物缺少营养素数据（用于提示「部分食材缺少数据」）
    var unknownGrams: Double = 0

    init() {}
    init(per100 list: [Double]) {
        values = Micro.allCases.map { $0.rawValue < list.count ? list[$0.rawValue] : nil }
    }
    init(per100 list: [Double?]) {
        values = Micro.allCases.map { $0.rawValue < list.count ? list[$0.rawValue] : nil }
    }

    /// 自建食物 / 快餐数据：只有部分营养素
    static func partial(_ pairs: [(Micro, Double?)]) -> [Double?] {
        var v = [Double?](repeating: nil, count: Micro.allCases.count)
        for (m, x) in pairs { if let x, x >= 0 { v[m.rawValue] = x } }
        return v
    }

    subscript(_ m: Micro) -> Double? {
        get { values[m.rawValue] }
        set { values[m.rawValue] = newValue }
    }

    var isEmpty: Bool { values.allSatisfy { $0 == nil } }

    func scaled(_ k: Double) -> Micros {
        var c = self
        c.values = values.map { $0.map { $0 * k } }
        c.unknownGrams = unknownGrams * k
        return c
    }

    static func + (l: Micros, r: Micros) -> Micros {
        var out = Micros()
        for i in out.values.indices {
            switch (l.values[i], r.values[i]) {
            case let (a?, b?): out.values[i] = a + b
            case let (a?, nil): out.values[i] = a
            case let (nil, b?): out.values[i] = b
            default: out.values[i] = nil
            }
        }
        out.unknownGrams = l.unknownGrams + r.unknownGrams
        return out
    }
}

extension Ingredient {
    /// 每 100 g 的营养素：内置食物查 USDA 生成的表；自建食物 / 成分表 / 快餐用记录下来的数值
    var micros100: Micros? {
        if let extras, extras.contains(where: { $0 != nil }) { return Micros(per100: extras) }
        guard source == .database else { return nil }
        if let row = MicronutrientTable.per100["\(name)|\(variant)"] { return Micros(per100: row) }
        return nil
    }

    var micros: Micros {
        guard let m = micros100 else {
            var u = Micros(); u.unknownGrams = grams; return u
        }
        // 自建食物的数值不全（只有成分表上的几项）：其余仍是 nil
        return m.scaled(grams / 100)
    }
}

extension Array where Element == Ingredient {
    var totalMicros: Micros { reduce(Micros()) { $0 + $1.micros } }
}

extension FoodEntry {
    /// 用于营养素 / GI 的食材：有明细用明细；旧记录名称是内置食物（如「鸡蛋·水煮」）时按克数补一条
    var analysisIngredients: [Ingredient] {
        let list = ingredients
        if !list.isEmpty { return list }
        let parts = name.split(separator: "·", maxSplits: 1).map(String.init)
        guard source == .database, grams > 0, let food = FoodDatabase.named(parts[0]) else { return [] }
        let v = parts.count > 1 ? (food.variant(parts[1]) ?? food.defaultVariant) : food.defaultVariant
        return [food.ingredient(variant: v, amount: grams, inGrams: true)]
    }

    /// 这条记录的营养素（手动输入等没有数据时为空，并计入缺少数据的克数）
    var micros: Micros {
        let list = analysisIngredients
        guard !list.isEmpty else { var u = Micros(); u.unknownGrams = grams; return u }
        return list.totalMicros
    }
}

/// 每日参考摄入量（成年人；中国居民膳食营养素参考摄入量 2023 / 美国 DRI）
enum MicroReference {
    struct Target { let value: Double; let isLimit: Bool }

    static func targets(sex: Sex, age: Int, kcal: Double, standard: NutritionStandard = .current) -> [Micro: Target] {
        let male = sex == .male
        let china = standard == .china
        var t: [Micro: Target] = [:]
        func rec(_ m: Micro, _ v: Double) { t[m] = Target(value: v, isLimit: false) }
        func lim(_ m: Micro, _ v: Double) { t[m] = Target(value: v, isLimit: true) }
        // 膳食纤维：中国 25–30 g；美国 14 g / 1000 千卡
        rec(.fiber, china ? 25 : max(21, (kcal * 14 / 1000).rounded()))
        // 糖：添加糖 < 10% 能量（两国一致；此处是总糖的粗略上限）
        lim(.sugar, (kcal * 0.10 / 4).rounded())
        lim(.saturatedFat, (kcal * 0.10 / 9).rounded())
        lim(.cholesterol, 300)
        lim(.sodium, china ? 2000 : 2300)
        rec(.potassium, china ? 2000 : (male ? 3400 : 2600))
        rec(.calcium, china ? 800 : ((!male && age > 50) || age > 70 ? 1200 : 1000))
        rec(.iron, china ? (male ? 12 : (age > 50 ? 10 : 18)) : (male || age > 50 ? 8 : 18))
        rec(.magnesium, china ? 330 : (male ? (age > 30 ? 420 : 400) : (age > 30 ? 320 : 310)))
        rec(.zinc, china ? (male ? 12 : 8.5) : (male ? 11 : 8))
        rec(.vitaminA, china ? (male ? 770 : 660) : (male ? 900 : 700))
        rec(.vitaminC, china ? 100 : (male ? 90 : 75))
        rec(.vitaminD, china ? (age >= 65 ? 15 : 10) : (age > 70 ? 20 : 15))
        rec(.vitaminE, china ? 14 : 15)
        rec(.vitaminB12, 2.4)
        rec(.folate, 400)
        return t
    }

    static func targets(for profile: UserProfile) -> [Micro: Target] {
        targets(sex: profile.sex, age: profile.age, kcal: CalorieCalculator.targets(for: profile).calories)
    }
}
