import XCTest

/// 饮食页切换日期：DaySwitcher 在 List 行里，点「今天」不能连带触发 ← →（曾经点「今天」后日期跑到明天、数据全空、再也切不动）
final class DietDateSwitchUITests: XCTestCase {
    func testTodayButtonReturnsToToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-screenshotMode", "YES"]
        app.launch()
        app.tabBars.buttons["饮食"].tap()
        let today = app.buttons.matching(NSPredicate(format: "label == '今天'")).firstMatch
        let prev = app.buttons["chevron.left"].firstMatch.exists ? app.buttons["chevron.left"].firstMatch : app.buttons["Back"].firstMatch
        XCTAssertTrue(prev.waitForExistence(timeout: 5))
        XCTAssertFalse(today.exists, "一开始就是今天")
        let breakfast = app.staticTexts["牛奶"]
        XCTAssertTrue(breakfast.waitForExistence(timeout: 5), "示例数据今天应有牛奶")

        prev.tap()
        XCTAssertTrue(today.waitForExistence(timeout: 5), "切到昨天后应出现「今天」")
        XCTAssertFalse(breakfast.exists, "昨天的早餐不是牛奶")

        today.tap()
        XCTAssertTrue(breakfast.waitForExistence(timeout: 5), "回到今天后今天的记录应在")
        XCTAssertFalse(today.exists, "回到今天后「今天」按钮应消失")

        prev.tap(); prev.tap()
        XCTAssertTrue(today.waitForExistence(timeout: 5), "回到今天后还能再往前切")
        XCTAssertFalse(breakfast.exists)
    }
}
