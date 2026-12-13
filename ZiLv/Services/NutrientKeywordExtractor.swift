import Foundation

/// 关键词提取：不依赖版式。找到"钠""脂肪""Sodium"等关键词，取紧跟其后的"数字 + 单位"。
/// 同时适用于：
/// - 表格式（一行一个营养素：钠 400毫克 20%）
/// - 文字式（营养成分：能量1500kJ，蛋白质10g，脂肪5g，钠300mg）
/// - OCR 按列读出的表格（先读完一列名称，再读完一列数值）：按顺序配对
/// - 中国 GB 28050、美国 FDA Nutrition Facts 和欧盟营养声明（Energy / Fat / of which saturates / Salt）的中英文关键词
enum NutrientKeywordExtractor {
    enum Key: String, CaseIterable {
        case energy, protein, fat, saturatedFat, transFat, cholesterol, carbs, sugar, addedSugar, fiber, sodium
        /// 盐（欧盟营养声明标盐不标钠，单位 g）：由调用方换算成钠
        case salt
        /// 维生素、矿物质（都对应 Micro 里的一项）
        case potassium, calcium, iron, magnesium, zinc, vitaminA, vitaminC, vitaminD, vitaminE, vitaminB12, folate
        case thiamin, riboflavin, niacin, vitaminB6, pantothenicAcid, biotin, choline, vitaminK
        case phosphorus, selenium, iodine, copper, manganese, chromium, molybdenum, fluoride, chloride
        /// 不用的营养素（钙、维生素……）：只用来截断上一个关键词的取值范围
        case other
        /// 表头（营养素参考值、NRV、%DV）：不对应任何数值
        case header

        /// 对应的微量营养素（维生素、矿物质）
        var micro: Micro? {
            switch self {
            case .potassium: return .potassium
            case .calcium: return .calcium
            case .iron: return .iron
            case .magnesium: return .magnesium
            case .zinc: return .zinc
            case .vitaminA: return .vitaminA
            case .vitaminC: return .vitaminC
            case .vitaminD: return .vitaminD
            case .vitaminE: return .vitaminE
            case .vitaminB12: return .vitaminB12
            case .folate: return .folate
            case .thiamin: return .thiamin
            case .riboflavin: return .riboflavin
            case .niacin: return .niacin
            case .vitaminB6: return .vitaminB6
            case .pantothenicAcid: return .pantothenicAcid
            case .biotin: return .biotin
            case .choline: return .choline
            case .vitaminK: return .vitaminK
            case .phosphorus: return .phosphorus
            case .selenium: return .selenium
            case .iodine: return .iodine
            case .copper: return .copper
            case .manganese: return .manganese
            case .chromium: return .chromium
            case .molybdenum: return .molybdenum
            case .fluoride: return .fluoride
            case .chloride: return .chloride
            default: return nil
            }
        }
    }

    /// percent：NRV% / %DV（只有微量营养素取用）
    enum Unit { case kJ, kcal, g, mg, ug, iu, percent, none }

    struct Value: Equatable {
        var number: Double
        var unit: Unit
    }

    struct Result: Equatable {
        var values: [Key: Double] = [:]
        /// 能量另外记下千焦和千卡原值
        var kJ: Double?
        var kcal: Double?
        /// 微量营养素（已换算成 Micro.unit：mg 或 μg，按标签基准）
        var micros: [Micro: Double] = [:]
        /// 只印了 NRV% / %DV、没有含量的微量营养素：百分数原值，由调用方按参考值换算
        var microPercents: [Micro: Double] = [:]
    }

    /// 关键词，按"长的在前"排列，保证"饱和脂肪"不会被当成"脂肪"、"添加糖"不会被当成"糖"
    private static let keywords: [(String, Key)] = [
        ("[单單]不[饱飽]和脂肪酸?", .other), ("多不[饱飽]和脂肪酸?", .other), ("不[饱飽]和脂肪酸?", .other),
        ("monounsaturated\\s*fat", .other), ("polyunsaturated\\s*fat", .other),
        ("(?:mono|poly)-?unsaturates", .other),
        ("[饱飽]和脂肪酸?", .saturatedFat), ("saturated\\s*fat", .saturatedFat), ("saturates", .saturatedFat),
        ("反式脂肪酸?", .transFat), ("trans\\s*fat", .transFat),
        ("calories\\s*from\\s*fat", .other),
        ("total\\s*fat", .fat), ("脂肪", .fat), ("\\bfat\\b", .fat),
        ("能量", .energy), ("[热熱]量", .energy), ("calories", .energy), ("\\benergy\\b", .energy),
        ("蛋白[质質贡页]?", .protein), ("protein", .protein),
        ("[胆膽]固醇", .cholesterol), ("cholesterol", .cholesterol),
        ("碳水化合物", .carbs), ("碳水", .carbs), ("total\\s*carbohydrates?", .carbs), ("carbohydrates?", .carbs), ("total\\s*carbs?", .carbs),
        ("添加糖", .addedSugar), ("added\\s*sugars?", .addedSugar),
        ("膳食[纤纖][维維]", .fiber), ("dietary\\s*fib(?:er|re)", .fiber), ("\\bfib(?:er|re)\\b", .fiber),
        ("糖醇", .other), ("乳糖", .sugar), ("total\\s*sugars?", .sugar), ("sugars?", .sugar), ("糖", .sugar),
        ("[钠鈉]", .sodium), ("sodium", .sodium), ("\\bsalt\\b", .salt),
        // 配料里的盐类（氯化钠、磷酸氢钙、磷脂…）不是营养素
        ("[氯][化]\\s*[钠鈉钾鉀镁鎂钙鈣]", .other), ("磷[脂酸]", .other),
        ("[钙鈣]", .calcium), ("[铁鐵]", .iron), ("[锌鋅]", .zinc), ("[钾鉀]", .potassium), ("[镁鎂]", .magnesium),
        ("磷", .phosphorus), ("硒", .selenium), ("碘", .iodine), ("[铜銅]", .copper), ("[锰錳]", .manganese),
        ("[铬鉻]", .chromium), ("[钼鉬]", .molybdenum), ("氟", .fluoride), ("氯", .chloride),
        // 维生素：具体的在前（B12 在 B1 前），其余按 .other 截断
        ("[维維]生素\\s*a(?![a-z0-9])", .vitaminA), ("[维維]生素\\s*c(?![a-z0-9])", .vitaminC),
        ("[维維]生素\\s*d\\s*3?(?![a-z0-9])", .vitaminD), ("[维維]生素\\s*e(?![a-z0-9])", .vitaminE),
        ("[维維]生素\\s*b\\s*12(?![0-9])", .vitaminB12), ("[叶葉]酸", .folate),
        ("[维維]生素\\s*b\\s*1(?![0-9])", .thiamin), ("[维維]生素\\s*b\\s*2(?![0-9])", .riboflavin),
        ("[维維]生素\\s*b\\s*3(?![0-9])", .niacin), ("[维維]生素\\s*b\\s*5(?![0-9])", .pantothenicAcid),
        ("[维維]生素\\s*b\\s*6(?![0-9])", .vitaminB6), ("[维維]生素\\s*b\\s*7(?![0-9])", .biotin),
        ("[维維]生素\\s*k\\s*[12]?(?![a-z0-9])", .vitaminK),
        ("硫胺素", .thiamin), ("核[黄黃]素", .riboflavin), ("[烟煙]酸", .niacin), ("尼克酸", .niacin), ("[烟煙][酰醯]胺", .niacin),
        ("泛酸", .pantothenicAcid), ("生物素", .biotin), ("胆碱|膽鹼", .choline),
        ("[维維]生素\\s*[a-z0-9]*", .other), ("[每日参參考值]{4,}", .header),
        ("vitamin\\s*a(?![a-z0-9])", .vitaminA), ("vitamin\\s*c(?![a-z0-9])", .vitaminC),
        ("vitamin\\s*d\\s*3?(?![a-z0-9])", .vitaminD), ("vitamin\\s*e(?![a-z0-9])", .vitaminE),
        ("vitamin\\s*b\\s*-?\\s*12(?![0-9])", .vitaminB12),
        ("vitamin\\s*b\\s*-?\\s*1(?![0-9])", .thiamin), ("vitamin\\s*b\\s*-?\\s*2(?![0-9])", .riboflavin),
        ("vitamin\\s*b\\s*-?\\s*3(?![0-9])", .niacin), ("vitamin\\s*b\\s*-?\\s*5(?![0-9])", .pantothenicAcid),
        ("vitamin\\s*b\\s*-?\\s*6(?![0-9])", .vitaminB6), ("vitamin\\s*b\\s*-?\\s*7(?![0-9])", .biotin),
        ("vitamin\\s*k\\s*[12]?(?![a-z0-9])", .vitaminK),
        ("folic\\s*acid", .other), ("folate", .folate),
        ("vitamin\\s*[a-z0-9]*", .other),
        ("calcium", .calcium), ("\\biron\\b", .iron), ("potassium", .potassium), ("magnesium", .magnesium), ("\\bzinc\\b", .zinc),
        ("thiamine?", .thiamin), ("riboflavin", .riboflavin), ("niacin(?:amide)?", .niacin), ("nicotinamide", .niacin),
        ("biotin", .biotin), ("pantothenic\\s*acid", .pantothenicAcid), ("pyridoxine", .vitaminB6),
        ("phosphorus", .phosphorus), ("iodine", .iodine), ("selenium", .selenium), ("copper", .copper), ("manganese", .manganese),
        ("chromium", .chromium), ("molybdenum", .molybdenum), ("chloride", .chloride), ("fluoride", .fluoride), ("choline", .choline),
        ("净含量", .other), ("规格", .other), ("配料表?", .other), ("原料", .other), ("保质期", .other), ("贮存", .other),
        ("net\\s*(?:wt|weight|contents?)", .other), ("ingredients?", .other),
        ("营养素参考值", .header), ("nrv", .header), ("daily\\s*value", .header),
    ]

    private static let keywordRegex = try! NSRegularExpression(
        pattern: keywords.map { "(\($0.0))" }.joined(separator: "|"), options: [.caseInsensitive])

    private static let valueRegex = try! NSRegularExpression(
        pattern: #"([0-9]+(?:\.[0-9]+)?)\s*(千焦|kj|千卡|kcal|大卡|毫克|mg|微克|μg|µg|mcg|ug|iu|国际单位|公克|克|g|毫升|ml)?"#
            // 维生素的当量写法：μgRE / mcg RAE / μg DFE / mg α-TE / mg NE / 微克视黄醇当量…
            + #"(?:(?<=[a-zμµ克])\s*(?:rae|re|dfe|[αa]\s*-?\s*te|ne|视黄醇活性当量|视黄醇当量|叶酸当量|[αa]?\s*-?\s*生育酚当量|烟酸当量))?"#
            + #"(?![a-z0-9.])(\s*%)?"#,
        options: [.caseInsensitive])

    /// 去掉标注基准（每100克、每份(25g)、Serving size …），以免被当成营养素数值
    static func stripBasis(_ text: String) -> String {
        var t = text
        let patterns = [
            #"每\s*(?:一\s*)?份(?:量)?[^0-9每|]{0,6}[0-9]+(?:\.[0-9]+)?\s*(?:公克|克|g|毫升|ml)\s*\)?"#,
            #"(?:每|per)\s*100\s*(?:公克|克|g|毫升|ml)"#,
            #"(?<![0-9.])100\s*(?:公克|克|g|毫升|ml)(?=\s*(?:\||营养素|nrv|$))"#,
            #"本包[装裝][含合]\s*[0-9.]+\s*份"#,
            // Serving size 2/3 cup (55g) / Serving size 40g：只去掉到份量克数为止，后面可能还有营养素（文字式）
            #"serving\s*size[^|(]{0,30}\([^)]*\)"#,
            #"serving\s*size[^|0-9]{0,20}[0-9./\s]*(?:g|ml|cups?|tbsp|tsp|oz|pieces?|bars?)?"#,
            #"[0-9]+(?:\.[0-9]+)?\s*servings?\s*per\s*container"#,
            #"includes\s*[0-9]+(?:\.[0-9]+)?\s*g\s*added\s*sugars?"#,
        ]
        for p in patterns {
            t = t.replacingOccurrences(of: p, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return t
    }

    /// sequential：按顺序配对模式。所有名称依次和所有数值配对（第 N 个名称对第 N 个数值），
    /// 用于曲面包装上数值和名称错开半行、按块读出时名称和数值交错的情况
    static func extract(lines: [String], sequential: Bool = false) -> Result {
        let raw = lines.joined(separator: " | ")
        var result = Result()
        // 美国标签："Includes 10g Added Sugars"（数值在关键词前面）
        if let m = raw.range(of: #"includes\s*([0-9]+(?:\.[0-9]+)?)\s*g\s*added"#, options: [.regularExpression, .caseInsensitive]),
           let n = raw[m].range(of: #"[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression).flatMap({ Double(raw[m][$0]) }) {
            result.values[.addedSugar] = n
        }
        let text = stripBasis(raw)
        let ns = text as NSString

        // 1. 所有关键词的位置
        var hits: [(key: Key, start: Int, end: Int)] = []
        for m in keywordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let g = (1..<m.numberOfRanges).first(where: { m.range(at: $0).location != NSNotFound }) else { continue }
            var key = keywords[g - 1].1
            // 中文关键词前紧挨着别的汉字（白砂糖、柠檬酸钠、大豆分离蛋白）：是配料名，不是营养素
            if key != .other, key != .header, m.range.location > 0 {
                let prev = ns.substring(with: NSRange(location: m.range.location - 1, length: 1))
                let isHan = prev.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
                if isHan, !"一其中含为為".contains(prev) { key = .other }
            }
            hits.append((key, m.range.location, m.range.location + m.range.length))
        }
        guard !hits.isEmpty else { return result }

        // 2. 每个关键词到下一个关键词之间的数值
        /// percents：微量营养素也取 NRV% / %DV（只印了百分比时按参考值换算）
        func values(from a: Int, to b: Int, percents: Bool = false) -> [Value] {
            guard b > a else { return [] }
            return valueRegex.matches(in: text, range: NSRange(location: a, length: b - a)).compactMap { m in
                let hasUnit = m.range(at: 2).location != NSNotFound
                // 百分比（NRV% / %DV）；带单位的"8g %"是数值，后面的 % 属于下一列
                if !hasUnit, m.range(at: 3).location != NSNotFound {
                    guard percents, let n = Double(ns.substring(with: m.range(at: 1))), n.isFinite else { return nil }
                    return Value(number: n, unit: .percent)
                }
                guard let n = Double(ns.substring(with: m.range(at: 1))), n.isFinite else { return nil }
                let u = hasUnit ? ns.substring(with: m.range(at: 2)).lowercased() : ""
                // 没有单位的数（美国标签 Calories 230）只认紧跟在关键词后面的，避免把说明文字里的序号当成数值
                if !hasUnit {
                    let gap = ns.substring(with: NSRange(location: a, length: m.range.location - a))
                    if gap.contains(where: { $0.isLetter }) { return nil }
                }
                return Value(number: n, unit: unit(u))
            }
        }

        if sequential {
            var vals = values(from: hits[0].end, to: ns.length)
            for h in hits where h.key != .header {
                // 维生素、矿物质和 .other 一样占用下一个带单位的数（单位不对就只占位不取值）
                let consumesAny = h.key == .other || h.key.micro != nil
                guard let j = vals.firstIndex(where: { consumesAny ? $0.unit != .none : accepts(h.key, $0) }) else { continue }
                // 只跳过不匹配的无单位数，带单位的数不跳过（跳过会让后面整体错位）
                if vals[..<j].contains(where: { $0.unit != .none }) && h.key != .energy { continue }
                assign(h.key, vals[j], into: &result)
                vals.removeSubrange(...j)
            }
            return result
        }

        // 3. 逐个关键词取值；连续几个关键词后面都没有数值（按列读出的表格），就和后面的一串数值按顺序配对
        var pending: [Key] = []
        for (i, h) in hits.enumerated() {
            let next = i + 1 < hits.count ? hits[i + 1].start : ns.length
            var vals = values(from: h.end, to: next, percents: h.key.micro != nil)
            if vals.isEmpty {
                if h.key != .other { pending.append(h.key) }
                continue
            }
            if pending.count >= 2, vals.count > 1 {
                for k in pending {
                    // 按列配对时百分比在另一列，微量营养素只配含量
                    guard let j = vals.firstIndex(where: { accepts(k, $0) && $0.unit != .percent }) else { continue }
                    assign(k, vals[j], into: &result)
                    vals.removeSubrange(...j)
                }
            }
            pending.removeAll()
            if h.key == .energy {
                // 能量可能同时有千焦和千卡：1500kJ (359kcal)
                for v in vals where accepts(.energy, v) { assign(.energy, v, into: &result) }
            } else if h.key.micro != nil {
                // 先取含量；没有能换算的含量（只印了 NRV%，或维生素 A/E 按 IU）再取百分比
                if let v = vals.first(where: { $0.unit != .percent && accepts(h.key, $0) }) ?? vals.first(where: { $0.unit == .percent }) {
                    assign(h.key, v, into: &result)
                }
            } else if let v = vals.first(where: { accepts(h.key, $0) }) {
                assign(h.key, v, into: &result)
            }
        }
        return result
    }

    private static func unit(_ s: String) -> Unit {
        switch s {
        case "千焦", "kj": return .kJ
        case "千卡", "kcal", "大卡": return .kcal
        case "克", "公克", "g", "毫升", "ml": return .g
        case "毫克", "mg": return .mg
        case "微克", "μg", "µg", "mcg", "ug": return .ug
        case "iu", "国际单位": return .iu
        default: return .none
        }
    }

    private static func accepts(_ k: Key, _ v: Value) -> Bool {
        switch k {
        case .other, .header: return false
        // 美国标签 "Calories 230" 没有单位
        case .energy: return v.unit == .kJ || v.unit == .kcal || v.unit == .none
        case .sodium, .cholesterol: return v.unit == .mg || v.unit == .g
        case _ where k.micro != nil:
            if v.unit == .percent { return true }
            return microAmount(k.micro!, v) != nil
        default: return v.unit == .g || v.unit == .mg
        }
    }

    /// 含量换算成 App 的单位（Micro.unit：mg 或 μg）。维生素 D 1 μg = 40 IU；维生素 A、E 的 IU 与当量的换算因来源而异，不换算
    static func microAmount(_ m: Micro, _ v: Value) -> Double? {
        let ug = m.unit == "μg"
        switch v.unit {
        case .g: return v.number * (ug ? 1_000_000 : 1000)
        case .mg: return ug ? v.number * 1000 : v.number
        case .ug: return ug ? v.number : v.number / 1000
        case .iu: return m == .vitaminD ? v.number / 40 : nil
        default: return nil
        }
    }

    private static func assign(_ k: Key, _ v: Value, into r: inout Result) {
        switch k {
        case .other, .header: return
        case _ where k.micro != nil:
            let m = k.micro!
            guard r.micros[m] == nil else { return }
            if v.unit == .percent {
                if r.microPercents[m] == nil { r.microPercents[m] = v.number }
            } else if let n = microAmount(m, v) {
                r.micros[m] = n
                r.microPercents[m] = nil
            }
            return
        case .energy:
            switch v.unit {
            case .kJ: if r.kJ == nil { r.kJ = v.number }
            case .kcal: if r.kcal == nil { r.kcal = v.number }
            default: if r.kcal == nil, r.kJ == nil { r.kcal = v.number }
            }
            return
        default:
            guard r.values[k] == nil else { return }
            var n = v.number
            switch (k, v.unit) {
            case (.sodium, .g), (.cholesterol, .g): n *= 1000
            case (.sodium, _), (.cholesterol, _): break
            case (_, .mg): n /= 1000
            default: break
            }
            r.values[k] = n
        }
    }
}
