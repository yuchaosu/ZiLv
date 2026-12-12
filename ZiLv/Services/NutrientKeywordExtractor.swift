import Foundation

/// 关键词提取：不依赖版式。找到"钠""脂肪""Sodium"等关键词，取紧跟其后的"数字 + 单位"。
/// 同时适用于：
/// - 表格式（一行一个营养素：钠 400毫克 20%）
/// - 文字式（营养成分：能量1500kJ，蛋白质10g，脂肪5g，钠300mg）
/// - OCR 按列读出的表格（先读完一列名称，再读完一列数值）：按顺序配对
/// - 中国 GB 28050 和美国 FDA Nutrition Facts 的中英文关键词
enum NutrientKeywordExtractor {
    enum Key: String, CaseIterable {
        case energy, protein, fat, saturatedFat, transFat, cholesterol, carbs, sugar, addedSugar, fiber, sodium
        /// 不用的营养素（钙、维生素……）：只用来截断上一个关键词的取值范围
        case other
        /// 表头（营养素参考值、NRV、%DV）：不对应任何数值
        case header
    }

    enum Unit { case kJ, kcal, g, mg, ug, none }

    struct Value: Equatable {
        var number: Double
        var unit: Unit
    }

    struct Result: Equatable {
        var values: [Key: Double] = [:]
        /// 能量另外记下千焦和千卡原值
        var kJ: Double?
        var kcal: Double?
    }

    /// 关键词，按"长的在前"排列，保证"饱和脂肪"不会被当成"脂肪"、"添加糖"不会被当成"糖"
    private static let keywords: [(String, Key)] = [
        ("[单單]不[饱飽]和脂肪酸?", .other), ("多不[饱飽]和脂肪酸?", .other), ("不[饱飽]和脂肪酸?", .other),
        ("monounsaturated\\s*fat", .other), ("polyunsaturated\\s*fat", .other),
        ("[饱飽]和脂肪酸?", .saturatedFat), ("saturated\\s*fat", .saturatedFat),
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
        ("[钠鈉]", .sodium), ("sodium", .sodium),
        ("[钙鈣]", .other), ("[铁鐵]", .other), ("[锌鋅]", .other), ("[钾鉀]", .other), ("磷", .other), ("[镁鎂]", .other), ("硒", .other),
        ("[维維]生素\\s*[a-z0-9]*", .other), ("[每日参參考值]{4,}", .header), ("vitamin\\s*[a-z0-9]*", .other),
        ("calcium", .other), ("iron", .other), ("potassium", .other),
        ("净含量", .other), ("规格", .other), ("配料表?", .other), ("原料", .other), ("保质期", .other), ("贮存", .other),
        ("net\\s*(?:wt|weight|contents?)", .other), ("ingredients?", .other),
        ("营养素参考值", .header), ("nrv", .header), ("daily\\s*value", .header),
    ]

    private static let keywordRegex = try! NSRegularExpression(
        pattern: keywords.map { "(\($0.0))" }.joined(separator: "|"), options: [.caseInsensitive])

    private static let valueRegex = try! NSRegularExpression(
        pattern: #"([0-9]+(?:\.[0-9]+)?)\s*(千焦|kj|千卡|kcal|大卡|毫克|mg|微克|μg|µg|mcg|公克|克|g|毫升|ml)?(?![a-z0-9.])(\s*%)?"#,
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
        func values(from a: Int, to b: Int) -> [Value] {
            guard b > a else { return [] }
            return valueRegex.matches(in: text, range: NSRange(location: a, length: b - a)).compactMap { m in
                let hasUnit = m.range(at: 2).location != NSNotFound
                // 百分比（NRV% / %DV）；带单位的"8g %"是数值，后面的 % 属于下一列
                if !hasUnit, m.range(at: 3).location != NSNotFound { return nil }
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
                guard let j = vals.firstIndex(where: { h.key == .other ? $0.unit != .none : accepts(h.key, $0) }) else { continue }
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
            var vals = values(from: h.end, to: next)
            if vals.isEmpty {
                if h.key != .other { pending.append(h.key) }
                continue
            }
            if pending.count >= 2, vals.count > 1 {
                for k in pending {
                    guard let j = vals.firstIndex(where: { accepts(k, $0) }) else { continue }
                    assign(k, vals[j], into: &result)
                    vals.removeSubrange(...j)
                }
            }
            pending.removeAll()
            if h.key == .energy {
                // 能量可能同时有千焦和千卡：1500kJ (359kcal)
                for v in vals where accepts(.energy, v) { assign(.energy, v, into: &result) }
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
        case "微克", "μg", "µg", "mcg": return .ug
        default: return .none
        }
    }

    private static func accepts(_ k: Key, _ v: Value) -> Bool {
        switch k {
        case .other, .header: return false
        // 美国标签 "Calories 230" 没有单位
        case .energy: return v.unit == .kJ || v.unit == .kcal || v.unit == .none
        case .sodium, .cholesterol: return v.unit == .mg || v.unit == .g
        default: return v.unit == .g || v.unit == .mg
        }
    }

    private static func assign(_ k: Key, _ v: Value, into r: inout Result) {
        switch k {
        case .other, .header: return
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
