import Foundation
import SwiftData

/// 训练日里的一段：连续的普通动作，或同一次加入的动作组（块）
struct PlanDaySegment: Identifiable, Hashable {
    /// 块 id；普通动作段用第一个动作的 id
    var id: UUID
    var groupBlock: UUID?
    var groupID: UUID?
    var groupName: String?
    var exercises: [PlanExercise]
    var isGroup: Bool { groupBlock != nil }
}

extension PlanDay {
    /// 按顺序分段：同一块的连续动作是一段，其余连续的普通动作是一段
    var segments: [PlanDaySegment] {
        var out: [PlanDaySegment] = []
        for e in exercises {
            if var last = out.last, last.groupBlock == e.groupBlock {
                last.exercises.append(e)
                out[out.count - 1] = last
            } else {
                out.append(PlanDaySegment(id: e.groupBlock ?? e.id, groupBlock: e.groupBlock, groupID: e.groupID,
                                          groupName: e.groupName, exercises: [e]))
            }
        }
        // 同一块被拖开成两段时 id 会重复：后面的用动作 id
        var seen = Set<UUID>()
        for i in out.indices where !seen.insert(out[i].id).inserted { out[i].id = out[i].exercises[0].id }
        return out
    }

    func usesGroup(_ groupID: UUID) -> Bool { exercises.contains { $0.groupID == groupID } }

    /// 把动作组整组加到最后（一个新块）；休息日加：按动作改成力量日或有氧日。返回第一个新动作的 id（用来滚过去）
    @discardableResult
    mutating func appendGroup(id groupID: UUID, name: String, items: [PlanExercise]) -> UUID? {
        guard !items.isEmpty else { return nil }
        let block = UUID()
        let added = items.map { item -> PlanExercise in
            var e = item.ungrouped
            e.id = UUID()
            e.groupID = groupID
            e.groupBlock = block
            e.groupName = name
            return e
        }
        exercises += added
        if kind == .rest {
            let k: DayKind = added.contains { $0.category == .strength } ? .strength : .cardio
            if title == DayKind.rest.title { title = k.title }
            kind = k
        }
        return added.first?.id
    }

    @discardableResult
    mutating func appendGroup(_ g: ExerciseGroup) -> UUID? {
        appendGroup(id: g.uid, name: g.name, items: g.items)
    }

    /// 取消关联：这一块变成普通动作（内容不变）
    mutating func unlinkGroupBlock(_ block: UUID) {
        for i in exercises.indices where exercises[i].groupBlock == block { exercises[i] = exercises[i].ungrouped }
    }

    /// 取消这个动作组的所有关联（删除动作组时用）。返回有没有改动
    @discardableResult
    mutating func unlinkGroup(_ groupID: UUID) -> Bool {
        var changed = false
        for i in exercises.indices where exercises[i].groupID == groupID {
            exercises[i] = exercises[i].ungrouped
            changed = true
        }
        return changed
    }

    /// 动作组改了以后同步这一天里它的每一块。规则（按「标准动作名 + 变体」对应同一个动作）：
    /// - 动作和顺序以动作组为准：组里删掉的动作从块里去掉，新加的加上；
    /// - 动作组改了某个动作的安排（组数、次数、休息、训练方式等）：用动作组的新安排；
    /// - 动作组没改这个动作、但这一天单独改过：保留这一天自己的安排。
    /// 块外的动作不动。返回有没有改动
    @discardableResult
    mutating func syncGroup(id groupID: UUID, name: String, old: [PlanExercise], new: [PlanExercise]) -> Bool {
        let blocks = exercises.compactMap { $0.groupID == groupID ? $0.groupBlock : nil }
        var orderedBlocks: [UUID] = []
        for b in blocks where !orderedBlocks.contains(b) { orderedBlocks.append(b) }
        guard !orderedBlocks.isEmpty else { return false }
        for block in orderedBlocks {
            guard let start = exercises.firstIndex(where: { $0.groupBlock == block }) else { continue }
            var dayPool = exercises.filter { $0.groupBlock == block }
            var oldPool = old
            var merged: [PlanExercise] = []
            for n in new {
                let o = oldPool.firstIndex { $0.groupMatchKey == n.groupMatchKey }.map { oldPool.remove(at: $0) }
                let d = dayPool.firstIndex { $0.groupMatchKey == n.groupMatchKey }.map { dayPool.remove(at: $0) }
                var e: PlanExercise
                if let o, let d, o.prescriptionSignature == n.prescriptionSignature {
                    e = d          // 动作组没改：保留这一天的（可能单独改过）
                } else {
                    e = n.ungrouped
                    e.id = d?.id ?? UUID()
                }
                e.groupID = groupID
                e.groupBlock = block
                e.groupName = name
                merged.append(e)
            }
            let before = exercises[..<start].filter { $0.groupBlock != block }
            let after = exercises[start...].filter { $0.groupBlock != block }
            exercises = before + merged + after
        }
        return true
    }
}

@MainActor
enum ExerciseGroupStore {
    /// 用到这个动作组的训练日数（所有计划）
    static func usageCount(_ groupID: UUID, plans: [WorkoutPlan]) -> Int {
        plans.reduce(0) { $0 + $1.days.filter { $0.usesGroup(groupID) }.count }
    }

    /// 安排填完整了没有：按组要有组数（逐组表；旧数据还要有每组次数 / 时间），按时长要有分钟数
    static func isComplete(_ e: PlanExercise) -> Bool {
        e.sets > 0 ? (e.setPlans != nil || !e.reps.trimmingCharacters(in: .whitespaces).isEmpty) : e.durationMinutes > 0
    }

    /// 保存动作组（新建时插入）。syncDays = 同步更新用到它的训练日（按 PlanDay.syncGroup 的规则）；返回改了几天
    @discardableResult
    static func save(_ group: ExerciseGroup, name: String, note: String, items: [PlanExercise], isNew: Bool,
                     syncDays: Bool, plans: [WorkoutPlan], context: ModelContext) -> Int {
        let old = group.items
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        group.name = trimmed.isEmpty ? "动作组" : trimmed
        group.note = note
        group.items = items
        group.updatedAt = .now
        if isNew { context.insert(group) }
        var changed = 0
        if syncDays {
            for plan in plans {
                var days = plan.days
                var any = false
                for i in days.indices where days[i].syncGroup(id: group.uid, name: group.name, old: old, new: group.items) {
                    any = true
                    changed += 1
                }
                if any { plan.days = days }
            }
        }
        try? context.save()
        if changed > 0 { WatchSync.shared.pushPlan(context: context) }
        return changed
    }

    /// 「另存为」默认名：原名 +「(1)」，已有就 (2)、(3)…；原名本身带「(n)」时按去掉后的名字编号
    static func saveAsName(_ original: String, existing: [String]) -> String {
        let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = trimmed
        if let m = trimmed.firstMatch(of: /^(.*?)\s*\((\d+)\)$/), !m.1.isEmpty { base = String(m.1) }
        if base.isEmpty { base = "动作组" }
        let taken = Set(existing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        var n = 1
        while taken.contains("\(base)(\(n))") { n += 1 }
        return "\(base)(\(n))"
    }

    /// 另存为新的动作组：原来的动作组和关联它的训练日都不变
    @discardableResult
    static func saveAs(name: String, note: String, items: [PlanExercise], context: ModelContext) -> ExerciseGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let g = ExerciseGroup(name: trimmed.isEmpty ? "动作组" : trimmed, note: note, items: items)
        context.insert(g)
        try? context.save()
        return g
    }

    /// 删除：训练日里已加入的动作保留，变成普通动作
    static func delete(_ group: ExerciseGroup, plans: [WorkoutPlan], context: ModelContext) {
        for plan in plans {
            var days = plan.days
            var any = false
            for i in days.indices where days[i].unlinkGroup(group.uid) { any = true }
            if any { plan.days = days }
        }
        context.delete(group)
        try? context.save()
    }

    /// 复制一份（名称加「副本」），不关联原来用到的训练日
    @discardableResult
    static func duplicate(_ group: ExerciseGroup, context: ModelContext) -> ExerciseGroup {
        let copy = ExerciseGroup(name: group.name + " 副本", note: group.note, items: group.items)
        context.insert(copy)
        try? context.save()
        return copy
    }

    /// 从训练日存为动作组（没插入数据库，在编辑页里保存）：动作和安排原样复制
    static func draft(from day: PlanDay) -> ExerciseGroup {
        ExerciseGroup(name: day.title, items: day.exercises.map {
            var e = $0.ungrouped
            e.id = UUID()
            return e
        })
    }
}

/// 计划里的动作 → 训练中的动作（开始训练、训练中加动作组共用）
@MainActor
enum PlanSessionBuilder {
    static func exercises(from plan: [PlanExercise], sessions: [WorkoutSession]) -> [SessionExercise] {
        plan.compactMap { (pe: PlanExercise) -> SessionExercise? in
            // 计划里选了变体：训练里带上（旧计划里的变体全名也解析出来）
            guard let ex = ExerciseLibrary.named(pe.name)?.withVariant(pe.effectiveVariant) else { return nil }
            // 左右记录方式按计划（计划没单独设 = 按动作记住的 / 动作库默认），上次的组按这个方式带入
            var se = build(pe, ex, mode: pe.sideMode, sessions: sessions)
            se.planExerciseID = pe.id
            return se
        }
    }

    private static func build(_ pe: PlanExercise, _ ex: Exercise, mode: SideMode, sessions: [WorkoutSession]) -> SessionExercise {
        var se = build(pe, ex, sessions: sessions)
        se.sideMode = mode
        return se
    }

    private static func build(_ pe: PlanExercise, _ ex: Exercise, sessions: [WorkoutSession]) -> SessionExercise {
        if pe.sets > 0 {
            let type = WatchRecordType(rawValue: ex.recordType.rawValue) ?? .weightReps
            var plan = pe.plannedSets
            // 非常规训练方式：旧计划（没有逐组表）按计划重量排各组；各组都没填重量时按历史预测各组重量。
            // 逐组表里填了重量就按表
            if pe.scheme != .straight, ex.recordType == .weightReps,
               pe.setPlans == nil || !plan.contains(where: { $0.plannedWeight != nil }) {
                let r = max(plan.first(where: { $0.kind == .working })?.plannedReps ?? 0, 1)
                let n = max(plan.filter { $0.kind == .working }.count, 1)
                let base = pe.setPlans == nil ? pe.plannedWeightKg : nil
                let generated = SchemePlanner.sets(for: ex, scheme: pe.scheme, reps: r, sets: n, base: base,
                                                   baseEntry: base == nil ? nil : pe.plannedWeightEntry, sessions: sessions)
                if generated.contains(where: { $0.weight > 0 }) {
                    plan = generated.map {
                        PlannedSet(kind: WatchSetKind(rawValue: $0.kind.rawValue) ?? .working,
                                   weightKg: $0.weight, weightEntry: $0.weightEntry, reps: $0.reps)
                    }
                }
            }
            // 上次（同一变体优先）完成的组：计划这一组没填的数值按上次同一组
            let last = (SessionStore.history(of: ex.name, in: sessions, variant: .only(ex.pickedVariant)).first
                        ?? SessionStore.history(of: ex.name, in: sessions).first)?.exercise
            let hints = PlannedSet.hints(plan: plan, previous: last?.doneSets ?? [],
                                             kindOf: { WatchSetKind(rawValue: $0.kind.rawValue) ?? .working }, recordType: type)
            // 逐组计划原样带入：组数、组类型按计划；每组数值 = 计划这一组 → 上次同一组。
            // 训练页（SessionHints.prepare）把这些数值变成灰色参考值，不当作已填
            let same = PlannedSet.sameSets(plan: plan, previous: last?.doneSets ?? [],
                                           kindOf: { WatchSetKind(rawValue: $0.kind.rawValue) ?? .working })
            var se = SessionExercise(exercise: ex, sets: plan.indices.map { i in
                var s = WorkoutSet(kind: SetKind(rawValue: plan[i].kind.rawValue) ?? .working)
                if let h = hints[i] { s.setValues(from: h) }
                // 上次同一组的右侧（连同输入原值）；换成新方式用不上的右侧数据由 sideMode 去掉
                if let p = same[i], p.hasSides, ex.recordType != .distanceTime {
                    if ex.recordType == .weightReps { s.copyRightWeight(from: p) }
                    s.rightReps = p.rightReps
                    s.rightSeconds = p.rightSeconds
                }
                // 计划这一组填了重量：两侧都按计划
                if let w = plan[i].plannedWeight, s.rightWeight != nil {
                    s.rightWeight = w; s.rightWeightEntry = WeightAmount.valid(plan[i].weightEntry, for: w)
                }
                return s
            })
            se.restSeconds = pe.restSeconds
            if pe.scheme != .straight, ex.recordType == .weightReps { se.scheme = pe.scheme }
            return se
        }
        // 有氧/拉伸：一组，按计划时长；计划没写时长（滚动计划的附加有氧）就带上次的，没有上次就留空
        if pe.durationMinutes <= 0 {
            let last = SessionStore.history(of: ex.name, in: sessions).first?.exercise.doneSets.first
            return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: last?.seconds ?? 0, distanceKm: last?.distanceKm ?? 0)])
        }
        return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: pe.durationMinutes * 60)])
    }
}

/// 计划 / 动作组里加动作时预填的重量：同一动作、同一变体最近一次实际做的重量（正式组里最重的）；没有就留空
@MainActor
enum PlanWeightPrefill {
    /// 最近一次的重量（公斤）连同当时输入的原值（数值 + 单位；旧数据为 nil）
    static func lastWeight(name: String, variant: String?, sessions: [WorkoutSession]) -> PrefillWeight? {
        guard PlanExercise.weightApplies(name),
              let last = SessionStore.history(of: name, in: sessions, variant: .only(variant)).first else { return nil }
        let sets = last.exercise.doneSets.filter { !$0.isWarmup }
        var best: PrefillWeight?
        for s in sets.isEmpty ? last.exercise.doneSets : sets {
            for side in s.isUnilateral || s.rightWeight != nil ? BodySide.allCases : [.left] where s.weight(side) > (best?.kg ?? 0) {
                best = PrefillWeight(kg: s.weight(side), entry: s.weightEntry(side))
            }
        }
        return best
    }

    static func lastWeight(for e: Exercise, sessions: [WorkoutSession]) -> PrefillWeight? {
        lastWeight(name: e.name, variant: e.pickedVariant, sessions: sessions)
    }

    /// 编辑页里没有 @Query 时按需取（只取已结束的训练）
    static func lastWeight(for e: Exercise, context: ModelContext) -> PrefillWeight? {
        guard PlanExercise.weightApplies(e.name) else { return nil }
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        return lastWeight(for: e, sessions: sessions)
    }

    static func lastWeightKg(name: String, variant: String?, sessions: [WorkoutSession]) -> Double? {
        lastWeight(name: name, variant: variant, sessions: sessions)?.kg
    }
    static func lastWeightKg(for e: Exercise, sessions: [WorkoutSession]) -> Double? { lastWeight(for: e, sessions: sessions)?.kg }
}

/// 预填的重量：公斤 + 输入原值（旧数据没有原值 = nil）
struct PrefillWeight: Hashable {
    var kg: Double
    var entry: WeightAmount?
}
