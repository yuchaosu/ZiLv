import Foundation

// 生成的添加剂 / 配料词典（Data/Additives/additives.json，由 tools/additives/build_additives.py 从
// GB 2760-2024、英国 FSA 许可添加剂与 E 编号、FDA Substances Added to Food / 色素状态表 / GRAS 通知生成）。
//
// 只做“认出来是什么”：名称、INS / E 编号、功能类别、中国 / 欧盟 / 美国的许可状态。
// 手写的 AdditiveCatalog 优先（有说明、地区提示）；这里补上它没有收录的添加剂，并把常见配料归类，
// 让配料表上几乎每一项都能落到一个类别。第一次用到时才加载（约 0.25 MB），查找全部走预先建好的字典。

/// 某地的许可状态
enum RegulatoryStatus: String {
    /// 许可使用（GB 2760 / 欧盟 E 编号表 / FDA 法规或 GRAS）
    case permitted = "p"
    /// 有编号，但不在该地的许可清单里
    case notListed = "n"
    /// 已禁用或已撤销许可
    case banned = "x"
    case unknown = "u"

    var title: String {
        switch self {
        case .permitted: return "许可"
        case .notListed: return "未列入"
        case .banned: return "禁用"
        case .unknown: return "未知"
        }
    }
}

/// 词典里的一项添加剂 / 加工助剂 / 酶制剂 / 香料
struct AdditiveRecord: Identifiable, Hashable {
    enum Kind: String { case additive = "a", processingAid = "p", enzyme = "e", flavoring = "f" }

    let id: String
    let kind: Kind
    let cn: String?
    let en: String?
    /// 规范化的 INS / E 编号：“211”“150d”“160aii”
    let codes: [String]
    let synonyms: [String]
    let category: AdditiveCategory
    /// GB 2760 的功能栏（“防腐剂、抗氧化剂”）
    let function: String?
    var china: RegulatoryStatus
    let eu: RegulatoryStatus
    let us: RegulatoryStatus
    /// FDA 依据：“21 CFR 172.800”“GRN 790”
    let cfr: [String]
    /// 只按全名匹配、并且排在常见配料之后（FDA 独有的英文名、香料、加工助剂）
    let weak: Bool

    var displayName: String { cn ?? en ?? id }

    /// “INS 160a(ii) / E160a(ii)”
    var codeText: String? {
        guard !codes.isEmpty else { return nil }
        return codes.prefix(4).map(Self.pretty).joined(separator: "、")
    }

    /// “160aii”→“160a(ii)”
    static func pretty(_ c: String) -> String {
        if let r = c.range(of: "(i{1,3}|iv|v|vi)$", options: .regularExpression), r.lowerBound != c.startIndex,
           c[c.index(before: r.lowerBound)].isNumber || c[c.index(before: r.lowerBound)].isLetter {
            return String(c[..<r.lowerBound]) + "(" + c[r] + ")"
        }
        return c
    }

    var functionText: String { function ?? category.title }

    func status(_ s: HealthStandard) -> RegulatoryStatus {
        switch s {
        case .china: return china
        case .eu: return eu
        case .fda: return us
        }
    }

    /// 给词典外（生成数据里）的添加剂按所选标准写的短说明与级别
    func regionalNote(_ s: HealthStandard) -> RegionalNote {
        let st = status(s)
        let what = kind == .flavoring ? "食品用香料" : (kind == .processingAid ? "加工助剂" : (kind == .enzyme ? "酶制剂" : functionText))
        let tier: AdditiveTier = st == .banned ? .caution : (st == .notListed ? .note : .permitted)
        var parts: [String] = []
        switch s {
        case .china:
            switch st {
            case .permitted: parts.append("中国许可使用的\(what)，按规定范围和限量使用。")
            case .notListed: parts.append("不在中国许可的添加剂名单里。")
            case .banned: parts.append("中国不许可使用。")
            case .unknown: parts.append("\(what)；中国许可状态未知。")
            }
        case .eu:
            switch st {
            case .permitted: parts.append("欧盟许可的\(what)\(codes.first.map { "（E\(Self.pretty($0))）" } ?? "")，按规定范围和限量使用。")
            case .notListed: parts.append("不在欧盟许可的添加剂名单里。")
            case .banned: parts.append("欧盟已不再许可用于食品。")
            case .unknown: parts.append("\(what)；欧盟许可状态未知。")
            }
        case .fda:
            switch st {
            case .permitted: parts.append("美国 FDA 许可或公认安全的\(what)。")
            case .notListed: parts.append("美国 FDA 未许可用于食品。")
            case .banned: parts.append("美国 FDA 禁止或已撤销用于食品。")
            case .unknown: parts.append("\(what)；美国许可状态未知（FDA 名单不完整）。")
            }
        }
        return RegionalNote(tier: tier, note: parts.joined())
    }

    /// 转成 ProductHealth 用的条目（id 以 “db:” 开头，说明按标准由 regionalNote 给出）
    var asEntry: AdditiveEntry {
        AdditiveEntry(id: "db:" + id, name: displayName, category: category, tier: .permitted,
                      synonyms: [], codes: codes, note: "")
    }
}

/// 不是添加剂的配料类别
enum IngredientGroup: String, CaseIterable, Identifiable {
    case water, sugar, oil, grain, starch, protein, dairy, egg, meat, seafood, vegetable, fruit, nut, legume, seasoning, spice,
         fortifier, novel, fiber, cocoa, beverage, alcohol, microbe, extract, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .water: return "水"
        case .sugar: return "糖 / 糖浆"
        case .oil: return "油脂"
        case .grain: return "谷物 / 面粉"
        case .starch: return "淀粉"
        case .protein: return "蛋白配料"
        case .dairy: return "乳制品"
        case .egg: return "蛋类"
        case .meat: return "肉类"
        case .seafood: return "水产"
        case .vegetable: return "蔬菜 / 菌藻"
        case .fruit: return "水果 / 果汁"
        case .nut: return "坚果 / 种子"
        case .legume: return "豆类"
        case .seasoning: return "调味料"
        case .spice: return "香辛料"
        case .fortifier: return "营养强化剂"
        case .novel: return "新食品原料"
        case .fiber: return "膳食纤维"
        case .cocoa: return "可可 / 巧克力"
        case .beverage: return "茶 / 咖啡"
        case .alcohol: return "酒类"
        case .microbe: return "菌种 / 酵母"
        case .extract: return "植物提取物"
        case .other: return "其他配料"
        }
    }
}

/// 一样配料归到哪一类
enum IngredientMatch: Equatable {
    case additive(AdditiveRecord)
    case ingredient(IngredientGroup)
}

final class AdditiveDatabase {
    /// 第一次用到时加载
    static let shared = AdditiveDatabase()

    let records: [AdditiveRecord]
    /// 常见配料名称数
    let lexiconCount: Int
    private var strong: [String: Int] = [:]
    private var weak: [String: Int] = [:]
    private var codes: [String: Int] = [:]
    /// 编号的数字部分（“952”→ 952(ii)、952(iv) 中的第一条）
    private var codeRoots: [String: Int] = [:]
    private var lexicon: [String: IngredientGroup] = [:]
    /// OCR 错一个字：强匹配名称（≥ 4 个汉字）删去一个字后的形式 → 记录
    private var deletions: [String: [Int]] = [:]
    private var maxCJK = 0
    private var maxWords = 1

    convenience init(bundle: Bundle = .main) {
        let url = bundle.url(forResource: "additives", withExtension: "json")
        self.init(data: url.flatMap { try? Data(contentsOf: $0) })
    }

    init(data: Data?) {
        guard let data, let file = try? JSONDecoder().decode(DataFile.self, from: data) else {
            records = []; lexiconCount = 0
            return
        }
        var recs: [AdditiveRecord] = []
        recs.reserveCapacity(file.items.count + file.flavors.count)
        for i in file.items {
            let st = Array(i.st ?? "uuu")
            func s(_ n: Int) -> RegulatoryStatus { n < st.count ? RegulatoryStatus(rawValue: String(st[n])) ?? .unknown : .unknown }
            recs.append(AdditiveRecord(id: i.k, kind: AdditiveRecord.Kind(rawValue: i.t) ?? .additive, cn: i.cn, en: i.en,
                                       codes: i.c ?? [], synonyms: i.s ?? [],
                                       category: AdditiveCategory(rawValue: i.cat ?? "") ?? .other, function: i.fn,
                                       china: s(0), eu: s(1), us: s(2), cfr: i.cfr ?? [], weak: i.w == 1))
        }
        // 人工核实过、官方清单里推不出来的状态（清单只列许可项，删除的项查不到）
        for (idx, r) in recs.enumerated() {
            if let o = Self.verifiedOverrides.first(where: { o in
                !Set(o.codes).isDisjoint(with: r.codes) || (r.en.map { o.en.contains($0.lowercased()) } ?? false)
            }) {
                if let c = o.china { recs[idx].china = c }
            }
        }
        for f in file.flavors where !f.isEmpty {
            recs.append(AdditiveRecord(id: "fl:" + f[0], kind: .flavoring, cn: f[0], en: nil, codes: [],
                                       synonyms: Array(f.dropFirst(2)), category: .flavoring, function: "食品用香料",
                                       china: .permitted, eu: .unknown,
                                       us: f.count > 1 ? RegulatoryStatus(rawValue: f[1]) ?? .unknown : .unknown, cfr: [], weak: true))
        }
        records = recs
        var lexCount = 0
        for (g, names) in file.lexicon {
            guard let group = IngredientGroup(rawValue: g) else { continue }
            for n in names {
                let k = Self.fold(n)
                if !k.isEmpty, lexicon[k] == nil { lexicon[k] = group; lexCount += 1 }
                if IngredientText.isASCII(k) { maxWords = max(maxWords, k.split(separator: " ").count) }
                else { maxCJK = max(maxCJK, k.count) }
            }
        }
        lexiconCount = lexCount
        for (idx, r) in recs.enumerated() {
            for c in r.codes where codes[c] == nil { codes[c] = idx }
            for c in r.codes { let d = String(c.prefix { $0.isNumber }); if codeRoots[d] == nil { codeRoots[d] = idx } }
            for n in [r.cn, r.en].compactMap({ $0 }) + r.synonyms {
                for k in Self.nameKeys(n) {
                    if r.weak {
                        if weak[k] == nil { weak[k] = idx }
                    } else if strong[k] == nil {
                        strong[k] = idx
                        if IngredientText.isASCII(k) { maxWords = max(maxWords, k.split(separator: " ").count) }
                        else {
                            maxCJK = max(maxCJK, k.count)
                            if k.count >= 4 {
                                for d in Self.deletions(of: k) where !(deletions[d]?.contains(idx) ?? false) {
                                    deletions[d, default: []].append(idx)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private struct DataFile: Decodable {
        struct Item: Decodable {
            let k: String
            let t: String
            let cn: String?
            let en: String?
            let c: [String]?
            let s: [String]?
            let cat: String?
            let fn: String?
            let st: String?
            let cfr: [String]?
            let w: Int?
        }
        let items: [Item]
        let flavors: [[String]]
        let lexicon: [String: [String]]
    }

    // MARK: 规范化

    /// 便宜的比对键（词典名称本来就是简体、半角）：小写，去掉汉字旁的空格，连字符两边不留空格，去首尾标点
    static func fold(_ s: String) -> String {
        let map: [Character: Character] = ["（": "(", "）": ")", "，": ",", "【": "(", "】": ")", "[": "(", "]": ")", "’": "'", "－": "-", "—": "-"]
        let chars = Array(s.lowercased())
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            var c = chars[i]
            if let m = map[c] { c = m }
            if c == " " || c == "\t" || c == "\n" {
                var j = i
                while j < chars.count, chars[j] == " " || chars[j] == "\t" || chars[j] == "\n" { j += 1 }
                let prev = out.last, next = j < chars.count ? chars[j] : nil
                let keep = prev.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == ")") } == true
                    && next.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "(") } == true
                if keep { out.append(" ") }
                i = j
                continue
            }
            out.append(c)
            i += 1
        }
        var t = String(out)
        let edge = CharacterSet(charactersIn: " .,;:、*·•-_/'").union(.whitespacesAndNewlines)
        t = t.trimmingCharacters(in: edge)
        return t
    }

    /// 一个名称在词典里的几种写法：原样；去掉括号内容（“聚氧乙烯(20)山梨醇酐单油酸酯”）；去掉括号保留内容
    static func nameKeys(_ name: String) -> [String] {
        let k = fold(name)
        guard !k.isEmpty else { return [] }
        var out = [k]
        if k.contains("(") {
            let noGroup = k.replacingOccurrences(of: "\\([^()]*\\)", with: "", options: .regularExpression)
            let noParens = k.replacingOccurrences(of: "[()]", with: "", options: .regularExpression)
            for v in [fold(noGroup), fold(noParens)] where !v.isEmpty && !out.contains(v) { out.append(v) }
        }
        return out
    }

    private static func deletions(of k: String) -> [String] {
        let chars = Array(k)
        return chars.indices.map { i in var c = chars; c.remove(at: i); return String(c) }
    }

    private static let hydrate = try? NSRegularExpression(pattern: "^(一水合|二水合|一水|二水|三水|五水|六水|七水|十水|无水)|(一水合物|二水合物|一水|二水|三水|五水|六水|七水|十水|无水)$|\\((一水|二水|无水)\\)$")
    private static let saltSuffix = ["钠盐": "钠", "钾盐": "钾", "钙盐": "钙", "镁盐": "镁", "铵盐": "铵", "锌盐": "锌"]

    /// 配料名的几种查法：原样；去掉“食品级 / 食用”等前缀、结晶水；“钠盐”→“钠”；英文复数
    static func queryKeys(_ raw: String) -> [String] {
        var k = fold(IngredientText.key(raw))
        guard !k.isEmpty else { return [] }
        var out = [k]
        func add(_ s: String) { let f = fold(s); if !f.isEmpty, !out.contains(f) { out.append(f) } }
        for p in ["食品级", "食品用", "食用", "天然", "精制", "高纯度", "food grade ", "natural ", "organic ", "有机"] where k.hasPrefix(p) && k.count > p.count + 1 {
            k = String(k.dropFirst(p.count)); add(k)
        }
        if let re = hydrate {
            let ns = k as NSString
            let r = re.stringByReplacingMatches(in: k, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            if r != k { add(r) }
        }
        for (a, b) in saltSuffix where k.hasSuffix(a) { add(String(k.dropLast(a.count)) + b) }
        if k.contains("(") { for v in nameKeys(k).dropFirst() { add(v) } }
        if IngredientText.isASCII(k) {
            if k.hasSuffix("es"), k.count > 5 { add(String(k.dropLast(2))) }
            if k.hasSuffix("s"), k.count > 4 { add(String(k.dropLast())) }
            if k.hasPrefix("e ") || k.hasPrefix("ins ") { add(k.components(separatedBy: " ").dropFirst().joined(separator: " ")) }
        }
        return out
    }

    // MARK: 查找

    func record(code raw: String) -> AdditiveRecord? {
        let c = IngredientText.normalizeCode(raw)
        guard !c.isEmpty else { return nil }
        if let i = codes[c] { return records[i] }
        let noRoman = c.replacingOccurrences(of: "(i{1,3}|iv|v|vi)$", with: "", options: .regularExpression)
        if let i = codes[noRoman] { return records[i] }
        // 编号带罗马数字的子编号（“160a” 查 “160ai”）
        if let i = codes[c + "i"] { return records[i] }
        let digits = String(c.prefix { $0.isNumber })
        if digits.count >= 3, let i = codes[digits] ?? (c == digits ? codeRoots[digits] : nil) { return records[i] }
        return nil
    }

    /// 一样配料归到哪：添加剂（生成数据）或常见配料类别。手写词典之外的部分；nil = 认不出来
    func match(_ raw: String) -> IngredientMatch? {
        let keys = Self.queryKeys(raw)
        guard let k = keys.first else { return nil }
        // 1. 全名：添加剂 → 常见配料 → 只按全名的（香料、加工助剂、FDA 英文名）
        for v in keys { if let i = strong[v] { return .additive(records[i]) } }
        for v in keys { if let g = lexicon[v] { return .ingredient(g) } }
        for v in keys { if let i = weak[v] { return .additive(records[i]) } }
        // 2. 结尾是常见配料词（“鲜鸡肉”“有机全麦粉”）；包含添加剂全名（“山梨酸钾溶液”，只认 ≥ 3 个汉字的名称）。
        //    配料词在结尾而添加剂名不在时按配料（“辣椒红油”是油）
        let lex = lexiconMatch(k)
        let sub = strongSubstring(k)
        if let sub {
            let wins: Bool
            if let lex { wins = lex.atEnd == sub.atEnd ? sub.len >= lex.len : sub.atEnd } else { wins = true }
            if wins { return .additive(records[sub.index]) }
        }
        if let lex, lex.atEnd { return .ingredient(lex.group) }
        // 3. OCR 错一个字（≥ 4 个字的添加剂名）
        if let i = ocrMatch(k) { return .additive(records[i]) }
        if let lex { return .ingredient(lex.group) }
        // 4. 去掉盐的部分（“柠檬酸锌”→“柠檬酸”）
        if !IngredientText.isASCII(k), let acid = k.range(of: "酸", options: .backwards), acid.upperBound < k.endIndex,
           k.distance(from: acid.upperBound, to: k.endIndex) <= 3 {
            let base = String(k[..<acid.upperBound])
            if base.count >= 3, let i = strong[base] { return .additive(records[i]) }
        }
        // 5. 一般规律（“…油”“…提取物”）
        if let g = Self.suffixGroup(k) { return .ingredient(g) }
        return nil
    }

    /// 只要添加剂（ProductHealth 用）：配料词表命中的返回 nil
    func additive(_ raw: String) -> AdditiveRecord? {
        if case let .additive(r) = match(raw) { return r }
        return nil
    }

    /// 配料表上的一项对应的添加剂：先按标出的编号，再按名称
    func additive(for item: ParsedIngredient) -> AdditiveRecord? {
        for c in item.codes { if let r = record(code: c) { return r } }
        return item.name.isEmpty ? nil : additive(item.name)
    }

    /// 手写词典里认出的添加剂，在生成词典里的对应条目（用来显示英文名、编号与三地状态）
    func info(for a: FoundAdditive, item: ParsedIngredient) -> AdditiveRecord? {
        guard let e = a.entry else { return nil }
        let byName = additive(item.name) ?? additive(e.name)
        if let r = byName, e.codes.isEmpty || !Set(r.codes.map(Self.root)).isDisjoint(with: e.codes.map(Self.root)) { return r }
        for c in item.codes + e.codes { if let r = record(code: c) { return r } }
        return byName
    }

    private static func root(_ c: String) -> String { String(c.prefix { $0.isNumber }) }

    private func strongSubstring(_ k: String) -> (index: Int, len: Int, atEnd: Bool)? {
        if IngredientText.isASCII(k) {
            let words = k.split(separator: " ").map(String.init)
            guard words.count > 1 else { return nil }
            for n in stride(from: min(maxWords, words.count - 1), through: 1, by: -1) {
                for s in 0...(words.count - n) {
                    let phrase = words[s..<(s + n)].joined(separator: " ")
                    if phrase.count >= 5, let i = strong[phrase] { return (i, phrase.count, s + n == words.count) }
                }
            }
            return nil
        }
        let chars = Array(k)
        guard chars.count > 3 else { return nil }
        for len in stride(from: min(maxCJK, chars.count - 1), through: 3, by: -1) {
            for s in 0...(chars.count - len) {
                let sub = String(chars[s..<(s + len)])
                guard sub.contains(where: IngredientText.isCJK) else { continue }
                if let i = strong[sub] { return (i, len, s + len == chars.count) }
            }
        }
        return nil
    }

    private func lexiconMatch(_ k: String) -> (group: IngredientGroup, len: Int, atEnd: Bool)? {
        if IngredientText.isASCII(k) {
            let words = k.split(separator: " ").map(String.init)
            for n in stride(from: min(maxWords, words.count), through: 1, by: -1) {
                // 英文中心词在后：先看以最后一个词结尾的
                for s in stride(from: words.count - n, through: 0, by: -1) {
                    let phrase = words[s..<(s + n)].joined(separator: " ")
                    if let g = lexicon[phrase] { return (g, phrase.count, s + n == words.count) }
                }
            }
            return nil
        }
        let chars = Array(k)
        // 中文中心词在后：先看结尾（“鲜鸡肉”→“鸡肉”，单字只看结尾：“腌制鱼”→“鱼”）
        for len in stride(from: min(maxCJK, chars.count), through: 1, by: -1) {
            let sub = String(chars[(chars.count - len)...])
            if let g = lexicon[sub] { return (g, len, true) }
        }
        for len in stride(from: min(maxCJK, chars.count - 1), through: 2, by: -1) {
            for s in 0...(chars.count - len) {
                let sub = String(chars[s..<(s + len)])
                if let g = lexicon[sub] { return (g, len, false) }
            }
        }
        return nil
    }

    /// 词表里没有时的一般规律（中文看结尾，英文看最后一个词）
    static func suffixGroup(_ k: String) -> IngredientGroup? {
        let rules: [(String, IngredientGroup)] = [
            ("提取物", .extract), ("浸膏", .extract), ("萃取物", .extract), ("精油", .extract), ("浓缩液", .extract),
            ("油脂", .oil), ("油", .oil), ("脂", .oil), ("糖浆", .sugar), ("糖", .sugar), ("淀粉", .starch),
            ("汁", .fruit), ("果干", .fruit), ("果粒", .fruit), ("酱", .seasoning), ("调味料", .seasoning), ("调料", .seasoning),
            ("醋", .seasoning), ("菌", .microbe), ("酵母", .microbe), ("肉", .meat), ("肠", .meat), ("菇", .vegetable),
            ("菜", .vegetable), ("笋", .vegetable), ("豆", .legume), ("米", .grain), ("麦", .grain), ("面", .grain), ("饼", .grain),
            ("仁", .nut), ("籽", .nut), ("茶", .beverage), ("酒", .alcohol), ("花", .extract), ("叶", .extract), ("根", .extract),
            ("草", .extract), ("果", .fruit), ("粉", .other), ("丁", .other), ("片", .other), ("粒", .other), ("馅", .other),
            ("oil", .oil), ("flour", .grain), ("starch", .starch), ("syrup", .sugar), ("sugar", .sugar), ("juice", .fruit),
            ("extract", .extract), ("powder", .other), ("sauce", .seasoning), ("puree", .fruit), ("concentrate", .fruit),
            ("meal", .grain), ("protein", .protein), ("fiber", .fiber), ("fibre", .fiber), ("culture", .microbe), ("cultures", .microbe),
        ]
        if k.hasPrefix("维生素") || k.hasPrefix("vitamin") { return .fortifier }
        if IngredientText.isASCII(k) {
            guard let last = k.split(separator: " ").last.map(String.init) else { return nil }
            return rules.first { IngredientText.isASCII($0.0) && $0.0 == last }?.1
        }
        return rules.first { !IngredientText.isASCII($0.0) && k.hasSuffix($0.0) && k.count > $0.0.count }?.1
    }

    private func ocrMatch(_ k: String) -> Int? {
        guard !IngredientText.isASCII(k), k.count >= 4, k.count <= maxCJK + 1 else { return nil }
        var hits = Set<Int>()
        // 配料名多一个字 / 少一个字 / 错一个字
        for d in Self.deletions(of: k) {
            if let i = strong[d] { hits.insert(i) }
            for i in deletions[d] ?? [] { hits.insert(i) }
        }
        for i in deletions[k] ?? [] { hits.insert(i) }
        hits = hits.filter { i in
            let r = records[i]
            return ([r.cn, r.en].compactMap { $0 } + r.synonyms).contains { n in
                Self.nameKeys(n).contains { abs($0.count - k.count) <= 1 && IngredientText.editDistance($0, k, limit: 1) <= 1 }
            }
        }
        // 能对上不止一种时不猜
        let ids = Set(hits.map { records[$0].id })
        guard ids.count == 1, let i = hits.first else { return nil }
        return i
    }
}


extension AdditiveDatabase {
    /// 人工核实的地区状态覆盖（依据见 AdditiveCatalog 的依据注释）：
    /// - 偶氮甲酰胺 927a：GB 2760-2024 删除，2025-02-08 起中国不得使用
    static let verifiedOverrides: [(codes: [String], en: [String], china: RegulatoryStatus?)] = [
        (["927a"], ["azodicarbonamide"], .banned),
    ]
}
