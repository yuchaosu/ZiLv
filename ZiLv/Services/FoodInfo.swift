import Foundation
import SwiftData

// MARK: - 食物详情（只读）：内置食物、自建食物、快餐店菜品

/// 「食物详情」显示的是食物库里的哪一条
enum FoodInfoTarget: Identifiable {
    /// 内置食物（打开时显示的状态）
    case builtIn(FoodItem, variant: String)
    /// 自建的食材 / 成品
    case custom(CustomFood)
    /// 快餐店菜品（官方数据）
    case restaurant(RestaurantMenu, RestaurantItem)
    /// 自制菜谱（按最近一锅 / 当前用量）
    case recipe(Recipe)

    var id: String {
        switch self {
        case .builtIn(let f, let v): return "b:\(f.name)|\(v)"
        case .custom(let c): return "c:\(c.createdAt.timeIntervalSinceReferenceDate)|\(c.displayName)|\(c.variant)"
        case .restaurant(let r, let i): return "r:\(r.id)|\(i.name)"
        case .recipe(let r): return "p:\(r.createdAt.timeIntervalSinceReferenceDate)|\(r.name)"
        }
    }
}

enum FoodInfoResolver {
    /// 记录 / 菜谱 / 识别结果里的一样食材对应食物库里的哪一条。
    /// 自建食物先按新建时间（改名后也能找到），再按名称 + 状态、名称；内置按名称（状态没了用默认状态）；
    /// 快餐按「餐厅名 菜品名」。拍照识别没对上库、自建食物已删除 → nil（详情页只显示记录里的数据，没有 ⓘ）
    static func resolve(_ i: Ingredient, customFoods: [CustomFood]) -> FoodInfoTarget? {
        switch i.source {
        case .photoAI:
            return nil
        case .database:
            if let f = FoodDatabase.named(i.name) {
                return .builtIn(f, variant: f.variant(i.variant)?.label ?? f.defaultVariant.label)
            }
            if let (r, item) = restaurantItem(named: i.name) { return .restaurant(r, item) }
            return custom(i, customFoods)
        case .custom, .label, .barcode:
            return custom(i, customFoods)
        }
    }

    private static func custom(_ i: Ingredient, _ foods: [CustomFood]) -> FoodInfoTarget? {
        if let t = i.foodCreatedAt,
           let c = foods.first(where: { abs($0.createdAt.timeIntervalSince(t)) < 0.001 }) { return .custom(c) }
        if let c = foods.first(where: { $0.displayName == i.name && $0.variant == i.variant })
            ?? foods.first(where: { $0.displayName == i.name })
            ?? foods.first(where: { $0.name == i.name && $0.variant == i.variant }) {
            return .custom(c)
        }
        return nil
    }

    /// 快餐记录的名称是「餐厅名 菜品名」（见 RestaurantItem.ingredient）
    static func restaurantItem(named name: String, menus: [RestaurantMenu] = RestaurantMenus.all) -> (RestaurantMenu, RestaurantItem)? {
        for r in menus where name.hasPrefix(r.name + " ") {
            let rest = String(name.dropFirst(r.name.count + 1))
            if let item = r.items.first(where: { $0.name == rest }) { return (r, item) }
        }
        return nil
    }

    /// 一条饮食记录里的每样食物和它在食物库里的条目（手动输入没有明细：空）
    static func rows(for entry: FoodEntry, customFoods: [CustomFood]) -> [(ingredient: Ingredient, target: FoodInfoTarget?)] {
        entry.analysisIngredients.map { ($0, resolve($0, customFoods: customFoods)) }
    }
}

// MARK: - 管理食物库的「菜谱」

enum RecipeLibrary {
    /// 每 100 g 的热量：最近一锅称了熟重按熟重，否则按食材生重合计
    static func kcalPer100(_ r: Recipe) -> Double {
        let list = r.ingredients
        let cooked = r.sortedBatches.first.flatMap { $0.isWeighed ? $0.cookedWeight : nil }
        let w = cooked ?? list.totalGrams
        return w > 0 ? list.totalNutrition.calories * 100 / w : 0
    }

    /// 「常用」：每条来自这道菜的饮食记录算一次（一锅的按菜谱，旧记录按菜名）
    static func ranked(_ entries: [(name: String?, date: Date)]) -> [String] {
        FrequentRanking.ranked(entries.compactMap { e in e.name.map { (keys: Set([$0]), date: e.date) } })
    }

    @MainActor
    static func ranked(context: ModelContext, scanLimit: Int = FrequentFoods.scanLimit) -> [String] {
        var d = FetchDescriptor<FoodEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = scanLimit
        let entries = (try? context.fetch(d)) ?? []
        return ranked(entries.map { e in
            (e.batch?.recipe?.name ?? (e.source == .recipe ? e.name : nil), e.date)
        })
    }

    /// 排名 → 还在的菜谱，前 limit 个
    static func resolve(_ names: [String], recipes: [Recipe], limit: Int = FrequentRanking.limit) -> [Recipe] {
        Array(names.compactMap { n in recipes.first { $0.name == n } }.prefix(limit))
    }

    /// 搜索：菜名，也按食材名
    static func search(_ query: String, recipes: [Recipe]) -> SmartResult<Recipe> {
        FoodSearch.run(query, index: FuzzyIndex(recipes, synonyms: FoodSynonyms.expansions) { r in
            [.name(r.name)] + r.ingredients.map { .alias($0.name) }
        }, facts: FoodFacts.recipe, embedText: \.name)
    }

    /// 删除菜谱：做过的每一锅一起删；从这些锅记下的饮食记录保留（营养是记录时存下的），只是不再关联那一锅
    @MainActor
    static func delete(_ r: Recipe, context: ModelContext) {
        guard !TutorialCenter.isActive else { return }
        for b in r.batches { for e in b.entries { e.batch = nil } }
        context.delete(r)
        try? context.save()
    }
}

/// 列表行上 ⓘ 和整行是两个动作：点 ⓘ 只打开详情，不触发整行的「选中 / 编辑」
enum FoodRowTap {
    case row, info

    static func dispatch(_ tap: FoodRowTap, primary: () -> Void, info: () -> Void) {
        switch tap {
        case .row: primary()
        case .info: info()
        }
    }
}

/// 食物详情页显示的内容（只读，从食物库里的那一条现算）
struct FoodInfo {
    enum Origin: Equatable { case builtIn, custom, restaurant, recipe }

    var name: String
    /// 品牌 / 餐厅、状态等补充说明
    var subtitle: String?
    var origin: Origin
    var kind: FoodKind
    /// 成品也能当食材用
    var usableAsIngredient: Bool
    var per100: Per100
    var liquidDensity: Double?
    /// 份量单位（1 个 = 50 g…）
    var units: [FoodUnit]
    /// 每 100 g 的营养素
    var micros: Micros
    /// GI / 血糖负荷按这些食材算（单样食物 = 1 个单位；菜谱 = 全部食材）
    var glycemic: [Ingredient]
    var analysis: FoodAnalysisInput
    var ingredientsText: String?
    var barcode: String?
    var sources: [String]
    /// 内置食物的全部状态
    var variants: [String] = []
    /// 菜谱的食材（当前用量）
    var recipeIngredients: [Ingredient] = []

    var tags: [String] {
        if origin == .recipe { return ["自制菜谱"] }
        var t = [origin == .builtIn ? "内置" : origin == .restaurant ? "快餐" : "自定义", kind.title]
        if kind == .product && usableAsIngredient && origin == .custom { t.append("可作食材") }
        if liquidDensity != nil { t.append("液体") }
        return t
    }

    /// 分析卡片的标题：有配料表的成品叫「成分健康度」
    var analysisTitle: String { analysis.ingredientsText != nil ? "成分健康度" : "营养分析" }

    static func make(_ target: FoodInfoTarget) -> FoodInfo {
        switch target {
        case .builtIn(let f, let label): return builtIn(f, variant: label)
        case .custom(let c): return custom(c)
        case .restaurant(let r, let item): return restaurant(r, item)
        case .recipe(let r): return recipe(r)
        }
    }

    static func recipe(_ r: Recipe) -> FoodInfo {
        let list = r.ingredients
        let latest = r.sortedBatches.first
        let cooked = latest.flatMap { $0.isWeighed ? $0.cookedWeight : nil }
        let weight = cooked ?? max(list.totalGrams, 1)
        let n = list.totalNutrition.scaled(100 / weight)
        let analysis = FoodAnalysisInput.dish(name: r.name, ingredients: list, cookedWeight: cooked)
            ?? FoodAnalysisInput(name: r.name, nutrition: HealthNutrition(fat: nil, saturatedFat: nil, sugar: nil, sodiumMg: nil),
                                 micros: Micros(), ingredientsText: nil, note: "还没有食材，无法分析。")
        var sources = ["按菜谱食材（\(list.count) 样，共 \(Int(list.totalGrams.rounded())) g）相加；食材的营养来自食物库"]
        if let latest { sources.append("最近一锅：\(latest.cookedAt.formatted(.dateTime.month().day().locale(.zhCN)))" + (cooked != nil ? "，熟重 \(Int(weight.rounded())) g" : "，没称熟重")) }
        return FoodInfo(name: r.name, subtitle: list.map(\.displayName).joined(separator: "、"), origin: .recipe, kind: .product,
                        usableAsIngredient: false,
                        per100: Per100(kcal: n.calories, protein: n.protein, carbs: n.carbs, fat: n.fat),
                        liquidDensity: nil, units: [], micros: list.isEmpty ? Micros() : list.totalMicros.scaled(100 / weight),
                        glycemic: list, analysis: analysis, ingredientsText: nil, barcode: nil, sources: sources,
                        recipeIngredients: list)
    }

    static func builtIn(_ f: FoodItem, variant label: String) -> FoodInfo {
        let v = f.variant(label) ?? f.defaultVariant
        let one = f.ingredient(variant: v, amount: 1)
        let grams100 = f.ingredient(variant: v, amount: 100, inGrams: true)
        let unit = f.unit(for: v)
        return FoodInfo(name: f.name, subtitle: v.label.isEmpty ? nil : v.label, origin: .builtIn, kind: .ingredient,
                        usableAsIngredient: true, per100: v.per100, liquidDensity: f.density,
                        units: unit == "g" ? [] : [FoodUnit(name: unit, grams: f.unitGrams(for: v))],
                        micros: grams100.micros100 ?? Micros(), glycemic: [one],
                        analysis: FoodAnalysisInput.of(one), ingredientsText: nil, barcode: nil,
                        sources: f.isFromCFCT
                            ? ["营养：中国食物成分表（食物编码 \(v.code ?? "")），每 100 g 可食部", "表中没有的营养素不显示（不按 0 计）"]
                            : ["营养：《中国食物成分表标准版（第 6 版）》、USDA FoodData Central",
                               "熟食按烹调失水推算，菜肴按常见家庭做法估算"],
                        variants: f.variants.map(\.label))
    }

    static func custom(_ c: CustomFood) -> FoodInfo {
        let one = c.ingredient(amount: 1)
        var sources: [String] = []
        switch c.source {
        case .label: sources.append("拍营养成分表录入")
        case .barcode: sources.append("扫条码（Open Food Facts）")
        case .photoAI: sources.append("拍照识别")
        case .database, .custom: sources.append(c.basedOnBuiltInName.map { "复制自内置食物「\($0)」后修改" } ?? "自己填写")
        }
        if c.ingredientsText?.isEmpty == false { sources.append("配料表：包装原文") }
        sources.append("新建于 \(c.createdAt.formatted(.dateTime.year().month().day().locale(.zhCN)))")
        return FoodInfo(name: c.displayName, subtitle: c.kind == .ingredient && !c.variant.isEmpty ? c.variant : nil,
                        origin: .custom, kind: c.kind, usableAsIngredient: c.showsAsIngredient, per100: c.per100,
                        liquidDensity: c.liquidDensity, units: c.unitOptions,
                        micros: Micros(per100: c.allMicros), glycemic: [one],
                        analysis: FoodAnalysisInput.of(one, serving: c.kind == .product && c.unitGrams > 0 && !["g", "mL", "克", "毫升"].contains(c.unit) ? c.unitGrams : nil),
                        ingredientsText: c.kind == .product && c.ingredientsText?.isEmpty == false ? c.ingredientsText : nil,
                        barcode: c.barcode.isEmpty ? nil : c.barcode, sources: sources)
    }

    static func restaurant(_ r: RestaurantMenu, _ item: RestaurantItem) -> FoodInfo {
        let one = item.ingredient(restaurant: r, servings: 1)
        return FoodInfo(name: item.displayName, subtitle: "\(r.name) \(r.nameZh) · \(item.category)", origin: .restaurant,
                        kind: .product, usableAsIngredient: false, per100: item.per100, liquidDensity: nil,
                        units: [FoodUnit(name: "份", grams: item.gramsPerServing)],
                        micros: one.micros100 ?? Micros(), glycemic: [one],
                        analysis: FoodAnalysisInput.of(one, serving: item.gramsPerServing), ingredientsText: nil, barcode: nil,
                        sources: ["官方营养数据：\(r.source)（\(r.retrieved) 获取）"]
                            + (item.servingGrams == nil ? ["官方没有给每份克数：按 1 份 = 100 g 计算每 100 g"] : []))
    }
}

// MARK: - 一条饮食记录的营养分析

extension FoodAnalysisInput {
    /// 有可判断的数据（热量或脂肪）
    var hasData: Bool { nutrition.kcal != nil || nutrition.fat != nil }

    /// 缺了哪些判断要用的营养素（饱和脂肪、糖、钠）：卡片照常显示能判断的，并注明这几项没有判断
    var missingDataNote: String? {
        var missing: [String] = []
        if nutrition.saturatedFat == nil { missing.append("饱和脂肪") }
        if nutrition.sugar == nil { missing.append("糖") }
        if nutrition.sodiumMg == nil { missing.append("钠") }
        guard !missing.isEmpty else { return nil }
        return "没有\(missing.joined(separator: "、"))的数据，这几项没有判断。"
    }

    /// 一顿饭（拍照识别的结果、不是来自一锅的菜）：按这一顿的食材合计折算每 100 g，每份 = 这一顿
    static func meal(name: String, ingredients list: [Ingredient]) -> FoodAnalysisInput? {
        let g = list.totalGrams
        guard var out = dish(name: name, ingredients: list, cookedWeight: nil, serving: g) else { return nil }
        var note = "按这一顿的食材合计 \(Int(g.rounded())) g 折算每 100 g；每份按这一顿 \(Int(g.rounded())) g。"
        let unknown = list.totalMicros.unknownGrams
        if unknown > 0.5 { note += "部分食材缺少营养素数据（约 \(Int(unknown.rounded())) g），糖、钠等可能偏低。" }
        out.note = note
        return out
    }

    /// 一条饮食记录的营养分析输入：
    /// 菜（一锅）按整锅折算每 100 g、每份 = 这一顿吃的克数；其他的菜按这一顿的食材合计；
    /// 成品按那样食物（配料表：记录里带的，旧记录按同名的我的成品）；手动输入按记下的重量和三大营养素。
    /// 没有重量的手动记录无法按每 100 g 判断 → nil
    static func entry(_ e: FoodEntry, customFoods: [CustomFood] = []) -> FoodAnalysisInput? {
        if let b = e.batch {
            return dish(name: e.name, ingredients: b.ingredients, cookedWeight: b.isWeighed ? b.cookedWeight : nil,
                        serving: e.portion > 0 ? e.portion : e.grams)
        }
        let list = e.analysisIngredients
        if e.detailKind == .dish, !list.isEmpty { return meal(name: e.name, ingredients: list) }
        if let i = list.first {
            var input = of(i)
            if input.ingredientsText == nil,
               let text = customFoods.first(where: { $0.kind == .product && $0.displayName == i.name })?.ingredientsText,
               !text.isEmpty {
                input.ingredientsText = text
            }
            return input
        }
        guard e.grams > 0 else { return nil }
        let k = 100 / e.grams
        let n = HealthNutrition(per100g: e.fat * k, extras: NutrientExtras(), liquidDensity: nil,
                                kcal: e.calories * k, protein: e.protein * k, servingGrams: e.grams)
        return FoodAnalysisInput(name: e.name, nutrition: n, micros: Micros(), ingredientsText: nil,
                                 note: "手动输入：按记下的 \(Int(e.grams.rounded())) g 和三大营养素折算每 100 g。")
    }
}
