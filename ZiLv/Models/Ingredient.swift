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
    /// 数量单位是克 / 毫升时，单位菜单里另外提供的份量单位（自建食物的"1 瓶""1 个"，1 个 = unitGrams 克）
    var altUnit: String? = nil
    /// 自建食物的全部常用单位 / 份量单位（1 个 = 50 g、1 勺 = 15 g…），单位菜单里都列出；旧记录没有（nil），沿用 unit / altUnit
    var unitOptions: [FoodUnit]? = nil
    /// 自建食物（复制自内置或手填）的 GI 与来源说明；nil = 没有（内置食物仍查 GI 表）
    var gi: Double? = nil
    var giReference: String? = nil
    /// 成品的配料表原文（记录详情页显示成分健康度）；旧记录没有（nil）
    var ingredientsText: String? = nil
    /// 来自自建食物时那一条的新建时间：详情页据此找到食物库里的那一条（改名后也能找到）；内置 / 旧记录为 nil
    var foodCreatedAt: Date? = nil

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
        if let o = unitOptions?.first(where: { $0.name == u }) { return o.grams }
        return unitGrams
    }
    /// 克 / 毫升这类"连续"单位：数量取整、步进按 5/10
    static func isMetric(_ u: String) -> Bool { u == "g" || u == ml }
    /// ± 一次：度量衡允许小数和细步长（克 / 毫升 100 以下 5 一格、以上 10 一格；盎司、液量盎司、磅 0.5；千克 0.1）；
    /// 计数量词（份、个、杯…和自定义量词）按整份加减，最少到 1（见 FoodMeasure.countUp / countDown）
    static func stepped(_ amount: Double, unit: String, up: Bool) -> Double {
        guard let m = FoodMeasure(unit: unit) else {
            return up ? FoodMeasure.countUp(amount) : FoodMeasure.countDown(amount)
        }
        let delta: Double
        switch m {
        case .gram, .milliliter: delta = amount >= 100 ? 10 : 5
        case .ounce, .fluidOunce, .pound: delta = 0.5
        case .kilogram: delta = 0.1
        }
        return max(0, ((amount + (up ? delta : -delta)) * 100).rounded() / 100)
    }
    /// 体积单位（毫升 / 液量盎司）
    static func isVolume(_ u: String) -> Bool { u == ml || u == "fl oz" }
    var nutrition: Nutrition { per100.nutrition(grams: grams) }
    /// 填了数量（选食物时数量留空，保存前必须填）
    var hasAmount: Bool { amount > 0 && grams > 0 }
    var displayName: String { variant.isEmpty ? name : "\(name)·\(variant)" }
    var amountText: String { FoodMeasure.text(amount, unit) }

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
    /// 每样都填了数量
    var allHaveAmounts: Bool { allSatisfy(\.hasAmount) }
}

/// 一个常用单位：名称 + 1 个单位的克数（液体也存克，编辑时按密度显示毫升）
struct FoodUnit: Codable, Hashable {
    var name: String
    var grams: Double

    static func encode(_ list: [FoodUnit]) -> Data { list.isEmpty ? Data() : ((try? JSONEncoder().encode(list)) ?? Data()) }
    static func decode(_ data: Data) -> [FoodUnit] {
        guard !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([FoodUnit].self, from: data)) ?? []
    }
    /// 去掉空名、克数为 0、和 g / mL 等计量单位重名的，同名只留第一个
    static func cleaned(_ list: [FoodUnit]) -> [FoodUnit] {
        var seen = Set<String>(), out: [FoodUnit] = []
        let reserved: Set<String> = ["g", Ingredient.ml, "fl oz", "oz", "lb", "克", "毫升"]
        for u in list {
            let n = u.name.trimmingCharacters(in: .whitespaces)
            guard !n.isEmpty, u.grams > 0, !reserved.contains(n), seen.insert(n).inserted else { continue }
            out.append(FoodUnit(name: n, grams: u.grams))
        }
        return out
    }
}

/// 自建食物用在哪里：记一餐 / 做菜谱。两种都可以用任何自建食物，只影响默认单位和列表顺序
enum FoodUse { case meal, recipe }

/// 自建食物的种类：食材（按每 100 g / mL 录入，做菜用）或成品（包装食品，按营养成分表录入）
enum FoodKind: String, CaseIterable, Identifiable {
    case ingredient, product
    var id: String { rawValue }
    var title: String { self == .ingredient ? "食材" : "成品" }
    var symbol: String { self == .ingredient ? "carrot" : "shippingbox" }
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
    /// 种类（FoodKind.rawValue）；空 = 旧数据，按来源 / 品牌 / 条码推断
    var kindRaw: String = ""
    /// 成品的营养成分表按"每份"标注（编辑时按每份显示，和包装一致）；存储仍是每 100 g
    var labelPerServing: Bool = false
    /// 食材的常用单位（如 1 个 = 50 g、1 勺 = 15 mL 对应的克数）；空 = 没设。
    /// unit / unitGrams 是成品的每份份量，两者分开保存，切换种类时互不覆盖
    var commonUnit: String = ""
    var commonUnitGrams: Double = 0
    /// 成品也能当食材用（番茄罐头、生抽、豆腐…）：做菜谱时出现在「我的食材」里。食材始终可用；旧数据默认 true，什么都不会消失
    var usableAsIngredient: Bool = true
    /// 非空 = 从内置食物（"名称|状态"）复制出来改过的自定义食材；内置那条原样保留，两条都能选
    var basedOnBuiltInKey: String = ""
    /// 食材的全部常用单位（[FoodUnit] JSON）；空 = 旧数据，读取时由 commonUnit / commonUnitGrams 迁移。
    /// 写入时第一个同步回 commonUnit / commonUnitGrams（兼容旧版本）
    var commonUnitsData: Data = Data()
    /// 成品除每份（unit / unitGrams）之外的其他份量单位（[FoodUnit] JSON）
    var extraServingUnitsData: Data = Data()
    /// 每 100 g 的其他营养素（钾、钙、铁、维生素…，键见 Micro.key）；没有的项不存
    var microsData: Data = Data()
    /// 血糖生成指数；-1 = 没有。giReference：来源（复制内置时为原表名称）
    var giValue: Double = -1
    var giReference: String = ""
    /// 包装上的配料表原文（拍照识别 / 粘贴 / 条码数据库补充）；nil = 没有。分析结果每次现算，不存
    var ingredientsText: String? = nil
    /// 食物图片（长边 400 px 的 HEIC / JPEG，已去掉拍摄位置等元数据）；nil = 没设，显示内置配图或默认图标
    @Attribute(.externalStorage) var photoData: Data? = nil
    /// 扫过 / 查过条码、拍过营养成分表、拍过配料表的时间（表单里对应按钮后面显示绿色对钩）；nil = 没有（旧数据按来源推断）
    var barcodeCheckedAt: Date? = nil
    var labelScannedAt: Date? = nil
    var ingredientsScannedAt: Date? = nil
    /// 查过的那个条码（数字）；nil = 旧数据（按时间 / 来源推断）。条码改了或删了就不算查过
    var barcodeCheckedCode: String? = nil
    /// 来源对比还没解决（数值不同、没逐项选定）：保存下来，下次打开继续显示，直到选定
    var pendingSourcesData: Data? = nil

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
    /// 扫过 / 查过条码：记了时间，或者本来就是扫条码建的
    /// 条码删了或换了号就不算
    var hasBarcodeCheck: Bool {
        let d = barcode.filter(\.isNumber)
        guard !d.isEmpty else { return false }
        if let code = barcodeCheckedCode { return code == d }
        return barcodeCheckedAt != nil || source == .barcode
    }
    /// 拍过营养成分表：记了时间，或者本来就是拍成分表建的（distantPast = 用户删掉了）
    var hasLabelScan: Bool { labelScannedAt.map { $0 != Self.scanRemoved } ?? (source == .label) }
    /// 拍过配料表（旧数据无从判断：配料表可能是粘贴的，不推断）；配料表清空了就不算
    var hasIngredientsScan: Bool {
        ingredientsScannedAt != nil && !(ingredientsText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    /// 扫描记录被用户删掉（不再按来源推断）
    static let scanRemoved = Date.distantPast
    /// 有没解决的来源差异
    var hasPendingSourceConflict: Bool { pendingSourcesData != nil }
    var kind: FoodKind {
        get { FoodKind(rawValue: kindRaw) ?? Self.inferKind(source: source, brand: brand, barcode: barcode) }
        set { kindRaw = newValue.rawValue }
    }
    /// 旧数据没有种类：扫成分表 / 条码来的，或填了品牌 / 条码的算成品，其余算食材
    static func inferKind(source: IngredientSource, brand: String, barcode: String) -> FoodKind {
        if source == .label || source == .barcode { return .product }
        let t = { (s: String) in !s.trimmingCharacters(in: .whitespaces).isEmpty }
        return t(brand) || t(barcode) ? .product : .ingredient
    }
    /// 成品带品牌；食材不显示品牌（从成品改成食材时保留品牌数据，改回来还在）
    var displayName: String { brand.isEmpty || kind == .ingredient ? name : "\(brand) \(name)" }
    /// 液体的有效密度（g/mL）；固体为 nil
    var liquidDensity: Double? { isLiquid ? max(density, 0.01) : nil }
    /// 1 份的毫升数（液体）
    var unitML: Double { unitGrams / max(density, 0.01) }
    /// 列表里的份量说明：1瓶 ≈ 330 mL（或 fl oz，按设置）/ 1根 ≈ 50 g
    var servingText: String { isLiquid ? "1\(unit) ≈ \(VolumeUnit.current.text(unitML))" : "1\(unit) ≈ \(Int(unitGrams)) 克" }

    static func builtInKey(_ name: String, _ variant: String) -> String { "\(name)|\(variant)" }
    /// 基于的内置食物名称
    var basedOnBuiltInName: String? {
        basedOnBuiltInKey.isEmpty ? nil : basedOnBuiltInKey.components(separatedBy: "|").first
    }

    /// 选择列表里，基于内置复制的自定义食材按内置名称分组（放在原条目上方）；placed = 已经放到食物库里的
    static func copiesByBuiltIn(_ foods: [CustomFood], shown: [FoodItem]) -> (byName: [String: [CustomFood]], placed: Set<PersistentIdentifier>) {
        let names = Set(shown.map(\.name))
        var by: [String: [CustomFood]] = [:]
        var placed = Set<PersistentIdentifier>()
        for f in foods {
            guard let n = f.basedOnBuiltInName, names.contains(n) else { continue }
            by[n, default: []].append(f)
            placed.insert(f.persistentModelID)
        }
        return (by, placed)
    }

    /// 能不能出现在做菜谱的食材列表里
    var showsAsIngredient: Bool { kind == .ingredient || usableAsIngredient }

    /// 选择列表的分节。记一餐：「我的成品」在前、「我的食材」在后，各列各的；
    /// 做菜谱：只有「我的食材」= 食材 + 标了"也可作为食材"的成品（同一条记录，带成品标签）
    static func sections(_ foods: [CustomFood], use: FoodUse) -> [(kind: FoodKind, foods: [CustomFood])] {
        let out: [(kind: FoodKind, foods: [CustomFood])]
        switch use {
        case .meal: out = [(.product, foods.filter { $0.kind == .product }), (.ingredient, foods.filter { $0.kind == .ingredient })]
        case .recipe: out = [(.ingredient, foods.filter(\.showsAsIngredient))]
        }
        return out.filter { !$0.foods.isEmpty }
    }

    /// 在某一栏（食材 / 成品）里删除：数据只存一份，同时出现在两栏的「可作食材的成品」只从这一栏移走
    enum Removal: Equatable { case removeIngredientRole, convertToIngredient, delete }
    func removal(from tab: FoodKind) -> Removal {
        guard kind == .product, usableAsIngredient else { return .delete }
        return tab == .ingredient ? .removeIngredientRole : .convertToIngredient
    }
    /// 食材栏删 → 不再作为食材（成品保留）；成品栏删 → 改成食材（食材栏保留）；只在一栏的 → 真正删除
    func remove(from tab: FoodKind, in context: ModelContext) {
        switch removal(from: tab) {
        case .removeIngredientRole: usableAsIngredient = false
        case .convertToIngredient: kind = .ingredient; usableAsIngredient = false
        case .delete: context.delete(self)
        }
    }

    /// 管理食物库每个标签页列出的自己的食物：食材页 = 食材 + 可作食材的成品；成品页 = 全部成品
    static func managed(_ foods: [CustomFood], tab: FoodKind) -> [CustomFood] {
        tab == .ingredient ? foods.filter(\.showsAsIngredient) : foods.filter { $0.kind == .product }
    }

    /// 食材的常用单位（名称、克数）。旧数据没有单独的常用单位：沿用 unit / unitGrams（默认的"份"不算）
    var effectiveCommonUnit: (unit: String, grams: Double)? {
        commonUnits.first.map { ($0.name, $0.grams) }
    }

    /// 食材的全部常用单位（第一个 = 记一餐的默认单位）。旧数据只有一个：commonUnit / commonUnitGrams，
    /// 再早的只有 unit / unitGrams（默认的"份"不算）
    var commonUnits: [FoodUnit] {
        get {
            let list = FoodUnit.decode(commonUnitsData)
            if !list.isEmpty { return list }
            if !commonUnit.isEmpty, commonUnitGrams > 0 { return [FoodUnit(name: commonUnit, grams: commonUnitGrams)] }
            if kindRaw.isEmpty, unit != "份", !unit.isEmpty, unitGrams > 0 { return [FoodUnit(name: unit, grams: unitGrams)] }
            return []
        }
        set {
            let list = FoodUnit.cleaned(newValue)
            commonUnitsData = FoodUnit.encode(list)
            commonUnit = list.first?.name ?? ""
            commonUnitGrams = list.first?.grams ?? 0
        }
    }

    /// 成品的份量单位：每份（unit / unitGrams，营养成分表的"每份"）在前，其余在后
    var servingUnits: [FoodUnit] {
        get { FoodUnit.cleaned([FoodUnit(name: unit.isEmpty ? "份" : unit, grams: max(unitGrams, 1))] + FoodUnit.decode(extraServingUnitsData)) }
        set {
            let list = FoodUnit.cleaned(newValue)
            if let first = list.first { unit = first.name; unitGrams = first.grams }
            extraServingUnitsData = FoodUnit.encode(Array(list.dropFirst()).filter { $0.name != unit })
        }
    }

    /// 按种类的全部单位：成品 = 份量单位，食材 = 常用单位
    var unitOptions: [FoodUnit] { kind == .product ? servingUnits : commonUnits }

    /// 钾、钙、铁、维生素等（每 100 g），只含有数据的项
    var moreMicros: [Micro: Double] {
        get {
            guard !microsData.isEmpty, let d = try? JSONDecoder().decode([String: Double].self, from: microsData) else { return [:] }
            var out: [Micro: Double] = [:]
            for m in Micro.allCases { if let v = d[m.key], v >= 0 { out[m] = v } }
            return out
        }
        set {
            var d: [String: Double] = [:]
            for (m, v) in newValue where v >= 0 && !Micro.dedicatedOnCustomFood.contains(m) { d[m.key] = v }
            microsData = d.isEmpty ? Data() : ((try? JSONEncoder().encode(d)) ?? Data())
        }
    }

    /// 全部营养素（每 100 g，顺序见 Micro）：五项有单独的字段，其余在 moreMicros
    var allMicros: [Double?] {
        var pairs: [(Micro, Double?)] = [(.sugar, sugar), (.sodium, sodiumMg), (.saturatedFat, saturatedFat),
                                         (.cholesterol, cholesterolMg), (.fiber, fiber)]
        for (m, v) in moreMicros where !Micro.dedicatedOnCustomFood.contains(m) { pairs.append((m, v)) }
        return Micros.partial(pairs)
    }

    var glycemic: GlycemicIndex.Value? {
        giValue >= 0 ? GlycemicIndex.Value(gi: giValue, reference: giReference.isEmpty ? "自定义" : giReference) : nil
    }

    /// 按使用场景给出默认单位（数量留空，由用户填）：
    /// 记一餐的成品 → 每份（1 瓶 / 1 份）；记一餐的食材 → 常用单位，没有就按克（液体毫升）；
    /// 菜谱里用（不论食材还是成品）→ 克（液体毫升）。份量 / 常用单位仍在单位菜单里可选
    func ingredient(for use: FoodUse) -> Ingredient {
        let options = unitOptions
        let serving = options.first
        var i = ingredient(amount: 0)
        i.unitOptions = options.isEmpty ? nil : options
        let metric = isLiquid ? Ingredient.ml : "g"
        if let serving {
            i.unitGrams = serving.grams
            i.unit = use == .meal ? serving.name : metric
            i.altUnit = use == .meal ? nil : serving.name
        } else {
            i.unit = metric
            i.unitGrams = 100
        }
        return i
    }

    func ingredient(amount: Double = 1) -> Ingredient {
        Ingredient(name: displayName, variant: variant, amount: amount, unit: unit, unitGrams: unitGrams,
                   per100: per100, source: source, extras: allMicros, density: liquidDensity,
                   gi: glycemic?.gi, giReference: glycemic?.reference,
                   ingredientsText: kind == .product ? ingredientsText : nil, foodCreatedAt: createdAt)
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
