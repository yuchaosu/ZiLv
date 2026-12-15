import XCTest
import SwiftData
@testable import ZiLv

/// 计划逐组：旧数据换算、写回旧字段、逐组文字、参考值优先级（SetHintSource / PlannedSet.hints）、开始训练带入（手机 / 手表）、生成器给具体数
@MainActor
final class PlannedSetTests: XCTestCase {
    override func setUp() { WeightUnit.setTraining(.kg) }

    private func session(_ daysAgo: Int, _ items: [SessionExercise]) -> WorkoutSession {
        let d = Date().addingTimeInterval(Double(-daysAgo) * 86400)
        let s = WorkoutSession(title: "t", exercises: items, startedAt: d)
        s.endedAt = d.addingTimeInterval(3600)
        return s
    }

    private func legacy(_ name: String, sets: Int = 3, reps: String, kg: Double? = nil) -> PlanExercise {
        let e = ExerciseLibrary.named(name)!
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: sets,
                              reps: reps, durationMinutes: 0, restSeconds: 90, tip: "")
        pe.weightKg = kg
        return pe
    }

    // MARK: - 旧数据换算

    func testLegacyValueTakesFlooredMidpoint() {
        XCTAssertEqual(PlannedSet.legacyValue("8-12", timed: false), 10)
        XCTAssertEqual(PlannedSet.legacyValue("8-10 次", timed: false), 9)
        XCTAssertEqual(PlannedSet.legacyValue("12-15 次", timed: false), 13)
        XCTAssertEqual(PlannedSet.legacyValue("12", timed: false), 12)
        XCTAssertEqual(PlannedSet.legacyValue("每边 12", timed: false), 12)
        XCTAssertEqual(PlannedSet.legacyValue("30-60 秒", timed: true), 45)
        XCTAssertEqual(PlannedSet.legacyValue("45 秒", timed: true), 45)
        XCTAssertEqual(PlannedSet.legacyValue("1-2 分钟", timed: true), 90)
        XCTAssertNil(PlannedSet.legacyValue("持续", timed: false))
        XCTAssertNil(PlannedSet.legacyValue("", timed: false))
    }

    func testLegacyPlanConvertsToPerSetTable() {
        let bench = legacy("卧推", reps: "8-12", kg: 60)
        XCTAssertNil(bench.setPlans)
        XCTAssertEqual(bench.plannedSets, Array(repeating: PlannedSet(weightKg: 60, reps: 10), count: 3))

        let plank = legacy("平板支撑", sets: 2, reps: "30-60 秒")
        XCTAssertEqual(plank.plannedSets, Array(repeating: PlannedSet(seconds: 45), count: 2))
        // 自重动作不带重量
        let pushup = legacy("俯卧撑", reps: "10-15", kg: 20)
        XCTAssertEqual(pushup.plannedSets.map(\.weightKg), [nil, nil, nil])
        XCTAssertEqual(pushup.plannedSets.map(\.reps), [12, 12, 12])
        // 按时长的动作没有组
        var run = legacy("跑步", sets: 0, reps: "持续")
        run.durationMinutes = 30
        XCTAssertEqual(run.plannedSets, [])
    }

    func testOldJSONWithoutSetPlansDecodesAndConverts() throws {
        let json = """
        {"id":"\(UUID().uuidString)","name":"卧推","categoryRaw":"strength","met":5,"sets":4,"reps":"6-8","durationMinutes":10,
         "restSeconds":120,"tip":"","weightKg":80}
        """
        let pe = try JSONDecoder().decode(PlanExercise.self, from: Data(json.utf8))
        XCTAssertNil(pe.setPlans)
        XCTAssertEqual(pe.plannedSets.count, 4)
        XCTAssertEqual(pe.plannedSets.first?.reps, 7)
        XCTAssertEqual(pe.plannedSets.first?.weightKg, 80)
        // 新数据往返
        var n = pe
        n.setPlannedSets([PlannedSet(kind: .warmup, weightKg: 40, reps: 10), PlannedSet(weightKg: 80, reps: 6)])
        let back = try JSONDecoder().decode(PlanExercise.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back.setPlans, n.setPlans)
        // PlannedSet 缺键：按默认
        let p = try JSONDecoder().decode(PlannedSet.self, from: Data(#"{"reps":8}"#.utf8))
        XCTAssertEqual(p, PlannedSet(reps: 8))
    }

    func testSetPlannedSetsSyncsLegacyFields() {
        var pe = legacy("卧推", reps: "8-12")
        pe.setPlannedSets([PlannedSet(kind: .warmup, weightKg: 40, reps: 12),
                           PlannedSet(weightKg: 60, reps: 10), PlannedSet(weightKg: 65, reps: 8),
                           PlannedSet(weightKg: 70, reps: 6)])
        XCTAssertEqual(pe.sets, 4)
        XCTAssertEqual(pe.reps, "10", "旧字段写第一个正式组的次数")
        XCTAssertEqual(pe.weightKg, 60)
        XCTAssertEqual(pe.plannedSets.count, 4)
        // 旧代码只改了组数：按表截断 / 按最后一组补
        pe.sets = 2
        XCTAssertEqual(pe.plannedSets.map(\.reps), [12, 10])
        pe.sets = 6
        XCTAssertEqual(pe.plannedSets.map(\.weightKg), [40, 60, 65, 70, 70, 70])
        // 计时动作：旧字段写秒
        var plank = legacy("平板支撑", reps: "")
        plank.setPlannedSets([PlannedSet(weightKg: 10, seconds: 40)])
        XCTAssertEqual(plank.reps, "40 秒")
        XCTAssertNil(plank.plannedSets[0].weightKg, "不用重量的动作不存重量")
    }

    // MARK: - 逐组文字

    func testPrescriptionShowsEachSetOrShorthand() {
        var pe = legacy("卧推", reps: "")
        pe.setPlannedSets(Array(repeating: PlannedSet(weightKg: 60, reps: 10), count: 3))
        XCTAssertEqual(pe.prescription, "3 × 60kg×10 · 休息 90 秒")
        pe.setPlannedSets([PlannedSet(weightKg: 60, reps: 10), PlannedSet(weightKg: 65, reps: 8), PlannedSet(weightKg: 70, reps: 6)])
        XCTAssertEqual(pe.prescription, "60kg×10 · 65kg×8 · 70kg×6 · 休息 90 秒")
        pe.setPlannedSets([PlannedSet(kind: .warmup, reps: 12), PlannedSet(weightKg: 60, reps: 10)])
        XCTAssertEqual(pe.prescription, "热身 12次 · 60kg×10 · 休息 90 秒")
        // 旧数据
        XCTAssertEqual(legacy("引体向上", reps: "8-12").prescription, "3 × 10次 · 休息 90 秒")
        XCTAssertEqual(legacy("平板支撑", sets: 3, reps: "30-60 秒").prescription, "3 × 45秒 · 休息 90 秒")
        XCTAssertEqual(PlannedSet.durationText(90), "1分30秒")
        XCTAssertEqual(PlannedSet.durationText(120), "2分钟")
    }

    // MARK: - 参考值合并（PlannedSet.hints）

    func testHintPrefersPlanThenSameSetOfLastTime() {
        let plan = [PlannedSet(kind: .warmup, reps: 12),
                    PlannedSet(weightKg: 60, reps: 10),
                    PlannedSet(reps: 8),
                    PlannedSet()]
        let prev = [WorkoutSet(kind: .warmup, weight: 30, reps: 10, done: true),
                    WorkoutSet(weight: 55, reps: 9, done: true),
                    WorkoutSet(weight: 57.5, reps: 7, done: true)]
        let h = PlannedSet.hints(plan: plan, previous: prev, kindOf: { WatchSetKind(rawValue: $0.kind.rawValue)! },
                                     recordType: .weightReps)
        XCTAssertEqual(h[0], SetHint(weight: 30, reps: 12), "热身组对热身组；次数按计划")
        XCTAssertEqual(h[1], SetHint(weight: 60, reps: 10), "计划都填了：按计划")
        XCTAssertEqual(h[2], SetHint(weight: 57.5, reps: 8), "重量没填：上次第 2 个正式组")
        XCTAssertEqual(h[3], SetHint(weight: 57.5, reps: 7), "上次正式组不够：用最后一个正式组")
        // 没有上次：只按计划；什么都没有 = nil
        let only = PlannedSet.hints(plan: [PlannedSet(reps: 5), PlannedSet()], recordType: .weightReps)
        XCTAssertEqual(only[0], SetHint(reps: 5))
        XCTAssertNil(only[1])
        // 计时：只给秒数
        let t = PlannedSet.hint(plan: PlannedSet(weightKg: 10, reps: 3, seconds: 40), previous: WatchSetDTO?.none, recordType: .time)
        XCTAssertEqual(t, SetHint(seconds: 40))
    }

    // MARK: - 开始训练：手机

    func testPhoneStartCarriesPlanAsHints() {
        var pe = legacy("卧推", reps: "")
        pe.setPlannedSets([PlannedSet(kind: .warmup, weightKg: 40, reps: 12), PlannedSet(weightKg: 60, reps: 10),
                           PlannedSet(reps: 8)])
        let last = session(1, [SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [
            WorkoutSet(weight: 62.5, reps: 8, done: true), WorkoutSet(weight: 65, reps: 6, done: true)])])
        let se = PlanSessionBuilder.exercises(from: [pe], sessions: [last])[0]
        XCTAssertEqual(se.sets.map(\.kind), [.warmup, .working, .working], "组数和类型按计划")
        // 每组数值：计划这一组 → 没填的按上次同一组（上次没有热身组：热身组只按计划）
        XCTAssertEqual(se.sets.map(\.weight), [40, 60, 65])
        XCTAssertEqual(se.sets.map(\.reps), [12, 10, 8])
        // 训练页（SessionHints.prepare）把它们变成灰色参考值，不算已填
        var s = se.sets[2]
        SessionHints.prepare(&s, recordType: .weightReps, mode: .bilateral, previous: nil)
        XCTAssertEqual(s.hint, SetHint(weight: 65, reps: 8))
        XCTAssertFalse(s.isFilled(.weight))
        XCTAssertFalse(s.isFilled(.reps))
        XCTAssertEqual(se.restSeconds, 90)
    }

    func testPhoneStartLegacyPlanUsesMidpoint() {
        let se = PlanSessionBuilder.exercises(from: [legacy("平板支撑", sets: 2, reps: "30-60 秒")], sessions: [])[0]
        XCTAssertEqual(se.sets.count, 2)
        XCTAssertEqual(se.sets.map(\.seconds), [45, 45])
    }

    // MARK: - 开始训练：手表

    func testWatchPayloadCarriesSetPlansAndInitialSetsUseHints() throws {
        var pe = legacy("卧推", reps: "")
        pe.setPlannedSets([PlannedSet(weightKg: 60, reps: 10), PlannedSet(weightKg: 65, reps: 8), PlannedSet(reps: 6)])
        let w = try XCTUnwrap(WatchPayloadMapper.exercise(pe))
        XCTAssertEqual(w.setPlans, pe.setPlans)
        XCTAssertEqual(w.sets, 3)
        XCTAssertEqual(w.reps, 10, "旧版手表：第一个正式组的次数")
        XCTAssertEqual(w.prescription, "60kg×10 · 65kg×8 · 6次 · 休息 90 秒")
        let prev = [WatchSetDTO(weight: 50, reps: 10, done: true), WatchSetDTO(weight: 55, reps: 8, done: true),
                    WatchSetDTO(weight: 57.5, reps: 5, done: true)]
        let expected = [SetHint(weight: 60, reps: 10), SetHint(weight: 65, reps: 8), SetHint(weight: 57.5, reps: 6)]
        // setHint：计划这一组 → 上次同一组
        XCTAssertEqual((0..<3).map { w.setHint(index: $0, kind: .working, previous: prev) }, expected)
        // 开始训练（hintedSets）：组数按计划，数值是灰色参考值、没填
        let sets = w.hintedSets(previous: prev)
        XCTAssertEqual(sets.count, 3)
        XCTAssertEqual(sets.map(\.hint), expected)
        XCTAssertTrue(sets.allSatisfy { !$0.isFilled(.weight) && !$0.isFilled(.reps) })
        // 旧版 iPhone 发来的（没有 setPlans）：按组数 × 次数 + 计划重量
        var old = w
        old.setPlans = nil
        old.plannedWeight = 70
        XCTAssertEqual(old.hintedSets(previous: []).map(\.hint), Array(repeating: SetHint(weight: 70, reps: 10), count: 3))
        // 旧版手表解码不认识的键没问题；新版解码旧消息（没有 setPlans）
        var dict = try JSONSerialization.jsonObject(with: JSONEncoder().encode(w)) as! [String: Any]
        dict.removeValue(forKey: "setPlans")
        let decoded = try JSONDecoder().decode(WatchPlanExercise.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(decoded.setPlans)
    }

    func testWatchQuickStartFollowsLastSetKinds() {
        var w = WatchPlanExercise(name: "卧推", recordType: .weightReps, sets: 3, reps: 0, seconds: 0, restSeconds: 90, met: 5,
                                  isStrength: true, healthActivityRaw: 0, prescription: "")
        w.setPlans = nil
        let prev = [WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true), WatchSetDTO(weight: 60, reps: 8, done: true)]
        let sets = w.hintedSets(previous: prev)
        XCTAssertEqual(sets.map(\.kind), [.warmup, .working])
        XCTAssertEqual(sets.map(\.hint), [SetHint(weight: 40, reps: 10), SetHint(weight: 60, reps: 8)])
    }

    // MARK: - 生成器、默认

    func testGeneratorGivesConcreteNumbers() {
        let profile = UserProfile(sex: .male, heightCm: 175, weightKg: 80, targetWeightKg: 72, goal: .loseFat)
        for goal in FitnessGoal.allCases {
            let plan = PlanGenerator.generate(options: PlanOptions(goal: goal, experience: .intermediate, daysPerWeek: 4,
                                                                   minutesPerSession: 60, hasGym: true), profile: profile)
            for d in plan.days { for e in d.exercises where e.sets > 0 {
                XCTAssertNotNil(e.setPlans, "\(goal) \(e.name)")
                XCTAssertFalse(e.reps.contains("-"), "不再给范围：\(e.name) \(e.reps)")
                XCTAssertTrue(e.plannedSets.allSatisfy { $0.hasTarget(e.setRecordType) }, e.name)
            } }
        }
    }

    func testNewExerciseDefaultsAndPrefill() {
        let pe = PlanExercise(from: ExerciseLibrary.named("卧推")!)
        XCTAssertEqual(pe.plannedSets, Array(repeating: PlannedSet(reps: 10), count: 3))
        XCTAssertEqual(PlanExercise(from: ExerciseLibrary.named("平板支撑")!).plannedSets.first, PlannedSet(seconds: 45))
        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [])
        day.appendExercise(ExerciseLibrary.named("卧推")!, lastWeight: PrefillWeight(kg: 62.5))
        XCTAssertEqual(day.exercises[0].plannedSets.map(\.weightKg), [62.5, 62.5, 62.5])
    }

    func testEditorReferencesAndResolve() {
        let list = [PlannedSet(kind: .warmup), PlannedSet(weightKg: 60), PlannedSet(reps: 6)]
        let prev = [WorkoutSet(weight: 55, reps: 9, done: true)]
        let refs = PlanSetReference.references(for: list, previous: prev, type: .weightReps)
        XCTAssertEqual(refs[0], SetHint(reps: 10), "上次没有热身组：默认次数")
        XCTAssertEqual(refs[1], SetHint(weight: 55, reps: 9))
        let resolved = PlanSetReference.resolved(list, references: refs, type: .weightReps)
        XCTAssertEqual(resolved.map(\.reps), [10, 9, 6], "没填的次数按参考值记下")
        XCTAssertEqual(resolved.map(\.weightKg), [nil, 60, nil], "重量不填仍空着（开始训练按上次）")
    }

    // MARK: - 数字输入框

    func testSelectAllOnlyForNumericFieldsWithValue() {
        XCTAssertTrue(NumberFieldSelectAll.shouldSelect(keyboard: .decimalPad, text: "62.5"))
        XCTAssertTrue(NumberFieldSelectAll.shouldSelect(keyboard: .numberPad, text: "8"))
        XCTAssertFalse(NumberFieldSelectAll.shouldSelect(keyboard: .numberPad, text: ""))
        XCTAssertFalse(NumberFieldSelectAll.shouldSelect(keyboard: .default, text: "abc"))
    }

    // MARK: - 记饮食参考量

    func testFoodAmountReferenceUsesLastAmountElseOneServing() throws {
        let food = try XCTUnwrap(FoodDatabase.named("鸡腿"))
        var i = food.pickedIngredient()
        i.amount = 0
        // 没吃过：一份（克为单位时 100 g）
        let none = FoodAmountReference.reference(for: i, last: FoodAmountReference.last(for: i, in: []))
        XCTAssertEqual(none.amount, Ingredient.isMetric(i.unit) ? 100 : 1)
        XCTAssertEqual(none.unit, i.unit)
        // 吃过：最近一次的量和单位
        var eaten = i
        eaten.unit = "g"
        eaten.amount = 180
        let older = FoodEntry(date: .now.addingTimeInterval(-86400 * 3), meal: .lunch, name: i.displayName,
                              ingredients: [{ var x = eaten; x.amount = 120; return x }()], source: .database)
        let newer = FoodEntry(date: .now.addingTimeInterval(-86400), meal: .dinner, name: i.displayName,
                              ingredients: [eaten], source: .database)
        let other = FoodEntry(date: .now, meal: .dinner, name: "米饭", ingredients: [], source: .database)
        let last = FoodAmountReference.last(for: i, in: [other, newer, older])
        XCTAssertEqual(last, FoodAmountReference.Amount(amount: 180, unit: "g"))
        XCTAssertEqual(FoodAmountReference.reference(for: i, last: last), last)
    }
}
