import Foundation
import Observation

/// 重量单位。用户输入的重量原样保存「数值 + 单位」（WeightAmount），另存一份精确换算的公斤用于计算、排序；
/// 显示单位与输入单位相同时直接显示输入的数值（不经换算，切换单位再切回来仍是原数），不同时按精确系数换算后取整显示。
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
    /// 国际磅定义：1 lb = 0.45359237 kg（精确值）。两个方向都由它推导，不用近似的 2.20462262
    static let kgPerLb = 0.45359237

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

    func fromKg(_ kg: Double) -> Double { self == .kg ? kg : kg / Self.kgPerLb }
    func toKg(_ v: Double) -> Double { self == .kg ? v : v * Self.kgPerLb }

    /// 表冠微调步长：0.5 公斤 / 1 磅
    var fineStep: Double { self == .kg ? 0.5 : 1 }

    /// 加减按钮的步长：按器械分组、按当前重量动态取（见 WeightStep），可在设置里按器械改成固定值
    func coarseStep(group: WeightEquipmentGroup?, weightKg: Double, custom: Double? = nil) -> Double {
        WeightStep.step(group: group, unit: self, display: fromKg(weightKg), custom: custom ?? WeightStep.custom(group, self))
    }

    /// 输入范围
    func range(kg: ClosedRange<Double>) -> ClosedRange<Double> { fromKg(kg.lowerBound)...fromKg(kg.upperBound) }

    /// 数值文字。entry 为用户输入的原值：单位相同就原样显示（保留输入的精度）；
    /// 否则（或旧数据没有原值）按精确系数换算，取到 0.1 去掉多余的 0
    func number(_ kg: Double, entry: WeightAmount? = nil) -> String {
        if let e = entry, e.unit == self, e.matches(kg) { return Self.trimmed(e.value) }
        let r = (fromKg(kg) * 10).rounded() / 10
        return r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// "60 kg" / "132.3 lb"
    func text(_ kg: Double, entry: WeightAmount? = nil, space: Bool = true) -> String {
        number(kg, entry: entry) + (space ? " " : "") + symbol
    }

    /// 输入框 / 加减用的数值：单位相同用原值；否则换算后取到 0.01（避免换算误差显示成 40.0002）
    func value(_ kg: Double, entry: WeightAmount?) -> Double {
        if let e = entry, e.unit == self, e.matches(kg) { return e.value }
        return (fromKg(kg) * 100).rounded() / 100
    }

    /// 按这个单位取整好的重量（如按步长排出来的 102.5 kg / 225 lb）当作原值：换算后保留 6 位小数
    func snapped(_ kg: Double) -> WeightAmount? {
        let v = (fromKg(kg) * 1_000_000).rounded() / 1_000_000
        let a = amount(v)
        return a.matches(kg) ? a : nil
    }

    /// 按这个单位输入的数值
    func amount(_ v: Double) -> WeightAmount { WeightAmount(value: v, unit: self) }

    /// 输入的数值换成公斤：精确换算，不再取整（原值另存在 WeightAmount 里）
    func kgFromInput(_ v: Double) -> Double { toKg(v) }

    /// 去掉多余的 0，最多 3 位小数："45" / "22.5" / "61.25"
    static func trimmed(_ v: Double) -> String {
        let r = (v * 1000).rounded() / 1000
        if r.truncatingRemainder(dividingBy: 1) == 0 { return String(Int(r)) }
        var s = String(format: "%.3f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }
}

/// 用户输入的重量：数值 + 单位，原样保存。公斤由它精确换算（1 lb = 0.45359237 kg），不取整
struct WeightAmount: Codable, Hashable, Sendable {
    var value: Double
    var unit: WeightUnit

    init(value: Double, unit: WeightUnit) { self.value = value; self.unit = unit }

    var kg: Double { unit.toKg(value) }

    /// 这份原值是否还对应 kg（公斤被别的代码单独改过时原值作废，按公斤换算显示）
    func matches(_ kg: Double) -> Bool { abs(self.kg - kg) <= 1e-9 * max(1, abs(kg)) }

    /// 只在与 kg 对应时保留原值
    static func valid(_ e: WeightAmount?, for kg: Double) -> WeightAmount? { e.flatMap { $0.matches(kg) ? $0 : nil } }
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


/// 加减按钮的步长：哑铃、杠铃、器械等分开，默认按当前重量动态取（轻的档位细、重的档位粗）
enum WeightStep {
    /// 设置里可选的固定步长；0 = 自动
    static let options: [Double] = [0, 0.5, 1, 1.25, 2, 2.5, 4, 5, 10]

    static func key(_ g: WeightEquipmentGroup?, _ u: WeightUnit) -> String { "weight_step_\(g?.rawValue ?? "other")_\(u.rawValue)" }

    /// 用户设的固定步长（nil = 自动）
    static func custom(_ g: WeightEquipmentGroup?, _ u: WeightUnit, _ d: UserDefaults = .standard) -> Double? {
        let v = d.double(forKey: key(g, u))
        return v > 0 ? v : nil
    }

    static func setCustom(_ v: Double?, _ g: WeightEquipmentGroup?, _ u: WeightUnit, _ d: UserDefaults = .standard) {
        if let v, v > 0 { d.set(v, forKey: key(g, u)) } else { d.removeObject(forKey: key(g, u)) }
    }

    /// 自动步长（display 为按 unit 显示的当前重量）
    static func auto(group: WeightEquipmentGroup?, unit: WeightUnit, display w: Double) -> Double {
        let kg = unit == .kg
        switch group {
        case .dumbbell:   return kg ? (w < 10 ? 1 : 2.5) : (w < 15 ? 2.5 : 5)
        case .kettlebell: return kg ? (w < 16 ? 2 : 4) : (w < 35 ? 5 : 10)
        case .machine:    return kg ? (w < 20 ? 2.5 : 5) : (w < 50 ? 5 : 10)
        case .barbell, .cable, .none: return kg ? 2.5 : 5
        }
    }

    static func step(group: WeightEquipmentGroup?, unit: WeightUnit, display: Double, custom: Double?) -> Double {
        if let custom, custom > 0 { return custom }
        return auto(group: group, unit: unit, display: display)
    }

    /// 自动规则的文字说明（设置页用）
    static func autoText(_ g: WeightEquipmentGroup?, _ u: WeightUnit) -> String {
        let s = u.symbol
        switch g {
        case .dumbbell:   return u == .kg ? "10 \(s) 以下 1，以上 2.5" : "15 \(s) 以下 2.5，以上 5"
        case .kettlebell: return u == .kg ? "16 \(s) 以下 2，以上 4" : "35 \(s) 以下 5，以上 10"
        case .machine:    return u == .kg ? "20 \(s) 以下 2.5，以上 5" : "50 \(s) 以下 5，以上 10"
        case .barbell, .cable, .none: return u == .kg ? "2.5" : "5"
        }
    }
}
