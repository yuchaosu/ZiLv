import Foundation
import SwiftData
import HealthKit

struct ExerciseHistoryItem: Identifiable {
    var id: String { session.uid }
    let session: WorkoutSession
    let exercise: SessionExercise
    var date: Date { session.startedAt }
    /// 这次用的变体（nil = 标准）
    var variant: String? { exercise.effectiveVariant }
}

/// 历史按变体筛选
enum VariantFilter: Hashable {
    /// 全部（默认，历史连续）
    case all
    /// 只看某个变体；.only(nil) = 只看标准（没选变体）
    case only(String?)

    func includes(_ v: String?) -> Bool {
        switch self {
        case .all: return true
        case .only(let x): return x == v
        }
    }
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
    var maxHeartRate: Double?
    /// 心率区间（有心率数据时）
    var zones: HeartRateZoneSummary? = nil
    var zoneKind: HeartRateWorkoutKind = .strength
    /// 各组打勾完成的时间（组间心率恢复用）
    var setTimes: [Date] = []
}

@MainActor
enum SessionStore {
    /// 某个动作的历史（新 → 旧），不含进行中的会话。按标准动作归并：别名、变体全名记录的也算同一个动作；
    /// variant 指定时只要这个变体
    static func history(of name: String, in sessions: [WorkoutSession], excluding uid: String? = nil,
                        variant: VariantFilter = .all) -> [ExerciseHistoryItem] {
        let base = ExerciseLibrary.canonicalName(name)
        return sessions
            .filter { !$0.isActive && $0.uid != uid }
            .sorted { $0.startedAt > $1.startedAt }
            .compactMap { s in
                s.exercises.first { ($0.name == name || $0.baseName == base) && !$0.doneSets.isEmpty && variant.includes($0.effectiveVariant) }
                    .map { ExerciseHistoryItem(session: s, exercise: $0) }
            }
    }

    /// 上次做这个动作时第 i 组的成绩（用于"上次"提示和一键填入）。优先用同一变体的上次，没有再用任何一次
    static func previousSet(_ name: String, variant: String? = nil, index: Int, sessions: [WorkoutSession], excluding uid: String) -> WorkoutSet? {
        let last = history(of: name, in: sessions, excluding: uid, variant: .only(variant)).first
            ?? history(of: name, in: sessions, excluding: uid).first
        guard let last else { return nil }
        let sets = last.exercise.doneSets
        return index < sets.count ? sets[index] : sets.last
    }

    static func best1RM(_ name: String, sessions: [WorkoutSession], excluding uid: String, variant: VariantFilter = .all) -> Double {
        history(of: name, in: sessions, excluding: uid, variant: variant).map(\.exercise.best1RM).max() ?? 0
    }

    /// 各变体的最佳估算 1RM（key nil = 标准），按变体在历史里出现的先后
    static func bestByVariant(_ items: [ExerciseHistoryItem]) -> [(variant: String?, best1RM: Double, maxWeight: Double, count: Int)] {
        var order: [String?] = []
        var best: [String?: (Double, Double, Int)] = [:]
        for h in items.reversed() {
            let v = h.variant
            if best[v] == nil { order.append(v) }
            let cur = best[v] ?? (0, 0, 0)
            best[v] = (max(cur.0, h.exercise.best1RM), max(cur.1, h.exercise.maxWeight), cur.2 + 1)
        }
        return order.map { (variant: $0, best1RM: best[$0]!.0, maxWeight: best[$0]!.1, count: best[$0]!.2) }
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
        .map(\.displayName)
        return FinishSummary(minutes: minutes, sets: s.doneSetCount, volume: s.totalVolume, calories: kcal, prs: prs)
    }

    /// 训练里有氧动作的变体决定的室内 / 户外（第一个有场地之分的动作；没有 = nil）
    static func variantIndoor(_ exercises: [SessionExercise]) -> Bool? {
        for e in exercises { if let v = CardioProfiles.indoor(base: e.baseName, variant: e.effectiveVariant) { return v } }
        return nil
    }

    /// 结束训练：生成一条运动记录（进入日历/热量统计，并同步"健康"）
    static func finish(_ s: WorkoutSession, profile: UserProfile, sessions: [WorkoutSession],
                       context: ModelContext, health: HealthKitManager,
                       measured: MeasuredWorkout? = nil, linkHealthWorkoutID: UUID? = nil,
                       zones: HeartRateZoneSummary? = nil, heartRateKcal: Double? = nil) -> FinishSummary {
        // 丢掉没完成的组和空动作
        let before = s.exercises
        s.exercises = before.compactMap { e in
            var e = e
            e.sets = e.sets.filter(\.done)
            return e.sets.isEmpty ? nil : e
        }
        // 随时练：自动标题只留真正做了的动作
        if s.isQuick, !s.exercises.isEmpty,
           let t = QuickWorkout.updatedTitle(current: s.title, old: before, new: s.exercises) { s.title = t }
        if s.endedAt == nil { s.endedAt = .now }
        var sum = summary(s, profile: profile, sessions: sessions)
        guard sum.sets > 0 else { return sum }
        // 消耗：设备实测 > 按心率估算（Keytel）> MET 估算（WorkoutMeasurement.energy）
        let energy = WorkoutMeasurement.energy(device: measured, heartRateKcal: heartRateKcal, metKcal: sum.calories)
        var zones = zones
        sum.calories = energy.kcal
        switch energy.source {
        case .device(let name): sum.source = name
        case .heartRate: sum.source = HeartRateEnergy.sourceText; zones?.energyFromHeartRate = true
        case .met: sum.source = "估算"
        }
        sum.averageHeartRate = measured?.averageHeartRate ?? zones?.averageHR
        sum.maxHeartRate = measured?.maxHeartRate ?? zones?.maxObservedHR
        sum.zones = zones
        sum.setTimes = s.exercises.flatMap { $0.doneSets.compactMap(\.doneAt) }.sorted()

        var muscleScore: [String: Double] = [:]
        for e in s.exercises {
            for (i, m) in e.musclesRaw.enumerated() { muscleScore[m, default: 0] += Double(e.doneSets.count) * (i == 0 ? 1 : 0.5) }
        }
        let strength = s.exercises.contains { $0.recordType == .weightReps || $0.recordType == .reps }
        let lines = s.exercises.map { e in "\(e.nameWithMode)：" + e.doneSets.map { e.summary($0) }.joined(separator: "，") }
        var note = lines.joined(separator: "\n")
        note += "\n" + (energy.source == .heartRate ? zones.map(HeartRateAnalysis.sourceLine) ?? sourceLine(measured) : sourceLine(measured))
        let record = WorkoutRecord(date: s.startedAt, exerciseName: s.displayTitle,
                                   category: strength ? .strength : .cardio,
                                   durationMinutes: sum.minutes,
                                   met: sum.calories / sum.minutes * 60 / max(CalorieCalculator.bmr(profile.body) / 24, 1),
                                   calories: sum.calories,
                                   sets: sum.sets, reps: s.exercises.reduce(0) { $0 + $1.doneSets.reduce(0) { $0 + $1.totalReps } },
                                   weightKg: 0,
                                   note: note)
        record.musclesRaw = muscleScore.sorted { $0.value > $1.value }.map(\.key)
        // 距离：组里填的（用户值）> 手表测的（室内为估算）> 从「健康」取的；都没有就不记（不是 0）
        let cardioSets = s.exercises.filter { $0.recordType == .distanceTime }.flatMap(\.doneSets)
        let setKm = cardioSets.filter { !$0.distanceFromHealth }.reduce(0) { $0 + $1.distanceKm }
        let healthKm = cardioSets.filter(\.distanceFromHealth).reduce(0) { $0 + $1.distanceKm }
        if let d = WorkoutMeasurement.distance(setKm: setKm, healthKm: healthKm, measured: measured) {
            record.distanceKm = d.km
            record.distanceSource = d.source
        }
        // 室内 / 户外（跑步、步行、骑车有区分）
        let activity = s.activityTypeRaw > 0 ? HKWorkoutActivityType(rawValue: UInt(s.activityTypeRaw)) ?? .other
                                             : FitnessActivities.suggested(for: s.exercises)
        let vIndoor = variantIndoor(s.exercises)
        if let v = vIndoor ?? (FitnessActivities.activity(activity).hasLocation ? (measured?.indoor ?? s.indoor) : nil) { record.indoor = v }
        record.sessionUID = s.uid
        s.recordUID = record.sessionUID
        record.heartRateZones = zones
        sum.zoneKind = HeartRateWorkoutKind.of(category: record.category, names: s.exercises.map(\.name))
        if energy.source == .heartRate { record.caloriesEdited = true }
        if let measured {
            record.caloriesEdited = true
            if let id = measured.healthWorkoutID {
                record.healthWorkoutID = id.uuidString
                // 手表 / 其他设备记录的训练只引用，不随本记录删除
                record.importedFromHealth = measured.isOtherSource
            }
        } else if let linkHealthWorkoutID {
            // 手表已写入「健康」（但没测到可用的消耗）：估算消耗，引用手表那条，不再另写一条
            record.healthWorkoutID = linkHealthWorkoutID.uuidString
            record.importedFromHealth = true
        }
        // 「健康」自动同步可能已经把同一条体能训练当作其他设备的训练导入了：删掉那条，避免重复计算
        if let hid = record.healthWorkoutID {
            let imported = (try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? []
            for r in imported where r.healthWorkoutID == hid && r.sessionUID == nil { context.delete(r) }
        }
        // 「健康」里的类别：手动选过的优先；否则力量为传统 / 功能性力量训练，有氧为实际项目（跑步、骑车…）
        RecordStore.addWorkout(record, healthType: FitnessActivities.forSession(s), context: context, health: health)
        return sum
    }

    /// 训练已经保存后再从「健康」补距离（手表训练同步过来时）：填没填距离的组，记录还没有距离时一起更新（标「来自健康」）。
    /// 用户填过的、手表测到的距离不动。返回是否补上了
    @discardableResult
    static func backfillDistance(_ s: WorkoutSession, record: WorkoutRecord?, provider: HealthDistanceProvider) async -> Bool {
        var ex = s.exercises
        guard await HealthDistance.fill(&ex, sessionStart: s.startedAt, sessionEnd: s.endedAt ?? s.startedAt, provider: provider) else { return false }
        s.exercises = ex
        let healthKm = ex.filter { $0.recordType == .distanceTime }.flatMap(\.doneSets).filter(\.distanceFromHealth)
            .reduce(0) { $0 + $1.distanceKm }
        if let r = record, r.distanceKm <= 0, healthKm > 0 {
            r.distanceKm = healthKm
            r.distanceSource = .health
        }
        return true
    }

    /// 手表的数据同步到 iPhone 的「健康」要一会儿：先补一次，没补上过一会儿再补一次
    static func backfillDistanceSoon(sessionUID uid: String, context: ModelContext, provider: HealthDistanceProvider,
                                     delays: [Duration] = [.zero, .seconds(90)]) {
        Task { @MainActor in
            for d in delays {
                if d > .zero { try? await Task.sleep(for: d) }
                guard let s = (try? context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.uid == uid })))?.first,
                      needsHealthDistance(s) else { return }
                let rec = (try? context.fetch(FetchDescriptor<WorkoutRecord>()))?.first { $0.sessionUID == uid }
                if await backfillDistance(s, record: rec, provider: provider) { try? context.save(); return }
            }
        }
    }

    /// 还有没填距离的距离类有氧组（跑步、步行、骑行、游泳）
    static func needsHealthDistance(_ s: WorkoutSession) -> Bool {
        s.exercises.contains { e in
            e.recordType == .distanceTime && HealthDistance.kind(forName: e.baseName) != nil
                && e.doneSets.contains { $0.distanceKm <= 0 }
        }
    }

    static let sourcePrefix = "消耗来源："

    /// 运动记录备注里的「消耗来源」一行
    static func sourceLine(_ m: MeasuredWorkout?) -> String {
        sourcePrefix + (m.map { m in m.sourceText + (m.heartRateText.map { "，" + $0 } ?? "") } ?? "按 MET 估算")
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
        r.note = s.exercises.map { e in "\(e.nameWithMode)：" + e.doneSets.map { e.summary($0) }.joined(separator: "，") }
            .joined(separator: "\n")
    }
}
