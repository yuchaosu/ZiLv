import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

@MainActor
final class WatchSyncTests: XCTestCase {
    private func planExercise(_ name: String, sets: Int, reps: String, minutes: Double = 0, rest: Int = 90) -> PlanExercise {
        PlanExercise(name: name, categoryRaw: ExerciseCategory.strength.rawValue, met: 5, sets: sets, reps: reps,
                     durationMinutes: minutes, restSeconds: rest, tip: "")
    }

    func testLeadingNumberParsing() {
        XCTAssertEqual(WatchPlanExercise.leadingNumber("8-10 次"), 8)
        XCTAssertEqual(WatchPlanExercise.leadingNumber("12-15 次"), 12)
        XCTAssertEqual(WatchPlanExercise.leadingNumber("45 秒"), 45)
        XCTAssertEqual(WatchPlanExercise.leadingNumber("稳态"), 0)
    }

    func testPlanExerciseConversion() throws {
        let bench = try XCTUnwrap(WatchPayloadMapper.exercise(planExercise("卧推", sets: 4, reps: "6-8 次", rest: 120)))
        XCTAssertEqual(bench.recordType, .weightReps)
        XCTAssertEqual(bench.sets, 4)
        XCTAssertEqual(bench.reps, 7, "旧计划「6-8」取中间值")
        XCTAssertNil(bench.setPlans, "旧计划不发逐组表")
        XCTAssertEqual(bench.plannedSets, Array(repeating: PlannedSet(reps: 7), count: 4), "手表换算出同样的表")
        XCTAssertEqual(bench.restSeconds, 120)
        XCTAssertEqual(bench.weightStep, 2.5)
        XCTAssertTrue(bench.isStrength)

        let plank = try XCTUnwrap(WatchPayloadMapper.exercise(planExercise("平板支撑", sets: 3, reps: "45 秒", rest: 30)))
        XCTAssertEqual(plank.recordType, .time)
        XCTAssertEqual(plank.seconds, 45)
        XCTAssertEqual(plank.reps, 0)

        // 有氧：按时长，作为一组，不计组间休息
        let run = try XCTUnwrap(WatchPayloadMapper.exercise(planExercise("跑步", sets: 0, reps: "稳态", minutes: 25, rest: 0)))
        XCTAssertEqual(run.recordType, .distanceTime)
        XCTAssertEqual(run.seconds, 1500)
        XCTAssertEqual(run.restSeconds, 0)
        XCTAssertEqual(run.healthActivityRaw, HKWorkoutActivityType.running.rawValue)
        XCTAssertEqual(run.initialSets(previous: []).count, 1)

        // 未设置休息时间的自重动作默认 60 秒
        let pushup = try XCTUnwrap(WatchPayloadMapper.exercise(planExercise("俯卧撑", sets: 3, reps: "15 次", rest: 0)))
        XCTAssertEqual(pushup.recordType, .reps)
        XCTAssertEqual(pushup.restSeconds, 60)

        XCTAssertNil(WatchPayloadMapper.exercise(planExercise("不存在的动作", sets: 3, reps: "10 次")))
    }

    func testAutoSetMotionFromLibrary() throws {
        func motion(_ name: String) throws -> AutoSetMotion? {
            try XCTUnwrap(WatchPayloadMapper.exercise(planExercise(name, sets: 3, reps: "8 次", rest: 90))).autoSetMotion
        }
        XCTAssertEqual(try motion("卧推"), .press)
        XCTAssertEqual(try motion("深蹲"), .legs)
        XCTAssertEqual(try motion("二头弯举"), .arms)
        XCTAssertEqual(try motion("腿举"), .unsupported)
        XCTAssertEqual(try motion("髋外展机"), .unsupported)
        XCTAssertEqual(try motion("平板支撑"), .unsupported)
        // 旧数据没有这个字段时手表按动作名判断
        var old = try XCTUnwrap(WatchPayloadMapper.exercise(planExercise("坐姿腿弯举", sets: 3, reps: "10 次", rest: 60)))
        old.autoSetMotion = nil
        XCTAssertEqual(old.resolvedAutoSetMotion, .unsupported)
    }

    func testPlanPayloadAndActivityType() throws {
        let days = [
            PlanDay(weekdayIndex: 0, title: "上肢", focus: "胸", isRest: false,
                    exercises: [planExercise("卧推", sets: 3, reps: "8-10 次"), planExercise("跑步", sets: 0, reps: "稳态", minutes: 10)]),
            PlanDay(weekdayIndex: 1, title: "有氧", focus: "", isRest: false,
                    exercises: [planExercise("跑步", sets: 0, reps: "稳态", minutes: 30)]),
            PlanDay(weekdayIndex: 2, title: "休息", focus: "", isRest: true, exercises: []),
        ]
        let plan = WorkoutPlan(goal: .gainMuscle, title: "测试计划", summary: "", days: days)
        let previous = WorkoutSession(title: "上次", exercises: [
            SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [
                WorkoutSet(kind: .warmup, weight: 40, reps: 10, done: true),
                WorkoutSet(weight: 60, reps: 8, done: true),
                WorkoutSet(weight: 65, reps: 5, done: false),
            ]),
        ], startedAt: .now.addingTimeInterval(-86400))
        previous.endedAt = .now.addingTimeInterval(-86400 + 3600)

        let payload = WatchPayloadMapper.payload(plan: plan, sessions: [previous])
        XCTAssertEqual(payload.planTitle, "测试计划")
        XCTAssertEqual(payload.sortedDays.map(\.weekdayIndex), [0, 1, 2])
        XCTAssertEqual(payload.days[0].activityTypeRaw, HKWorkoutActivityType.traditionalStrengthTraining.rawValue)
        XCTAssertEqual(payload.days[1].activityTypeRaw, HKWorkoutActivityType.running.rawValue)
        XCTAssertEqual(payload.previousSets["卧推"]?.count, 2, "只带上次完成的组")
        XCTAssertNil(payload.previousSets["跑步"])

        // 能经过编码往返
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchPlanPayload.self, from: WatchCoding.encode(payload)))
        XCTAssertEqual(decoded.days, payload.days)

        // 初始组：组数按计划（旧计划「3 组 × 8-10」= 3 组 × 9）；数值是灰色参考值：计划这一组 → 上次同一类型的同一组
        let bench = payload.days[0].exercises[0]
        let sets = bench.initialSets(previous: payload.previousSets["卧推"] ?? [])
        XCTAssertEqual(sets.count, 3, "组数按计划")
        XCTAssertEqual(sets.map(\.kind), [.working, .working, .working])
        XCTAssertEqual(sets.map(\.weight), [0, 0, 0], "不当作已填")
        XCTAssertEqual(sets.map(\.hint), Array(repeating: SetHint(weight: 60, reps: 9), count: 3),
                       "重量按上次正式组，次数按计划")
        XCTAssertFalse(sets.contains(where: \.done))
        // 没有上次记录时只按计划
        XCTAssertEqual(bench.initialSets(previous: []).map(\.hint?.reps), [9, 9, 9])
    }

    func testVolumeExcludesWarmupAndUndone() {
        let ex = WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90, sets: [
            WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true),
            WatchSetDTO(weight: 60, reps: 8, done: true),
            WatchSetDTO(kind: .drop, weight: 50, reps: 6, done: true),
            WatchSetDTO(weight: 60, reps: 8, done: false),
        ])
        XCTAssertEqual(ex.volume, 60 * 8 + 50 * 6)
        let f = finished(exercises: [ex])
        XCTAssertEqual(f.totalVolume, 780)
        XCTAssertEqual(f.doneSetCount, 3)
        XCTAssertEqual(f.duration, 1800, accuracy: 0.1)
    }

    func testFinishedSessionToWorkoutSession() {
        let f = finished(exercises: [
            WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 120, sets: [
                WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true),
                WatchSetDTO(kind: .failure, weight: 60, reps: 8, done: true),
            ]),
            WatchFinishedExercise(name: "不存在的动作", recordType: .reps, restSeconds: 60, sets: [WatchSetDTO(reps: 5, done: true)]),
        ])
        let s = WatchPayloadMapper.workoutSession(from: f)
        XCTAssertEqual(s.uid, f.uid)
        XCTAssertEqual(s.title, "上肢推")
        XCTAssertEqual(s.startedAt, f.startedAt)
        XCTAssertEqual(s.endedAt, f.endedAt)
        XCTAssertFalse(s.isActive)
        XCTAssertEqual(s.exercises.count, 1)
        XCTAssertEqual(s.exercises[0].restSeconds, 120)
        XCTAssertEqual(s.exercises[0].sets.map(\.kind), [.warmup, .failure])
        XCTAssertEqual(s.totalVolume, 480)
        XCTAssertEqual(s.doneSetCount, 2)
    }

    func testReceiveCreatesRecordWithMeasuredCaloriesAndDedupes() throws {
        let container = try ModelContainer(for: UserProfile.self, WorkoutRecord.self, WorkoutPlan.self, WorkoutSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        context.insert(UserProfile())
        let hkID = UUID()
        // 之前从"健康"手动导入过手表的这条训练
        context.insert(WorkoutRecord(exerciseName: "力量训练（综合）", category: .strength, durationMinutes: 30, met: 5,
                                     calories: 100, healthWorkoutID: hkID.uuidString, importedFromHealth: true))
        var f = finished(exercises: [
            WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90, sets: [
                WatchSetDTO(weight: 60, reps: 8, done: true), WatchSetDTO(weight: 60, reps: 8, done: true),
            ]),
        ])
        f.healthWorkoutUUID = hkID.uuidString
        f.activeEnergyKcal = 187

        WatchSync.shared.receive(f, context: context)
        WatchSync.shared.receive(f, context: context) // 重复传输

        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, 1)
        let records = try context.fetch(FetchDescriptor<WorkoutRecord>())
        XCTAssertEqual(records.count, 1, "替换掉导入的那条，且不重复创建")
        let r = try XCTUnwrap(records.first)
        XCTAssertEqual(r.sessionUID, f.uid)
        XCTAssertEqual(r.calories, 187)
        XCTAssertEqual(r.healthWorkoutID, hkID.uuidString)
        XCTAssertTrue(r.importedFromHealth)
        XCTAssertEqual(r.sets, 2)
        XCTAssertEqual(r.durationMinutes, 30, accuracy: 0.01)
    }

    private func finished(exercises: [WatchFinishedExercise]) -> WatchFinishedSession {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        return WatchFinishedSession(uid: UUID().uuidString, title: "上肢推", planWeekdayIndex: 0, startedAt: start,
                                    endedAt: start.addingTimeInterval(1800), exercises: exercises,
                                    healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: 120)
    }
}

@MainActor
final class WatchLiveSyncTests: XCTestCase {
    private func state(sentAt: Date, done: Bool = false) -> WatchLiveState {
        WatchLiveState(uid: "t1", title: "上肢", startedAt: sentAt.addingTimeInterval(-600), elapsed: 600, sentAt: sentAt,
                       heartRate: 120, activeEnergy: 50,
                       exercises: [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90,
                                                         sets: [WatchSetDTO(weight: 60, reps: 8, done: done), WatchSetDTO(weight: 60, reps: 8)])],
                       current: 0, currentSet: 0, restEnd: nil, restTotal: 90, isPaused: false)
    }

    func testCommandsRoundTrip() throws {
        let cmds: [WatchLiveCommand] = [.toggleSet(exercise: 1, set: 2), .addSet(exercise: 0), .editSet(exercise: 0, set: 1, weight: 62.5, reps: 6),
                                        .skipRest, .shiftRest(-15), .togglePause, .finish]
        for c in cmds {
            XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(c)), c)
        }
        let s = state(sentAt: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(WatchCoding.decode(WatchLiveState.self, from: WatchCoding.encode(s)), s)
    }

    func testElapsedAndCounts() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        var s = state(sentAt: t, done: true)
        XCTAssertEqual(s.elapsed(at: t.addingTimeInterval(30)), 630)
        s.isPaused = true
        XCTAssertEqual(s.elapsed(at: t.addingTimeInterval(30)), 600, "暂停时不走")
        XCTAssertEqual(s.doneSetCount, 1)
        XCTAssertEqual(s.totalSetCount, 2)
    }

    func testOutOfOrderAndEnded() {
        let sync = WatchSync.shared
        let t = Date()
        sync.handleLive(state(sentAt: t, done: true))
        sync.handleLive(state(sentAt: t.addingTimeInterval(-5), done: false))   // 晚到的旧状态
        XCTAssertEqual(sync.liveFromWatch?.doneSetCount, 1, "旧状态不覆盖新状态")
        XCTAssertFalse(sync.liveIsStale(now: t.addingTimeInterval(10)))
        XCTAssertTrue(sync.liveIsStale(now: t.addingTimeInterval(31)))
        sync.handleLiveEnded(uid: "other")
        XCTAssertNotNil(sync.liveFromWatch)
        sync.handleLiveEnded(uid: "t1")
        XCTAssertNil(sync.liveFromWatch)
    }
}

final class TrainingEditsTests: XCTestCase {
    private func ex(_ name: String, done: Int, total: Int) -> WatchFinishedExercise {
        WatchFinishedExercise(name: name, recordType: .weightReps, restSeconds: 90,
                              sets: (0..<total).map { WatchSetDTO(weight: 50, reps: 8, done: $0 < done) })
    }
    private func pe(_ name: String, sets: Int = 4) -> WatchPlanExercise {
        WatchPlanExercise(name: name, recordType: .weightReps, sets: sets, reps: 10, seconds: 0, restSeconds: 60, met: 5,
                          isStrength: true, healthActivityRaw: 50, prescription: "")
    }

    func testMoveKeepsCurrentExerciseAndPlanAligned() {
        var items = ["A", "B", "C", "D"]
        var plan = ["a", "b", "c", "d"]
        // 当前在 B（1），把 D 提到最前：当前变为 2，仍是 B
        var cur = TrainingEdits.move(&items, plan: &plan, from: 3, to: 0, current: 1)
        XCTAssertEqual(items, ["D", "A", "B", "C"])
        XCTAssertEqual(plan, ["d", "a", "b", "c"])
        XCTAssertEqual(items[cur], "B")
        // 移动当前动作本身
        cur = TrainingEdits.move(&items, plan: &plan, from: cur, to: 3, current: cur)
        XCTAssertEqual(items[cur], "B")
        XCTAssertEqual(cur, 3)
        // 越界不变
        XCTAssertEqual(TrainingEdits.move(&items, plan: &plan, from: 9, to: 0, current: 2), 2)
    }

    func testReplaceUntouchedExerciseInPlace() {
        var exs = [ex("卧推", done: 0, total: 3), ex("划船", done: 0, total: 3)]
        var plan = [pe("卧推"), pe("划船")]
        let i = TrainingEdits.replace(&exs, plan: &plan, index: 0, with: pe("哑铃卧推", sets: 4),
                                      previous: [WatchSetDTO(weight: 24, reps: 10, done: true)])
        XCTAssertEqual(i, 0)
        XCTAssertEqual(exs.map(\.name), ["哑铃卧推", "划船"])
        XCTAssertEqual(exs[0].sets.count, 3, "保持原来剩余的组数")
        XCTAssertEqual(exs[0].sets[0].hint?.weight, 24, "新动作上次的重量作灰色参考值")
        XCTAssertEqual(exs[0].restSeconds, 60)
        XCTAssertEqual(plan.map(\.name), ["哑铃卧推", "划船"])
    }

    func testReplaceStartedExerciseKeepsDoneSets() {
        var exs = [ex("卧推", done: 2, total: 4)]
        var plan = [pe("卧推")]
        let i = TrainingEdits.replace(&exs, plan: &plan, index: 0, with: pe("器械推胸"), previous: [])
        XCTAssertEqual(i, 1)
        XCTAssertEqual(exs.map(\.name), ["卧推", "器械推胸"])
        XCTAssertEqual(exs[0].sets.count, 2)
        XCTAssertTrue(exs[0].sets.allSatisfy(\.done))
        XCTAssertEqual(exs[1].sets.count, 2, "剩下 2 组换成新动作")
        XCTAssertTrue(exs[1].sets.allSatisfy { !$0.done })
        XCTAssertEqual(plan.count, 2)
    }

    func testNewCommandsRoundTrip() {
        let cmds: [WatchLiveCommand] = [.moveExercise(from: 3, to: 0), .replaceExercise(index: 1, with: pe("深蹲"), previous: [WatchSetDTO(weight: 80, reps: 5)]),
                                        .addExercise(pe("硬拉"), previous: []), .removeExercise(index: 2), .removeSet(exercise: 0, set: 1),
                                        .setRest(exercise: 1, seconds: 150)]
        for c in cmds { XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(c)), c) }
    }
}

@MainActor
final class PhoneSessionBridgeTests: XCTestCase {
    private func session() -> [SessionExercise] {
        [SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 60, reps: 8, done: true), WorkoutSet(weight: 60, reps: 8), WorkoutSet(weight: 60, reps: 8)]),
         SessionExercise(exercise: ExerciseLibrary.named("深蹲")!, sets: [WorkoutSet(weight: 80, reps: 5), WorkoutSet(weight: 80, reps: 5)])]
    }

    func testRoundTripThroughWatchFormatKeepsMetadata() {
        var ex = session()
        ex[0].note = "肩膀注意"
        let w = PhoneSessionBridge.watchExercises(ex)
        XCTAssertEqual(w.map(\.name), ["卧推", "深蹲"])
        XCTAssertEqual(w[0].sets.filter(\.done).count, 1)
        var edited = w
        edited[0].sets[1].done = true
        edited[0].sets[1].weight = 62.5
        edited.swapAt(0, 1)   // 手表上调整了顺序
        let back = PhoneSessionBridge.sessionExercises(edited, existing: ex)
        XCTAssertEqual(back.map(\.name), ["深蹲", "卧推"])
        XCTAssertEqual(back[1].note, "肩膀注意", "保留 iPhone 上的备注等信息")
        XCTAssertEqual(back[1].sets[1].weight, 62.5)
        XCTAssertTrue(back[1].sets[1].done)
        XCTAssertEqual(back[1].met, ex[0].met)
    }

    func testCurrentIsFirstUnfinishedSet() {
        let (c, s) = PhoneSessionBridge.current(session())
        XCTAssertEqual(c, 0); XCTAssertEqual(s, 1)
    }

    func testApplyCommandsOnPhoneSession() {
        var ex = session()
        var end: Date?
        var total = 90.0
        PhoneSessionBridge.apply(.toggleSet(exercise: 0, set: 1), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertTrue(ex[0].sets[1].done)
        XCTAssertNotNil(end, "完成一组开始休息")
        PhoneSessionBridge.apply(.skipRest, to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertNil(end)
        PhoneSessionBridge.apply(.startRest(seconds: 120), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(total, 120)
        PhoneSessionBridge.apply(.editRemaining(exercise: 1, weight: 85, reps: 4), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[1].sets.map(\.weight), [85, 85])
        PhoneSessionBridge.apply(.moveExercise(from: 1, to: 0), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex.map(\.name), ["深蹲", "卧推"])
        PhoneSessionBridge.apply(.setRest(exercise: 0, seconds: 150), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].restSeconds, 150)
        PhoneSessionBridge.apply(.addSet(exercise: 0), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].sets.count, 3)
        PhoneSessionBridge.apply(.removeSet(exercise: 0, set: 2), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].sets.count, 2)
        PhoneSessionBridge.apply(.addExercise(WatchPlanExercise(name: "硬拉", recordType: .weightReps, sets: 3, reps: 5, seconds: 0, restSeconds: 120, met: 6, isStrength: true, healthActivityRaw: 50, prescription: ""), previous: []),
                                 to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex.last?.name, "硬拉")
    }

    func testPhoneStateCarriesOriginAndPrevious() throws {
        let s = WatchLiveState(uid: "p1", title: "上肢", startedAt: .now, elapsed: 0, sentAt: .now, heartRate: 0, activeEnergy: 0,
                               exercises: PhoneSessionBridge.watchExercises(session()), current: 0, currentSet: 1, restEnd: nil,
                               restTotal: 90, isPaused: false, origin: .phone, previousSets: ["卧推": [WatchSetDTO(weight: 57.5, reps: 8, done: true)]])
        let d = try XCTUnwrap(WatchCoding.decode(WatchLiveState.self, from: WatchCoding.encode(s)))
        XCTAssertEqual(d.origin, .phone)
        XCTAssertEqual(d.previousSets?["卧推"]?.first?.weight, 57.5)
        XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(WatchLiveCommand.syncTraining(exercises: s.exercises, current: 1, currentSet: 0))),
                       .syncTraining(exercises: s.exercises, current: 1, currentSet: 0))
    }
}

final class FollowLastSessionTests: XCTestCase {
    func testInitialSetsFollowPlanTableWithLastSessionHints() {
        var pe = WatchPlanExercise(name: "卧推", recordType: .weightReps, sets: 3, reps: 10, seconds: 0, restSeconds: 90, met: 5,
                                   isStrength: true, healthActivityRaw: 50, prescription: "")
        // 没有记录：按计划 3 组 × 10 次（参考值）
        XCTAssertEqual(pe.initialSets(previous: []).map(\.hint?.reps), [10, 10, 10])
        // 计划：热身 + 2 组正式 + 递减组；上次做了热身 + 4 组正式 + 1 个递减组
        pe.setPlans = [PlannedSet(kind: .warmup), PlannedSet(reps: 10), PlannedSet(reps: 10), PlannedSet(kind: .drop)]
        pe.sets = 4
        let prev = [WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true)]
            + (0..<4).map { _ in WatchSetDTO(weight: 62.5, reps: 8, done: true) }
            + [WatchSetDTO(kind: .drop, weight: 45, reps: 12, done: true)]
        let next = pe.initialSets(previous: prev)
        XCTAssertEqual(next.count, 4, "组数按计划")
        XCTAssertEqual(next.map(\.kind), [.warmup, .working, .working, .drop])
        XCTAssertEqual(next.map(\.hint?.weight), [40, 62.5, 62.5, 45], "同一类型的同一组")
        XCTAssertEqual(next.map(\.hint?.reps), [10, 10, 10, 12], "计划填了的次数优先")
        XCTAssertEqual(next.map(\.weight), [0, 0, 0, 0])
        XCTAssertTrue(next.allSatisfy { !$0.done && $0.filled == [] })
    }
}
