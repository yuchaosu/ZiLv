import Foundation

/// 食物数量单位：度量衡（克、毫升、盎司、液量盎司、磅、千克）和计数量词（份、颗、个、杯、碗、勺、片、盒…以及用户自定义的量词）。
/// 数据里存的单位名保持原样（"g"、Ingredient.ml、"fl oz"…），这里只负责判定、步进和显示。
enum FoodMeasure: String, CaseIterable {
    case gram, milliliter, ounce, fluidOunce, pound, kilogram

    /// 识别单位名（存储用的英文简写，也认中文名）；不是度量衡（计数量词、自定义量词）返回 nil
    init?(unit: String) {
        switch unit.trimmingCharacters(in: .whitespaces).lowercased() {
        case "g", "克": self = .gram
        case "ml", "毫升": self = .milliliter
        case "oz", "盎司": self = .ounce
        case "fl oz", "floz", "fl. oz", "液量盎司", "美制液量盎司": self = .fluidOunce
        case "lb", "lbs", "磅": self = .pound
        case "kg", "千克", "公斤": self = .kilogram
        default: return nil
        }
    }

    /// 紧跟数字后显示的中文名：「250 克」「8 液量盎司」
    var name: String {
        switch self {
        case .gram: return "克"
        case .milliliter: return "毫升"
        case .ounce: return "盎司"
        case .fluidOunce: return "液量盎司"
        case .pound: return "磅"
        case .kilogram: return "千克"
        }
    }
    /// 英文简写
    var symbol: String {
        switch self {
        case .gram: return "g"
        case .milliliter: return "mL"
        case .ounce: return "oz"
        case .fluidOunce: return "fl oz"
        case .pound: return "lb"
        case .kilogram: return "kg"
        }
    }
    /// 选单位、设置、标题用：「克（g）」
    var title: String { "\(name)（\(symbol)）" }

    // MARK: 显示

    /// 是不是度量衡
    static func isMeasure(_ unit: String) -> Bool { FoodMeasure(unit: unit) != nil }
    /// 紧跟数字后的单位名：度量衡换成中文，计数量词原样
    static func name(_ unit: String) -> String { FoodMeasure(unit: unit)?.name ?? unit }
    /// 菜单 / 设置里的单位名：度量衡「克（g）」，计数量词原样
    static func title(_ unit: String) -> String { FoodMeasure(unit: unit)?.title ?? unit }
    /// 「250 克」「1.5 个」
    static func text(_ amount: Double, _ unit: String) -> String { "\(amount.cleanString) \(name(unit))" }
    /// 克数文字：「250 克」（取整）
    static func grams(_ g: Double) -> String { "\(Int(g.rounded())) 克" }

    // MARK: 加减

    /// 计数量词按整份加：先对齐到整数（1.3 → 2，2 → 3，0.5 → 1）
    static func countUp(_ v: Double) -> Double {
        guard v.isFinite, v >= 0 else { return 1 }
        return (v + 1e-9).rounded(.down) + 1
    }
    /// 计数量词按整份减：先对齐到整数（1.3 → 1，3 → 2），最少到 minimum（默认 1）；
    /// 已经不大于下限的（例如手动输入的 0.5）不变——小于 1 或小数只能手动输入
    static func countDown(_ v: Double, minimum: Double = 1) -> Double {
        guard v.isFinite, v > minimum + 1e-9 else { return v.isFinite ? v : minimum }
        return max(minimum, (v - 1e-9).rounded(.up) - 1)
    }
}
