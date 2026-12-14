import Foundation
import SwiftData
import HealthKit

/// 统一的保存/删除入口：先写本地 SwiftData，再（可选）同步到"健康"
@MainActor
enum RecordStore {
    static func addFood(_ entry: FoodEntry, context: ModelContext, health: HealthKitManager) {
        // 使用指南进行中只演示，什么都不记录（保险：页面上的保存按钮已经拦下）
        guard !TutorialCenter.isActive else { return }
        context.insert(entry)
        Task { @MainActor in
            // 限时进食：窗口外记录给出温和提醒（仍然记录）
            DietNotice.shared.check(entryDate: entry.date, profile: (try? context.fetch(FetchDescriptor<UserProfile>()))?.first)
            await ProteinPlan.reschedule(context)
            WatchSync.shared.pushToday()
        }
        guard health.autoSync else { return }
        Task {
            let n = Nutrition(calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
            if let ids = try? await health.saveFood(name: entry.name, date: entry.date, nutrition: n) {
                entry.healthSampleIDs = ids.map(\.uuidString)
            }
        }
    }

    static func deleteFood(_ entry: FoodEntry, context: ModelContext, health: HealthKitManager) {
        let ids = entry.healthSampleIDs
        context.delete(entry)
        if !ids.isEmpty { Task { await health.deleteSamples(ids: ids) } }
    }

    static func addWorkout(_ record: WorkoutRecord, exercise: Exercise?, context: ModelContext, health: HealthKitManager) {
        addWorkout(record, healthType: exercise?.healthType ?? .other, context: context, health: health)
    }

    static func addWorkout(_ record: WorkoutRecord, healthType type: HKWorkoutActivityType, context: ModelContext, health: HealthKitManager) {
        guard !TutorialCenter.isActive else { return }
        context.insert(record)
        // 已有对应的「健康」体能训练（实时记录或 Apple Watch 记录）时不重复写入
        guard health.autoSync, !record.importedFromHealth, record.healthWorkoutID == nil else { return }
        Task {
            guard !record.importedFromHealth, record.healthWorkoutID == nil else { return }
            if let id = try? await health.saveWorkout(type: type, start: record.date, minutes: record.durationMinutes,
                                                     calories: record.calories, distanceKm: record.distanceKm) {
                record.healthWorkoutID = id.uuidString
            }
        }
    }

    static func deleteWorkout(_ record: WorkoutRecord, context: ModelContext, health: HealthKitManager) {
        let id = record.healthWorkoutID
        let imported = record.importedFromHealth
        context.delete(record)
        // 只删除本 App 写入的；从"健康"导入的（如 Apple Watch 记录）保留原样
        if let id, !imported { Task { await health.deleteWorkout(id: id) } }
    }

    /// entry：输入的原值（数值 + 单位），原样保存；kg 为它的精确换算
    static func addWeight(_ kg: Double, entry: WeightAmount? = nil, date: Date, profile: UserProfile, context: ModelContext,
                          health: HealthKitManager) {
        guard !TutorialCenter.isActive else { return }
        let record = WeightRecord(date: date, weightKg: kg)
        record.entry = entry
        context.insert(record)
        if Calendar.current.isDateInToday(date) { profile.weightKg = kg }
        guard health.autoSync else { return }
        Task {
            if let id = try? await health.saveWeight(kg, entry: entry, date: date) { record.healthSampleID = id.uuidString }
        }
    }

    static func deleteWeight(_ record: WeightRecord, context: ModelContext, health: HealthKitManager) {
        let id = record.healthSampleID
        let imported = record.importedFromHealth
        context.delete(record)
        if let id, !imported { Task { await health.deleteSamples(ids: [id]) } }
    }
}
