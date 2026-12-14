import XCTest
import SwiftUI
import SwiftData
@testable import ZiLv

/// 重量「原样保存输入的数值 + 单位」：精确换算、来回切换单位不丢精度、旧数据迁移、复制 / 预填 / 手表 / 备份都带上原值
@MainActor
final class WeightPrecisionTests: XCTestCase {
    private static let keys = [WeightUnit.defaultsKey, WeightUnit.bodyKey, WeightUnit.trainingKey, WeightUnit.exerciseKey]
        + WeightEquipmentGroup.allCases.map { WeightUnit.equipmentKeyPrefix + $0.rawValue }
    private var saved: [String: Any] = [:]
    override func setUp() {
        saved = [:]
        for k in Self.keys { if let v = UserDefaults.standard.object(forKey: k) { saved[k] = v } }
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
        WeightUnit.setTraining(.kg)
        WeightUnit.setBody(.kg)
    }
    override func tearDown() {
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.standard.set(v, forKey: k) }
    }

    private func entered(_ v: Double, _ u: WeightUnit, reps: Int = 5, done: Bool = true) -> WorkoutSet {
        var s = WorkoutSet(reps: reps, done: done)
        s.setWeight(v, in: u)
        return s
    }

    // MARK: - 精确系数

    func testExactFactorBothDirections() {
        XCTAssertEqual(WeightUnit.kgPerLb, 0.45359237)
        XCTAssertEqual(WeightUnit.lb.toKg(1), 0.45359237)
        XCTAssertEqual(WeightUnit.lb.fromKg(0.45359237), 1)
        XCTAssertEqual(WeightUnit.lb.toKg(135), 135 * 0.45359237, "不再取整到 0.001 kg")
        XCTAssertEqual(WeightUnit.lb.kgFromInput(135), 135 * 0.45359237)
        XCTAssertEqual(WeightUnit.lb.fromKg(100), 100 / 0.45359237)
        XCTAssertEqual(WeightUnit.kg.toKg(22.5), 22.5)
        for v in [1.0, 45, 135, 225, 315, 2.5, 0.1] {
            XCTAssertEqual(WeightUnit.lb.fromKg(WeightUnit.lb.toKg(v)), v, accuracy: 1e-12)
        }
    }

    // MARK: - 来回切换单位

    func testRoundTripAcrossUnitTogglesShowsOriginal() {
        let cases: [(Double, WeightUnit, String, String)] = [
            (45, .lb, "45", "20.4"), (135, .lb, "135", "61.2"), (102.5, .kg, "102.5", "226"), (22.5, .kg, "22.5", "49.6"),
        ]
        for (v, u, same, other) in cases {
            let s = entered(v, u)
            let before = s
            var unit = u
            for _ in 0..<7 {
                unit = unit.toggled
                XCTAssertEqual(s.weightText(in: unit, space: false), (unit == u ? same : other) + unit.symbol, "\(v) \(u)")
            }
            unit = unit.toggled   // 偶数次切回原单位
            XCTAssertEqual(unit, u)
            XCTAssertEqual(s.weightText(in: u), "\(same) \(u.symbol)")
            XCTAssertEqual(s.displayWeight(in: u), v, "输入框显示原值")
            XCTAssertEqual(s, before, "切换单位不改存的数据")
            XCTAssertEqual(s.weight, u.toKg(v), "公斤缓存 = 精确换算")
        }
        // 另一单位输入框取到 0.01
        XCTAssertEqual(entered(45, .lb).displayWeight(in: .kg), 20.41)
        XCTAssertEqual(entered(102.5, .kg).displayWeight(in: .lb), 225.97)
    }

    func testKeepsUserPrecisionInSameUnit() {
        XCTAssertEqual(entered(61.25, .kg).weightText(in: .kg), "61.25 kg", "1.25 kg 小片不被取整成 61.3")
        XCTAssertEqual(entered(22.25, .lb).weightText(in: .lb), "22.25 lb")
        XCTAssertEqual(entered(61.25, .kg).weightText(in: .lb), "135 lb")
        // 没有原值的旧数据：照旧换算取到 0.1
        XCTAssertEqual(WorkoutSet(weight: 61.25, reps: 1).weightText(in: .kg), "61.3 kg")
    }

    func testStaleEntryIsIgnoredWhenKgChangedElsewhere() {
        var s = entered(45, .lb)
        s.weight = 30   // 别的代码只改了公斤
        XCTAssertNil(s.weightEntry(.left))
        XCTAssertEqual(s.weightText(in: .lb), "66.1 lb")
        XCTAssertEqual(s.weightText(in: .kg), "30 kg")
    }

    func testUnilateralRightSideKeepsOwnEntry() {
        var s = entered(45, .lb)
        s.setWeight(40, in: .lb, .right)
        s.rightReps = 6
        XCTAssertEqual(s.weightText(.right, in: .lb), "40 lb")
        XCTAssertEqual(s.weight(.right), WeightUnit.lb.toKg(40))
        XCTAssertEqual(s.summary(.weightReps, unit: .lb), "左45lb×5 右40lb×6")
        // 右侧改回与左侧相同 = 不单独记
        s.setWeight(45, in: .lb, .right)
        XCTAssertNil(s.rightWeight)
        XCTAssertNil(s.rightWeightEntry)
        XCTAssertEqual(s.weightText(.right, in: .lb), "45 lb")
        s.clearRightSide()
        XCTAssertNil(s.rightWeightEntry)
    }

    func testEditingBindingStoresValueAndUnit() {
        var kg = 0.0
        var entry: WeightAmount?
        let b = Binding(get: { kg }, set: { kg = $0 }).inWeightUnit(.lb, entry: Binding(get: { entry }, set: { entry = $0 }))
        b.wrappedValue = 135
        XCTAssertEqual(entry, WeightAmount(value: 135, unit: .lb))
        XCTAssertEqual(kg, 135 * 0.45359237)
        XCTAssertEqual(b.wrappedValue, 135)
        // 换个单位看：换算显示；在 kg 下改 = 记成 kg
        let k = Binding(get: { kg }, set: { kg = $0 }).inWeightUnit(.kg, entry: Binding(get: { entry }, set: { entry = $0 }))
        XCTAssertEqual(k.wrappedValue, 61.23)
        k.wrappedValue = k.wrappedValue + 2.5
        XCTAssertEqual(entry?.unit, .kg)
        XCTAssertEqual(entry?.value ?? 0, 63.73, accuracy: 1e-9)
        XCTAssertEqual(kg, entry?.value ?? 0, "按公斤输入：公斤 = 原值")
    }

    // MARK: - 计算用精确公斤

    func testVolumeAnd1RMUseExactKg() {
        let s = entered(135, .lb, reps: 5)
        XCTAssertEqual(s.volume, 135 * 0.45359237 * 5, accuracy: 1e-9)
        XCTAssertEqual(s.estimated1RM, 135 * 0.45359237 * (1 + 5.0 / 30), accuracy: 1e-9)
        let e = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [s, entered(100, .kg, reps: 3)])
        XCTAssertEqual(e.volume, 135 * 0.45359237 * 5 + 300, accuracy: 1e-9)
        let stat = ProgressionAdvisor.stat([s])
        XCTAssertEqual(stat?.topWeight, 135 * 0.45359237)
    }

    func testProgressionAdviceCarriesEnteredUnit() throws {
        let history = [[entered(135, .lb, reps: 12), entered(135, .lb, reps: 12)],
                       [entered(135, .lb, reps: 12), entered(135, .lb, reps: 12)]]
        let a = try XCTUnwrap(ProgressionAdvisor.advise(history: history, goal: .gainMuscle, recordType: .weightReps,
                                                        group: .barbell, unit: .lb))
        XCTAssertEqual(a.kind, .addWeight)
        XCTAssertEqual(a.weightEntry, WeightAmount(value: 140, unit: .lb))
        XCTAssertEqual(a.weight, WeightUnit.lb.toKg(140))
        var sets = [WorkoutSet(weight: 61, reps: 8)]
        ProgressionAdvisor.apply(a, to: &sets)
        XCTAssertEqual(sets[0].weightText(in: .lb), "140 lb")
    }

    // MARK: - 旧数据

    func testOldKgOnlyDataDecodes() throws {
        let set = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":61.235,"reps":8,"seconds":0,"distanceKm":0,"done":true}"#
        let s = try JSONDecoder().decode(WorkoutSet.self, from: Data(set.utf8))
        XCTAssertNil(s.weightEntry)
        XCTAssertNil(s.rightWeightEntry)
        XCTAssertEqual(s.weightText(in: .lb), "135 lb", "旧数据（按 135 lb 取整存的 61.235 kg）照旧显示")
        XCTAssertEqual(s.weightText(in: .kg), "61.2 kg")
        let back = try JSONDecoder().decode(WorkoutSet.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)

        let plan = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"卧推","categoryRaw":"strength","met":5,"sets":3,"reps":"8","durationMinutes":10,"restSeconds":90,"tip":"","weightKg":60}"#
        let pe = try JSONDecoder().decode(PlanExercise.self, from: Data(plan.utf8))
        XCTAssertEqual(pe.plannedWeightKg, 60)
        XCTAssertNil(pe.plannedWeightEntry)

        let dto = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":60,"reps":8,"seconds":0,"distanceKm":0,"done":false}"#
        XCTAssertNil(try JSONDecoder().decode(WatchSetDTO.self, from: Data(dto.utf8)).weightEntry)

        // 新数据带原值
        var ne = pe
        ne.setPlannedWeight(kg: WeightUnit.lb.toKg(135), entry: WeightAmount(value: 135, unit: .lb))
        let ne2 = try JSONDecoder().decode(PlanExercise.self, from: JSONEncoder().encode(ne))
        XCTAssertEqual(ne2.plannedWeightEntry, WeightAmount(value: 135, unit: .lb))
    }

    func testWatchPayloadBackwardCompatible() throws {
        // 旧版本的计划动作：只有 plannedWeight（公斤）
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"卧推","recordType":"weightReps","sets":3,"reps":8,"seconds":0,"restSeconds":90,"met":5,"isStrength":true,"weightStep":2.5,"healthActivityRaw":20,"prescription":"","plannedWeight":60}"#
        let o = try XCTUnwrap(WatchCoding.decode(WatchPlanExercise.self, from: Data(old.utf8)))
        XCTAssertEqual(o.plannedWeight, 60)
        XCTAssertNil(o.plannedWeightEntry)
        XCTAssertEqual(o.initialSets(previous: []).map(\.hint?.weight), [60, 60, 60])
        // 旧版本 iPhone 发来的修改命令（没有 entry）
        let cmd = #"{"editSet":{"exercise":0,"set":1,"weight":62.5,"reps":6}}"#
        let c = try XCTUnwrap(WatchCoding.decode(WatchLiveCommand.self, from: Data(cmd.utf8)))
        XCTAssertEqual(c, .editSet(exercise: 0, set: 1, weight: 62.5, reps: 6, entry: nil))
        // 新命令带原值，往返不丢
        let a = WeightAmount(value: 135, unit: .lb)
        let n = WatchLiveCommand.editRemaining(exercise: 1, weight: a.kg, reps: 5, entry: a)
        XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(n)), n)
        // 新的组发给旧版本：多出来的键被忽略（这里用只认旧字段的结构模拟）
        struct OldDTO: Decodable { var weight: Double; var reps: Int }
        var d = WatchSetDTO(reps: 5); d.setWeight(45, in: .lb)
        let od = try JSONDecoder().decode(OldDTO.self, from: JSONEncoder().encode(d))
        XCTAssertEqual(od.weight, WeightUnit.lb.toKg(45))
    }

    // MARK: - 手表

    func testWatchSetConversionAndInitialSetsCarryEntry() throws {
        var s = entered(45, .lb)
        s.setWeight(40, in: .lb, .right); s.rightReps = 5
        let dto = WatchPayloadMapper.dto(s)
        XCTAssertEqual(dto.weightEntry, WeightAmount(value: 45, unit: .lb))
        XCTAssertEqual(dto.rightWeightEntry, WeightAmount(value: 40, unit: .lb))
        XCTAssertEqual(WatchPayloadMapper.workoutSet(dto), s)
        XCTAssertEqual(dto.summary(.weightReps, unit: .lb), "左45lb×5 右40lb×5")

        WeightUnit.setEquipmentOverride(.lb, for: .dumbbell)
        var pe = PlanExercise(from: ExerciseLibrary.named("哑铃推举")!)
        pe.sets = 2
        var w = try XCTUnwrap(WatchPayloadMapper.exercise(pe))
        XCTAssertEqual(w.unit, .lb)
        // 按上次（带原值）
        let prev = WatchPayloadMapper.dto(entered(45, .lb))
        XCTAssertEqual(w.initialSets(previous: [prev]).first?.hint?.weightEntry, WeightAmount(value: 45, unit: .lb))
        // 计划重量带原值
        pe.setPlannedWeight(kg: WeightUnit.lb.toKg(50), entry: WeightAmount(value: 50, unit: .lb))
        w = try XCTUnwrap(WatchPayloadMapper.exercise(pe))
        XCTAssertEqual(w.plannedWeightEntry, WeightAmount(value: 50, unit: .lb))
        let back = try XCTUnwrap(WatchCoding.decode(WatchPlanExercise.self, from: WatchCoding.encode(w)))
        let sets = back.initialSets(previous: [prev])
        XCTAssertEqual(sets[0].hint?.weightEntry, WeightAmount(value: 50, unit: .lb))
        XCTAssertEqual(sets[0].hint?.weight, WeightUnit.lb.toKg(50))
        // 用参考值后，表冠 / 加减：按显示单位从原值加一档
        var cur = sets[0]
        cur.adoptHint()
        XCTAssertEqual(cur.weightEntry, WeightAmount(value: 50, unit: .lb))
        cur.setWeight(cur.displayWeight(in: .lb) + WeightUnit.lb.fineStep, in: .lb)
        XCTAssertEqual(cur.weightText(in: .lb), "51 lb")
        XCTAssertEqual(cur.weight, WeightUnit.lb.toKg(51))
        WeightUnit.setEquipmentOverride(nil, for: .dumbbell)
    }

    func testPhoneMirrorEditCarriesEntry() {
        var ex = [SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(reps: 5), WorkoutSet(reps: 5)])]
        var end: Date?
        var total = 0.0
        let a = WeightAmount(value: 225, unit: .lb)
        PhoneSessionBridge.apply(.editRemaining(exercise: 0, weight: a.kg, reps: 5, entry: a), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].sets.map { $0.weightText(in: .lb) }, ["225 lb", "225 lb"])
        PhoneSessionBridge.apply(.editSet(exercise: 0, set: 1, weight: 100, reps: 3), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertNil(ex[0].sets[1].weightEntry, "旧命令没有原值")
        XCTAssertEqual(ex[0].sets[1].weight, 100)
    }

    // MARK: - 预填、计划 → 训练、动作组

    private func session(_ daysAgo: Int, _ items: [SessionExercise]) -> WorkoutSession {
        let d = Date().addingTimeInterval(Double(-daysAgo) * 86400)
        let s = WorkoutSession(title: "t", exercises: items, startedAt: d)
        s.endedAt = d.addingTimeInterval(3600)
        return s
    }

    func testPrefillCarriesUnit() throws {
        let bench = ExerciseLibrary.named("卧推")!
        let s = session(1, [SessionExercise(exercise: bench, sets: [entered(135, .lb), entered(130, .lb)])])
        let last = try XCTUnwrap(PlanWeightPrefill.lastWeight(for: bench, sessions: [s]))
        XCTAssertEqual(last.entry, WeightAmount(value: 135, unit: .lb))
        XCTAssertEqual(last.kg, WeightUnit.lb.toKg(135))
        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [])
        day.appendExercise(bench, lastWeight: last)
        XCTAssertEqual(day.exercises[0].plannedWeightEntry, WeightAmount(value: 135, unit: .lb))
        WeightUnit.setTraining(.lb)
        XCTAssertTrue(day.exercises[0].prescription.contains("135lb"))
        WeightUnit.setTraining(.kg)
        XCTAssertTrue(day.exercises[0].prescription.contains("61.2kg"))
        XCTAssertEqual(GroupDraftItem(exercise: bench, lastWeight: last).pe.weightEntry, WeightAmount(value: 135, unit: .lb), "动作组草稿（组数还没填）也带原值")
    }

    func testPlanToSessionBuilderCarriesEntry() throws {
        let bench = ExerciseLibrary.named("卧推")!
        var pe = PlanExercise(from: bench)
        pe.sets = 2; pe.reps = "8"
        pe.setPlannedWeight(kg: WeightUnit.lb.toKg(135), entry: WeightAmount(value: 135, unit: .lb))
        // 没有历史
        let fresh = PlanSessionBuilder.exercises(from: [pe], sessions: [])
        XCTAssertEqual(fresh[0].sets.map(\.hint?.weightEntry), [WeightAmount(value: 135, unit: .lb), WeightAmount(value: 135, unit: .lb)])
        // 有历史：计划这一组的重量（原值）优先；计划里的热身组没填重量时按上次热身组（原值）
        var warm = entered(45, .lb); warm.kind = .warmup
        let s = session(1, [SessionExercise(exercise: bench, sets: [warm, entered(130, .lb)])])
        pe.setPlannedSets([PlannedSet(kind: .warmup, reps: 10)] + pe.plannedSets)
        let built = PlanSessionBuilder.exercises(from: [pe], sessions: [s])
        XCTAssertEqual(built[0].sets.map(\.hint?.weightEntry), [WeightAmount(value: 45, unit: .lb), WeightAmount(value: 135, unit: .lb),
                                                               WeightAmount(value: 135, unit: .lb)])
        var first = built[0].sets[1]
        first.adoptHint()
        XCTAssertEqual(first.weight, WeightUnit.lb.toKg(135))
    }

    func testGroupSyncAndSaveAsGroupCarryEntry() {
        let bench = ExerciseLibrary.named("卧推")!
        var a = PlanExercise(from: bench)
        a.setPlannedWeight(kg: 60, entry: WeightAmount(value: 60, unit: .kg))
        var b = a
        b.setPlannedWeight(kg: WeightUnit.lb.toKg(135), entry: WeightAmount(value: 135, unit: .lb))
        XCTAssertNotEqual(a.prescriptionSignature, b.prescriptionSignature)
        let gid = UUID(), block = UUID()
        var item = a; item.groupID = gid; item.groupBlock = block; item.groupName = "组"
        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [item])
        day.syncGroup(id: gid, name: "组", old: [a], new: [b])
        XCTAssertEqual(day.exercises[0].plannedWeightEntry, WeightAmount(value: 135, unit: .lb))
        let g = ExerciseGroupStore.draft(from: day)
        XCTAssertEqual(g.items[0].plannedWeightEntry, WeightAmount(value: 135, unit: .lb), "存为动作组带原值")
    }

    // MARK: - 存储 / 备份

    func testPersistedModelsRoundTripEntries() throws {
        let c = try ModelContainer(for: WorkoutSession.self, WeightRecord.self, WorkoutRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let bench = ExerciseLibrary.named("卧推")!
        let s = session(1, [SessionExercise(exercise: bench, sets: [entered(135, .lb), entered(102.5, .kg)])])
        ctx.insert(s)
        let w = WeightRecord(entered: WeightAmount(value: 160.4, unit: .lb))
        ctx.insert(w)
        let r = WorkoutRecord(exerciseName: "卧推", category: .strength, durationMinutes: 10, met: 5, calories: 50,
                              sets: 3, reps: 5, weightKg: WeightUnit.lb.toKg(45))
        r.weightEntry = WeightAmount(value: 45, unit: .lb)
        ctx.insert(r)
        let old = WeightRecord(weightKg: 72.5)
        ctx.insert(old)
        try ctx.save()

        let sets = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutSession>()).first).exercises[0].sets
        XCTAssertEqual(sets.map { $0.weightEntry }, [WeightAmount(value: 135, unit: .lb), WeightAmount(value: 102.5, unit: .kg)])
        let ws = try ctx.fetch(FetchDescriptor<WeightRecord>())
        let wr = try XCTUnwrap(ws.first { $0.enteredValue != nil })
        XCTAssertEqual(wr.entry, WeightAmount(value: 160.4, unit: .lb))
        XCTAssertEqual(wr.weightKg, 160.4 * 0.45359237)
        WeightUnit.setBody(.lb)
        XCTAssertEqual(wr.text, "160.4 lb")
        WeightUnit.setBody(.kg)
        XCTAssertEqual(wr.text, "72.8 kg")
        XCTAssertNil(try XCTUnwrap(ws.first { $0.enteredValue == nil }).entry, "旧体重记录没有原值")
        XCTAssertEqual(try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutRecord>()).first).weightEntry, WeightAmount(value: 45, unit: .lb))

        // 导出 CSV 附带输入原值和单位
        let csv = BackupService.workoutsCSV([s], records: [])
        XCTAssertTrue(csv.contains("输入重量,输入单位"))
        XCTAssertTrue(csv.contains(",135,lb,"))
        XCTAssertTrue(csv.contains(",102.5,kg,"))
    }
}
