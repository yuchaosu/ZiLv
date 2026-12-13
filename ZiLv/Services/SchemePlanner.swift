import Foundation

/// 按训练方式和历史强度生成 iPhone 训练的各组
enum SchemePlanner {
    /// 最近 3 次训练正式组估算的 1RM（取最高）
    @MainActor
    static func recent1RM(_ name: String, sessions: [WorkoutSession], excluding uid: String? = nil) -> Double {
        SessionStore.history(of: name, in: sessions, excluding: uid).prefix(3)
            .map { TrainingScheme.e1RM($0.exercise.doneSets.filter { $0.kind == .working }.map { ($0.weight, $0.weakerSideReps + ($0.rir ?? 0)) }) }  // 单侧按弱侧
            .max() ?? 0
    }

    /// 生成各组：base 为 nil 时按历史预测（目标次数下留 1–2 次余力）
    @MainActor
    static func sets(for ex: Exercise, scheme: TrainingScheme, reps: Int, sets n: Int, base: Double? = nil,
                     baseEntry: WeightAmount? = nil, sessions: [WorkoutSession], excluding uid: String? = nil) -> [WorkoutSet] {
        let unit = WeightUnit.forExercise(name: ex.name, equipment: ex.equipment.rawValue)
        let round: (Double) -> Double = { ProgressionAdvisor.round($0, group: WeightEquipmentGroup.of(ex.equipment.rawValue), unit: unit) }
        let w = base ?? round(TrainingScheme.predictedWeight(e1RM: recent1RM(ex.name, sessions: sessions, excluding: uid), reps: reps))
        let wEntry = base == nil ? nil : WeightAmount.valid(baseEntry, for: w)
        return scheme.sets(baseWeight: w, reps: reps, sets: n, round: round).map {
            var s = WorkoutSet(kind: SetKind(rawValue: $0.kind.rawValue) ?? .working, reps: $0.reps)
            // 带上输入原值：和计划重量一样的组用计划的原值，按步长取整的组按这个动作的单位记
            s.setWeight(kg: $0.weight, entry: $0.weight == w ? (wEntry ?? unit.snapped(w)) : unit.snapped($0.weight))
            return s
        }
    }
}
