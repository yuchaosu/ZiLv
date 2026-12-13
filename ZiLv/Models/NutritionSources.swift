import Foundation

/// 可在多个来源（手填 / 营养成分表 / 条码数据库 / 我已保存的食物）之间对比的营养项
enum NutrientField: String, CaseIterable, Identifiable {
    case kcal, protein, fat, saturatedFat, transFat, cholesterol, carbs, sugar, addedSugar, fiber, sodium
    var id: String { rawValue }

    var title: String {
        switch self {
        case .kcal: return "热量"
        case .protein: return "蛋白质"
        case .fat: return "脂肪"
        case .saturatedFat: return "饱和脂肪"
        case .transFat: return "反式脂肪"
        case .cholesterol: return "胆固醇"
        case .carbs: return "碳水化合物"
        case .sugar: return "糖"
        case .addedSugar: return "添加糖"
        case .fiber: return "膳食纤维"
        case .sodium: return "钠"
        }
    }

    var unit: String {
        switch self {
        case .kcal: return "千卡"
        case .cholesterol, .sodium: return "mg"
        default: return "g"
        }
    }

    var keyPath: WritableKeyPath<LabelEdit, Double?> {
        switch self {
        case .kcal: return \.kcal
        case .protein: return \.protein
        case .fat: return \.fat
        case .saturatedFat: return \.saturatedFat
        case .transFat: return \.transFat
        case .cholesterol: return \.cholesterolMg
        case .carbs: return \.carbs
        case .sugar: return \.sugar
        case .addedSugar: return \.addedSugar
        case .fiber: return \.fiber
        case .sodium: return \.sodiumMg
        }
    }
}

/// 来源差异的判定阈值（集中在这里，方便调整）。只是提示，由用户决定用哪个。
/// 按每 100 g / 100 mL 比较：相差超过较大值的 relative，且超过绝对下限（只吸收标签取整）才算不同
enum SourceTolerance {
    /// 相对差异：1%
    static let relative = 0.01
    /// 绝对下限（每 100 g / mL）：热量 1 千卡，克数项 0.1 g，毫克项 1 mg
    static func floor(_ f: NutrientField) -> Double {
        switch f {
        case .kcal: return 1
        case .cholesterol, .sodium: return 1
        default: return 0.1
        }
    }
}

/// 一个营养数据来源：保留它自己的标注基准（LabelEdit），比较时换算成每 100 g / mL
struct NutritionSource: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var edit: LabelEdit

    /// 每 100 g / mL 的数值；没有的项为 nil
    func per100(_ f: NutrientField) -> Double? { edit.per100Unit(f) }
}

extension LabelEdit {
    /// 标签数值 ÷ 每 100 g（或 mL）的数值：按每份标注时 = 份量 / 100，否则 1（不涉及密度：同按克或同按毫升比较）
    var basisFactor: Double { perServing && servingGrams > 0 ? servingGrams / 100 : 1 }
    func per100Unit(_ f: NutrientField) -> Double? { self[keyPath: f.keyPath].map { $0 / basisFactor } }
    /// 三大营养素和其他各项都没填
    var hasNoNutrition: Bool { NutrientField.allCases.allSatisfy { self[keyPath: $0.keyPath] == nil } }

    /// 条码 / 成分表的识别结果作为对比来源（条码数据库没标识别项时按热量 + 三大营养素都有）
    init(source r: LabelReading) {
        var r = r
        if r.found.isEmpty { r.found = ["energy", "protein", "fat", "carbs"] }
        self.init(r)
    }
}

enum SourceCompare {
    /// 两个数（每 100 g / mL）是否有差异
    static func differs(_ a: Double, _ b: Double, _ f: NutrientField) -> Bool {
        let d = abs(a - b)
        return d > SourceTolerance.floor(f) && d > SourceTolerance.relative * max(abs(a), abs(b))
    }

    struct Row: Identifiable, Equatable {
        let field: NutrientField
        /// 当前表单里的值（每 100 g / mL）
        let current: Double?
        /// 各来源的值，顺序同 sources
        let values: [Double?]
        /// 来源之间数值不同（当前值只用来标出选了哪个，不参与判断：选完这一行不会消失）
        let differs: Bool
        var id: String { field.rawValue }
    }

    /// 对比表：每项一行；没有任何数据的项不列
    static func rows(current: LabelEdit, sources: [NutritionSource]) -> [Row] {
        NutrientField.allCases.compactMap { f in
            let cur = current.per100Unit(f)
            let vals = sources.map { $0.per100(f) }
            guard cur != nil || vals.contains(where: { $0 != nil }) else { return nil }
            let all = vals.compactMap { $0 }
            var diff = false
            for i in all.indices { for j in all.indices where j > i && differs(all[i], all[j], f) { diff = true } }
            return Row(field: f, current: cur, values: vals, differs: diff)
        }
    }

    static func hasDifferences(current: LabelEdit, sources: [NutritionSource]) -> Bool {
        rows(current: current, sources: sources).contains { $0.differs }
    }

    /// 并入一个新来源：只补表单里空着的项，已有的（用户填的）不动。
    /// 表单完全没有营养数据时，按这个来源的标注基准（每份 / 每 100、份量、形态）整份带入。
    /// 名称、品牌、条码同样只补空的
    static func merge(_ s: NutritionSource, into e: inout LabelEdit) {
        let t = { (x: String) in x.trimmingCharacters(in: .whitespaces).isEmpty }
        if t(e.name) { e.name = s.edit.name }
        if t(e.brand) { e.brand = s.edit.brand }
        if t(e.barcode) { e.barcode = s.edit.barcode }
        // 配料表：包装上拍的优先；空着时才用其他来源（条码数据库）补上
        if t(e.ingredientsText) { e.ingredientsText = s.edit.ingredientsText }
        if e.hasNoNutrition {
            e.perServing = s.edit.perServing
            if e.servingGrams <= 0 { e.servingGrams = s.edit.servingGrams }
            e.liquid = s.edit.liquid
        } else if e.servingGrams <= 0, s.edit.servingGrams > 0, !e.perServing {
            e.servingGrams = s.edit.servingGrams
        }
        for f in NutrientField.allCases where e[keyPath: f.keyPath] == nil {
            if let v = s.per100(f) { e[keyPath: f.keyPath] = v * e.basisFactor }
        }
        // 维生素、矿物质同样只补空的
        for (m, v) in s.edit.moreMicros where e.moreMicros[m] == nil {
            e.moreMicros[m] = v / s.edit.basisFactor * e.basisFactor
        }
    }

    /// 加入一个来源：第一次对比时，表单里已有的数值（手填 / 原来保存的）先存成一个来源，之后不会被覆盖丢失；
    /// 同名来源（重拍、重查）替换旧的；再按 merge 只补空项
    static func add(_ s: NutritionSource, to sources: inout [NutritionSource], edit e: inout LabelEdit, ownName: String) {
        if sources.isEmpty, !e.hasNoNutrition { sources.append(NutritionSource(name: ownName, edit: e)) }
        sources.removeAll { $0.name == s.name }
        sources.append(s)
        merge(s, into: &e)
    }

    /// 选用某个来源的值（换算到表单的标注基准）
    static func pick(_ f: NutrientField, per100 v: Double, into e: inout LabelEdit) {
        e[keyPath: f.keyPath] = v * e.basisFactor
    }
}

extension CustomFood {
    /// 按条码找我自己存过的食物（先于联网查询）；excluding：正在编辑的那条
    static func matching(barcode: String, in foods: [CustomFood], excluding: CustomFood? = nil) -> CustomFood? {
        let digits = barcode.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return foods.first { $0.barcode == digits && $0 !== excluding }
    }
}
