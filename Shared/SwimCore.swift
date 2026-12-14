import Foundation

// 游泳：严格按「健康」/「体能训练」的做法——泳池游泳由手表按泳池长度和加速度计计算距离、趟数、划水次数和泳姿；
// 开放水域用 GPS 记录距离和轨迹。这里只放不依赖 HealthKit 的纯计算和设置（便于在 iOS 单元测试里验证），
// 不另外发明算法：距离、趟数、泳姿都取 HealthKit 给的数据，这里只做单位换算、配速和 SWOLF（每趟秒数 + 每趟划水次数）。

/// 泳池长度单位
enum PoolUnit: String, Codable, CaseIterable, Sendable, Identifiable {
    case meter, yard
    var id: String { rawValue }
    var symbol: String { self == .meter ? "米" : "码" }
    /// 1 码 = 0.9144 米
    var meters: Double { self == .meter ? 1 : 0.9144 }
}

/// 泳池长度设置（开始前填，记住上次的值）
struct PoolLength: Codable, Equatable, Sendable {
    var value: Double
    var unit: PoolUnit

    /// 手表「体能训练」允许的范围大致是 10–100（米或码）；超出视为输错
    static let range: ClosedRange<Double> = 10...100
    static let common: [PoolLength] = [PoolLength(value: 25, unit: .meter), PoolLength(value: 50, unit: .meter),
                                       PoolLength(value: 25, unit: .yard)]
    static let key = "swimPoolLength"

    var isValid: Bool { Self.range.contains(value) }
    var meters: Double { value * unit.meters }
    var text: String { (value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value)) + " " + unit.symbol }

    /// 上次的泳池长度（没有 / 无效 = 25 米）
    static func last(_ d: UserDefaults = .standard) -> PoolLength {
        guard let data = d.data(forKey: key), let p = try? JSONDecoder().decode(PoolLength.self, from: data), p.isValid else {
            return PoolLength(value: 25, unit: .meter)
        }
        return p
    }

    static func remember(_ p: PoolLength, _ d: UserDefaults = .standard) {
        guard p.isValid, let data = try? JSONEncoder().encode(p) else { return }
        d.set(data, forKey: key)
    }
}

/// 泳姿（HKSwimmingStrokeStyle 原始值；值与 HealthKit 一致）
enum SwimStroke: Int, CaseIterable, Sendable {
    case unknown = 0, mixed = 1, freestyle = 2, backstroke = 3, breaststroke = 4, butterfly = 5, kickboard = 6

    var title: String {
        switch self {
        case .unknown: return "未识别"
        case .mixed: return "混合泳"
        case .freestyle: return "自由泳"
        case .backstroke: return "仰泳"
        case .breaststroke: return "蛙泳"
        case .butterfly: return "蝶泳"
        case .kickboard: return "打腿板"
        }
    }
}

/// 一次游泳的汇总（手表从 HealthKit 读出的数据）
struct SwimSummary: Codable, Equatable, Sendable {
    /// 泳池 / 开放水域
    var pool: Bool
    /// 泳池长度（开放水域 = nil）
    var poolLength: PoolLength?
    /// 距离（米，HealthKit distanceSwimming；没有 = nil）
    var distanceM: Double?
    /// 趟数（HealthKit 的 lap 事件数；开放水域没有 = nil）
    var laps: Int?
    /// 划水次数（HealthKit swimmingStrokeCount；没有 = nil）
    var strokes: Double?
    /// 各泳姿的趟数（SwimStroke.rawValue → 趟数，按 lap 事件的 HKMetadataKeySwimmingStrokeStyle）
    var strokeLaps: [Int: Int] = [:]
    /// 游泳用时（秒，不含暂停）
    var seconds: Double

    /// 配速：每 100 米（或 100 码）多少秒（没有距离 = nil）
    var pacePer100: Double? {
        guard let d = distanceM, d > 0, seconds > 0 else { return nil }
        let unitMeters = poolLength?.unit.meters ?? 1
        return seconds / (d / unitMeters / 100)
    }

    /// SWOLF：平均每趟用时（秒）+ 平均每趟划水次数（只有泳池、趟数和划水都有时）
    var swolf: Double? {
        guard pool, let n = laps, n > 0, let s = strokes, s > 0, seconds > 0 else { return nil }
        return (seconds / Double(n) + s / Double(n)).rounded()
    }

    /// 各泳姿文字：「自由泳 12 趟，蛙泳 4 趟」
    var strokeText: String? {
        let parts = SwimStroke.allCases.compactMap { st -> String? in
            guard let n = strokeLaps[st.rawValue], n > 0 else { return nil }
            return "\(st.title) \(n) 趟"
        }
        return parts.isEmpty ? nil : parts.joined(separator: "，")
    }

    /// 配速文字：「2:05 /100 米」
    var paceText: String? {
        guard let p = pacePer100 else { return nil }
        let s = Int(p.rounded())
        return String(format: "%d:%02d /100 %@", s / 60, s % 60, poolLength?.unit.symbol ?? "米")
    }

    /// 写进运动记录备注的几行
    var noteLines: [String] {
        var lines: [String] = []
        lines.append(pool ? "泳池游泳" + (poolLength.map { "（泳池 \($0.text)）" } ?? "") : "开放水域游泳")
        if let n = laps { lines.append("趟数 \(n)") }
        if let s = strokes { lines.append("划水 \(Int(s)) 次") }
        if let t = strokeText { lines.append("泳姿：\(t)") }
        if let p = paceText { lines.append("平均配速 \(p)") }
        if let w = swolf { lines.append("平均 SWOLF \(Int(w))") }
        return lines
    }
}
