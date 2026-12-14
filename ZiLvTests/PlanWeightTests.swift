import XCTest
import SwiftData
@testable import ZiLv

/// 计划 / 动作组里的计划重量：预填上次、没有留空、旧数据解码、开始训练的优先级、动作组同步、单位换算
@MainActor
final class PlanWeightTests: XCTestCase {
    private static let keys = [WeightUnit.defaultsKey, WeightUnit.bodyKey, WeightUnit.trainingKey, WeightUnit.exerciseKey]
        + WeightEquipmentGroup.allCases.map { WeightUnit.equipmentKeyPrefix + $0.rawValue }
        + WeightEquipmentGroup.allCases.flatMap { g in WeightUnit.allCases.map { WeightStep.key(g, $0) } }
        + WeightUnit.allCases.map { WeightStep.key(nil, $0) }
    private var saved: [String: Any] = [:]
    override func setUp() {
        saved = [:]
        for k in Self.keys { if let v = UserDefaults.standard.object(forKey: k) { saved[k] = v } }
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
        WeightUnit.setTraining(.kg)
    }
    override func tearDown() {
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.standard.set(v, forKey: k) }
    }

    private func session(_ daysAgo: Int, _ items: [SessionExercise]) -> WorkoutSession {
        let d = Date().addingTimeInterval(Double(-daysAgo) * 86400)
        let s = WorkoutSession(title: "t", exercises: items, startedAt: d)
        s.endedAt = d.addingTimeInterval(3600)
        return s
    }

    private func done(_ name: String, variant: String? = nil, _ sets: [WorkoutSet]) -> SessionExercise {
        SessionExercise(exercise: ExerciseLibrary.named(name)!.withVariant(variant), sets: sets)
    }

    private func item(_ name: String, sets: Int = 3, reps: String = "8", kg: Double? = nil) -> PlanExercise {
        let e = ExerciseLibrary.named(name)!
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: sets,
                              reps: reps, durationMinutes: 0, restSeconds: 90, tip: "")
        pe.weightKg = kg
        return pe
    }

    // MARK: - 预填

    func testPrefillUsesLastActualWeightOfSameVariant() throws {
        let bench = ExerciseLibrary.named("卧推")!
        let old = session(5, [done("卧推", [WorkoutSet(weight: 50, reps: 8, done: true)])])
        let last = session(1, [done("卧推", [WorkoutSet(kind: .warmup, weight: 80, reps: 3, done: true),
                                              WorkoutSet(weight: 62.5, reps: 8, done: true),
                                              WorkoutSet(weight: 60, reps: 8, done: true),
                                              WorkoutSet(weight: 100, reps: 1, done: false)])])
        let wide = session(0, [done("卧推", variant: "宽距", [WorkoutSet(weight: 70, reps: 5, done: true)])])
        let sessions = [old, last, wide]
        // 标准卧推：最近一次的正式组里最重的（不算热身组、没完成的组；不拿宽距变体的）
        XCTAssertEqual(PlanWeightPrefill.lastWeightKg(for: bench, sessions: sessions), 62.5)
        XCTAssertEqual(PlanWeightPrefill.lastWeightKg(for: bench.withVariant("宽距"), sessions: sessions), 70)

        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [])
        day.appendExercise(bench, lastWeight: PlanWeightPrefill.lastWeight(for: bench, sessions: sessions))
        XCTAssertEqual(day.exercises[0].weightKg, 62.5)
        XCTAssertEqual(day.exercises[0].plannedWeightKg, 62.5)

        let draft = GroupDraftItem(exercise: bench, lastWeight: PrefillWeight(kg: 62.5))
        XCTAssertEqual(draft.pe.weightKg, 62.5)
        XCTAssertTrue(draft.usesWeight)
    }

    func testPrefillEmptyWithoutHistoryOrForNonWeightExercises() throws {
        let squat = ExerciseLibrary.named("深蹲")!
        let other = session(1, [done("卧推", [WorkoutSet(weight: 60, reps: 8, done: true)])])
        XCTAssertNil(PlanWeightPrefill.lastWeightKg(for: squat, sessions: [other]))
        XCTAssertNil(PlanWeightPrefill.lastWeightKg(for: squat, sessions: []))
        // 只有宽距的记录：标准不拿变体的
        let wide = session(1, [done("卧推", variant: "宽距", [WorkoutSet(weight: 70, reps: 5, done: true)])])
        XCTAssertNil(PlanWeightPrefill.lastWeightKg(for: ExerciseLibrary.named("卧推")!, sessions: [wide]))

        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [])
        day.appendExercise(squat)
        XCTAssertNil(day.exercises[0].weightKg, "没有历史：留空，不给建议值")
        XCTAssertNil(GroupDraftItem(exercise: squat).pe.weightKg)
        XCTAssertFalse(day.exercises[0].prescription.contains("kg"))

        // 自重、计时、有氧不用重量：就算传了也不存
        for name in ["俯卧撑", "平板支撑", "跑步"] {
            let e = ExerciseLibrary.named(name)!
            XCTAssertNil(PlanWeightPrefill.lastWeightKg(for: e, sessions: [session(1, [done(name, [WorkoutSet(weight: 10, reps: 10, seconds: 60, done: true)])])]), name)
            day.appendExercise(e, lastWeight: PrefillWeight(kg: 10))
            XCTAssertNil(day.exercises.last!.weightKg, name)
            XCTAssertFalse(day.exercises.last!.usesWeight, name)
            XCTAssertNil(GroupDraftItem(exercise: e, lastWeight: PrefillWeight(kg: 10)).pe.weightKg, name)
        }
    }

    // MARK: - 旧数据与保存

    func testOldDataDecodesWithoutWeightAndRoundTrips() throws {
        let json = """
        [{"id":"\(UUID().uuidString)","name":"卧推","categoryRaw":"strength","met":5,"sets":3,"reps":"8-12",
          "durationMinutes":10,"restSeconds":90,"tip":""}]
        """
        let old = try JSONDecoder().decode([PlanExercise].self, from: Data(json.utf8))
        XCTAssertNil(old[0].weightKg)
        XCTAssertEqual(old[0].prescription, "3 × 10次 · 休息 90 秒", "旧数据「8-12」按 10 次显示")

        let pe = item("卧推", kg: 60)
        let back = try JSONDecoder().decode(PlanExercise.self, from: JSONEncoder().encode(pe))
        XCTAssertEqual(back.weightKg, 60)
        XCTAssertEqual(back.prescription, "3 × 60kg×8 · 休息 90 秒")

        let g = ExerciseGroup(name: "推", items: [pe])
        XCTAssertEqual(g.items[0].weightKg, 60, "动作组里也存重量")
    }

    func testGroupDraftFinalizedDropsWeightWhenNotBySetsOrZero() {
        var d = GroupDraftItem(item("卧推", kg: 60))
        XCTAssertEqual(d.finalized.weightKg, 60)
        d.pe.weightKg = 0
        XCTAssertNil(d.finalized.weightKg)
        d.pe.weightKg = 60
        d.bySets = false
        d.pe.durationMinutes = 10
        XCTAssertNil(d.finalized.weightKg)
        // 重量没填不影响能否保存
        var empty = GroupDraftItem(item("卧推"))
        empty.pe.weightKg = nil
        XCTAssertTrue(empty.isComplete)
        XCTAssertTrue(ExerciseGroupStore.isComplete(empty.finalized))
    }

    func testSaveAsGroupFromDayKeepsWeights() {
        let day = PlanDay(weekdayIndex: 0, title: "推", focus: "", isRest: false, exercises: [item("卧推", kg: 60), item("深蹲")])
        let draft = ExerciseGroupStore.draft(from: day)
        XCTAssertEqual(draft.items.map(\.weightKg), [60, nil])
    }

    // MARK: - 开始训练：计划重量 > 上次 > 空

    func testBuilderPriorityPlannedThenLastThenEmpty() throws {
        let last = session(1, [done("卧推", [WorkoutSet(kind: .warmup, weight: 40, reps: 10, done: true),
                                              WorkoutSet(weight: 60, reps: 8, done: true),
                                              WorkoutSet(weight: 60, reps: 7, done: true)])])
        // 参考值（灰色，不当作已填）：组数按计划；计划重量 > 上次同一组 > 没有
        let planned = PlanSessionBuilder.exercises(from: [item("卧推", kg: 65)], sessions: [last])[0]
        XCTAssertEqual(planned.sets.map(\.hint?.weight), [65, 65, 65])
        XCTAssertEqual(planned.sets.map(\.kind), [.working, .working, .working], "组数和类型按计划")
        XCTAssertEqual(planned.sets.map(\.weight), [0, 0, 0])
        // 没填计划重量：按上次同一正式组（上次只有 2 个正式组：第 3 组用最后一个）
        let fromLast = PlanSessionBuilder.exercises(from: [item("卧推")], sessions: [last])[0]
        XCTAssertEqual(fromLast.sets.map(\.hint?.weight), [60, 60, 60])
        XCTAssertEqual(fromLast.sets.map(\.hint?.reps), [8, 8, 8], "次数按计划")
        // 没有历史：计划重量；都没有：没有重量参考
        let plannedOnly = PlanSessionBuilder.exercises(from: [item("深蹲", sets: 3, reps: "5", kg: 100)], sessions: [last])[0]
        XCTAssertEqual(plannedOnly.sets.map(\.hint), Array(repeating: SetHint(weight: 100, reps: 5), count: 3))
        let empty = PlanSessionBuilder.exercises(from: [item("深蹲", sets: 2, reps: "5")], sessions: [last])[0]
        XCTAssertEqual(empty.sets.map(\.hint?.weight), [nil, nil])
        // 训练方式（递减金字塔等，旧计划）：按计划重量排各组，第一组就是计划重量
        var pyramid = item("深蹲", sets: 3, reps: "8", kg: 80)
        pyramid.scheme = .pyramidDown
        let p = PlanSessionBuilder.exercises(from: [pyramid], sessions: [])[0]
        XCTAssertEqual(p.sets.first?.hint?.weight, 80)
        XCTAssertTrue(p.sets.allSatisfy { ($0.hint?.weight ?? 0) > 0 && ($0.hint?.weight ?? 0) <= 80 })
    }

    func testWatchInitialSetsUsePlannedWeight() throws {
        var pe = item("卧推", kg: 65)
        pe.reps = "8"
        let w = try XCTUnwrap(WatchPayloadMapper.exercise(pe))
        XCTAssertEqual(w.plannedWeight, 65)
        let prev = [WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true), WatchSetDTO(weight: 60, reps: 8, done: true)]
        XCTAssertEqual(w.initialSets(previous: prev).map(\.hint?.weight), [65, 65, 65])
        XCTAssertEqual(w.initialSets(previous: []).map(\.hint?.weight), [65, 65, 65])
        // 没填：按上次同一正式组
        let w2 = try XCTUnwrap(WatchPayloadMapper.exercise(item("卧推")))
        XCTAssertNil(w2.plannedWeight)
        XCTAssertEqual(w2.initialSets(previous: prev).map(\.hint?.weight), [60, 60, 60])
        // 旧版本的手表数据（没有这个键）能解码
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(w)) as? [String: Any])
        json.removeValue(forKey: "plannedWeight")
        let old = try JSONDecoder().decode(WatchPlanExercise.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.plannedWeight)
    }

    // MARK: - 动作组同步

    func testGroupSyncCarriesWeightAndKeepsDayOverride() {
        let gid = UUID()
        let old = [item("卧推", kg: 60), item("深蹲", kg: 100)]
        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [])
        day.appendGroup(id: gid, name: "组", items: old)
        // 这一天单独把深蹲改成 105
        day.exercises[1].weightKg = 105
        // 动作组把卧推改成 62.5，深蹲没改
        let new = [item("卧推", kg: 62.5), item("深蹲", kg: 100)]
        XCTAssertTrue(day.syncGroup(id: gid, name: "组", old: old, new: new))
        XCTAssertEqual(day.exercises.map(\.weightKg), [62.5, 105])
        // 动作组再改深蹲：用动作组的
        let newer = [item("卧推", kg: 62.5), item("深蹲", kg: 110)]
        day.syncGroup(id: gid, name: "组", old: new, new: newer)
        XCTAssertEqual(day.exercises.map(\.weightKg), [62.5, 110])
        // 清掉重量也同步
        let cleared = [item("卧推"), item("深蹲", kg: 110)]
        day.syncGroup(id: gid, name: "组", old: newer, new: cleared)
        XCTAssertEqual(day.exercises.map(\.weightKg), [nil, 110])
    }

    // MARK: - 单位

    func testKgLbDisplayConversionAndSteps() {
        XCTAssertNil(PlanWeightRow.display(nil, .kg))
        XCTAssertNil(PlanWeightRow.display(0, .lb))
        XCTAssertEqual(PlanWeightRow.display(60, .kg), 60)
        XCTAssertEqual(PlanWeightRow.display(61.235, .lb), 135)
        XCTAssertEqual(PlanWeightRow.kg(fromDisplay: 135, .lb), 135 * 0.45359237, "精确换算，不再取整到 0.001 kg")
        XCTAssertNil(PlanWeightRow.kg(fromDisplay: 0, .kg))
        XCTAssertNil(PlanWeightRow.kg(fromDisplay: nil, .kg))
        // ＋/−：按器械的动态步长；从空开始加一档，减到 0 = 没填
        XCTAssertEqual(PlanWeightRow.stepped(nil, by: 1, unit: .kg, group: .barbell), WeightAmount(value: 2.5, unit: .kg))
        XCTAssertEqual(PlanWeightRow.stepped(60, by: 1, unit: .kg, group: .barbell), WeightAmount(value: 62.5, unit: .kg))
        XCTAssertEqual(PlanWeightRow.stepped(20, by: 1, unit: .kg, group: .dumbbell), WeightAmount(value: 22.5, unit: .kg))
        XCTAssertNil(PlanWeightRow.stepped(2.5, by: -1, unit: .kg, group: .barbell))
        // 按显示单位加减，记下数值 + 单位（140 lb），公斤精确换算
        let up = PlanWeightRow.stepped(61.235, by: 1, unit: .lb, group: .barbell)
        XCTAssertEqual(up, WeightAmount(value: 140, unit: .lb))
        XCTAssertEqual(up?.kg, PlanWeightRow.kg(fromDisplay: 140, .lb))
        // 有原值：同单位从原值加减（45 lb → 50 lb），不受换算影响
        let e45 = WeightAmount(value: 45, unit: .lb)
        XCTAssertEqual(PlanWeightRow.display(e45.kg, .lb, entry: e45), 45)
        XCTAssertEqual(PlanWeightRow.stepped(e45.kg, entry: e45, by: 1, unit: .lb, group: .barbell), WeightAmount(value: 50, unit: .lb))
        XCTAssertEqual(PlanWeightRow.display(e45.kg, .kg, entry: e45), 20.41, "另一单位换算后取到 0.01")

        WeightUnit.setTraining(.lb)
        let pe = item("卧推", kg: 61.235)
        XCTAssertEqual(pe.weightUnit, .lb)
        XCTAssertEqual(pe.prescription, "3 × 135lb×8 · 休息 90 秒")
    }
}
