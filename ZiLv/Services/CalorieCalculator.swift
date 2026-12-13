import Foundation

struct BodyMetrics: Equatable {
    var sex: Sex
    var age: Int
    var heightCm: Double
    var weightKg: Double

    var bmi: Double {
        let m = heightCm / 100
        return m > 0 ? weightKg / (m * m) : 0
    }

    var bmiCategory: String {
        // 中国成人标准
        switch bmi {
        case ..<18.5: return "偏瘦"
        case ..<24: return "正常"
        case ..<28: return "超重"
        default: return "肥胖"
        }
    }
}

struct MacroTargets: Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
}

enum CalorieCalculator {
    /// 基础代谢（Mifflin-St Jeor 公式），单位 kcal/天
    static func bmr(_ b: BodyMetrics) -> Double {
        let base = 10 * b.weightKg + 6.25 * b.heightCm - 5 * Double(b.age)
        return base + (b.sex == .male ? 5 : -161)
    }

    /// Katch-McArdle 公式（按去脂体重），有体脂率时作参考：370 + 21.6 × 去脂体重
    static func bmrKatchMcArdle(weightKg: Double, bodyFatPercent: Double) -> Double? {
        guard bodyFatPercent > 0, bodyFatPercent < 70 else { return nil }
        return 370 + 21.6 * weightKg * (1 - bodyFatPercent / 100)
    }

    /// 不含刻意运动的每日总消耗
    static func dailyBaseline(_ b: BodyMetrics, activity: ActivityLevel) -> Double {
        bmr(b) * activity.factor
    }

    /// 运动消耗。
    ///
    /// 标准 MET 定义 1 MET ≈ 1 kcal/kg/h，基于"平均人"的静息代谢。
    /// 这里用本人的 BMR（由身高、体重、年龄、性别推算）替换平均值：
    /// 消耗 = MET × (BMR / 24) × 小时数，
    /// 这与 2011 版《身体活动纲要》推荐的"校正 MET"方法等价，对身材偏离平均值的人更准。
    static func exerciseCalories(met: Double, minutes: Double, body: BodyMetrics) -> Double {
        guard met > 0, minutes > 0 else { return 0 }
        let restingPerHour = bmr(body) / 24
        return met * restingPerHour * minutes / 60
    }

    /// 根据配速/速度修正跑步、骑行等的 MET（若提供了距离）
    static func adjustedMET(for exercise: Exercise, minutes: Double, distanceKm: Double) -> Double {
        guard distanceKm > 0, minutes > 0 else { return exercise.met }
        let kmh = distanceKm / (minutes / 60)
        switch exercise.speedModel {
        case .running:
            // ACSM 跑步方程：VO2 = 0.2 × 速度(m/min) + 3.5
            let mPerMin = kmh * 1000 / 60
            return max(6, (0.2 * mPerMin + 3.5) / 3.5)
        case .walking:
            let mPerMin = kmh * 1000 / 60
            return max(2, (0.1 * mPerMin + 3.5) / 3.5)
        case .cycling:
            switch kmh {
            case ..<16: return 4
            case ..<19: return 6.8
            case ..<22: return 8
            case ..<25: return 10
            case ..<30: return 12
            default: return 15.8
            }
        case .none:
            return exercise.met
        }
    }

    /// 每日热量调整的计算过程（用于显示说明）
    struct TargetPlan {
        /// 不运动时一天的消耗
        var baseline: Double
        /// 按速度应调整的热量（负 = 缺口，正 = 盈余）
        var requested: Double
        /// 实际每日目标
        var calories: Double
        /// 因建议下限被封顶
        var capped: Bool
        /// 已达到目标体重，转为保持
        var atGoal: Bool
        /// 按实际热量差估算达到目标体重的周数
        var weeksToGoal: Double?
        /// 手动设置了每日摄入
        var custom: Bool
    }

    /// 1 kg 体重约 7700 千卡；每周 r kg 对应每天 r × 7700 ÷ 7 千卡
    static let kcalPerKgPerDay = 7700.0 / 7

    /// 按性别的建议下限：女 1200 / 男 1500 千卡
    static func sexFloor(_ sex: Sex) -> Double { sex == .male ? 1500 : 1200 }
    /// 即使用户确认低于建议下限，非液断模式也不低于这个值（更低属于极低热量饮食，需在「液断」模式下进行）
    static let absoluteMinimum = 1000.0

    static func targetPlan(for profile: UserProfile) -> TargetPlan {
        let body = profile.body
        // 开启「按实测校准」时，用饮食记录和体重趋势推算的日常消耗
        let baseline = WeightTrend.calibratedBaseline(formula: dailyBaseline(body, activity: profile.activity), bmr: bmr(body))
        let safeFloor = max(bmr(body), sexFloor(profile.sex))
        // 用户二次确认过时，下限放宽到绝对最低值
        let floor = profile.floorOverrideConfirmed ? absoluteMinimum : safeFloor
        let goal = profile.goal
        // 自定义速度：限制在合理范围内，不再回退到默认值
        let rate = goal.clampedRate(profile.weeklyRateKg)
        let gap = profile.weightKg - profile.targetWeightKg   // 正 = 还要减
        var requested = 0.0
        var atGoal = false
        switch goal {
        case .loseFat, .recomp:
            if gap > 0.05 { requested = -rate * kcalPerKgPerDay } else { atGoal = true }
        case .gainMuscle:
            if gap < -0.05 { requested = rate * kcalPerKgPerDay } else { atGoal = true }
        case .keepFit:
            requested = 0
        case .endurance:
            requested = 100
        }
        var kcal = baseline + requested
        var capped = false
        if kcal < floor {
            // 建议下限对所有目的都生效（身材娇小或年长时日常消耗本身可能低于下限）
            capped = requested < 0
            kcal = floor
        }
        let custom = profile.customCalorieTarget > 0
        if custom {
            kcal = profile.customCalorieTarget
            // 手动目标低于建议下限也要用户确认过才生效
            if kcal < floor { kcal = floor; capped = true }
        }
        let delta = kcal - baseline
        var weeks: Double?
        if !atGoal, abs(gap) > 0.05, (gap > 0 && delta < -50) || (gap < 0 && delta > 50) {
            weeks = abs(gap) * 7700 / (abs(delta) * 7)
        }
        return TargetPlan(baseline: baseline, requested: requested, calories: kcal, capped: capped,
                          atGoal: atGoal, weeksToGoal: weeks, custom: custom)
    }

    /// 一句话说明每日目标是怎么来的
    static func explanation(for profile: UserProfile) -> String {
        let p = targetPlan(for: profile)
        let base = "日常消耗 \(Int(p.baseline)) 千卡"
        if p.custom {
            let note = p.capped ? "；低于建议下限，已按 \(Int(p.calories)) 千卡封顶" : ""
            return "已手动设置每日摄入 \(Int(profile.customCalorieTarget)) 千卡（\(base)\(note)）。"
        }
        if p.atGoal { return "已达到目标体重，按保持体重计算：\(base)。" }
        var text: String
        let rate = FitnessGoal.rateLabel(profile.goal.clampedRate(profile.weeklyRateKg))
        switch p.requested {
        case ..<0:
            text = "\(base) − 缺口 \(Int(-p.requested)) 千卡（每周减 \(rate)）"
            if p.capped {
                text += "；按这个速度需要每天 \(Int(p.baseline + p.requested)) 千卡，已按建议下限 \(Int(p.calories)) 千卡封顶"
            }
        case 0:
            text = profile.goal == .recomp ? "\(base)，保持体重、靠力量训练和高蛋白改善体成分" : "保持\(base)"
        default:
            text = profile.goal == .gainMuscle ? "\(base) + 盈余 \(Int(p.requested)) 千卡（每周增 \(rate)）" : "\(base) + \(Int(p.requested)) 千卡"
        }
        if let w = p.weeksToGoal { text += "，约 \(Int(w.rounded(.up))) 周达到目标体重" }
        return text + "。"
    }

    /// 某一天的饮食目标：按饮食模式（5:2 轻断食日、碳循环、生酮…）计算；普通限能量时与 standardTargets 相同
    static func targets(for profile: UserProfile, on date: Date = .now, training: Bool? = nil) -> MacroTargets {
        DietPlanner.day(for: profile, on: date, training: training).targets
    }

    /// 普通限能量（原有逻辑）：根据目标给出每日摄入与三大营养素建议
    static func standardTargets(for profile: UserProfile) -> MacroTargets {
        let body = profile.body
        let kcal = targetPlan(for: profile).calories
        let proteinPerKg: Double
        switch profile.goal {
        case .recomp: proteinPerKg = 2.0
        case .loseFat, .gainMuscle: proteinPerKg = 1.8
        case .keepFit, .endurance: proteinPerKg = 1.4
        }
        let protein = proteinPerKg * body.weightKg
        let fatRatio = profile.goal == .endurance ? 0.22 : 0.27
        let fat = kcal * fatRatio / 9
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)
        return MacroTargets(calories: kcal.rounded(), protein: protein.rounded(),
                            carbs: carbs.rounded(), fat: fat.rounded())
    }

    /// 力量训练估计时长：每组约 45 秒做功 + 组间休息
    static func strengthMinutes(sets: Int, restSeconds: Int) -> Double {
        guard sets > 0 else { return 0 }
        return Double(sets) * (45 + Double(restSeconds)) / 60
    }
}
