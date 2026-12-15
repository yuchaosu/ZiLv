import XCTest
@testable import ZiLv

/// 跨天回到今天、营养素占建议的百分比
final class DayRolloverTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testSameDayDoesNotRoll() {
        let seen = cal.startOfDay(for: at(2026, 12, 14, 9))
        XCTAssertFalse(DayRollover.dayChanged(since: seen, now: at(2026, 12, 14, 23, 59), calendar: cal),
                       "同一天里自己切到别的日子看，不能被拉回今天")
    }

    func testNextMorningRolls() {
        // 前一晚 11 点打开、没退出，第二天早上回到 App
        let seen = cal.startOfDay(for: at(2026, 12, 14, 23))
        XCTAssertTrue(DayRollover.dayChanged(since: seen, now: at(2026, 12, 15, 7), calendar: cal))
        XCTAssertTrue(DayRollover.dayChanged(since: seen, now: at(2026, 12, 15, 0, 0), calendar: cal), "刚过午夜也算")
    }

    func testPercent() {
        XCTAssertEqual(NutrientPercent.value(50, of: 200), 25)
        XCTAssertEqual(NutrientPercent.value(2_450, of: 2_000), 123, "超过也照实显示")
        XCTAssertEqual(NutrientPercent.text(0.5, of: 3), "17%", "四舍五入")
        XCTAssertNil(NutrientPercent.value(10, of: 0), "没有建议量不显示")
        XCTAssertNil(NutrientPercent.value(.nan, of: 100))
    }
}
