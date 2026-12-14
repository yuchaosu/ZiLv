import Foundation

// 有氧运动「按项目区分」的配置：进行中主显示什么、距离从哪来、结束提交时可选填哪些项。
// 同时编译进 iOS App 和手表 App（纯逻辑，便于在 iOS 单元测试里验证）。

/// 距离从哪来
enum DistanceSource: String, Codable, Sendable, Equatable {
    /// 户外 GPS 轨迹
    case gps
    /// 手表估算（室内跑步 / 步行：加速度计 + 户外跑步自动校准的步幅）
    case estimated
    /// 用户结束时自己填的（例如跑步机上显示的里程）
    case manual
    /// 泳池游泳：手表按泳池长度和趟数计算（HealthKit distanceSwimming）
    case pool
    /// 从「健康」自动取的（同时段的体能训练，或这段时间的距离样本）
    case health

    var label: String? {
        switch self {
        case .gps: return nil
        case .estimated: return "估算"
        case .manual: return "手动填写"
        case .pool: return nil
        case .health: return "来自健康"
        }
    }
}

/// 进行中界面主显示的指标
enum CardioMetric: String, Sendable {
    case time, distance, pace, speed, heartRate, energy, ascent
    /// 游泳：趟数、每 100 米配速
    case laps, swimPace
}

/// 结束提交时可选填的项（输入框起始为空，不给建议值；不填 = 不记录，不是 0）
enum CardioField: String, CaseIterable, Codable, Sendable, Identifiable {
    case distance, resistance, incline, floors, count, laps
    var id: String { rawValue }

    /// 标题（不含单位）
    var title: String {
        switch self {
        case .distance: return "距离"
        case .resistance: return "阻力档位"
        case .incline: return "坡度"
        case .floors: return "层数"
        case .count: return "次数"
        case .laps: return "圈数"
        }
    }

    /// 输入时的单位
    var unit: String {
        switch self {
        case .distance: return "公里"
        case .resistance: return "档"
        case .incline: return "%"
        case .floors: return "层"
        case .count: return "次"
        case .laps: return "圈"
        }
    }

    /// 合理范围（超出视为输错，不记录）
    var range: ClosedRange<Double> {
        switch self {
        case .distance: return 0.01...300
        case .resistance: return 1...100
        case .incline: return 0...40
        case .floors: return 1...2000
        case .count: return 1...100_000
        case .laps: return 1...2000
        }
    }

    /// 解析用户输入：空 / 非数字 / 超出范围 → nil（不记录）。nil ≠ 0
    func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "，", with: ".")
            .replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty, let v = Double(t), v.isFinite, range.contains(v) else { return nil }
        return v
    }

    /// 记录到备注时的文字
    func text(_ v: Double) -> String {
        let n = v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: v < 10 ? "%.2f" : "%.1f", v)
        return "\(title) \(n) \(unit)"
    }
}

/// 一种有氧运动（动作库里的一个标准动作）和它的变体：室内 / 户外像力量训练的握法、站姿一样做成「变体」，
/// 例如「跑步 · 室内」「跑步 · 户外」「骑行 · 室内」。每个变体决定：HK 类型和 locationType、进行中主显示什么、
/// 距离从哪来、结束时可选填哪些项。户外变体开 GPS（轨迹 + 手表地图页），室内变体不开 GPS
struct CardioProfile: Identifiable, Sendable, Equatable {
    /// 距离怎么得到
    enum DistanceMode: Sendable, Equatable {
        /// 不自动记录（以计时为主，结束时可选填）
        case none
        /// 户外 GPS
        case gps
        /// 手表估算（室内跑步 / 快走：加速度计，户外跑步时自动校准步幅）
        case estimated
        /// 游泳：HealthKit distanceSwimming（泳池按泳池长度和趟数，开放水域按 GPS）
        case swim
    }

    /// 一个变体（只有一种做法的项目：name = nil）
    struct Variant: Sendable, Equatable, Identifiable {
        /// 变体名（动作库里的变体，如「室内」「户外」「越野」）；nil = 标准（只有一种做法）
        var name: String?
        /// 室内（HKWorkoutSessionLocationType.indoor，不开 GPS）/ 户外（.outdoor，GPS 轨迹 + 地图）
        var indoor: Bool
        var distance: DistanceMode
        /// 进行中主显示的指标（第一个最大）
        var primary: [CardioMetric]
        /// 结束时可选填的项
        var fields: [CardioField]
        var id: String { name ?? "-" }
    }

    /// HKWorkoutActivityType 原始值
    var activityRaw: UInt
    /// 动作库里的标准动作名（运动记录的名称，决定 MET）
    var name: String
    var symbol: String
    /// 第一个是默认变体（没选过时用）
    var variants: [Variant]

    var id: UInt { activityRaw }
    /// 有不止一个变体可选
    var hasVariants: Bool { variants.count > 1 }

    func variant(named v: String?) -> Variant? {
        variants.first { $0.name == v } ?? (v == nil ? variants.first : nil)
    }

    /// 显示名：「跑步 · 室内」；只有一种做法的就是动作名
    func displayName(_ v: Variant) -> String {
        guard let n = v.name else { return name }
        return name + " · " + n
    }
}

/// HKWorkoutActivityType 原始值（不依赖 HealthKit，便于 Shared 里使用；值与 HealthKit 一致）
enum CardioActivityRaw {
    static let running: UInt = 37
    static let walking: UInt = 52
    static let hiking: UInt = 24
    static let cycling: UInt = 13
    static let elliptical: UInt = 16
    static let rowing: UInt = 35
    static let stairClimbing: UInt = 44
    static let jumpRope: UInt = 64
    static let hiit: UInt = 63
    static let cardioDance: UInt = 77
    static let mixedCardio: UInt = 73
    static let swimming: UInt = 46
}

enum CardioProfiles {
    private static let timeFirst: [CardioMetric] = [.time, .heartRate, .energy]
    private typealias V = CardioProfile.Variant

    /// 项目 × 变体表（手表「有氧 / 户外」列表按这个顺序）
    static let all: [CardioProfile] = [
        CardioProfile(activityRaw: CardioActivityRaw.running, name: "跑步", symbol: "figure.run", variants: [
            V(name: "户外", indoor: false, distance: .gps, primary: [.distance, .pace, .time, .heartRate], fields: []),
            V(name: "室内", indoor: true, distance: .estimated, primary: [.time, .distance, .pace, .heartRate], fields: [.distance, .incline]),
            V(name: "越野", indoor: false, distance: .gps, primary: [.distance, .ascent, .time, .heartRate], fields: []),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.walking, name: "快走", symbol: "figure.walk", variants: [
            V(name: "户外", indoor: false, distance: .gps, primary: [.distance, .pace, .time, .heartRate], fields: []),
            V(name: "室内", indoor: true, distance: .estimated, primary: [.time, .distance, .pace, .heartRate], fields: [.distance, .incline]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.hiking, name: "徒步登山", symbol: "figure.hiking", variants: [
            V(name: nil, indoor: false, distance: .gps, primary: [.distance, .ascent, .time, .heartRate], fields: []),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.cycling, name: "骑行", symbol: "figure.outdoor.cycle", variants: [
            V(name: "户外", indoor: false, distance: .gps, primary: [.distance, .speed, .time, .heartRate], fields: []),
            V(name: "室内", indoor: true, distance: .none, primary: timeFirst, fields: [.distance, .resistance]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.swimming, name: "游泳", symbol: "figure.pool.swim", variants: [
            V(name: "泳池", indoor: true, distance: .swim, primary: [.distance, .laps, .time, .swimPace], fields: []),
            V(name: "开放水域", indoor: false, distance: .swim, primary: [.distance, .time, .swimPace, .heartRate], fields: []),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.elliptical, name: "椭圆机", symbol: "figure.elliptical", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: [.distance, .resistance]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.rowing, name: "划船机", symbol: "figure.rower", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: [.distance, .resistance]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.stairClimbing, name: "爬楼梯 / 楼梯机", symbol: "figure.stair.stepper", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: [.floors]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.jumpRope, name: "跳绳", symbol: "figure.jumprope", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: [.count]),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.hiit, name: "HIIT", symbol: "figure.highintensity.intervaltraining", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: []),
        ]),
        CardioProfile(activityRaw: CardioActivityRaw.cardioDance, name: "有氧操 / 跳操", symbol: "figure.dance", variants: [
            V(name: nil, indoor: true, distance: .none, primary: timeFirst, fields: []),
        ]),
    ]


    static func profile(activityRaw: UInt) -> CardioProfile? { all.first { $0.activityRaw == activityRaw } }
    static func profile(named name: String) -> CardioProfile? { all.first { $0.name == name } }

    /// 变体决定的场地：室内 = true，户外 = false，没有场地之分 = nil。
    /// 旧数据 / 别的叫法：「跑步机」「骑行台」「动感单车」算室内，「户外」「越野」算户外
    static func indoor(base: String, variant: String?) -> Bool? {
        if let variant, let p = profile(named: base), p.hasVariants, let v = p.variant(named: variant) { return v.indoor }
        switch variant {
        case "室内", "跑步机", "骑行台": return true
        case "户外", "越野": return false
        default: break
        }
        switch base {
        case "跑步机", "动感单车", "跑步机爬坡走": return true
        case "骑行（户外）": return false
        default: return nil
        }
    }

    /// 开始后还能换变体（室内 / 户外）的时间（秒）
    static let switchWindow = 60.0

    // MARK: 记住上次选的变体

    static func lastVariantKey(_ raw: UInt) -> String { "cardioLastVariant.\(raw)" }

    /// 上次选的变体（没选过 = 表里的第一个）
    static func lastVariant(of p: CardioProfile, defaults: UserDefaults = .standard) -> CardioProfile.Variant {
        p.variant(named: defaults.string(forKey: lastVariantKey(p.activityRaw))) ?? p.variants[0]
    }

    static func remember(_ v: CardioProfile.Variant, of p: CardioProfile, defaults: UserDefaults = .standard) {
        guard p.hasVariants, let n = v.name else { return }
        defaults.set(n, forKey: lastVariantKey(p.activityRaw))
    }
}

// MARK: - 计时目标（有氧整段的倒计时）

/// 有氧 / 户外记录的计时：正计时（target = nil）或倒计时。到点不自动结束：继续记超出的时间，等用户点完成或加时
enum CardioGoal {
    static func remaining(elapsed: Double, target: Double?) -> Double? { target.map { max(0, $0 - elapsed) } }
    static func overtime(elapsed: Double, target: Double?) -> Double { target.map { max(0, elapsed - $0) } ?? 0 }
    static func reached(elapsed: Double, target: Double?) -> Bool { target.map { elapsed >= $0 } ?? false }
    static func nearEnd(elapsed: Double, target: Double?, warn: Double) -> Bool {
        guard let t = target, warn > 0 else { return false }
        let r = t - elapsed
        return r > 0 && r <= warn
    }
    /// 加 / 减时间：最少 1 分钟
    static func adjusted(_ target: Double?, by s: Double) -> Double? { target.map { max(60, $0 + s) } }
    /// 显示：倒计时显示剩余，到点后「+超出」；正计时显示已用
    static func display(elapsed: Double, target: Double?) -> String {
        guard let t = target else { return SetTimerState.clock(elapsed) }
        return elapsed >= t ? "+" + SetTimerState.clock(elapsed - t) : SetTimerState.clock(t - elapsed)
    }
}

// MARK: - 距离

enum CardioDistance {
    /// 结束时最终的距离：用户填了以用户为准；没填用自动的（GPS / 估算）；都没有 = nil（不是 0）
    static func final(autoMeters: Double?, autoSource: DistanceSource?, manualKm: Double?) -> (meters: Double?, source: DistanceSource?) {
        if let m = manualKm, m > 0 { return (m * 1000, .manual) }
        if let a = autoMeters, a > 0 { return (a, autoSource) }
        return (nil, nil)
    }

    /// 自动距离的来源
    static func autoSource(indoor: Bool, mode: CardioProfile.DistanceMode) -> DistanceSource? {
        switch mode {
        case .none: return nil
        case .gps: return indoor ? .estimated : .gps
        case .estimated: return .estimated
        case .swim: return indoor ? .pool : .gps
        }
    }

    /// 选填项 → 备注里的一行（距离单独记，不进备注）
    static func extrasLine(_ extras: [String: Double]) -> String? {
        let parts = CardioField.allCases.filter { $0 != .distance }.compactMap { f in extras[f.rawValue].map(f.text) }
        return parts.isEmpty ? nil : parts.joined(separator: "，")
    }
}

/// 室内 / 户外显示名（按变体）：「跑步」+ 室内 →「跑步 · 室内」。
/// 已经带变体的、名称里自带场地的（动感单车、骑行（户外）、跑步机）和其他名称（训练标题）不变
enum LocationNaming {
    static let extraNames: Set<String> = ["慢跑", "散步", "步行"]

    static func displayName(_ name: String, variant: String? = nil, indoor: Bool?) -> String {
        if let variant, !variant.isEmpty { return name + " · " + variant }
        guard let indoor else { return name }
        let known = CardioProfiles.profile(named: name)?.hasVariants == true || extraNames.contains(name)
        guard known else { return name }
        return name + " · " + (indoor ? "室内" : "户外")
    }
}

// MARK: - 一组的计时（iPhone ↔ 手表同步）

/// 进行中的一组计时（正计时 / 倒计时）。用开始时间计算，两台设备显示同一个计时
struct SetTimerSync: Codable, Sendable, Equatable {
    var exercise: Int
    var set: Int
    /// 这组的 id（动作顺序变了也能找对；旧数据没有 = nil）
    var setID: UUID?
    var mode: SetTimerMode
    var target: Double
    var startedAt: Date?
    var accumulated: Double = 0

    init(exercise: Int, set: Int, setID: UUID?, state: SetTimerState) {
        self.exercise = exercise
        self.set = set
        self.setID = setID
        mode = state.mode
        target = state.target
        startedAt = state.startedAt
        accumulated = state.accumulated
    }

    var state: SetTimerState {
        SetTimerState(mode: mode, target: target, startedAt: startedAt, accumulated: accumulated)
    }

    /// 已经开始（正在走或暂停中）
    var started: Bool { startedAt != nil || accumulated > 0 }

    /// 是不是这组的计时
    func matches(exercise e: Int, set s: Int, setID id: UUID?) -> Bool {
        if let setID, let id { return setID == id }
        return exercise == e && set == s
    }
}

/// 计时同步的规则（手表、iPhone 共用，便于测试）
enum SetTimerRules {
    /// 计时对应的动作和组：优先按组 id 找（动作顺序变了也对），找不到再按下标
    static func locate(_ t: SetTimerSync, in exercises: [WatchFinishedExercise]) -> (Int, Int)? {
        if let id = t.setID {
            for (e, ex) in exercises.enumerated() {
                if let i = ex.sets.firstIndex(where: { $0.id == id }) { return (e, i) }
            }
            return nil   // 这组已经被删了：不要按下标记到别的组上
        }
        guard exercises.indices.contains(t.exercise), exercises[t.exercise].sets.indices.contains(t.set) else { return nil }
        return (t.exercise, t.set)
    }

}
