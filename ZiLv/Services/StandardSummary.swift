import Foundation

// 分析时显示全部标准：主标准（设置里选的那一个）用于每日目标、首页圆环、日历结论、教练摘要和“占目标的百分比”；
// 食物分析卡片打开「分析时显示全部标准」后，在最上面按中国 / 美国 FDA / 欧盟各一行给出简短结论（主标准排第一并标「主」），
// 点一行展开那个标准的完整分析。只影响分析卡片和微量营养素参考值的显示，不影响每日目标。

enum AnalysisDisplay {
    /// 设置 → 单位与营养标准 → 「分析时显示全部标准」（默认打开）
    static let showAllKey = "analysis_show_all_standards"

    static func showAll(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: showAllKey) as? Bool ?? true
    }

    static func setShowAll(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: showAllKey)
    }

    /// 卡片里要计算的标准：打开时三种（主标准在前），关闭时只有主标准
    static func standards(primary: HealthStandard, showAll: Bool) -> [HealthStandard] {
        showAll ? [primary] + HealthStandard.allCases.filter { $0 != primary } : [primary]
    }
}

// MARK: - 一个标准的简短结论

/// 摘要里的一行：一个标准的总评级 + 2–4 条最重要的结论
struct StandardSummaryRow: Identifiable, Equatable {
    let standard: HealthStandard
    let isPrimary: Bool
    let grade: HealthGrade?
    let nutriScore: NutriScore.Letter?
    /// 最重要的几条（偏高项、营养评分、未许可 / 需留意的添加剂、营养声称）；最多 4 条
    let findings: [String]
    var id: String { standard.rawValue }
}

enum StandardSummary {
    static let maxFindings = 4

    /// 中国标准的“高×”短名
    private static func chinaShort(_ nutrient: String) -> String {
        nutrient == "脂肪" ? "脂" : nutrient
    }

    private static func names(_ list: [String], max n: Int = 2) -> String {
        var uniq: [String] = []
        for x in list where !uniq.contains(x) { uniq.append(x) }
        return uniq.prefix(n).joined(separator: "、") + (uniq.count > n ? "等" : "")
    }

    /// 一个标准最重要的 2–4 条结论（按重要程度排：偏高 → 营养评分 → 添加剂 → 声称 → 低）
    static func findings(_ r: ProductHealthReport) -> [String] {
        var out: [String] = []
        let highs = r.lights.filter { $0.level == .high }
        switch r.standard {
        case .china:
            if !highs.isEmpty { out.append(highs.map { "高\(chinaShort($0.nutrient))" }.joined(separator: "、")) }
        case .fda:
            for l in highs.prefix(2) {
                let dv = l.high / HealthReference.fdaHigh
                let pct = dv > 0 ? Int((l.value / dv * 100).rounded()) : 0
                out.append("\(l.nutrient) \(pct)% DV（高）")
            }
            if highs.count > 2 { out.append("另有 \(highs.count - 2) 项偏高") }
        case .eu:
            if let ns = r.nutriScore { out.append("营养评分 \(ns.letter.rawValue)") }
            if !highs.isEmpty { out.append("\(highs.map(\.nutrient).joined(separator: "、"))红灯") }
        }
        // 添加剂：这个地区不许可的，和需留意的
        let notAllowed = r.additives.filter { a in
            guard let s = a.info?.status(r.standard) else { return false }
            return s == .banned || s == .notListed
        }
        if !notAllowed.isEmpty { out.append("未许可：\(names(notAllowed.map(\.name)))") }
        let caution = r.additives.filter { $0.tier == .caution && !notAllowed.contains($0) }
        if !caution.isEmpty { out.append("留意：\(names(caution.map(\.name)))") }
        if let t = r.reasons.first(where: { $0.id == "transfat" || $0.id == "hydrogenated" }) {
            out.append(t.id == "transfat" ? "含反式脂肪" : "含氢化油")
        }
        // 营养声称（符合“低 / 无 / 来源 / 高”条件）
        if let c = r.reasons.first(where: { $0.id == "claims" }), let claims = claimList(c.title) {
            for x in claims where out.count < maxFindings { out.append(x) }
        }
        // 不到两条：补上占比最高的“中”
        if out.count < 2, let mid = r.lights.filter({ $0.level == .medium }).max(by: { $0.value / $0.high < $1.value / $1.high }) {
            if r.standard == .fda {
                let dv = mid.high / HealthReference.fdaHigh
                out.insert("\(mid.nutrient) \(dv > 0 ? Int((mid.value / dv * 100).rounded()) : 0)% DV（中）", at: 0)
            } else {
                out.insert("\(mid.nutrient)中等", at: 0)
            }
        }
        // 不到两条（没有声称）：低的几项
        let hasClaims = r.reasons.contains { $0.id == "claims" }
        if out.count < 2, !hasClaims {
            let lows = r.lights.filter { $0.level == .low }.map { r.standard == .china ? chinaShort($0.nutrient) : $0.nutrient }
            if !lows.isEmpty { out.append("低" + lows.joined(separator: "、低")) }
            else if out.isEmpty, !r.lights.isEmpty { out.append("没有偏高项") }
        }
        if out.isEmpty, r.grade == nil { out.append("数据不足") }
        return Array(out.prefix(maxFindings))
    }

    /// 从“符合…“低糖、低钠”条件”里取出声称
    static func claimList(_ title: String) -> [String]? {
        guard let a = title.firstIndex(of: "“"), let b = title.lastIndex(of: "”"), a < b else { return nil }
        let inner = title[title.index(after: a)..<b]
        let list = inner.split(separator: "、").map(String.init).filter { !$0.isEmpty }
        return list.isEmpty ? nil : list
    }

    static func row(_ r: ProductHealthReport, primary: HealthStandard) -> StandardSummaryRow {
        StandardSummaryRow(standard: r.standard, isPrimary: r.standard == primary, grade: r.grade,
                           nutriScore: r.nutriScore?.letter, findings: findings(r))
    }
}

// MARK: - 卡片的视图模型

/// 一张食物分析卡片要显示的内容：主标准的报告；打开「显示全部标准」时还有三行摘要（主标准在前）
struct StandardAnalysisModel {
    let primary: HealthStandard
    let showAll: Bool
    /// 按显示顺序（主标准在前）
    let reports: [ProductHealthReport]

    init(primary: HealthStandard, showAll: Bool, report: (HealthStandard) -> ProductHealthReport) {
        self.primary = primary
        self.showAll = showAll
        reports = AnalysisDisplay.standards(primary: primary, showAll: showAll).map(report)
    }

    var primaryReport: ProductHealthReport { reports[0] }

    func report(_ s: HealthStandard) -> ProductHealthReport? { reports.first { $0.standard == s } }

    /// 摘要行：只在显示全部标准时有
    var rows: [StandardSummaryRow] {
        showAll ? reports.map { StandardSummary.row($0, primary: primary) } : []
    }

    /// 有没有可显示的分析（任一标准不空）
    var isEmpty: Bool { primaryReport.isEmpty }
}

// MARK: - 分析结果缓存

/// 同一份输入（配料表 + 营养 + 维生素矿物质 + 名称 + 类别 + 标准）只分析一次：一张卡片要算三个标准，
/// 而 SwiftUI 会反复调用 body
final class ProductHealthCache {
    static let shared = ProductHealthCache()

    struct Key: Hashable {
        let ingredients: String?
        let nutrition: HealthNutrition?
        let micros: [Double?]
        let name: String?
        let nutriCategory: NutriCategory?
        let standard: HealthStandard
    }

    private var store: [Key: ProductHealthReport] = [:]
    private var order: [Key] = []
    private let lock = NSLock()
    let limit = 96
    private(set) var hits = 0
    private(set) var misses = 0

    func report(_ key: Key, compute: () -> ProductHealthReport) -> ProductHealthReport {
        lock.lock()
        if let r = store[key] { hits += 1; lock.unlock(); return r }
        lock.unlock()
        let r = compute()
        lock.lock()
        misses += 1
        if store[key] == nil {
            store[key] = r
            order.append(key)
            if order.count > limit { store[order.removeFirst()] = nil }
        }
        lock.unlock()
        return r
    }

    func removeAll() {
        lock.lock(); store = [:]; order = []; hits = 0; misses = 0; lock.unlock()
    }
}

extension ProductHealth {
    /// 带缓存的 analyze（同样的输入直接取上次的结果）
    static func cachedAnalyze(ingredients text: String?, nutrition: HealthNutrition?, standard: HealthStandard,
                              name: String? = nil, nutriCategory: NutriCategory? = nil, micros: Micros? = nil) -> ProductHealthReport {
        let key = ProductHealthCache.Key(ingredients: text, nutrition: nutrition, micros: micros?.values ?? [], name: name,
                                         nutriCategory: nutriCategory, standard: standard)
        return ProductHealthCache.shared.report(key) {
            analyze(ingredients: text, nutrition: nutrition, standard: standard, name: name, nutriCategory: nutriCategory, micros: micros)
        }
    }

    /// 一张卡片的视图模型（主标准 + 是否显示全部标准）
    static func model(ingredients text: String?, nutrition: HealthNutrition?, primary: HealthStandard = .current,
                      showAll: Bool = AnalysisDisplay.showAll(), name: String? = nil, nutriCategory: NutriCategory? = nil,
                      micros: Micros? = nil) -> StandardAnalysisModel {
        StandardAnalysisModel(primary: primary, showAll: showAll) { s in
            cachedAnalyze(ingredients: text, nutrition: nutrition, standard: s, name: name, nutriCategory: nutriCategory, micros: micros)
        }
    }
}

extension FoodAnalysisInput {
    func model(primary: HealthStandard = .current, showAll: Bool = AnalysisDisplay.showAll(),
               nutriCategory: NutriCategory? = nil) -> StandardAnalysisModel {
        ProductHealth.model(ingredients: ingredientsText, nutrition: nutrition, primary: primary, showAll: showAll,
                            name: name, nutriCategory: nutriCategory, micros: micros)
    }
}

extension LabelEdit {
    func healthModel(primary: HealthStandard = .current, showAll: Bool = AnalysisDisplay.showAll(),
                     nutriCategory: NutriCategory? = nil) -> StandardAnalysisModel {
        ProductHealth.model(ingredients: ingredientsText, nutrition: healthNutrition, primary: primary, showAll: showAll,
                            name: name, nutriCategory: nutriCategory, micros: healthMicros)
    }
}

// MARK: - 微量营养素：三种参考值

/// 微量营养素表的一行：三个标准的参考值（RNI / AI 与 UL），占比只按主标准算
struct MicroReferenceRow: Equatable {
    struct Column: Equatable {
        let standard: HealthStandard
        let value: Double?
        let upper: Double?
        let isLimit: Bool
        let isPrimary: Bool
    }
    let micro: Micro
    let intake: Double?
    /// 固定顺序：中国 / 美国 / 欧盟
    let columns: [Column]
    /// 摄入量 ÷ 主标准参考值
    let ratio: Double?
    /// 超过主标准的 UL
    let overUL: Bool
}

enum MicroReferenceTable {
    /// 三种标准的参考值（同一个人：性别、年龄、热量目标）
    static func targets(sex: Sex, age: Int, kcal: Double) -> [HealthStandard: [Micro: MicroReference.Target]] {
        Dictionary(uniqueKeysWithValues: HealthStandard.allCases.map { ($0, MicroReference.targets(sex: sex, age: age, kcal: kcal, standard: $0)) })
    }

    static func targets(for p: UserProfile) -> [HealthStandard: [Micro: MicroReference.Target]] {
        targets(sex: p.sex, age: p.age, kcal: CalorieCalculator.targets(for: p).calories)
    }

    static func row(_ m: Micro, intake: Double?, all: [HealthStandard: [Micro: MicroReference.Target]],
                    primary: HealthStandard) -> MicroReferenceRow {
        let cols = HealthStandard.allCases.map { s -> MicroReferenceRow.Column in
            let t = all[s]?[m]
            return .init(standard: s, value: t?.value, upper: t?.upper, isLimit: t?.isLimit ?? false, isPrimary: s == primary)
        }
        let p = all[primary]?[m]
        let ratio: Double? = intake.flatMap { v in p.flatMap { $0.value > 0 ? v / $0.value : nil } }
        let over = intake.flatMap { v in p?.upper.map { v > $0 } } ?? false
        return MicroReferenceRow(micro: m, intake: intake, columns: cols, ratio: ratio, overUL: over)
    }
}
