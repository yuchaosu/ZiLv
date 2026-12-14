import XCTest
@testable import ZiLv

/// 今天练了和计划同类型的：自动算完成（类型不同仍然问）
final class RollingAutoCompleteTests: XCTestCase {
    private func record(_ name: String, _ c: ExerciseCategory, at d: Date = .now, minutes: Double = 30) -> WorkoutRecord {
        WorkoutRecord(date: d, exerciseName: name, category: c, durationMinutes: minutes, met: 6, calories: 200, note: "")
    }

    /// 有氧要单次够时长（默认 45 分钟）才算：两次 30 分钟的走路不算
    func testCardioNeedsOneLongEnoughSession() {
        let short = [record("步行", .cardio, minutes: 30), record("步行", .cardio, minutes: 30)]
        XCTAssertFalse(RollingPlanner.kindsDone(records: short, sessions: [], on: .now, cardioMinimum: 45).contains(.cardio))
        XCTAssertTrue(RollingPlanner.kindsDone(records: [record("跑步", .cardio, minutes: 50)], sessions: [], on: .now,
                                               cardioMinimum: 45).contains(.cardio))
        let dates = RollingPlanner.addOnDates(records: short + [record("跑步", .cardio, minutes: 46)], sessions: [], cardioMinimum: 45)
        XCTAssertEqual(dates[.cardio]?.count, 1, "只有那次 46 分钟的跑步算")
        XCTAssertNil(RollingPlanner.addOnDates(records: short, sessions: [], cardioMinimum: 45)[.cardio])
    }

    func testCardioMinimumFollowsPlanMinutes() {
        var s = RollingSettings.rollingDefault(restBudget: 1)
        XCTAssertEqual(RollingPlanner.cardioMinimum(s), 45)
        s.cardio.minutes = 30
        XCTAssertEqual(RollingPlanner.cardioMinimum(s), 30)
    }

    func testKindsDoneToday() {
        let kinds = RollingPlanner.kindsDone(records: [record("跑步", .cardio), record("卧推", .strength)], sessions: [], on: .now)
        XCTAssertEqual(kinds, [.cardio, .strength])
    }

    func testOtherDaysAndDailyActivityIgnored() {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        let kinds = RollingPlanner.kindsDone(records: [record("跑步", .cardio, at: yesterday), record("走路", .daily)], sessions: [], on: .now)
        XCTAssertTrue(kinds.isEmpty)
    }

    func testHIITByName() {
        XCTAssertEqual(RollingPlanner.kindsDone(records: [record("HIIT 20 分钟", .cardio)], sessions: [], on: .now), [.hiit])
    }

    private func session(_ names: [String]) -> WorkoutSession {
        let ex = names.map { n -> SessionExercise in
            var set = WorkoutSet(weight: 50, reps: 8)
            set.done = true
            return SessionExercise(exercise: ExerciseLibrary.named(n)!, sets: [set])
        }
        let s = WorkoutSession(exercises: ex, startedAt: .now.addingTimeInterval(-3600))
        s.endedAt = .now
        return s
    }

    private func day(_ names: [String]) -> PlanDay {
        PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false,
                exercises: names.map { PlanExercise(from: ExerciseLibrary.named($0)!) })
    }

    /// 力量日：做的动作和计划完全一样才自动完成，否则要问
    func testStrengthMustMatchPlanExactly() {
        let plan = day(["卧推", "哑铃推举"])
        XCTAssertTrue(RollingPlanner.strengthMatchesPlan(plan, sessions: [session(["卧推", "哑铃推举"])], on: .now))
        XCTAssertFalse(RollingPlanner.strengthMatchesPlan(plan, sessions: [session(["卧推"])], on: .now), "少做了一个")
        XCTAssertFalse(RollingPlanner.strengthMatchesPlan(plan, sessions: [session(["卧推", "哑铃推举", "深蹲"])], on: .now), "多了计划外的")
        XCTAssertFalse(RollingPlanner.strengthMatchesPlan(plan, sessions: [session(["深蹲"])], on: .now), "完全不同")
        XCTAssertFalse(RollingPlanner.strengthMatchesPlan(plan, sessions: [], on: .now), "看不出做了什么：问")
    }
}
