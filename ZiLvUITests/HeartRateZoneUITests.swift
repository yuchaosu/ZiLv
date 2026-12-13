import XCTest

/// 心率区间界面（示例数据，不读「健康」）：每个界面能打开、关键控件在。
/// 设置环境变量 TEST_RUNNER_HRZONE_SHOTS=<目录> 时把截图存到那个目录
final class HeartRateZoneUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func open(_ screen: String) {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-seedDemo", "YES", "-screenshotMode", "YES",
                               "-debugScreen", "hrzone-\(screen)"]
        app.launch()
        dismissSystemAlert()
    }

    /// 系统权限弹窗（通知）：点「不允许」
    private func dismissSystemAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<2 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 4) else { return }
            let deny = alert.buttons.element(boundBy: 0)
            if deny.exists { deny.tap() }
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["HRZONE_SHOTS"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testZoneCards() {
        for kind in ["strength", "cardio", "hiit"] {
            open(kind)
            XCTAssertTrue(app.descendants(matching: .any)["hrzone.bars"].waitForExistence(timeout: 20), kind)
            shot("hrzone-\(kind)")
            app.swipeUp()
            XCTAssertTrue(app.descendants(matching: .any)["hrzone.insight"].waitForExistence(timeout: 5), kind)
            shot("hrzone-\(kind)-2")
        }
    }

    func testFinishSettingsStats() {
        open("finish")
        XCTAssertTrue(app.staticTexts["训练完成"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["hrzone.bars"].waitForExistence(timeout: 5))
        shot("hrzone-finish")

        open("settings")
        XCTAssertTrue(app.textFields["hrzone.max"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Z2 有氧基础"].exists)
        shot("hrzone-settings")

        open("stats")
        XCTAssertTrue(app.descendants(matching: .any)["hrzone.weekly"].waitForExistence(timeout: 20))
        shot("hrzone-stats")
    }
}
