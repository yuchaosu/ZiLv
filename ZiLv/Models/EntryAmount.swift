import Foundation

/// 饮食记录详情页的类型：成品（单样食物 / 包装食品 / 快餐 / 手动输入，没有自己的食材表）或菜（由食材组成）
enum EntryDetailKind: Equatable {
    case product, dish
}

/// 一条饮食记录"吃了多少"的计量方式
enum EntryAmountMode: String, CaseIterable, Identifiable {
    case servings, grams, milliliters
    var id: String { rawValue }
    var title: String {
        switch self {
        case .servings: return "份数"
        case .grams: return FoodMeasure.gram.title
        case .milliliters: return FoodMeasure.milliliter.title
        }
    }
}

extension FoodEntry {
    /// 自制菜谱（一锅）、菜谱来源或多样食材组成的 → 菜；其余（单样食物、成品、手动）→ 成品
    var detailKind: EntryDetailKind {
        if batch != nil || source == .recipe { return .dish }
        return ingredients.count > 1 ? .dish : .product
    }

    /// 成品：唯一的那样食物（手动输入 / 旧记录没有明细时为 nil）
    private var single: Ingredient? {
        let list = ingredients
        return list.count == 1 ? list[0] : nil
    }

    /// 可选的份量单位（份数模式下用）。
    /// 成品：营养成分表的每份 / 常用单位 / 内置食物的单位；菜：1 份 = 记录时的份量；手动输入：1 份 = 记下的那一份
    var servingUnits: [FoodUnit] {
        switch detailKind {
        case .dish:
            let g = servingGrams > 0 ? servingGrams : grams
            return g > 0 ? [FoodUnit(name: "份", grams: g)] : []
        case .product:
            guard let i = single else { return [FoodUnit(name: "份", grams: grams / (servingCount > 0 ? servingCount : 1))] }
            var names: [String] = []
            func add(_ n: String?) {
                guard let n, !n.isEmpty, !Ingredient.isMetric(n), !Ingredient.isVolume(n),
                      Ingredient.usUnits[n] == nil, !names.contains(n) else { return }
                names.append(n)
            }
            add(i.unit)
            for o in i.unitOptions ?? [] { add(o.name) }
            add(i.altUnit)
            if i.source == .database, let food = FoodDatabase.named(i.name) {
                add(food.unit(for: food.variant(i.variant) ?? food.defaultVariant))
            }
            return names.map { FoodUnit(name: $0, grams: i.gramsPerUnit($0)) }.filter { $0.grams > 0 }
        }
    }

    /// 能用的计量方式：缺换算数据的不提供（不编数字）
    var availableAmountModes: [EntryAmountMode] {
        var out: [EntryAmountMode] = []
        if !servingUnits.isEmpty { out.append(.servings) }
        switch detailKind {
        case .dish:
            // 菜没有密度数据：毫升按 1 g ≈ 1 mL（与食材换算的约定一致）
            if grams > 0 { out += [.grams, .milliliters] }
        case .product:
            if let i = single {
                out.append(.grams)
                if i.isLiquid { out.append(.milliliters) }
            } else if grams > 0 {
                out.append(.grams)
            }
        }
        return out
    }

    /// 当前计量方式：保存过的优先；没保存过（旧记录）按记录的单位推断
    var amountMode: EntryAmountMode {
        get {
            let modes = availableAmountModes
            if let m = EntryAmountMode(rawValue: amountModeRaw), modes.contains(m) { return m }
            let guess: EntryAmountMode
            switch detailKind {
            case .dish: guess = .grams
            case .product:
                if let i = single {
                    guess = Ingredient.isVolume(i.unit) && i.isLiquid ? .milliliters
                        : (Ingredient.isMetric(i.unit) || Ingredient.usUnits[i.unit] != nil ? .grams : .servings)
                } else {
                    guess = .servings
                }
            }
            return modes.contains(guess) ? guess : (modes.first ?? .grams)
        }
        set { amountModeRaw = newValue.rawValue }
    }

    /// 份数模式下用的单位：成品记录的单位在列表里就用它，否则用第一个
    var currentServingUnit: FoodUnit? {
        let units = servingUnits
        if let i = single, let u = units.first(where: { $0.name == i.unit }) { return u }
        return units.first
    }

    /// 液体的密度（g/mL）：成品用食物自己的；菜按 1 g ≈ 1 mL
    var amountDensity: Double {
        if detailKind == .product, let d = single?.density { return max(d, 0.01) }
        return 1
    }

    /// 自制菜谱一锅里最多能吃的克数（这顿原来的 + 锅里还剩的）；其余没有上限
    var maxGrams: Double? {
        guard let b = batch else { return nil }
        return max(portion + b.gramsLeft, 1)
    }

    /// 按某种计量方式表示的当前份量
    func amount(in mode: EntryAmountMode, unit: FoodUnit? = nil) -> Double {
        switch mode {
        case .grams: return grams
        case .milliliters: return grams / amountDensity
        case .servings:
            if detailKind == .product, single == nil { return servingCount > 0 ? servingCount : 1 }
            guard let u = unit ?? currentServingUnit, u.grams > 0 else { return 0 }
            return grams / u.grams
        }
    }

    /// 改份量：按新份量换算热量和营养素（≤ 0 的不处理）
    func setAmount(_ value: Double, in mode: EntryAmountMode, unit: FoodUnit? = nil) {
        guard value > 0 else { return }
        // 手动输入（没有食材明细）：按份数 / 克数比例缩放
        if detailKind == .product, single == nil {
            let count = servingCount > 0 ? servingCount : 1
            let k: Double
            switch mode {
            case .servings: k = value / count
            case .grams, .milliliters:
                guard grams > 0 else { return }
                k = value * (mode == .milliliters ? amountDensity : 1) / grams
            }
            grams *= k; calories *= k; protein *= k; carbs *= k; fat *= k
            servingCount = count * k
            return
        }
        var g: Double
        switch mode {
        case .grams: g = value
        case .milliliters: g = value * amountDensity
        case .servings:
            guard let u = unit ?? currentServingUnit else { return }
            g = value * u.grams
        }
        if let limit = maxGrams { g = min(g, limit) }
        switch detailKind {
        case .product:
            guard var i = single else { return }
            switch mode {
            case .grams: i.unit = "g"
            case .milliliters: i.unit = Ingredient.ml
            case .servings: i.unit = (unit ?? currentServingUnit)?.name ?? i.unit
            }
            i.amount = g / max(i.gramsPerUnit(i.unit), 0.0001)
            ingredients = [i]
        case .dish:
            // 1 份 = 第一次改份量前的份量
            if servingGrams <= 0 { servingGrams = grams }
            if let b = batch {
                portion = g
                ingredients = b.ingredients.map { $0.scaled(g / b.weight) }
                grams = g
            } else {
                let list = ingredients
                if !list.isEmpty, grams > 0 {
                    let k = g / grams
                    ingredients = list.map { var x = $0; x.amount *= k; return x }
                } else if grams > 0 {
                    let k = g / grams
                    calories *= k; protein *= k; carbs *= k; fat *= k
                }
                grams = g
            }
        }
        amountMode = mode
    }
}
