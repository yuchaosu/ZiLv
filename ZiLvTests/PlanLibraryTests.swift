import XCTest
import SwiftData
@testable import ZiLv

/// 多个训练计划：只有使用中的那个驱动首页、手表和排程
@MainActor
final class PlanLibraryTests: XCTestCase {
    func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    func plan(_ title: String, ageDays: Int) -> WorkoutPlan {
        let p = RollingPlanner.blank(goal: .gainMuscle)
        p.title = title
        p.createdAt = Date.now.addingTimeInterval(-Double(ageDays) * 86400)
        return p
    }

    func all(_ c: ModelContainer) -> [WorkoutPlan] { (try? c.mainContext.fetch(FetchDescriptor<WorkoutPlan>())) ?? [] }

    func testActivatingDeactivatesOthers() throws {
        let c = try makeContainer(), ctx = c.mainContext
        let old = plan("旧", ageDays: 30), new = plan("新", ageDays: 1)
        PlanLibrary.add(old, activate: true, in: ctx)
        PlanLibrary.add(new, activate: true, in: ctx)
        XCTAssertFalse(old.isActive)
        XCTAssertTrue(new.isActive)
        XCTAssertTrue(PlanLibrary.active(in: ctx) === new)

        // 改用旧计划：首页 / 手表读到的是旧的（即使它更早创建）
        PlanLibrary.activate(old, in: ctx)
        XCTAssertEqual(all(c).filter(\.isActive).map(\.title), ["旧"])
        XCTAssertTrue(PlanLibrary.active(in: ctx) === old)

        // 不设为使用中地加入：不影响使用中的计划
        let draft = plan("草稿", ageDays: 0)
        PlanLibrary.add(draft, activate: false, in: ctx)
        XCTAssertFalse(draft.isActive)
        XCTAssertTrue(PlanLibrary.active(in: ctx) === old)
    }

    func testDeletingActivePlan() throws {
        let c = try makeContainer(), ctx = c.mainContext
        let a = plan("A", ageDays: 3), b = plan("B", ageDays: 2), d = plan("C", ageDays: 1)
        for p in [a, b, d] { PlanLibrary.add(p, activate: false, in: ctx) }
        PlanLibrary.activate(d, in: ctx)

        // 删使用中的，改用 A
        PlanLibrary.delete(d, replacement: a, in: ctx)
        XCTAssertEqual(all(c).count, 2)
        XCTAssertTrue(PlanLibrary.active(in: ctx) === a)
        XCTAssertFalse(b.isActive)

        // 删不在使用的：使用中的不变
        PlanLibrary.delete(b, in: ctx)
        XCTAssertTrue(PlanLibrary.active(in: ctx) === a)

        // 删使用中的，不指定：没有使用中的计划
        PlanLibrary.delete(a, in: ctx)
        XCTAssertNil(PlanLibrary.active(in: ctx))
        XCTAssertTrue(all(c).isEmpty)
    }

    func testDuplicateKeepsContentNotLog() throws {
        let c = try makeContainer(), ctx = c.mainContext
        let p = plan("三分化", ageDays: 5)
        PlanLibrary.add(p, activate: true, in: ctx)
        p.logEvent(.rest)
        let copy = PlanLibrary.duplicate(p, in: ctx)
        XCTAssertEqual(copy.title, "三分化（副本）")
        XCTAssertFalse(copy.isActive)
        XCTAssertTrue(p.isActive)
        XCTAssertEqual(copy.cycleDays.map(\.title), p.cycleDays.map(\.title))
        XCTAssertNotEqual(copy.cycleDays.map(\.id), p.cycleDays.map(\.id))
        XCTAssertEqual(copy.rollingSettings.mode, .rolling)
        XCTAssertTrue(copy.cycleEvents.isEmpty)
    }

    /// 自定义计划：模板给出循环；按星期固定时排到选的星期几
    func testCustomPlanFromTemplates() {
        let profile = UserProfile()
        XCTAssertEqual(RollingPlanner.template(.ppl, profile: profile).count, 3)
        XCTAssertEqual(RollingPlanner.template(.upperLower, profile: profile).count, 2)
        XCTAssertEqual(RollingPlanner.template(.fullBody, profile: profile).count, 3)
        let five = RollingPlanner.template(.fiveSplit, profile: profile)
        XCTAssertEqual(five.map(\.title), ["胸", "背", "腿", "肩", "手臂"])
        XCTAssertTrue(five.allSatisfy { !$0.exercises.isEmpty })
        XCTAssertEqual(RollingPlanner.template(.blank, profile: profile).count, 1)

        let rolling = CustomPlanEditorView.makePlan(title: " ", days: RollingPlanner.template(.ppl, profile: profile),
                                                    settings: .rollingDefault(), goal: .gainMuscle)
        XCTAssertEqual(rolling.title, "我的训练计划")
        XCTAssertTrue(rolling.isRolling)
        XCTAssertEqual(rolling.cycleDays.map(\.weekdayIndex), [0, 1, 2])

        var s = RollingSettings.rollingDefault()
        s.mode = .weekday
        s.trainingWeekdays = [0, 2, 4]
        let weekly = CustomPlanEditorView.makePlan(title: "周计划", days: RollingPlanner.template(.upperLower, profile: profile),
                                                   settings: s, goal: .gainMuscle)
        XCTAssertFalse(weekly.isRolling)
        XCTAssertEqual(weekly.days.count, 7)
        XCTAssertEqual(weekly.days.filter { !$0.isRest }.map(\.weekdayIndex), [0, 2, 4])
    }
}
