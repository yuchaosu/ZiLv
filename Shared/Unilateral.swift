import Foundation

// 单侧模式（左右分开记录），iPhone 与手表共用。
//
// 数据模型：一组仍是一条记录。原有的 weight / reps / seconds 表示「左侧」（双侧动作即整组），
// 单侧动作额外记录右侧：rightReps / rightSeconds（有值 = 这组是左右分开记录的），
// rightWeight 为 nil 表示右侧与左侧同重量。新字段都是可选值，旧数据、旧版本的手表 / iPhone
// 解码时缺这些键会得到 nil（= 普通双侧组），不会解码失败；旧版本收到新字段会直接忽略。

/// 左 / 右
enum BodySide: String, Codable, CaseIterable, Sendable {
    case left = "L", right = "R"
    var title: String { self == .left ? "左" : "右" }
    var other: BodySide { self == .left ? .right : .left }
}

/// 左右分开记录的一组（WorkoutSet 和 WatchSetDTO 都遵循）
protocol SidedSet {
    var weight: Double { get set }
    var reps: Int { get set }
    var seconds: Double { get set }
    var done: Bool { get set }
    var rir: Int? { get }
    var rightWeight: Double? { get set }
    var rightReps: Int? { get set }
    var rightSeconds: Double? { get set }
    var isWarmup: Bool { get }
}

extension SidedSet {
    /// 这组是否左右分开记录
    var isUnilateral: Bool { rightReps != nil || rightSeconds != nil }

    func weight(_ side: BodySide) -> Double { side == .left ? weight : (rightWeight ?? weight) }
    /// 右侧还没单独填时按左侧显示（默认两侧一样）
    func reps(_ side: BodySide) -> Int { side == .left ? reps : (rightReps ?? reps) }
    func seconds(_ side: BodySide) -> Double { side == .left ? seconds : (rightSeconds ?? seconds) }

    mutating func setWeight(_ v: Double, _ side: BodySide) {
        if side == .left { weight = v } else { rightWeight = abs(v - weight) < 0.001 ? nil : v }
    }
    mutating func setReps(_ v: Int, _ side: BodySide) {
        if side == .left { reps = v } else { rightReps = v }
    }
    mutating func setSeconds(_ v: Double, _ side: BodySide) {
        if side == .left { seconds = v } else { rightSeconds = v }
    }

    /// 单侧动作完成一组时确定右侧数据（没单独改过 = 与左侧相同）
    mutating func fillRightSide() {
        if rightReps == nil { rightReps = reps }
        if rightSeconds == nil { rightSeconds = seconds }
    }

    /// 取消单侧模式：清掉右侧数据
    mutating func clearRightSide() {
        rightReps = nil; rightSeconds = nil; rightWeight = nil
    }

    /// 每一侧的（重量, 次数）；双侧组只有一项
    var sidePairs: [(weight: Double, reps: Int)] {
        isUnilateral ? [(weight, reps), (weight(.right), rightReps ?? 0)] : [(weight, reps)]
    }

    /// 两侧合计次数
    var totalReps: Int { reps + (rightReps ?? 0) }
    /// 两侧合计时长（秒）
    var totalSeconds: Double { seconds + (rightSeconds ?? 0) }

    /// 容量（重量 × 次数），两侧都算；热身组和未完成的组不计
    var sidedVolume: Double {
        guard done, !isWarmup else { return 0 }
        return sidePairs.reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    /// 较弱一侧的次数（用于力量增长建议：以弱侧为准，避免强侧带着加重）
    var weakerSideReps: Int { isUnilateral ? min(reps, rightReps ?? reps) : reps }

    /// 简短描述：60kg×8；单侧 20kg×左8/右7，两侧重量不同时 左20kg×8 右18kg×8
    func sidedSummary(weightReps: Bool, timed: Bool, weightText: (Double) -> String,
                      durationText: (Double) -> String) -> String? {
        guard isUnilateral else { return nil }
        if timed { return "左\(durationText(seconds)) 右\(durationText(seconds(.right)))" }
        let r = rightReps ?? 0
        guard weightReps else { return "左\(reps)/右\(r)次" }
        if rightWeight == nil { return "\(weightText(weight))×左\(reps)/右\(r)" }
        return "左\(weightText(weight))×\(reps) 右\(weightText(weight(.right)))×\(r)"
    }
}

/// 左右差距（单侧动作的不平衡）
struct SideBalance: Equatable {
    /// 两侧合计：次数（或秒数，计时动作）
    var left: Double
    var right: Double
    /// 两侧重量不同时按容量（重量 × 次数）比较
    var byVolume: Bool
    var timed: Bool

    /// 从完成的正式组（不含热身）统计；没有单侧组返回 nil
    static func of<S: SidedSet>(_ sets: [S], timed: Bool = false) -> SideBalance? {
        let list = sets.filter { $0.done && !$0.isWarmup && $0.isUnilateral }
        guard !list.isEmpty else { return nil }
        if timed {
            return SideBalance(left: list.reduce(0) { $0 + $1.seconds }, right: list.reduce(0) { $0 + $1.seconds(.right) },
                               byVolume: false, timed: true)
        }
        let byVolume = list.contains { $0.rightWeight != nil }
        if byVolume {
            return SideBalance(left: list.reduce(0) { $0 + $1.weight * Double($1.reps) },
                               right: list.reduce(0) { $0 + $1.weight(.right) * Double($1.reps(.right)) },
                               byVolume: true, timed: false)
        }
        return SideBalance(left: Double(list.reduce(0) { $0 + $1.reps }), right: Double(list.reduce(0) { $0 + $1.reps(.right) }),
                           byVolume: false, timed: false)
    }

    /// 弱的一侧；差距很小（次数相同 / 容量差 < 5% / 时长差 < 2 秒）视为均衡
    var weaker: BodySide? {
        let diff = left - right
        if byVolume {
            guard max(left, right) > 0, abs(diff) / max(left, right) >= 0.05 else { return nil }
        } else if timed {
            guard abs(diff) >= 2 else { return nil }
        } else {
            guard abs(diff) >= 1 else { return nil }
        }
        return diff > 0 ? .right : .left
    }

    /// 如「右侧少 2 次」「左侧容量少 12%」「两侧均衡」
    var text: String {
        guard let w = weaker else { return "两侧均衡" }
        let diff = abs(left - right)
        if byVolume {
            let pct = Int((diff / max(left, right) * 100).rounded())
            return "\(w.title)侧容量少 \(pct)%"
        }
        if timed { return "\(w.title)侧少 \(Int(diff.rounded())) 秒" }
        return "\(w.title)侧少 \(Int(diff.rounded())) 次"
    }
}

/// 名字里带这些字的动作默认按单侧记录（自建动作也适用）
enum UnilateralNames {
    static let keywords = ["单边", "单臂", "单手", "单腿", "单侧"]
    static func matches(_ name: String) -> Bool { keywords.contains { name.contains($0) } }
}

extension WatchSetDTO: SidedSet {
    var isWarmup: Bool { kind == .warmup }
}

extension WatchFinishedExercise {
    /// 是否左右分开记录：手表 / iPhone 明确标了就按标记，否则看计划，再看已有的组
    func isUnilateral(plan: WatchPlanExercise?) -> Bool {
        unilateral ?? plan?.unilateral ?? sets.contains(where: \.isUnilateral)
    }

    /// 单侧动作完成一组时补上右侧（没单独改 = 与左侧相同），并标记动作为单侧
    mutating func finalizeSides(set i: Int, plan: WatchPlanExercise?) {
        guard sets.indices.contains(i), isUnilateral(plan: plan) else { return }
        unilateral = true
        sets[i].fillRightSide()
    }

    /// 左右差距
    var sideBalance: SideBalance? { SideBalance.of(sets, timed: recordType == .time) }
}
