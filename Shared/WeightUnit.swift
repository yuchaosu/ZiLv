import Foundation
import Observation

/// 重量单位：数据一律按公斤保存，只在显示和输入时换算。
/// 体重和训练重量分开设置；训练重量还可以按器械、按动作单独设置（例如哑铃是磅、杠铃片是公斤）。
enum WeightUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case kg, lb
    var id: String { rawValue }

    /// 旧版本唯一的重量单位（只用于迁移）
    static let defaultsKey = "weight_unit"
    static let bodyKey = "weight_unit_body"
    static let trainingKey = "weight_unit_training"
    /// 按器械：键 = 前缀 + 器械分组原始值，值 = kg / lb；没有 = 跟随训练单位
    static let equipmentKeyPrefix = "weight_unit_equipment_"
    /// 按动作：[动作名: kg / lb]
    static let exerciseKey = "weight_unit_exercises"
    static let lbPerKg = 2.20462262

    // MARK: 设置

    /// 体重单位（体重、目标体重、体脂 / 体重图表、减重速度等）
    static var body: WeightUnit { WeightUnitPrefs.shared.read { stored(bodyKey) ?? stored(defaultsKey) ?? .kg } }
    /// 训练重量单位（所有动作的默认单位，以及混合多个动作的总容量）
    static var training: WeightUnit { WeightUnitPrefs.shared.read { stored(trainingKey) ?? stored(defaultsKey) ?? .kg } }

    static func setBody(_ u: WeightUnit) { WeightUnitPrefs.shared.write { UserDefaults.standard.set(u.rawValue, forKey: bodyKey) } }
    static func setTraining(_ u: WeightUnit) { WeightUnitPrefs.shared.write { UserDefaults.standard.set(u.rawValue, forKey: trainingKey) } }

    /// 某类器械单独设置的单位（nil = 跟随训练单位）
    static func equipmentOverride(_ g: WeightEquipmentGroup) -> WeightUnit? {
        WeightUnitPrefs.shared.read { stored(equipmentKeyPrefix + g.rawValue) }
    }
    static func setEquipmentOverride(_ u: WeightUnit?, for g: WeightEquipmentGroup) {
        WeightUnitPrefs.shared.write {
            if let u { UserDefaults.standard.set(u.rawValue, forKey: equipmentKeyPrefix + g.rawValue) }
            else { UserDefaults.standard.removeObject(forKey: equipmentKeyPrefix + g.rawValue) }
        }
    }

    /// 按动作单独设置的单位（动作名 → 单位）
    static var exerciseOverrides: [String: WeightUnit] {
        WeightUnitPrefs.shared.read {
            ((UserDefaults.standard.dictionary(forKey: exerciseKey) as? [String: String]) ?? [:]).compactMapValues(WeightUnit.init)
        }
    }
    static func exerciseOverride(_ name: String) -> WeightUnit? { exerciseOverrides[name] }
    static func setExerciseOverride(_ u: WeightUnit?, for name: String) {
        WeightUnitPrefs.shared.write {
            var d = (UserDefaults.standard.dictionary(forKey: exerciseKey) as? [String: String]) ?? [:]
            d[name] = u?.rawValue
            UserDefaults.standard.set(d, forKey: exerciseKey)
        }
    }

    /// 一个动作实际使用的单位：动作单独设置 → 器械设置 → 训练单位。equipment 为 iOS 端 Equipment 的原始值
    static func forExercise(name: String, equipment: String?) -> WeightUnit {
        resolve(exercise: exerciseOverride(name),
                equipment: WeightEquipmentGroup.of(equipment).flatMap(equipmentOverride),
                training: training)
    }

    /// 优先级（纯函数，便于测试）
    static func resolve(exercise: WeightUnit?, equipment: WeightUnit?, training: WeightUnit) -> WeightUnit {
        exercise ?? equipment ?? training
    }

    /// 首次启动新版本：体重 / 训练单位都取旧的「重量单位」，用户不改就和以前一样
    static func migrateIfNeeded(_ d: UserDefaults = .standard) {
        let old = d.string(forKey: defaultsKey).flatMap(WeightUnit.init) ?? .kg
        if d.string(forKey: bodyKey) == nil { d.set(old.rawValue, forKey: bodyKey) }
        if d.string(forKey: trainingKey) == nil { d.set(old.rawValue, forKey: trainingKey) }
    }

    private static func stored(_ key: String) -> WeightUnit? {
        UserDefaults.standard.string(forKey: key).flatMap(WeightUnit.init)
    }

    // MARK: 换算与显示

    var title: String { self == .kg ? "公斤（kg）" : "磅（lb）" }
    var symbol: String { rawValue }
    /// 切换到另一个单位
    var toggled: WeightUnit { self == .kg ? .lb : .kg }

    func fromKg(_ kg: Double) -> Double { self == .kg ? kg : kg * Self.lbPerKg }
    func toKg(_ v: Double) -> Double { self == .kg ? v : v / Self.lbPerKg }

    /// 表冠微调步长：0.5 公斤 / 1 磅
    var fineStep: Double { self == .kg ? 0.5 : 1 }

    /// 加减按钮的步长：公斤用计划里的步长（杠铃 2.5 / 哑铃 1）；磅的杠铃片和哑铃一般都是 5 磅一档
    func coarseStep(kgStep: Double) -> Double { self == .kg ? kgStep : (kgStep >= 1 ? 5 : 2.5) }

    /// 输入范围
    func range(kg: ClosedRange<Double>) -> ClosedRange<Double> { fromKg(kg.lowerBound)...fromKg(kg.upperBound) }

    /// 数值文字（去掉多余小数，磅保留到 0.1）
    func number(_ kg: Double) -> String {
        let v = fromKg(kg)
        let r = (v * 10).rounded() / 10
        return r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// "60 kg" / "132.3 lb"
    func text(_ kg: Double, space: Bool = true) -> String { number(kg) + (space ? " " : "") + symbol }

    /// 输入后换回公斤时，消除换算误差（例如 135 lb → 61.235 kg 保留 3 位小数）
    func kgFromInput(_ v: Double) -> Double { (toKg(v) * 1000).rounded() / 1000 }
}

/// 按器械设置重量单位的分组（原始值对应 iOS 端 Equipment；史密斯、悍马机归到器械）
enum WeightEquipmentGroup: String, CaseIterable, Identifiable, Sendable {
    case barbell, dumbbell, kettlebell, machine, cable
    var id: String { rawValue }

    var title: String {
        switch self {
        case .barbell: return "杠铃"
        case .dumbbell: return "哑铃"
        case .kettlebell: return "壶铃"
        case .machine: return "器械 · 史密斯 · 悍马"
        case .cable: return "绳索"
        }
    }

    /// 器械原始值 → 分组；自重、弹力带、其他等没有分组（附加重量跟随训练单位）
    static func of(_ equipment: String?) -> WeightEquipmentGroup? {
        switch equipment {
        case "barbell": return .barbell
        case "dumbbell": return .dumbbell
        case "kettlebell": return .kettlebell
        case "machine", "smith", "plateLoaded": return .machine
        case "cable": return .cable
        default: return nil
        }
    }
}

/// 单位设置变化时通知 SwiftUI 刷新（读设置时登记依赖，写设置时递增版本号）
@Observable
final class WeightUnitPrefs: @unchecked Sendable {
    static let shared = WeightUnitPrefs()
    private var revision = 0

    func read<T>(_ f: () -> T) -> T { _ = revision; return f() }
    func write(_ f: () -> Void) {
        f()
        if Thread.isMainThread { revision += 1 } else { DispatchQueue.main.async { self.revision += 1 } }
    }
}

extension Double {
    /// 按体重单位显示（只用于体重）："60 kg" / "132.3 lb"
    var bodyWeightText: String { WeightUnit.body.text(self) }
}
