import Foundation

/// 可选：让大模型在规则建议的基础上改写得更具体。只发送该时段的统计数据和规则结论，不发送照片和逐条记录。
enum SuggestionOptimizer {
    static let enabledKey = "ai_optimize_suggestions"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) && FoodAIAnalyzer.isConfigured }

    private struct Result: Decodable { var suggestions: [String] }

    enum Topic: String {
        case diet, training
        var scope: String {
            self == .diet ? "只给饮食方面的建议（吃什么、吃多少、怎么分配三餐），不要涉及训练。"
                          : "只给训练方面的建议（练什么、练多少、怎么安排），不要涉及饮食。"
        }
    }

    /// 同样的数据不重复请求（本次运行内）
    @MainActor private static var cache: [String: [String]] = [:]
    @MainActor static func cached(_ context: String, topic: Topic) -> [String]? { cache[topic.rawValue + context] }

    static let systemPrompt = """
    你是注册营养师兼体能教练。用户会给出一段时间的统计数据，以及 App 按固定规则算出的建议。
    请在不编造数据的前提下，把建议改写得更具体、可执行，并按重要性排序：
    - 3 到 5 条，每条不超过 60 个汉字，用简体中文；
    - 结合用户的目的、身体数据和常吃的食物 / 常做的动作给出具体做法（吃什么、吃多少、练什么、练多少）；
    - 与规则建议冲突时，以数据为准并简要说明原因；数据不足时，说明需要补充记录什么；
    - 不做医疗诊断。
    只输出一个 JSON 对象：{"suggestions": ["……", "……"]}
    """

    @MainActor
    static func optimize(context: String, topic: Topic) async throws -> [String] {
        let cacheKey = topic.rawValue + context
        if let hit = cache[cacheKey] { return hit }
        let text = try await AIClient.completeJSON(system: systemPrompt + "\n" + topic.scope, user: context,
                                                     feature: topic == .diet ? "饮食建议优化" : "训练建议优化", category: .statistics)
        guard let r = try? JSONDecoder().decode(Result.self, from: Data(text.utf8)), !r.suggestions.isEmpty else {
            throw FoodAIError.decoding("没有得到建议列表")
        }
        let list = Array(r.suggestions.prefix(6))
        cache[cacheKey] = list
        return list
    }

    // MARK: 发送给模型的数据（纯文本，便于检查实际发送了什么）

    static func profileLine(_ p: UserProfile) -> String {
        "用户：\(p.sex.title)，\(p.age) 岁，身高 \(Int(p.heightCm)) cm，体重 \(p.weightKg.cleanString) kg，目标体重 \(p.targetWeightKg.cleanString) kg，目的：\(p.goal.title)，计划每周训练 \(p.trainingDaysPerWeek) 天。"
    }

    static func dietContext(_ s: PeriodStats, targets t: MacroTargets, profile: UserProfile, kind: PeriodKind,
                            findings: [Finding], rules: [String]) -> String {
        let a = s.avgIntake
        var lines = [profileLine(profile),
                     "时段：\(kind.current)（\(s.elapsedDays) 天，其中 \(s.loggedDays) 天有饮食记录）。下一阶段：\(kind.next)。",
                     "每日目标：热量 \(Int(t.calories)) 千卡，蛋白质 \(Int(t.protein)) g，碳水 \(Int(t.carbs)) g，脂肪 \(Int(t.fat)) g。",
                     "日均摄入：热量 \(Int(a.calories)) 千卡，蛋白质 \(Int(a.protein)) g，碳水 \(Int(a.carbs)) g，脂肪 \(Int(a.fat)) g。",
                     "达标 \(s.onTargetDays) 天，超出 \(s.overDays) 天，偏少 \(s.underDays) 天。",
                     "饮食分析标准：\(NutritionStandard.current.title)。"]
        let total = s.mealCalories.values.reduce(0, +)
        if total > 0 {
            lines.append("三餐占比：" + MealType.allCases.map { "\($0.title) \(Comparator.pct((s.mealCalories[$0] ?? 0) / total))" }.joined(separator: "，"))
        }
        if !s.topFoods.isEmpty {
            lines.append("主要热量来源：" + s.topFoods.map { "\($0.name) \(Int($0.kcal)) 千卡" }.joined(separator: "，"))
        }
        if !findings.isEmpty { lines.append("规则判断：" + findings.map { "\($0.title)（\($0.detail)）" }.joined(separator: "；")) }
        lines.append("规则建议：" + rules.joined(separator: " / "))
        return lines.joined(separator: "\n")
    }

    static func trainingContext(_ s: PeriodStats, profile: UserProfile, kind: PeriodKind, rules: [String]) -> String {
        var lines = [profileLine(profile),
                     "时段：\(kind.current)（\(s.elapsedDays) 天）。下一阶段：\(kind.next)。",
                     "训练 \(s.trainingDays) 天、\(s.sessions) 次（力量 \(s.strengthSessions) 次），共 \(Int(s.minutes)) 分钟，消耗 \(Int(s.burn)) 千卡。"]
        let trained = s.muscles.filter { $0.value > 0 }.sorted { $0.value > $1.value }.map(\.key.title)
        lines.append("练到的肌群：" + (trained.isEmpty ? "无" : trained.joined(separator: "、")))
        if !s.exerciseCounts.isEmpty {
            lines.append("常做动作：" + s.exerciseCounts.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) ×\($0.value)" }.joined(separator: "、"))
        }
        lines.append("规则建议：" + rules.joined(separator: " / "))
        return lines.joined(separator: "\n")
    }
}
