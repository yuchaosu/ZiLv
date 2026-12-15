import XCTest
@testable import ZiLv

/// 训练结束后「本次和计划不同，要更新计划吗？」：差异计算（PlanDiff.compute）、写回（apply）、何时问（PlanReview）
@MainActor
final class PlanDiffTests: XCTestCase {
    private let names = ["卧推", "杠铃划船", "面拉", "坐姿划船", "平板支撑", "引体向上"]
    override func setUp() {
        WeightUnit.setTraining(.kg)
        // 显示单位固定为公斤（不受其他测试设的器械单位影响）
        for n in names { WeightUnit.setExerciseOverride(.kg, for: n) }
    }
    override func tearDown() {
        for n in names { WeightUnit.setExerciseOverride(nil, for: n) }
    }

    // MARK: - 工具

    private func pe(_ name: String, _ sets: [PlannedSet]) -> PlanExercise {
        var p = PlanExercise(from: ExerciseLibrary.named(name)!)
        p.setPlannedSets(sets)
        return p
    }

    private func ws(_ w: Double, _ r: Int, done: Bool = true, kind: SetKind = .working, entry: WeightAmount? = nil) -> WorkoutSet {
        var s = WorkoutSet(kind: kind, weight: w, reps: r)
        s.weightEntry = entry
        s.done = done
        return s
    }

    private func timed(_ sec: Double, done: Bool = true) -> WorkoutSet {
        var s = WorkoutSet(seconds: sec)
        s.done = done
        return s
    }

    private func se(_ name: String, _ sets: [WorkoutSet], plan: PlanExercise? = nil) -> SessionExercise {
        var e = SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: sets)
        e.planExerciseID = plan?.id
        return e
    }

    private func day(_ exercises: [PlanExercise]) -> PlanDay {
        PlanDay(weekdayIndex: 0, title: "推", focus: "", isRest: false, exercises: exercises)
    }

    private let p60x10 = PlannedSet(weightKg: 60, reps: 10)

    /// 着色的那几段文字
    private func colored(_ item: PlanDiffItem) -> [String] { item.segments.filter { $0.tone != .plain }.map(\.text) }

    // MARK: - 差异

    func testSameAsPlanHasNoDiff() {
        let bench = pe("卧推", [p60x10, p60x10, p60x10])
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10), ws(60, 10), ws(60, 10)])])
        XCTAssertEqual(items, [])
    }

    func testHeavierWeightIsGreenAndOnlyWeightHighlighted() throws {
        let bench = pe("卧推", [p60x10, p60x10, p60x10])
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(62.5, 10), ws(60, 10), ws(60, 10)])])
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(item.tones, [.more])
        XCTAssertEqual(colored(item), ["62.5kg"])
        XCTAssertEqual(item.text, "第 1 组 60kg → 62.5kg×10")
        XCTAssertEqual(item.groupTitle, "卧推")
        guard case let .set(_, i, from, to) = item.change else { return XCTFail() }
        XCTAssertEqual(i, 0)
        XCTAssertEqual(from, p60x10)
        XCTAssertEqual(to.weightKg, 62.5)
    }

    func testFewerRepsIsRedAndOnlyRepsHighlighted() throws {
        let bench = pe("卧推", [p60x10, p60x10])
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10), ws(60, 8)])])
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.tones, [.less])
        XCTAssertEqual(colored(item), ["8"])
        XCTAssertEqual(item.text, "第 2 组 60kg×10 → 8")
    }

    func testMoreRepsGreenAndLighterWeightRedInSameSet() throws {
        let bench = pe("卧推", [p60x10])
        let item = try XCTUnwrap(PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(55, 12)])]).first)
        XCTAssertEqual(item.tones, [.more, .less])
        XCTAssertEqual(item.segments.first { $0.text == "55kg" }?.tone, .less)
        XCTAssertEqual(item.segments.first { $0.text == "12" }?.tone, .more)
    }

    func testAddedSetGreenAndMissingSetRed() {
        let bench = pe("卧推", [p60x10, p60x10, p60x10])
        // 多做了第 4 组
        var items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10), ws(60, 10), ws(60, 10), ws(62.5, 8)])])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].text, "新增第 4 组 62.5kg×8")
        XCTAssertEqual(items[0].tones, [.more])
        // 第 3 组没做
        items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10), ws(60, 10)])])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].text, "少了第 3 组 60kg×10")
        XCTAssertEqual(items[0].tones, [.less])
    }

    func testOnlyDoneSetsAreCompared() {
        let bench = pe("卧推", [p60x10, p60x10])
        // 第 2 组填了别的数但没打勾：算少做，不算改了数；多出来没做完的组不算新增
        let items = PlanDiff.compute(plan: day([bench]),
                                     session: [se("卧推", [ws(60, 10), ws(80, 3, done: false), ws(70, 5, done: false)])])
        XCTAssertEqual(items.map(\.id).count, 1)
        guard case .missingSet(_, 1, _) = items[0].change else { return XCTFail("\(items)") }
    }

    func testSetKindChangeIsADiff() throws {
        let bench = pe("卧推", [p60x10])
        let item = try XCTUnwrap(PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10, kind: .failure)])]).first)
        XCTAssertEqual(item.tones, [.changed])
        XCTAssertEqual(colored(item), ["力竭"])
    }

    func testTimedExerciseComparesSeconds() throws {
        let plank = pe("平板支撑", [PlannedSet(seconds: 45), PlannedSet(seconds: 45)])
        let items = PlanDiff.compute(plan: day([plank]), session: [se("平板支撑", [timed(60), timed(30)])])
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].tones, [.more])
        XCTAssertEqual(colored(items[0]), ["1分钟"])
        XCTAssertEqual(items[1].tones, [.less])
        XCTAssertEqual(colored(items[1]), ["30秒"])
    }

    func testExerciseOrderChangeIsNotADiff() {
        let bench = pe("卧推", [p60x10]), row = pe("杠铃划船", [PlannedSet(weightKg: 50, reps: 10)])
        let items = PlanDiff.compute(plan: day([bench, row]), session: [se("杠铃划船", [ws(50, 10)]), se("卧推", [ws(60, 10)])])
        XCTAssertEqual(items, [])
    }

    func testAddedRemovedAndReplacedExercises() {
        let bench = pe("卧推", [p60x10])
        let row = pe("杠铃划船", [PlannedSet(weightKg: 50, reps: 10)])
        let pull = pe("引体向上", [PlannedSet(reps: 8)])
        // 卧推照做；划船没做（删）；引体向上换成坐姿划船（手机替换带着计划动作 id）；多了面拉
        let items = PlanDiff.compute(plan: day([bench, row, pull]), session: [
            se("卧推", [ws(60, 10)], plan: bench),
            se("坐姿划船", [ws(40, 12)], plan: pull),
            se("面拉", [ws(15, 12), ws(15, 12), ws(15, 12)]),
        ])
        XCTAssertEqual(items.count, 3)
        guard case .removedExercise(let r) = items[0].change else { return XCTFail() }
        XCTAssertEqual(r.id, row.id)
        XCTAssertEqual(items[0].tones, [.less])
        guard case let .replacedExercise(old, new) = items[1].change else { return XCTFail() }
        XCTAssertEqual(old.id, pull.id)
        XCTAssertEqual(new.name, "坐姿划船")
        // 替换：旧红新绿
        XCTAssertEqual(items[1].segments.first { $0.tone == .less }?.text, "引体向上")
        XCTAssertTrue(items[1].segments.contains { $0.tone == .more && $0.text.hasPrefix("坐姿划船") })
        guard case let .addedExercise(face, after) = items[2].change else { return XCTFail() }
        XCTAssertEqual(face.name, "面拉")
        XCTAssertEqual(after, pull.id)
        XCTAssertEqual(items[2].tones, [.more])
        XCTAssertEqual(items[2].text, "新增动作 面拉 3 × 15kg×12")
    }

    func testWatchSessionWithoutPlanIDsMatchesByName() {
        let bench = pe("卧推", [p60x10])
        let row = pe("杠铃划船", [PlannedSet(weightKg: 50, reps: 10)])
        // 手表没带计划动作 id：按名字对应；划船没做、多了面拉 = 删 + 加（不猜替换）
        let items = PlanDiff.compute(plan: day([bench, row]), session: [se("卧推", [ws(60, 10)]), se("面拉", [ws(15, 12)])])
        XCTAssertEqual(items.count, 2)
        guard case .removedExercise = items[0].change, case .addedExercise = items[1].change else { return XCTFail("\(items)") }
    }

    func testPlannedExerciseWithNoDoneSetsIsRemoved() {
        let bench = pe("卧推", [p60x10, p60x10])
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10, done: false)], plan: bench)])
        XCTAssertEqual(items.count, 1)
        guard case .removedExercise = items[0].change else { return XCTFail() }
    }

    func testCardioAndUnfilledPlanValuesAreNotDiffs() {
        // 计划没填重量（= 按上次）：做了多重都不算差异；有氧（滚动计划附加的、按时长的）不比
        let bench = pe("卧推", [PlannedSet(reps: 10)])
        var run = PlanExercise(from: ExerciseLibrary.named("跑步")!)
        run.durationMinutes = 30
        let items = PlanDiff.compute(plan: day([bench, run]), session: [
            se("卧推", [ws(70, 10)]),
            SessionExercise(exercise: ExerciseLibrary.named("骑行") ?? ExerciseLibrary.named("跑步")!, sets: [timed(1200)]),
        ])
        XCTAssertEqual(items, [])
    }

    func testLegacyPlanWithoutSetPlansIsCompared() throws {
        let e = ExerciseLibrary.named("卧推")!
        var bench = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: 3,
                                 reps: "8-12", durationMinutes: 0, restSeconds: 90, tip: "")
        bench.weightKg = 60
        XCTAssertNil(bench.setPlans)
        XCTAssertEqual(PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(60, 10), ws(60, 10), ws(60, 10)])]), [])
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [ws(65, 10), ws(60, 10), ws(60, 10)])])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].tones, [.more])
        // 写回后变成逐组表，只改第 1 组
        let updated = PlanDiff.apply(items, selected: Set(items.map(\.id)), to: day([bench]))
        XCTAssertEqual(updated.exercises[0].plannedSets.map(\.weightKg), [65, 60, 60])
        XCTAssertEqual(updated.exercises[0].plannedSets.map(\.reps), [10, 10, 10])
    }

    // MARK: - 写回

    func testApplyOnlySelectedItemsAndKeepsOtherFields() {
        var bench = pe("卧推", [p60x10, p60x10, p60x10])
        bench.restSeconds = 120
        bench.tip = "肩胛收紧"
        let d = day([bench])
        let items = PlanDiff.compute(plan: d, session: [se("卧推", [ws(62.5, 10), ws(60, 8), ws(60, 10), ws(62.5, 8)])])
        XCTAssertEqual(items.count, 3)   // 第 1 组重量、第 2 组次数、新增第 4 组
        // 取消第 2 组那一项
        let selected = Set(items.map(\.id)).subtracting([items[1].id])
        let out = PlanDiff.apply(items, selected: selected, to: d)
        let sets = out.exercises[0].plannedSets
        XCTAssertEqual(sets.map(\.weightKg), [62.5, 60, 60, 62.5])
        XCTAssertEqual(sets.map(\.reps), [10, 10, 10, 8])
        XCTAssertEqual(out.exercises[0].restSeconds, 120)
        XCTAssertEqual(out.exercises[0].tip, "肩胛收紧")
        XCTAssertEqual(out.exercises[0].id, bench.id)
        XCTAssertEqual(out.title, d.title)
        // 一项都不选 = 原样
        XCTAssertEqual(PlanDiff.apply(items, selected: [], to: d), d)
    }

    func testApplyKeepsWeightEntryOfUntouchedSetsAndTakesNewEntry() {
        // 计划按磅填：135 lb；第 2 组只改次数 → 重量原值保留；第 1 组改了重量 → 用这次输入的原值
        let lb = WeightAmount(value: 135, unit: .lb)
        let planned = PlannedSet(weightKg: lb.kg, weightEntry: lb, reps: 10)
        let bench = pe("卧推", [planned, planned])
        let newEntry = WeightAmount(value: 145, unit: .lb)
        let items = PlanDiff.compute(plan: day([bench]), session: [se("卧推", [
            ws(newEntry.kg, 10, entry: newEntry), ws(lb.kg, 8, entry: lb),
        ])])
        let out = PlanDiff.apply(items, selected: Set(items.map(\.id)), to: day([bench]))
        let sets = out.exercises[0].plannedSets
        XCTAssertEqual(sets[0].weightEntry, newEntry)
        XCTAssertEqual(sets[1].weightEntry, lb)
        XCTAssertEqual(sets[1].reps, 8)
    }

    func testApplyMissingSetAndExerciseChanges() {
        let bench = pe("卧推", [p60x10, p60x10, p60x10])
        let row = pe("杠铃划船", [PlannedSet(weightKg: 50, reps: 10)])
        var pull = pe("引体向上", [PlannedSet(reps: 8)])
        pull.groupID = UUID(); pull.groupBlock = UUID(); pull.groupName = "背"
        let d = day([bench, row, pull])
        let items = PlanDiff.compute(plan: d, session: [
            se("卧推", [ws(60, 10), ws(60, 10)], plan: bench),
            se("面拉", [ws(15, 12)]),
            se("坐姿划船", [ws(40, 12)], plan: pull),
        ])
        // 少了卧推第 3 组、划船没做、面拉新增（在卧推后面）、引体向上换成坐姿划船
        XCTAssertEqual(items.count, 4)
        let out = PlanDiff.apply(items, selected: Set(items.map(\.id)), to: d)
        XCTAssertEqual(out.exercises.map(\.name), ["卧推", "面拉", "坐姿划船"])
        XCTAssertEqual(out.exercises[0].plannedSets.count, 2)
        XCTAssertEqual(out.exercises[0].sets, 2)
        // 替换的动作留在原来的动作组里
        XCTAssertEqual(out.exercises[2].groupBlock, pull.groupBlock)
        XCTAssertEqual(out.exercises[2].plannedSets, [PlannedSet(weightKg: 40, reps: 12)])
        // 只勾删除划船那一项
        let removeOnly = items.filter { if case .removedExercise = $0.change { return true }; return false }.map(\.id)
        XCTAssertEqual(PlanDiff.apply(items, selected: Set(removeOnly), to: d).exercises.map(\.name), ["卧推", "引体向上"])
    }

    // MARK: - 何时问

    func testPhoneSessionKeepsPlanExerciseIDAndOldJSONDecodes() throws {
        let bench = pe("卧推", [p60x10])
        let list = PlanSessionBuilder.exercises(from: [bench], sessions: [])
        XCTAssertEqual(list.first?.planExerciseID, bench.id)
        // 旧数据没有 planExerciseID
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(list[0])) as! [String: Any]
        json["planExerciseID"] = nil
        let old = try JSONDecoder().decode(SessionExercise.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.planExerciseID)
    }

    private func finished(_ exercises: [SessionExercise], dayID: UUID?, title: String = "") -> WorkoutSession {
        let s = WorkoutSession(title: title, exercises: exercises)
        s.endedAt = .now
        s.planDayID = dayID?.uuidString
        return s
    }

    func testPendingOnlyForPlannedUnhandledSessionsWithDiffs() {
        let bench = pe("卧推", [p60x10])
        let d = day([bench])
        let plan = WorkoutPlan(goal: .keepFit, title: "p", summary: "", days: [d])
        let changed = [se("卧推", [ws(65, 10)])]
        XCTAssertNotNil(PlanReview.pending(finished(changed, dayID: d.id), plan: plan))
        // 没有差异、随时练、没有计划日、已处理、减量周、还没结束：不问
        XCTAssertNil(PlanReview.pending(finished([se("卧推", [ws(60, 10)])], dayID: d.id), plan: plan))
        let quick = finished(changed, dayID: d.id); quick.isQuick = true
        XCTAssertNil(PlanReview.pending(quick, plan: plan))
        XCTAssertNil(PlanReview.pending(finished(changed, dayID: nil), plan: plan))
        let handled = finished(changed, dayID: d.id); handled.planDiffHandled = true
        XCTAssertNil(PlanReview.pending(handled, plan: plan))
        XCTAssertNil(PlanReview.pending(finished(changed, dayID: d.id, title: "推" + WorkoutTitles.deloadSuffix), plan: plan))
        let active = finished(changed, dayID: d.id); active.endedAt = nil
        XCTAssertNil(PlanReview.pending(active, plan: plan))
        // 首页卡片只看最近一次
        let older = finished(changed, dayID: d.id); older.startedAt = .now.addingTimeInterval(-86400)
        let newer = finished([se("卧推", [ws(60, 10)])], dayID: d.id)
        XCTAssertNil(PlanReview.latestPending(sessions: [older, newer], plan: plan))
        XCTAssertEqual(PlanReview.latestPending(sessions: [older], plan: plan)?.session.uid, older.uid)
    }

    func testWatchPlanDayResolution() {
        let d = day([pe("卧推", [p60x10])])
        let plan = WorkoutPlan(goal: .keepFit, title: "p", summary: "", days: [d])
        func f(dayID: String?, index: Int?, quick: Bool? = nil) -> WatchFinishedSession {
            var x = WatchFinishedSession(uid: "u", title: "t", planWeekdayIndex: index, startedAt: .now, endedAt: .now,
                                         exercises: [], healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
            x.planDayID = dayID
            x.isQuick = quick
            return x
        }
        XCTAssertEqual(PlanReview.planDayID(f(dayID: d.id.uuidString, index: 0), plan: plan), d.id.uuidString)
        // 旧版手表只有星期几
        XCTAssertEqual(PlanReview.planDayID(f(dayID: nil, index: 0), plan: plan), d.id.uuidString)
        XCTAssertNil(PlanReview.planDayID(f(dayID: nil, index: -1), plan: plan))
        XCTAssertNil(PlanReview.planDayID(f(dayID: d.id.uuidString, index: 0, quick: true), plan: plan))
        XCTAssertNil(PlanReview.planDayID(f(dayID: nil, index: nil), plan: plan))
    }
}
