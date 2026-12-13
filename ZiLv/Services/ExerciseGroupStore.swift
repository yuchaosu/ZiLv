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

    /// 安排填完整了没有：按组要有组数和每组次数 / 时间，按时长要有分钟数
    static func isComplete(_ e: PlanExercise) -> Bool {
        e.sets > 0 ? !e.reps.trimmingCharacters(in: .whitespaces).isEmpty : e.durationMinutes > 0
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
            return build(pe, ex, mode: pe.sideMode, sessions: sessions)
        }
    }

    private static func build(_ pe: PlanExercise, _ ex: Exercise, mode: SideMode, sessions: [WorkoutSession]) -> SessionExercise {
        var se = build(pe, ex, sessions: sessions)
        se.sideMode = mode
        return se
    }

    private static func build(_ pe: PlanExercise, _ ex: Exercise, sessions: [WorkoutSession]) -> SessionExercise {
        if pe.sets > 0 {
            let reps = Int(pe.reps.prefix { $0.isNumber }) ?? 0
            if pe.scheme != .straight, ex.recordType == .weightReps {
                // 计划里填了重量：按它排各组；没填按历史预测
                var se = SessionExercise(exercise: ex, sets: SchemePlanner.sets(for: ex, scheme: pe.scheme, reps: max(reps, 1),
                                                                                 sets: pe.sets, base: pe.plannedWeightKg,
                                                                                 baseEntry: pe.plannedWeightEntry, sessions: sessions))
                se.restSeconds = pe.restSeconds
                se.scheme = pe.scheme
                return se
            }
            // 有上次记录：按上次实际做的组（组数、热身 / 递减等类型、重量、次数），可以直接改
            if let last = (SessionStore.history(of: ex.name, in: sessions, variant: .only(ex.pickedVariant)).first
                            ?? SessionStore.history(of: ex.name, in: sessions).first)?.exercise {
                // 每侧的重量连同输入原值（数值 + 单位）一起带入；换成新方式用不上的右侧数据由 sideMode 去掉
                var se = SessionExercise(exercise: ex, sets: last.doneSets.map { p in
                    WorkoutSet(kind: p.kind, weight: p.weight, reps: p.reps, seconds: p.seconds, distanceKm: p.distanceKm,
                               rightWeight: p.rightWeight, rightReps: p.rightReps, rightSeconds: p.rightSeconds,
                               weightEntry: WeightAmount.valid(p.weightEntry, for: p.weight),
                               rightWeightEntry: p.rightWeight.flatMap { WeightAmount.valid(p.rightWeightEntry, for: $0) })
                })
                // 计划里填了重量：正式组 / 力竭组用计划重量（热身、递减组仍按上次）
                if let w = pe.plannedWeightKg { applyPlannedWeight(w, entry: pe.plannedWeightEntry, to: &se) }
                se.restSeconds = pe.restSeconds
                return se
            }
            // 没有上次记录：重量用计划重量，没填就空着
            var se = SessionExercise(exercise: ex, sets: (0..<pe.sets).map { _ in
                WorkoutSet(weight: pe.plannedWeightKg ?? 0, reps: reps, weightEntry: pe.plannedWeightEntry)
            })
            se.restSeconds = pe.restSeconds
            if ex.recordType == .time {
                se.sets = se.sets.map { var s = $0; s.reps = 0; s.seconds = Double(reps); return s }
            }
            return se
        }
        // 有氧/拉伸：一组，按计划时长；计划没写时长（滚动计划的附加有氧）就带上次的，没有上次就留空
        if pe.durationMinutes <= 0 {
            let last = SessionStore.history(of: ex.name, in: sessions).first?.exercise.doneSets.first
            return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: last?.seconds ?? 0, distanceKm: last?.distanceKm ?? 0)])
        }
        return SessionExercise(exercise: ex, sets: [WorkoutSet(seconds: pe.durationMinutes * 60)])
    }

    /// 计划重量覆盖正式组 / 力竭组（单侧组两侧都用计划重量）
    static func applyPlannedWeight(_ kg: Double, entry: WeightAmount? = nil, to se: inout SessionExercise) {
        let e = WeightAmount.valid(entry, for: kg)
        for i in se.sets.indices where se.sets[i].kind == .working || se.sets[i].kind == .failure {
            se.sets[i].setWeight(kg: kg, entry: e)
            if se.sets[i].rightWeight != nil { se.sets[i].rightWeight = kg; se.sets[i].rightWeightEntry = e }
        }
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
