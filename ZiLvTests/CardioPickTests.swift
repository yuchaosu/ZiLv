import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

/// 有氧 / HIIT 不预设项目：计划里只写「有氧」，开始时选这次做什么
final class CardioPickTests: XCTestCase {
    let cal = Calendar.mondayFirst
    func dec(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))! }

    func cardioSession(_ name: String, at d: Date) -> WorkoutSession {
        let s = WorkoutSession(title: name, exercises: [SessionExercise(exercise: ExerciseLibrary.named(name)!,
                                                                        sets: [WorkoutSet(seconds: 1200, done: true)])],
                               startedAt: d)
        s.endedAt = d.addingTimeInterval(1200)
        return s
    }

    /// 排程输出不带具体项目：旧数据里存的项目也不再用；柔韧仍按设置（默认拉伸）
    @MainActor
    func testScheduleHasNoPresetActivity() {
        var s = RollingSettings.rollingDefault()
        s.cardio = AddOnRule(kind: .cardio, frequency: .daily, placement: .afterStrength, exerciseName: "椭圆机", minutes: 25)
        s.hiit = AddOnRule(kind: .hiit, frequency: .daily, exerciseName: "动感单车")
        let cardio = RollingPlanner.addOnExercise(.cardio, settings: s)
        XCTAssertEqual(cardio?.name, "有氧")
        XCTAssertEqual(cardio?.addOnPick, .cardio)
        XCTAssertEqual(cardio?.durationMinutes, 25, "用户自己填的时长照用")
        let hiit = RollingPlanner.addOnExercise(.hiit, settings: s)
        XCTAssertEqual(hiit?.name, "HIIT")
        XCTAssertEqual(hiit?.addOnPick, .hiit)
        let mobility = RollingPlanner.addOnExercise(.mobility, settings: s)
        XCTAssertEqual(mobility?.name, "拉伸")
        XCTAssertNil(mobility?.addOnPick)
        XCTAssertEqual(s.cardio.effectiveExerciseName, "有氧")

        // 新生成的计划不替用户填项目
        let plan = RollingPlanner.generate(options: PlanOptions(goal: .gainMuscle, experience: .intermediate, daysPerWeek: 4,
                                                                minutesPerSession: 60, hasGym: true),
                                           profile: UserProfile(), mode: .rolling,
                                           cardio: AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .separateDay))
        XCTAssertEqual(plan.rollingSettings.cardio.exerciseName, "")
    }

    /// 旧计划 JSON 里的 exerciseName 仍能读出（字段保留），只是不再用于排程
    @MainActor
    func testOldSettingsStillDecode() throws {
        let json = #"{"mode":"rolling","cardio":{"kind":"cardio","frequency":"daily","placement":"afterStrength","exerciseName":"椭圆机"}}"#
        let s = try JSONDecoder().decode(RollingSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.cardio.exerciseName, "椭圆机")
        XCTAssertEqual(RollingPlanner.addOnExercise(.cardio, settings: s)?.name, "有氧")
    }

    /// 选择列表：最近做过的在前（新的在前、不重复），再是动作库里其余的有氧
    @MainActor
    func testPickerOrderingRecentFirst() {
        let records = [
            WorkoutRecord(date: dec(5), exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 9.8, calories: 300),
            WorkoutRecord(date: dec(8), exerciseName: "划船机", category: .cardio, durationMinutes: 20, met: 7, calories: 150),
            WorkoutRecord(date: dec(9), exerciseName: "有氧", category: .cardio, durationMinutes: 20, met: 6.5, calories: 150),
            WorkoutRecord(date: dec(9), exerciseName: "深蹲", category: .strength, durationMinutes: 20, met: 5, calories: 100),
            WorkoutRecord(date: dec(3), exerciseName: "划船机", category: .cardio, durationMinutes: 20, met: 7, calories: 150),
        ]
        let sessions = [cardioSession("动感单车", at: dec(7))]
        let recent = CardioPick.recent(records: records, sessions: sessions)
        XCTAssertEqual(recent.map(\.name), ["划船机", "动感单车", "跑步"], "新的在前；不认得的「有氧」和力量动作不算")

        let all = CardioPick.options(recent: recent)
        XCTAssertEqual(Array(all.prefix(3)).map(\.name), ["划船机", "动感单车", "跑步"])
        XCTAssertEqual(all.count, ExerciseLibrary.byCategory(.cardio).count, "其余有氧都在，不重复")
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertEqual(CardioPick.options(recent: recent, query: "单车").map(\.name), ["动感单车"])
        XCTAssertEqual(CardioPick.recent(records: records, sessions: sessions, limit: 1).map(\.name), ["划船机"])
    }

    /// 这次的训练用选中的项目：时长保留，热量按选中项目的 MET
    @MainActor
    func testSessionGetsChosenActivity() {
        var s = RollingSettings.rollingDefault()
        s.cardio = AddOnRule(kind: .cardio, frequency: .daily, placement: .afterStrength, minutes: 30)
        let bench = PlanExercise(from: ExerciseLibrary.named("卧推")!)
        let placeholder = RollingPlanner.addOnExercise(.cardio, settings: s)!
        let list = [bench, placeholder]
        XCTAssertEqual(CardioPick.pendingKind(list), .cardio)
        let run = ExerciseLibrary.named("跑步")!
        let resolved = CardioPick.resolve(list, with: run)
        XCTAssertNil(CardioPick.pendingKind(resolved))
        XCTAssertEqual(resolved.map(\.name), ["卧推", "跑步"])
        XCTAssertEqual(resolved[1].id, placeholder.id)
        XCTAssertEqual(resolved[1].durationMinutes, 30)
        XCTAssertEqual(resolved[1].met, run.met)
        XCTAssertEqual(resolved[1].tip, placeholder.tip, "强度提示照旧")
        let session = PlanSessionBuilder.exercises(from: resolved, sessions: [])
        XCTAssertEqual(session.map(\.name), ["卧推", "跑步"])
        XCTAssertEqual(session.last?.sets.first?.seconds, 1800)
        // 没选之前占位动作进不了训练（避免记成不存在的动作）
        XCTAssertEqual(PlanSessionBuilder.exercises(from: list, sessions: []).map(\.name), ["卧推"])
        // 强度只让 MET 上下浮动
        XCTAssertEqual(CardioPick.met(run, intensity: .moderate), run.met)
        XCTAssertLessThan(CardioPick.met(run, intensity: .low), run.met)
    }

    /// 手表：今天的有氧不带具体项目，附上最近做过的项目；选了之后运动类型跟着项目
    @MainActor
    func testWatchPayloadHasRecentListAndNoFixedActivity() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let a = PlanDay(weekdayIndex: 0, title: "A", focus: "", isRest: false, exercises: [])
        let b = PlanDay(weekdayIndex: 1, title: "B", focus: "", isRest: false, exercises: [])
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: [a, b])
        var s = RollingSettings.rollingDefault(restBudget: 1)
        s.cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .separateDay, exerciseName: "椭圆机", minutes: 40)
        plan.rollingSettings = s
        container.mainContext.insert(plan)
        plan.cycleEvents = [CycleEvent(kind: .completed, date: dec(9), dayID: a.id)]
        let r = RollingScheduler.compute(RollingInput(cycle: RollingPlanner.cycleInfos(plan), settings: plan.rollingSettings,
                                                      events: plan.cycleEvents, start: dec(1), today: dec(10)), calendar: cal)
        XCTAssertEqual(r.today.status, .addOnDay(.cardio))
        let records = [WorkoutRecord(date: dec(6), exerciseName: "游泳（自由泳）", category: .cardio, durationMinutes: 30, met: 8, calories: 250)]
        let p = WatchPayloadMapper.payload(plan: plan, sessions: [cardioSession("跑步", at: dec(8))], records: records, now: dec(10), rolling: r)
        let today = try XCTUnwrap(p.today)
        XCTAssertEqual(today.exercises.map(\.name), ["有氧"], "不发预设的项目")
        XCTAssertFalse(today.exercises.contains { $0.name == "椭圆机" })
        XCTAssertEqual(today.exercises.first?.seconds, 2400)
        XCTAssertEqual(today.activityTypeRaw, HKWorkoutActivityType.mixedCardio.rawValue)
        XCTAssertEqual(p.cardioRecent?.map(\.name), ["跑步", "游泳（自由泳）"], "最近做过的在前")
        XCTAssertFalse(p.cardioOthers?.contains { $0.name == "跑步" } ?? true)
        XCTAssertEqual((p.cardioRecent?.count ?? 0) + (p.cardioOthers?.count ?? 0), ExerciseLibrary.byCategory(.cardio).count)
        XCTAssertEqual(p.previousSets["跑步"]?.first?.seconds, 1200, "最近做过的项目也带上次成绩")

        // 手表上选「跑步」：时长保留，运动类型按跑步
        let chosen = today.choosing(try XCTUnwrap(p.cardioRecent?.first))
        XCTAssertFalse(chosen.needsCardioPick)
        XCTAssertEqual(chosen.exercises.map(\.name), ["跑步"])
        XCTAssertEqual(chosen.exercises.first?.seconds, 2400)
        XCTAssertEqual(chosen.exercises.first?.id, today.exercises.first?.id)
        XCTAssertEqual(chosen.activityTypeRaw, HKWorkoutActivityType.running.rawValue)

        // 向后兼容：旧版 iPhone 发来的计划没有这些键也能读
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        json["cardioRecent"] = nil
        json["cardioOthers"] = nil
        let old = try JSONDecoder().decode(WatchPlanPayload.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.cardioRecent)
        XCTAssertNil(old.cardioOthers)

        // 不是有氧日：不带可选项目
        let plain = WatchPayloadMapper.payload(plan: plan, sessions: [], now: dec(10), rolling: nil)
        XCTAssertNil(plain.cardioRecent)
    }

    /// 旧版手表没选项目就开始了「有氧」：iPhone 照样收下这条训练
    @MainActor
    func testWatchSessionWithUnpickedCardioIsKept() {
        let f = WatchFinishedSession(uid: "x", title: "有氧", planWeekdayIndex: -1, startedAt: dec(10), endedAt: dec(10).addingTimeInterval(1800),
                                     exercises: [WatchFinishedExercise(name: "有氧", recordType: .time, restSeconds: 0,
                                                                       sets: [WatchSetDTO(seconds: 1800, done: true)])],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 200, averageHeartRate: nil)
        let s = WatchPayloadMapper.workoutSession(from: f)
        XCTAssertEqual(s.exercises.map(\.name), ["有氧"])
    }
}
