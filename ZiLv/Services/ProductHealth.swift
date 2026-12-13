import Foundation

// 成品「成分健康度」：配料表（AdditiveCatalog / IngredientParser）+ 每 100 g 营养的交通灯，纯规则、可解释。
//
// 交通灯阈值：英国 FSA / DHSC 2016《Guide to creating a front of pack (FoP) nutrition label》每 100 g（饮料每 100 mL）：
//   食品  脂肪 ≤3 / >17.5 g；饱和脂肪 ≤1.5 / >5 g；糖 ≤5 / >22.5 g；盐 ≤0.3 / >1.5 g
//   饮料  脂肪 ≤1.5 / >8.75 g；饱和脂肪 ≤0.75 / >2.5 g；糖 ≤2.5 / >11.25 g；盐 ≤0.3 / >0.75 g
//   盐 = 钠 × 2.5。
//   每份规则（同一指南）：知道份量时，食品每份 >100 g → 每份超过参考摄入量 RI 的 30%（脂肪 21 g、饱和脂肪 6 g、糖 27 g、盐 1.8 g）为红；
//   饮料每份 >150 mL → 每份超过 RI 的 15%（脂肪 10.5 g、饱和脂肪 3 g、糖 13.5 g、盐 0.9 g）为红。RI：脂肪 70、饱和脂肪 20、糖 90、盐 6 g。
// 超加工估计：参考 NOVA 分类（Monteiro et al., 2019）——含修饰性添加剂（甜味剂、色素、香精、增味剂、乳化增稠剂）
//   或工业配料（氢化油、果葡糖浆、麦芽糊精、分离蛋白等）即估为第 4 类；只是估计，不是官方分类。
// 添加糖：WHO 2015 游离糖指南；反式脂肪：WHO 2018 REPLACE 行动；非糖甜味剂：WHO 2023 指南。

/// 判断用的营养数据（每 100 g；饮料 perML = true 时每 100 mL）；nil = 不知道
struct HealthNutrition: Hashable {
    var perML = false
    var fat: Double?
    var saturatedFat: Double?
    var sugar: Double?
    var sodiumMg: Double?
    var transFat: Double?
    var kcal: Double?
    var protein: Double?
    var fiber: Double?
    var addedSugar: Double?
    /// 每份份量（与基准同单位：克或毫升）；nil = 不知道（FDA 按每 100 估算）
    var serving: Double?
    /// 液体密度（g/mL）；营养评分对汤、食用油按每 100 g 计算时换回
    var density: Double = 1

    init(perML: Bool = false, fat: Double?, saturatedFat: Double?, sugar: Double?, sodiumMg: Double?, transFat: Double? = nil,
         kcal: Double? = nil, protein: Double? = nil, fiber: Double? = nil, addedSugar: Double? = nil, serving: Double? = nil) {
        self.perML = perML
        self.fat = fat; self.saturatedFat = saturatedFat; self.sugar = sugar; self.sodiumMg = sodiumMg; self.transFat = transFat
        self.kcal = kcal; self.protein = protein; self.fiber = fiber; self.addedSugar = addedSugar
        self.serving = serving.flatMap { $0 > 0 ? $0 : nil }
    }

    /// 由每 100 g 的数值（-1 = 未知）构造；液体按密度换成每 100 mL。servingGrams：每份克数（液体换成毫升）
    init(per100g fat: Double, extras e: NutrientExtras, liquidDensity: Double?,
         kcal: Double? = nil, protein: Double? = nil, servingGrams: Double? = nil) {
        let k = liquidDensity ?? 1
        func v(_ x: Double) -> Double? { x < 0 ? nil : x * k }
        self.init(perML: liquidDensity != nil, fat: v(fat), saturatedFat: v(e.saturatedFat), sugar: v(e.sugar),
                  sodiumMg: v(e.sodiumMg), transFat: v(e.transFat), kcal: kcal.flatMap(v), protein: protein.flatMap(v),
                  fiber: v(e.fiber), addedSugar: v(e.addedSugar), serving: servingGrams.map { $0 / k })
        density = k
    }

    /// 每 100 g（mL）的能量（kJ）
    var kJ: Double? { kcal.map { $0 * 4.184 } }
}

enum TrafficLevel: Int, Comparable {
    case low, medium, high
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    var title: String { ["低", "中", "高"][rawValue] }
}

/// 一项交通灯
struct NutrientLight: Identifiable, Equatable {
    let nutrient: String
    let value: Double
    let unit: String
    let level: TrafficLevel
    let low: Double
    let high: Double
    /// 占每日参考量的说明（“每日参考值 12%”）；FSA 交通灯只在按每份判红时有
    var caption: String? = nil
    /// FSA 每份规则判的红灯（每 100 g / mL 不算高，每份超过参考摄入量的 30% / 15%）
    var byPortion = false
    var id: String { nutrient }
    var valueText: String { unit == "g" ? String(format: "%.1f g", value) : "\(Int(value.rounded())) \(unit)" }
}

enum HealthGrade: Int {
    case good, fair, caution
    var title: String { ["较好", "一般", "注意"][rawValue] }
}

struct HealthReason: Identifiable, Hashable {
    enum Severity: Int, Comparable {
        case positive, info, minor, major
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    let id: String
    let title: String
    /// 点开后的 1–2 句解释
    let detail: String
    let severity: Severity
}

/// 识别到的一种添加剂
struct FoundAdditive: Identifiable, Hashable {
    /// 词典里的条目；nil = 词典里没有（只知道它在“食品添加剂（…）”里，或只有类别）
    let entry: AdditiveEntry?
    /// 配料表上的写法
    let printed: String
    let category: AdditiveCategory
    var id: String { entry?.id ?? "?" + printed }
    var name: String { entry?.name ?? printed }
    /// 按哪个标准显示监管状态
    var standard: HealthStandard = .eu
    /// 生成词典里的对应条目（英文名、INS / E 编号、三地许可状态）；见 AdditiveDatabase
    var info: AdditiveRecord? = nil
    var tier: AdditiveTier { regional?.tier ?? entry?.tier ?? .permitted }
    var note: String {
        if let r = regional { return r.note }
        if let n = entry?.note { return n }
        switch standard {
        case .china: return "词典里没有这一项；中国许可的添加剂按规定范围和限量使用。"
        case .fda: return "词典里没有这一项；美国许可的食品添加剂或公认安全物质按规定使用。"
        case .eu: return "词典里没有这一项；欧盟许可的添加剂（E 编号）按规定范围和限量使用。"
        }
    }
    /// 该标准下与默认说明不同的监管状态（生成词典里的条目按三地许可状态给出）
    var regional: RegionalNote? {
        if let e = entry, e.id.hasPrefix("db:") { return info?.regionalNote(standard) }
        return entry.flatMap { AdditiveCatalog.regional[$0.id]?[standard] }
    }
}

struct ProductHealthReport {
    var standard: HealthStandard = .eu
    var list = ParsedIngredientList()
    var hasIngredients = false
    var additives: [FoundAdditive] = []
    /// 配料提示 → 对应的配料名
    var flags: [IngredientFlag: [String]] = [:]
    var allergens: [Allergen] = []
    var lights: [NutrientLight] = []
    /// NOVA 风格的加工程度估计（1–4）；没有配料表为 nil
    var nova: Int?
    var reasons: [HealthReason] = []
    var grade: HealthGrade?
    /// 欧盟标准下的营养评分（Nutri-Score）估算；数据不够或其他标准为 nil
    var nutriScore: NutriScore?
    /// 认不出来的配料（既不是添加剂，也归不到常见配料类别）
    var unrecognized: [String] = []
    /// 交通灯的基准：“每 100 g”“每份 30 g”
    var lightsBasis = ""
    /// 营养评分用的类别；nutriCategoryInferred = 按名称 / 配料判断出来的（false 且没有用户选择 = 默认）
    var nutriCategory: NutriCategory = .general
    var nutriCategorySource: NutriCategorySource = .fallback
    /// 维生素、矿物质达到“来源 / 富含”的项（按所选标准的标签参考值）
    var microHighlights: [MicroHighlight] = []

    /// 汇总卡片上的分类计数（代糖 2、防腐剂 1…），按类别固定顺序
    var counts: [(group: String, count: Int)] {
        var order: [String] = [], d: [String: Int] = [:]
        for c in AdditiveCategory.allCases where !order.contains(c.summaryGroup) { order.append(c.summaryGroup) }
        for a in additives { d[a.category.summaryGroup, default: 0] += 1 }
        return order.compactMap { g in d[g].map { (g, $0) } }
    }

    var sweeteners: [FoundAdditive] { additives.filter { $0.category == .sweetener || $0.category == .sugarAlcohol } }
    var isEmpty: Bool { !hasIngredients && lights.isEmpty }
}

/// 营养评分类别从哪来
enum NutriCategorySource: Equatable {
    /// 用户在卡片里选的
    case user
    /// 按名称 / 配料判断
    case inferred
    /// 判断不出，按一般食品（液体按饮料）
    case fallback
}

/// 一项维生素 / 矿物质达到“来源 / 富含”
struct MicroHighlight: Identifiable, Equatable {
    let micro: Micro
    /// 占参考值的比例
    let share: Double
    /// 达到“富含 / 高”
    let high: Bool
    var id: Int { micro.rawValue }
}

enum ProductHealth {
    // MARK: 交通灯（三种标准）

    /// 各标准的营养高低。欧盟：FSA 每 100 g / mL；中国：GB 28050 声称条件 + 每日参考量 20%；FDA：每份 %DV
    static func lights(_ n: HealthNutrition, standard: HealthStandard = .eu) -> [NutrientLight] {
        switch standard {
        case .eu: return fsaLights(n)
        case .china: return chinaLights(n)
        case .fda: return fdaLights(n)
        }
    }

    /// 判断基准的文字
    static func basis(_ n: HealthNutrition?, standard: HealthStandard) -> String {
        if standard == .eu, let n, fsaPortionShare(n) != nil, let s = n.serving {
            return "每 100 \(n.perML ? "mL" : "g")（每份 \(s.cleanString) \(n.perML ? "mL" : "g")）"
        }
        let u = n?.perML == true ? "mL" : "g"
        if standard == .fda, let s = n?.serving { return "每份 \(s.cleanString) \(u)" }
        return "每 100 \(u)"
    }

    /// FSA 参考摄入量 RI（成人）：脂肪 70、饱和脂肪 20、糖 90、盐 6 g
    static let fsaRI: [String: Double] = ["脂肪": 70, "饱和脂肪": 20, "糖": 90, "盐": 6]

    /// 每份规则的份量门槛与比例：食品 >100 g → 30% RI；饮料 >150 mL → 15% RI。份量不到门槛返回 nil
    static func fsaPortionShare(_ n: HealthNutrition) -> Double? {
        guard let s = n.serving else { return nil }
        if n.perML { return s > 150 + 1e-9 ? 0.15 : nil }
        return s > 100 + 1e-9 ? 0.3 : nil
    }

    static func fsaLights(_ n: HealthNutrition) -> [NutrientLight] {
        let food: [(String, Double?, Double, Double, String)] = [
            ("脂肪", n.fat, n.perML ? 1.5 : 3, n.perML ? 8.75 : 17.5, "g"),
            ("饱和脂肪", n.saturatedFat, n.perML ? 0.75 : 1.5, n.perML ? 2.5 : 5, "g"),
            ("糖", n.sugar, n.perML ? 2.5 : 5, n.perML ? 11.25 : 22.5, "g"),
            ("盐", n.sodiumMg.map { $0 * 2.5 / 1000 }, 0.3, n.perML ? 0.75 : 1.5, "g"),
        ]
        let share = fsaPortionShare(n)
        return food.compactMap { name, v, low, high, unit in
            guard let v, v >= 0 else { return nil }
            var l = NutrientLight(nutrient: name, value: v, unit: unit, level: level(v, low: low, high: high), low: low, high: high)
            // 大份量：每份超过参考摄入量的 30%（饮料 15%）也判红
            if l.level != .high, let share, let s = n.serving, let ri = fsaRI[name], v * s / 100 > ri * share + 1e-9 {
                l = NutrientLight(nutrient: name, value: v, unit: unit, level: .high, low: low, high: high,
                                  caption: "每份 \(String(format: "%.1f", v * s / 100)) g", byPortion: true)
            }
            return l
        }
    }

    /// 中国：低 = GB 28050 “低”声称条件（饱和脂肪另需供能 ≤10%）；高 = 每 100 g（mL）≥ 每日参考量的 20%
    static func chinaLights(_ n: HealthNutrition) -> [NutrientLight] {
        let liquid = n.perML, share = HealthReference.chinaHighShare
        typealias R = HealthReference
        let rows: [(String, Double?, Double, Double, String, String)] = [
            ("脂肪", n.fat, liquid ? 1.5 : 3, R.chinaFat, "g", "参考值"),
            ("饱和脂肪", n.saturatedFat, liquid ? 0.75 : 1.5, R.chinaSatFat, "g", "参考值"),
            ("糖", n.sugar, 5, R.chinaSugar, "g", "日上限"),
            ("钠", n.sodiumMg, 120, R.chinaSodiumMg, "mg", "参考值"),
        ]
        return rows.compactMap { name, v, low, ref, unit, refName in
            guard let v, v >= 0 else { return nil }
            let high = ref * share
            var lv: TrafficLevel = v <= low + 1e-9 ? .low : (v >= high - 1e-9 ? .high : .medium)
            // 低饱和脂肪还要求饱和脂肪供能 ≤ 10%（2025 版只看饱和脂肪，不再计入反式脂肪）
            if name == "饱和脂肪", lv == .low, let kcal = n.kcal, kcal > 0, v * 9 / kcal > 0.1 + 1e-9 { lv = .medium }
            return NutrientLight(nutrient: name, value: v, unit: unit, level: lv, low: low, high: high,
                                 caption: "\(refName) \(Int((v / ref * 100).rounded()))%")
        }
    }

    /// FDA：每份（没有份量按每 100）占每日参考值的百分比；≤5% 低、≥20% 高。总糖没有 DV：只有标了添加糖才显示
    static func fdaLights(_ n: HealthNutrition) -> [NutrientLight] {
        typealias R = HealthReference
        let k = (n.serving ?? 100) / 100
        let rows: [(String, Double?, Double, String)] = [
            ("脂肪", n.fat, R.dvFat, "g"),
            ("饱和脂肪", n.saturatedFat, R.dvSatFat, "g"),
            ("添加糖", n.addedSugar, R.dvAddedSugar, "g"),
            ("钠", n.sodiumMg, R.dvSodiumMg, "mg"),
        ]
        return rows.compactMap { name, v100, dv, unit in
            guard let v100, v100 >= 0 else { return nil }
            let v = v100 * k, pct = v / dv
            let lv: TrafficLevel = pct <= R.fdaLow + 1e-9 ? .low : (pct >= R.fdaHigh - 1e-9 ? .high : .medium)
            return NutrientLight(nutrient: name, value: v, unit: unit, level: lv, low: dv * R.fdaLow, high: dv * R.fdaHigh,
                                 caption: "日参考值 \(Int((pct * 100).rounded()))%")
        }
    }

    static func level(_ v: Double, low: Double, high: Double) -> TrafficLevel {
        v <= low ? .low : (v > high ? .high : .medium)
    }

    // MARK: 营养声称（“低 / 无 / 高”）

    /// 中国：GB 28050-2025 附录 C 表 C.1 含量声称（每 100 g / mL）。“无 / 低饱和脂肪”只按饱和脂肪（2011 版的“饱和 + 反式之和”注已删去）。
    /// 2025 版删去了“低蛋白质”（本应用从未提供）；新增的 n-3 多不饱和脂肪酸声称需要 α-亚麻酸 / EPA + DHA 数据，本应用没有这些数据，不判断。
    /// 表 C.2 比较声称（“减少 / 增加”≥25%）要和同类参考食品比较，单个产品无法判断，不做。
    /// 胆固醇、乳糖、“瘦”“脱脂”、维生素 / 矿物质声称不在这里（缺数据或只适用于特定类别）。
    /// 成品营养分析（LabelAnalysisView）和成分健康度卡片都用这一个函数，显示的条件文字见 chinaClaimCondition。
    static func chinaClaims(_ n: HealthNutrition) -> [String] {
        var out: [String] = []
        let l = n.perML, half = l ? 0.5 : 1.0
        if let kJ = n.kJ {
            // 无 / 低能量还要求脂肪供能 ≤ 50%（不知道脂肪时不判断这一条）
            let fatOK = n.fat.map { kJ <= 0 ? $0 <= 0 : $0 * 37 / kJ <= 0.5 + 1e-9 } ?? true
            if fatOK {
                if kJ <= 17 + 1e-9 { out.append("无能量") } else if kJ <= (l ? 80 : 170) + 1e-9 { out.append("低能量") }
            }
        }
        if let f = n.fat { if f <= 0.5 { out.append("无脂") } else if f <= 3 * half { out.append("低脂") } }
        if let sf = n.saturatedFat, n.fat.map({ $0 > 0.5 }) ?? true {
            let energyOK = n.kcal.map { $0 <= 0 || sf * 9 / $0 <= 0.1 + 1e-9 } ?? true
            if sf <= 0.1 { out.append("无饱和脂肪") } else if sf <= 1.5 * half, energyOK { out.append("低饱和脂肪") }
        }
        // 无或不含反式脂肪酸 ≤0.3 g/100 g（mL）
        if let t = n.transFat, t <= 0.3 + 1e-9 { out.append("无反式脂肪酸") }
        if let s = n.sugar { if s <= 0.5 { out.append("无糖") } else if s <= 5 { out.append("低糖") } }
        if let na = n.sodiumMg {
            if na <= 5 { out.append("无钠") } else if na <= 40 { out.append("极低钠") } else if na <= 120 { out.append("低钠") }
        }
        // 蛋白质、膳食纤维也可按每 420 kJ 判断（表 C.1：蛋白质来源 ≥5% NRV = 3 g、高蛋白 ≥10% NRV = 6 g；
        // 膳食纤维来源 ≥1.5 g、高膳食纤维 ≥3 g）。含量和能量都在“0”界限值（0.5 g、17 kJ）以上才按能量折算，免得近乎 0 的数被放大
        func per420(_ v: Double) -> Double {
            guard v > 0.5, let kJ = n.kJ, kJ > 17 else { return 0 }
            return v / kJ * 420
        }
        if let p = n.protein {
            let e = per420(p)
            if p >= 12 * half - 1e-9 || e >= 6 - 1e-9 { out.append("高蛋白") }
            else if p >= 6 * half - 1e-9 || e >= 3 - 1e-9 { out.append("蛋白质来源") }
        }
        if let f = n.fiber {
            let e = per420(f)
            if f >= 6 * half - 1e-9 || e >= 3 - 1e-9 { out.append("高膳食纤维") }
            else if f >= 3 * half - 1e-9 || e >= 1.5 - 1e-9 { out.append("膳食纤维来源") }
        }
        return out
    }

    /// 中国含量声称的条件文字（成品营养分析里跟在声称后面），与 chinaClaims 的判断一致
    static func chinaClaimCondition(_ claim: String, liquid: Bool) -> String {
        let u = liquid ? "100 mL" : "100 g", half = liquid ? 0.5 : 1.0
        func g(_ v: Double) -> String {
            var t = String(format: "%.2f", v)
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
            return "\(t) g/\(u)"
        }
        switch claim {
        case "无能量": return "≤17 kJ/\(u)，脂肪供能 ≤50%"
        case "低能量": return "≤\(liquid ? 80 : 170) kJ/\(u)，脂肪供能 ≤50%"
        case "无脂": return "≤\(g(0.5))"
        case "低脂": return "≤\(g(3 * half))"
        case "无饱和脂肪": return "≤\(g(0.1))"
        case "低饱和脂肪": return "≤\(g(1.5 * half))，供能 ≤10%"
        case "无反式脂肪酸": return "≤\(g(0.3))"
        case "无糖": return "≤\(g(0.5))"
        case "低糖": return "≤\(g(5))"
        case "无钠": return "≤5 mg/\(u)"
        case "极低钠": return "≤40 mg/\(u)"
        case "低钠": return "≤120 mg/\(u)"
        case "高蛋白": return "≥\(g(12 * half)) 或 ≥6 g/420 kJ"
        case "蛋白质来源": return "≥\(g(6 * half)) 或 ≥3 g/420 kJ"
        case "高膳食纤维": return "≥\(g(6 * half)) 或 ≥3 g/420 kJ"
        case "膳食纤维来源": return "≥\(g(3 * half)) 或 ≥1.5 g/420 kJ"
        default: return ""
        }
    }

    /// FDA：21 CFR 101.54 / 60 / 61 / 62，按每份（标签份量近似参考份量）。没有份量返回空
    /// 成品营养分析（LabelAnalysisView）和成分健康度卡片都用这一个函数；条件文字见 fdaClaimCondition
    static func fdaClaims(_ n: HealthNutrition) -> [String] {
        guard let serving = n.serving else { return [] }
        let k = serving / 100
        // 小份量（≤30 g / mL，近似 RACC ≤30 g 或 ≤2 汤匙）：低能量、低脂、低钠、极低钠每 50 g 也要满足
        let small = serving <= 30 + 1e-9
        func per50OK(_ v100: Double?, _ limit: Double) -> Bool { !small || (v100 ?? 0) * 0.5 <= limit + 1e-9 }
        var out: [String] = []
        // 21 CFR 101.60(b)：无能量 <5 kcal/份；低能量 ≤40 kcal/份（小份量每 50 g 也 ≤40）
        if let kcal = n.kcal.map({ $0 * k }) {
            if kcal < 5 { out.append("无能量") } else if kcal <= 40 + 1e-9, per50OK(n.kcal, 40) { out.append("低能量") }
        }
        if let f = n.fat.map({ $0 * k }) {
            if f < 0.5 { out.append("无脂") } else if f <= 3, per50OK(n.fat, 3) { out.append("低脂") }
        }
        if let sf = n.saturatedFat.map({ $0 * k }), n.fat.map({ $0 * k >= 0.5 }) ?? true {
            let trans = n.transFat.map { $0 * k } ?? 0
            let energyOK = n.kcal.map { $0 <= 0 || sf * 9 / ($0 * k) <= 0.15 + 1e-9 } ?? true
            if sf < 0.5 && trans < 0.5 { out.append("无饱和脂肪") } else if sf <= 1, energyOK { out.append("低饱和脂肪") }
        }
        if let na = n.sodiumMg.map({ $0 * k }) {
            if na < 5 { out.append("无钠") }
            else if na <= 35, per50OK(n.sodiumMg, 35) { out.append("极低钠") }
            else if na <= 140, per50OK(n.sodiumMg, 140) { out.append("低钠") }
        }
        if let s = n.sugar.map({ $0 * k }), s < 0.5 { out.append("无糖") }
        // 21 CFR 101.54：“高”≥20% DV、“良好来源”10–19% DV（蛋白质 DV 50 g；未按 PDCAAS 校正）
        if let p = n.protein.map({ $0 * k / HealthReference.dvProtein }) {
            if p >= 0.2 - 1e-9 { out.append("高蛋白") } else if p >= 0.1 - 1e-9 { out.append("蛋白质良好来源") }
        }
        if let f = n.fiber.map({ $0 * k / HealthReference.dvFiber }) {
            if f >= 0.2 - 1e-9 { out.append("高膳食纤维") } else if f >= 0.1 - 1e-9 { out.append("膳食纤维良好来源") }
        }
        return out
    }

    /// FDA 声称的条件文字（每份），与 fdaClaims 的判断一致
    static func fdaClaimCondition(_ claim: String, small: Bool) -> String {
        let s50 = small ? "，每 50 g 也满足" : ""
        switch claim {
        case "无能量": return "<5 kcal/份"
        case "低能量": return "≤40 kcal/份\(s50)"
        case "无脂": return "<0.5 g/份"
        case "低脂": return "≤3 g/份\(s50)"
        case "无饱和脂肪": return "饱和脂肪、反式脂肪都 <0.5 g/份"
        case "低饱和脂肪": return "≤1 g/份，供能 ≤15%"
        case "无钠": return "<5 mg/份"
        case "极低钠": return "≤35 mg/份\(s50)"
        case "低钠": return "≤140 mg/份\(s50)"
        case "无糖": return "<0.5 g/份"
        case "高蛋白": return "≥ 每日参考值 20%（10 g/份）"
        case "蛋白质良好来源": return "≥ 每日参考值 10%（5 g/份）"
        case "高膳食纤维": return "≥ 每日参考值 20%（5.6 g/份）"
        case "膳食纤维良好来源": return "≥ 每日参考值 10%（2.8 g/份）"
        default: return ""
        }
    }

    /// 欧盟：Reg. (EC) 1924/2006 附录营养声称条件（每 100 g；液体每 100 mL）。
    /// 无能量 ≤4 kcal/100 mL（只适用于液体）；低能量 ≤40 kcal/100 g、≤20 kcal/100 mL；
    /// 无脂 ≤0.5 g；低脂 ≤3 g/100 g、≤1.5 g/100 mL；
    /// 无饱和脂肪：饱和 + 反式 ≤0.1 g；低饱和脂肪：饱和 + 反式 ≤1.5 g/100 g、≤0.75 g/100 mL，且供能 ≤10%（不知道反式脂肪按 0）；
    /// 无糖 ≤0.5 g；低糖 ≤5 g/100 g、≤2.5 g/100 mL；无钠 ≤0.005 g、极低钠 ≤0.04 g、低钠 ≤0.12 g 钠（每 100 g 或 mL）；
    /// （无钠条文只写每 100 g，这里液体按每 100 mL 同样判断；非天然矿泉水的饮用水低钠另有 ≤2 mg/100 mL，不判断）
    /// 蛋白质来源：蛋白质供能 ≥12%，高蛋白 ≥20%；膳食纤维来源 ≥3 g/100 g 或 ≥1.5 g/100 kcal，高 ≥6 g/100 g 或 ≥3 g/100 kcal。
    /// 维生素 / 矿物质、“不加糖 / 不加盐”（要知道加工过程）不在这里。
    static func euClaims(_ n: HealthNutrition) -> [String] {
        var out: [String] = []
        let l = n.perML
        if let kcal = n.kcal {
            if l, kcal <= 4 + 1e-9 { out.append("无能量") } else if kcal <= (l ? 20 : 40) + 1e-9 { out.append("低能量") }
        }
        if let f = n.fat { if f <= 0.5 + 1e-9 { out.append("无脂") } else if f <= (l ? 1.5 : 3) + 1e-9 { out.append("低脂") } }
        if let sf = n.saturatedFat {
            let st = sf + max(n.transFat ?? 0, 0)
            let energyOK = n.kcal.map { $0 <= 0 || st * 9 / $0 <= 0.1 + 1e-9 } ?? true
            if st <= 0.1 + 1e-9 { out.append("无饱和脂肪") } else if st <= (l ? 0.75 : 1.5) + 1e-9, energyOK { out.append("低饱和脂肪") }
        }
        if let s = n.sugar { if s <= 0.5 + 1e-9 { out.append("无糖") } else if s <= (l ? 2.5 : 5) + 1e-9 { out.append("低糖") } }
        if let na = n.sodiumMg {
            if na <= 5 + 1e-9 { out.append("无钠") } else if na <= 40 + 1e-9 { out.append("极低钠") } else if na <= 120 + 1e-9 { out.append("低钠") }
        }
        if let p = n.protein, let kcal = n.kcal, kcal > 0 {
            let share = p * 4 / kcal
            if share >= 0.2 - 1e-9 { out.append("高蛋白") } else if share >= 0.12 - 1e-9 { out.append("蛋白质来源") }
        }
        if let f = n.fiber {
            // 纤维条件按每 100 g（液体按密度换回）或每 100 kcal
            let per100g = l ? f / max(n.density, 0.01) : f
            let per100kcal = n.kcal.flatMap { $0 > 0 ? f / $0 * 100 : nil } ?? 0
            if per100g >= 6 - 1e-9 || per100kcal >= 3 - 1e-9 { out.append("高膳食纤维") }
            else if per100g >= 3 - 1e-9 || per100kcal >= 1.5 - 1e-9 { out.append("膳食纤维来源") }
        }
        return out
    }

    /// 欧盟声称的条件文字，与 euClaims 的判断一致
    static func euClaimCondition(_ claim: String, liquid: Bool) -> String {
        let u = liquid ? "100 mL" : "100 g"
        switch claim {
        case "无能量": return "≤4 kcal/100 mL"
        case "低能量": return "≤\(liquid ? 20 : 40) kcal/\(u)"
        case "无脂": return "≤0.5 g/\(u)"
        case "低脂": return "≤\(liquid ? "1.5" : "3") g/\(u)"
        case "无饱和脂肪": return "饱和 + 反式 ≤0.1 g/\(u)"
        case "低饱和脂肪": return "饱和 + 反式 ≤\(liquid ? "0.75" : "1.5") g/\(u)，供能 ≤10%"
        case "无糖": return "≤0.5 g/\(u)"
        case "低糖": return "≤\(liquid ? "2.5" : "5") g/\(u)"
        case "无钠": return "≤5 mg/\(u)"
        case "极低钠": return "≤40 mg/\(u)"
        case "低钠": return "≤120 mg/\(u)"
        case "高蛋白": return "蛋白质供能 ≥20%"
        case "蛋白质来源": return "蛋白质供能 ≥12%"
        case "高膳食纤维": return "≥6 g/100 g 或 ≥3 g/100 kcal"
        case "膳食纤维来源": return "≥3 g/100 g 或 ≥1.5 g/100 kcal"
        default: return ""
        }
    }

    /// 所选标准的营养声称
    static func claims(_ n: HealthNutrition, standard: HealthStandard) -> [String] {
        switch standard {
        case .china: return chinaClaims(n)
        case .fda: return fdaClaims(n)
        case .eu: return euClaims(n)
        }
    }

    /// 声称 + 条件文字（成品营养分析、成分健康度卡片共用）
    static func claimTexts(_ n: HealthNutrition, standard: HealthStandard) -> [String] {
        claims(n, standard: standard).map { c in
            let cond: String
            switch standard {
            case .china: cond = chinaClaimCondition(c, liquid: n.perML)
            case .fda: cond = fdaClaimCondition(c, small: (n.serving ?? 100) <= 30 + 1e-9)
            case .eu: cond = euClaimCondition(c, liquid: n.perML)
            }
            return cond.isEmpty ? c : "\(c)（\(cond)）"
        }
    }

    // MARK: 维生素、矿物质“来源 / 富含”

    /// 中国：GB 28050 附录 C 维生素 / 矿物质“来源 / 含有”≥15% NRV（每 100 g；液体每 100 mL ≥7.5%），“高 / 富含”为其 2 倍；
    /// 欧盟：1924/2006 “source of”= 1169/2011 附录 XIII A 部分第 2 点的显著量（15% RI / 100 g，饮料 7.5% / 100 mL），“high”为其 2 倍；
    /// 美国：21 CFR 101.54 每份“良好来源”10–19% DV、“高”≥20% DV（没有份量按每 100 g / mL）。
    /// 参考值见 MicroLabelReference（叶酸按 μg DFE 直接和欧盟 RI 的叶酸 200 μg 比，是近似）。
    static func microHighlights(_ micros: Micros?, nutrition n: HealthNutrition, standard: HealthStandard) -> [MicroHighlight] {
        guard let micros else { return [] }
        let ref = MicroLabelReference.forStandard(standard)
        let k: Double, source: Double
        switch standard {
        case .fda: k = (n.serving ?? 100) / 100; source = 0.1
        case .china, .eu: k = 1; source = n.perML ? 0.075 : 0.15
        }
        return Micro.additional.compactMap { m in
            guard let v = micros[m], v > 0, let r = ref[m], r > 0 else { return nil }
            let share = v * k / r
            guard share >= source - 1e-9 else { return nil }
            return MicroHighlight(micro: m, share: share, high: share >= source * 2 - 1e-9)
        }
    }

    /// “来源 / 富含”的判断说明（短名）
    static func microHighlightNote(_ standard: HealthStandard, perML: Bool, serving: Double?) -> String {
        switch standard {
        case .china: return "维生素、矿物质：每 \(perML ? "100 mL" : "100 g") 达到营养素参考值的 \(perML ? "7.5" : "15")% 为来源，\(perML ? "15" : "30")% 为富含"
        case .fda: return "维生素、矿物质：\(serving == nil ? "每 100 g（没有份量）" : "每份")达到每日参考值的 10% 为良好来源，20% 为高"
        case .eu: return "维生素、矿物质：每 \(perML ? "100 mL" : "100 g") 达到参考摄入量的 \(perML ? "7.5" : "15")% 为来源，\(perML ? "15" : "30")% 为富含"
        }
    }

    // MARK: 营养评分（Nutri-Score）

    static let waterWords = ["饮用水", "纯净水", "矿泉水", "天然矿泉水", "水", "water", "mineral water", "spring water"]

    // 类别判断用词：只看名称和第一样配料（含量最多），判断不出就按默认并提示可以手选
    static let soupWords = ["汤", "羹", "浓汤", "高汤", "soup", "broth", "bouillon", "potage", "chowder", "bisque"]
    static let oilWords = ["食用植物油", "植物油", "调和油", "橄榄油", "花生油", "菜籽油", "菜油", "大豆油", "玉米油", "葵花籽油", "葵花油",
                           "芝麻油", "香油", "麻油", "茶籽油", "山茶油", "稻米油", "米糠油", "亚麻籽油", "核桃油", "牛油果油", "椰子油", "棕榈油",
                           "猪油", "牛油", "黄油", "人造黄油",
                           "olive oil", "vegetable oil", "sunflower oil", "rapeseed oil", "canola oil", "soybean oil", "corn oil",
                           "peanut oil", "sesame oil", "coconut oil", "avocado oil", "butter", "margarine", "lard", "ghee"]
    static let nutWords = ["花生", "杏仁", "巴旦木", "腰果", "核桃", "榛子", "开心果", "夏威夷果", "澳洲坚果", "碧根果", "山核桃", "松子",
                           "南瓜子", "南瓜籽", "葵花子", "葵花籽", "瓜子", "芝麻", "奇亚籽", "亚麻籽", "混合坚果",
                           "peanuts", "peanut", "almonds", "almond", "cashews", "cashew", "walnuts", "walnut", "hazelnuts", "hazelnut",
                           "pistachios", "pistachio", "macadamia", "pecans", "pecan", "pine nuts", "pumpkin seeds", "sunflower seeds",
                           "sesame seeds", "chia seeds", "flaxseed", "mixed nuts"]
    static let cheeseWords = ["奶酪", "干酪", "芝士", "乳酪", "再制干酪", "马苏里拉", "切达", "cheese", "cheddar", "mozzarella", "parmesan",
                              "gouda", "emmental", "brie", "camembert", "feta", "ricotta", "mascarpone"]
    static let redMeatWords = ["猪肉", "牛肉", "羊肉", "猪后腿肉", "猪前腿肉", "牛腱", "牛腩", "火腿", "培根", "腊肉",
                               "pork", "beef", "lamb", "mutton", "veal", "ham", "bacon", "venison"]

    /// 按名称、第一样配料判断营养评分类别；判断不出返回 nil（固体按一般食品、液体按饮料，并提示可手选）
    static func inferNutriCategory(name: String?, list: ParsedIngredientList, perML: Bool) -> NutriCategory? {
        let nameKey = IngredientText.key(name ?? "")
        // “牛油果”不是牛油
        let first = (list.ingredients.first { $0.depth == 0 }.map { IngredientText.key($0.name) } ?? "")
            .replacingOccurrences(of: "牛油果", with: "果")
        /// 包含（英文按完整单词）
        func has(_ text: String, _ words: [String]) -> Bool {
            !text.isEmpty && words.contains { w in
                let k = IngredientText.key(w)
                return IngredientText.isASCII(k) ? IngredientText.containsWord(text, k) : text.contains(k)
            }
        }
        /// 名称以类别词结尾（“特级初榨橄榄油”“切达奶酪”“番茄浓汤”）——比“芝士味饼干”“牛肉味薯片”可靠
        func nameEnds(_ words: [String]) -> Bool {
            !nameKey.isEmpty && words.contains { nameKey.hasSuffix(IngredientText.key($0)) }
        }
        let sauces = ["酱油", "蚝油", "生抽", "老抽", "soy sauce", "oyster sauce"]
        if has(nameKey, sauces) || has(first, sauces) { return nil }
        if nameEnds(soupWords) { return .general }
        // 稀奶油也属油脂类，只按名称判断（冰淇淋的第一样配料也常是稀奶油）
        if nameEnds(oilWords + ["稀奶油", "淡奶油", "动物奶油", "whipping cream", "heavy cream", "double cream"]) || (perML && nameEnds(["油", "oil"])) { return .fats }
        if nameEnds(cheeseWords) { return .cheese }
        // 第一样配料（含量最多）
        if !first.isEmpty {
            if has(first, oilWords) || first == "油" { return .fats }
            if has(first, nutWords), !first.contains("粉"), !has(first, ["flour"]) { return .fats }
            if has(first, cheeseWords) { return .cheese }
            if has(first, redMeatWords) { return .redMeat }
        }
        // 只有水（饮用水、矿泉水）
        let top = list.ingredients.filter { $0.depth == 0 }
        if perML, !top.isEmpty, top.allSatisfy({ i in waterWords.contains { IngredientText.key($0) == IngredientText.key(i.name) } }) {
            return .beverage
        }
        if perML, has(nameKey, ["饮料", "饮品", "果汁", "汽水", "可乐", "牛奶", "豆奶", "矿泉水", "纯净水", "drink", "juice", "soda", "milk", "water"]) {
            return .beverage
        }
        return nil
    }

    /// 橄榄油、菜籽油、核桃油在 Nutri-Score 里计入“果蔬豆类”：配料只有这一种油（或名称就是这种油）时按 100% 计
    static let fvlOils = ["橄榄油", "初榨橄榄油", "菜籽油", "油菜籽油", "低芥酸菜籽油", "核桃油",
                          "olive oil", "rapeseed oil", "canola oil", "walnut oil"]

    static func isFVLOil(name: String?, list: ParsedIngredientList) -> Bool {
        let top = list.ingredients.filter { $0.depth == 0 }
        let keys = fvlOils.map(IngredientText.key)
        if top.count == 1, let k = top.first.map({ IngredientText.key($0.name) }) { return keys.contains { k.hasSuffix($0) } }
        if top.isEmpty, let name { let k = IngredientText.key(name); return keys.contains { k.hasSuffix($0) } }
        return false
    }

    static func nutriScore(_ n: HealthNutrition, list: ParsedIngredientList, additives: [FoundAdditive],
                           category: NutriCategory, name: String? = nil) -> NutriScore? {
        // 非饮料按每 100 g 计：按毫升标注的汤、食用油换回每 100 g
        let d = n.perML ? max(n.density, 0.01) : 1
        func g(_ v: Double?) -> Double? { v.map { $0 / d } }
        switch category {
        case .beverage:
            let top = list.ingredients.filter { $0.depth == 0 }
            let isWater = !top.isEmpty && top.allSatisfy { i in waterWords.contains { IngredientText.key($0) == IngredientText.key(i.name) } }
            let sweetened = additives.contains { $0.entry?.isNonSugarSweetener == true }
            return NutriScore.beverage(kJ: n.kJ, sugar: n.sugar, saturatedFat: n.saturatedFat, sodiumMg: n.sodiumMg,
                                       protein: n.protein, fiber: n.fiber, sweetened: sweetened, isWater: isWater)
        case .fats:
            return NutriScore.fats(sugar: g(n.sugar), saturatedFat: g(n.saturatedFat), fat: g(n.fat), sodiumMg: g(n.sodiumMg),
                                   protein: g(n.protein), fiber: g(n.fiber),
                                   fruitVegLegumePercent: isFVLOil(name: name, list: list) ? 100 : 0)
        case .general, .cheese, .redMeat:
            return NutriScore.food(kJ: g(n.kJ), sugar: g(n.sugar), saturatedFat: g(n.saturatedFat), sodiumMg: g(n.sodiumMg),
                                   protein: g(n.protein), fiber: g(n.fiber), category: category)
        }
    }

    // MARK: 分析

    /// 工业配料（NOVA 第 4 类的标志之一）
    static let industrialWords = ["麦芽糊精", "果葡糖浆", "高果糖玉米糖浆", "玉米糖浆", "分离蛋白", "浓缩蛋白", "水解", "植脂末", "氢化", "代可可脂", "起酥油",
                                  "人造奶油", "转化糖", "maltodextrin", "high fructose", "corn syrup", "protein isolate", "hydrolyzed", "hydrolysed",
                                  "hydrogenated", "invert sugar", "shortening"]

    /// name：食品名称（判断营养评分类别用）；nutriCategory：用户选的类别，nil = 自动
    /// micros：维生素、矿物质（与 nutrition 同一基准：每 100 g，液体每 100 mL）
    static func analyze(ingredients text: String?, nutrition: HealthNutrition?, standard: HealthStandard = .eu,
                        name: String? = nil, nutriCategory: NutriCategory? = nil, micros: Micros? = nil) -> ProductHealthReport {
        var r = ProductHealthReport()
        r.standard = standard
        r.lightsBasis = basis(nutrition, standard: standard)
        if let nutrition { r.microHighlights = microHighlights(micros, nutrition: nutrition, standard: standard) }
        let raw = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            r.list = IngredientParser.parse(raw)
            r.hasIngredients = !r.list.ingredients.isEmpty || !r.list.allergenStatement.isEmpty
        }
        if let nutrition { r.lights = lights(nutrition, standard: standard) }

        // 添加剂、配料提示、过敏原
        var seen = Set<String>()
        var allergens = IngredientFlags.allergens(in: r.list.allergenStatement)
        var topSugarIndex: Int?
        var industrial = false
        for item in r.list.ingredients {
            let itemAllergens = IngredientFlags.allergens(in: item.name)
            allergens.formUnion(itemAllergens)
            let k = IngredientText.key(item.name)
            if industrialWords.contains(where: { k.contains(IngredientText.key($0)) }) { industrial = true }
            if var a = additive(for: item) {
                a.standard = standard
                if a.info == nil { a.info = AdditiveDatabase.shared.info(for: a, item: item) }
                if seen.insert(a.id).inserted { r.additives.append(a) }
                continue
            }
            let itemFlags = IngredientFlags.flags(for: item.name)
            for f in itemFlags {
                r.flags[f, default: []].append(item.name)
                if f == .addedSugar, item.depth == 0 { topSugarIndex = min(topSugarIndex ?? .max, item.topIndex) }
            }
            if itemFlags.isEmpty, itemAllergens.isEmpty, AdditiveDatabase.shared.match(item.name) == nil {
                r.unrecognized.append(item.name)
            }
        }
        r.allergens = Allergen.allCases.filter(allergens.contains)

        if r.hasIngredients {
            let cosmetic = r.additives.contains { $0.category.isCosmetic }
            let fats = r.flags[.hydrogenatedOil] != nil || r.flags[.transFatRisk] != nil
            if cosmetic || fats || industrial { r.nova = 4 }
            else if !r.additives.isEmpty || !r.flags.isEmpty || r.list.topLevelCount > 2 { r.nova = 3 }
            else { r.nova = 1 }
        }

        if standard == .eu, let nutrition {
            if let c = nutriCategory {
                r.nutriCategory = c; r.nutriCategorySource = .user
            } else if let c = inferNutriCategory(name: name, list: r.list, perML: nutrition.perML) {
                r.nutriCategory = c; r.nutriCategorySource = .inferred
            } else {
                r.nutriCategory = nutrition.perML ? .beverage : .general; r.nutriCategorySource = .fallback
            }
            r.nutriScore = nutriScore(nutrition, list: r.list, additives: r.additives, category: r.nutriCategory, name: name)
        }
        r.reasons = reasons(r, nutrition: nutrition, topSugarIndex: topSugarIndex)
        r.grade = grade(r)
        return r
    }

    /// 一样配料对应的添加剂：先按编号，再按名称；“食品添加剂（…）”里不认识的、或只写了类别的，按类别记一项
    static func additive(for item: ParsedIngredient) -> FoundAdditive? {
        for c in item.codes {
            if let e = AdditiveCatalog.entry(code: c) { return FoundAdditive(entry: e, printed: item.name, category: e.category) }
        }
        if let e = AdditiveCatalog.entry(name: item.name) { return FoundAdditive(entry: e, printed: item.name, category: e.category) }
        // 手写词典没有的：生成词典（GB 2760 / 欧盟 E 编号 / FDA）
        if let rec = AdditiveDatabase.shared.additive(for: item) {
            return FoundAdditive(entry: rec.asEntry, printed: item.name, category: rec.category, info: rec)
        }
        if let c = AdditiveCatalog.classWord(item.name) {
            // 只写了“防腐剂”“Preservative”，没有具体名称
            return FoundAdditive(entry: nil, printed: "\(item.name)（未注明名称）", category: c ?? item.classHint ?? .other)
        }
        if item.inAdditiveGroup || !item.codes.isEmpty {
            return FoundAdditive(entry: nil, printed: item.name, category: item.classHint ?? .other)
        }
        return nil
    }

    private static func names(_ list: [String], max n: Int = 3) -> String {
        var uniq: [String] = []
        for x in list where !uniq.contains(x) { uniq.append(x) }
        return uniq.prefix(n).joined(separator: "、") + (uniq.count > n ? " 等" : "")
    }

    static func reasons(_ r: ProductHealthReport, nutrition: HealthNutrition?, topSugarIndex: Int?) -> [HealthReason] {
        var out: [HealthReason] = []
        let std = r.standard
        let basis = r.lightsBasis

        // 营养高低（按所选标准）
        for l in r.lights where l.level == .high {
            let detail: String
            switch std {
            case .eu:
                if l.byPortion, let n = nutrition, let s = n.serving, let share = fsaPortionShare(n), let ri = fsaRI[l.nutrient] {
                    let u = n.perML ? "mL" : "g"
                    detail = "按英国食品标准局包装正面营养标识的每份规则：\(n.perML ? "饮料每份超过 150 mL" : "每份超过 100 g")时，每份\(l.nutrient)超过参考摄入量的 \(Int(share * 100))%（\((ri * share).cleanString) g）也为“高”（红灯）。这里每份 \(s.cleanString) \(u) 含 \(l.caption?.replacingOccurrences(of: "每份 ", with: "") ?? "")。"
                } else {
                    detail = "按英国食品标准局包装正面营养标识的标准，\(basis)\(l.nutrient)超过 \(l.high.cleanString) g 为“高”（红灯）。偶尔吃问题不大，常吃需要留意份量。"
                }
            case .china:
                detail = "\(basis)\(l.nutrient) \(l.valueText)，\(l.caption ?? "")。中国营养标签只规定“低 / 无”的条件，没有“高”的定义；本应用以每 100 g（mL）达到每日参考量的 20%（\(l.high.cleanString) \(l.unit)）记为“高”。"
            case .fda:
                detail = "\(basis)含 \(l.valueText)，\(l.caption ?? "")。美国 FDA 建议：每日参考值 5% 以下算低、20% 以上算高。"
                    + (nutrition?.serving == nil ? "营养表没有每份份量，这里按每 100 估算。" : "")
            }
            let title = l.byPortion ? "\(l.nutrient)偏高（\(l.caption ?? "")）" : "\(l.nutrient)偏高（\(basis) \(l.valueText)）"
            out.append(HealthReason(id: "high.\(l.nutrient)", title: title, detail: detail, severity: .minor))
        }
        switch std {
        case .eu:
            if let n = nutrition {
                let claims = euClaims(n)
                if !claims.isEmpty {
                    out.append(HealthReason(id: "claims", title: "符合欧盟“\(claims.joined(separator: "、"))”条件",
                                            detail: "按欧盟营养声称条件（\(n.perML ? "每 100 mL" : "每 100 g")）判断，包装上可以这样标示。",
                                            severity: .positive))
                }
            }
            let greens = r.lights.filter { $0.level == .low }.map(\.nutrient)
            if !greens.isEmpty {
                out.append(HealthReason(id: "low", title: "低\(greens.joined(separator: "、低"))",
                                        detail: "按英国食品标准局包装正面营养标识的标准，这几项在\(basis)里属于“低”（绿灯）。",
                                        severity: .positive))
            }
            if let ns = r.nutriScore {
                let sev: HealthReason.Severity = ns.letter <= .B ? .positive : (ns.letter == .C ? .info : .minor)
                var d = "营养评分（Nutri-Score）2023 年更新算法（按\(ns.category.title)）：不利项 \(ns.negative) 分 − 有利项 \(ns.positive) 分 = \(ns.score) 分，评为 \(ns.letter.rawValue)（A 最好、E 最差）。"
                switch ns.category {
                case .fats: d += "油脂坚果类用饱和脂肪供能和饱和脂肪占总脂肪的比例计分；橄榄油、菜籽油、核桃油计入果蔬豆类。"
                case .cheese: d += "奶酪的蛋白质总是计分。"
                case .redMeat: d += "红肉制品的蛋白质最多计 2 分。"
                default: break
                }
                if !ns.proteinCounted { d += "不利项达到 \(ns.category == .fats ? 7 : 11) 分，按规则不计蛋白质。" }
                if r.nutriCategorySource == .fallback {
                    d += "没能判断食品类别，按\(ns.category.title)计算；如果是油脂坚果、奶酪、红肉制品或汤，可在卡片里选择类别。"
                }
                d += "不知道果蔬豆类含量时按 0 计，实际可能好一点；只在同类食品之间比较才有意义。"
                out.append(HealthReason(id: "nutriscore", title: "营养评分 \(ns.letter.rawValue)（估算）", detail: d, severity: sev))
            }
        case .china:
            if let n = nutrition {
                let claims = chinaClaims(n)
                if !claims.isEmpty {
                    out.append(HealthReason(id: "claims", title: "符合“\(claims.joined(separator: "、"))”条件",
                                            detail: "按中国营养标签的营养声称条件（\(basis)）判断，包装上可以这样标示。",
                                            severity: .positive))
                }
            }
        case .fda:
            if let n = nutrition {
                let claims = fdaClaims(n)
                if !claims.isEmpty {
                    out.append(HealthReason(id: "claims", title: "符合 FDA “\(claims.joined(separator: "、"))”条件",
                                            detail: "按美国 FDA 的营养声称条件，以标签上每份（\(basis)）近似参考份量判断。",
                                            severity: .positive))
                }
                let lows = r.lights.filter { $0.level == .low }.map(\.nutrient)
                if !lows.isEmpty, claims.isEmpty {
                    out.append(HealthReason(id: "low", title: "低\(lows.joined(separator: "、低"))",
                                            detail: "\(basis)不超过每日参考值的 5%，按美国 FDA 的说法属于“低”。", severity: .positive))
                }
                if n.addedSugar == nil, let sugar = n.sugar, sugar > 0 {
                    out.append(HealthReason(id: "fda.sugar", title: "营养表没有标添加糖",
                                            detail: "美国 FDA 只给添加糖设了每日参考值（50 g），总糖没有；这里不评价总糖的高低，可以看配料表里糖排在第几位。",
                                            severity: .info))
                }
            }
        }
        if let t = nutrition?.transFat, t > 0.3 {
            out.append(HealthReason(id: "transfat", title: "营养表标有反式脂肪（\(t.cleanString) g）",
                                    detail: "WHO 建议反式脂肪越少越好（< 1% 总能量）；中国标签 ≤ 0.3 g/100 g 可标为 0，美国每份 < 0.5 g 可标为 0。",
                                    severity: .major))
        }

        // 油脂
        if let list = r.flags[.hydrogenatedOil] {
            let zero = nutrition?.transFat == 0
            out.append(HealthReason(id: "hydrogenated", title: "含氢化油（\(names(list))）",
                                    detail: zero ? "营养表标注反式脂肪为 0（中国 ≤ 0.3 g/100 g、美国每份 < 0.5 g 即可标 0）。氢化油仍多为饱和脂肪，适量为宜。"
                                                 : "部分氢化油是反式脂肪的主要来源，WHO 建议尽量避免；完全氢化的油反式脂肪很少，但饱和脂肪高。",
                                    severity: zero ? .minor : .major))
        } else if let list = r.flags[.transFatRisk] {
            let zero = nutrition?.transFat == 0
            out.append(HealthReason(id: "transrisk", title: "含\(names(list))",
                                    detail: zero ? "这类工业油脂可能含反式脂肪；营养表标注为 0（≤ 0.3 g/100 g），风险较低。"
                                                 : "植脂末、代可可脂、起酥油等工业油脂可能含反式脂肪，可以看营养成分表里的“反式脂肪”一行。",
                                    severity: zero ? .info : .minor))
        }

        // 添加糖
        if let list = r.flags[.addedSugar] {
            let kinds = Set(list.map(IngredientText.key)).count
            if let i = topSugarIndex, i < 3 {
                out.append(HealthReason(id: "sugar.top", title: "添加糖排在配料第 \(i + 1) 位（\(names(list))）",
                                        detail: "配料表按加入量从多到少排列，糖排在前 3 位说明含量较多。WHO 建议游离糖少于每天总能量的 10%（约 50 g），最好低于 5%。",
                                        severity: .minor))
            } else {
                out.append(HealthReason(id: "sugar", title: "含添加糖（\(names(list))）",
                                        detail: "排在配料表靠后，含量相对少；WHO 建议游离糖少于每天总能量的 10%。",
                                        severity: .info))
            }
            if kinds >= 3 {
                out.append(HealthReason(id: "sugar.many", title: "用了 \(kinds) 种糖",
                                        detail: "多种糖分开写会让每一种排得靠后，合起来可能并不少，看营养表的“糖”更准确。",
                                        severity: .info))
            }
        }

        // 代糖
        let nss = r.additives.filter { $0.entry?.isNonSugarSweetener == true }
        let polyols = r.additives.filter { $0.category == .sugarAlcohol }
        if !nss.isEmpty {
            out.append(HealthReason(id: "nss", title: "含代糖（\(names(nss.map(\.name)))）",
                                    detail: "这些是许可使用的非糖甜味剂。WHO 2023 年指南不建议用非糖甜味剂来控制体重或预防慢性病（有条件推荐）；偶尔用来替代糖问题不大。",
                                    severity: .minor))
        }
        if !polyols.isEmpty {
            out.append(HealthReason(id: "polyol", title: "含糖醇 / 低能量糖（\(names(polyols.map(\.name)))）",
                                    detail: "热量低、升血糖慢，WHO 非糖甜味剂指南不包括它们；一次吃很多可能腹胀、腹泻。",
                                    severity: .info))
        }

        // 有争议 / 需留意的添加剂
        for a in r.additives where a.tier == .caution {
            out.append(HealthReason(id: "caution.\(a.id)", title: "含\(a.name)", detail: a.note, severity: .minor))
        }
        let notes = r.additives.filter { $0.tier == .note && $0.category != .sweetener && $0.category != .sugarAlcohol }
        if !notes.isEmpty {
            out.append(HealthReason(id: "notes", title: "可留意：\(names(notes.map(\.name)))",
                                    detail: notes.map { "\($0.name)：\($0.note)" }.joined(separator: "\n"),
                                    severity: .info))
        }
        let preservatives = r.additives.filter { $0.category == .preservative }
        if !preservatives.isEmpty {
            let who = std == .china ? "中国" : std == .fda ? "美国" : "欧盟"
            out.append(HealthReason(id: "preservative", title: "含防腐剂 \(preservatives.count) 种（\(names(preservatives.map(\.name)))）",
                                    detail: "\(who)许可的防腐剂按规定范围和限量使用是安全的；有防腐剂本身不说明食品不健康，只是保质期更长。",
                                    severity: .info))
        }

        // 加工程度
        if let n = r.nova {
            if n == 4 {
                let markers = r.additives.filter { $0.category.isCosmetic }.map { $0.category.summaryGroup }
                let why = markers.isEmpty ? "工业配料" : names(markers, max: 4)
                out.append(HealthReason(id: "nova4", title: "超加工食品（估计）",
                                        detail: "参考 NOVA 分类估计：含有\(why)等。多项研究显示超加工食品吃得多与肥胖、2 型糖尿病等风险相关；这是对配料的估计，不是官方分类。",
                                        severity: .minor))
            } else if n == 1 {
                out.append(HealthReason(id: "simple", title: "配料简单",
                                        detail: "配料只有 \(r.list.topLevelCount) 样、没有添加剂，接近天然食物（NOVA 第 1 类的思路）。",
                                        severity: .positive))
            } else if r.additives.isEmpty {
                out.append(HealthReason(id: "noadditive", title: "没有识别到添加剂",
                                        detail: "配料表里没有找到食品添加剂（以包装上的为准）。",
                                        severity: .positive))
            }
        }

        // 盐、精制碳水、过敏原（不影响评级）
        if r.flags[.salt] != nil, nutrition?.sodiumMg == nil {
            out.append(HealthReason(id: "salt", title: "含盐 / 高钠调料（\(names(r.flags[.salt]!))）",
                                    detail: std == .fda ? "营养表里没有钠的数据；美国膳食指南建议每天钠少于 2300 mg。"
                                                        : std == .china ? "营养表里没有钠的数据；中国居民膳食指南建议每天食盐不超过 5 g。"
                                                        : "营养表里没有钠的数据；WHO 建议每天食盐少于 5 g。",
                                    severity: .info))
        }
        if let first = r.list.ingredients.first(where: { $0.depth == 0 }),
           IngredientFlags.flags(for: first.name).contains(.refinedCarb) {
            out.append(HealthReason(id: "refined", title: "主要配料是精制碳水（\(first.name)）",
                                    detail: "精制面粉、淀粉、麦芽糊精升血糖较快；同类产品里全谷物配料更好。",
                                    severity: .info))
        }
        if !r.allergens.isEmpty {
            out.append(HealthReason(id: "allergen", title: "含过敏原：\(r.allergens.map(\.title).joined(separator: "、"))",
                                    detail: allergenDetail(std),
                                    severity: .info))
        }
        return out.sorted { $0.severity > $1.severity }
    }

    static func allergenDetail(_ s: HealthStandard) -> String {
        switch s {
        case .china:
            // GB 7718-2025：8 类致敏物质（含麸质谷物、甲壳类、鱼、蛋、花生、大豆、乳、坚果）强制标示
            return "按配料和“致敏物质提示”识别（中国标签必须标示的 8 类致敏物质）。对这些食物过敏请以包装为准。"
        case .fda: return "按配料和过敏原声明识别（美国规定必须标示的 9 类主要过敏原，含芝麻）。对这些食物过敏请以包装为准。"
        case .eu: return "按配料和过敏原提示识别（欧盟规定必须突出标示的 14 类过敏原）。对这些食物过敏请以包装为准。"
        }
    }

    /// 评级：有重要问题（如氢化油）或 3 项以上需注意 → 注意；有 1–2 项 → 一般；否则较好。
    /// 没有配料表、营养数据也不到两项时不评级
    static func grade(_ r: ProductHealthReport) -> HealthGrade? {
        guard r.hasIngredients || r.lights.count >= 2 else { return nil }
        let major = r.reasons.filter { $0.severity == .major }.count
        let minor = r.reasons.filter { $0.severity == .minor }.count
        if major > 0 || minor >= 3 { return .caution }
        if minor > 0 { return .fair }
        return .good
    }
}

extension CustomFood {
    /// 成分健康度：配料表 + 营养（每 100 g / mL）；成品每份份量用于 FDA 每份的每日参考值
    func healthReport(standard: HealthStandard = .current, nutriCategory: NutriCategory? = nil) -> ProductHealthReport {
        let serving = kind == .product && unitGrams > 0 && !["g", "mL", "克", "毫升"].contains(unit) ? unitGrams : nil
        let input = FoodAnalysisInput.of(ingredient(amount: 1), serving: serving)
        return ProductHealth.cachedAnalyze(ingredients: ingredientsText,
                                           nutrition: HealthNutrition(per100g: fat, extras: extras, liquidDensity: liquidDensity,
                                                                      kcal: kcal, protein: protein, servingGrams: serving),
                                           standard: standard, name: name, nutriCategory: nutriCategory, micros: input.micros)
    }
    var healthReport: ProductHealthReport { healthReport() }
}

extension LabelEdit {
    /// 表单 / 扫描页当前内容的成分健康度
    func healthReport(standard: HealthStandard = .current, nutriCategory: NutriCategory? = nil) -> ProductHealthReport {
        ProductHealth.analyze(ingredients: ingredientsText, nutrition: healthNutrition, standard: standard,
                              name: name, nutriCategory: nutriCategory, micros: healthMicros)
    }

    /// 维生素、矿物质（与 healthNutrition 同一基准：每 100 g，液体每 100 mL）
    var healthMicros: Micros {
        let k = (liquid ? max(density, 0.01) : 1) / printFactor
        var m = Micros()
        for (x, v) in moreMicros { m[x] = v * k }
        return m
    }
    var healthReport: ProductHealthReport { healthReport() }

    var healthNutrition: HealthNutrition? {
        guard kcal != nil || fat != nil else { return nil }
        let p = per100Values
        let d = liquid ? max(density, 0.01) : 1
        // servingGrams：液体时是毫升数 → 克
        return HealthNutrition(per100g: fat == nil ? -1 : p.fat, extras: p.extras, liquidDensity: liquid ? d : nil,
                               kcal: kcal == nil ? nil : p.kcal, protein: protein == nil ? nil : p.protein,
                               servingGrams: servingGrams > 0 ? servingGrams * d : nil)
    }
}

// MARK: - 食材、成品、自制菜的营养分析（三种标准共用）

/// 营养分析的输入：每 100 g（液体每 100 mL）的营养、维生素矿物质，以及每份份量。
/// 内置食物、自建食材、成品、菜谱 / 一锅都先变成它，再交给 ProductHealth.analyze（和成品的成分健康度同一套规则）
struct FoodAnalysisInput: Equatable {
    var name: String
    var nutrition: HealthNutrition
    /// 与 nutrition 同一基准
    var micros: Micros
    /// 配料表（只有成品有）
    var ingredientsText: String?
    /// 计算方法的说明（菜谱：按熟重 / 生重；部分食材缺数据）
    var note: String?

    func report(standard: HealthStandard, nutriCategory: NutriCategory? = nil) -> ProductHealthReport {
        ProductHealth.analyze(ingredients: ingredientsText, nutrition: nutrition, standard: standard,
                              name: name, nutriCategory: nutriCategory, micros: micros)
    }

    /// 一种食物（内置、自建、成品）。serving：每份克数；默认取当前单位（不是 g / mL 时）
    static func of(_ i: Ingredient, serving: Double?? = nil) -> FoodAnalysisInput {
        let per100 = i.micros100 ?? Micros()
        func m(_ x: Micro) -> Double { per100[x] ?? -1 }
        let s: Double? = serving ?? (!["g", "mL", Ingredient.ml].contains(i.unit) && i.unitGrams > 0 ? i.unitGrams : nil)
        let n = HealthNutrition(per100g: i.per100.fat,
                                extras: NutrientExtras(sugar: m(.sugar), sodiumMg: m(.sodium), saturatedFat: m(.saturatedFat),
                                                       cholesterolMg: m(.cholesterol), fiber: m(.fiber)),
                                liquidDensity: i.density, kcal: i.per100.kcal, protein: i.per100.protein, servingGrams: s)
        return FoodAnalysisInput(name: i.name, nutrition: n, micros: per100.scaled(i.density ?? 1),
                                 ingredientsText: i.ingredientsText?.isEmpty == false ? i.ingredientsText : nil)
    }

    /// 自制菜（菜谱 / 一锅）：食材相加，按整锅熟重折算每 100 g；没称熟重时按生食材总重估算。
    /// serving：每份克数（这一顿吃的克数；没有时美国 FDA 按每 100 g）
    static func dish(name: String, ingredients list: [Ingredient], cookedWeight: Double?, serving: Double? = nil) -> FoodAnalysisInput? {
        let raw = list.reduce(0) { $0 + $1.grams }
        guard raw > 0 else { return nil }
        let cooked = (cookedWeight ?? 0) > 0 ? cookedWeight! : nil
        let weight = cooked ?? raw
        let k = 100 / weight
        let total = list.totalNutrition
        let micros = list.totalMicros
        let m100 = micros.scaled(k)
        func m(_ x: Micro) -> Double { m100[x] ?? -1 }
        let n = HealthNutrition(per100g: total.fat * k,
                                extras: NutrientExtras(sugar: m(.sugar), sodiumMg: m(.sodium), saturatedFat: m(.saturatedFat),
                                                       cholesterolMg: m(.cholesterol), fiber: m(.fiber)),
                                liquidDensity: nil, kcal: total.calories * k, protein: total.protein * k,
                                servingGrams: serving.flatMap { $0 > 0 ? $0 : nil })
        var note = cooked != nil ? "按整锅熟重 \(Int(weight.rounded())) g 折算每 100 g" : "没有称整锅熟重，按生食材总重 \(Int(weight.rounded())) g 估算每 100 g（熟重通常更轻，实际每 100 g 会更高）"
        note += (serving ?? 0) > 0 ? "；每份按这一顿 \(Int(serving!.rounded())) g。" : "。"
        if micros.unknownGrams > 0.5 { note += "部分食材缺少营养素数据（约 \(Int(micros.unknownGrams.rounded())) g），糖、钠等可能偏低。" }
        var out = FoodAnalysisInput(name: name, nutrition: n, micros: m100, ingredientsText: nil, note: note)
        out.micros.unknownGrams = 0
        return out
    }
}
