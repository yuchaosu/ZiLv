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

    // MARK: 出行：多天暂停，不占预算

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
        XCTAssertEqual(during.today.dayID, pull.id, "出行时仍提示下一次练什么")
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

// MARK: - 调整过去的日子 / 接入现在的进度 / 从第 N 天继续

extension RollingSchedulerTests {
    func satRest(budget: Int = 1) -> RollingSettings {
        var s = settings(budget: budget)
        s.restWeekdays = [5]
        return s
    }

    /// 用户的例子：默认周六休息，周三已经休息了，周六（今天）开启计划
    func testMarkedPastRestMakesDefaultRestDayTraining() {
        let s = satRest()
        let before = run(ppl, s, today: 12, start: 12)
        XCTAssertEqual(before.today.status, .rest(.planned), "不知道周三休息过：周六照常休息")

        let events = RollingEdits.applying([dec(9): PastDayMark(state: .rest)], to: [], calendar: cal)
        XCTAssertEqual(events.map(\.kind), [.rest])
        let r = run(ppl, s, events: events, today: 12, start: 12)
        XCTAssertEqual(r.history.first?.date, cal.startOfDay(for: dec(9)), "从补记的那天起回放")
        XCTAssertEqual(r.history.map(\.status), [.rest(.explicit), .deferred, .deferred])
        XCTAssertEqual(r.restUsedThisWeek, 1, "预算已被周三用掉")
        XCTAssertEqual(r.today.status, .train, "周六变训练日")
        XCTAssertEqual(r.today.dayID, push.id, "休息 / 顺延不推进循环")

        // 标成出行：不占预算，周六照常休息
        let travel = RollingEdits.applying([dec(9): PastDayMark(state: .travel)], to: [], calendar: cal)
        let t = run(ppl, s, events: travel, today: 12, start: 12)
        XCTAssertEqual(t.history.first?.status, .travel)
        XCTAssertEqual(t.restUsedThisWeek, 1, "周四没练也没标记，自动休息占预算")
        XCTAssertEqual(t.history.map(\.status), [.travel, .rest(.auto), .deferred])
    }

    func testMarkingPastDaysAsCycleDaysAdvancesCycle() {
        let marks: [Date: PastDayMark] = [dec(7): PastDayMark(state: .trained(push.id)), dec(8): PastDayMark(state: .trained(pull.id))]
        let events = RollingEdits.applying(marks, to: [], calendar: cal)
        let r = run(ppl, settings(), events: events, today: 12, start: 12)
        XCTAssertEqual(r.history.map(\.status), [.done, .done, .rest(.auto), .deferred, .deferred])
        XCTAssertEqual(r.today.dayID, legs.id)
        XCTAssertEqual(r.today.status, .train)

        // 把周一改成别的日子：原来的完成标记被替换，不留两条
        let swapped = RollingEdits.applying([dec(7): PastDayMark(state: .trained(legs.id))], to: events, calendar: cal)
        XCTAssertEqual(swapped.filter { $0.kind == .completed && cal.isDate($0.date, inSameDayAs: dec(7)) }.map(\.dayID), [legs.id])
        XCTAssertEqual(run(ppl, settings(), events: swapped, today: 12, start: 12).today.dayID, push.id)
        // 改成休息：完成标记去掉
        let rest = RollingEdits.applying([dec(7): PastDayMark(state: .rest)], to: events, calendar: cal)
        XCTAssertFalse(rest.contains { $0.kind == .completed && cal.isDate($0.date, inSameDayAs: dec(7)) })
        XCTAssertEqual(RollingEdits.mark(on: dec(7), events: rest, calendar: cal).state, .rest)
        XCTAssertEqual(RollingEdits.mark(on: dec(8), events: rest, calendar: cal).state, .trained(pull.id))
    }

    func testContinueFromReanchorsNextDay() {
        // 周一练了推，周二说「从腿继续」
        let events = RollingEdits.anchoring(legs.id, on: dec(8), events: [done(push, 7)], calendar: cal)
        let r = run(ppl, settings(), events: events, workoutDays: [7], today: 8)
        XCTAssertEqual(r.today.dayID, legs.id)
        XCTAssertEqual(r.projection[1].dayID, push.id, "腿之后回到推")
        XCTAssertFalse(events.contains { $0.kind == .completed && $0.dayID == pull.id }, "不虚构训练")
        // 同一天再改一次：只留最后一次
        let again = RollingEdits.anchoring(pull.id, on: dec(8), events: events, calendar: cal)
        XCTAssertEqual(again.filter { $0.kind == .anchor }.map(\.dayID), [pull.id])
        XCTAssertEqual(run(ppl, settings(), events: again, workoutDays: [7], today: 8).today.dayID, pull.id)
        // 撤销
        XCTAssertEqual(run(ppl, settings(), events: RollingEdits.anchoring(nil, on: dec(8), events: again, calendar: cal),
                           workoutDays: [7], today: 8).today.dayID, pull.id)
        XCTAssertTrue(RollingEdits.anchoring(nil, on: dec(8), events: again, calendar: cal).allSatisfy { $0.kind != .anchor })

        // 今天练完推之后再定位到腿：今天仍算完成，下一次是腿
        let doneThenAnchor = RollingEdits.anchoring(legs.id, on: dec(9).addingTimeInterval(3600), events: [done(push, 9)], calendar: cal)
        let d = run(ppl, settings(), events: doneThenAnchor, workoutDays: [9], today: 9)
        XCTAssertEqual(d.today.status, .done)
        XCTAssertEqual(d.nextDayID, legs.id)
    }

    func testUnmarkedDayStaysAutoRest() {
        let base = [done(push, 7)]
        XCTAssertEqual(RollingEdits.mark(on: dec(8), events: base, calendar: cal), PastDayMark())
        let events = RollingEdits.applying([dec(8): PastDayMark(), dec(7): RollingEdits.mark(on: dec(7), events: base, calendar: cal)],
                                           to: base, calendar: cal)
        XCTAssertEqual(events, base, "没改的日子不动")
        let r = run(ppl, settings(), events: events, workoutDays: [7], today: 9)
        XCTAssertEqual(r.history[1].status, .rest(.auto))
        XCTAssertEqual(r.restUsedThisWeek, 1)
    }

    func testEditingLastWeekDoesNotAffectThisWeekBudget() {
        let events = RollingEdits.applying([dec(3): PastDayMark(state: .rest)], to: [done(push, 7), done(pull, 8)], calendar: cal)
        let r = run(ppl, settings(), events: events, workoutDays: [7, 8], today: 9)
        XCTAssertEqual(r.history.first?.status, .rest(.explicit), "上周四休息")
        XCTAssertEqual(r.restUsedThisWeek, 0)
        XCTAssertEqual(r.today.dayID, legs.id)
        XCTAssertEqual(r.projection[4].status, .rest(.planned), "本周日照常休息")
        XCTAssertEqual(RollingEdits.pastDays(today: dec(9), includeLastWeek: false, calendar: cal).count, 2)
        XCTAssertEqual(RollingEdits.pastDays(today: dec(9), includeLastWeek: true, calendar: cal).count, 9)
    }

    func testJoinProgressSetup() {
        var s = satRest()
        s.cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: 1, placement: .afterStrength)
        let marks: [Date: PastDayMark] = [dec(7): PastDayMark(state: .trained(push.id)), dec(8): PastDayMark(state: .trained(pull.id)),
                                          dec(9): PastDayMark(state: .rest), dec(10): PastDayMark(state: .trained(legs.id))]
        // 按记录推算：周四练完腿，周五没练（预算已用 → 顺延），周六练推；周四做过有氧，周六到期
        let auto = RollingEdits.join(base: [], marks: marks, lastCardio: dec(10), nextDay: nil, today: dec(12), calendar: cal)
        XCTAssertFalse(auto.contains { $0.kind == .anchor })
        let a = run(ppl, s, events: auto, today: 12, start: 12)
        XCTAssertEqual(a.history.map(\.status), [.done, .done, .rest(.explicit), .done, .deferred])
        XCTAssertEqual(a.restUsedThisWeek, 1)
        XCTAssertEqual(a.today.status, .train)
        XCTAssertEqual(a.today.dayID, push.id)
        XCTAssertTrue(a.today.addOns.contains(.cardio))
        XCTAssertEqual(a.projection.map(\.dayID), [push.id, pull.id, legs.id, push.id, pull.id, legs.id, push.id],
                       "本周预算已用，周日照练；下周六才默认休息")

        // 指定下一次练腿
        let anchored = RollingEdits.join(base: [], marks: marks, lastCardio: dec(10), nextDay: legs.id, today: dec(12), calendar: cal)
        let b = run(ppl, s, events: anchored, today: 12, start: 12)
        XCTAssertEqual(b.today.dayID, legs.id)
        XCTAssertEqual(b.projection[1].dayID, push.id)
        XCTAssertEqual(b.projection.map(\.dayID), [legs.id, push.id, pull.id, legs.id, push.id, pull.id, legs.id])
        XCTAssertFalse(anchored.contains { $0.kind == .completed && $0.date >= dec(11) }, "不虚构训练")

        // 只说了上次有氧是周五（没标其它）：周五算活动日，周六的有氧还没到期
        let cardioOnly = RollingEdits.join(base: [], marks: [:], lastCardio: dec(11), nextDay: nil, today: dec(12), calendar: cal)
        let c = run(ppl, s, events: cardioOnly, today: 12, start: 12)
        XCTAssertEqual(c.history.map(\.status), [.extra])
        XCTAssertFalse(c.today.addOns.contains(.cardio))
        XCTAssertEqual(c.lastAddOn[.cardio].map { cal.startOfDay(for: $0) }, cal.startOfDay(for: dec(11)))
    }

    /// 以后新增的标记种类认不出时跳过，不丢掉其它记录
    @MainActor
    func testUnknownEventKindIsSkipped() throws {
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: [])
        let json = #"[{"id":"\#(UUID().uuidString)","kind":"rest","date":0},{"id":"\#(UUID().uuidString)","kind":"someFutureKind","date":0}]"#
        plan.cycleLogData = Data(json.utf8)
        XCTAssertEqual(plan.cycleEvents.map(\.kind), [.rest])
    }

    // MARK: 隔日有氧 · 单独一天：按最近几天实际是哪种日子交替（力量 → 有氧 → 力量…）

    func separateCardio(n: Int = 1, budget: Int = 1) -> RollingSettings {
        var s = RollingSettings.rollingDefault(restBudget: budget)
        s.cardio = AddOnRule(kind: .cardio, frequency: .everyNDays, n: n, placement: .separateDay)
        return s
    }

    func marks(_ m: [Int: PastDayMark.State], base: [CycleEvent] = []) -> [CycleEvent] {
        RollingEdits.applying(Dictionary(uniqueKeysWithValues: m.map { (dec($0.key), PastDayMark(state: $0.value)) }), to: base, calendar: cal)
    }

    func assertCardioToday(_ r: RollingResult, next: TrainingCycleDay, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.today.status, .addOnDay(.cardio), "今天是有氧日", file: file, line: line)
        XCTAssertNil(r.today.dayID, "有氧日不推进循环", file: file, line: line)
        XCTAssertEqual(r.nextDayID, next.id, file: file, line: line)
        XCTAssertEqual(r.projection[1].status, .train, "明天练力量", file: file, line: line)
        XCTAssertEqual(r.projection[1].dayID, next.id, "循环接着走，没被有氧日推进", file: file, line: line)
        XCTAssertEqual(r.projection[2].status, .addOnDay(.cardio), file: file, line: line)
    }

    /// 有氧日当天已经有跑步等有氧记录：算已完成（首页不再提醒去做）
    func testCardioDayDoneWhenCardioRecordedToday() {
        let before = run(ppl, separateCardio(), events: marks([9: .trained(push.id)]), today: 10, start: 1)
        XCTAssertFalse(before.today.isAddOnDayDone)
        let after = run(ppl, separateCardio(), events: marks([9: .trained(push.id)]), workoutDays: [10], cardio: [10], today: 10, start: 1)
        XCTAssertEqual(after.today.status, .addOnDay(.cardio))
        XCTAssertTrue(after.today.isAddOnDayDone, "今天跑过步：有氧日已完成")
    }

    /// 用户的例子：补记昨天是力量日、隔一天有氧 → 今天有氧，明天循环里的下一个力量日
    func testMarkedStrengthYesterdayMakesTodayCardio() {
        // 计划早就开始了
        assertCardioToday(run(ppl, separateCardio(), events: marks([9: .trained(push.id)]), today: 10, start: 1), next: pull)
        // 刚建好计划，接入现在的进度时补记了昨天
        let joined = RollingEdits.join(base: [], marks: [dec(9): PastDayMark(state: .trained(push.id))], lastCardio: nil,
                                       nextDay: nil, today: dec(10), calendar: cal)
        assertCardioToday(run(ppl, separateCardio(), events: joined, today: 10, start: 10), next: pull)
        // 接入时也说了上次有氧是前天：照样今天有氧
        let joined2 = RollingEdits.join(base: [], marks: [dec(9): PastDayMark(state: .trained(push.id))], lastCardio: dec(8),
                                        nextDay: nil, today: dec(10), calendar: cal)
        assertCardioToday(run(ppl, separateCardio(), events: joined2, today: 10, start: 10), next: pull)
        // 有氧、力量交替了几天之后
        let alt = marks([7: .cardio, 8: .trained(push.id), 9: .cardio])
        let a = run(ppl, separateCardio(budget: 0), events: alt + [done(pull, 10)], workoutDays: [10], today: 11, start: 7)
        assertCardioToday(a, next: legs)
    }

    /// 昨天真练了力量（手机 / 手表完成），同一天还有走路之类的有氧记录（如从「健康」导入）：仍算力量日，今天有氧
    func testRealStrengthSessionWithIncidentalCardioStillAlternates() {
        let r = run(ppl, separateCardio(), events: [done(push, 9)], workoutDays: [9], cardio: [9], today: 10, start: 1)
        assertCardioToday(r, next: pull)
        // 用户明确补记「也做了有氧」：以标记为准，今天接着练力量
        var both = PastDayMark(state: .trained(push.id))
        both.cardio = true
        let declared = RollingEdits.applying([dec(9): both], to: [], calendar: cal)
        let b = run(ppl, separateCardio(), events: declared, today: 10, start: 1)
        XCTAssertEqual(b.today.status, .train)
        XCTAssertEqual(b.today.dayID, pull.id)
        // 没标记、只有有氧记录的日子算有氧日
        let c = run(ppl, separateCardio(), events: [done(push, 8)], workoutDays: [8, 9], cardio: [9], today: 10, start: 1)
        XCTAssertEqual(c.today.status, .train)
        XCTAssertEqual(c.today.dayID, pull.id)
        // 标成休息的那天即使有走路记录也不算有氧日
        let d = run(ppl, separateCardio(), events: marks([8: .trained(push.id), 9: .rest]), workoutDays: [9], cardio: [9], today: 10, start: 1)
        assertCardioToday(d, next: pull)
    }

    /// 休息 / 出行不打断交替：休息完接着该练的那种
    func testRestAndTravelKeepTheExpectedType() {
        // 有氧 → 休息 → 力量（以前按日历隔天，会又排有氧）
        let r1 = run(ppl, separateCardio(), events: marks([8: .cardio, 9: .rest]), today: 10, start: 1)
        XCTAssertEqual(r1.today.status, .train)
        XCTAssertEqual(r1.today.dayID, push.id)
        XCTAssertEqual(r1.projection[1].status, .addOnDay(.cardio))
        // 力量 → 休息 → 有氧
        assertCardioToday(run(ppl, separateCardio(), events: marks([8: .trained(push.id), 9: .rest]), today: 10, start: 1), next: pull)
        // 力量 → 出行 → 有氧
        let t = run(ppl, separateCardio(), events: marks([8: .trained(push.id), 9: .travel]), today: 10, start: 1)
        assertCardioToday(t, next: pull)
        XCTAssertEqual(t.restUsedThisWeek, 1, "出行不占预算（周一没练没标记自动休息）")
        // 力量 → 没标记（自动休息）→ 有氧
        assertCardioToday(run(ppl, separateCardio(), events: marks([9: .trained(push.id)]) , today: 11, start: 1), next: pull)
        // 预测里的默认休息日（周日）也不打断：周六力量 → 周日休息 → 周一有氧
        let w = run(ppl, separateCardio(), events: marks([10: .trained(push.id), 11: .cardio]), today: 12, start: 10)
        XCTAssertEqual(w.today.status, .train, "周六力量")
        XCTAssertEqual(w.projection[1].status, .rest(.planned), "周日休息")
        XCTAssertEqual(w.projection[2].status, .addOnDay(.cardio), "周一有氧")
        XCTAssertEqual(w.projection[3].dayID, legs.id)
    }

    /// 用户没按安排练：连练两天力量 → 今天有氧；该练力量那天做了有氧 → 今天力量
    func testDeviationsRecomputeAlternation() {
        let twoStrength = run(ppl, separateCardio(), events: marks([8: .trained(push.id), 9: .trained(pull.id)]), today: 10, start: 1)
        assertCardioToday(twoStrength, next: legs)
        let twoCardio = run(ppl, separateCardio(), events: marks([7: .trained(push.id), 8: .cardio, 9: .cardio]), today: 10, start: 1)
        XCTAssertEqual(twoCardio.today.status, .train)
        XCTAssertEqual(twoCardio.today.dayID, pull.id)
        XCTAssertEqual(twoCardio.projection[1].status, .addOnDay(.cardio))
        // 今天已经练完力量：明天有氧
        let doneToday = run(ppl, separateCardio(), events: marks([8: .cardio]) + [done(push, 9)], workoutDays: [9], today: 9, start: 1)
        XCTAssertEqual(doneToday.today.status, .done)
        XCTAssertEqual(doneToday.projection[1].status, .addOnDay(.cardio))
        XCTAssertEqual(doneToday.projection[2].dayID, pull.id)
        // 今天点了「今天只做有氧」：明天力量
        let cardioToday = run(ppl, separateCardio(), events: [CycleEvent(kind: .cardioOnly, date: dec(9))], workoutDays: [9], today: 9, start: 1)
        XCTAssertEqual(cardioToday.today.status, .cardioOnly)
        XCTAssertEqual(cardioToday.projection[1].dayID, push.id)
        XCTAssertEqual(cardioToday.projection[2].status, .addOnDay(.cardio))
    }

    /// 改过去的日子后今天马上重算
    func testEditingPastDayRecomputesToday() {
        let asCardio = marks([8: .trained(push.id), 9: .cardio])
        let r1 = run(ppl, separateCardio(), events: asCardio, today: 10, start: 1)
        XCTAssertEqual(r1.today.dayID, pull.id, "昨天有氧 → 今天力量")
        let fixed = marks([9: .trained(pull.id)], base: asCardio)
        XCTAssertEqual(fixed.filter { cal.isDate($0.date, inSameDayAs: dec(9)) }.map(\.kind), [.completed])
        assertCardioToday(run(ppl, separateCardio(), events: fixed, today: 10, start: 1), next: legs)
        let unmarked = marks([9: .auto], base: fixed)
        assertCardioToday(run(ppl, separateCardio(), events: unmarked, today: 10, start: 1), next: pull)
    }

    /// 隔 2 天：两个力量日之后一个有氧日
    func testSeparateCardioEveryTwoTrainingDays() {
        let r = run(ppl, separateCardio(n: 2, budget: 0), events: marks([8: .cardio, 9: .trained(push.id)]), today: 10, start: 1)
        XCTAssertEqual(r.projection.map(\.status), [.train, .addOnDay(.cardio), .train, .train, .addOnDay(.cardio), .train, .train])
        XCTAssertEqual(r.projection.compactMap(\.dayID), [pull.id, legs.id, push.id, pull.id, legs.id])
    }

    /// HIIT 单独一天也按交替；仍不挨着腿日（只有 HIIT 算高强度）
    func testSeparateHIITAlternatesAndAvoidsLegs() {
        var s = RollingSettings.rollingDefault(restBudget: 0)
        s.hiit = AddOnRule(kind: .hiit, frequency: .everyNDays, n: 1, placement: .separateDay)
        let r = run(ppl, s, events: marks([9: .trained(push.id)]), today: 10, start: 1)
        XCTAssertEqual(r.today.status, .addOnDay(.hiit))
        XCTAssertEqual(r.projection[1].dayID, pull.id)
        // 昨天练腿：HIIT 不挨着腿日，今天练力量
        let legsYesterday = run(ppl, s, events: marks([9: .trained(legs.id)]), today: 10, start: 1)
        XCTAssertEqual(legsYesterday.today.status, .train)
    }

    /// 手表：今天是有氧日时也推送可直接开始的有氧；练完不算完成了哪个循环日
    @MainActor
    func testWatchPayloadShowsCardioDay() throws {
        let container = try ModelContainer(for: WorkoutPlan.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let a = PlanDay(weekdayIndex: 0, title: "A", focus: "", isRest: false, exercises: [])
        let b = PlanDay(weekdayIndex: 1, title: "B", focus: "", isRest: false, exercises: [])
        let plan = WorkoutPlan(goal: .gainMuscle, title: "p", summary: "", days: [a, b])
        plan.rollingSettings = separateCardio()
        container.mainContext.insert(plan)
        plan.cycleEvents = marks([9: .trained(a.id)])
        let r = RollingScheduler.compute(RollingInput(cycle: RollingPlanner.cycleInfos(plan), settings: plan.rollingSettings,
                                                      events: plan.cycleEvents, start: dec(1), today: dec(10)), calendar: cal)
        XCTAssertEqual(r.today.status, .addOnDay(.cardio))
        let p = WatchPayloadMapper.payload(plan: plan, sessions: [], now: dec(10), rolling: r)
        XCTAssertEqual(p.todayLabel, "有氧日")
        // 不预设项目：只发待选的「有氧」，手表上开始前选
        XCTAssertEqual(p.today?.exercises.map(\.name), ["有氧"])
        XCTAssertEqual(p.today?.exercises.map(\.pickKind), ["cardio"])
        XCTAssertEqual(p.today?.needsCardioPick, true)
        XCTAssertEqual(p.today?.weekdayIndex, -1)
        XCTAssertNil(p.today?.planDayID)
        let f = WatchFinishedSession(uid: "c", title: "有氧", planWeekdayIndex: -1, startedAt: dec(10), endedAt: dec(10),
                                     exercises: [], healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        WatchSync.markCompleted(f, plan: plan)
        XCTAssertEqual(plan.cycleEvents.filter { $0.kind == .completed }.count, 1, "有氧日不算完成循环日")
        XCTAssertTrue(plan.completedDays.isEmpty || !plan.completedDays.contains(DayKey.string(from: dec(10))))
    }
}
