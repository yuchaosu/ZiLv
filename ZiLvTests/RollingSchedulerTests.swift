import XCTest
import SwiftData
@testable import ZiLv

final class RollingSchedulerTests: XCTestCase {
    let cal = Calendar.mondayFirst
    /// 2026 年 12 月 d 日中午（12 月 7 日是周一）
    func dec(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))! }

    let push = TrainingCycleDay(id: UUID(), title: "推", kind: .strength, muscles: ["chest", "shoulders"])
    let pull = TrainingCycleDay(id: UUID(), title: "拉", kind: .strength, muscles: ["back"])
    let legs = TrainingCycleDay(id: UUID(), title: "腿", kind: .strength, muscles: ["legs"])
    var ppl: [TrainingCycleDay] { [push, pull, legs] }

    func settings(budget: Int = 1, cardio: AddOnFrequency = .off, n: Int = 1) -> RollingSettings {
        var s = RollingSettings.rollingDefault(restBudget: budget)
        s.cardio = AddOnRule(kind: .cardio, frequency: cardio, n: n, placement: .afterStrength)
        return s
    }

    func done(_ day: TrainingCycleDay, _ d: Int) -> CycleEvent { CycleEvent(kind: .completed, date: dec(d), dayID: day.id) }

    func run(_ cycle: [TrainingCycleDay], _ s: RollingSettings, events: [CycleEvent] = [], workoutDays: [Int] = [],
             cardio: [Int] = [], today: Int, start: Int = 7) -> RollingResult {
        RollingScheduler.compute(RollingInput(cycle: cycle, settings: s, events: events,
                                              workoutDays: Set(workoutDays.map(dec)),
                                              addOnDates: cardio.isEmpty ? [:] : [.cardio: cardio.map(dec)],
                                              start: dec(start), today: dec(today)), calendar: cal)
    }

    // MARK: 三分化 + 隔日有氧 + 每周休 1 天（周日）

    func testThreeSplitEveryOtherDayCardioSundayRest() {
        let r = run(ppl, settings(cardio: .everyNDays), today: 7)
        let p = r.projection
        XCTAssertEqual(p.count, 7)
        XCTAssertEqual(p.map(\.dayID), [push.id, pull.id, legs.id, push.id, pull.id, legs.id, nil])
        XCTAssertEqual(p[6].status, .rest(.planned), "周日默认休息")
        XCTAssertEqual(p.map { $0.addOns.contains(.cardio) }, [true, false, true, false, true, false, false])
        XCTAssertEqual(r.today.status, .train)
        XCTAssertEqual(r.nextDayID, push.id)
    }

    // MARK: 浮动休息：周三点了休息 → 周日变训练日

    func testFloatingRestMakesSundayATrainingDay() {
        let events = [done(push, 7), done(pull, 8), CycleEvent(kind: .rest, date: dec(9))]
        let r = run(ppl, settings(), events: events, workoutDays: [7, 8], today: 10)
        XCTAssertEqual(r.history.map(\.status), [.done, .done, .rest(.explicit)])
        XCTAssertEqual(r.restUsedThisWeek, 1)
        XCTAssertEqual(r.today.dayID, legs.id, "休息不推进循环")
        let sunday = r.projection[3]
        XCTAssertEqual(Weekday.index(of: sunday.date), 6)
        XCTAssertEqual(sunday.status, .train, "预算已用，周日改为训练日")
        XCTAssertFalse(r.projection.contains { $0.isRest && $0.date < dec(14) })
        // 下周一预算重置
        XCTAssertEqual(r.projection.map(\.dayID).prefix(4), [legs.id, push.id, pull.id, legs.id])
    }

    // MARK: 没练也没标记 → 自动休息（占用预算）

    func testUnmarkedPastDayIsAutoRest() {
        let r = run(ppl, settings(), events: [done(push, 7)], workoutDays: [7], today: 9)
        XCTAssertEqual(r.history[1].status, .rest(.auto))
        XCTAssertEqual(r.restUsedThisWeek, 1)
        XCTAssertEqual(r.today.dayID, pull.id)
        XCTAssertEqual(r.projection.last?.status, .train, "预算已被周二用掉，周日训练")
    }

    // MARK: 预算用完 → 顺延

    func testBudgetExhaustedDefers() {
        let events = [CycleEvent(kind: .rest, date: dec(7))]
        let r = run(ppl, settings(), events: events, today: 9)
        XCTAssertEqual(r.history.map(\.status), [.rest(.explicit), .deferred])
        XCTAssertEqual(r.restUsedThisWeek, 1)
        XCTAssertEqual(r.today.dayID, push.id, "顺延：循环没动")
    }

    // MARK: 出差：多天暂停，不占预算

    func testMultiDayTravelPausesWithoutBudget() {
        var s = settings()
        s.travel = [TravelRange(start: dec(8), end: dec(10))]
        let r = run(ppl, s, events: [done(push, 7)], workoutDays: [7], today: 11)
        XCTAssertEqual(r.history.map(\.status), [.done, .travel, .travel, .travel])
        XCTAssertEqual(r.restUsedThisWeek, 0)
        XCTAssertEqual(r.today.dayID, pull.id)
        XCTAssertEqual(r.projection[2].status, .rest(.planned), "周日照常休息")

        let during = run(ppl, s, events: [done(push, 7)], workoutDays: [7], today: 9)
        XCTAssertEqual(during.today.status, .travel)
        XCTAssertEqual(during.today.dayID, pull.id, "出差时仍提示下一次练什么")
        XCTAssertEqual(during.projection[1].status, .travel)
    }

    func testTrainingDuringTravelAdvances() {
        var s = settings()
        s.travel = [TravelRange(start: dec(8), end: dec(10))]
        let r = run(ppl, s, events: [done(push, 7), done(pull, 9)], workoutDays: [7, 9], today: 11)
        XCTAssertEqual(r.history.map(\.status), [.done, .travel, .done, .travel])
        XCTAssertEqual(r.today.dayID, legs.id)
        XCTAssertEqual(r.restUsedThisWeek, 0)
    }

    // MARK: 五分化，每周休 2 天（周三、周日）

    func testFiveSplitTwoRestDays() {
        let names = ["胸", "背", "腿", "肩", "手臂"], groups = ["chest", "back", "legs", "shoulders", "arms"]
        let cycle = zip(names, groups).map { TrainingCycleDay(id: UUID(), title: $0, kind: .strength, muscles: [$1]) }
        let r = run(cycle, settings(budget: 2), today: 7)
        XCTAssertEqual(r.projection.map(\.dayID), [cycle[0].id, cycle[1].id, nil, cycle[2].id, cycle[3].id, cycle[4].id, nil])
        XCTAssertEqual(r.projection[2].status, .rest(.planned))
        XCTAssertEqual(r.projection[6].status, .rest(.planned))
    }

    // MARK: 固定训练日 + 滚动内容

    func testFixedWeekdaysRollingContent() {
        let a = TrainingCycleDay(id: UUID(), title: "全身 A", kind: .strength, muscles: ["chest", "back", "legs"])
        let b = TrainingCycleDay(id: UUID(), title: "全身 B", kind: .strength, muscles: ["chest", "back", "legs"])
        var s = RollingSettings()
        s.mode = .fixedDays
        s.trainingWeekdays = [0, 2, 4]
        let r = run([a, b], s, events: [CycleEvent(kind: .completed, date: dec(7), dayID: a.id)], workoutDays: [7], today: 10)
        XCTAssertEqual(r.history.map(\.status), [.done, .rest(.planned), .deferred], "周三没练：顺延")
        XCTAssertEqual(r.today.status, .rest(.planned), "周四不是训练日")
        XCTAssertEqual(r.nextDayID, b.id)
        XCTAssertEqual(r.projection[1].dayID, b.id, "周五练 B")
        XCTAssertEqual(r.projection[3].status, .rest(.planned))
        XCTAssertEqual(r.projection[4].dayID, a.id, "下周一回到 A")
    }

    // MARK: 有氧间隔从实际最近一次算

    func testCardioIntervalCountsFromActualLastCardio() {
        // 周二自己去跑了步（不在计划里），周三的力量后就不排有氧，周四才排
        let r = run(ppl, settings(budget: 0, cardio: .everyNDays), events: [done(push, 7)], workoutDays: [7, 8], cardio: [8], today: 9)
        XCTAssertEqual(r.today.dayID, pull.id)
        XCTAssertFalse(r.today.addOns.contains(.cardio))
        XCTAssertTrue(r.projection[1].addOns.contains(.cardio))
        XCTAssertEqual(r.lastAddOn[.cardio].map { cal.startOfDay(for: $0) }, cal.startOfDay(for: dec(8)))
    }

    // MARK: HIIT 不挨着腿日

    func testHIITNeverNextToLegDay() {
        let hiit = TrainingCycleDay(id: UUID(), title: "HIIT", kind: .hiit, muscles: [])
        let r = run([legs, hiit, push], settings(budget: 0), today: 7)
        XCTAssertEqual(r.projection[0].dayID, legs.id)
        XCTAssertEqual(r.projection[1].dayID, push.id, "腿日后一天不排 HIIT")
        let ids = r.projection.map(\.dayID)
        for i in 1..<ids.count {
            let pair = [ids[i - 1], ids[i]]
            XCTAssertFalse(pair.contains(legs.id) && pair.contains(hiit.id), "第 \(i) 天：HIIT 挨着腿日")
        }
        // 连续高强度最多 2 天
        let highs = r.projection.map { $0.dayID == hiit.id }
        for i in 2..<highs.count { XCTAssertFalse(highs[i] && highs[i - 1] && highs[i - 2]) }
    }

    // MARK: 跳过 / 换成别的日子 / 今天有记录要确认

    func testSkipSwapAndMatchPrompt() {
        // 周一换成练腿：推仍是下一次
        let swapped = run(ppl, settings(), events: [done(legs, 7)], workoutDays: [7], today: 8)
        XCTAssertEqual(swapped.today.dayID, push.id)
        XCTAssertEqual(swapped.queue, [push.id, pull.id])

        // 今天跳过推 → 今天改练拉
        let skipped = run(ppl, settings(), events: [CycleEvent(kind: .skipped, date: dec(7), dayID: push.id)], today: 7)
        XCTAssertEqual(skipped.today.dayID, pull.id)

        // 今天练了别的、没对应 → 问一下；回答「不算」后不再问
        let prompt = run(ppl, settings(), workoutDays: [7], today: 7)
        XCTAssertTrue(prompt.needsMatchPrompt)
        let answered = run(ppl, settings(), events: [CycleEvent(kind: .extra, date: dec(7))], workoutDays: [7], today: 7)
        XCTAssertFalse(answered.needsMatchPrompt)
        XCTAssertEqual(answered.today.dayID, push.id, "记为额外不影响今天的计划")

        // 今天只做有氧：循环顺延
        let cardioOnly = run(ppl, settings(), events: [CycleEvent(kind: .cardioOnly, date: dec(7))], workoutDays: [7], today: 7)
        XCTAssertEqual(cardioOnly.today.status, .cardioOnly)
        XCTAssertEqual(cardioOnly.nextDayID, push.id)
        XCTAssertEqual(cardioOnly.projection[1].dayID, push.id)
    }

    func testDeloadEveryFourWeeks() {
        var s = settings()
        s.deloadEveryWeeks = 4
        XCTAssertFalse(run(ppl, s, today: 7).today.deload)
        // 第 4 周（12 月 28 日那周）减量
        XCTAssertTrue(run(ppl, s, today: 28).today.deload)
    }

    // MARK: 旧计划迁移 / 设置解码

    @MainActor
    func testLegacyPlanMigratesToWeekdayMode() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let plan = WorkoutPlan.blank(goal: .keepFit)
        container.mainContext.insert(plan)
        XCTAssertNil(plan.scheduleData)
        XCTAssertEqual(plan.rollingSettings.mode, .weekday, "旧计划没有安排数据 = 按星期固定")
        XCTAssertFalse(plan.isRolling)
        XCTAssertEqual(plan.day(for: dec(7))?.weekdayIndex, 0)

        // 旧版本写的设置（没有新键）也能解码
        let s = try JSONDecoder().decode(RollingSettings.self, from: Data(#"{"mode":"rolling"}"#.utf8))
        XCTAssertEqual(s.mode, .rolling)
        XCTAssertEqual(s.restBudget, 1)
        XCTAssertEqual(s.restWeekdays, [6])
        XCTAssertEqual(s.cardio.frequency, .off)
        let rule = try JSONDecoder().decode(AddOnRule.self, from: Data(#"{"kind":"cardio","frequency":"everyNDays"}"#.utf8))
        XCTAssertEqual(rule.n, 1)
        XCTAssertNil(rule.minutes)

        // 改为滚动：去掉休息日成为循环，休息日数成为预算
        var days = plan.days
        for i in [0, 2, 4] { days[i].isRest = false; days[i].title = "D\(i)" }
        plan.days = days
        RollingPlanner.convert(plan, to: .rolling)
        XCTAssertEqual(plan.cycleDays.map(\.title), ["D0", "D2", "D4"])
        XCTAssertEqual(plan.cycleDays.map(\.weekdayIndex), [0, 1, 2])
        XCTAssertEqual(plan.rollingSettings.restBudget, 3)
        XCTAssertEqual(plan.rollingSettings.restWeekdays.count, 3)
        // 再改回按星期
        RollingPlanner.convert(plan, to: .weekday)
        XCTAssertEqual(plan.days.count, 7)
        XCTAssertEqual(plan.days.filter { !$0.isRest }.count, 4)
    }

    @MainActor
    func testWatchCompletionAdvancesRollingPlan() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let a = PlanDay(weekdayIndex: 0, title: "A", focus: "", isRest: false, exercises: [])
        let b = PlanDay(weekdayIndex: 1, title: "B", focus: "", isRest: false, exercises: [])
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: [a, b])
        plan.rollingSettings = .rollingDefault()
        container.mainContext.insert(plan)
        // 旧版手表：只有循环位置
        let old = WatchFinishedSession(uid: "1", title: "B", planWeekdayIndex: 1, startedAt: dec(7), endedAt: dec(7),
                                       exercises: [], healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        WatchSync.markCompleted(old, plan: plan)
        XCTAssertEqual(plan.cycleEvents.last?.dayID, b.id)
        // 新版：按计划日 id
        var f = old
        f.planDayID = a.id.uuidString
        f.planWeekdayIndex = 5
        f.startedAt = dec(8)
        WatchSync.markCompleted(f, plan: plan)
        XCTAssertEqual(plan.cycleEvents.last?.dayID, a.id)
        XCTAssertEqual(plan.cycleEvents.count, 2)
    }

    func testGeneratorDedupesWeeklyRepeat() {
        let profile = UserProfile()
        let plan = RollingPlanner.generate(options: PlanOptions(goal: .gainMuscle, experience: .intermediate, daysPerWeek: 6,
                                                                minutesPerSession: 60, hasGym: true),
                                           profile: profile, mode: .rolling,
                                           cardio: AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1))
        XCTAssertEqual(plan.cycleDays.count, 3, "PPL×2 → 3 天循环")
        XCTAssertEqual(plan.rollingSettings.mode, .rolling)
        XCTAssertEqual(plan.rollingSettings.restBudget, 1)
        XCTAssertEqual(plan.rollingSettings.cardio.frequency, .everyNDays)
        let infos = RollingPlanner.cycleInfos(plan)
        XCTAssertTrue(infos.contains { $0.isLegDay })

        let three = RollingPlanner.generate(options: PlanOptions(goal: .keepFit, experience: .beginner, daysPerWeek: 3,
                                                                 minutesPerSession: 45, hasGym: true),
                                            profile: profile, mode: .rolling, cardio: AddOnRule(kind: .cardio))
        XCTAssertEqual(three.rollingSettings.mode, .fixedDays, "每周 3 天 → 固定训练日")
        XCTAssertEqual(three.rollingSettings.trainingWeekdays, [0, 2, 4])
    }
}
