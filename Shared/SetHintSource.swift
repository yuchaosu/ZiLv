import Foundation

// 每组灰色参考值（SetHint）从哪来：计划里这一组的值 → 没有就上次同一组。
// 现在计划只有整体的组数 / 次数 / 重量；逐组计划接入后只需改 setHint(index:kind:previous:)。

extension WatchPlanExercise {
    /// 第 i 组的参考值：计划里这一组 → 没有就上次同一组（上次组数少时按上次最后一组）
    func setHint(index i: Int, kind: WatchSetKind, previous: [WatchSetDTO]) -> SetHint {
        let p: WatchSetDTO? = previous.isEmpty ? nil : previous[min(i, previous.count - 1)]
        var h = SetHint()
        switch recordType {
        case .weightReps:
            if let w = plannedWeight, w > 0, kind == .working || kind == .failure {
                h.weight = w
                h.weightEntry = WeightAmount.valid(plannedWeightEntry, for: w)
            } else if let p, p.weight > 0 {
                h.weight = p.weight
                h.weightEntry = p.weightEntry
            }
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
