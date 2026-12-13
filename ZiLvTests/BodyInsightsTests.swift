import XCTest
@testable import ZiLv

final class BodyInsightsTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: WeightTrend.adaptiveKey)
        UserDefaults.standard.removeObject(forKey: WeightTrend.adaptiveValueKey)
    }

    func testTrendSmoothsDailyNoise() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        // 真实趋势每天 -0.05 kg，叠加 ±0.6 kg 水分波动
        let recs = (0..<40).map { d in (Calendar.current.date(byAdding: .day, value: d, to: start)!, 80 - 0.05 * Double(d) + (d % 2 == 0 ? 0.6 : -0.6)) }
        let t = WeightTrend.smoothed(recs)
        XCTAssertEqual(t.count, 40)
        let rawSwing = abs(recs[39].1 - recs[38].1)
        let trendSwing = abs(t[39].trend - t[38].trend)
        XCTAssertGreaterThan(rawSwing, 1)
        XCTAssertLessThan(trendSwing, 0.2, "趋势不跟着每天的水分波动")
        XCTAssertEqual(t[39].trend, 78.05, accuracy: 0.8)
    }

    func testMeasuredExpenditure() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cal = Calendar.current
        func day(_ d: Int) -> Date { cal.date(byAdding: .day, value: d, to: cal.startOfDay(for: now))!.addingTimeInterval(12 * 3600) }
        // 28 天每天吃 2000 千卡、运动 300 千卡，体重每天降 0.1 kg（约 770 千卡缺口）
        let foods = (-28..<0).map { (day($0), 2000.0) }
        let workouts = (-28..<0).map { (day($0), 300.0) }
        let weights = (-42..<0).map { (day($0), 80 + 0.1 * Double(-$0)) }
        let e = try XCTUnwrap(WeightTrend.expenditure(foods: foods, workouts: workouts, weights: weights, now: now))
        // 日常消耗 ≈ 2000 + 770 − 300 = 2470（平滑有滞后，给一定误差）
        XCTAssertEqual(e.baseline, 2470, accuracy: 200)
        XCTAssertGreaterThanOrEqual(e.loggedDays, 27)
        // 记录太少时不给
        XCTAssertNil(WeightTrend.expenditure(foods: Array(foods.prefix(10)), workouts: [], weights: weights, now: now))
        // 校准开关
        XCTAssertEqual(WeightTrend.calibratedBaseline(formula: 2200, bmr: 1700), 2200)
        UserDefaults.standard.set(true, forKey: WeightTrend.adaptiveKey)
        UserDefaults.standard.set(2470.0, forKey: WeightTrend.adaptiveValueKey)
        XCTAssertEqual(WeightTrend.calibratedBaseline(formula: 2200, bmr: 1700), 2470)
        UserDefaults.standard.set(900.0, forKey: WeightTrend.adaptiveValueKey)
        XCTAssertEqual(WeightTrend.calibratedBaseline(formula: 2200, bmr: 1700), 1700, "不低于基础代谢")
    }

    func testProteinPerMealAndLength() {
        XCTAssertEqual(ProteinPlan.perMeal(weightKg: 75), 30)
        XCTAssertFalse(ProteinPlan.countsPerMeal(.snack))
        UserDefaults.standard.set("lb", forKey: WeightUnit.bodyKey)
        XCTAssertEqual(LengthUnit.text(81.28), "32.0 in")
        UserDefaults.standard.removeObject(forKey: WeightUnit.bodyKey)
        XCTAssertEqual(LengthUnit.text(81.28), "81.3 cm")
        XCTAssertEqual(LengthUnit.text(-1), "—")
    }
}
