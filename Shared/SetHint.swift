import Foundation

// 训练中每组的「灰色参考值」与「用户真的填了哪些」。
// - hint：计划里这一组的值 → 没有就用上次同一组的成绩；界面灰色显示，不填就按它记录
// - filled：用户亲手输入过的字段。填了 0 也算填了（和「空着」区分）
// 旧数据 / 旧版手表没有这两个键（nil）：按旧规则，非 0 的值视为已填

/// 一组的参考值（每项 nil = 没有参考）
struct SetHint: Codable, Hashable, Sendable {
    var weight: Double? = nil
    var weightEntry: WeightAmount? = nil
    var reps: Int? = nil
    var seconds: Double? = nil
    var distanceKm: Double? = nil

    var isEmpty: Bool { weight == nil && reps == nil && seconds == nil && distanceKm == nil }
}

/// 用户亲手填过的字段
struct SetFields: OptionSet, Codable, Hashable, Sendable {
    let rawValue: Int
    init(rawValue: Int) { self.rawValue = rawValue }

    static let weight = SetFields(rawValue: 1 << 0)
    static let reps = SetFields(rawValue: 1 << 1)
    static let seconds = SetFields(rawValue: 1 << 2)
    static let distance = SetFields(rawValue: 1 << 3)
    static let all: SetFields = [.weight, .reps, .seconds, .distance]
}

/// 一组里与参考值相关的数值（WorkoutSet 与 WatchSetDTO 共用的规则）
protocol HintedSet {
    var weight: Double { get set }
    var weightEntry: WeightAmount? { get set }
    var reps: Int { get set }
    var seconds: Double { get set }
    var distanceKm: Double { get set }
    var hint: SetHint? { get set }
    var filled: SetFields? { get set }
}

extension HintedSet {
    /// 这个字段算不算用户填过：有 filled 记录按记录；旧数据按「非 0 即填过」
    func isFilled(_ f: SetFields) -> Bool {
        if let filled { return filled.contains(f) }
        switch f {
        case .weight: return weight != 0
        case .reps: return reps != 0
        case .seconds: return seconds != 0
        case .distance: return distanceKm != 0
        default: return false
        }
    }

    /// 用户输入后调用：记下这个字段已填（填 0 也算）
    mutating func markFilled(_ f: SetFields) {
        var cur = filled ?? legacyFilled
        cur.insert(f)
        filled = cur
    }

    /// 旧数据换算成 filled（非 0 视为已填）
    var legacyFilled: SetFields {
        var s: SetFields = []
        if weight != 0 { s.insert(.weight) }
        if reps != 0 { s.insert(.reps) }
        if seconds != 0 { s.insert(.seconds) }
        if distanceKm != 0 { s.insert(.distance) }
        return s
    }

    /// 完成这一组时：没填的字段用参考值补上（填过的，包括填 0，保持不变）。返回是否用到了参考值
    @discardableResult
    mutating func adoptHint() -> Bool {
        guard let h = hint else { return false }
        var used = false
        if !isFilled(.weight), let w = h.weight { weight = w; weightEntry = h.weightEntry; used = true }
        if !isFilled(.reps), let r = h.reps { reps = r; used = true }
        if !isFilled(.seconds), let s = h.seconds { seconds = s; used = true }
        if !isFilled(.distance), let d = h.distanceKm { distanceKm = d; used = true }
        return used
    }
}
