import Foundation

// MARK: - 每周训练量

/// 每个部位每周正式组数（热身组不计），按目的给出合适范围
enum WeeklyVolume {
    enum Status { case low, good, high
        var title: String { self == .low ? "偏少" : self == .good ? "合适" : "偏多" }
    }

    /// 各目的每个大肌群每周正式组数的参考范围
    /// - 增肌：≥10 组增长更明显，约 12–20 组后收益递减（Schoenfeld 等）
    /// - 减脂 / 减脂增肌：≥10 组有助于保住肌肉
    /// - 维持：强度保持住，每周少量组即可（Spiering 等，2021）
    static func band(_ goal: FitnessGoal) -> ClosedRange<Int> {
        switch goal {
        case .gainMuscle: return 10...20
        case .recomp: return 10...16
        case .loseFat: return 10...16
        case .keepFit: return 4...12
        case .endurance: return 4...10
        }
    }

    static func status(_ sets: Int, goal: FitnessGoal) -> Status {
        let b = band(goal)
        return sets < b.lowerBound ? .low : sets > b.upperBound ? .high : .good
    }

    /// 某周（周一开始）各部位的正式组数
    static func sets(in sessions: [WorkoutSession], weekContaining date: Date = .now) -> [BodyPart: Int] {
        let cal = Calendar.mondayFirst
        let week = cal.interval(.week, containing: date)
        var out: [BodyPart: Int] = [:]
        for s in sessions where !s.isActive && week.contains(s.startedAt) {
            for e in s.exercises {
                guard let part = ExerciseLibrary.named(e.name)?.bodyPart, part.isStrength else { continue }
                out[part, default: 0] += e.sets.filter { $0.done && $0.kind != .warmup }.count
            }
        }
        return out
    }

    /// 本周常练的部位（过去 4 周练过的）
    static func trainedParts(_ sessions: [WorkoutSession], now: Date = .now) -> [BodyPart] {
        let since = Calendar.current.date(byAdding: .day, value: -28, to: now) ?? now
        var parts = Set<BodyPart>()
        for s in sessions where !s.isActive && s.startedAt >= since {
            for e in s.exercises where !e.doneSets.isEmpty {
                if let p = ExerciseLibrary.named(e.name)?.bodyPart, p.isStrength { parts.insert(p) }
            }
        }
        return BodyPart.allCases.filter { parts.contains($0) }
    }
}

// MARK: - 个人纪录

struct PersonalRecord: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var maxWeight: Double
    var maxWeightDate: Date
    var best1RM: Double
    var best1RMDate: Date
    var bestVolume: Double
    var bestVolumeDate: Date
    /// 自重动作：单组最多次数
    var maxReps: Int
    var maxRepsDate: Date
    /// 最大重量那一组输入的原值（显示用；旧数据没有 = nil）
    var maxWeightEntry: WeightAmount? = nil
}

enum PersonalRecords {
    static func all(_ sessions: [WorkoutSession]) -> [PersonalRecord] {
        var map: [String: PersonalRecord] = [:]
        for s in sessions where !s.isActive {
            for e in s.exercises {
                let working = e.sets.filter { $0.done && $0.kind != .warmup }
                guard !working.isEmpty else { continue }
                // 单侧组按每一侧单独比较（每侧的最佳），容量两侧相加
                let w = working.map(\.maxSideWeight).max() ?? 0
                let wEntry = working.lazy.flatMap { s in BodySide.allCases.map { (s.weight($0), s.weightEntry($0)) } }
                    .first { $0.0 == w }?.1
                let rm = TrainingScheme.e1RM(working.flatMap { s in s.sidePairs.map { ($0.weight, $0.reps + (s.rir ?? 0)) } })
                // 容量按记录方式（双手各一个 = 每手 × 2）；最大重量、1RM 按每手 / 每侧
                let mode = e.sideMode
                let vol = working.reduce(0) { $0 + $1.volume(mode) }
                let reps = working.flatMap { $0.sidePairs.map(\.reps) }.max() ?? 0
                // 按标准动作归并（别名、变体都算同一个动作，纪录连续）
                let key = e.baseName
                var r = map[key] ?? PersonalRecord(name: key, maxWeight: 0, maxWeightDate: s.startedAt, best1RM: 0,
                                                      best1RMDate: s.startedAt, bestVolume: 0, bestVolumeDate: s.startedAt,
                                                      maxReps: 0, maxRepsDate: s.startedAt)
                if w > r.maxWeight { r.maxWeight = w; r.maxWeightDate = s.startedAt; r.maxWeightEntry = wEntry }
                if rm > r.best1RM { r.best1RM = rm; r.best1RMDate = s.startedAt }
                if vol > r.bestVolume { r.bestVolume = vol; r.bestVolumeDate = s.startedAt }
                if reps > r.maxReps { r.maxReps = reps; r.maxRepsDate = s.startedAt }
                map[key] = r
            }
        }
        return map.values.sorted { max($0.maxWeightDate, $0.best1RMDate) > max($1.maxWeightDate, $1.best1RMDate) }
    }

    /// 这一组是不是新纪录（比以往所有训练的最大重量、估算 1RM 都高）
    static func isRecord(_ set: WorkoutSet, previous: PersonalRecord?, unit: WeightUnit) -> String? {
        guard set.done, set.kind != .warmup, set.maxSideWeight > 0, let p = previous else { return nil }
        if set.maxSideWeight > p.maxWeight + 0.01 { return "最大重量新纪录 \(set.weightText((set.rightWeight ?? 0) > set.weight ? .right : .left, in: unit))" }
        let rm = set.sidePairs.map { $0.weight * (1 + Double($0.reps + (set.rir ?? 0)) / 30) }.max() ?? 0
        if rm > p.best1RM + 0.5 { return "估算 1RM 新纪录 \(unit.text(rm))" }
        return nil
    }
}

// MARK: - 减量周

/// 连续高强度训练后建议减量一周：组数约减 40%，重量约 90%
enum DeloadPlanner {
    static let untilKey = "deload_until"
    static let lastKey = "deload_last_end"
    static let dismissedKey = "deload_dismissed_week"
    /// 连续训练几周后建议
    static let weeksBeforeDeload = 6

    static var activeUntil: Date? {
        let t = UserDefaults.standard.double(forKey: untilKey)
        guard t > 0 else { return nil }
        let d = Date(timeIntervalSince1970: t)
        return d > .now ? d : nil
    }
    static var isActive: Bool { activeUntil != nil }

    /// 从本周往前，连续有力量训练（每周至少 2 次）的周数；遇到上次减量周就停
    static func consecutiveWeeks(_ sessions: [WorkoutSession], now: Date = .now, lastDeloadEnd: Date? = nil) -> Int {
        let cal = Calendar.mondayFirst
        var weekStart = cal.interval(.week, containing: now).start
        // 本周还没结束：从上周开始数
        weekStart = cal.date(byAdding: .weekOfYear, value: -1, to: weekStart) ?? weekStart
        var n = 0
        while n < 52 {
            let end = cal.date(byAdding: .weekOfYear, value: 1, to: weekStart) ?? weekStart
            if let last = lastDeloadEnd, last > weekStart { break }
            let count = sessions.filter { !$0.isActive && $0.startedAt >= weekStart && $0.startedAt < end && !$0.exercises.allSatisfy { $0.doneSets.isEmpty } }.count
            guard count >= 2 else { break }
            n += 1
            weekStart = cal.date(byAdding: .weekOfYear, value: -1, to: weekStart) ?? weekStart
        }
        return n
    }

    /// 是否建议本周减量：连续 6 周以上，或者至少 2 个动作力量在下滑
    static func suggestion(_ sessions: [WorkoutSession], goal: FitnessGoal, now: Date = .now) -> String? {
        guard !isActive else { return nil }
        let week = Calendar.mondayFirst.interval(.week, containing: now).start
        if UserDefaults.standard.double(forKey: dismissedKey) == week.timeIntervalSince1970 { return nil }
        let last = UserDefaults.standard.double(forKey: lastKey)
        let weeks = consecutiveWeeks(sessions, now: now, lastDeloadEnd: last > 0 ? Date(timeIntervalSince1970: last) : nil)
        if weeks >= weeksBeforeDeload {
            return "已连续训练 \(weeks) 周，建议本周减量：组数减约 40%、重量约 90%，帮助恢复、减少受伤"
        }
        return nil
    }

    static func start(now: Date = .now) {
        let end = Calendar.mondayFirst.interval(.week, containing: now).end
        UserDefaults.standard.set(end.timeIntervalSince1970, forKey: untilKey)
        UserDefaults.standard.set(end.timeIntervalSince1970, forKey: lastKey)
    }

    static func cancel() { UserDefaults.standard.removeObject(forKey: untilKey) }

    static func dismiss(now: Date = .now) {
        UserDefaults.standard.set(Calendar.mondayFirst.interval(.week, containing: now).start.timeIntervalSince1970, forKey: dismissedKey)
    }

    /// 减量：正式组数约 60%（至少 1 组），重量 90%
    static func apply(_ sets: [WorkoutSet], group: WeightEquipmentGroup?, unit: WeightUnit) -> [WorkoutSet] {
        let working = sets.filter { $0.kind == .working }
        let keep = max(1, Int((Double(working.count) * 0.6).rounded()))
        var kept = 0
        return sets.compactMap { s in
            var s = s
            if s.kind == .working {
                kept += 1
                if kept > keep { return nil }
            }
            if s.kind == .drop || s.kind == .failure { return nil }
            if s.weight > 0 && s.kind != .warmup {
                let w = ProgressionAdvisor.round(s.weight * 0.9, group: group, unit: unit)
                s.setWeight(kg: w, entry: unit.snapped(w))
            }
            // 计划带入的灰色参考重量同样按 90%
            if let hw = s.hint?.weight, hw > 0, s.kind != .warmup {
                let w = ProgressionAdvisor.round(hw * 0.9, group: group, unit: unit)
                s.hint?.weight = w
                s.hint?.weightEntry = unit.snapped(w)
            }
            return s
        }
    }
}
