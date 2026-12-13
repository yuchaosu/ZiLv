import Foundation
import Vision
import UIKit

/// 成分表/条码读取结果（已统一为每 100 g）
struct LabelReading: Equatable {
    var name = ""
    var brand = ""
    var barcode = ""
    var per100 = Per100(kcal: 0, protein: 0, carbs: 0, fat: 0)
    var sugar: Double?
    var sodiumMg: Double?
    var saturatedFat: Double?
    var transFat: Double?
    var cholesterolMg: Double?
    var fiber: Double?
    var addedSugar: Double?
    /// 每份克数（成分表按"每份"标注或条码数据提供时）
    var servingGrams: Double?
    var basis = "每100克"
    var warnings: [String] = []
    var source: IngredientSource = .label
    var found: Set<String> = []
    /// 识别到的标签格式
    var format = "中国营养成分表"
    /// 标签上印的千焦（原样，未换算）
    var energyKJ: Double?
    /// 能量没读到，是按三大营养素推算的
    var energyEstimated = false
    /// 维生素、矿物质（钾、钙、铁、维生素 A…，单位见 Micro.unit），每 100 g；只含识别到的项
    var micros: [Micro: Double] = [:]
    /// 其中按 NRV% / %DV 推算出来的项（标签只印了百分比）
    var microsFromPercent: Set<Micro> = []
    /// 配料表原文（同一张照片里拍到的，或条码数据库提供的）
    var ingredientsText = ""

    /// 标签按体积标注（每 100 mL / 每份 xx mL）：建成液体食物。per100 / servingGrams 按密度 1 g/mL 换算
    var isLiquid: Bool {
        let b = basis.lowercased()
        return b.contains("毫升") || b.contains("ml")
    }
    /// 标签是按"每份 xx 克"标注的（per100 已换算，显示时要换回标签上的数）
    var isPerServing: Bool { basis.hasPrefix("每份") && (servingGrams ?? 0) > 0 }
    /// 每 100 g 的数值 → 标签上印的数值
    func printed(_ per100Value: Double) -> Double {
        isPerServing ? per100Value * (servingGrams ?? 100) / 100 : per100Value
    }

    var extras: NutrientExtras {
        NutrientExtras(sugar: sugar ?? -1, sodiumMg: sodiumMg ?? -1, saturatedFat: saturatedFat ?? -1,
                       transFat: transFat ?? -1, cholesterolMg: cholesterolMg ?? -1, fiber: fiber ?? -1,
                       addedSugar: addedSugar ?? -1)
    }

    /// 把"每份"数值换算为每 100 g
    mutating func scale(perServing grams: Double) {
        guard grams > 0 else { return }
        let k = 100 / grams
        per100 = Per100(kcal: per100.kcal * k, protein: per100.protein * k, carbs: per100.carbs * k, fat: per100.fat * k)
        sugar = sugar.map { $0 * k }
        sodiumMg = sodiumMg.map { $0 * k }
        saturatedFat = saturatedFat.map { $0 * k }
        transFat = transFat.map { $0 * k }
        cholesterolMg = cholesterolMg.map { $0 * k }
        fiber = fiber.map { $0 * k }
        addedSugar = addedSugar.map { $0 * k }
        micros = micros.mapValues { $0 * k }
        servingGrams = grams
    }
}

/// 标签上的百分比（中国 NRV% / 美国 %DV）对应的参考值，单位同 Micro.unit
enum MicroLabelReference {
    /// GB 28050-2025 附录 A 表 A.1 营养素参考值（NRV），见 ChinaNRV
    static var chinaNRV: [Micro: Double] { ChinaNRV.micro }
    /// FDA 2016 新规（21 CFR 101.9(c)(8)(iv)）成人及 4 岁以上儿童每日参考值（DV）。氟没有 DV。
    /// 核对：FDA「Daily Value on the New Nutrition and Supplement Facts Labels」页与 21 CFR 101.9（Cornell LII）。
    static let fdaDV: [Micro: Double] = [
        .vitaminA: 900, .vitaminC: 90, .vitaminD: 20, .vitaminE: 15, .vitaminK: 120, .thiamin: 1.2, .riboflavin: 1.3,
        .niacin: 16, .vitaminB6: 1.7, .folate: 400, .vitaminB12: 2.4, .biotin: 30, .pantothenicAcid: 5, .choline: 550,
        .calcium: 1300, .iron: 18, .phosphorus: 1250, .iodine: 150, .magnesium: 420, .zinc: 11, .selenium: 55,
        .copper: 0.9, .manganese: 2.3, .chromium: 35, .molybdenum: 45, .chloride: 2300, .potassium: 4700,
    ]

    /// 欧盟 Reg. (EU) 1169/2011 附录 XIII A 部分 维生素和矿物质的参考摄入量（RI，成人）。叶酸按叶酸 200 μg 计；胆碱没有 RI
    static let euRI: [Micro: Double] = [
        .vitaminA: 800, .vitaminD: 5, .vitaminE: 12, .vitaminK: 75, .vitaminC: 80, .thiamin: 1.1, .riboflavin: 1.4,
        .niacin: 16, .vitaminB6: 1.4, .folate: 200, .vitaminB12: 2.5, .biotin: 50, .pantothenicAcid: 6,
        .potassium: 2000, .chloride: 800, .calcium: 800, .phosphorus: 700, .magnesium: 375, .iron: 14, .zinc: 10,
        .copper: 1, .manganese: 2, .fluoride: 3.5, .selenium: 55, .chromium: 40, .molybdenum: 50, .iodine: 150,
    ]

    /// 标签本身的格式决定百分比的含义：美国 %DV、欧盟 %RI、其余按中国 NRV%
    static func forFormat(_ format: String) -> [Micro: Double] {
        format.contains("美国") ? fdaDV : format.contains("欧盟") ? euRI : chinaNRV
    }

    /// 所选标准的标签参考值（显示占比用）
    static func forStandard(_ s: HealthStandard) -> [Micro: Double] {
        switch s {
        case .china: return chinaNRV
        case .fda: return fdaDV
        case .eu: return euRI
        }
    }

    /// 合理性上限用的参考量：中国 NRV，没有的用 FDA DV
    static func any(_ m: Micro) -> Double? { chinaNRV[m] ?? fdaDV[m] }
}

/// 营养标签规则解析（不依赖 LLM）：自动区分中国 GB 28050 营养成分表、美国 FDA Nutrition Facts 与欧盟营养声明
enum NutritionLabelParser {
    /// 识别出的一行文字（同一行的多个文本块已按 x 顺序拼接）
    /// 两种阅读顺序各解析一次（按行 / 按块从上到下），取更完整、能量与三大营养素更吻合的一个
    static func parse(lines: [String], blocks: [String], rows: [[String]] = []) -> LabelReading {
        var cands = [parse(lines: lines)]
        for alt in rows where !alt.isEmpty && alt != lines { cands.append(parse(lines: alt)) }
        if !blocks.isEmpty { cands += [parse(lines: blocks), parse(lines: blocks, sequential: true)] }
        var best = cands[0]
        for c in cands.dropFirst() where score(c) > score(best) { best = c }
        // 最佳结果没读到能量，但别的读法读到了、且和三大营养素对得上：借过来
        if !best.found.contains("energy"),
           let other = cands.first(where: { $0.found.contains("energy") && $0.basis == best.basis && consistent($0.per100.kcal, best) }) {
            best.per100.kcal = other.per100.kcal
            best.energyKJ = other.energyKJ
            best.found.insert("energy")
            best.warnings.removeAll { $0.contains("能量") }
        }
        estimateEnergyIfMissing(&best)
        return best
    }

    /// 能量与三大营养素推算值相差不超过 20%（三大营养素没读全时不判断）
    static func consistent(_ kcal: Double, _ r: LabelReading) -> Bool {
        guard ["protein", "fat", "carbs"].allSatisfy(r.found.contains) else { return true }
        let p = r.per100, computed = p.protein * 4 + p.carbs * 4 + p.fat * 9
        return computed <= 0 || abs(computed - kcal) / max(kcal, 1) <= 0.2
    }

    /// 曲面包装上能量那行常识别不到：三大营养素都读到时，按 4/4/9 推算能量并提示核对
    static func estimateEnergyIfMissing(_ r: inout LabelReading) {
        guard !r.found.contains("energy"), ["protein", "fat", "carbs"].allSatisfy(r.found.contains) else { return }
        let p = r.per100
        let kcal = p.protein * 4 + p.carbs * 4 + p.fat * 9
        guard kcal > 0 else { return }
        r.per100.kcal = kcal
        r.found.insert("energy")
        r.energyEstimated = true
        r.warnings.removeAll { $0.contains("没识别到能量") }
        r.warnings.insert("没识别到能量，已按蛋白质、脂肪、碳水推算（约 \(Int(r.printed(kcal).rounded())) 千卡），请对照包装核对。", at: 0)
    }

    static func score(_ r: LabelReading) -> Int {
        var s = r.found.count * 3 - r.warnings.filter { $0.contains("不合理") }.count * 2
        s += [r.sugar, r.sodiumMg, r.saturatedFat, r.transFat, r.cholesterolMg, r.fiber, r.addedSugar].compactMap { $0 }.count
        if r.warnings.contains(where: { $0.contains("相差较大") }) { s -= 4 }
        return s
    }

    static func parse(lines: [String], sequential: Bool = false) -> LabelReading {
        let joined = lines.joined(separator: " ").lowercased()
        let isUS = joined.contains("nutrition facts") || joined.contains("serving size")
            || (joined.contains("calories") && joined.contains("total fat"))
        let hasChinese = lines.contains { $0.contains("能量") || $0.contains("蛋白质") || $0.contains("熱量") || $0.contains("蛋白質") || $0.contains("营养成分") || $0.contains("營養標示") }
        if isUS && !hasChinese { return parseUS(lines: lines, sequential: sequential) }
        if !hasChinese && isEU(joined) { return parseChina(lines: lines, sequential: sequential, format: euFormat) }
        return parseChina(lines: lines, sequential: sequential)
    }

    static let euFormat = "欧盟营养声明"

    /// 欧盟营养声明（Reg. (EU) 1169/2011）：每 100 g / 100 mL，标“of which saturates”“Salt”，百分比是参考摄入量 RI
    static func isEU(_ joined: String) -> Bool {
        let l = joined.lowercased()
        if l.contains("nutrition facts") || l.contains("serving size") || l.contains("daily value") { return false }
        let markers = ["saturates", "reference intake", "nutrition declaration", "typical values", "nutrition information typical"]
        if markers.contains(where: l.contains) { return true }
        return l.range(of: #"\bsalt\b"#, options: .regularExpression) != nil && l.contains("kj") && l.contains("energy")
    }

    /// 美国 FDA Nutrition Facts：数值按每份（Serving size）标注
    static func parseUS(lines: [String], sequential: Bool = false) -> LabelReading {
        var r = LabelReading()
        r.format = "美国 Nutrition Facts"
        let all = lines.map(normalize)
        let joined = all.joined(separator: " ")

        // 每份克数：Serving size 2/3 cup (55g) / 1 bar (40 g) / 8 fl oz (240mL)
        if let m = firstMatch(#"serving\s*size[^0-9(]*[^(]*\(\s*([0-9]+(?:\.[0-9]+)?)\s*(g|ml)\s*\)"#, in: joined)
            ?? firstMatch(#"serving\s*size\D{0,20}?([0-9]+(?:\.[0-9]+)?)\s*(g|ml)\b"#, in: joined) {
            r.servingGrams = Double(m[1])
            r.basis = "每份 \(m[1])\(m[2])"
        } else {
            r.basis = "每份"
        }

        apply(NutrientKeywordExtractor.extract(lines: all, sequential: sequential), to: &r)

        if let s = r.servingGrams { r.scale(perServing: s) }
        else { r.warnings.append("没识别到每份克数（Serving size 括号里的 g），请手动填写份量后核对数值。") }
        validate(&r)
        return r
    }

    /// 中国预包装食品营养标签（GB 28050）
    static func parseChina(lines: [String], sequential: Bool = false, format: String = "中国营养成分表") -> LabelReading {
        var r = LabelReading()
        r.format = format
        let all = lines.map(normalize)
        let joined = all.joined(separator: " ")

        // 1. 判断基准：每 100 g / 100 mL / 每份（xx 克）
        var perServing: Double?
        if let m = firstMatch(#"每\s*(?:一\s*)?份(?:量)?[^0-9每]{0,6}([0-9]+(?:\.[0-9]+)?)\s*(公克|克|g|毫升|ml)"#, in: joined) {
            perServing = Double(m[1])
            r.basis = "每份 \(m[1])\(m[2])"
        } else if joined.range(of: #"每\s*份"#, options: .regularExpression) != nil,
                  joined.range(of: #"(每\s*)?100\s*(克|g|毫升|ml)"#, options: [.regularExpression, .caseInsensitive]) == nil {
            r.basis = "每份"
            r.warnings.append("成分表按\"每份\"标注但没识别到每份克数，请手动填写份量后核对数值。")
        } else if joined.range(of: #"100\s*(毫升|ml)"#, options: [.regularExpression, .caseInsensitive]) != nil {
            r.basis = "每100毫升"
        }

        // 双栏（每100克 | 每份）：每个营养素取的是第一栏，第一栏是每 100 克时不用换算
        if let s = perServing,
           let p100 = joined.range(of: #"每\s*100\s*(公克|克|g|毫升|ml)"#, options: [.regularExpression, .caseInsensitive]) {
            let pServ = joined.range(of: #"每\s*份(?!量)"#, options: .regularExpression)
            if pServ == nil || p100.lowerBound < pServ!.lowerBound {
                perServing = nil
                r.servingGrams = s
                r.basis = joined[p100].contains("毫升") || joined[p100].lowercased().contains("ml") ? "每100毫升" : "每100克"
            }
        }

        // 2. 按关键词取值（表格式、文字式都适用）
        apply(NutrientKeywordExtractor.extract(lines: all, sequential: sequential), to: &r)

        // 3. 每份 → 每 100 g
        if let s = perServing { r.scale(perServing: s) }
        validate(&r)
        return r
    }

    /// 关键词提取结果写入读取结果（仍是标签上的原值，每份标注的稍后再换算）
    static func apply(_ x: NutrientKeywordExtractor.Result, to r: inout LabelReading) {
        if let k = x.kcal { r.per100.kcal = k; r.found.insert("energy") }
        else if let kj = x.kJ { r.per100.kcal = kj / 4.184; r.found.insert("energy") }
        r.energyKJ = x.kJ
        let v = x.values
        if let n = v[.protein] { r.per100.protein = n; r.found.insert("protein") }
        if let n = v[.fat] { r.per100.fat = n; r.found.insert("fat") }
        if let n = v[.carbs] { r.per100.carbs = n; r.found.insert("carbs") }
        r.sugar = v[.sugar]
        r.addedSugar = v[.addedSugar]
        r.saturatedFat = v[.saturatedFat]
        r.transFat = v[.transFat]
        r.cholesterolMg = v[.cholesterol]
        r.fiber = v[.fiber]
        r.sodiumMg = v[.sodium]
        // 欧盟标盐不标钠：钠 = 盐 ÷ 2.5（1 g 盐 = 400 mg 钠）
        if r.sodiumMg == nil, let salt = v[.salt], r.format.contains("欧盟") { r.sodiumMg = salt * 400 }
        r.micros = x.micros
        // 只印了百分比的：按标签本身格式的参考值换算（中国 NRV / 美国 FDA DV / 欧盟 RI），与设置里选的标准无关
        let ref = MicroLabelReference.forFormat(r.format)
        for (m, pct) in x.microPercents where r.micros[m] == nil {
            guard let base = ref[m] else { continue }
            r.micros[m] = pct / 100 * base
            r.microsFromPercent.insert(m)
        }
    }

    /// 微量营养素按百分比推算的提示
    static func noteMicrosFromPercent(_ r: inout LabelReading) {
        guard !r.microsFromPercent.isEmpty else { return }
        let names = Micro.allCases.filter(r.microsFromPercent.contains).map(\.title).joined(separator: "、")
        let std = r.format.contains("美国") ? "每日参考值百分比（美国 FDA）"
            : r.format.contains("欧盟") ? "参考摄入量百分比（欧盟）" : "营养素参考值百分比（中国标准）"
        r.warnings.append("\(names)只识别到\(std)，已按参考值推算含量，请对照包装核对。")
    }

    /// 不合理的数值（每 100 g 里超过 100 g、钠超过 40 g、糖超过碳水…）多半是把配料、净含量之类的数当成了营养素：去掉并提示
    static func sanitize(_ r: inout LabelReading) {
        var bad: [String] = []
        for (kp, label) in [(\LabelReading.sugar, "糖"), (\.saturatedFat, "饱和脂肪"), (\.transFat, "反式脂肪"),
                            (\.fiber, "膳食纤维"), (\.addedSugar, "添加糖")] as [(WritableKeyPath<LabelReading, Double?>, String)] {
            if let v = r[keyPath: kp], v > 100 { r[keyPath: kp] = nil; bad.append(label) }
        }
        if let v = r.sodiumMg, v > 40_000 { r.sodiumMg = nil; bad.append("钠") }
        if let v = r.cholesterolMg, v > 3_000 { r.cholesterolMg = nil; bad.append("胆固醇") }
        // 维生素、矿物质：每 100 g 超过参考值 50 倍（强化粉剂也到不了），多半是把别的数读进来了
        for m in Micro.allCases where (r.micros[m] ?? 0) > (MicroLabelReference.any(m) ?? .infinity) * 50 {
            r.micros[m] = nil; r.microsFromPercent.remove(m); bad.append(m.title)
        }
        if let s = r.sugar, r.found.contains("carbs"), s > r.per100.carbs + 0.5 { r.sugar = nil; bad.append("糖") }
        if let a = r.addedSugar, let s = r.sugar, a > s + 0.5 { r.addedSugar = nil; bad.append("添加糖") }
        if let v = r.saturatedFat, r.found.contains("fat"), v > r.per100.fat + 0.5 { r.saturatedFat = nil; bad.append("饱和脂肪") }
        if r.found.contains("protein"), r.per100.protein > 100 { r.found.remove("protein"); r.per100.protein = 0; bad.append("蛋白质") }
        if r.found.contains("fat"), r.per100.fat > 100 { r.found.remove("fat"); r.per100.fat = 0; bad.append("脂肪") }
        if r.found.contains("carbs"), r.per100.carbs > 100 { r.found.remove("carbs"); r.per100.carbs = 0; bad.append("碳水化合物") }
        for label in bad { r.warnings.append("\(label)的数值不合理，已忽略，请对照包装手动填写。") }
    }

    static func validate(_ r: inout LabelReading) {
        for (key, label) in [("energy", "能量"), ("protein", "蛋白质"), ("fat", "脂肪"), ("carbs", "碳水化合物")]
        where !r.found.contains(key) {
            r.warnings.append("没识别到\(label)，请手动补充。")
        }
        sanitize(&r)
        noteMicrosFromPercent(&r)
        if r.found.contains("energy") {
            let p = r.per100
            let computed = p.protein * 4 + p.carbs * 4 + p.fat * 9
            if computed > 0, abs(computed - p.kcal) / max(p.kcal, 1) > 0.2 {
                r.warnings.append("能量（\(Int(p.kcal)) 千卡）与三大营养素推算值（\(Int(computed)) 千卡）相差较大，可能识别有误，请核对。")
            }
        }
    }

    /// 在一行中找"数字 + 指定单位"
    static func value(in line: String, units: [String]) -> Double? {
        let unitAlt = units.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        guard let m = firstMatch(#"([0-9]+(?:\.[0-9]+)?)\s*(?:"# + unitAlt + ")", in: line, caseInsensitive: true) else {
            return nil
        }
        return Double(m[1])
    }

    static func normalize(_ s: String) -> String {
        // 全角数字、字母、％ → 半角；µ（微符号）→ μ；下标数字（维生素B₁₂）→ 普通数字
        var t = String(String.UnicodeScalarView(s.unicodeScalars.map { u in
            if (0xFF01...0xFF5E).contains(u.value) { return Unicode.Scalar(u.value - 0xFEE0)! }
            return u.value == 0x3000 ? " " : u
        }))
        t = t.replacingOccurrences(of: "µ", with: "μ")
        for (a, b) in zip("₀₁₂₃₄₅₆₇₈₉", "0123456789") { t = t.replacingOccurrences(of: String(a), with: String(b)) }
        t = t.replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
        // 小数逗号：6,5g → 6.5g
        // 千位分隔：1,200mg → 1200mg（逗号后正好 3 位）；其余是小数逗号：6,5g → 6.5g
        t = t.replacingOccurrences(of: #"(\d),(\d{3})(?!\d)"#, with: "$1$2", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(\d),(\d{1,2})(?!\d)"#, with: "$1.$2", options: .regularExpression)
        // 曲面/反光时单位常被认错：干焦 → 千焦，k」/kl/KI → kJ，kca1 → kcal
        t = t.replacingOccurrences(of: "干焦", with: "千焦").replacingOccurrences(of: "千隹", with: "千焦")
        t = t.replacingOccurrences(of: #"(?<=\d)\s*[kK]\s*[」」lI|1](?![a-zA-Z0-9])"#, with: "kJ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=\d)\s*[kK]ca[l1I|]"#, with: "kcal", options: .regularExpression)
        // 弯曲的美国标签上 "8g" 常被认成 "89"：克数类营养素后面紧跟的、没有单位、末位是 9 的数 → 末位是 g
        t = t.replacingOccurrences(
            of: #"(?i)((?:total|saturated|trans)\s*fat|total\s*carbohydrates?|dietary\s*fib(?:er|re)|(?:total|added)\s*sugars?|protein)\s+([0-9]+(?:\.[0-9])?)9(?=\s|$|\s*\d+\s*%)"#,
            with: "$1 $2g", options: .regularExpression)
        // OCR 常把 0 识别成 O/o
        t = t.replacingOccurrences(of: #"(?<=\d)[Oo]|[Oo](?=\.\d)"#, with: "0", options: .regularExpression)
        // 美国标签上的 "Og" / "Omg"（0 被识别成字母 O）
        t = t.replacingOccurrences(of: #"(?<=\s)[Oo](?=\s?m?g\b)"#, with: "0", options: .regularExpression)
        return t
    }

    private static func firstMatch(_ pattern: String, in s: String, caseInsensitive: Bool = true) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }
}

/// 设备端文字识别（Apple Vision，支持简体中文，离线）
enum TextRecognizer {
    /// 识别结果：按行归并的文字，以及不归并、按从上到下排列的各文本块
    struct Recognized {
        var lines: [String]
        var blocks: [String]
        /// 曲面标签的其他归行方式：按估计的弯曲程度拉平后归行；沿每块文字自身的倾斜往右接
        var rows: [[String]] = []
    }

    static func lines(in image: UIImage) async throws -> [String] {
        try await recognize(in: image).lines
    }

    static func recognize(in image: UIImage) async throws -> Recognized {
        let (blocks, aspect) = try await textBlocks(in: image)
        return Recognized(lines: groupIntoLines(blocks, aspect: aspect),
                          blocks: orderedBlocks(blocks, aspect: aspect),
                          rows: curvedAlternatives(blocks, aspect: aspect))
    }

    /// Vision 识别出的各文本块及画面宽高比（宽/高，按显示方向）
    static func textBlocks(in image: UIImage) async throws -> ([TextBlock], CGFloat) {
        guard let cg = image.cgImage else { return ([], 1) }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await withCheckedThrowingContinuation { cont in
            // 请求在后台线程内创建、配置和执行，不跨线程传递（VNRecognizeTextRequest 不是 Sendable）
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, err in
                    if let err { cont.resume(throwing: err); return }
                    let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                    // Vision 坐标按显示方向归一化；横竖方向对调时宽高也对调
                    let sideways = [.left, .right, .leftMirrored, .rightMirrored].contains(orientation)
                    let w = CGFloat(sideways ? cg.height : cg.width), h = CGFloat(sideways ? cg.width : cg.height)
                    let blocks = obs.compactMap { o -> TextBlock? in
                        guard let t = o.topCandidates(1).first?.string else { return nil }
                        return TextBlock(text: t, box: o.boundingBox, bottomLeft: o.bottomLeft, bottomRight: o.bottomRight)
                    }
                    cont.resume(returning: (blocks, h > 0 ? w / h : 1))
                }
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
                request.usesLanguageCorrection = true
                do { try VNImageRequestHandler(cgImage: cg, orientation: orientation).perform([request]) }
                catch { cont.resume(throwing: error) }
            }
        }
    }

    /// 成分表是表格：同一行的"项目 / 数值 / NRV%"会被识别成多个文本块，按纵坐标归并成行
    static func groupIntoLines(_ obs: [VNRecognizedTextObservation], aspect: CGFloat = 1) -> [String] {
        groupIntoLines(obs.compactMap { o -> TextBlock? in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            return TextBlock(text: t, box: o.boundingBox, bottomLeft: o.bottomLeft, bottomRight: o.bottomRight)
        }, aspect: aspect)
    }

    struct TextBlock {
        var text: String
        /// Vision 归一化坐标（原点在左下）
        var box: CGRect
        var bottomLeft: CGPoint
        var bottomRight: CGPoint
    }

    /// 拍歪的照片：同一行左右两端高度不同。估计整张标签的倾斜后，把每块中心沿斜率"拉平"再按纵坐标归行；
    /// 行的参考高度取已归入块的平均值。
    /// 估计倾斜（按真实宽高比换算后的 dy/dx，aspect = 宽/高）。短词的角点常是水平的，不可靠；
    /// 改用"块与块中心连线"投票：同一行左右两块的连线斜率都相同，会聚成众数；跨行的连线斜率分散。
    /// 只考虑约 ±10° 以内的倾斜。
    static func estimateSlope(_ blocks: [TextBlock], aspect: CGFloat = 1) -> CGFloat {
        let binWidth: CGFloat = 0.01, limit: CGFloat = 0.18
        var votes: [Int: [CGFloat]] = [:]
        for i in blocks.indices {
            for j in blocks.indices where j != i {
                let a = blocks[i].box, b = blocks[j].box
                let dx = b.midX - a.midX
                // 只比较水平方向隔得足够开、高度相近（同一字号）的两块
                guard dx > 0.15, abs(a.height - b.height) < max(a.height, b.height) * 0.5 else { continue }
                let sl = (b.midY - a.midY) / (dx * aspect)
                guard abs(sl) < limit else { continue }
                votes[Int((sl / binWidth).rounded()), default: []].append(sl)
            }
        }
        guard let best = votes.max(by: { l, r in
            // 票数多者胜；票数相同取更接近水平的
            l.value.count != r.value.count ? l.value.count < r.value.count : abs(l.key) > abs(r.key)
        }) else { return 0 }
        // 合并相邻两格的票，取平均
        let near = (best.key - 1...best.key + 1).flatMap { votes[$0] ?? [] }
        return near.reduce(0, +) / CGFloat(near.count)
    }

    /// 不归并成行，按（拉平倾斜后的）高度从上到下排列各文本块。
    /// 罐子等曲面上数值常比名称低半行，归行会张冠李戴；逐块排列时每个数值紧跟在它的名称后面
    static func orderedBlocks(_ blocks: [TextBlock], aspect: CGFloat = 1) -> [String] {
        let slope = estimateSlope(blocks, aspect: aspect)
        func level(_ b: TextBlock) -> CGFloat { b.box.midY - slope * b.box.midX * aspect }
        return blocks.sorted { level($0) != level($1) ? level($0) > level($1) : $0.box.minX < $1.box.minX }.map(\.text)
    }

    /// 曲面标签：行是弯的，但相邻两块之间几乎是直的。从每行最左边一块开始，按这块自己的基线方向
    /// 预测右边下一块的高度，取预测位置附近、离得最近的一块接上，一直接到最右。
    static func chainedRows(_ blocks: [TextBlock], aspect: CGFloat = 1) -> [String] {
        func baseSlope(_ b: TextBlock) -> CGFloat {
            let dx = (b.bottomRight.x - b.bottomLeft.x) * aspect
            guard dx > 0.01 else { return 0 }
            let s = (b.bottomRight.y - b.bottomLeft.y) / dx
            return abs(s) < 0.4 ? s : 0
        }
        var used = Set<Int>()
        var rows: [(y: CGFloat, text: String)] = []
        let byX = blocks.indices.sorted { blocks[$0].box.minX < blocks[$1].box.minX }
        for start in byX where !used.contains(start) {
            used.insert(start)
            var chain = [start]
            var cur = blocks[start]
            while true {
                let s = baseSlope(cur)
                var best: (i: Int, cost: CGFloat)?
                for j in byX where !used.contains(j) {
                    let b = blocks[j]
                    guard b.box.minX > cur.box.maxX - cur.box.width * 0.2 else { continue }
                    let gap = b.box.minX - cur.box.maxX
                    // 两块基线斜率取平均再延长（梯形近似）：只用当前块的斜率，隔得远时会沿切线冲过头
                    let predicted = cur.box.midY + (s + baseSlope(b)) / 2 * (b.box.midX - cur.box.midX) * aspect
                    let dy = abs(b.box.midY - predicted)
                    let h = max(cur.box.height, b.box.height)
                    guard dy < h * 0.55 else { continue }
                    let cost = dy / h * 2 + max(gap, 0)
                    if best == nil || cost < best!.cost { best = (j, cost) }
                }
                guard let next = best else { break }
                used.insert(next.i)
                chain.append(next.i)
                cur = blocks[next.i]
            }
            rows.append((blocks[start].box.midY, chain.map { blocks[$0].text }.joined(separator: " ")))
        }
        return rows.sorted { $0.y > $1.y }.map(\.text)
    }

    /// 曲面标签的候选归行：估计弯曲后拉平归行（行是抛物线：y = 倾斜直线 + c·(x − 0.5)²），以及沿块自身倾斜接行
    static func curvedAlternatives(_ blocks: [TextBlock], aspect: CGFloat = 1) -> [[String]] {
        var out: [[String]] = []
        let (c, slope) = estimateCurvature(blocks, aspect: aspect)
        if c != 0 { out.append(groupIntoLines(blocks, aspect: aspect, slope: slope, curvature: c)) }
        out.append(chainedRows(blocks, aspect: aspect))
        return out
    }

    /// 先按弯曲 c 把各块拉平，再在拉平后的块上估计倾斜（弯曲没去掉时，"数值列 → 百分比列"的下坡会被误当成整体倾斜）
    private static func decurved(_ blocks: [TextBlock], _ c: CGFloat) -> [TextBlock] {
        guard c != 0 else { return blocks }
        return blocks.map { b in
            var t = b
            let x = b.box.midX - 0.5
            t.box.origin.y -= c * x * x
            return t
        }
    }

    /// 估计弯曲程度 c 和倾斜：试一组 c，拉平后估倾斜，看每块能否和水平方向隔开的另一块对齐（同一行的名称和数值）。
    /// 对得最齐的 c 胜出；差不多时取更接近 0 的（平的标签不受影响）
    static func estimateCurvature(_ blocks: [TextBlock], aspect: CGFloat = 1) -> (curvature: CGFloat, slope: CGFloat) {
        let flatSlope = estimateSlope(blocks, aspect: aspect)
        guard blocks.count >= 4 else { return (0, flatSlope) }
        func cost(_ bs: [TextBlock], slope: CGFloat) -> CGFloat {
            func lv(_ b: TextBlock) -> CGFloat { b.box.midY - slope * b.box.midX * aspect }
            var total: CGFloat = 0
            for a in bs {
                var best: CGFloat = 1
                for b in bs where abs(b.box.midX - a.box.midX) > 0.15
                    && abs(a.box.height - b.box.height) < max(a.box.height, b.box.height) * 0.5 {
                    best = min(best, abs(lv(a) - lv(b)) / max(a.box.height, 0.001))
                }
                total += best
            }
            return total
        }
        let flat = cost(blocks, slope: flatSlope)
        let tried = (-30...30).map { i -> (c: CGFloat, slope: CGFloat, cost: CGFloat) in
            guard i != 0 else { return (0, flatSlope, flat) }
            let c = CGFloat(i) * 0.01
            let bs = decurved(blocks, c)
            let sl = estimateSlope(bs, aspect: aspect)
            return (c, sl, cost(bs, slope: sl))
        }
        guard let minCost = tried.map(\.cost).min() else { return (0, flatSlope) }
        // 和最优差不多（2% 以内）的里取最接近 0 的
        let best = tried.filter { $0.cost <= minCost * 1.02 + 0.0001 }.min { abs($0.c) < abs($1.c) }!
        // 明显比按平的对得更齐才算弯
        return best.cost < flat * 0.85 ? (best.c, best.slope) : (0, flatSlope)
    }

    static func groupIntoLines(_ blocks: [TextBlock], aspect: CGFloat = 1) -> [String] {
        groupIntoLines(blocks, aspect: aspect, slope: estimateSlope(blocks, aspect: aspect), curvature: 0)
    }

    static func groupIntoLines(_ blocks: [TextBlock], aspect: CGFloat, slope: CGFloat, curvature c: CGFloat) -> [String] {
        func level(_ b: TextBlock) -> CGFloat {
            let x = b.box.midX - 0.5
            return b.box.midY - slope * b.box.midX * aspect - c * x * x
        }

        var rows: [(y: CGFloat, height: CGFloat, items: [TextBlock])] = []
        for b in blocks.sorted(by: { level($0) > level($1) }) {
            let y = level(b)
            if let last = rows.last, abs(last.y - y) < max(last.height, b.box.height) * 0.6 {
                let n = CGFloat(last.items.count)
                rows[rows.count - 1].y = (last.y * n + y) / (n + 1)
                rows[rows.count - 1].items.append(b)
            } else {
                rows.append((y, b.box.height, [b]))
            }
        }
        return rows.map { $0.items.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
