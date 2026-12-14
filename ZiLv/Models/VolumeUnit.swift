import Foundation

/// 液体体积单位：数据一律按毫升（营养按克）保存，只在显示和输入时换算。默认公制毫升
enum VolumeUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case ml, flOz
    var id: String { rawValue }

    static let defaultsKey = "volume_unit"
    /// 1 美制液量盎司 = 29.5735 毫升
    static let mlPerFlOz = 29.5735

    static var current: VolumeUnit {
        VolumeUnit(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .ml
    }

    /// 选单位、设置里用：「毫升（mL）」「液量盎司（fl oz）」
    var title: String { measure.title }
    /// 紧跟数字后的中文名：毫升 / 液量盎司
    var name: String { measure.name }
    var measure: FoodMeasure { self == .ml ? .milliliter : .fluidOunce }
    /// 同时也是 Ingredient.unit 里的单位名
    var symbol: String { self == .ml ? Ingredient.ml : "fl oz" }

    func fromML(_ ml: Double) -> Double { self == .ml ? ml : ml / Self.mlPerFlOz }
    func toML(_ v: Double) -> Double { self == .ml ? v : v * Self.mlPerFlOz }

    /// 数值文字：毫升取整，液量盎司保留到 0.1
    func number(_ ml: Double) -> String {
        let v = fromML(ml)
        if self == .ml { return String(Int(v.rounded())) }
        let r = (v * 10).rounded() / 10
        return r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// "250 毫升" / "8.5 液量盎司"
    func text(_ ml: Double) -> String { number(ml) + " " + name }

    /// 食物列表里比较热量的参考量：100 毫升 / 8 液量盎司（美国常见的一杯）
    var referenceML: Double { self == .ml ? 100 : 8 * Self.mlPerFlOz }
    var referenceText: String { self == .ml ? "100 毫升" : "8 液量盎司" }
}
