import XCTest
@testable import ZiLv

/// 滚动计划一章的示例计划：只在内存里；今天总是训练日（首页卡片四个按钮都在）；标一天休息后默认休息日变训练日
@MainActor
final class RollingPlanTourTests: XCTestCase {
    func testDemoPlansAreInMemoryOnly() {
        let plans = TourDemo.rollingPlans
        XCTAssertEqual(plans.count, 2)
        XCTAssertTrue(plans.allSatisfy { $0.modelContext == nil }, "示例计划不进数据库")
        XCTAssertTrue(plans.allSatisfy { $0.title.contains("示例") })
        XCTAssertEqual(plans.filter(\.isActive).count, 1)
        XCTAssertTrue(plans.allSatisfy { TourDemo.isDemo($0) })
    }

    /// 一周里每一天开始引导：今天都是训练日；周二到周六时，标一天休息后默认休息日变训练日
    func testDemoPlanEveryWeekday() {
        let cal = Calendar.mondayFirst
        let monday = RollingEdits.weekStart(cal.date(from: DateComponents(year: 2026, month: 12, day: 9))!)
        for offset in 0..<7 {
            let today = cal.date(byAdding: .hour, value: 10, to: monday.adding(days: offset))!
            let plan = TourDemo.makeRollingPlan(today: cal.startOfDay(for: today))
            XCTAssertNil(plan.modelContext)
            func result(_ events: [CycleEvent]) -> RollingResult {
                var input = RollingPlanner.input(plan: plan, records: [], sessions: [], today: today)
                input.events = events
                return RollingScheduler.compute(input)
            }
            XCTAssertEqual(result(plan.cycleEvents).today.status, .train, "周\(offset + 1) 今天应是训练日")
            guard TourDemo.rollingStoryVisible(today) else { continue }
            let restDay = monday.adding(days: TourDemo.rollingRestWeekday(today))
            let markDay = monday.adding(days: TourDemo.rollingMarkWeekday(today))
            XCTAssertLessThan(markDay, cal.startOfDay(for: today))
            func status(_ r: RollingResult) -> DayStatus? { r.projection.first { cal.isDate($0.date, inSameDayAs: restDay) }?.status }
            XCTAssertEqual(status(result(plan.cycleEvents)), .rest(.planned), "offset \(offset)")
            let marked = RollingEdits.applying([markDay: PastDayMark(state: .rest)], to: plan.cycleEvents)
            XCTAssertEqual(status(result(marked)), .train, "offset \(offset)")
        }
    }
}
