import Foundation

// 左右怎么记录（四种方式，每个动作一种），iPhone 与手表共用。
//
// - 双侧（一个负重）：杠铃卧推、器械推胸。一组一个重量、一个次数。
// - 双手各一个：哑铃推肩、哑铃卧推。重量按「每手」记，次数一个；可展开左右手不同重量（rightWeight）。容量 = 每手 × 2 × 次数。
// - 交替：交替哑铃弯举、交替箭步蹲。一组里左右交替，记「每边次数」（rightReps），默认两手同重量。容量 = 两侧相加。
// - 逐边：绳索侧平举、单臂划船、保加利亚分腿蹲。先做完左侧再做右侧：左右是一组里的两个小组，
//   各有重量 / 次数（右侧默认同左侧）。左侧完成（leftDone）后有一个短的「换边」计时，两侧都做完才开始组间休息。
//
// 旧数据只有「单侧模式」开关（unilateralRaw）：打开 / 组里有右侧数据 = 逐边（显示不变），否则 = 双侧。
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

/// 左右怎么记录（每个动作一种；原始值保存在训练、计划、动作组和手表数据里，不能改）
enum SideMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 双侧（一个负重）
    case bilateral = "both"
    /// 双手各一个（重量按每手）
    case dual
    /// 交替（一组里左右交替，记每边次数）
    case alternating = "alt"
    /// 逐边（先左后右，两侧各一小组）
    case sideBySide = "side"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bilateral: return "双侧（一个负重）"
        case .dual: return "双手各一个"
        case .alternating: return "交替"
        case .sideBySide: return "逐边"
        }
    }
    var shortTitle: String {
        switch self {
        case .bilateral: return "双侧"
        case .dual: return "双手各一个"
        case .alternating: return "交替"
        case .sideBySide: return "逐边"
        }
    }
    /// 说明（菜单 / 设置里）
    var detail: String {
        switch self {
        case .bilateral: return "杠铃、器械：一个重量、一个次数"
        case .dual: return "哑铃推肩、哑铃卧推：重量按每手记，容量 = 每手 × 2 × 次数"
        case .alternating: return "交替弯举、交替箭步蹲：一组里左右交替，记每边次数"
        case .sideBySide: return "单臂划船、分腿蹲：先做完左侧再做右侧，中间短暂换边"
        }
    }
    var symbol: String {
        switch self {
        case .bilateral: return "figure.strengthtraining.traditional"
        case .dual: return "dumbbell"
        case .alternating: return "arrow.left.arrow.right"
        case .sideBySide: return "rectangle.split.2x1"
        }
    }
    /// 每组分左右记录次数（交替、逐边）
    var recordsSides: Bool { self == .alternating || self == .sideBySide }
    /// 重量按每手显示（双手各一个、交替）
    var perHand: Bool { self == .dual || self == .alternating }
    /// 次数按每边显示（交替、逐边）
    var perSide: Bool { recordsSides }

    /// 旧版的「单侧模式」开关：开 = 逐边，关 = 双侧，没设 = nil
    static func legacy(_ unilateral: Bool?) -> SideMode? { unilateral.map { $0 ? .sideBySide : .bilateral } }
    /// 写给旧版本看的「单侧模式」开关（逐边 / 交替 = 开；其余不写）
    var legacyUnilateral: Bool? { recordsSides ? true : nil }

    /// 按名字、变体、器械推断默认方式（动作库、自建动作共用）：
    /// 名字 / 变体带「交替」→ 交替；带「单臂 / 单腿 / 单侧…」→ 逐边；哑铃（和成对的壶铃）双侧动作 → 双手各一个；其余 → 双侧
    /// - equipment：iOS 端 Equipment 原始值；variant 的「哑铃」也算哑铃
    static func infer(name: String, variant: String? = nil, equipment: String?, listedUnilateral: Bool = false) -> SideMode {
        let full = name + (variant ?? "")
        if full.contains("交替") || full.contains("轮换") || AlternatingNames.names.contains(name) && variant == nil { return .alternating }
        if listedUnilateral || UnilateralNames.matches(full) { return .sideBySide }
        if SingleImplementNames.matches(full) { return .bilateral }
        let dumbbell = equipment == "dumbbell" || (variant?.contains("哑铃") ?? false)
        let kettlebellPair = (equipment == "kettlebell" || (variant?.contains("壶铃") ?? false)) && full.contains("双")
        if (dumbbell && !(variant?.contains("杠铃") ?? false)) || kettlebellPair { return .dual }
        return .bilateral
    }
}

/// 默认按「交替」记录的内置动作（名字不带「交替」的）
enum AlternatingNames {
    static let names: Set<String> = ["箭步走", "弓步蹲", "俯卧撑划船"]
}

/// 一个哑铃 / 壶铃双手握的动作（高脚杯深蹲、仰卧上拉…）：虽然是哑铃，按「双侧（一个负重）」
enum SingleImplementNames {
    static let keywords = ["高脚杯", "上拉", "三头臂屈伸", "相扑", "环抱", "摇摆", "转体", "风车", "绕头"]
    static func matches(_ name: String) -> Bool { keywords.contains { name.contains($0) } }
}

/// 左右分开记录的一组（WorkoutSet 和 WatchSetDTO 都遵循）
protocol SidedSet {
    var weight: Double { get set }
    var reps: Int { get set }
    var seconds: Double { get set }
    var done: Bool { get set }
    var rir: Int? { get }
    var rightWeight: Double? { get set }
    /// 用户输入的原值（数值 + 单位）；旧数据没有 = nil，按公斤换算显示
    var weightEntry: WeightAmount? { get set }
    var rightWeightEntry: WeightAmount? { get set }
    var rightReps: Int? { get set }
    var rightSeconds: Double? { get set }
    var isWarmup: Bool { get }
    /// 逐边：左侧已做完（右侧还没）。旧数据没有 = nil
    var leftDone: Bool? { get set }
}

extension SidedSet {
    /// 这组是否左右分开记录（有右侧次数 / 时长）
    var isUnilateral: Bool { rightReps != nil || rightSeconds != nil }
    /// 这组两侧有不同的数据（分开记录，或双手各一个展开了左右手不同重量）
    var hasSides: Bool { isUnilateral || rightWeight != nil }
    /// 逐边：左侧做完、右侧还没做
    var isLeftDoneOnly: Bool { !done && leftDone == true }

    func weight(_ side: BodySide) -> Double { side == .left ? weight : (rightWeight ?? weight) }
    /// 右侧还没单独填时按左侧显示（默认两侧一样）
    func reps(_ side: BodySide) -> Int { side == .left ? reps : (rightReps ?? reps) }
    func seconds(_ side: BodySide) -> Double { side == .left ? seconds : (rightSeconds ?? seconds) }

    /// 这一侧的输入原值（右侧没单独填 = 与左侧相同）；与公斤对不上（被单独改过）时为 nil
    func weightEntry(_ side: BodySide) -> WeightAmount? {
        let e = side == .left || rightWeight == nil ? weightEntry : rightWeightEntry
        return WeightAmount.valid(e, for: weight(side))
    }
    /// 按 unit 显示的数值：输入单位相同用原值，否则精确换算
    func displayWeight(_ side: BodySide = .left, in unit: WeightUnit) -> Double { unit.value(weight(side), entry: weightEntry(side)) }
    /// "60 kg" / "45 lb"
    func weightText(_ side: BodySide = .left, in unit: WeightUnit, space: Bool = true) -> String {
        unit.text(weight(side), entry: weightEntry(side), space: space)
    }

    /// 按公斤设置（没有输入原值，如按历史推算的重量）
    mutating func setWeight(_ v: Double, _ side: BodySide) { setWeight(kg: v, entry: nil, side) }
    /// 按 unit 输入的数值：原样保存数值 + 单位，公斤精确换算
    mutating func setWeight(_ v: Double, in unit: WeightUnit, _ side: BodySide = .left) {
        let a = unit.amount(v)
        setWeight(kg: a.kg, entry: a, side)
    }
    /// 设置公斤和对应的输入原值（复制 / 预填时带上原值）
    mutating func setWeight(kg: Double, entry: WeightAmount?, _ side: BodySide = .left) {
        let e = WeightAmount.valid(entry, for: kg)
        if side == .left { weight = kg; weightEntry = e; return }
        if abs(kg - weight) < 0.001 { rightWeight = nil; rightWeightEntry = nil } else { rightWeight = kg; rightWeightEntry = e }
    }
    /// 从另一组复制左侧（整组）重量，连同输入原值
    mutating func copyWeight<S: SidedSet>(from p: S) { weight = p.weight; weightEntry = WeightAmount.valid(p.weightEntry, for: p.weight) }
    /// 从另一组复制右侧重量（nil = 与左侧相同）
    mutating func copyRightWeight<S: SidedSet>(from p: S) {
        rightWeight = p.rightWeight
        rightWeightEntry = p.rightWeight.flatMap { WeightAmount.valid(p.rightWeightEntry, for: $0) }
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
        rightReps = nil; rightSeconds = nil; rightWeight = nil; rightWeightEntry = nil; leftDone = nil
    }

    /// 换记录方式时去掉新方式用不上的数据：双侧不留右侧；双手各一个只留右手重量；交替 / 逐边都留
    mutating func conform(to mode: SideMode) {
        switch mode {
        case .bilateral: clearRightSide()
        case .dual: rightReps = nil; rightSeconds = nil; leftDone = nil
        case .alternating: leftDone = nil
        case .sideBySide: break
        }
    }

    /// 每一侧的（重量, 次数）；两侧没分开的组只有一项（双手各一个展开了左右手重量时两项，次数相同）
    var sidePairs: [(weight: Double, reps: Int)] {
        hasSides ? [(weight, reps), (weight(.right), rightReps ?? (isUnilateral ? 0 : reps))] : [(weight, reps)]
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

    /// 按记录方式的容量：双侧 = 重量 × 次数；双手各一个 = 每手 × 2 × 次数（展开时左右手相加）；
    /// 交替 / 逐边 = 两侧相加（只记了一行的组按两侧算，× 2）
    func volume(_ mode: SideMode) -> Double {
        guard done, !isWarmup else { return 0 }
        switch mode {
        case .bilateral: return sidedVolume
        case .dual, .alternating, .sideBySide: return hasSides ? sidedVolume : 2 * weight * Double(reps)
        }
    }

    /// 较弱一侧的次数（用于力量增长建议：以弱侧为准，避免强侧带着加重）
    var weakerSideReps: Int { isUnilateral ? min(reps, rightReps ?? reps) : reps }

    /// 简短描述：60kg×8；单侧 20kg×左8/右7，两侧重量不同时 左20kg×8 右18kg×8
    /// 双手各一个：每手12.5kg×10；左右手不同 左12.5kg 右10kg×10
    func sidedSummary(weightReps: Bool, timed: Bool, mode: SideMode = .bilateral, weightText: (BodySide) -> String,
                      durationText: (Double) -> String) -> String? {
        if weightReps, mode == .dual, !isUnilateral {
            if rightWeight != nil { return "左\(weightText(.left)) 右\(weightText(.right))×\(reps)" }
            return "每手\(weightText(.left))×\(reps)"
        }
        guard isUnilateral else { return nil }
        if timed { return "左\(durationText(seconds)) 右\(durationText(seconds(.right)))" }
        let r = rightReps ?? 0
        guard weightReps else { return "左\(reps)/右\(r)次" }
        if rightWeight == nil { return "\(weightText(.left))×左\(reps)/右\(r)" }
        return "左\(weightText(.left))×\(reps) 右\(weightText(.right))×\(r)"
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
        let list = sets.filter { $0.done && !$0.isWarmup && $0.hasSides }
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

extension WatchPlanExercise {
    /// 记录方式：新版本看 sideMode，旧版本看单侧开关
    var resolvedSideMode: SideMode { sideMode ?? SideMode.legacy(unilateral) ?? .bilateral }
}

extension WatchFinishedExercise {
    /// 记录方式：手表 / iPhone 明确标了就按标记（新版本 sideMode，旧版本单侧开关），否则看计划，再看已有的组
    func sideMode(plan: WatchPlanExercise?) -> SideMode {
        if let sideMode { return sideMode }
        if let u = unilateral { return u ? .sideBySide : .bilateral }
        if let plan { return plan.resolvedSideMode }
        return sets.contains(where: \.isUnilateral) ? .sideBySide : .bilateral
    }

    /// 是否左右分开记录次数（交替、逐边）
    func isUnilateral(plan: WatchPlanExercise?) -> Bool { sideMode(plan: plan).recordsSides }

    /// 完成一组时补上右侧（没单独改 = 与左侧相同），并记下动作的方式
    mutating func finalizeSides(set i: Int, plan: WatchPlanExercise?) {
        guard sets.indices.contains(i) else { return }
        let mode = sideMode(plan: plan)
        sideMode = mode
        unilateral = mode.legacyUnilateral
        if mode.recordsSides { sets[i].fillRightSide() }
        sets[i].leftDone = nil
    }

    /// 改记录方式：去掉新方式用不上的数据
    mutating func setSideMode(_ m: SideMode) {
        sideMode = m
        unilateral = m.legacyUnilateral
        for i in sets.indices { sets[i].conform(to: m) }
    }

    /// 左右差距
    var sideBalance: SideBalance? { SideBalance.of(sets, timed: recordType == .time) }
}

/// 逐边动作的「换边」计时（iPhone、手表共用）
enum SideSwitch {
    /// 默认换边时间（秒）
    static let defaultSeconds = 10
    /// 倒计时标题
    static let title = "换边"
}
