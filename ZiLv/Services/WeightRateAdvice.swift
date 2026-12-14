import Foundation

/// 每周体重变化速度的提醒：不设上限，按目的和方向给出不同的提示（界面实时显示）
enum WeightRateAdvice {
    // MARK: 阈值（依据）

    /// 减脂增肌：每周减重超过 0.5 kg 或体重的 0.5% 即提醒。
    /// 依据：体成分重组需要接近维持的小缺口（约 0.25–0.5%/周）；缺口再大，肌肉合成会受限甚至流失（Barakat 2020；Helms 2014）。
    static let recompMaxKg = 0.5
    static let recompMaxPct = 0.5
    /// 增肌：每周增重超过体重的 0.5% 提醒，超过 1% 更强的提醒。
    /// 依据：一般建议每周增重约 0.25–0.5% 体重；更快的增重里脂肪比例明显升高（Iraki 2019；Garthe 2013）。
    static let gainCautionPct = 0.5
    static let gainDangerPct = 1.0
    /// 减脂：每周超过体重的 1%（或 1 kg）提醒，超过 1.5% 为极端。
    /// 依据：每周 0.5–1% 体重有利于保留去脂体重；更快时肌肉流失、代谢适应、胆结石和反弹风险上升（Helms 2014；ACSM）。
    static let lossCautionPct = 1.0
    static let lossCautionKg = 1.0
    static let lossDangerPct = 1.5
    /// 当前体重与目标体重相差不到这个值时视为已到目标，不判断方向
    static let directionTolerance = 0.05

    struct Warning: Equatable, Identifiable {
        enum Kind: Equatable { case recompTooFast, gainFast, gainTooFast, lossFast, lossTooFast, belowFloor, direction }
        var kind: Kind
        var level: DietSafety.RateLevel
        var text: String
        var id: String { "\(kind)" }
    }

    /// 体重百分比（每周）
    static func percent(rateKg: Double, weightKg: Double) -> Double {
        weightKg > 0 ? rateKg / weightKg * 100 : 0
    }

    /// 目的和目标体重方向不一致：选了减脂 / 减脂增肌但目标体重更高，或选了增肌但目标体重更低
    static func directionMismatch(goal: FitnessGoal, weightKg: Double, targetWeightKg: Double) -> Bool {
        let gap = targetWeightKg - weightKg   // 正 = 要增重
        switch goal {
        case .loseFat, .recomp: return gap > directionTolerance
        case .gainMuscle: return gap < -directionTolerance
        case .keepFit, .endurance: return false
        }
    }

    /// 按目的、速度、体重给出提醒（从轻到重排序后返回）
    static func warnings(goal: FitnessGoal, rateKg: Double, weightKg: Double, targetWeightKg: Double,
                         belowFloor: Bool = false, floorKcal: Double = 0) -> [Warning] {
        guard goal.rateRange != nil else { return [] }
        var out: [Warning] = []
        let pct = percent(rateKg: rateKg, weightKg: weightKg)
        if directionMismatch(goal: goal, weightKg: weightKg, targetWeightKg: targetWeightKg) {
            let detail = goal == .gainMuscle
                ? "选的是「增肌」（每周增重），但目标体重比现在低。"
                : "选的是「\(goal.title)」（每周减重），但目标体重比现在高。"
            out.append(Warning(kind: .direction, level: .caution,
                               text: detail + "目标和体重变化方向不一致，目前按保持体重计算；请检查目的或目标体重。"))
        }
        switch goal {
        case .recomp:
            if rateKg > recompMaxKg + 1e-9 || pct > recompMaxPct + 1e-9 {
                out.append(Warning(kind: .recompTooFast, level: .caution,
                                   text: String(format: "减脂增肌一般每周减不超过 %@（约体重的 0.5%%），现在约 %.1f%%。减太快会掉肌肉，增肌难以进行；想快点减可以改选「减脂」。",
                                                 WeightUnit.body.text(recompMaxKg), pct)))
            }
            out += lossWarnings(rateKg: rateKg, weightKg: weightKg, belowFloor: belowFloor, floorKcal: floorKcal)
        case .loseFat:
            out += lossWarnings(rateKg: rateKg, weightKg: weightKg, belowFloor: belowFloor, floorKcal: floorKcal)
        case .gainMuscle:
            if pct > gainDangerPct + 1e-9 {
                out.append(Warning(kind: .gainTooFast, level: .danger,
                                   text: String(format: "每周增重约体重的 %.1f%%，远高于建议的 0.25–0.5%%。热量盈余过多，增加的大部分会是脂肪。", pct)))
            } else if pct > gainCautionPct + 1e-9 {
                out.append(Warning(kind: .gainFast, level: .caution,
                                   text: String(format: "每周增重约体重的 %.1f%%，高于建议的 0.25–0.5%%。热量盈余过多，增加的多为脂肪。", pct)))
            }
        case .keepFit, .endurance:
            break
        }
        return out
    }

    private static func lossWarnings(rateKg: Double, weightKg: Double, belowFloor: Bool, floorKcal: Double) -> [Warning] {
        let pct = percent(rateKg: rateKg, weightKg: weightKg)
        let floorText = floorKcal > 0 ? "（\(Int(floorKcal)) 千卡）" : ""
        switch DietSafety.rateLevel(rateKg: rateKg, weightKg: weightKg, belowFloor: belowFloor) {
        case .ok:
            return []
        case .caution:
            return [Warning(kind: .lossFast, level: .caution,
                            text: "每周超过体重的 1% 或 \(WeightUnit.body.text(lossCautionKg))：更容易掉肌肉、代谢下降，也更容易出现胆结石、疲劳和反弹。一般建议每周 0.5–1%。保存时需要再确认一次。")]
        case .danger:
            if belowFloor && pct <= lossDangerPct + 1e-9 {
                return [Warning(kind: .belowFloor, level: .danger,
                                text: "按这个速度，每日目标会低于建议下限\(floorText)，仍按下限计算，除非你再次确认。风险：肌肉流失、代谢下降、胆结石、乏力、反弹。")]
            }
            return [Warning(kind: .lossTooFast, level: .danger,
                            text: String(format: "每周约体重的 %.1f%%，超过 1.5%%，属于极快的减重：肌肉明显流失、代谢下降、胆结石、乏力和反弹的风险都大幅增加。除非在医生指导下，不建议这样做。保存时需要再确认。", pct)
                                + (belowFloor ? "每日目标也会低于建议下限\(floorText)，仍按下限计算，除非你再次确认。" : ""))]
        }
    }
}
