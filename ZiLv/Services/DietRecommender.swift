import Foundation

/// 饮食模式推荐问卷：风险情况 + 减重目标 + 坚持难度相关的几个问题
struct DietQuiz: Codable, Equatable {
    // 风险（可选回答，默认「没有」）
    /// 糖尿病且在用胰岛素或磺脲类药物
    var diabetesMeds = false
    /// 心脏病、心律问题或血压控制不好
    var heartOrBP = false
    /// 有过进食障碍（暴食、催吐、神经性厌食等）
    var eatingDisorder = false
    /// 怀孕或哺乳中
    var pregnantOrNursing = false
    /// 肾病
    var kidney = false
    /// 痛风
    var gout = false
    /// 有医生在指导减重
    var clinicianSupervised = false

    // 目标
    /// 想减多少（kg）和计划多少周
    var kgToLose: Double = 5
    var weeks: Int = 12

    // 坚持难度（0 = 低 / 很少，1 = 中 / 有时，2 = 高 / 经常）
    /// 对饥饿的耐受：0 = 很怕饿，2 = 不太怕饿
    var hungerTolerance = 1
    /// 作息规律、能固定开饭时间：0 = 不规律，2 = 很规律
    var scheduleRegularity = 1
    /// 外食或社交聚餐：0 = 很少，2 = 经常
    var socialEating = 1
    /// 喜欢主食 / 甜食的程度：0 = 不太喜欢，2 = 很喜欢
    var carbLove = 1
    /// 每周力量训练次数
    var strengthPerWeek = 2

    static func decode(_ d: Data?) -> DietQuiz? { d.flatMap { try? JSONDecoder().decode(DietQuiz.self, from: $0) } }
    func encoded() -> Data? { try? JSONEncoder().encode(self) }
}

enum DietRecommender {
    struct Person {
        var age: Int
        var sex: Sex
        var bmi: Double
        var weightKg: Double
    }

    /// 痛苦程度
    enum Pain: Int, Comparable {
        case low, medium, high
        var title: String { ["低", "中", "高"][rawValue] }
        static func < (a: Pain, b: Pain) -> Bool { a.rawValue < b.rawValue }
    }

    struct Result: Identifiable, Equatable {
        var mode: DietMode
        var score: Double
        var pain: Pain
        /// 一般情况下的每周减重范围（kg）
        var weeklyLoss: ClosedRange<Double>
        /// 推荐理由（1–2 句）
        var reason: String
        /// 不推荐的原因（硬性排除）；nil = 可选
        var excludedReason: String?
        /// 需要注意的地方（扣分但不排除）
        var cautions: [String]
        var id: DietMode { mode }
        var excluded: Bool { excludedReason != nil }
    }

    /// 各模式的负担：饥饿、社交不便、限制主食、作息约束（0–3）
    struct Burden { var hunger, social, carb, rigidity: Double }
    static func burden(_ m: DietMode) -> Burden {
        switch m {
        case .standard: return Burden(hunger: 1, social: 1, carb: 0, rigidity: 0)
        case .timeRestricted: return Burden(hunger: 1.5, social: 1, carb: 0, rigidity: 2)
        case .fiveTwo: return Burden(hunger: 2, social: 1, carb: 0, rigidity: 1)
        case .alternateDay: return Burden(hunger: 3, social: 2, carb: 0, rigidity: 1)
        case .lowCarb: return Burden(hunger: 1, social: 1, carb: 2, rigidity: 0)
        case .keto: return Burden(hunger: 1, social: 2, carb: 3, rigidity: 1)
        case .carbCycling: return Burden(hunger: 1, social: 1, carb: 1, rigidity: 1)
        case .highProtein: return Burden(hunger: 0.5, social: 0.5, carb: 0, rigidity: 0)
        case .plate211: return Burden(hunger: 1, social: 0.5, carb: 1, rigidity: 0.5)
        case .mealReplacement: return Burden(hunger: 1, social: 1, carb: 0.5, rigidity: 0.5)
        case .vlcd: return Burden(hunger: 3, social: 3, carb: 3, rigidity: 3)
        }
    }

    /// 一般情况下的每周减重（kg），按常见的每天约 500 千卡缺口估计；液断约 1–2 kg
    static func typicalLoss(_ m: DietMode) -> ClosedRange<Double> {
        switch m {
        case .alternateDay, .keto: return 0.4...0.8
        case .fiveTwo, .lowCarb: return 0.3...0.7
        case .vlcd: return 1.0...2.0
        case .plate211, .mealReplacement, .carbCycling: return 0.3...0.6
        default: return 0.3...0.7
        }
    }

    /// 目标要求的每周减重（kg）与占体重比例
    static func requiredRate(_ q: DietQuiz) -> Double { q.weeks > 0 ? max(0, q.kgToLose) / Double(q.weeks) : 0 }
    static func requiredPercent(_ q: DietQuiz, weightKg: Double) -> Double {
        weightKg > 0 ? requiredRate(q) / weightKg * 100 : 0
    }
    /// 目标速度超过每周 1% 体重：不太现实
    static func unrealistic(_ q: DietQuiz, weightKg: Double) -> Bool { requiredPercent(q, weightKg: weightKg) > 1 }

    // MARK: 硬性排除与注意

    static func exclusion(_ m: DietMode, _ p: Person, _ q: DietQuiz) -> String? {
        let fastingType = m.isFasting
        if p.age < 18 {
            if fastingType || m == .keto { return "未成年人正在生长发育，不建议断食、生酮或极低热量饮食。" }
        }
        if q.pregnantOrNursing {
            if fastingType || m == .keto || m == .mealReplacement { return "孕期 / 哺乳期需要充足能量和营养，不建议这种方式。" }
        }
        if q.eatingDisorder, fastingType { return "有进食障碍史时，断食类方式可能诱发复发，不推荐。" }
        if q.diabetesMeds, fastingType { return "使用胰岛素或磺脲类药物时，长时间不进食有低血糖风险，需医生调整用药后再考虑。" }
        if m == .vlcd {
            if p.bmi < 25 { return "BMI 未达到超重，极低热量饮食没有必要。" }
            if p.bmi < 30 && !q.clinicianSupervised { return "极低热量饮食一般只用于 BMI ≥ 30、且在医生监督下进行。" }
            if q.heartOrBP { return "有心脏或心律问题时，极低热量饮食可能诱发心律失常。" }
            if q.kidney || q.gout { return "肾病或痛风时，极低热量饮食风险较高。" }
            if p.age >= 65 && !q.clinicianSupervised { return "65 岁以上进行极低热量饮食需要医生监督。" }
        }
        return nil
    }

    static func cautions(_ m: DietMode, _ p: Person, _ q: DietQuiz) -> [String] {
        var out: [String] = []
        if m == .keto {
            if q.gout { out.append("生酮可能升高尿酸，痛风需谨慎") }
            if q.kidney { out.append("肾病时生酮需医生评估") }
            if q.diabetesMeds { out.append("用降糖药时低碳水可能引起低血糖，需医生调整剂量") }
        }
        if m == .lowCarb, q.diabetesMeds { out.append("用降糖药时减少碳水需医生调整剂量") }
        if (m == .highProtein || m == .keto || m == .carbCycling), q.kidney { out.append("肾病时高蛋白需医生评估") }
        if m.isFasting, m != .vlcd, q.heartOrBP { out.append("心脏或血压问题时断食需先咨询医生") }
        if m.isFasting, p.age >= 65 { out.append("年长者断食更要注意保证蛋白质") }
        return out
    }

    // MARK: 评分

    /// 敏感度：用户越在意某个方面，该负担带来的痛苦越大
    static func painScore(_ m: DietMode, _ q: DietQuiz) -> Double {
        let b = burden(m)
        let hungerSens = [1.0, 0.6, 0.3][min(max(q.hungerTolerance, 0), 2)]
        let socialSens = [0.3, 0.6, 1.0][min(max(q.socialEating, 0), 2)]
        let carbSens = [0.3, 0.6, 1.0][min(max(q.carbLove, 0), 2)]
        let rigidSens = [1.0, 0.6, 0.3][min(max(q.scheduleRegularity, 0), 2)]
        return b.hunger * hungerSens + b.social * socialSens + b.carb * carbSens + b.rigidity * rigidSens
    }

    static func pain(_ score: Double) -> Pain { score < 2.2 ? .low : (score < 4.5 ? .medium : .high) }

    static func evaluate(_ m: DietMode, _ p: Person, _ q: DietQuiz) -> Result {
        let excluded = exclusion(m, p, q)
        let cs = cautions(m, p, q)
        // 适合度：40 分，每项注意扣 12 分
        var score = 40 - Double(cs.count) * 12
        // 目标匹配：25 分
        let need = requiredRate(q)
        let range = typicalLoss(m)
        if m == .vlcd {
            score += need > 1.0 ? 15 : 3
        } else if need <= range.upperBound {
            score += need >= range.lowerBound ? 25 : 20
        } else {
            score += max(0, 25 - (need - range.upperBound) * 30)
        }
        // 舒适度：35 分
        let ps = painScore(m, q)
        score += max(0, 35 * (1 - ps / 9))
        // 额外加分
        switch m {
        case .timeRestricted where q.scheduleRegularity == 2: score += 5
        case .carbCycling:
            if q.strengthPerWeek >= 3 { score += 8 }
            if q.carbLove == 2 { score += 4 }
        case .highProtein where q.strengthPerWeek >= 2: score += 5
        case .plate211 where q.socialEating == 2: score += 3
        case .fiveTwo where q.socialEating == 2 && q.hungerTolerance >= 1: score += 3
        default: break
        }
        return Result(mode: m, score: (score * 10).rounded() / 10, pain: pain(ps), weeklyLoss: range,
                      reason: reason(m, q), excludedReason: excluded, cautions: cs)
    }

    /// 全部模式：可选的按分数排在前面，排除的放在最后
    static func rank(_ p: Person, _ q: DietQuiz) -> [Result] {
        DietMode.allCases.map { evaluate($0, p, q) }.sorted {
            if $0.excluded != $1.excluded { return !$0.excluded }
            return $0.score > $1.score
        }
    }

    /// 推荐前 n 个（不含排除项）
    static func top(_ p: Person, _ q: DietQuiz, n: Int = 3) -> [Result] {
        Array(rank(p, q).filter { !$0.excluded }.prefix(n))
    }

    static func reason(_ m: DietMode, _ q: DietQuiz) -> String {
        switch m {
        case .standard: return "没有特别的限制，外食、聚餐都好安排，适合大多数人长期坚持。"
        case .timeRestricted:
            return q.scheduleRegularity == 2 && q.hungerTolerance >= 1
                ? "作息规律、不太怕饿 → 16:8 容易坚持，不用每顿算得很细。"
                : "只管什么时候吃；作息越规律越容易坚持。"
        case .fiveTwo: return q.socialEating == 2
            ? "只需每周两天少吃，其余日子可以正常聚餐。" : "每周只有两天需要忍饿，其余日子相对轻松。"
        case .alternateDay: return "短期研究里减重略多一点，但轻断食日较难熬，适合不太怕饿的人。"
        case .lowCarb: return q.carbLove == 2 ? "需要明显少吃主食，对爱吃主食的人会比较难。" : "不太依赖主食时比较容易，饱腹感也不错。"
        case .keto: return "限制最严格，效果与普通限能量相近；不爱主食、能接受高脂饮食的人可以尝试。"
        case .carbCycling: return q.strengthPerWeek >= 3
            ? "每周练 \(q.strengthPerWeek) 次 → 训练日多吃碳水支持训练，休息日少吃。" : "训练多时更合适，训练日能多吃主食。"
        case .highProtein: return q.strengthPerWeek >= 2
            ? "配合力量训练，蛋白质高更扛饿、帮助保住肌肉。" : "蛋白质高更扛饿，也能和其他方式一起用。"
        case .plate211: return "按餐盘比例吃，不用精确称重，外食时也容易估。"
        case .mealReplacement: return "忙的时候一餐直接用代餐，省去计算；注意其余餐吃够。"
        case .vlcd: return "减得最快，但风险最高，只能在医生监督下、最多 12 周。"
        }
    }

    /// 档案 → 推荐用的个人信息
    static func person(_ p: UserProfile) -> Person {
        Person(age: p.age, sex: p.sex, bmi: p.body.bmi, weightKg: p.weightKg)
    }
}
