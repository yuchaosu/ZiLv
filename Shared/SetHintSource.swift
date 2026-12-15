import Foundation

// 每组灰色参考值（SetHint）从哪来：计划里这一组的值 → 没有就上次同一组。
// 计划是逐组的（PlannedSet，见 Shared/PlannedSet.swift）：第 i 组按计划这一组，没填的数值按上次同一组。
// 手机开始训练（PlanSessionBuilder）用同一套 PlannedSet.hints 算出每组数值，训练页再经 SessionHints 变成参考值。

extension WatchPlanExercise {
    /// 按逐组计划进行的动作（力量；或 iPhone 发来了逐组表）
    var usesSetPlans: Bool { sets > 0 && (isStrength || setPlans != nil) }

    /// 开始训练用的各组计划（组数、类型、每组计划值）：
    /// - 逐组表（旧版 iPhone 没有时按组数 × 次数 + 计划重量换算，见 plannedSets）；
    /// - 「随时练」（没有逐组表也没有任何计划数值）：组数和类型按上次实际做的；
    /// - 非常规训练方式：旧计划按计划重量排各组；各组都没填重量时按上次成绩估算 1RM 预测各组重量
    func startPlan(previous: [WatchSetDTO]) -> [PlannedSet] {
        var plan = plannedSets
        if setPlans == nil, !previous.isEmpty, plan.allSatisfy({ $0 == PlannedSet() }) {
            plan = previous.map { PlannedSet(kind: $0.kind) }
        }
        if let scheme, scheme != .straight, recordType == .weightReps,
           setPlans == nil || !plan.contains(where: { $0.plannedWeight != nil }) {
            let e1 = TrainingScheme.e1RM(previous.filter { $0.kind == .working }.map { ($0.weight, $0.reps + ($0.rir ?? 0)) })
            let unit = self.unit
            let round: (Double) -> Double = { kg in
                let step = unit.coarseStep(group: weightGroup, weightKg: kg, custom: stepCustom)
                return unit.toKg((unit.fromKg(kg) / step).rounded() * step)
            }
            let r = max(plan.first(where: { $0.kind == .working })?.plannedReps ?? reps, 1)
            let n = max(plan.filter { $0.kind == .working }.count, 1)
            let planned = setPlans == nil ? plannedWeight.flatMap { $0 > 0 ? $0 : nil } : nil
            let base = planned ?? round(TrainingScheme.predictedWeight(e1RM: e1, reps: r))
            let baseEntry = planned != nil ? WeightAmount.valid(plannedWeightEntry, for: base) : nil
            if base > 0 {
                plan = scheme.sets(baseWeight: base, reps: r, sets: n, round: round).map {
                    PlannedSet(kind: $0.kind, weightKg: $0.weight,
                               weightEntry: $0.weight == base ? (baseEntry ?? unit.snapped(base)) : unit.snapped($0.weight), reps: $0.reps)
                }
            }
        }
        return plan
    }

    /// 第 i 组的参考值：计划里这一组 → 没有就上次同一组（同一类型的第几组；上次这一类不够时用这一类的最后一组）。
    /// 按时长的有氧等：时长按计划，没有按上次
    func setHint(index i: Int, kind: WatchSetKind, previous: [WatchSetDTO]) -> SetHint {
        if usesSetPlans {
            var plan = startPlan(previous: previous)
            if i >= plan.count { plan += Array(repeating: PlannedSet(kind: kind), count: i - plan.count + 1) }
            plan[i].kind = kind
            return PlannedSet.hints(plan: plan, previous: previous, kindOf: { $0.kind }, recordType: recordType)[i] ?? SetHint()
        }
        let p: WatchSetDTO? = previous.isEmpty ? nil : previous[min(i, previous.count - 1)]
        var h = SetHint()
        switch recordType {
        case .weightReps:
            if let p, p.weight > 0 { h.weight = p.weight; h.weightEntry = p.weightEntry }
            if reps > 0 { h.reps = reps } else if let p, p.reps > 0 { h.reps = p.reps }
        case .reps:
            if reps > 0 { h.reps = reps } else if let p, p.reps > 0 { h.reps = p.reps }
        case .time:
            if seconds > 0 { h.seconds = Double(seconds) } else if let p, p.seconds > 0 { h.seconds = p.seconds }
        case .distanceTime:
            // 有氧以计时为主：时长按计划；距离不给参考（没填 = 没有）
            if seconds > 0 { h.seconds = Double(seconds) }
        }
        return h
    }

    /// 开始训练时的各组：组数 / 组类型 / 左右侧照旧（initialSets），数值改为灰色参考值（没填）。
    /// 非常规训练方式（金字塔等）按方式算出的每组数值就是这一组的计划
    func hintedSets(previous: [WatchSetDTO]) -> [WatchSetDTO] {
        let base = initialSets(previous: previous)
        let schemed = scheme.map { $0 != .straight } ?? false && recordType == .weightReps && sets > 0
        return base.enumerated().map { i, s in
            var s = s
            if schemed {
                s.useValuesAsHint(.all)
            } else {
                s.applyHint(setHint(index: i, kind: s.kind, previous: previous))
            }
            return s
        }
    }
}

extension HintedSet {
    /// 设好参考值：有参考的字段数值等于参考值，并标记为没填（灰色显示，完成时按它记录）
    mutating func applyHint(_ h: SetHint) {
        // 没有参考值、但已有数值的字段（例如「健康」补的距离）仍算已填
        var keep = legacyFilled
        if let w = h.weight { weight = w; weightEntry = h.weightEntry; keep.remove(.weight) }
        if let r = h.reps { reps = r; keep.remove(.reps) }
        if let sec = h.seconds { seconds = sec; keep.remove(.seconds) }
        if let d = h.distanceKm { distanceKm = d; keep.remove(.distance) }
        hint = h.isEmpty ? nil : h
        filled = keep
    }
}

/// 每组参考值的合并规则（手机、手表共用）。
/// 优先级（逐个字段）：计划里这一组填了的 → 上次同一组的成绩。
/// 「同一组」= 同一类型（热身 / 正式 / 递减 / 力竭）里的第几组；上次这一类的组数不够时用这一类的最后一组
extension PlannedSet {
    /// plan：计划的各组（决定组数和类型）；previous：上次这个动作完成的各组（按顺序）；
    /// kindOf：取上次某组的类型；返回与 plan 一一对应的参考值（没有任何参考 = nil）
    static func hints<P: HintedSet>(plan: [PlannedSet], previous: [P], kindOf: (P) -> WatchSetKind,
                                    recordType: WatchRecordType) -> [SetHint?] {
        let prev = sameSets(plan: plan, previous: previous, kindOf: kindOf)
        return plan.indices.map { hint(plan: plan[$0], previous: prev[$0], recordType: recordType) }
    }

    /// 与 plan 一一对应的「上次同一组」（同一类型的第几组；这一类不够时用这一类的最后一组；没有 = nil）
    static func sameSets<P>(plan: [PlannedSet], previous: [P], kindOf: (P) -> WatchSetKind) -> [P?] {
        var seen: [WatchSetKind: Int] = [:]
        return plan.map { p in
            let n = seen[p.kind, default: 0]
            seen[p.kind] = n + 1
            let same = previous.filter { kindOf($0) == p.kind }
            return same.isEmpty ? nil : same[min(n, same.count - 1)]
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

extension HintedSet {
    /// 把参考值写成这一组的数值（不标记填没填；训练页 / hintedSets 再按 applyHint 变成灰色参考值）
    mutating func setValues(from h: SetHint) {
        if let w = h.weight { weight = w; weightEntry = h.weightEntry }
        if let r = h.reps { reps = r }
        if let sec = h.seconds { seconds = sec }
        if let d = h.distanceKm { distanceKm = d }
    }
}
