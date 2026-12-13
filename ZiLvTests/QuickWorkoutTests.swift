import XCTest
import SwiftData
@testable import ZiLv

/// 随时练：照常保存（带标记），进历史 / 容量，但不参与滚动计划
@MainActor
final class QuickWorkoutTests: XCTestCase {
    let cal = Calendar.mondayFirst
    /// 2026 年 12 月 d 日中午（12 月 7 日是周一）
    func dec(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))! }

    func container() throws -> ModelContainer {
        try ModelContainer(for: WorkoutSession.self, WorkoutRecord.self, WorkoutPlan.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// 已结束的随时练 + 它生成的运动记录
    func finishedQuick(_ name: String, at date: Date, sets: [WorkoutSet]) -> (WorkoutSession, WorkoutRecord) {
        let s = QuickWorkout.makeSession(exercise: ExerciseLibrary.named(name)!, sets: sets.count, startedAt: date)
        s.exercises = s.exercises.map { var e = $0; e.sets = sets; return e }
        s.endedAt = date.addingTimeInterval(300)
        let r = WorkoutRecord(date: date, exerciseName: s.displayTitle, category: .strength, durationMinutes: 5, met: 4, calories: 20)
        r.sessionUID = s.uid
        return (s, r)
    }

    func testNewQuickSessionIsFlaggedAndEmpty() {
        let s = QuickWorkout.makeSession(exercise: ExerciseLibrary.named("平板支撑")!)
        XCTAssertTrue(s.isQuick)
        XCTAssertFalse(WorkoutSession().isQuick, "普通训练默认不是随时练")
        XCTAssertEqual(s.title, "随时练 · 平板支撑")
        XCTAssertEqual(s.exercises.count, 1)
        XCTAssertEqual(s.exercises[0].sets.count, 2, "默认 2 组")
        XCTAssertTrue(s.exercises[0].sets.allSatisfy { $0.kind == .working && $0.seconds == 0 && $0.reps == 0 && $0.weight == 0 && !$0.done },
                      "不预填建议值，也不加热身组")
        // 变体
        let v = QuickWorkout.makeSession(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("V把"), sets: 3)
        XCTAssertEqual(v.title, "随时练 · 坐姿划船 · V把")
        XCTAssertEqual(v.exercises[0].sets.count, 3)
        // 标题：自动的跟着动作变；用户改过的不动
        let two = s.exercises + [QuickWorkout.newExercise(ExerciseLibrary.named("俯卧撑")!)]
        XCTAssertEqual(QuickWorkout.updatedTitle(current: s.title, old: s.exercises, new: two), "随时练 · 平板支撑 + 俯卧撑")
        XCTAssertNil(QuickWorkout.updatedTitle(current: "早上核心", old: s.exercises, new: two))
    }

    func testFinishSavesFlaggedSessionAndRecord() throws {
        let c = try container()
        let ctx = c.mainContext
        let s = QuickWorkout.makeSession(exercise: ExerciseLibrary.named("平板支撑")!)
        var ex = s.exercises
        ex[0].sets[0].seconds = 60; ex[0].sets[0].done = true
        ex[0].sets[1].seconds = 45; ex[0].sets[1].done = true
        ex.append(QuickWorkout.newExercise(ExerciseLibrary.named("俯卧撑")!))   // 加了但没做
        s.exercises = ex
        s.title = QuickWorkout.title(for: ex)
        ctx.insert(s)
        let measured = MeasuredWorkout(calories: 18, healthWorkoutID: UUID(), source: .iPhoneLive)
        let sum = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: HealthKitManager.shared, measured: measured)
        try ctx.save()
        XCTAssertEqual(sum.sets, 2)

        let saved = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutSession>()).first)
        XCTAssertTrue(saved.isQuick)
        XCTAssertFalse(saved.isActive)
        XCTAssertEqual(saved.title, "随时练 · 平板支撑", "没做的动作不进标题")
        let record = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutRecord>()).first)
        XCTAssertEqual(record.sessionUID, saved.uid)
        XCTAssertEqual(record.exerciseName, "随时练 · 平板支撑")
        XCTAssertEqual(record.calories, 18)
    }

    // MARK: 滚动计划

    func rollingPlan() -> WorkoutPlan {
        let days = ["推", "拉", "腿"].enumerated().map { PlanDay(weekdayIndex: $0.offset, title: $0.element, focus: "", isRest: false, exercises: []) }
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: days)
        var s = RollingSettings.rollingDefault(restBudget: 1)
        s.cycleStart = dec(8)
        plan.rollingSettings = s
        return plan
    }

    func testQuickSessionDoesNotTouchRollingPlan() throws {
        let c = try container()
        let plan = rollingPlan()
        c.mainContext.insert(plan)
        let first = plan.cycleDays[0].id

        // 今天只做了随时练：不问「算作完成」，今天照常练第 1 天，循环不动
        let (q, qr) = finishedQuick("平板支撑", at: dec(9), sets: [WorkoutSet(seconds: 60, done: true), WorkoutSet(seconds: 45, done: true)])
        let today = RollingPlanner.result(plan: plan, records: [qr], sessions: [q], today: dec(9))
        XCTAssertFalse(today.needsMatchPrompt)
        XCTAssertEqual(today.today.status, .train)
        XCTAssertEqual(today.today.dayID, first)
        XCTAssertTrue(plan.cycleEvents.isEmpty)

        // 对照：普通训练会问
        let (n, nr) = finishedQuick("深蹲", at: dec(9), sets: [WorkoutSet(weight: 60, reps: 8, done: true)])
        n.isQuick = false
        XCTAssertTrue(RollingPlanner.result(plan: plan, records: [nr], sessions: [n], today: dec(9)).needsMatchPrompt)

        // 昨天只做了随时练：对排程等于没练（按休息预算算自动休息），不算「额外训练」
        let (y, yr) = finishedQuick("平板支撑", at: dec(8), sets: [WorkoutSet(seconds: 60, done: true)])
        let past = RollingPlanner.result(plan: plan, records: [yr], sessions: [y], today: dec(9))
        XCTAssertEqual(past.history.first?.status, .rest(.auto))
        XCTAssertEqual(past.restUsedThisWeek, 1)
        XCTAssertEqual(past.today.dayID, first, "循环没有前进")
        y.isQuick = false
        XCTAssertEqual(RollingPlanner.result(plan: plan, records: [yr], sessions: [y], today: dec(9)).history.first?.status, .extra)

        // 只有记录、对应的训练不在列表里时（理论上不会发生）照常当普通记录
        let (filteredRecords, filteredSessions) = QuickWorkout.excluding(records: [qr, nr], sessions: [q, n])
        XCTAssertEqual(filteredRecords.map(\.sessionUID), [n.uid])
        XCTAssertEqual(filteredSessions.map(\.uid), [n.uid])
    }

    func testWatchQuickSessionDoesNotCompletePlanDay() throws {
        let c = try container()
        let plan = rollingPlan()
        c.mainContext.insert(plan)
        var f = WatchFinishedSession(uid: "q1", title: "随时练 · 平板支撑", planWeekdayIndex: nil, startedAt: dec(9), endedAt: dec(9),
                                     exercises: [WatchFinishedExercise(name: "平板支撑", recordType: .time, restSeconds: 60,
                                                                       sets: [WatchSetDTO(seconds: 60, done: true)])],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 10, averageHeartRate: nil)
        f.isQuick = true
        f.planDayID = plan.cycleDays[0].id.uuidString   // 即使带了计划日也不算
        WatchSync.markCompleted(f, plan: plan)
        XCTAssertTrue(plan.cycleEvents.isEmpty)
        let s = WatchPayloadMapper.workoutSession(from: f)
        XCTAssertTrue(s.isQuick)
        XCTAssertEqual(s.title, "随时练 · 平板支撑")
        // 编码往返；旧版手表没有这个键 = 不是随时练
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchFinishedSession.self, from: WatchCoding.encode(f)))
        XCTAssertEqual(decoded.isQuick, true)
        f.isQuick = nil
        XCTAssertFalse(WatchPayloadMapper.workoutSession(from: f).isQuick)
    }

    // MARK: 历史 / 容量 / 纪录照常算

    func testQuickIncludedInHistoryVolumeAndRecords() {
        let (q, _) = finishedQuick("俯卧撑", at: .now.addingTimeInterval(-600), sets: [WorkoutSet(reps: 15, done: true), WorkoutSet(reps: 12, done: true)])
        XCTAssertEqual(WeeklyVolume.sets(in: [q])[.chest], 2, "部位训练组数包含随时练")
        XCTAssertEqual(SessionStore.history(of: "俯卧撑", in: [q]).first?.session.uid, q.uid)
        XCTAssertNotNil(PersonalRecords.all([q]).first { $0.name == "俯卧撑" })
        // 下次再练这个动作：带入上次（随时练）的成绩
        XCTAssertEqual(SessionStore.previousSet("俯卧撑", variant: nil, index: 1, sessions: [q], excluding: "")?.reps, 12)

        let (w, _) = finishedQuick("卧推", at: .now.addingTimeInterval(-300), sets: [WorkoutSet(weight: 60, reps: 8, done: true)])
        XCTAssertEqual(w.totalVolume, 480)
    }

    func testWatchQuickListHasNoSuggestedValues() {
        let (q, _) = finishedQuick("平板支撑", at: .now.addingTimeInterval(-600), sets: [WorkoutSet(seconds: 60, done: true)])
        let bench = PlanExercise(from: ExerciseLibrary.named("卧推")!)
        let day = WatchPayloadMapper.day(PlanDay(weekdayIndex: 0, title: "推", focus: "", isRest: false,
                                                 exercises: [bench, PlanExercise(from: ExerciseLibrary.named("跑步")!)]))
        let list = WatchPayloadMapper.quickExercises(sessions: [q], plan: [day])
        XCTAssertEqual(list.map(\.name), ["平板支撑", "卧推"], "最近练过的在前；只有力量类动作")
        XCTAssertTrue(list.allSatisfy { $0.reps == 0 && $0.seconds == 0 && $0.sets == QuickTraining.defaultSets })
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: [PlanDay(weekdayIndex: 0, title: "推", focus: "", isRest: false, exercises: [bench])])
        let payload = WatchPayloadMapper.payload(plan: plan, sessions: [q])
        XCTAssertEqual(payload.quick?.first?.name, "平板支撑")
        XCTAssertEqual(payload.previousSets["平板支撑"]?.first?.seconds, 60, "随时练的动作也带上次成绩")
    }
}
