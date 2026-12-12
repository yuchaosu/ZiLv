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
        servingGrams = grams
    }
}

/// 营养标签规则解析（不依赖 LLM）：自动区分中国 GB 28050 营养成分表与美国 FDA Nutrition Facts
enum NutritionLabelParser {
    /// 识别出的一行文字（同一行的多个文本块已按 x 顺序拼接）
    /// 两种阅读顺序各解析一次（按行 / 按块从上到下），取更完整、能量与三大营养素更吻合的一个
    static func parse(lines: [String], blocks: [String]) -> LabelReading {
        var best = parse(lines: lines)
        guard !blocks.isEmpty else { return best }
        for c in [parse(lines: blocks), parse(lines: blocks, sequential: true)] where score(c) > score(best) { best = c }
        return best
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
        return isUS && !hasChinese ? parseUS(lines: lines, sequential: sequential) : parseChina(lines: lines, sequential: sequential)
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
    static func parseChina(lines: [String], sequential: Bool = false) -> LabelReading {
        var r = LabelReading()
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
        var t = s.replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
        // 小数逗号：6,5g → 6.5g
        // 千位分隔：1,200mg → 1200mg（逗号后正好 3 位）；其余是小数逗号：6,5g → 6.5g
        t = t.replacingOccurrences(of: #"(\d),(\d{3})(?!\d)"#, with: "$1$2", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(\d),(\d{1,2})(?!\d)"#, with: "$1.$2", options: .regularExpression)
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
    }

    static func lines(in image: UIImage) async throws -> [String] {
        try await recognize(in: image).lines
    }

    static func recognize(in image: UIImage) async throws -> Recognized {
        guard let cg = image.cgImage else { return Recognized(lines: [], blocks: []) }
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
                    let aspect = h > 0 ? w / h : 1
                    let blocks = obs.compactMap { o -> TextBlock? in
                        guard let t = o.topCandidates(1).first?.string else { return nil }
                        return TextBlock(text: t, box: o.boundingBox, bottomLeft: o.bottomLeft, bottomRight: o.bottomRight)
                    }
                    cont.resume(returning: Recognized(lines: groupIntoLines(blocks, aspect: aspect),
                                                      blocks: orderedBlocks(blocks, aspect: aspect)))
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

    static func groupIntoLines(_ blocks: [TextBlock], aspect: CGFloat = 1) -> [String] {
        let slope = estimateSlope(blocks, aspect: aspect)
        func level(_ b: TextBlock) -> CGFloat { b.box.midY - slope * b.box.midX * aspect }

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
