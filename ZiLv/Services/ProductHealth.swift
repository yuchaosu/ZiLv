import Foundation

// 成品「成分健康度」：配料表（AdditiveCatalog / IngredientParser）+ 每 100 g 营养的交通灯，纯规则、可解释。
//
// 交通灯阈值：英国 FSA / DHSC 2016《Guide to creating a front of pack (FoP) nutrition label》每 100 g（饮料每 100 mL）：
//   食品  脂肪 ≤3 / >17.5 g；饱和脂肪 ≤1.5 / >5 g；糖 ≤5 / >22.5 g；盐 ≤0.3 / >1.5 g
//   饮料  脂肪 ≤1.5 / >8.75 g；饱和脂肪 ≤0.75 / >2.5 g；糖 ≤2.5 / >11.25 g；盐 ≤0.3 / >0.75 g
//   盐 = 钠 × 2.5。（FSA 另有按每份超过参考摄入量 30% 判红的规则，这里只按每 100 g / mL。）
// 超加工估计：参考 NOVA 分类（Monteiro et al., 2019）——含修饰性添加剂（甜味剂、色素、香精、增味剂、乳化增稠剂）
//   或工业配料（氢化油、果葡糖浆、麦芽糊精、分离蛋白等）即估为第 4 类；只是估计，不是官方分类。
// 添加糖：WHO 2015 游离糖指南；反式脂肪：WHO 2018 REPLACE 行动；非糖甜味剂：WHO 2023 指南。

/// 判断用的营养数据（每 100 g；饮料 perML = true 时每 100 mL）；nil = 不知道
struct HealthNutrition: Equatable {
    var perML = false
    var fat: Double?
    var saturatedFat: Double?
    var sugar: Double?
    var sodiumMg: Double?
    var transFat: Double?

    /// 由每 100 g 的数值（-1 = 未知）构造；液体按密度换成每 100 mL
    init(perML: Bool = false, fat: Double?, saturatedFat: Double?, sugar: Double?, sodiumMg: Double?, transFat: Double? = nil) {
        self.perML = perML
        self.fat = fat; self.saturatedFat = saturatedFat; self.sugar = sugar; self.sodiumMg = sodiumMg; self.transFat = transFat
    }

    init(per100g fat: Double, extras e: NutrientExtras, liquidDensity: Double?) {
        let k = liquidDensity ?? 1
        func v(_ x: Double) -> Double? { x < 0 ? nil : x * k }
        self.init(perML: liquidDensity != nil, fat: fat * k, saturatedFat: v(e.saturatedFat), sugar: v(e.sugar),
                  sodiumMg: v(e.sodiumMg), transFat: v(e.transFat))
    }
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
    var tier: AdditiveTier { entry?.tier ?? .permitted }
    var note: String { entry?.note ?? "词典里没有这一项；GB 2760 许可的添加剂按规定范围和限量使用。" }
}

struct ProductHealthReport {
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

enum ProductHealth {
    // MARK: 交通灯

    static func lights(_ n: HealthNutrition) -> [NutrientLight] {
        let food: [(String, Double?, Double, Double, String)] = [
            ("脂肪", n.fat, n.perML ? 1.5 : 3, n.perML ? 8.75 : 17.5, "g"),
            ("饱和脂肪", n.saturatedFat, n.perML ? 0.75 : 1.5, n.perML ? 2.5 : 5, "g"),
            ("糖", n.sugar, n.perML ? 2.5 : 5, n.perML ? 11.25 : 22.5, "g"),
            ("盐", n.sodiumMg.map { $0 * 2.5 / 1000 }, 0.3, n.perML ? 0.75 : 1.5, "g"),
        ]
        return food.compactMap { name, v, low, high, unit in
            guard let v, v >= 0 else { return nil }
            return NutrientLight(nutrient: name, value: v, unit: unit, level: level(v, low: low, high: high), low: low, high: high)
        }
    }

    static func level(_ v: Double, low: Double, high: Double) -> TrafficLevel {
        v <= low ? .low : (v > high ? .high : .medium)
    }

    // MARK: 分析

    /// 工业配料（NOVA 第 4 类的标志之一）
    static let industrialWords = ["麦芽糊精", "果葡糖浆", "高果糖玉米糖浆", "玉米糖浆", "分离蛋白", "浓缩蛋白", "水解", "植脂末", "氢化", "代可可脂", "起酥油",
                                  "人造奶油", "转化糖", "maltodextrin", "high fructose", "corn syrup", "protein isolate", "hydrolyzed", "hydrolysed",
                                  "hydrogenated", "invert sugar", "shortening"]

    static func analyze(ingredients text: String?, nutrition: HealthNutrition?) -> ProductHealthReport {
        var r = ProductHealthReport()
        let raw = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            r.list = IngredientParser.parse(raw)
            r.hasIngredients = !r.list.ingredients.isEmpty || !r.list.allergenStatement.isEmpty
        }
        if let nutrition { r.lights = lights(nutrition) }

        // 添加剂、配料提示、过敏原
        var seen = Set<String>()
        var allergens = IngredientFlags.allergens(in: r.list.allergenStatement)
        var topSugarIndex: Int?
        var industrial = false
        for item in r.list.ingredients {
            allergens.formUnion(IngredientFlags.allergens(in: item.name))
            let k = IngredientText.key(item.name)
            if industrialWords.contains(where: { k.contains(IngredientText.key($0)) }) { industrial = true }
            if let a = additive(for: item) {
                if seen.insert(a.id).inserted { r.additives.append(a) }
                continue
            }
            for f in IngredientFlags.flags(for: item.name) {
                r.flags[f, default: []].append(item.name)
                if f == .addedSugar, item.depth == 0 { topSugarIndex = min(topSugarIndex ?? .max, item.topIndex) }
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
        let basis = nutrition?.perML == true ? "每 100 mL" : "每 100 g"

        // 营养交通灯
        for l in r.lights where l.level == .high {
            out.append(HealthReason(id: "high.\(l.nutrient)", title: "\(l.nutrient)偏高（\(basis) \(l.valueText)）",
                                    detail: "按英国 FSA 正面营养标签的标准，\(basis)\(l.nutrient)超过 \(l.high.cleanString) g 为“高”（红灯）。偶尔吃问题不大，常吃需要留意份量。",
                                    severity: .minor))
        }
        let greens = r.lights.filter { $0.level == .low }.map(\.nutrient)
        if !greens.isEmpty {
            out.append(HealthReason(id: "low", title: "低\(greens.joined(separator: "、低"))",
                                    detail: "按英国 FSA 正面营养标签的标准，这几项在\(basis)里属于“低”（绿灯）。",
                                    severity: .positive))
        }
        if let t = nutrition?.transFat, t > 0.3 {
            out.append(HealthReason(id: "transfat", title: "营养表标有反式脂肪（\(t.cleanString) g）",
                                    detail: "WHO 建议反式脂肪越少越好（< 1% 总能量）；中国标签 ≤ 0.3 g/100 g 可标为 0。",
                                    severity: .major))
        }

        // 油脂
        if let list = r.flags[.hydrogenatedOil] {
            let zero = nutrition?.transFat == 0
            out.append(HealthReason(id: "hydrogenated", title: "含氢化油（\(names(list))）",
                                    detail: zero ? "营养表标注反式脂肪为 0（中国标准 ≤ 0.3 g/100 g 即可标 0）。氢化油仍多为饱和脂肪，适量为宜。"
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
            out.append(HealthReason(id: "preservative", title: "含防腐剂 \(preservatives.count) 种（\(names(preservatives.map(\.name)))）",
                                    detail: "GB 2760 许可的防腐剂按规定范围和限量使用是安全的；有防腐剂本身不说明食品不健康，只是保质期更长。",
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
                                    detail: "营养表里没有钠的数据；中国居民膳食指南建议每天食盐不超过 5 g。",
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
                                    detail: "按配料和“致敏物质提示”识别（GB 7718 推荐标示的类别）。对这些食物过敏请以包装为准。",
                                    severity: .info))
        }
        return out.sorted { $0.severity > $1.severity }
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
    /// 成分健康度：配料表 + 营养（每 100 g / mL）
    var healthReport: ProductHealthReport {
        ProductHealth.analyze(ingredients: ingredientsText,
                              nutrition: HealthNutrition(per100g: fat, extras: extras, liquidDensity: liquidDensity))
    }
}

extension LabelEdit {
    /// 表单 / 扫描页当前内容的成分健康度
    var healthReport: ProductHealthReport {
        let p = per100Values
        let hasNutrition = kcal != nil || fat != nil
        return ProductHealth.analyze(ingredients: ingredientsText,
                                     nutrition: hasNutrition ? HealthNutrition(per100g: fat == nil ? -1 : p.fat, extras: p.extras,
                                                                               liquidDensity: liquid ? max(density, 0.01) : nil)
                                                             : nil)
    }
}
