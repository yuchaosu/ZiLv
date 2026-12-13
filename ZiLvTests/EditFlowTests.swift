import XCTest
import SwiftData
@testable import ZiLv

/// 编辑流程里的细节逻辑：默认标题跟随类型、新训练日取消不留空日、计划页分区不用旧副本覆盖设置、出差日期、教练记忆未改不标记
@MainActor
final class EditFlowTests: XCTestCase {
    func testDefaultTitleFollowsKind() {
        XCTAssertTrue(PlanDay.isDefaultTitle("力量日"))
        XCTAssertTrue(PlanDay.isDefaultTitle("训练日"))
        // 「添加训练日」新建的默认名称也算默认，改类型时跟着改
        XCTAssertTrue(PlanDay.isDefaultTitle("训练日 4"))
        XCTAssertFalse(PlanDay.isDefaultTitle("上肢推"))
        XCTAssertFalse(PlanDay.isDefaultTitle("训练日加练"))
    }

    func testNewCycleDayIsAddedOnlyOnSave() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let plan = RollingPlanner.blank(goal: .gainMuscle)
        context.insert(plan)
        let before = plan.cycleDays.count
        // 打开编辑但取消：计划不变
        var d = PlanDay(weekdayIndex: before, title: "训练日 \(before + 1)", focus: "", isRest: false, exercises: [])
        d.kind = .strength
        XCTAssertEqual(plan.cycleDays.count, before)
        // 保存：追加到循环末尾
        d.exercises = [PlanExercise(from: ExerciseLibrary.named("深蹲")!)]
        plan.update(d, context: context)
        XCTAssertEqual(plan.cycleDays.count, before + 1)
        XCTAssertEqual(plan.cycleDays.last?.id, d.id)
        XCTAssertEqual(plan.cycleDays.last?.weekdayIndex, before)
    }

    func testRollingSettingsPartialUpdateKeepsOtherChanges() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let plan = RollingPlanner.blank(goal: .gainMuscle)
        context.insert(plan)
        // 别处（「安排」页）打开了有氧
        var s = plan.rollingSettings
        s.cardio.frequency = .perWeek
        s.cardio.n = 2
        plan.rollingSettings = s
        XCTAssertTrue(plan.rollingSettings.cardio.isOn)
        // 计划页只改出差：不能把有氧的开关改回去
        let start = Calendar.current.startOfDay(for: .now)
        plan.updateRollingSettings(context: context) { $0.travel = [TravelRange(start: start, end: start.adding(days: 1))] }
        XCTAssertTrue(plan.rollingSettings.cardio.isOn)
        XCTAssertEqual(plan.rollingSettings.travel.count, 1)
    }

    func testTravelEndNotBeforeStart() {
        let start = Calendar.current.startOfDay(for: .now)
        let r = TravelRange(start: start.adding(days: 3), end: start).normalized
        XCTAssertEqual(r.end, r.start)
        let ok = TravelRange(start: start, end: start.adding(days: 2))
        XCTAssertEqual(ok.normalized, ok)
    }

    func testEditingMemoryWithoutChangeKeepsSource() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let s = CoachStore(url: nil)
        s.applyMemoryOps([.add(text: "甲", kind: .body, surfaces: [.weight], evidence: "", confidence: .medium, expiresInDays: nil)],
                         period: .month, now: now)
        let id = s.state.memory[0].id
        let updated = s.state.memory[0].updatedAt
        s.editMemory(id: id, text: " 甲 ", now: now.addingTimeInterval(3600))
        XCTAssertFalse(s.state.memory[0].fromUser)
        XCTAssertEqual(s.state.memory[0].updatedAt, updated)
        s.editMemory(id: id, text: "乙", now: now.addingTimeInterval(3600))
        XCTAssertTrue(s.state.memory[0].fromUser)
        XCTAssertEqual(s.state.memory[0].text, "乙")
    }
}
