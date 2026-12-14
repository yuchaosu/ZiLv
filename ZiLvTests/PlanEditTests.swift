import XCTest
import SwiftData
@testable import ZiLv

@MainActor
final class PlanEditTests: XCTestCase {
    func testDefaultsFromLibrary() throws {
        let squat = try XCTUnwrap(ExerciseLibrary.named("深蹲"))
        let s = PlanExercise(from: squat)
        XCTAssertEqual(s.sets, 3)
        XCTAssertEqual(s.reps, "10", "默认 3 组 × 10 次（逐组表）")
        XCTAssertEqual(s.plannedSets, Array(repeating: PlannedSet(reps: 10), count: 3))
        XCTAssertEqual(s.restSeconds, 90)
        XCTAssertEqual(s.durationMinutes, CalorieCalculator.strengthMinutes(sets: 3, restSeconds: 90).rounded())

        let run = try XCTUnwrap(ExerciseLibrary.named("跑步"))
        let r = PlanExercise(from: run)
        XCTAssertEqual(r.sets, 0)
        XCTAssertEqual(r.durationMinutes, 20)
    }

    func testBlankPlanAndUpdateDay() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let plan = WorkoutPlan.blank(goal: .gainMuscle)
        context.insert(plan)
        XCTAssertEqual(plan.days.count, 7)
        XCTAssertTrue(plan.days.allSatisfy(\.isRest))

        var monday = try XCTUnwrap(plan.days.first { $0.weekdayIndex == 0 })
        monday.isRest = false
        monday.title = "上肢推"
        monday.exercises = [PlanExercise(from: ExerciseLibrary.named("卧推")!), PlanExercise(from: ExerciseLibrary.named("俯卧撑")!)]
        monday.exercises[0].sets = 5
        monday.exercises[0].recomputeStrengthMinutes()
        monday.exercises.move(fromOffsets: [1], toOffset: 0)
        plan.update(monday, context: context)

        let saved = try XCTUnwrap(plan.days.first { $0.weekdayIndex == 0 })
        XCTAssertFalse(saved.isRest)
        XCTAssertEqual(saved.title, "上肢推")
        XCTAssertEqual(saved.exercises.map(\.name), ["俯卧撑", "卧推"])
        XCTAssertEqual(saved.exercises[1].sets, 5)
        XCTAssertEqual(plan.days.count, 7)
        // 手表收到的计划里也是新内容
        let payload = WatchPayloadMapper.payload(plan: plan, sessions: [])
        XCTAssertEqual(payload.days.first { $0.weekdayIndex == 0 }?.exercises.map(\.name), ["俯卧撑", "卧推"])
    }
}

final class DayKindTests: XCTestCase {
    func testInferAndSet() throws {
        let squat = PlanExercise(from: ExerciseLibrary.named("深蹲")!)
        let run = PlanExercise(from: ExerciseLibrary.named("跑步")!)
        var d = PlanDay(weekdayIndex: 0, title: "A", focus: "", isRest: false, exercises: [run])
        XCTAssertEqual(d.kind, .cardio)
        d.exercises.append(squat)
        XCTAssertEqual(d.kind, .strength)
        d.kind = .cardio                        // 用户手动指定优先
        XCTAssertEqual(d.kind, .cardio)
        d.kind = .rest
        XCTAssertTrue(d.isRest)
        XCTAssertEqual(d.kind, .rest)
        d.kind = .strength
        XCTAssertFalse(d.isRest)
    }

    /// 旧版本保存的计划没有 kindRaw 字段，也能正常解码
    func testDecodeLegacyDay() throws {
        let json = #"{"id":"\#(UUID().uuidString)","weekdayIndex":2,"title":"休息","focus":"","isRest":true,"exercises":[]}"#
        let d = try JSONDecoder().decode(PlanDay.self, from: Data(json.utf8))
        XCTAssertNil(d.kindRaw)
        XCTAssertEqual(d.kind, .rest)
    }

    /// 计划详情直接加动作：休息日加第一个动作时按动作类型改成训练日，标题跟着改
    func testAppendExerciseConvertsRestDay() throws {
        var rest = PlanDay(weekdayIndex: 2, title: "休息日", focus: "", isRest: true, exercises: [])
        let id = rest.appendExercise(try XCTUnwrap(ExerciseLibrary.named("深蹲")))
        XCTAssertEqual(rest.kind, .strength)
        XCTAssertEqual(rest.title, DayKind.strength.title)
        XCTAssertEqual(rest.exercises.map(\.id), [id])

        var rest2 = PlanDay(weekdayIndex: 3, title: "休息日", focus: "", isRest: true, exercises: [])
        rest2.appendExercise(try XCTUnwrap(ExerciseLibrary.named("跑步")))
        XCTAssertEqual(rest2.kind, .cardio)

        // 已是训练日：只追加，不改标题
        var legs = PlanDay(weekdayIndex: 0, title: "腿", focus: "", isRest: false, exercises: [])
        legs.appendExercise(try XCTUnwrap(ExerciseLibrary.named("跑步")))
        legs.appendExercise(try XCTUnwrap(ExerciseLibrary.named("深蹲")))
        XCTAssertEqual(legs.title, "腿")
        XCTAssertEqual(legs.exercises.count, 2)
    }
}
