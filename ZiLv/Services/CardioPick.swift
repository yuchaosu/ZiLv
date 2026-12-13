import Foundation
import HealthKit

/// 有氧 / HIIT 不预设具体项目：计划里只写「有氧」「HIIT」，每次开始时再选这次做什么（最近做过的排在前面）。
/// 柔韧仍按设置里的动作（默认拉伸）
enum CardioPick {
    /// 这种附加项目开始时要不要选项目
    static func applies(_ k: AddOnKind) -> Bool { k != .mobility }

    /// 待选项目的显示名
    static func title(_ k: AddOnKind) -> String { k == .hiit ? "HIIT" : "有氧" }

    /// 待选的占位动作：不对应动作库里的某个项目，开始前换成选中的项目
    static func placeholder(_ k: AddOnKind) -> Exercise {
        Exercise(name: title(k), category: .cardio, met: k == .hiit ? 8.0 : 6.5,
                 healthType: k == .hiit ? .highIntensityIntervalTraining : .mixedCardio, bodyPart: .cardio)
    }

    /// 计划动作里第一个待选的项目
    static func pendingKind(_ list: [PlanExercise]) -> AddOnKind? { list.first { $0.addOnPick != nil }?.addOnPick }

    /// 用选中的项目替换待选的占位：时长、强度提示保留，热量按选中项目的 MET
    static func resolve(_ list: [PlanExercise], with ex: Exercise) -> [PlanExercise] {
        list.map { pe in
            guard pe.addOnPick != nil else { return pe }
            var out = PlanExercise(from: ex)
            out.id = pe.id
            out.sets = 0
            out.durationMinutes = pe.durationMinutes
            out.reps = pe.reps
            out.restSeconds = 0
            out.tip = pe.tip
            return out
        }
    }

    /// 最近做过的有氧项目（新的在前、不重复）：运动记录和训练里动作库认得的有氧
    static func recent(records: [WorkoutRecord], sessions: [WorkoutSession], limit: Int = 5) -> [Exercise] {
        var hits: [(Date, Exercise)] = []
        for r in records where r.category == .cardio {
            if let ex = ExerciseLibrary.named(r.exerciseName), ex.category == .cardio { hits.append((r.date, ex)) }
        }
        for s in sessions where !s.isActive {
            for e in s.exercises where !e.doneSets.isEmpty {
                if let ex = ExerciseLibrary.named(e.baseName), ex.category == .cardio { hits.append((s.startedAt, ex)) }
            }
        }
        var seen = Set<String>()
        var out: [Exercise] = []
        for (_, ex) in hits.sorted(by: { $0.0 > $1.0 }) where seen.insert(ex.name).inserted {
            out.append(ex)
            if out.count >= limit { break }
        }
        return out
    }

    /// 可选的项目：最近做过的在前，再是动作库里其余的有氧（不重复）；有搜索词时只留匹配的
    static func options(recent: [Exercise], query: String = "") -> [Exercise] {
        let names = Set(recent.map(\.name))
        let all = recent + ExerciseLibrary.byCategory(.cardio).filter { !names.contains($0.name) }
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? all : all.filter { ExerciseLibrary.matches($0, query: q) }
    }

    /// 选了项目时的 MET：按项目本身，强度低 / 高时上下浮动
    static func met(_ ex: Exercise, intensity: QuickIntensity) -> Double {
        switch intensity {
        case .low: return ex.met * 0.75
        case .moderate: return ex.met
        case .high: return ex.met * 1.25
        }
    }

    /// 手表发来的动作名不在动作库里时（旧版手表没选项目就开始了「有氧」）：按综合有氧收下，不丢记录
    static func fallback(_ name: String) -> Exercise? {
        AddOnKind.allCases.filter(applies).first { title($0) == name }.map(placeholder)
    }
}
