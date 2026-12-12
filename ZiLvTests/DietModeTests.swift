import XCTest
import SwiftData
@testable import ZiLv

/// 饮食模式：每天目标、每周平均、宏量分配、进食窗口、液断上限、安全下限、推荐
final class DietModeTests: XCTestCase {
    private let cal = Calendar.current

    private func inputs(T: Double = 1800, sex: Sex = .male, weight: Double = 80, maintenance: Double = 2350,
                        training: Set<Int> = [0, 2, 4]) -> DietPlanner.Inputs {
        let base = DietPlanner.macros(kcal: T, protein: 1.8 * weight)
        return DietPlanner.Inputs(sex: sex, weightKg: weight, maintenance: maintenance, base: base,
                                  floor: CalorieCalculator.sexFloor(sex), trainingWeekdays: training)
    }

    /// 某个周一
    private var monday: Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
    }

    // MARK: 迁移默认值

    @MainActor
    func testMigrationDefaultsAreStandard() throws {
        let c = try ModelContainer(for: UserProfile.self, WorkoutPlan.self, WorkoutRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let p = UserProfile(weightKg: 80, targetWeightKg: 72)
        c.mainContext.insert(p)
        try c.mainContext.save()
        let back = try XCTUnwrap(c.mainContext.fetch(FetchDescriptor<UserProfile>()).first)
        XCTAssertEqual(back.dietMode, .standard)
        XCTAssertEqual(back.effectiveDietMode, .standard)
        XCTAssertFalse(back.dietHighProtein)
        XCTAssertNil(back.vlcdStartDate)
        XCTAssertFalse(back.floorOverrideConfirmed)
        XCTAssertEqual(back.rateConfirmedKg, 0)
        // 普通限能量的目标与原逻辑完全相同
        XCTAssertEqual(CalorieCalculator.targets(for: back), CalorieCalculator.standardTargets(for: back))
        // 不认识的值（例如以后版本写入的）按普通限能量
        back.dietModeRaw = "未知"
        XCTAssertEqual(back.dietMode, .standard)
        // 非减脂目的不启用饮食模式
        back.dietMode = .keto
        back.goal = .gainMuscle
        XCTAssertEqual(back.effectiveDietMode, .standard)
        XCTAssertEqual(CalorieCalculator.targets(for: back), CalorieCalculator.standardTargets(for: back))
    }

    // MARK: 5:2 / 隔日断食

    func testFiveTwoWeeklyAverageMatchesTarget() {
        var s = DietSettings(mode: .fiveTwo)
        s.lowWeekdays = [0, 3]
        let i = inputs(T: 1800)
        XCTAssertEqual(DietPlanner.weeklyAverage(s, i, weekStart: monday), 1800, accuracy: 1)
        let low = DietPlanner.day(s, i, date: monday)
        XCTAssertEqual(low.kind, .low)
        XCTAssertEqual(low.targets.calories, 600)   // 男 600
        let normal = DietPlanner.day(s, i, date: monday.adding(days: 1))
        XCTAssertEqual(normal.kind, .normal)
        XCTAssertEqual(normal.targets.calories, ((7 * 1800 - 2 * 600) / 5.0).rounded())
        // 女 500；按维持量 25%
        XCTAssertEqual(DietPlanner.day(s, inputs(sex: .female), date: monday).targets.calories, 500)
        s.lowDayByMaintenance = true
        XCTAssertEqual(DietPlanner.day(s, i, date: monday).targets.calories, (2350 * 0.25).rounded())
        XCTAssertEqual(DietPlanner.weeklyAverage(s, i, weekStart: monday), 1800, accuracy: 1)
    }

    func testFiveTwoDaysMustNotBeAdjacent() {
        XCTAssertTrue(DietPlanner.validFiveTwoDays([0, 3]))
        XCTAssertFalse(DietPlanner.validFiveTwoDays([1, 2]))
        XCTAssertFalse(DietPlanner.validFiveTwoDays([0, 6]))   // 周日 → 周一
        XCTAssertFalse(DietPlanner.validFiveTwoDays([3]))
    }

    func testAlternateDayScheduleAndAverage() {
        var s = DietSettings(mode: .alternateDay)
        s.adfStart = monday
        let i = inputs(T: 1700)
        let kinds = (0..<6).map { DietPlanner.day(s, i, date: monday.adding(days: $0)).kind }
        XCTAssertEqual(kinds, [.low, .normal, .low, .normal, .low, .normal])
        // 起始日之前也正确交替
        XCTAssertEqual(DietPlanner.day(s, i, date: monday.adding(days: -1)).kind, .normal)
        XCTAssertEqual(DietPlanner.day(s, i, date: monday.adding(days: -2)).kind, .low)
        // 两周（偶数天）平均 = 目标
        XCTAssertEqual(DietPlanner.weeklyAverage(s, i, weekStart: monday, days: 14), 1700, accuracy: 1)
    }

    // MARK: 低碳 / 生酮 / 高蛋白

    func testLowCarbAndKetoMacros() {
        let i = inputs(T: 2000, weight: 80)
        let lc = DietPlanner.day(DietSettings(mode: .lowCarb), i, date: monday).targets
        XCTAssertEqual(lc.calories, 2000)
        XCTAssertEqual(lc.carbs, 100)   // min(100, 26% × 2000 / 4 = 130)
        XCTAssertEqual(lc.protein, 144)
        XCTAssertEqual(lc.protein * 4 + lc.carbs * 4 + lc.fat * 9, 2000, accuracy: 10, "脂肪补足其余热量")
        let small = DietPlanner.day(DietSettings(mode: .lowCarb), inputs(T: 1300, weight: 60), date: monday).targets
        XCTAssertEqual(small.carbs, (0.26 * 1300 / 4).rounded())

        var k = DietSettings(mode: .keto)
        let keto = DietPlanner.day(k, i, date: monday).targets
        XCTAssertEqual(keto.carbs, 30)
        XCTAssertEqual(keto.protein, 144, "生酮蛋白质保持较高")
        XCTAssertGreaterThan(keto.fat * 9, 2000 * 0.5)
        k.ketoCarbLimitG = 5
        XCTAssertEqual(DietPlanner.day(k, i, date: monday).targets.carbs, 20, "下限 20 g")
        k.ketoCarbLimitG = 80
        XCTAssertEqual(DietPlanner.day(k, i, date: monday).targets.carbs, 50, "上限 50 g")
    }

    func testHighProteinToggleCombines() {
        let i = inputs(T: 2000, weight: 80)
        var s = DietSettings(mode: .keto, highProtein: true, proteinPerKg: 2.2)
        XCTAssertEqual(DietPlanner.day(s, i, date: monday).targets.protein, 176)
        s.mode = .highProtein
        s.highProtein = false
        s.proteinPerKg = 3.0   // 超出范围按 2.2
        XCTAssertEqual(DietPlanner.day(s, i, date: monday).targets.protein, 176)
        s.proteinPerKg = 1.6
        let t = DietPlanner.day(s, i, date: monday).targets
        XCTAssertEqual(t.protein, 128)
        XCTAssertEqual(t.calories, 2000)
    }

    // MARK: 碳循环

    func testCarbCyclingWeeklyCaloriesUnchanged() {
        let i = inputs(T: 2000, weight: 80, training: [0, 2, 4])
        let s = DietSettings(mode: .carbCycling)
        XCTAssertEqual(DietPlanner.weeklyAverage(s, i, weekStart: monday), 2000, accuracy: 1)
        let mon = DietPlanner.day(s, i, date: monday)
        let tue = DietPlanner.day(s, i, date: monday.adding(days: 1))
        XCTAssertEqual(mon.kind, .highCarb)
        XCTAssertEqual(tue.kind, .lowCarb)
        XCTAssertGreaterThan(mon.targets.carbs, tue.targets.carbs * 2)
        XCTAssertEqual(tue.targets.carbs, 80)   // 1 g/kg
        // 当天记录了训练：按高碳日
        XCTAssertEqual(DietPlanner.day(s, i, date: monday.adding(days: 1), training: true).kind, .highCarb)
        // 休息日不低于安全下限
        let k = DietPlanner.carbCycleKcal(T: 1550, trainingDays: 5, floor: 1500)
        XCTAssertGreaterThanOrEqual(k.rest, 1500)
        XCTAssertEqual(5 * k.high + 2 * k.rest, 7 * 1550, accuracy: 1)
    }

    // MARK: 进食窗口

    func testEatingWindowStateAndCountdown() {
        let w = EatingWindow(startMinutes: 12 * 60, hours: 8)   // 12:00–20:00
        let at = { (h: Int, m: Int) in self.cal.date(bySettingHour: h, minute: m, second: 0, of: self.monday)! }
        XCTAssertEqual(w.state(at: at(13, 47)), .eating(endsAt: at(20, 0)))
        XCTAssertEqual(EatingWindow.statusText(w.state(at: at(17, 47)), now: at(17, 47)), "进食中 剩 2:13")
        XCTAssertEqual(w.state(at: at(6, 20)), .fasting(opensAt: at(12, 0)))
        XCTAssertEqual(EatingWindow.statusText(w.state(at: at(6, 20)), now: at(6, 20)), "断食中 还有 5:40 开饭")
        // 窗口结束后 → 明天中午
        let tomorrowNoon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: monday.adding(days: 1))!
        XCTAssertEqual(w.state(at: at(20, 0)), .fasting(opensAt: tomorrowNoon))
        XCTAssertEqual(w.startText, "12:00")
        XCTAssertEqual(w.endText, "20:00")
    }

    func testEatingWindowAcrossMidnight() {
        let w = EatingWindow(startMinutes: 20 * 60, hours: 6)   // 20:00–次日 02:00
        let at = { (d: Int, h: Int, m: Int) in self.cal.date(bySettingHour: h, minute: m, second: 0, of: self.monday.adding(days: d))! }
        XCTAssertEqual(w.state(at: at(1, 1, 0)), .eating(endsAt: at(1, 2, 0)), "凌晨 1 点仍在前一天开始的窗口内")
        XCTAssertEqual(w.state(at: at(0, 23, 0)), .eating(endsAt: at(1, 2, 0)))
        XCTAssertEqual(w.state(at: at(1, 3, 0)), .fasting(opensAt: at(1, 20, 0)))
        XCTAssertEqual(w.endText, "02:00")
        XCTAssertEqual(EatingWindow.countdown(59), "0:01")
        XCTAssertEqual(EatingWindow.countdown(0), "0:00")
    }

    func testOutsideWindowDetection() {
        var s = DietSettings(mode: .timeRestricted)
        s.fasting = .h18
        s.windowStartMinutes = 11 * 60   // 11:00–17:00
        let at = { (h: Int) in self.cal.date(bySettingHour: h, minute: 30, second: 0, of: self.monday)! }
        XCTAssertFalse(DietPlanner.isOutsideWindow(s, date: at(12)))
        XCTAssertTrue(DietPlanner.isOutsideWindow(s, date: at(8)))
        XCTAssertTrue(DietPlanner.isOutsideWindow(s, date: at(17)))
        s.mode = .standard
        XCTAssertFalse(DietPlanner.isOutsideWindow(s, date: at(8)), "其他模式不检查")
        // 一日一餐窗口 1 小时
        XCTAssertEqual(FastingSchedule.omad.eatingHours, 1)
    }

    // MARK: 液断

    func testVLCDCapAndAutoExit() {
        let start = monday.startOfDay
        XCTAssertEqual(VLCDPlan.status(start: start, plannedWeeks: 8, now: start), .active(day: 1, total: 56))
        XCTAssertEqual(VLCDPlan.status(start: start, plannedWeeks: 8, now: start.adding(days: 55)), .active(day: 56, total: 56))
        XCTAssertEqual(VLCDPlan.status(start: start, plannedWeeks: 8, now: start.adding(days: 56)), .finished)
        // 计划超过 12 周按 12 周
        XCTAssertEqual(VLCDPlan.status(start: start, plannedWeeks: 20, now: start.adding(days: 83)), .active(day: 84, total: 84))
        XCTAssertEqual(VLCDPlan.status(start: start, plannedWeeks: 20, now: start.adding(days: 84)), .finished)
        XCTAssertEqual(VLCDPlan.status(start: nil, plannedWeeks: 8), .inactive)

        let p = UserProfile(weightKg: 110, targetWeightKg: 90)
        p.dietMode = .vlcd
        p.vlcdStartDate = start
        p.vlcdPlannedWeeks = 4
        XCTAssertFalse(VLCDPlan.autoExitIfNeeded(p, now: start.adding(days: 10)))
        XCTAssertTrue(VLCDPlan.autoExitIfNeeded(p, now: start.adding(days: 28)))
        XCTAssertEqual(p.dietMode, .standard)
        XCTAssertNil(p.vlcdStartDate)
        XCTAssertEqual(p.vlcdRefeedUntil, start.adding(days: 28).adding(days: 14), "复食指导 2 周")
    }

    func testVLCDTargets() {
        var s = DietSettings(mode: .vlcd)
        s.vlcdKcal = 1200   // 超过上限按 800
        let t = DietPlanner.day(s, inputs(weight: 110), date: monday)
        XCTAssertEqual(t.kind, .vlcd)
        XCTAssertEqual(t.targets.calories, 800)
        XCTAssertEqual(t.targets.protein, 110 - 0, accuracy: 1, "1.0 g/kg，且不超过 60% 热量（120 g）")
        XCTAssertGreaterThanOrEqual(t.targets.protein, 0.8 * 110)
        s.vlcdKcal = 200
        XCTAssertEqual(DietPlanner.day(s, inputs(weight: 110), date: monday).targets.calories, 400)
    }

    // MARK: 安全下限与速度警告

    func testFloorsForNonVLCDModes() {
        let p = UserProfile(sex: .female, heightCm: 155, weightKg: 52, targetWeightKg: 47, goal: .loseFat)
        p.weeklyRateKg = 1.0
        for m in DietMode.allCases where m != .vlcd && m != .fiveTwo && m != .alternateDay && m != .carbCycling {
            p.dietMode = m
            XCTAssertGreaterThanOrEqual(CalorieCalculator.targets(for: p).calories, 1200, "\(m)")
        }
        // 5:2 / 隔日 / 碳循环：轻断食日可以低，但一周平均不低于下限
        p.dietMode = .fiveTwo
        let s = DietPlanner.settings(for: p), i = DietPlanner.inputs(for: p)
        XCTAssertGreaterThanOrEqual(DietPlanner.weeklyAverage(s, i, weekStart: monday), 1199)
        // 手动目标低于下限：没确认时按下限，确认后生效（但不低于 1000）
        p.dietMode = .standard
        p.customCalorieTarget = 1100
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).calories, 1200)
        XCTAssertTrue(CalorieCalculator.targetPlan(for: p).capped)
        p.floorOverrideConfirmed = true
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).calories, 1100)
        p.customCalorieTarget = 700
        XCTAssertEqual(CalorieCalculator.targetPlan(for: p).calories, CalorieCalculator.absoluteMinimum)
        // 男性下限 1500
        let m = UserProfile(sex: .male, heightCm: 165, weightKg: 60, targetWeightKg: 55, goal: .loseFat)
        m.weeklyRateKg = 1.0
        XCTAssertGreaterThanOrEqual(CalorieCalculator.targets(for: m).calories, 1500)
    }

    func testRateWarningTiers() {
        // 60 kg：0.6 kg/周 = 1% → 正常；0.65 → 注意；0.95 (>1.5%) → 警告
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 0.6, weightKg: 60), .ok)
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 0.65, weightKg: 60), .caution)
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 0.95, weightKg: 60), .danger)
        // 120 kg：1.1 kg/周 < 1% 但 > 1 kg → 注意
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 1.1, weightKg: 120), .caution)
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 1.0, weightKg: 120), .ok)
        // 低于下限 → 警告
        XCTAssertEqual(DietSafety.rateLevel(rateKg: 0.5, weightKg: 80, belowFloor: true), .danger)
        // 确认过同样或更快的速度不再询问；提高后重新询问
        XCTAssertTrue(DietSafety.needsRateConfirmation(level: .caution, rateKg: 0.8, confirmedKg: 0))
        XCTAssertFalse(DietSafety.needsRateConfirmation(level: .caution, rateKg: 0.8, confirmedKg: 0.8))
        XCTAssertFalse(DietSafety.needsRateConfirmation(level: .caution, rateKg: 0.7, confirmedKg: 0.8))
        XCTAssertTrue(DietSafety.needsRateConfirmation(level: .danger, rateKg: 1.0, confirmedKg: 0.8))
        XCTAssertFalse(DietSafety.needsRateConfirmation(level: .ok, rateKg: 0.5, confirmedKg: 0))
    }

    func testDraftConfirmations() {
        var d = ProfileDraft()
        // 女，90 kg，日常消耗约 2400 千卡
        d.sex = .female; d.weightKg = 90; d.targetWeightKg = 75; d.heightCm = 160; d.goal = .loseFat; d.activity = .active
        d.weeklyRate = 0.5
        XCTAssertEqual(d.pendingConfirmations, [])
        d.weeklyRate = 1.0   // 约 1.1%/周
        XCTAssertFalse(d.belowFloor)
        XCTAssertEqual(d.rateLevel, .caution)
        XCTAssertEqual(d.pendingConfirmations, [.rate(.caution)])
        d.weeklyRate = 1.5   // 约 1.7%/周，且目标低于 1200
        XCTAssertTrue(d.belowFloor)
        XCTAssertEqual(d.pendingConfirmations, [.rate(.danger), .floor])
        d.rateConfirmedKg = 1.5; d.floorOverride = true
        XCTAssertEqual(d.pendingConfirmations, [])
        d.weeklyRate = 1.8
        XCTAssertEqual(d.pendingConfirmations, [.rate(.danger)], "提高速度后重新确认")
        // 液断进行中：不检查下限
        d.vlcdActive = true; d.floorOverride = false
        XCTAssertFalse(d.belowFloor)
        // 应用到档案：自定义速度照常保存
        let p = UserProfile()
        d.weeklyRate = 0.6; d.vlcdActive = false
        d.apply(to: p)
        XCTAssertEqual(p.weeklyRateKg, 0.6)
    }

    func testWeeklyLossCheck() {
        let now = monday
        let w = [(now.adding(days: -14), 100.0), (now, 96.0)]   // 2 周 4% → 2%/周
        XCTAssertEqual(DietSafety.weeklyLossPercent(w, now: now) ?? 0, 2, accuracy: 0.01)
        XCTAssertFalse(DietSafety.warnings(mode: .vlcd, sex: .male, weights: w, foods: [], now: now).isEmpty)
        XCTAssertNil(DietSafety.weeklyLossPercent([(now.adding(days: -3), 100.0), (now, 99.0)], now: now), "不足 7 天不判断")
        // 长期低于下限
        let foods = (1...10).map { (now.adding(days: -$0), 900.0) }
        XCTAssertEqual(DietSafety.lowIntakeDays(foods, floor: 1200, now: now), 10)
        XCTAssertFalse(DietSafety.warnings(mode: .standard, sex: .female, weights: [], foods: foods, now: now).isEmpty)
        XCTAssertTrue(DietSafety.warnings(mode: .vlcd, sex: .female, weights: [], foods: foods, now: now).isEmpty, "液断本身低于下限，不重复提醒")
        let seven = Array(foods.prefix(7))
        XCTAssertFalse(DietSafety.warnings(mode: .standard, sex: .female, weights: [], foods: seven, now: now).isEmpty)
        XCTAssertTrue(DietSafety.warnings(mode: .alternateDay, sex: .female, weights: [], foods: seven, now: now).isEmpty, "隔日断食计划内的轻断食日不算")
    }

    // MARK: 推荐

    private let healthy = DietRecommender.Person(age: 28, sex: .male, bmi: 26, weightKg: 82)

    func testRecommendYoungHealthyRegular() {
        var q = DietQuiz()
        q.scheduleRegularity = 2
        q.kgToLose = 5; q.weeks = 12
        let top = DietRecommender.top(healthy, q).map(\.mode)
        XCTAssertEqual(Set(top), [.timeRestricted, .standard, .highProtein], "\(top)")
        // 所有模式都列出
        XCTAssertEqual(DietRecommender.rank(healthy, q).count, DietMode.allCases.count)
    }

    func testRecommendEatingDisorderNoFasting() {
        var q = DietQuiz()
        q.eatingDisorder = true
        q.hungerTolerance = 2; q.scheduleRegularity = 2
        let r = DietRecommender.rank(healthy, q)
        for m in [DietMode.timeRestricted, .fiveTwo, .alternateDay, .vlcd] {
            XCTAssertTrue(r.first { $0.mode == m }!.excluded, "\(m)")
        }
        XCTAssertTrue(DietRecommender.top(healthy, q).allSatisfy { !$0.mode.isFasting })
    }

    func testRecommendVLCDGates() {
        let q = DietQuiz()
        let normal = DietRecommender.Person(age: 30, sex: .female, bmi: 24, weightKg: 62)
        XCTAssertNotNil(DietRecommender.evaluate(.vlcd, normal, q).excludedReason)
        let obese = DietRecommender.Person(age: 40, sex: .male, bmi: 33, weightKg: 105)
        XCTAssertNil(DietRecommender.evaluate(.vlcd, obese, q).excludedReason)
        var heart = q; heart.heartOrBP = true
        XCTAssertNotNil(DietRecommender.evaluate(.vlcd, obese, heart).excludedReason)
        let overweight = DietRecommender.Person(age: 40, sex: .male, bmi: 27, weightKg: 85)
        XCTAssertNotNil(DietRecommender.evaluate(.vlcd, overweight, q).excludedReason)
        var sup = q; sup.clinicianSupervised = true
        XCTAssertNil(DietRecommender.evaluate(.vlcd, overweight, sup).excludedReason)
        let teen = DietRecommender.Person(age: 16, sex: .male, bmi: 31, weightKg: 95)
        XCTAssertNotNil(DietRecommender.evaluate(.vlcd, teen, sup).excludedReason)
        XCTAssertNotNil(DietRecommender.evaluate(.keto, teen, q).excludedReason)
    }

    func testRecommendDiabeticOnInsulin() {
        var q = DietQuiz()
        q.diabetesMeds = true
        let p = DietRecommender.Person(age: 50, sex: .male, bmi: 32, weightKg: 100)
        let r = DietRecommender.rank(p, q)
        for m in DietMode.allCases where m.isFasting {
            XCTAssertTrue(r.first { $0.mode == m }!.excluded, "\(m)")
        }
        XCTAssertFalse(r.first { $0.mode == .keto }!.cautions.isEmpty)
    }

    func testRecommendCarbLoverTrainsOften() {
        var q = DietQuiz()
        q.carbLove = 2; q.strengthPerWeek = 4
        let top = DietRecommender.top(healthy, q).map(\.mode)
        XCTAssertTrue(top.contains(.carbCycling), "\(top)")
        XCTAssertFalse(top.contains(.keto))
        XCTAssertEqual(DietRecommender.evaluate(.keto, healthy, q).pain, .high)
    }

    func testRecommendCautionsAndRate() {
        var q = DietQuiz()
        q.kidney = true; q.gout = true
        XCTAssertFalse(DietRecommender.evaluate(.highProtein, healthy, q).cautions.isEmpty)
        XCTAssertGreaterThanOrEqual(DietRecommender.evaluate(.keto, healthy, q).cautions.count, 2)
        q.kgToLose = 12; q.weeks = 8   // 1.5 kg/周，约 1.8%
        XCTAssertTrue(DietRecommender.unrealistic(q, weightKg: 82))
        q.weeks = 24
        XCTAssertFalse(DietRecommender.unrealistic(q, weightKg: 82))
    }

    @MainActor
    func testSnapshotCarriesFastingWindow() throws {
        let c = try ModelContainer(for: UserProfile.self, FoodEntry.self, WorkoutRecord.self, WorkoutPlan.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let p = UserProfile(weightKg: 80, targetWeightKg: 72)
        p.dietMode = .timeRestricted
        c.mainContext.insert(p)
        let s = try XCTUnwrap(TodaySummary.make(c.mainContext))
        XCTAssertTrue(s.windowEnd != nil || s.windowOpen != nil)
        XCTAssertNotNil(s.dietLine)
        // 旧版手表数据（没有新字段）仍能解码
        let old = #"{"date":0,"remainingKcal":1,"budgetKcal":2,"intakeKcal":1,"proteinG":1,"proteinTargetG":2}"#
        XCTAssertNotNil(try? JSONDecoder().decode(TodaySnapshot.self, from: Data(old.utf8)))
    }
}
