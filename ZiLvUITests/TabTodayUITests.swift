import XCTest

/// 点「首页」「饮食」标签回到今天（切过来、在本页再点一次都算）
final class TabTodayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES"]
        app.launch()
    }

    /// 日期行里的「今天」按钮只在不是今天时出现
    private var notToday: Bool { app.buttons["今天"].waitForExistence(timeout: 2) }

    private func goYesterday() {
        app.buttons["chevron.left"].firstMatch.tap()
        XCTAssertTrue(notToday, "← 之后应该在昨天")
    }

    func testDietTabReturnsToToday() {
        app.tabBars.buttons["饮食"].tap()
        goYesterday()
        app.tabBars.buttons["日历"].tap()
        app.tabBars.buttons["饮食"].tap()
        XCTAssertFalse(app.buttons["今天"].waitForExistence(timeout: 1), "切回饮食页应回到今天")

        goYesterday()
        app.tabBars.buttons["饮食"].tap()
        XCTAssertFalse(app.buttons["今天"].waitForExistence(timeout: 1), "在饮食页再点一次饮食也回到今天")
    }

    func testHomeTabReturnsToToday() {
        app.tabBars.buttons["首页"].tap()
        goYesterday()
        app.tabBars.buttons["我的"].tap()
        app.tabBars.buttons["首页"].tap()
        XCTAssertFalse(app.buttons["今天"].waitForExistence(timeout: 1), "切回首页应回到今天")

        goYesterday()
        app.tabBars.buttons["首页"].tap()
        XCTAssertFalse(app.buttons["今天"].waitForExistence(timeout: 1), "在首页再点一次首页也回到今天")
    }
}
