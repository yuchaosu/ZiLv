import Foundation
import SwiftData

/// 与「健康」自动同步（读取部分）：打开 App 和回到前台时执行。写入在各记录保存时自动完成。
@MainActor
enum HealthAutoSync {
    private static let workoutKey = "health_workout_import_last"
    private static let cycleKey = "health_cycle_import_last"
    private static var running = false

    static let lastSyncKey = "health_last_sync"
    private static let ignoredKey = "health_workout_import_ignored"

    /// 不导入的体能训练（iPhone 上放弃了的训练，手表那边却已写入「健康」）
    static func ignoreWorkout(_ id: String) {
        var list = UserDefaults.standard.stringArray(forKey: ignoredKey) ?? []
        guard !list.contains(id) else { return }
        list.append(id)
        UserDefaults.standard.set(Array(list.suffix(200)), forKey: ignoredKey)
    }

    struct Result {
        var weights = 0, workouts = 0, cycleDays = 0
        var summary: String {
            var parts: [String] = []
            if weights > 0 { parts.append("\(weights) 次称重") }
            if workouts > 0 { parts.append("\(workouts) 条训练") }
            if cycleDays > 0 { parts.append("\(cycleDays) 天经期记录") }
            return parts.isEmpty ? "已是最新，没有新数据" : "新增 " + parts.joined(separator: "、")
        }
    }

    /// 自动同步（开关打开时）；manual = true 为手动「立即同步」，不受开关限制
    @discardableResult
    static func run(context: ModelContext, profile: UserProfile, health: HealthKitManager, manual: Bool = false) async -> Result? {
        guard (health.autoSync || manual), health.isAvailable, !running else { return nil }
        running = true
        defer { running = false }
        var result = Result()

        // 身高
        if let h = await health.latestHeightCm(), h > 0 { profile.heightCm = h.rounded() }
        // 体重、体脂率、去脂体重（体脂秤等经「健康」同步的称重）
        result.weights = await BodyImporter.sync(context: context, profile: profile, health: health)
        // 其他设备记录的体能训练
        result.workouts = await importWorkouts(context: context, profile: profile, health: health)
        // 经期记录（自动同步每天最多一次；手动同步每次都查）
        if CycleSettings.isEnabled(for: profile) {
            let last = UserDefaults.standard.object(forKey: cycleKey) as? Date
            if manual || (last.map { !Calendar.current.isDateInToday($0) } ?? true) {
                result.cycleDays = await CycleStore.importFromHealth(context)
                UserDefaults.standard.set(Date.now, forKey: cycleKey)
            }
        }
        try? context.save()
        UserDefaults.standard.set(Date.now, forKey: lastSyncKey)
        return result
    }

    /// 导入其他设备（如 Apple Watch 自带"体能训练"）的记录；本 App 写入的和已导入的按 UUID 跳过。
    /// 首次导入最近 30 天，之后从上次同步前 2 天开始（补上晚到的记录）。
    @discardableResult
    static func importWorkouts(context: ModelContext, profile: UserProfile, health: HealthKitManager) async -> Int {
        let last = UserDefaults.standard.object(forKey: workoutKey) as? Date
        let days = last.map { max(2, Int(Date.now.timeIntervalSince($0) / 86400) + 2) } ?? 30
        let summaries = await health.recentWorkouts(days: min(days, 30))
        let records = (try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? []
        let existing = Set(records.compactMap(\.healthWorkoutID)).union(UserDefaults.standard.stringArray(forKey: ignoredKey) ?? [])
        var count = 0
        for s in summaries where !existing.contains(s.id.uuidString) {
            let ex = ExerciseLibrary.fromHealth(s.type)
            // 设备记录了消耗就用设备值（通常基于心率，更准）；否则按 MET 与身体数据推算
            let kcal = s.calories ?? CalorieCalculator.exerciseCalories(met: ex.met, minutes: s.durationMinutes, body: profile.body)
            context.insert(record(from: s, exercise: ex, calories: kcal))
            count += 1
        }
        UserDefaults.standard.set(Date.now, forKey: workoutKey)
        return count
    }

    /// 「健康」里的一条体能训练 → 运动记录：距离按项目取（标「来自健康」），没有距离 = 0（不显示）；室内 / 户外按训练的标记
    static func record(from s: HealthWorkoutSummary, exercise ex: Exercise, calories kcal: Double) -> WorkoutRecord {
        let km = (s.distanceKm ?? 0) > 0 ? s.distanceKm! : 0
        let r = WorkoutRecord(date: s.start, exerciseName: ex.name, category: ex.category,
                              durationMinutes: s.durationMinutes, met: ex.met, calories: kcal,
                              distanceKm: km, note: "来自 \(s.sourceName)",
                              healthWorkoutID: s.id.uuidString, importedFromHealth: true)
        if km > 0 { r.distanceSource = .health }
        if let indoor = s.indoor, let p = CardioProfiles.profile(named: ex.name), p.hasVariants,
           p.variant(named: indoor ? "室内" : "户外") != nil {
            r.indoor = indoor
            r.variant = indoor ? "室内" : "户外"
        }
        return r
    }
}
