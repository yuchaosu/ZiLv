import Foundation

// 配料表解析（纯规则）：中文“、，；（）【】”与英文逗号分隔，嵌套括号（“食品添加剂（山梨酸钾、柠檬黄）”），
// 全角 / 繁体统一，识别 E 编号与 INS 编号，去掉百分比和 OCR 杂字。

/// 文本规范化与比对用的小工具
enum IngredientText {
    /// 全角转半角、繁体转简体、各种括号统一成 ( )，引号统一
    static func normalize(_ s: String) -> String {
        var t = s.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? s
        t = t.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? t
        let map: [Character: String] = ["【": "(", "】": ")", "〔": "(", "〕": ")", "［": "(", "］": ")", "[": "(", "]": ")",
                                        "{": "(", "}": ")", "〈": "(", "〉": ")", "《": "", "》": "", "’": "'", "‘": "'",
                                        "“": "", "”": "", "\"": "", "﹑": "、", "，": ",", "；": ";", "：": ":", "。": "。",
                                        "\u{3000}": " ", "\t": " ", "\r": "\n",
                                        // 全角转半角会把“。、「」”变成半角形式，再换回来
                                        "｡": "。", "､": "、", "｢": "", "｣": "", "「": "", "」": ""]
        var out = ""
        out.reserveCapacity(t.count)
        for c in t { if let r = map[c] { out += r } else { out.append(c) } }
        return out
    }

    static func isCJK(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u)
    }

    static func isASCII(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.isASCII } }

    /// 去掉汉字之间的空格（OCR 常把“山 梨 酸 钾”分开），其余连续空白合成一个
    static func squeezeSpaces(_ s: String) -> String {
        let chars = Array(s)
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "\n" {
                var j = i
                while j < chars.count, chars[j] == " " || chars[j] == "\n" { j += 1 }
                let prev = out.last, next = j < chars.count ? chars[j] : nil
                let cjkJoin = (prev.map(isCJK) ?? true) || (next.map(isCJK) ?? true)
                    || prev.map { "(、,;:)".contains($0) } == true || next.map { "(、,;:)".contains($0) } == true
                if !cjkJoin { out.append(" ") }
                i = j
            } else {
                out.append(c); i += 1
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// 比对用的键：规范化、小写、去空格（英文保留单词间一个空格）、去掉首尾标点
    static func key(_ s: String) -> String {
        // 规范化要走 ICU 转换（全角 / 繁简），较慢；词表里的固定词每次分析都会反复算，记住结果
        if let hit = keyCache.object(forKey: s as NSString) { return hit as String }
        var t = squeezeSpaces(normalize(s).lowercased())
        t = t.replacingOccurrences(of: "\\s*-\\s*", with: "-", options: .regularExpression)
        let out = t.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:、*·•-_/'").union(.whitespacesAndNewlines))
        keyCache.setObject(out as NSString, forKey: s as NSString)
        return out
    }

    /// key() 的结果缓存（NSCache 线程安全，内存紧张时自动清理）
    private static let keyCache: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.countLimit = 20_000
        return c
    }()

    /// 英文按完整单词（前后不是字母）判断包含
    static func containsWord(_ text: String, _ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        var start = text.startIndex
        while let r = text.range(of: word, range: start..<text.endIndex) {
            let before = r.lowerBound == text.startIndex ? nil : text[text.index(before: r.lowerBound)]
            let after = r.upperBound == text.endIndex ? nil : text[r.upperBound]
            if !(before?.isLetter ?? false), !(after?.isLetter ?? false) { return true }
            start = text.index(after: r.lowerBound)
        }
        return false
    }

    /// 编辑距离（超过 limit 提前结束）
    static func editDistance(_ a: String, _ b: String, limit: Int) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > limit { return limit + 1 }
        var prev = Array(0...y.count)
        for i in 1...max(x.count, 1) where !x.isEmpty {
            var cur = [i] + Array(repeating: 0, count: y.count)
            var rowMin = i
            for j in 1...max(y.count, 1) where !y.isEmpty {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > limit { return limit + 1 }
            prev = cur
        }
        return x.isEmpty ? y.count : prev[y.count]
    }

    /// 编号规范化：“E-211”“INS No. 211”“e2ll”（OCR 把 1 读成 l）→ “211”；“160a(ii)”→“160aii”
    static func normalizeCode(_ raw: String) -> String {
        var t = normalize(raw).lowercased()
        t = t.replacingOccurrences(of: "^\\s*(ins|e)\\s*(no\\.?|n°)?\\s*-?\\s*", with: "", options: .regularExpression)
        t = t.filter { !" ()-.".contains($0) }
        // 前面的数字部分：o → 0、l / i / | → 1（OCR 常见错认）
        var out = "", inDigits = true
        for c in t {
            if inDigits {
                switch c {
                case "o": out.append("0"); continue
                case "l", "|": out.append("1"); continue
                default: break
                }
                if !c.isNumber { inDigits = false }
            }
            out.append(c)
        }
        return out
    }

    /// 一段文字里的 E / INS 编号（“E211”“INS 330”“e 150d”），和去掉编号后的文字
    private static let codeRegex = try? NSRegularExpression(
        pattern: "(?<![a-z])(?:e|ins)\\s*(?:no\\.?\\s*)?-?\\s*([0-9ol]{3,4}[a-e]?(?:\\s*\\(?\\s*(?:i{1,3}|iv|v)\\s*\\)?)?)(?![0-9a-z])",
        options: [.caseInsensitive])

    static func extractCodes(_ s: String) -> (codes: [String], rest: String) {
        guard let re = codeRegex else { return ([], s) }
        let ns = s as NSString
        var codes: [String] = []
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let digits = ns.substring(with: m.range(at: 1))
            // 至少要有一个真正的数字，避免把英文单词当编号
            guard digits.contains(where: \.isNumber) else { continue }
            codes.append(normalizeCode(digits))
        }
        let rest = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        return (codes, rest)
    }
}

/// 解析出的一样配料
struct ParsedIngredient: Equatable, Hashable {
    /// 清理后的名称（去掉百分比、编号）
    var name: String
    /// 0 = 配料表第一层；1 = 括号里的
    var depth: Int
    /// 所属第一层配料的序号（从 0 开始；配料表按加入量递减排列）
    var topIndex: Int
    /// 标出的 INS / E 编号
    var codes: [String] = []
    /// 括注或上一层给出的功能类别（“山梨酸钾（防腐剂）”“防腐剂（…）”）
    var classHint: AdditiveCategory? = nil
    /// 在“食品添加剂（…）”这类总称的括号里
    var inAdditiveGroup = false
    /// 本身是总称（“食品添加剂”“防腐剂”），括号里才是具体配料
    var isGroupLabel = false
}

struct ParsedIngredientList: Equatable {
    var items: [ParsedIngredient] = []
    /// “致敏物质提示：含有小麦、大豆”
    var allergenStatement = ""
    /// 第一层配料数
    var topLevelCount = 0
    /// 具体配料（不含“食品添加剂”这类总称）
    var ingredients: [ParsedIngredient] { items.filter { !$0.isGroupLabel } }
}

enum IngredientParser {
    /// 配料表标题：“配料”“Ingredients”冒号可省；“原料”“成分”必须带冒号（避免“原料奶”）
    private static let strongHeader = "(配料表|配料|ingredients|ingredient|ingrédients|zutaten)\\s*:?"
    private static let weakHeader = "(原料与辅料|原辅料|原料|主要成分|成分)\\s*:"
    /// 配料表之后常见的内容：到这里就结束
    static let stopWords = ["营养成分表", "营养成分", "营养标签", "产品标准", "执行标准", "产品标准号", "生产日期", "保质期", "贮存条件", "贮存方法", "储存条件",
                            "储存方法", "贮藏", "净含量", "规格", "生产许可证", "食品生产许可", "生产商", "制造商", "生产者", "委托方", "受委托", "经销商",
                            "地址", "电话", "产地", "原产国", "食用方法", "使用方法", "注意事项", "温馨提示", "保存方法", "开封后", "条形码",
                            "nutrition facts", "nutrition information", "best before", "use by", "net wt", "net weight", "manufactured",
                            "distributed", "storage", "keep refrigerated", "store in", "produced by", "made in", "packed"]
    private static let allergenHeaders = "(致敏物质提示|致敏物质|致敏原|过敏原信息|过敏原提示|过敏原|过敏信息|allergen information|allergens|allergy advice|contains)"

    // MARK: 从 OCR 行里找出配料表

    /// 从拍到的整张标签（可能同时有营养成分表）里找出配料表一段；没找到“配料”字样返回 nil
    static func extractSection(lines raw: [String]) -> String? {
        let lines = raw.map { IngredientText.normalize($0).trimmingCharacters(in: .whitespaces) }
        guard let header = try? NSRegularExpression(pattern: "^\\W*(" + strongHeader + "|" + weakHeader + ")", options: [.caseInsensitive]),
              let inline = try? NSRegularExpression(pattern: "(配料表|配料|ingredients)\\s*:", options: [.caseInsensitive]) else { return nil }
        var out: [String] = []
        var started = false
        var allergenLine: String?
        for line in lines {
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            if !started {
                var after: String?
                if let m = inline.firstMatch(in: line, range: full) {
                    after = ns.substring(from: m.range.location + m.range.length)
                } else if let m = header.firstMatch(in: line, range: full) {
                    after = ns.substring(from: m.range.location + m.range.length)
                }
                if let a = after {
                    started = true
                    let (body, stopped) = cut(a)
                    if !body.trimmingCharacters(in: .whitespaces).isEmpty { out.append(body) }
                    if stopped { break }
                }
                continue
            }
            if isNutritionRow(line) { break }
            if allergenStart(line) { allergenLine = line; break }
            let (body, stopped) = cut(line)
            if !body.trimmingCharacters(in: .whitespaces).isEmpty { out.append(body) }
            if stopped { break }
        }
        // 致敏物质提示常在配料表后面几行
        if allergenLine == nil { allergenLine = lines.first(where: allergenStart) }
        guard started else { return nil }
        var text = joinLines(out)
        if let a = allergenLine { text += (text.isEmpty ? "" : "\n") + a }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 ? trimmed : nil
    }

    private static func allergenStart(_ line: String) -> Bool {
        line.range(of: "^\\W*" + allergenHeaders + "\\s*[:]", options: [.regularExpression, .caseInsensitive]) != nil
            || line.range(of: "^\\W*(致敏物质|过敏原)", options: .regularExpression) != nil
    }

    /// 营养成分表的一行（“能量 1500 千焦”“项目 每100克 NRV%”）
    private static func isNutritionRow(_ line: String) -> Bool {
        let l = line.lowercased()
        if l.contains("nrv") || l.hasPrefix("项目") { return true }
        return l.range(of: "^(能量|蛋白质|脂肪|碳水化合物|钠|calories|total fat|sodium|protein)\\s*[0-9]", options: .regularExpression) != nil
    }

    /// 在停止词处截断；返回截下的前半段，以及是否遇到了停止词
    private static func cut(_ s: String) -> (String, Bool) {
        let lower = s.lowercased()
        var best: String.Index?
        for w in stopWords {
            if let r = lower.range(of: w), best == nil || r.lowerBound < best! { best = r.lowerBound }
        }
        guard let b = best else { return (s, false) }
        let offset = lower.distance(from: lower.startIndex, to: b)
        return (String(s.prefix(offset)), true)
    }

    /// 多行拼成一段：中文行尾直接接下一行，英文行尾加空格，行尾连字符去掉
    static func joinLines(_ lines: [String]) -> String {
        var out = ""
        for l in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty {
            if out.isEmpty { out = l; continue }
            if out.hasSuffix("-"), let f = l.first, f.isLetter, !IngredientText.isCJK(f) { out.removeLast(); out += l; continue }
            let a = out.last!, b = l.first!
            out += (IngredientText.isCJK(a) || IngredientText.isCJK(b) || "、(".contains(a) || ",;)、".contains(b)) ? "" : " "
            out += l
        }
        return out
    }

    // MARK: 解析

    private indirect enum Node {
        case item(text: String, children: [Node])
    }

    static func parse(_ text: String) -> ParsedIngredientList {
        var t = IngredientText.normalize(text)
        var result = ParsedIngredientList()

        // 致敏物质提示单独拿出来
        if let re = try? NSRegularExpression(pattern: allergenHeaders + "\\s*[:]\\s*([^\\n。]*)", options: [.caseInsensitive]) {
            let ns = t as NSString
            var statements: [String] = []
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                statements.append(ns.substring(with: m.range(at: 2)))
            }
            result.allergenStatement = statements.joined(separator: "；")
            t = re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: ns.length), withTemplate: "\n")
        }
        // “Contains 2% or less of:”“含量 2% 以下的：”只是分隔说明
        t = t.replacingOccurrences(of: "(contains\\s+)?(less than\\s+)?[0-9.]+\\s*%\\s*(or less\\s+)?of\\s*:?", with: ",",
                                   options: [.regularExpression, .caseInsensitive])
        // 标题：“配料表：”“Ingredients:”
        t = t.replacingOccurrences(of: "^\\W*(" + strongHeader + "|" + weakHeader + ")", with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "(配料表|配料|ingredients)\\s*:", with: ",", options: [.regularExpression, .caseInsensitive])
        // 粘贴了整张标签：截掉后面的内容
        t = cut(t).0
        // “单,双甘油脂肪酸酯”里的逗号不是分隔
        t = t.replacingOccurrences(of: "单\\s*[,、]\\s*双", with: "单双", options: .regularExpression)
        // 多行拼接（OCR 换行）
        t = joinLines(t.components(separatedBy: "\n"))
        t = IngredientText.squeezeSpaces(t)

        let nodes = split(Array(t))
        var top = 0
        for n in nodes {
            let before = result.items.count
            flatten(n, depth: 0, topIndex: top, hint: nil, inGroup: false, into: &result.items)
            if result.items.count > before { top += 1 }
        }
        result.topLevelCount = top
        return result
    }

    /// 按第一层的分隔符切开；括号里的递归
    private static func split(_ chars: [Character]) -> [Node] {
        var nodes: [Node] = []
        var name = "", children: [Node] = []
        var i = 0
        func flush() {
            let n = name.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty || !children.isEmpty { nodes.append(.item(text: n, children: children)) }
            name = ""; children = []
        }
        while i < chars.count {
            let c = chars[i]
            if c == "(" {
                // 找到配对的右括号（没有就到结尾：OCR 漏了括号）
                var depth = 1, j = i + 1
                while j < chars.count, depth > 0 {
                    if chars[j] == "(" { depth += 1 } else if chars[j] == ")" { depth -= 1 }
                    if depth > 0 { j += 1 }
                }
                let inner = Array(chars[(i + 1)..<min(j, chars.count)])
                children += split(inner)
                // 括号里只有一个词时也保留原文，供“焦糖色（亚硫酸铵法）”这类括注合并
                i = j + 1
                continue
            }
            if c == ")" { i += 1; continue }
            let isSep: Bool = {
                if "、;。".contains(c) { return true }
                if c == "," {
                    // 数字里的逗号（1,2-丙二醇）不是分隔
                    let p = i > 0 ? chars[i - 1] : " ", n = i + 1 < chars.count ? chars[i + 1] : " "
                    return !(p.isNumber && n.isNumber)
                }
                return false
            }()
            if isSep { flush() } else { name.append(c) }
            i += 1
        }
        flush()
        return nodes
    }

    /// 百分比、含量说明、首尾杂字去掉
    static func clean(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "[≥≤<>]?\\s*[0-9]+(\\.[0-9]+)?\\s*%", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(添加量|含量)\\s*[≥≤<>]?\\s*$", with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .:*·•-_/'|~").union(.whitespacesAndNewlines))
        // 只剩数字 / 标点的是 OCR 杂字
        if t.allSatisfy({ !$0.isLetter && !IngredientText.isCJK($0) }) { return "" }
        return t
    }

    /// 括号里的东西是不是只是说明（不是一样配料）：“含苯丙氨酸”“以…计”“亚硫酸铵法”“for color”
    private static func qualifier(_ s: String) -> (merge: Bool, ignore: Bool) {
        let t = IngredientText.key(s)
        if t.isEmpty { return (false, true) }
        if t.hasSuffix("法") || t.hasSuffix("生产") || t.hasPrefix("加氨") { return (true, false) }
        if t.hasPrefix("含") || t.hasPrefix("以") || t.hasPrefix("来源") || t.hasPrefix("来自") || t.hasPrefix("提供")
            || t.hasPrefix("非转基因") || t.hasPrefix("转基因") || t.hasPrefix("产地") || t.hasPrefix("国产") || t.hasPrefix("进口") { return (false, true) }
        if t.range(of: "^(for|to|as|from|added|used)\\b", options: .regularExpression) != nil { return (false, true) }
        if ["天然", "合成", "人工", "iii", "iv", "ii", "i", "class iv", "class iii", "organic", "有机"].contains(t) { return (false, true) }
        return (false, false)
    }

    private static func flatten(_ node: Node, depth: Int, topIndex: Int, hint: AdditiveCategory?, inGroup: Bool,
                                into out: inout [ParsedIngredient]) {
        guard case let .item(text, children) = node else { return }
        var (codes, rest) = IngredientText.extractCodes(text)
        var classHint = hint
        // “甜味剂:阿斯巴甜”“Sweetener: Aspartame”
        if let colon = rest.firstIndex(of: ":") {
            let before = String(rest[..<colon]), after = String(rest[rest.index(after: colon)...])
            if let c = AdditiveCatalog.classWord(before) {
                classHint = c ?? classHint
                rest = after
            } else if !after.trimmingCharacters(in: .whitespaces).isEmpty {
                rest = after
            }
        }
        var name = clean(rest)
        var realChildren: [Node] = []
        var childHint: AdditiveCategory?
        // 上一层是总称（“食品添加剂（E330、防腐剂）”）：括号里的编号、类别词都是各自一样配料
        let parentIsClass = AdditiveCatalog.classWord(name) != nil
        for child in children {
            guard case let .item(ct, cc) = child else { continue }
            if cc.isEmpty {
                let (cCodes, cRest) = IngredientText.extractCodes(ct)
                // “(211)”“(INS 211)”：中国标签上的 INS 编号
                let bare = IngredientText.normalizeCode(cRest.trimmingCharacters(in: .whitespaces))
                let isBareCode = bare.count >= 3 && bare.count <= 7 && bare.first?.isNumber == true
                    && bare.range(of: "^[0-9]{3,4}[a-e]?(i{1,3}|iv|v)?$", options: .regularExpression) != nil
                let cName = isBareCode ? "" : clean(cRest)
                if cName.isEmpty {
                    if parentIsClass && (isBareCode || !cCodes.isEmpty) {
                        realChildren.append(.item(text: isBareCode ? "INS " + bare : ct, children: []))
                    } else {
                        codes += cCodes
                        if isBareCode { codes.append(bare) }
                    }
                    continue
                }
                if let c = AdditiveCatalog.classWord(cName) {
                    if parentIsClass { realChildren.append(child); continue }
                    childHint = c ?? childHint; codes += cCodes; continue
                }
                let q = qualifier(cName)
                if q.merge { name += cName; continue }
                if q.ignore { continue }
            }
            realChildren.append(child)
        }
        let groupHint = AdditiveCatalog.classWord(name)
        let isGroup = groupHint != nil && !realChildren.isEmpty
        if !name.isEmpty || !codes.isEmpty {
            out.append(ParsedIngredient(name: name.isEmpty ? codes.map { "E" + $0.uppercased() }.joined(separator: " ") : name,
                                        depth: depth, topIndex: topIndex, codes: codes,
                                        classHint: childHint ?? groupHint.flatMap { $0 } ?? classHint,
                                        inAdditiveGroup: inGroup, isGroupLabel: isGroup))
        }
        let nextHint = isGroup ? (groupHint.flatMap { $0 } ?? classHint) : classHint
        for c in realChildren {
            flatten(c, depth: depth + 1, topIndex: topIndex, hint: isGroup ? nextHint : nil, inGroup: inGroup || isGroup, into: &out)
        }
    }
}
