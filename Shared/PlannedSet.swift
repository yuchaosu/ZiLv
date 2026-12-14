import Foundation

// 计划里的逐组安排（手机计划 PlanExercise.setPlans、发往手表的 WatchPlanExercise.setPlans 共用），
// 以及开始训练时每组「灰色参考值」的生成规则（SetHintBuilder，手机、手表共用）。

/// 计划里的一组。每个数值 nil = 没填（不填重量 = 开始训练时按上次同一组）
struct PlannedSet: Codable, Hashable, Sendable {
    /// 组的类型（原始值与 iOS 端 SetKind 一致）
    var kind: WatchSetKind = .working
    /// 重量（公斤，精确换算）；只对「重量 × 次数」有意义
    var weightKg: Double? = nil
    /// 重量的输入原值（数值 + 单位）
    var weightEntry: WeightAmount? = nil
    /// 次数（重量 × 次数、自重次数）
    var reps: Int? = nil
    /// 时长（秒；计时动作）
    var seconds: Double? = nil

    init(kind: WatchSetKind = .working, weightKg: Double? = nil, weightEntry: WeightAmount? = nil,
         reps: Int? = nil, seconds: Double? = nil) {
        self.kind = kind
        self.reps = reps
        self.seconds = seconds
        setWeight(kg: weightKg, entry: weightEntry)
    }

    private enum CodingKeys: String, CodingKey { case kind, weightKg, weightEntry, reps, seconds }

    /// 缺的键按默认（以后加字段时旧数据也能解码）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(WatchSetKind.self, forKey: .kind)) ?? .working
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg)
        weightEntry = try c.decodeIfPresent(WeightAmount.self, forKey: .weightEntry)
        reps = try c.decodeIfPresent(Int.self, forKey: .reps)
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds)
    }

    /// 重量（公斤 + 输入原值）；nil / 0 = 没填
    mutating func setWeight(kg: Double?, entry: WeightAmount?) {
        guard let kg, kg > 0 else { weightKg = nil; weightEntry = nil; return }
        weightKg = kg
        weightEntry = WeightAmount.valid(entry, for: kg)
    }

    /// 生效的重量（0 / 没填 = nil）
    var plannedWeight: Double? { weightKg.flatMap { $0 > 0 ? $0 : nil } }
    /// 生效的次数 / 时长
    var plannedReps: Int? { reps.flatMap { $0 > 0 ? $0 : nil } }
    var plannedSeconds: Double? { seconds.flatMap { $0 > 0 ? $0 : nil } }

    /// 这组按这种记录方式的主数值填了没有（次数 / 时长）
    func hasTarget(_ type: WatchRecordType) -> Bool {
        switch type {
        case .weightReps, .reps: return plannedReps != nil
        case .time, .distanceTime: return plannedSeconds != nil
        }
    }

    // MARK: - 文字

    /// 一组的简短文字：「60kg×10」「每手12.5kg×10」「12次」「45秒」「热身 20kg×10」
    func text(_ type: WatchRecordType, unit: WeightUnit, perHand: Bool = false) -> String {
        let main: String
        switch type {
        case .weightReps:
            let r = plannedReps.map(String.init) ?? "?"
            if let w = plannedWeight {
                main = (perHand ? "每手" : "") + unit.text(w, entry: weightEntry, space: false) + "×" + r
            } else {
                main = r + "次"
            }
        case .reps: main = (plannedReps.map(String.init) ?? "?") + "次"
        case .time, .distanceTime: main = plannedSeconds.map(Self.durationText) ?? "?"
        }
        return kind == .working ? main : kind.title + " " + main
    }

    /// 「45秒」「2分钟」「1分30秒」
    static func durationText(_ s: Double) -> String {
        let t = Int(s.rounded())
        if t < 60 { return "\(t)秒" }
        return t % 60 == 0 ? "\(t / 60)分钟" : "\(t / 60)分\(t % 60)秒"
    }

    /// 逐组文字：「60kg×10 · 65kg×8 · 70kg×6」；各组相同时简写「3 × 60kg×10」。
    /// perSide：每边的次数 / 时长（交替、逐边），在后面注明「（每边）」
    static func summary(_ list: [PlannedSet], type: WatchRecordType, unit: WeightUnit,
                        perHand: Bool = false, perSide: Bool = false) -> String {
        guard !list.isEmpty else { return "" }
        let texts = list.map { $0.text(type, unit: unit, perHand: perHand) }
        let body = Set(texts).count == 1 ? "\(list.count) × " + texts[0] : texts.joined(separator: " · ")
        return perSide ? body + "（每边）" : body
    }

    // MARK: - 旧数据换算

    /// 旧计划的「每组」文字取一个数：范围取中间值向下取整（「8-12」→ 10、「30-60 秒」→ 45），单个数原样，没有数字 = nil。
    /// timed：计时动作按秒（「1-2 分钟」→ 90）
    static func legacyValue(_ text: String, timed: Bool) -> Int? {
        var nums: [Int] = []
        var cur = ""
        for ch in text {
            if ch.isASCII, ch.isNumber { cur.append(ch) } else if !cur.isEmpty { nums.append(Int(cur) ?? 0); cur = "" }
        }
        if !cur.isEmpty { nums.append(Int(cur) ?? 0) }
        // 计时动作写的是分钟（「1-2 分钟」）：先换成秒再取中间值
        let scale = timed && text.contains("分") && !text.contains("秒") ? 60 : 1
        guard let a = nums.first.map({ $0 * scale }) else { return nil }
        let v = nums.count >= 2 ? (a + nums[1] * scale) / 2 : a
        return v > 0 ? v : nil
    }

    /// 旧计划（组数 + 每组文字 + 一个计划重量）→ 逐组：「3 组 × 8-12」→ 3 组 × 10，重量用原来的计划重量
    static func legacy(count: Int, repsText: String, type: WatchRecordType,
                       weightKg: Double?, entry: WeightAmount?) -> [PlannedSet] {
        guard count > 0 else { return [] }
        let timed = type == .time || type == .distanceTime
        let v = legacyValue(repsText, timed: timed)
        let one = PlannedSet(weightKg: type == .weightReps ? weightKg : nil,
                             weightEntry: type == .weightReps ? entry : nil,
                             reps: timed ? nil : v, seconds: timed ? v.map(Double.init) : nil)
        return Array(repeating: one, count: count)
    }

    /// 写回旧字段用的「每组」文字（旧版本 / 旧代码读）：第一个正式组的次数或秒数，如「10」「45 秒」
    static func legacyRepsText(_ list: [PlannedSet], type: WatchRecordType) -> String {
        let s = list.first { $0.kind == .working } ?? list.first
        switch type {
        case .weightReps, .reps: return s?.plannedReps.map(String.init) ?? ""
        case .time, .distanceTime: return s?.plannedSeconds.map { "\(Int($0.rounded())) 秒" } ?? ""
        }
    }
}

/// 开始训练时每组的灰色参考值（手机、手表共用）。
/// 优先级（逐个字段）：计划里这一组填了的 → 上次同一组的成绩。
/// 「同一组」= 同一类型（热身 / 正式 / 递减 / 力竭）里的第几组；上次这一类的组数不够时用这一类的最后一组
enum SetHintBuilder {
    /// plan：计划的各组（决定组数和类型）；previous：上次这个动作完成的各组（按顺序）；
    /// kindOf：取上次某组的类型；返回与 plan 一一对应的参考值（没有任何参考 = nil）
    static func hints<P: HintedSet>(plan: [PlannedSet], previous: [P], kindOf: (P) -> WatchSetKind,
                                    recordType: WatchRecordType) -> [SetHint?] {
        var seen: [WatchSetKind: Int] = [:]
        return plan.map { p in
            let n = seen[p.kind, default: 0]
            seen[p.kind] = n + 1
            let same = previous.filter { kindOf($0) == p.kind }
            let prev = same.isEmpty ? nil : same[min(n, same.count - 1)]
            return hint(plan: p, previous: prev, recordType: recordType)
        }
    }

    /// 一组的参考值：计划这一组 → 上次同一组。只给这种记录方式用得上的字段；有氧距离不给参考
    static func hint<P: HintedSet>(plan: PlannedSet?, previous: P?, recordType: WatchRecordType) -> SetHint? {
        var h = SetHint()
        switch recordType {
        case .weightReps:
            if let w = plan?.plannedWeight {
                h.weight = w; h.weightEntry = WeightAmount.valid(plan?.weightEntry, for: w)
            } else if let p = previous, p.weight > 0 {
                h.weight = p.weight; h.weightEntry = WeightAmount.valid(p.weightEntry, for: p.weight)
            }
            h.reps = plan?.plannedReps ?? previous.flatMap { $0.reps > 0 ? $0.reps : nil }
        case .reps:
            h.reps = plan?.plannedReps ?? previous.flatMap { $0.reps > 0 ? $0.reps : nil }
        case .time, .distanceTime:
            h.seconds = plan?.plannedSeconds ?? previous.flatMap { $0.seconds > 0 ? $0.seconds : nil }
        }
        return h.isEmpty ? nil : h
    }

    /// 没有上次成绩时（只按计划）
    static func hints(plan: [PlannedSet], recordType: WatchRecordType) -> [SetHint?] {
        plan.map { hint(plan: $0, previous: WatchSetDTO?.none, recordType: recordType) }
    }
}
