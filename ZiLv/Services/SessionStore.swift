import Foundation
import SwiftData

struct ExerciseHistoryItem: Identifiable {
    var id: String { session.uid }
    let session: WorkoutSession
    let exercise: SessionExercise
    var date: Date { session.startedAt }
}

struct FinishSummary {
    var minutes: Double
    var sets: Int
    var volume: Double
    var calories: Double
    var prs: [String]
    /// 消耗来源：iPhone 实时记录 / Apple Watch / 估算
    var source = "估算"
    var averageHeartRate: Double?
}

@MainActor
enum SessionStore {
    /// 某个动作的历史（新 → 旧），不含进行中的会话
    static func history(of name: String, in sessions: [WorkoutSession], excluding uid: String? = nil) -> [ExerciseHistoryItem] {
        sessions
            .filter { !$0.isActive && $0.uid != uid }
            .sorted { $0.startedAt > $1.startedAt }
            .compactMap { s in
                s.exercises.first { $0.name == name && !$0.doneSets.isEmpty }.map { ExerciseHistoryItem(session: s, exercise: $0) }
            }
    }

    /// 上次做这个动作时第 i 组的成绩（用于"上次"提示和一键填入）
    static func previousSet(_ name: String, index: Int, sessions: [WorkoutSession], excluding uid: String) -> WorkoutSet? {
        guard let last = history(of: name, in: sessions, excluding: uid).first else { return nil }
        let sets = last.exercise.doneSets
        return index < sets.count ? sets[index] : sets.last
    }

    static func best1RM(_ name: String, sessions: [WorkoutSession], excluding uid: String) -> Double {
        history(of: name, in: sessions, excluding: uid).map(\.exercise.best1RM).max() ?? 0
    }

    static func summary(_ s: WorkoutSession, profile: UserProfile, sessions: [WorkoutSession]) -> FinishSummary {
        let ex = s.exercises.filter { !$0.doneSets.isEmpty }
        let estMinutes = ex.reduce(0) { $0 + $1.estimatedMinutes }
        let minutes = max(1, s.isActive ? max(s.duration / 60, estMinutes * 0.5) : s.duration / 60)
        // 以各动作估算时长为权重求平均 MET，再按实际训练时长和个人 BMR 计算消耗
        let weighted = ex.reduce(0) { $0 + $1.met * $1.estimatedMinutes }
        let met = estMinutes > 0 ? weighted / estMinutes : 4
        let kcal = CalorieCalculator.exerciseCalories(met: met, minutes: minutes, body: profile.body)
        let prs = ex.filter { e in
            let prev = best1RM(e.name, sessions: sessions, excluding: s.uid)
            return e.best1RM > 0 && prev > 0 && e.best1RM > prev
        }
        .map(\.name)
        return FinishSummary(minutes: minutes, sets: s.doneSetCount, volume: s.totalVolume, calories: kcal, prs: prs)
    }

    /// 结束训练：生成一条运动记录（进入日历/热量统计，并同步"健康"）
    static func finish(_ s: WorkoutSession, profile: UserProfile, sessions: [WorkoutSession],
                       context: ModelContext, health: HealthKitManager,
                       measured: MeasuredWorkout? = nil) -> FinishSummary {
        // 丢掉没完成的组和空动作
        s.exercises = s.exercises.compactMap { e in
            var e = e
            e.sets = e.sets.filter(\.done)
            return e.sets.isEmpty ? nil : e
        }
        if s.endedAt == nil { s.endedAt = .now }
        var sum = summary(s, profile: profile, sessions: sessions)
        guard sum.sets > 0 else { return sum }
        if let measured { sum.calories = measured.calories }
        sum.source = measured?.sourceText ?? "估算"
        sum.averageHeartRate = measured?.averageHeartRate

        var muscleScore: [String: Double] = [:]
        for e in s.exercises {
            for (i, m) in e.musclesRaw.enumerated() { muscleScore[m, default: 0] += Double(e.doneSets.count) * (i == 0 ? 1 : 0.5) }
        }
        let strength = s.exercises.contains { $0.recordType == .weightReps || $0.recordType == .reps }
        let lines = s.exercises.map { e in "\(e.name)：" + e.doneSets.map { e.summary($0) }.joined(separator: "，") }
        var note = lines.joined(separator: "\n")
        note += "\n消耗来源：" + (measured.map { m in
            m.sourceText + (m.averageHeartRate.map { "，平均心率 \(Int($0))" } ?? "")
        } ?? "按 MET 估算")
        let record = WorkoutRecord(date: s.startedAt, exerciseName: s.displayTitle,
                                   category: strength ? .strength : .cardio,
                                   durationMinutes: sum.minutes,
                                   met: sum.calories / sum.minutes * 60 / max(CalorieCalculator.bmr(profile.body) / 24, 1),
                                   calories: sum.calories,
                                   sets: sum.sets, reps: s.exercises.reduce(0) { $0 + $1.doneSets.reduce(0) { $0 + $1.totalReps } },
                                   weightKg: 0,
                                   note: note)
        record.musclesRaw = muscleScore.sorted { $0.value > $1.value }.map(\.key)
        record.sessionUID = s.uid
        s.recordUID = record.sessionUID
        if let measured {
            record.healthWorkoutID = measured.healthWorkoutID.uuidString
            record.caloriesEdited = true
            // 其他设备记录的训练只引用，不随本记录删除
            if case .external = measured.source { record.importedFromHealth = true }
        }
        let hk = strength ? ExerciseLibrary.named("力量训练（综合）") : s.exercises.first.flatMap { ExerciseLibrary.named($0.name) }
        RecordStore.addWorkout(record, exercise: hk, context: context, health: health)
        return sum
    }

    /// 修改已结束的训练后，同步更新它生成的运动记录
    static func refreshRecord(for s: WorkoutSession, records: [WorkoutRecord], profile: UserProfile, sessions: [WorkoutSession]) {
        guard let r = records.first(where: { $0.sessionUID == s.uid }) else { return }
        let sum = summary(s, profile: profile, sessions: sessions)
        r.date = s.startedAt
        r.exerciseName = s.displayTitle
        r.durationMinutes = sum.minutes
        if !r.caloriesEdited { r.calories = sum.calories }
        r.sets = sum.sets
        r.note = s.exercises.map { e in "\(e.name)：" + e.doneSets.map { e.summary($0) }.joined(separator: "，") }
            .joined(separator: "\n")
    }
}
