import XCTest
@testable import ZiLv

/// 今天练了和计划同类型的：自动算完成（类型不同仍然问）
final class RollingAutoCompleteTests: XCTestCase {
    private func record(_ name: String, _ c: ExerciseCategory, at d: Date = .now) -> WorkoutRecord {
        WorkoutRecord(date: d, exerciseName: name, category: c, durationMinutes: 30, met: 6, calories: 200, note: "")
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
}
