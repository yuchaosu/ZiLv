import Foundation
import SwiftData

/// 动作组：几个常一起练的动作和各自的安排（组数 × 次数 / 时长、休息、训练方式），可以整组加到力量日或训练中。
/// 所有属性都有默认值：新增实体，旧数据库自动迁移
@Model
final class ExerciseGroup {
    /// 训练日里加入的动作用它关联回这个组（groupID）
    var uid: UUID = UUID()
    var name: String = ""
    var note: String = ""
    /// 有序的动作（[PlanExercise] JSON；动作本身的 groupID 等字段为空）
    var itemsData: Data = Data()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(name: String, note: String = "", items: [PlanExercise] = []) {
        self.uid = UUID()
        self.name = name
        self.note = note
        self.itemsData = (try? JSONEncoder().encode(items)) ?? Data()
        self.createdAt = .now
        self.updatedAt = .now
    }

    var items: [PlanExercise] {
        get { (try? JSONDecoder().decode([PlanExercise].self, from: itemsData)) ?? [] }
        set { itemsData = (try? JSONEncoder().encode(newValue.map(\.ungrouped))) ?? Data() }
    }

    /// 列表里的一行说明：「卧推、上斜哑铃卧推、绳索夹胸」
    var itemsSummary: String {
        items.map(\.displayName).joined(separator: "、")
    }
}

extension PlanExercise {
    /// 去掉动作组关联（存进动作组、取消关联时用）
    var ungrouped: PlanExercise {
        var e = self
        e.groupID = nil
        e.groupBlock = nil
        e.groupName = nil
        return e
    }

    /// 只比较安排（组数、次数、重量、逐组安排、时长、休息、训练方式、单侧、变体、备注），不比较 id 和关联
    var prescriptionSignature: [String] {
        [name, variant ?? "", "\(sets)", reps, "\(durationMinutes)", "\(restSeconds)", schemeRaw ?? "",
         sideModeRaw ?? SideMode.legacy(unilateralRaw)?.rawValue ?? "", tip, weightKg.map { "\($0)" } ?? "",
         weightEntry.map { "\($0.value)\($0.unit.rawValue)" } ?? "", "\(plannedSets)"]
    }

    /// 同步时用来对应同一个动作：标准动作名 + 变体
    var groupMatchKey: String { ExerciseLibrary.canonicalName(name) + "|" + (effectiveVariant ?? "") }
}
