import Foundation

/// 力量增长建议（只是建议，用户可以不采用）
struct ProgressionAdvice: Equatable, Codable {
    enum Kind: String, Codable { case addWeight, addReps, addSet, keep, deload }
    var kind: Kind
    /// 一句话建议，如「建议加到 65 kg」
    var title: String
    /// 依据，如「连续 2 次每组都做满 12 次」
    var reason: String
    /// 采用后正式组的重量（公斤）
    var weight: Double?
    /// 采用后正式组的次数
    var reps: Int?
    /// 采用后加几组
    var extraSets: Int = 0
    /// 采用后的重量按这个动作的单位取整后的数值（如 135 lb）；旧数据没有 = nil
    var weightEntry: WeightAmount? = nil

    var canApply: Bool { kind != .keep }
}

/// 渐进超负荷建议。规则依据：
/// - ACSM 2009 立场声明：渐进超负荷是进步的首要原则，按目标与训练水平调整；
/// - 「2-for-2」：连续两次训练在目标次数上限之上完成，才增加负荷（上肢约 2.5%、下肢约 5%，按器械步长取整）；
/// - 双重进阶：同一重量先加次数，做满次数上限再加重量；
/// - 增肌：每块肌肉每周 10 组以上增长更多，约 12–20 组后收益递减（Schoenfeld 等）——停滞时可加 1 组；
/// - 减脂：热量缺口下以保持力量和训练量为目标，不建议加组；力量连续下滑时减量；
/// - 维持：每周少量高强度训练即可维持（Spiering 等，2021）——只在轻松做满时小幅加重，不建议加组。
enum ProgressionAdvisor {
    /// 各目的的正式组目标次数
    static func repRange(_ goal: FitnessGoal, recordType: RecordType) -> ClosedRange<Int> {
        if recordType == .reps { return goal == .endurance ? 15...25 : 8...20 }
        switch goal {
        case .endurance: return 12...20
        default: return 6...12
        }
    }

    /// 每个动作建议的正式组上限（停滞时加组不超过）
    static func maxWorkingSets(_ goal: FitnessGoal) -> Int {
        switch goal {
        case .gainMuscle: return 5
        case .recomp: return 4
        default: return 0   // 减脂、维持、耐力不建议加组
        }
    }

    struct SessionStat: Equatable {
        var topWeight: Double
        /// 在最大重量下各正式组的次数
        var repsAtTop: [Int]
        var workingSets: Int
        var best1RM: Double
    }

    /// 一次训练里这个动作的正式组概况（热身、递减组不算）
    static func stat(_ sets: [WorkoutSet]) -> SessionStat? {
        let working = sets.filter { $0.done && $0.kind == .working }
        guard !working.isEmpty else { return nil }
        let top = working.map(\.weight).max() ?? 0
        // 单侧组以较弱一侧的次数为准（弱侧达标才建议加重），1RM 取较好一侧
        let atTop = working.filter { abs($0.weight - top) < 0.01 }.map(\.weakerSideReps)
        let e1rm = working.flatMap { s in s.sidePairs.map { $0.weight * (1 + Double($0.reps + (s.rir ?? 0)) / 30) } }.max() ?? 0
        return SessionStat(topWeight: top, repsAtTop: atTop, workingSets: working.count, best1RM: e1rm)
    }

    /// 按器械步长取整（按这个动作的显示单位取整，避免磅数出现零碎小数）
    static func round(_ kg: Double, group: WeightEquipmentGroup?, unit: WeightUnit) -> Double {
        let step = unit.coarseStep(group: group, weightKg: kg)
        let v = (unit.fromKg(kg) / step).rounded() * step
        return unit.toKg(v)
    }

    /// history：这个动作最近几次训练完成的组（最新在前）
    /// mode：左右记录方式。双手各一个 / 交替的重量是每手的：按哑铃步长加减，建议写「每手」
    static func advise(history: [[WorkoutSet]], goal: FitnessGoal, recordType: RecordType,
                       group: WeightEquipmentGroup? = .barbell, lowerBody: Bool = false, unit: WeightUnit,
                       mode: SideMode = .bilateral) -> ProgressionAdvice? {
        var a = advise(history: history, goal: goal, recordType: recordType,
                       group: mode.perHand ? .dumbbell : group, lowerBody: lowerBody, unit: unit, raw: true)
        if mode.perHand, var x = a, x.weight != nil {
            x.title = x.title.replacingOccurrences(of: "加到 ", with: "加到每手 ").replacingOccurrences(of: "减到 ", with: "减到每手 ")
            a = x
        } else if mode.perHand, var x = a, x.kind == .keep, x.title.hasPrefix("保持 ") {
            x.title = "保持每手 " + x.title.dropFirst(3)
            a = x
        }
        return a
    }

    private static func advise(history: [[WorkoutSet]], goal: FitnessGoal, recordType: RecordType,
                               group: WeightEquipmentGroup?, lowerBody: Bool, unit: WeightUnit, raw: Bool) -> ProgressionAdvice? {
        let stats = history.compactMap(stat)
        guard stats.count >= 2 else { return nil }
        let range = repRange(goal, recordType: recordType)
        let s0 = stats[0], s1 = stats[1]

        if recordType == .reps {
            return bodyweightAdvice(stats, range: range, goal: goal)
        }
        guard recordType == .weightReps, s0.topWeight > 0 else { return nil }

        // 1. 力量连续 3 次下降超过 5%：减量恢复
        if stats.count >= 3, stats[0].best1RM < stats[1].best1RM, stats[1].best1RM < stats[2].best1RM,
           stats[0].best1RM < stats[2].best1RM * 0.95 {
            let w = round(s0.topWeight * 0.9, group: group, unit: unit)
            return ProgressionAdvice(kind: .deload, title: "建议减到 \(unit.text(w))，做一周减量",
                                     reason: goal == .loseFat ? "力量连续 3 次下降，减脂期常见，先减量恢复再回到原重量"
                                                              : "力量连续 3 次下降，可能疲劳累积，减量一周有助恢复",
                                     weight: w, reps: nil, weightEntry: unit.snapped(w))
        }

        // 2. 2-for-2：连续两次同一重量每组都做满次数上限 → 加重
        let full0 = s0.repsAtTop.allSatisfy { $0 >= range.upperBound }
        let full1 = s1.repsAtTop.allSatisfy { $0 >= range.upperBound }
        if full0 && full1 && abs(s0.topWeight - s1.topWeight) < 0.01 {
            let pct = lowerBody ? 0.05 : 0.025
            // 按显示单位的步长取整；至少比现在重一个步长（例如 132.3 lb → 135 lb）
            let step = unit.coarseStep(group: group, weightKg: s0.topWeight)
            let now = unit.fromKg(s0.topWeight)
            let target = max(((now * (1 + pct)) / step).rounded() * step, (now / step).rounded(.down) * step + step)
            let w = unit.toKg(target)
            let newReps = max(range.lowerBound, range.upperBound - 4)
            let note = goal == .keepFit ? "，维持期也可以保持原重量" : goal == .loseFat ? "，减脂期能加就加，加不动保持即可" : ""
            return ProgressionAdvice(kind: .addWeight, title: "建议加到 \(unit.text(w))，每组 \(newReps) 次起",
                                     reason: "连续 2 次每组都做满 \(range.upperBound) 次" + note,
                                     weight: w, reps: newReps, weightEntry: unit.amount(target))
        }

        // 3. 停滞：最近 3 次同一重量、次数没有增加
        guard stats.count >= 3 else { return nil }
        let recent = Array(stats.prefix(stats.count >= 4 ? 4 : 3))
        let sameWeight = recent.allSatisfy { abs($0.topWeight - s0.topWeight) < 0.01 }
        let noRepGain = recent.dropFirst().allSatisfy { ($0.repsAtTop.reduce(0, +)) >= s0.repsAtTop.reduce(0, +) }
        guard sameWeight && noRepGain else { return nil }

        switch goal {
        case .gainMuscle, .recomp:
            if recent.count >= 4, s0.workingSets < maxWorkingSets(goal) {
                return ProgressionAdvice(kind: .addSet, title: "建议加 1 组（\(s0.workingSets) → \(s0.workingSets + 1) 组）",
                                         reason: "同一重量 4 次没有进步；每块肌肉每周 10 组以上增长更多，加一组增加训练量",
                                         weight: nil, reps: nil, extraSets: 1)
            }
            let minReps = s0.repsAtTop.min() ?? range.lowerBound
            let target = min(range.upperBound, minReps + 1)
            return ProgressionAdvice(kind: .addReps, title: "建议这个重量每组做到 \(target) 次",
                                     reason: "同一重量 3 次没有进步；先加次数（双重进阶），做满 \(range.upperBound) 次再加重",
                                     weight: nil, reps: target)
        case .loseFat:
            return ProgressionAdvice(kind: .keep, title: "保持 \(unit.text(s0.topWeight))",
                                     reason: "减脂期能保住重量和次数就是成功，不必勉强加量", weight: nil, reps: nil)
        case .endurance:
            let target = min(range.upperBound, (s0.repsAtTop.min() ?? range.lowerBound) + 2)
            return ProgressionAdvice(kind: .addReps, title: "建议每组做到 \(target) 次", reason: "耐力目标以加次数为主",
                                     weight: nil, reps: target)
        case .keepFit:
            return nil
        }
    }

    private static func bodyweightAdvice(_ stats: [SessionStat], range: ClosedRange<Int>, goal: FitnessGoal) -> ProgressionAdvice? {
        let s0 = stats[0], s1 = stats[1]
        let full = { (s: SessionStat) in s.repsAtTop.allSatisfy { $0 >= range.upperBound } }
        if full(s0) && full(s1) {
            if s0.workingSets < max(maxWorkingSets(goal), 3) && goal != .loseFat && goal != .keepFit {
                return ProgressionAdvice(kind: .addSet, title: "建议加 1 组", reason: "连续 2 次每组都做满 \(range.upperBound) 次",
                                         weight: nil, reps: nil, extraSets: 1)
            }
            return ProgressionAdvice(kind: .keep, title: "可以换更难的变式或负重",
                                     reason: "连续 2 次每组都做满 \(range.upperBound) 次", weight: nil, reps: nil)
        }
        guard stats.count >= 3, goal != .keepFit else { return nil }
        let total0 = s0.repsAtTop.reduce(0, +)
        if stats.prefix(3).dropFirst().allSatisfy({ $0.repsAtTop.reduce(0, +) >= total0 }) {
            let target = min(range.upperBound, (s0.repsAtTop.min() ?? range.lowerBound) + 1)
            return ProgressionAdvice(kind: .addReps, title: "建议每组做到 \(target) 次", reason: "3 次没有进步，每次多做 1 次",
                                     weight: nil, reps: target)
        }
        return nil
    }

    /// 采用建议：只改还没做的正式组
    static func apply(_ a: ProgressionAdvice, to sets: inout [WorkoutSet]) {
        for i in sets.indices where !sets[i].done && sets[i].kind == .working {
            if let w = a.weight { sets[i].setWeight(kg: w, entry: a.weightEntry); sets[i].rightWeight = nil; sets[i].rightWeightEntry = nil }  // 两侧 / 两手都用建议重量
            if let r = a.reps { sets[i].reps = r; if sets[i].rightReps != nil { sets[i].rightReps = r } }
        }
        if a.extraSets > 0, let last = sets.last(where: { $0.kind == .working }) ?? sets.last {
            for _ in 0..<a.extraSets {
                var s = last; s.id = UUID(); s.done = false; s.kind = .working
                if let w = a.weight { s.setWeight(kg: w, entry: a.weightEntry) }
                sets.append(s)
            }
        }
    }

    /// 某个动作的建议（从训练记录计算）
    @MainActor
    static func advice(for name: String, goal: FitnessGoal, sessions: [WorkoutSession], excluding uid: String? = nil) -> ProgressionAdvice? {
        guard let ex = ExerciseLibrary.named(name) else { return nil }
        // 只比较同一种左右记录方式的训练（双侧的总重和双手各一个的每手重量不能放在一起比）
        let all = SessionStore.history(of: name, in: sessions, excluding: uid)
        guard let mode = all.first?.exercise.sideMode else { return nil }
        let history = all.filter { $0.exercise.sideMode == mode }.prefix(5).map(\.exercise.sets)
        return advise(history: Array(history), goal: goal, recordType: ex.recordType,
                      group: WeightEquipmentGroup.of(ex.equipment.rawValue),
                      lowerBody: [.legs, .glutes].contains(ex.bodyPart),
                      unit: WeightUnit.forExercise(name: ex.name, equipment: ex.equipment.rawValue), mode: mode)
    }
}
