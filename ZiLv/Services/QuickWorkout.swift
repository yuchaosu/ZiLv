import Foundation

/// 「随时练」：计划外临时练一两个动作（如两组平板支撑），不生成计划、不加热身组。
///
/// 保存成普通的 WorkoutSession（isQuick = true）+ 运动记录，所以历史、个人纪录、容量、热量、「健康」和智能建议都照常算。
/// 滚动计划完全忽略它：不算完成循环里的某一天，也不算「当天练过」——只做了随时练的日子，
/// 对排程来说和没练一样（照常按休息预算算休息 / 顺延），也不会问「算作完成「X」吗？」。
enum QuickWorkout {
    /// 新开一次随时练：一个动作、n 组空白正式组（数值不预填，进入训练后只带入这个动作上次的成绩）
    static func makeSession(exercise: Exercise, sets: Int = QuickTraining.defaultSets, startedAt: Date = .now) -> WorkoutSession {
        let s = WorkoutSession(title: "", exercises: [newExercise(exercise, sets: sets)], startedAt: startedAt)
        s.isQuick = true
        s.title = title(for: s.exercises)
        return s
    }

    /// 随时练里加的动作：默认 2 组
    static func newExercise(_ e: Exercise, sets: Int = QuickTraining.defaultSets) -> SessionExercise {
        SessionExercise(exercise: e, sets: (0..<max(1, min(20, sets))).map { _ in WorkoutSet() })
    }

    static func title(for exercises: [SessionExercise]) -> String {
        QuickTraining.title(exercises.map(\.displayName))
    }

    /// 标题还是自动生成的（用户没改过）：动作变了跟着变
    static func updatedTitle(current: String, old: [SessionExercise], new: [SessionExercise]) -> String? {
        guard current.isEmpty || current == title(for: old) else { return nil }
        let t = title(for: new)
        return t == current ? nil : t
    }

    /// 排程只看计划内的训练：去掉随时练的训练，以及它们生成的运动记录
    static func excluding(records: [WorkoutRecord], sessions: [WorkoutSession]) -> ([WorkoutRecord], [WorkoutSession]) {
        let quick = Set(sessions.filter(\.isQuick).map(\.uid))
        guard !quick.isEmpty else { return (records, sessions) }
        return (records.filter { r in r.sessionUID.map { !quick.contains($0) } ?? true },
                sessions.filter { !$0.isQuick })
    }

    /// 最近练过的动作（随时练选动作时放在最上面），按最近一次的时间
    static func recentExercises(_ sessions: [WorkoutSession], limit: Int = 8) -> [Exercise] {
        var seen = Set<String>()
        var out: [Exercise] = []
        for s in sessions.filter({ !$0.isActive }).sorted(by: { $0.startedAt > $1.startedAt }) {
            for e in s.exercises where !e.doneSets.isEmpty {
                let key = e.displayName
                guard !seen.contains(key), let ex = ExerciseLibrary.named(e.baseName) else { continue }
                seen.insert(key)
                out.append(ex.withVariant(e.effectiveVariant))
                if out.count >= limit { return out }
            }
        }
        return out
    }
}
