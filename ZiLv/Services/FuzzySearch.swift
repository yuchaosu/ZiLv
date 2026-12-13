import Foundation

// 模糊搜索：本机、纯 Swift。所有搜索框共用（食物库、我的食材 / 成品、菜谱、快餐、动作库、运动选择、个人纪录）。
//
// 规范化：大小写、全角 → 半角、去掉标点和空格、繁体 → 简体、常见异体字统一。
// 拼音：每个汉字的全拼（ICU Han-Latin 逐字转写后去声调），支持全拼「jixiongrou」、首字母「jxr」、
//      部分全拼「jix」、汉字和拼音混输「鸡xr」。
// 容错：拉丁 / 拼音查询按 Damerau-Levenshtein（相邻换位算一次）在名称任意位置比对，4–7 个字母允许 1 处错，8 个以上允许 2 处；
//      中文查询 ≥3 个字时允许错 / 漏 / 多一个字；按顺序出现的字（子序列）也算，分数更低。
// 同义词：各数据自带的别名（食物别名、动作别名 / 变体），再加一张常见食物同义词表（番茄 / 西红柿、土豆 / 马铃薯…）。
// 排序：完全一致 > 别名完全一致 > 开头一致 > 词首一致 > 别名开头一致 > 拼音 > 包含 > 子序列 > 错字；同分按调用方给的优先级（常用 / 最近），再按名字短的在前。

// MARK: - 文字规范化

enum SearchText {
    /// 常见异体字 / 旧字形（繁简转换之后再统一）
    static let variantChars: [Character: Character] = [
        "蕃": "番", "菓": "果", "哩": "喱", "麪": "面", "糉": "粽", "裡": "里", "綫": "线", "痩": "瘦", "煑": "煮", "菸": "烟"
    ]

    private static let hantToHans = StringTransform("Hant-Hans")

    /// 规范化后的字符串（用于比较）
    static func normalize(_ s: String) -> String {
        String(String.UnicodeScalarView(normalizedScalars(s).scalars.compactMap(Unicode.Scalar.init)))
    }

    /// 规范化后的 Unicode 标量 + 每个「词」开头的位置（空格、标点、括号、中英文交界都算词的分界）
    static func normalizedScalars(_ s: String) -> (scalars: [UInt32], wordStarts: [Int]) {
        var text = s
        if s.unicodeScalars.contains(where: { $0.value > 0x7F }) {
            text = text.applyingTransform(hantToHans, reverse: false) ?? text
            text = String(text.map { variantChars[$0] ?? $0 })
        }
        text = text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: nil)
        var out: [UInt32] = []
        out.reserveCapacity(text.unicodeScalars.count)
        var starts: [Int] = []
        var boundary = true
        var lastHan: Bool?
        for u in text.unicodeScalars {
            guard isWordScalar(u) else { boundary = true; continue }
            let han = isHan(u.value)
            if boundary || (lastHan != nil && lastHan != han) { starts.append(out.count) }
            boundary = false
            lastHan = han
            out.append(u.value)
        }
        return (out, starts)
    }

    static func isWordScalar(_ u: Unicode.Scalar) -> Bool {
        let v = u.value
        if v < 0x80 { return (v >= 0x30 && v <= 0x39) || (v >= 0x61 && v <= 0x7A) || (v >= 0x41 && v <= 0x5A) }
        return isHan(v) || CharacterSet.alphanumerics.contains(u)
    }

    static func isHan(_ v: UInt32) -> Bool {
        (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF) || (v >= 0xF900 && v <= 0xFAFF) || (v >= 0x20000 && v <= 0x2A6DF)
    }

    static func isLatinLetter(_ v: UInt32) -> Bool { v >= 0x61 && v <= 0x7A }

    // MARK: 拼音

    private static let lock = NSLock()
    nonisolated(unsafe) private static var pinyinCache: [UInt32: [UInt8]] = [:]

    /// 一个汉字的拼音（小写、无声调，ASCII）；多音字取最常用读音
    static func pinyin(_ han: UInt32) -> [UInt8] {
        lock.lock()
        if let p = pinyinCache[han] { lock.unlock(); return p }
        lock.unlock()
        var p: [UInt8] = []
        if let u = Unicode.Scalar(han),
           let latin = String(Character(u)).applyingTransform(.mandarinToLatin, reverse: false)?
               .applyingTransform(.stripDiacritics, reverse: false)?.lowercased() {
            p = latin.utf8.filter { $0 >= 0x61 && $0 <= 0x7A }
        }
        lock.lock(); pinyinCache[han] = p; lock.unlock()
        return p
    }

    /// 整段文字的全拼（测试 / 调试用）："鸡胸肉" → "jixiongrou"
    static func fullPinyin(_ s: String) -> String {
        FuzzyKey.of(s).pinyinFull.compactMap { Unicode.Scalar($0).map(String.init) }.joined()
    }

    /// 拼音首字母："鸡胸肉" → "jxr"
    static func initials(_ s: String) -> String {
        let k = FuzzyKey.of(s)
        return String(k.units.indices.compactMap { i -> Character? in
            if k.sylOffset[i + 1] > k.sylOffset[i] { return Character(Unicode.Scalar(k.sylFlat[Int(k.sylOffset[i])])) }
            return Unicode.Scalar(k.units[i]).map(Character.init)
        })
    }
}

// MARK: - 预处理后的名称

/// 一个名称预处理的结果（按字符串缓存，同一个名字只算一次）
final class FuzzyKey {
    let text: String
    let units: [UInt32]
    let wordStarts: [Int]
    /// 每个位置的拼音（汉字才有）：拼在一起存，sylOffset[i]..<sylOffset[i+1] 是第 i 个字的拼音
    let sylFlat: [UInt8]
    let sylOffset: [Int32]
    let hasHan: Bool
    let isLatinOnly: Bool
    /// 名称里出现的字母（含拼音里的字母）位图，用于快速排除
    let letterMask: UInt32
    /// 名称本身（不含拼音）出现的字母位图
    let unitLetterMask: UInt32
    /// 可以作为拼音匹配起点的字母：每个字拼音的首字母 + 名称里的字母
    let initialMask: UInt32
    /// 全拼串（拉丁名称就是名称本身）里每个字母出现的次数，错字比对前先粗筛
    let letterCounts: [UInt8]
    /// 全拼串（汉字换成拼音、其余原样），用于拼音错字
    let pinyinFull: [UInt32]
    let normalized: String

    init(_ text: String) {
        self.text = text
        let n = SearchText.normalizedScalars(text)
        units = n.scalars
        wordStarts = n.wordStarts
        var flat: [UInt8] = []
        var offs: [Int32] = [0]
        var mask: UInt32 = 0, umask: UInt32 = 0
        var han = false
        var full: [UInt32] = []
        for u in units {
            if SearchText.isHan(u) {
                han = true
                let p = SearchText.pinyin(u)
                flat += p
                for b in p { mask |= 1 << UInt32(b - 0x61); full.append(UInt32(b)) }
                if p.isEmpty { full.append(u) }
            } else {
                if SearchText.isLatinLetter(u) { mask |= 1 << (u - 0x61); umask |= 1 << (u - 0x61) }
                full.append(u)
            }
            offs.append(Int32(flat.count))
        }
        sylFlat = flat
        sylOffset = offs
        unitLetterMask = umask
        var imask = umask
        for i in 0..<units.count where offs[i + 1] > offs[i] { imask |= 1 << UInt32(flat[Int(offs[i])] - 0x61) }
        initialMask = imask
        var counts = [UInt8](repeating: 0, count: 26)
        for u in full where SearchText.isLatinLetter(u) { let k = Int(u - 0x61); if counts[k] < 255 { counts[k] += 1 } }
        letterCounts = counts
        hasHan = han
        isLatinOnly = units.allSatisfy { $0 < 0x80 }
        letterMask = mask
        pinyinFull = full
        normalized = String(String.UnicodeScalarView(units.compactMap(Unicode.Scalar.init)))
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: FuzzyKey] = [:]

    static func of(_ text: String) -> FuzzyKey {
        lock.lock()
        if let k = cache[text] { lock.unlock(); return k }
        lock.unlock()
        let k = FuzzyKey(text)
        lock.lock()
        if cache.count > 50_000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = k
        lock.unlock()
        return k
    }
}

/// 预处理后的查询
struct FuzzyQuery {
    let raw: String
    let units: [UInt32]
    let hasLatin: Bool
    let hasHan: Bool
    let allLatin: Bool
    let allHan: Bool
    let letterMask: UInt32
    let letterCounts: [UInt8]
    /// Myers 位并行算法的字符位图（查询 ≤ 63 个字符时）
    private let peqAscii: [UInt64]
    private let peqOther: [(UInt32, UInt64)]
    var isEmpty: Bool { units.isEmpty }

    /// 查询与目标任意子串的最小 Levenshtein 距离（Myers 1999，位并行；不含换位）
    func myersMin(_ target: [UInt32]) -> Int {
        let m = units.count
        guard m > 0, m <= 63 else { return 0 }
        let high: UInt64 = 1 << UInt64(m - 1)
        var pv: UInt64 = (1 << UInt64(m)) - 1, mv: UInt64 = 0
        var score = m, best = m
        return target.withUnsafeBufferPointer { t in
            peqAscii.withUnsafeBufferPointer { pa in
                for c in t {
                    var eq: UInt64 = 0
                    if c < 128 { eq = pa[Int(c)] } else { for (ch, b) in peqOther where ch == c { eq = b; break } }
                    let xv = eq | mv
                    let xh = (((eq & pv) &+ pv) ^ pv) | eq
                    var ph = mv | ~(xh | pv)
                    var mh = pv & xh
                    if ph & high != 0 { score += 1 } else if mh & high != 0 { score -= 1 }
                    ph <<= 1; mh <<= 1
                    pv = mh | ~(xv | ph)
                    mv = ph & xv
                    if score < best { best = score }
                }
                return best
            }
        }
    }

    init(_ s: String) {
        raw = s
        units = SearchText.normalizedScalars(s).scalars
        var mask: UInt32 = 0
        var latin = false, han = false, allHan = true
        for u in units {
            if SearchText.isLatinLetter(u) { latin = true; mask |= 1 << (u - 0x61) }
            if SearchText.isHan(u) { han = true } else { allHan = false }
        }
        hasLatin = latin; hasHan = han
        self.allLatin = !units.isEmpty && units.allSatisfy { $0 < 0x80 }
        self.allHan = !units.isEmpty && allHan
        letterMask = mask
        var counts = [UInt8](repeating: 0, count: 26)
        for u in units where SearchText.isLatinLetter(u) { let k = Int(u - 0x61); if counts[k] < 255 { counts[k] += 1 } }
        letterCounts = counts
        var pa = [UInt64](repeating: 0, count: 128)
        var po: [(UInt32, UInt64)] = []
        for (i, u) in units.prefix(63).enumerated() {
            if u < 128 { pa[Int(u)] |= 1 << UInt64(i) }
            else if let k = po.firstIndex(where: { $0.0 == u }) { po[k].1 |= 1 << UInt64(i) }
            else { po.append((u, 1 << UInt64(i))) }
        }
        peqAscii = pa
        peqOther = po
    }
}

// MARK: - 匹配等级

enum FuzzyTier: Int, Comparable {
    case typo = 0, subsequence, reverseContains, pinyinSubstring, aliasSubstring, substring,
         pinyinPrefix, pinyinExact, aliasWordPrefix, aliasPrefix, wordPrefix, prefix, aliasExact, exact

    static func < (l: FuzzyTier, r: FuzzyTier) -> Bool { l.rawValue < r.rawValue }

    var baseScore: Int {
        switch self {
        case .exact: return 1000
        // 别名完全一致（「西红柿」= 番茄）排在别的名字开头一致（西红柿炒鸡蛋）之前
        case .aliasExact: return 950
        case .prefix: return 900
        case .wordPrefix: return 850
        case .aliasPrefix: return 780
        case .aliasWordPrefix: return 770
        case .pinyinExact: return 760
        case .pinyinPrefix: return 700
        case .substring: return 600
        case .aliasSubstring: return 580
        case .pinyinSubstring: return 550
        case .reverseContains: return 450
        case .subsequence: return 400
        case .typo: return 300
        }
    }

    /// 名字 / 别名里直接出现了查询的字（不是拼音、错字、子序列）
    var isLiteral: Bool { self >= .substring && ![.pinyinPrefix, .pinyinExact].contains(self) }
    var isExact: Bool { self == .exact || self == .aliasExact }

    /// 给用户看的匹配说明
    var reason: String {
        switch self {
        case .exact, .prefix, .wordPrefix, .substring: return "名称"
        case .aliasExact, .aliasPrefix, .aliasWordPrefix, .aliasSubstring: return "别名"
        case .pinyinExact, .pinyinPrefix, .pinyinSubstring: return "拼音"
        case .reverseContains: return "名称"
        case .subsequence: return "字序相近"
        case .typo: return "可能打错字"
        }
    }
}

/// 一个可搜索的字段：名称或别名；tag 由调用方解释（如动作的变体名）
struct FuzzyField {
    var text: String
    var isAlias = false
    var tag: String? = nil

    static func name(_ s: String) -> FuzzyField { FuzzyField(text: s) }
    static func alias(_ s: String, tag: String? = nil) -> FuzzyField { FuzzyField(text: s, isAlias: true, tag: tag) }
}

struct FuzzyMatch {
    var tier: FuzzyTier
    var score: Int
    var tag: String?
}

enum FuzzyMatcher {
    /// 拉丁 / 拼音查询允许的错字数
    static func typoBudget(latinLength n: Int) -> Int { n >= 8 ? 2 : (n >= 4 ? 1 : 0) }

    /// 查询和一个名称的匹配；不匹配返回 nil。allowTypo = false 时跳过最慢的错字比对
    static func match(_ q: FuzzyQuery, _ key: FuzzyKey, alias: Bool, allowTypo: Bool = true) -> FuzzyMatch? {
        let qu = q.units, ku = key.units
        let m = qu.count, n = ku.count
        guard m > 0, n > 0 else { return nil }
        let q0 = qu[0]
        let firstInKey = contains(ku, q0)
        // 直接出现
        if m <= n, firstInKey, let pos = find(qu, in: ku) {
            if pos == 0 { return make(m == n ? (alias ? .aliasExact : .exact) : (alias ? .aliasPrefix : .prefix), 0) }
            for w in key.wordStarts where w > 0 && w <= n - m && ku[w] == q0 {
                if find(qu, in: ku, from: w, only: true) != nil { return make(alias ? .aliasWordPrefix : .wordPrefix, 0) }
            }
            return make(alias ? .aliasSubstring : .substring, pos)
        }
        // 拼音（含汉字拼音混输）
        if q.hasLatin, key.hasHan, q.letterMask & ~key.letterMask == 0,
           SearchText.isLatinLetter(q0) ? key.initialMask & (1 << (q0 - 0x61)) != 0 : firstInKey,
           let p = pinyinMatch(qu, key) {
            switch p {
            case .exact: return make(.pinyinExact, 0)
            case .prefix: return make(.pinyinPrefix, 0)
            case .substring: return make(.pinyinSubstring, 0)
            }
        }
        // 查询里包含整个名称（「鸡胸肉炒饭」找到鸡胸肉）
        if n >= 2, m > n, contains(qu, ku[0]), find(ku, in: qu) != nil {
            return make(.reverseContains, 0)
        }
        // 子序列
        if m >= 2, firstInKey, q.letterMask & ~key.unitLetterMask == 0, let span = subsequenceSpan(qu, key) {
            let penalty = (span - m) * 8 + (alias ? 20 : 0)
            if span - m <= max(2, m) { return FuzzyMatch(tier: .subsequence, score: max(320, 400 - penalty)) }
        }
        guard allowTypo, let d = typoDistance(q, key) else { return nil }
        return FuzzyMatch(tier: .typo, score: 300 - 60 * d - (alias ? 20 : 0))
    }

    @inline(__always)
    static func contains(_ a: [UInt32], _ x: UInt32) -> Bool {
        a.withUnsafeBufferPointer { b in
            for v in b where v == x { return true }
            return false
        }
    }

    /// 同一等级内不按长度扣分：长度、常用程度由索引排序时再比
    private static func make(_ t: FuzzyTier, _ lengthPenalty: Int) -> FuzzyMatch {
        FuzzyMatch(tier: t, score: t.baseScore)
    }

    /// needle 在 hay 里第一次出现的位置（从 from 开始；only = 只看 from 这一个位置）
    static func find(_ needle: [UInt32], in hay: [UInt32], from: Int = 0, only: Bool = false) -> Int? {
        let m = needle.count, n = hay.count
        guard m > 0, m <= n, from <= n - m else { return nil }
        return needle.withUnsafeBufferPointer { nd in
            hay.withUnsafeBufferPointer { h in
                let first = nd[0]
                var i = from
                let last = only ? from : n - m
                while i <= last {
                    if h[i] == first {
                        var j = 1
                        while j < m && h[i + j] == nd[j] { j += 1 }
                        if j == m { return i }
                    }
                    i += 1
                }
                return nil
            }
        }
    }

    enum PinyinHit { case exact, prefix, substring }

    /// 拼音匹配：每个汉字可以用汉字本身、或它拼音的开头若干个字母（至少 1 个）匹配；其他字符要相同
    static func pinyinMatch(_ q: [UInt32], _ key: FuzzyKey) -> PinyinHit? {
        let n = min(key.units.count, 63), m = q.count
        guard n > 0, m > 0 else { return nil }
        return key.units.withUnsafeBufferPointer { ku in
            key.sylFlat.withUnsafeBufferPointer { flat in
                key.sylOffset.withUnsafeBufferPointer { off in
                    q.withUnsafeBufferPointer { qb in
                        withUnsafeTemporaryAllocation(of: UInt64.self, capacity: m + 1) { reach -> PinyinHit? in
                            // reach[j]：消耗了 j 个查询字符后可能所在的名称位置（位图）
                            func run(_ starts: UInt64) -> UInt64 {
                                for j in 0...m { reach[j] = 0 }
                                reach[0] = starts
                                for j in 0..<m {
                                    var set = reach[j]
                                    while set != 0 {
                                        let i = set.trailingZeroBitCount
                                        set &= set - 1
                                        guard i < n else { continue }
                                        let next: UInt64 = 1 << UInt64(i + 1)
                                        if ku[i] == qb[j] { reach[j + 1] |= next }
                                        let lo = Int(off[i]), hi = Int(off[i + 1])
                                        var k = 0
                                        while lo + k < hi && j + k < m && UInt32(flat[lo + k]) == qb[j + k] {
                                            k += 1
                                            reach[j + k] |= next
                                        }
                                    }
                                }
                                return reach[m]
                            }
                            // 只从第一个查询字符能对上的位置出发
                            var starts: UInt64 = 0
                            let q0 = qb[0]
                            for i in 0..<n where ku[i] == q0 || (off[i + 1] > off[i] && UInt32(flat[Int(off[i])]) == q0) {
                                starts |= 1 << UInt64(i)
                            }
                            if starts & 1 != 0 {
                                let r0 = run(1)
                                if r0 != 0 { return r0 & (1 << UInt64(n)) != 0 ? .exact : .prefix }
                            }
                            let rest = starts & ~1
                            return rest != 0 && run(rest) != 0 ? .substring : nil
                        }
                    }
                }
            }
        }
    }

    /// 子序列：查询的每个字按顺序出现在名称里，返回最短覆盖跨度；拉丁查询要求第一个字母落在词首
    static func subsequenceSpan(_ q: [UInt32], _ key: FuzzyKey) -> Int? {
        let han = SearchText.isHan(q[0])
        return q.withUnsafeBufferPointer { qb in
            key.units.withUnsafeBufferPointer { ku in
                var best: Int?
                var w = 0
                let starts = key.wordStarts
                for s in 0..<ku.count where ku[s] == qb[0] {
                    if !han {
                        while w < starts.count && starts[w] < s { w += 1 }
                        guard w < starts.count && starts[w] == s else { continue }
                    }
                    var j = 1, i = s + 1
                    while i < ku.count && j < qb.count { if ku[i] == qb[j] { j += 1 }; i += 1 }
                    if j == qb.count { let span = i - s; if best == nil || span < best! { best = span } } else { break }
                }
                return best
            }
        }
    }

    /// 错字距离（在名称的任意位置比对）；超出预算返回 nil
    static func typoDistance(_ q: FuzzyQuery, _ key: FuzzyKey) -> Int? {
        if q.allLatin {
            let budget = typoBudget(latinLength: q.units.count)
            guard budget > 0 else { return nil }
            // 名称里缺的字母（按个数）至少要改那么多处
            guard (q.letterMask & ~key.letterMask).nonzeroBitCount <= budget else { return nil }
            var deficit = 0
            for (k, c) in q.letterCounts.enumerated() where c > key.letterCounts[k] {
                deficit += Int(c - key.letterCounts[k]); if deficit > budget { return nil }
            }
            let target = key.hasHan ? key.pinyinFull : key.units
            // 先用位并行的编辑距离粗筛（不含换位；一次换位最多算 2 处），过了再精确算
            return bounded(q, target, budget: budget)
        }
        if q.allHan, q.units.count >= 3, key.hasHan {
            var missing = 0
            for u in q.units where !contains(key.units, u) { missing += 1; if missing > 1 { return nil } }
            return bounded(q, key.units, budget: 1)
        }
        return nil
    }

    /// Levenshtein ≤ 预算直接用；超过 2 倍预算不可能；中间的情况只可能靠相邻换位省下来
    private static func bounded(_ q: FuzzyQuery, _ target: [UInt32], budget: Int) -> Int? {
        let lev = q.myersMin(target)
        if lev <= budget { return lev }
        if lev > 2 * budget { return nil }
        if budget == 1 {
            var swapped = q.units
            for i in 0..<(swapped.count - 1) where swapped[i] != swapped[i + 1] {
                swapped.swapAt(i, i + 1)
                if find(swapped, in: target) != nil { return 1 }
                swapped.swapAt(i, i + 1)
            }
            return nil
        }
        return substringDistance(q.units, target, budget: budget)
    }

    /// 查询与目标任意子串之间的最小 Damerau-Levenshtein（OSA）距离；超出 budget 返回 nil
    static func substringDistance(_ a: [UInt32], _ b: [UInt32], budget: Int) -> Int? {
        let m = a.count, n = b.count
        guard m > 0, n > 0, m - budget <= n else { return nil }
        return a.withUnsafeBufferPointer { A in
            b.withUnsafeBufferPointer { B in
                withUnsafeTemporaryAllocation(of: Int.self, capacity: 3 * (n + 1)) { buf -> Int? in
                    // 三行滚动：prev2、prev、cur；第一行全 0 = 可以从目标任意位置开始
                    var prev2 = 0, prev = n + 1, cur = 2 * (n + 1)
                    for j in 0...n { buf[prev + j] = 0; buf[prev2 + j] = 0 }
                    for i in 1...m {
                        buf[cur] = i
                        var rowMin = i
                        let ai = A[i - 1]
                        for j in 1...n {
                            let cost = ai == B[j - 1] ? 0 : 1
                            var v = min(buf[prev + j] + 1, buf[cur + j - 1] + 1, buf[prev + j - 1] + cost)
                            if i > 1, j > 1, ai == B[j - 2], A[i - 2] == B[j - 1] { v = min(v, buf[prev2 + j - 2] + 1) }
                            buf[cur + j] = v
                            if v < rowMin { rowMin = v }
                        }
                        if rowMin > budget { return nil }
                        let t = prev2; prev2 = prev; prev = cur; cur = t
                    }
                    var best = budget + 1
                    for j in 0...n where buf[prev + j] < best { best = buf[prev + j] }
                    return best <= budget ? best : nil
                }
            }
        }
    }
}

// MARK: - 同义词

enum FoodSynonyms {
    /// 常见食物的不同叫法（同一组互为同义词）
    static let groups: [[String]] = [
        ["番茄", "西红柿", "洋柿子"], ["土豆", "马铃薯", "洋芋", "薯仔"], ["红薯", "地瓜", "番薯", "甘薯", "山芋", "白薯"],
        ["玉米", "苞米", "玉蜀黍", "棒子"], ["花生", "落花生", "长生果"], ["西兰花", "西蓝花", "青花菜", "绿花菜"],
        ["菜花", "花菜", "花椰菜"], ["菠萝", "凤梨"], ["猕猴桃", "奇异果"], ["牛油果", "鳄梨", "油梨"],
        ["圣女果", "小番茄", "樱桃番茄", "小西红柿"], ["青椒", "柿子椒", "甜椒", "灯笼椒"], ["香菜", "芫荽"],
        ["卷心菜", "包菜", "圆白菜", "洋白菜", "甘蓝", "莲花白"], ["茄子", "矮瓜"], ["黄瓜", "青瓜"],
        ["西葫芦", "角瓜"], ["冰淇淋", "冰激凌", "雪糕"], ["奶酪", "芝士", "起司", "干酪"], ["三文鱼", "鲑鱼"],
        ["金枪鱼", "吞拿鱼"], ["虾", "虾仁"], ["米饭", "白饭", "大米饭"], ["馒头", "馍", "馍馍"],
        ["吐司", "土司", "面包片"], ["草莓", "士多啤梨"], ["芒果", "杧果"], ["马蹄", "荸荠"], ["山药", "淮山"],
        ["香菇", "冬菇"], ["莴笋", "莴苣"], ["四季豆", "豆角", "芸豆"], ["酸奶", "酸牛奶"], ["培根", "烟肉"],
        ["五花肉", "三层肉"], ["排骨", "肋排"], ["鸡胸肉", "鸡胸", "鸡大胸"], ["鸡蛋", "鸡子"], ["豆浆", "豆奶"],
        ["汉堡", "汉堡包"], ["薯条", "炸薯条"], ["披萨", "比萨", "匹萨"], ["可乐", "可口可乐"], ["橙子", "橙", "甜橙"],
        ["柚子", "文旦"], ["葡萄干", "提子干"], ["葡萄", "提子"], ["蓝莓", "越橘"], ["火龙果", "红龙果"],
        ["燕麦片", "燕麦", "麦片"], ["面条", "面"], ["米粉", "米线"], ["饺子", "水饺"], ["馄饨", "云吞", "抄手"],
        ["蛋白粉", "乳清蛋白"], ["花生酱", "花生酱料"], ["食用油", "植物油"], ["白糖", "砂糖", "白砂糖"],
        ["牛排", "牛扒"], ["肥牛", "肥牛卷"], ["猪里脊", "里脊", "里脊肉"], ["羊肉", "羔羊肉"]
    ]

    private static let lookup: [(term: String, group: Int)] = {
        var out: [(String, Int)] = []
        for (i, g) in groups.enumerated() { for t in g { out.append((SearchText.normalize(t), i)) } }
        // 长的先替换（「小西红柿」优先于「西红柿」）
        return out.sorted { $0.0.count > $1.0.count }
    }()

    /// 查询里含同义词时，换成同组其他叫法的查询（不含原查询）
    static func expansions(_ query: String) -> [String] {
        let q = SearchText.normalize(query)
        guard q.count >= 1 else { return [] }
        var out: [String] = []
        for (term, gi) in lookup where q.contains(term) {
            // 单字同义词（如「面」「虾」「橙」）只在整个查询就是它时才扩展，避免「面包」→「面条包」
            if term.count == 1 && q != term { continue }
            for other in groups[gi] {
                let o = SearchText.normalize(other)
                guard o != term else { continue }
                let alt = q.replacingOccurrences(of: term, with: o)
                if alt != q && !out.contains(alt) { out.append(alt) }
            }
            if out.count >= 8 { break }
        }
        return out
    }
}

// MARK: - 索引

/// 一个列表的搜索索引：每一项的名称 / 别名预处理好（按字符串缓存），查询时只做比对
struct FuzzyIndex<Element> {
    struct Entry {
        let element: Element
        let keys: [(key: FuzzyKey, alias: Bool, tag: String?)]
        let priority: Double
        let order: Int
        let nameLength: Int
    }

    struct Hit {
        let element: Element
        let match: FuzzyMatch
        let order: Int
        var tier: FuzzyTier { match.tier }
        var score: Int { match.score }
        var tag: String? { match.tag }
    }

    let entries: [Entry]
    /// 同义词扩展（食物用；动作的别名已经在字段里）
    var synonyms: (String) -> [String] = { _ in [] }

    init(_ elements: [Element], priority: (Element) -> Double = { _ in 0 },
         synonyms: @escaping (String) -> [String] = { _ in [] }, fields: (Element) -> [FuzzyField]) {
        var es: [Entry] = []
        es.reserveCapacity(elements.count)
        for (i, e) in elements.enumerated() {
            let fs = fields(e).filter { !$0.text.isEmpty }
            es.append(Entry(element: e, keys: fs.map { (FuzzyKey.of($0.text), $0.isAlias, $0.tag) },
                            priority: priority(e), order: i, nameLength: fs.first?.text.count ?? 0))
        }
        entries = es
        self.synonyms = synonyms
    }

    /// 搜索。空查询返回全部（原顺序）。错字结果只在其他结果很少时才加进来（maxTypoFill 条以内）
    func search(_ query: String, typoWhenFewerThan: Int = 5) -> [Hit] {
        let q = FuzzyQuery(query)
        guard !q.isEmpty else {
            return entries.map { Hit(element: $0.element, match: FuzzyMatch(tier: .exact, score: 0), order: $0.order) }
        }
        let alts = synonyms(query).map(FuzzyQuery.init)
        var best = [FuzzyMatch?](repeating: nil, count: entries.count)
        var count = 0
        for (i, e) in entries.enumerated() {
            if let m = bestMatch(q, alts, e, allowTypo: false) { best[i] = m; count += 1 }
        }
        if count < typoWhenFewerThan {
            for (i, e) in entries.enumerated() where best[i] == nil {
                if let m = bestMatch(q, alts, e, allowTypo: true) { best[i] = m }
            }
        }
        var hits: [Hit] = []
        for (i, m) in best.enumerated() { if let m { hits.append(Hit(element: entries[i].element, match: m, order: i)) } }
        return sorted(hits)
    }

    private func bestMatch(_ q: FuzzyQuery, _ alts: [FuzzyQuery], _ e: Entry, allowTypo: Bool) -> FuzzyMatch? {
        var best: FuzzyMatch?
        var plain: FuzzyMatch?
        for k in e.keys {
            if var m = FuzzyMatcher.match(q, k.key, alias: k.alias, allowTypo: allowTypo) {
                m.tag = k.tag
                if best == nil || m.score > best!.score { best = m }
                if k.tag == nil, plain == nil || m.score > plain!.score { plain = m }
            }
        }
        // 名字 / 别名本身直接含查询时不算某个变体（「坐姿」不预选「宽握」）
        if let plain, plain.tier.isLiteral { return plain }
        if best?.tier.isExact == true { return best }
        // 同义词：按别名处理（完全一致 = 别名完全一致），扣一点分
        for a in alts {
            for k in e.keys {
                if var m = FuzzyMatcher.match(a, k.key, alias: true, allowTypo: false) {
                    m.tag = k.tag
                    m.score -= 10
                    if best == nil || m.score > best!.score { best = m }
                }
            }
        }
        return best
    }

    func sorted(_ hits: [Hit]) -> [Hit] {
        hits.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            let ea = entries[a.order], eb = entries[b.order]
            if ea.priority != eb.priority { return ea.priority > eb.priority }
            if ea.nameLength != eb.nameLength { return ea.nameLength < eb.nameLength }
            return a.order < b.order
        }
    }

    /// 没搜到时的「试试」建议：放宽错字预算（约一半字符），按距离排
    func suggestions(_ query: String, limit: Int = 3) -> [Element] {
        let q = FuzzyQuery(query)
        guard !q.isEmpty else { return [] }
        let budget = max(1, (q.units.count + 1) / 2)
        var scored: [(Int, Int)] = []
        for (i, e) in entries.enumerated() {
            var best: Int?
            for k in e.keys {
                let target = (q.allLatin && k.key.hasHan) ? k.key.pinyinFull : k.key.units
                let source = q.units
                if let d = FuzzyMatcher.substringDistance(source, target, budget: budget) { best = min(best ?? d, d) }
            }
            if let best { scored.append((best, i)) }
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : entries[$0.1].nameLength < entries[$1.1].nameLength }
            .prefix(limit).map { entries[$0.1].element }
    }
}
