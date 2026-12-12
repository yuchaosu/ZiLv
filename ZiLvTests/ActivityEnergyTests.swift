import XCTest
@testable import ZiLv

final class ActivityEnergyTests: XCTestCase {
    private let day = Calendar.current.startOfDay(for: .now)
    private func t(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
    private func s(_ a: Double, _ b: Double, _ kcal: Double, own: Bool = false) -> ActivityEnergy.Sample {
        .init(start: t(a), end: t(b), kcal: kcal, fromThisApp: own)
    }

    func testSplitsOwnAppWorkoutsAndEveryday() {
        let samples = [
            s(8, 9, 100),                // 日常步行
            s(18, 19, 300, own: true),   // 本 App 写入的训练能量
            s(18, 19, 280),              // 同一时间 Apple Watch 记录的（落在训练时间段内）
            s(20, 21, 50),               // 晚上散步
        ]
        let b = ActivityEnergy.split(samples, workouts: [DateInterval(start: t(18), end: t(19))])
        XCTAssertEqual(b.total, 730, accuracy: 0.01)
        XCTAssertEqual(b.thisApp, 300, accuracy: 0.01)
        XCTAssertEqual(b.duringWorkouts, 280, accuracy: 0.01)
        XCTAssertEqual(b.everyday, 150, accuracy: 0.01)
    }

    func testSampleCrossingWorkoutBoundaryIsProrated() {
        // 一半时间在训练里
        let b = ActivityEnergy.split([s(9, 11, 200)], workouts: [DateInterval(start: t(10), end: t(12))])
        XCTAssertEqual(b.duringWorkouts, 100, accuracy: 0.01)
        XCTAssertEqual(b.everyday, 100, accuracy: 0.01)
    }

    func testOverlappingWorkoutsAreNotDoubleSubtracted() {
        // 两条记录时间重叠（如手表训练 + 从「健康」导入的同一场）：样本只扣一次
        let w = [DateInterval(start: t(10), end: t(11)), DateInterval(start: t(10.5), end: t(11.5))]
        let b = ActivityEnergy.split([s(10, 12, 200)], workouts: w)
        XCTAssertEqual(b.duringWorkouts, 150, accuracy: 0.01)
        XCTAssertEqual(b.everyday, 50, accuracy: 0.01)
        XCTAssertEqual(ActivityEnergy.merge(w).count, 1)
    }

    func testInstantSamplesAndZeroOrNegative() {
        let b = ActivityEnergy.split([s(10, 10, 5), s(13, 13, 7), s(14, 15, 0), s(14, 15, -3)],
                                     workouts: [DateInterval(start: t(9.5), end: t(10.5))])
        XCTAssertEqual(b.duringWorkouts, 5, accuracy: 0.01)
        XCTAssertEqual(b.everyday, 7, accuracy: 0.01)
        XCTAssertEqual(b.total, 12, accuracy: 0.01)
    }

    func testBonusOnlyCountsAboveActivityFactorAllowance() {
        // BMR 1500，久坐 1.2：活动系数已含 300 千卡日常活动
        XCTAssertEqual(ActivityEnergy.bonus(everyday: 200, bmr: 1500, activityFactor: 1.2), 0)
        XCTAssertEqual(ActivityEnergy.bonus(everyday: 300, bmr: 1500, activityFactor: 1.2), 0, accuracy: 0.01)
        XCTAssertEqual(ActivityEnergy.bonus(everyday: 650, bmr: 1500, activityFactor: 1.2), 350, accuracy: 0.01)
        // 中度 1.55：已含 825
        XCTAssertEqual(ActivityEnergy.bonus(everyday: 650, bmr: 1500, activityFactor: 1.55), 0)
    }

    @MainActor
    func testTodayBonusRespectsSettingAndCalibration() {
        let d = UserDefaults.standard
        let keys = [ActivityEnergy.enabledKey, WeightTrend.adaptiveKey, WeightTrend.adaptiveValueKey]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }

        let profile = UserProfile()
        let bmr = CalorieCalculator.bmr(profile.body)
        let allowance = (profile.activity.factor - 1) * bmr
        let samples = [s(8, 9, allowance + 400)]
        d.set(false, forKey: WeightTrend.adaptiveKey)

        d.set(true, forKey: ActivityEnergy.enabledKey)
        XCTAssertEqual(ActivityEnergy.todayBonus(profile: profile, workouts: [], samples: samples), 400, accuracy: 0.5)

        d.set(false, forKey: ActivityEnergy.enabledKey)
        XCTAssertEqual(ActivityEnergy.todayBonus(profile: profile, workouts: [], samples: samples), 0)

        d.set(true, forKey: ActivityEnergy.enabledKey)
        d.set(true, forKey: WeightTrend.adaptiveKey)
        d.set(2300.0, forKey: WeightTrend.adaptiveValueKey)
        XCTAssertEqual(ActivityEnergy.todayBonus(profile: profile, workouts: [], samples: samples), 0)

        // 不是今天不加成
        d.set(false, forKey: WeightTrend.adaptiveKey)
        XCTAssertEqual(ActivityEnergy.todayBonus(profile: profile, workouts: [], samples: samples,
                                                 date: .now.addingTimeInterval(-86400 * 2)), 0)
    }
}
