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
                     sessions: [WorkoutSession], excluding uid: String? = nil) -> [WorkoutSet] {
        let kgStep = [.dumbbell, .kettlebell].contains(ex.equipment) ? 1.0 : 2.5
        let unit = WeightUnit.forExercise(name: ex.name, equipment: ex.equipment.rawValue)
        let round: (Double) -> Double = { ProgressionAdvisor.round($0, kgStep: kgStep, unit: unit) }
        let w = base ?? round(TrainingScheme.predictedWeight(e1RM: recent1RM(ex.name, sessions: sessions, excluding: uid), reps: reps))
        return scheme.sets(baseWeight: w, reps: reps, sets: n, round: round).map {
            WorkoutSet(kind: SetKind(rawValue: $0.kind.rawValue) ?? .working, weight: $0.weight, reps: $0.reps)
        }
    }
}
