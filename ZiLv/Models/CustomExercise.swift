import Foundation
import SwiftData
import HealthKit

/// 用户自建动作（本地可编辑）
@Model
final class CustomExercise {
    var name: String
    var categoryRaw: String
    var met: Double
    var musclesRaw: [String]
    var steps: String
    var cautions: String
    var usesDistance: Bool
    var createdAt: Date
    var bodyPartRaw: String = BodyPart.fullBody.rawValue
    var equipmentRaw: String = Equipment.none.rawValue
    var recordTypeRaw: String = RecordType.weightReps.rawValue
    /// 变体（宽握、窄握、V把…），训练时在动作内部选择。新增字段都有默认值，旧数据轻量迁移
    var variantsRaw: [String] = []
    /// 别名（同一动作的其他叫法，用于搜索）
    var aliasesRaw: [String] = []
    /// 旧版：默认是否左右分开记录（nil = 按名字判断）。新数据写 sideModeRaw；true 迁移为「逐边」
    var unilateralDefault: Bool? = nil
    /// 默认的左右记录方式（SideMode 原始值；nil = 按名字 / 器械判断）。新增可选列，旧数据轻量迁移
    var sideModeRaw: String? = nil

    /// 手动指定的默认方式：新字段优先；旧版「左右分开」开 = 逐边
    var sideModeDefault: SideMode? {
        get { sideModeRaw.flatMap(SideMode.init(rawValue:)) ?? (unilateralDefault == true ? .sideBySide : nil) }
        set { sideModeRaw = newValue?.rawValue; unilateralDefault = newValue.map(\.recordsSides) }
    }

    init(name: String, category: ExerciseCategory, met: Double, muscles: [Muscle],
         steps: String = "", cautions: String = "", usesDistance: Bool = false) {
        self.name = name
        self.categoryRaw = category.rawValue
        self.met = met
        self.musclesRaw = muscles.map(\.rawValue)
        self.steps = steps
        self.cautions = cautions
        self.usesDistance = usesDistance
        self.createdAt = .now
    }

    var category: ExerciseCategory {
        get { ExerciseCategory(rawValue: categoryRaw) ?? .strength }
        set { categoryRaw = newValue.rawValue }
    }
    var variants: [String] {
        get { variantsRaw }
        set { variantsRaw = Self.cleaned(newValue) }
    }
    var aliases: [String] {
        get { aliasesRaw }
        set { aliasesRaw = Self.cleaned(newValue) }
    }
    /// 去掉空白和重复，保留顺序
    static func cleaned(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    var bodyPart: BodyPart {
        get { BodyPart.from(bodyPartRaw) }
        set { bodyPartRaw = newValue.rawValue }
    }
    var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .none }
        set { equipmentRaw = newValue.rawValue }
    }
    var recordType: RecordType {
        get { RecordType(rawValue: recordTypeRaw) ?? .weightReps }
        set { recordTypeRaw = newValue.rawValue }
    }
    var muscles: [Muscle] {
        get { musclesRaw.compactMap(Muscle.init(rawValue:)) }
        set { musclesRaw = newValue.map(\.rawValue) }
    }

    var asExercise: Exercise {
        let hk: HKWorkoutActivityType
        switch category {
        case .cardio: hk = .mixedCardio
        case .strength: hk = .traditionalStrengthTraining
        case .flexibility: hk = bodyPart == .warmup ? .preparationAndRecovery : .flexibility
        case .ball, .daily: hk = .other
        }
        return Exercise(name: name, category: category, met: met, healthType: hk,
                        usesDistance: recordType == .distanceTime, bodyPart: bodyPart, equipment: equipment,
                        recordType: recordType, custom: self)
    }
}
