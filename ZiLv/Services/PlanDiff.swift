import Foundation

// 训练结束后「本次和计划不同，要更新计划吗？」：按计划开始的训练和计划里那一天逐组比较。
// - 只比较做完的组；顺序变化不算
// - 差异：每组重量 / 次数 / 组类型变了（计时动作比秒数）、新增的组、少做的组、新增 / 删除 / 替换的动作
// - 计划里没填的数值（例如没填重量 = 按上次）不算差异
// - 只比较按组的动作（力量、计时）；按时长的有氧 / 拉伸不比
// 纯函数：compute 算差异，apply 把勾选的差异写回计划那一天（其余字段、单位 / 输入原值保持）

/// 差异里的一段文字的颜色：比计划多 = 绿，少 = 红，其他变化（组类型）= 强调色
enum PlanDiffTone: Hashable, Sendable {
    case plain, more, less, changed
}

/// 一行差异里的一段文字
struct PlanDiffSegment: Hashable, Sendable {
    var text: String
    var tone: PlanDiffTone = .plain
}

/// 一处差异（弹窗里一行、一个勾选框）
struct PlanDiffItem: Identifiable, Hashable {
    enum Change: Hashable {
        /// 计划第 index 组（从 0 起）做的和计划不同
        case set(planExerciseID: UUID, index: Int, from: PlannedSet, to: PlannedSet)
        /// 比计划多做的组（number：这次的第几组，从 1 起）
        case addedSet(planExerciseID: UUID, number: Int, set: PlannedSet)
        /// 计划有但没做的组
        case missingSet(planExerciseID: UUID, index: Int, set: PlannedSet)
        /// 计划外的动作（after：放在计划里哪个动作后面；nil = 放最前）
        case addedExercise(PlanExercise, after: UUID?)
        /// 计划有、这次一组都没做的动作
        case removedExercise(PlanExercise)
        /// 计划的动作换成了别的动作
        case replacedExercise(old: PlanExercise, new: PlanExercise)
    }

    let id: String
    /// 按动作分组显示：组标题与分组键
    let groupTitle: String
    let groupKey: String
    let change: Change
    /// 这一行的文字（只突出变了的部分）
    let segments: [PlanDiffSegment]

    /// 整行的主色（单测与无障碍描述用）：多 / 少 / 变化
    var tones: Set<PlanDiffTone> { Set(segments.map(\.tone)).subtracting([.plain]) }
    var text: String { segments.map(\.text).joined() }
}

enum PlanDiff {
    /// 两个重量是否算一样（公斤；换算误差以内）
    static func sameWeight(_ a: Double?, _ b: Double?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (x?, y?): return abs(x - y) < 0.005
        default: return false
        }
    }

    /// 计划里这个动作参与比较：按组的动作（距离 + 时间的有氧不比）
    static func comparable(_ pe: PlanExercise) -> Bool {
        pe.sets > 0 && pe.addOnPick == nil && pe.setRecordType != .distanceTime && ExerciseLibrary.named(pe.name) != nil
    }

    /// 这次训练里这个动作参与比较（作为「新增动作」时）：力量 / 计时类，有氧不比（滚动计划附加的有氧不算计划外）
    static func comparable(_ se: SessionExercise) -> Bool {
        guard se.recordType != .distanceTime else { return false }
        if let ex = ExerciseLibrary.named(se.name) { return ex.isStrength }
        return se.recordType == .weightReps || se.recordType == .reps
    }

    /// 动作的比较键：规范名 + 变体
    static func key(_ name: String, _ variant: String?) -> String {
        ExerciseLibrary.canonicalName(name) + "|" + (variant ?? "")
    }

    /// 做完的一组 → 计划里的一组（只取这种记录方式有意义的数值；重量连同输入原值）
    static func plannedSet(_ s: WorkoutSet, type: WatchRecordType) -> PlannedSet {
        let kind = WatchSetKind(rawValue: s.kind.rawValue) ?? .working
        switch type {
        case .weightReps:
            return PlannedSet(kind: kind, weightKg: s.weight > 0 ? s.weight : nil, weightEntry: s.weightEntry,
                              reps: s.reps > 0 ? s.reps : nil)
        case .reps: return PlannedSet(kind: kind, reps: s.reps > 0 ? s.reps : nil)
        case .time, .distanceTime: return PlannedSet(kind: kind, seconds: s.seconds > 0 ? s.seconds : nil)
        }
    }

    /// 这次做完的动作 → 计划里的动作（逐组按这次做完的组）
    static func planExercise(from se: SessionExercise) -> PlanExercise {
        let type = WatchRecordType(rawValue: se.recordType.rawValue) ?? .weightReps
        let ex = ExerciseLibrary.named(se.name)
        var pe = PlanExercise(name: se.baseName, categoryRaw: (ex?.category ?? .strength).rawValue, met: se.met, sets: 0,
                              reps: "", durationMinutes: 0, restSeconds: se.restSeconds, tip: "")
        pe.variant = se.effectiveVariant
        pe.sideModeRaw = se.sideModeRaw
        pe.unilateralRaw = se.unilateralRaw
        if se.scheme != .straight { pe.scheme = se.scheme }
        pe.setPlannedSets(se.doneSets.map { plannedSet($0, type: type) })
        return pe
    }

    // MARK: - 比较

    /// 计划那一天和这次训练的差异（按计划里动作的顺序，计划外的动作在后面）
    static func compute(plan day: PlanDay, session exercises: [SessionExercise]) -> [PlanDiffItem] {
        let planList = day.exercises.filter(comparable)
        var sessionUsed = Set<UUID>()
        var pairs: [UUID: SessionExercise] = [:]   // 计划动作 id → 这次对应的动作

        // 1. 按计划开始时带的计划动作 id 对应（手机上替换动作时会带过去）
        for se in exercises {
            guard let pid = se.planExerciseID, pairs[pid] == nil, planList.contains(where: { $0.id == pid }) else { continue }
            pairs[pid] = se
            sessionUsed.insert(se.id)
        }
        // 2. 其余按动作名 + 变体依次对应（同名的第 n 个对第 n 个）
        for pe in planList where pairs[pe.id] == nil {
            let k = key(pe.name, pe.effectiveVariant)
            if let se = exercises.first(where: { !sessionUsed.contains($0.id) && key($0.name, $0.effectiveVariant) == k }) {
                pairs[pe.id] = se
                sessionUsed.insert(se.id)
            }
        }

        var items: [PlanDiffItem] = []
        for pe in planList {
            guard let se = pairs[pe.id] else {
                items.append(removed(pe))
                continue
            }
            let sameExercise = key(pe.name, pe.effectiveVariant) == key(se.name, se.effectiveVariant)
            if se.doneSets.isEmpty {
                items.append(removed(pe))
            } else if !sameExercise {
                let new = planExercise(from: se)
                items.append(PlanDiffItem(
                    id: "replace-\(pe.id)", groupTitle: pe.displayName, groupKey: pe.id.uuidString,
                    change: .replacedExercise(old: pe, new: new),
                    segments: [.init(text: "换成 "), .init(text: pe.displayName, tone: .less), .init(text: " → "),
                               .init(text: new.displayName + " " + summary(new), tone: .more)]))
            } else {
                items += setItems(pe, se)
            }
        }

        // 计划外的动作：放在这次训练里它前面最近的计划动作后面
        let pairedBySession = Dictionary(pairs.map { ($0.value.id, $0.key) }, uniquingKeysWith: { a, _ in a })
        var lastPlanned: UUID?
        for se in exercises {
            if let pid = pairedBySession[se.id] { lastPlanned = pid; continue }
            guard !sessionUsed.contains(se.id), !se.doneSets.isEmpty, comparable(se) else { continue }
            let pe = planExercise(from: se)
            items.append(PlanDiffItem(
                id: "add-\(se.id)", groupTitle: pe.displayName, groupKey: se.id.uuidString,
                change: .addedExercise(pe, after: lastPlanned),
                segments: [.init(text: "新增动作 "), .init(text: pe.displayName + " " + summary(pe), tone: .more)]))
        }
        return items
    }

    private static func removed(_ pe: PlanExercise) -> PlanDiffItem {
        PlanDiffItem(id: "remove-\(pe.id)", groupTitle: pe.displayName, groupKey: pe.id.uuidString,
                     change: .removedExercise(pe),
                     segments: [.init(text: "这次没做 "), .init(text: pe.displayName + " " + summary(pe), tone: .less)])
    }

    /// 动作的逐组文字：「3 × 60kg×10」
    static func summary(_ pe: PlanExercise) -> String {
        PlannedSet.summary(pe.plannedSets, type: pe.setRecordType, unit: pe.weightUnit, perHand: pe.sideMode.perHand)
    }

    /// 同一个动作逐组比较：计划第 i 组 ↔ 这次第 i 组（没做完 = 少做；多出来做完的 = 新增）
    private static func setItems(_ pe: PlanExercise, _ se: SessionExercise) -> [PlanDiffItem] {
        let type = pe.setRecordType
        let unit = pe.weightUnit
        let perHand = pe.sideMode.perHand
        let plan = pe.plannedSets
        var items: [PlanDiffItem] = []
        let group = pe.id.uuidString
        for (i, p) in plan.enumerated() {
            guard i < se.sets.count, se.sets[i].done else {
                items.append(PlanDiffItem(
                    id: "missing-\(pe.id)-\(i)", groupTitle: pe.displayName, groupKey: group,
                    change: .missingSet(planExerciseID: pe.id, index: i, set: p),
                    segments: [.init(text: "少了第 \(i + 1) 组 "), .init(text: p.text(type, unit: unit, perHand: perHand), tone: .less)]))
                continue
            }
            let done = plannedSet(se.sets[i], type: type)
            if let segs = changeSegments(from: p, to: done, type: type, unit: unit, perHand: perHand) {
                items.append(PlanDiffItem(
                    id: "set-\(pe.id)-\(i)", groupTitle: pe.displayName, groupKey: group,
                    change: .set(planExerciseID: pe.id, index: i, from: p, to: done),
                    segments: [.init(text: "第 \(i + 1) 组 ")] + segs))
            }
        }
        if se.sets.count > plan.count {
            for i in plan.count..<se.sets.count where se.sets[i].done {
                let s = plannedSet(se.sets[i], type: type)
                items.append(PlanDiffItem(
                    id: "added-\(pe.id)-\(i)", groupTitle: pe.displayName, groupKey: group,
                    change: .addedSet(planExerciseID: pe.id, number: i + 1, set: s),
                    segments: [.init(text: "新增第 \(i + 1) 组 "), .init(text: s.text(type, unit: unit, perHand: perHand), tone: .more)]))
            }
        }
        return items
    }

    /// 哪些数值变了（计划里没填的不算）
    struct Fields: OptionSet, Hashable {
        let rawValue: Int
        static let kind = Fields(rawValue: 1)
        static let weight = Fields(rawValue: 2)
        static let reps = Fields(rawValue: 4)
        static let seconds = Fields(rawValue: 8)
    }

    static func changedFields(from p: PlannedSet, to d: PlannedSet, type: WatchRecordType) -> Fields {
        var f: Fields = []
        if p.kind != d.kind { f.insert(.kind) }
        switch type {
        case .weightReps:
            if let w = p.plannedWeight, !sameWeight(w, d.plannedWeight) { f.insert(.weight) }
            if let r = p.plannedReps, r != d.plannedReps { f.insert(.reps) }
        case .reps:
            if let r = p.plannedReps, r != d.plannedReps { f.insert(.reps) }
        case .time, .distanceTime:
            if let s = p.plannedSeconds, abs(s - (d.plannedSeconds ?? 0)) >= 0.5 { f.insert(.seconds) }
        }
        return f
    }

    private static func tone(_ old: Double, _ new: Double) -> PlanDiffTone { new > old ? .more : .less }

    /// 一组变了时的文字：只突出变了的部分。「60kg → 62.5kg×10」「60kg×10 → 8」；没变返回 nil
    static func changeSegments(from p: PlannedSet, to d: PlannedSet, type: WatchRecordType, unit: WeightUnit,
                               perHand: Bool = false) -> [PlanDiffSegment]? {
        let f = changedFields(from: p, to: d, type: type)
        guard !f.isEmpty else { return nil }
        var segs: [PlanDiffSegment] = []
        if f.contains(.kind) {
            segs.append(.init(text: p.kind.title + " → "))
            segs.append(.init(text: d.kind.title, tone: .changed))
            segs.append(.init(text: " "))
        } else if p.kind != .working {
            segs.append(.init(text: p.kind.title + " "))
        }
        switch type {
        case .weightReps:
            let wText = { (s: PlannedSet) in (perHand ? "每手" : "") + unit.text(s.plannedWeight ?? 0, entry: s.weightEntry, space: false) }
            if f.contains(.weight) {
                segs.append(.init(text: wText(p) + " → "))
                segs.append(d.plannedWeight == nil ? .init(text: "不加重量", tone: .less)
                            : .init(text: wText(d), tone: tone(p.plannedWeight ?? 0, d.plannedWeight ?? 0)))
            } else if p.plannedWeight != nil || d.plannedWeight != nil {
                segs.append(.init(text: wText(p.plannedWeight != nil ? p : d)))
            }
            let hasWeight = p.plannedWeight != nil || d.plannedWeight != nil
            let r = { (s: PlannedSet) in s.plannedReps.map(String.init) ?? "?" }
            if f.contains(.reps) {
                segs.append(.init(text: (hasWeight ? "×" : "") + r(p) + " → "))
                segs.append(.init(text: r(d) + (hasWeight ? "" : "次"), tone: tone(Double(p.plannedReps ?? 0), Double(d.plannedReps ?? 0))))
            } else {
                segs.append(.init(text: (hasWeight ? "×" : "") + r(p.plannedReps != nil ? p : d) + (hasWeight ? "" : "次")))
            }
        case .reps:
            let r = { (s: PlannedSet) in s.plannedReps.map(String.init) ?? "?" }
            if f.contains(.reps) {
                segs.append(.init(text: r(p) + "次 → "))
                segs.append(.init(text: r(d) + "次", tone: tone(Double(p.plannedReps ?? 0), Double(d.plannedReps ?? 0))))
            } else {
                segs.append(.init(text: r(p.plannedReps != nil ? p : d) + "次"))
            }
        case .time, .distanceTime:
            let t = { (s: PlannedSet) in s.plannedSeconds.map(PlannedSet.durationText) ?? "?" }
            if f.contains(.seconds) {
                segs.append(.init(text: t(p) + " → "))
                segs.append(.init(text: t(d), tone: tone(p.plannedSeconds ?? 0, d.plannedSeconds ?? 0)))
            } else {
                segs.append(.init(text: t(p.plannedSeconds != nil ? p : d)))
            }
        }
        return segs
    }

    // MARK: - 写回

    /// 把勾选的差异写回计划那一天。没勾选的、不相关的动作和字段原样保留（没改的组保留原来的单位 / 输入原值）
    static func apply(_ items: [PlanDiffItem], selected: Set<String>, to day: PlanDay) -> PlanDay {
        let chosen = items.filter { selected.contains($0.id) }
        guard !chosen.isEmpty else { return day }
        var day = day

        // 逐组的改动，按动作汇总
        var setEdits: [UUID: [Int: PlannedSet]] = [:]
        var dropped: [UUID: Set<Int>] = [:]
        var appended: [UUID: [(Int, PlannedSet)]] = [:]
        for item in chosen {
            switch item.change {
            case let .set(pid, i, from, to):
                setEdits[pid, default: [:]][i] = merged(from: from, to: to,
                                                         type: day.exercises.first { $0.id == pid }?.setRecordType ?? .weightReps)
            case let .missingSet(pid, i, _): dropped[pid, default: []].insert(i)
            case let .addedSet(pid, n, s): appended[pid, default: []].append((n, s))
            default: break
            }
        }
        for idx in day.exercises.indices {
            let pid = day.exercises[idx].id
            guard setEdits[pid] != nil || dropped[pid] != nil || appended[pid] != nil else { continue }
            var list: [PlannedSet] = []
            for (i, s) in day.exercises[idx].plannedSets.enumerated() where !(dropped[pid]?.contains(i) ?? false) {
                list.append(setEdits[pid]?[i] ?? s)
            }
            list += (appended[pid] ?? []).sorted { $0.0 < $1.0 }.map(\.1)
            day.exercises[idx].setPlannedSets(list)
        }

        // 动作：替换（原位置，保留动作组归属）、删除、新增（放在这次训练里它前面的计划动作后面）
        for item in chosen {
            switch item.change {
            case let .replacedExercise(old, new):
                guard let i = day.exercises.firstIndex(where: { $0.id == old.id }) else { continue }
                var n = new
                n.groupID = old.groupID; n.groupBlock = old.groupBlock; n.groupName = old.groupName
                day.exercises[i] = n
            case let .removedExercise(pe):
                day.exercises.removeAll { $0.id == pe.id }
            default: break
            }
        }
        var insertAfter: [UUID?: Int] = [:]   // 同一位置连续加的按这次的顺序
        for item in chosen {
            guard case let .addedExercise(pe, after) = item.change else { continue }
            var at: Int
            if let after, let i = day.exercises.firstIndex(where: { $0.id == after }) {
                at = i + 1
                // 跳过动作组的同一块：加在块后面
                if let block = day.exercises[i].groupBlock {
                    while at < day.exercises.count, day.exercises[at].groupBlock == block { at += 1 }
                }
            } else if after == nil {
                at = 0
            } else {
                at = day.exercises.count
            }
            at += insertAfter[after, default: 0]
            insertAfter[after, default: 0] += 1
            day.exercises.insert(pe, at: min(at, day.exercises.count))
        }
        return day
    }

    /// 一组的改动：只改变了的数值（计划里没填的仍不填），其余保持原样
    static func merged(from p: PlannedSet, to d: PlannedSet, type: WatchRecordType) -> PlannedSet {
        let f = changedFields(from: p, to: d, type: type)
        var s = p
        if f.contains(.kind) { s.kind = d.kind }
        if f.contains(.weight) { s.setWeight(kg: d.weightKg, entry: d.weightEntry) }
        if f.contains(.reps) { s.reps = d.reps }
        if f.contains(.seconds) { s.seconds = d.seconds }
        return s
    }
}
