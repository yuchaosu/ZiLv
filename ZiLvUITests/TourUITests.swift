import XCTest

/// 使用指南（引导气泡）：真实页面上一步步走；保存 / 开始被拦下；走完不产生任何数据
final class TourUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-resetData", "YES", "-seedDemo", "YES",
                               "-tourDataProbe", "YES", "-startTab", "0"] + extra
        app.launch()
    }

    /// 各类记录的条数（DEBUG 的隐藏元素）
    private var counts: String {
        let probe = app.otherElements["tour-data-probe"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.label
    }

    private func waitText(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[s].waitForExistence(timeout: 8), "没出现：\(s)", file: file, line: line)
    }

    private func next() { app.buttons["tour-next"].tap() }

    /// 有好几个同名按钮（弹出页叠在一起）时点最上面能点的那个
    private func tapTopmost(_ label: String) {
        let hittable = app.buttons.matching(identifier: label).allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertFalse(hittable.isEmpty, "找不到可点的「\(label)」")
        hittable.last?.tap()
    }

    private func assertTourGone() {
        XCTAssertFalse(app.otherElements["tour-bubble"].waitForExistence(timeout: 2))
    }

    /// 截图检查：`TEST_RUNNER_TOUR_SHOTS=<目录>` 时把截图存到这个目录
    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TOUR_SHOTS"] else { return }
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testQuickStartChapter() {
        launch(["-debugScreen", "touroffer"])
        let before = counts
        XCTAssertTrue(app.buttons["tour-start"].waitForExistence(timeout: 10))
        shot("offer")
        app.buttons["tour-start"].tap()

        waitText("这里是今天还能吃多少")
        // 压暗处点了没反应
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        waitText("这里是今天还能吃多少")
        next()

        waitText("先点「饮食」")
        shot("tabbar")
        app.tabBars.buttons["饮食"].tap()
        waitText("记饮食点这里的＋")
        shot("toolbar-plus")
        next()

        waitText("先点「训练」")
        app.tabBars.buttons["训练"].tap()
        waitText("训练分「记录」和「计划」")
        next()

        waitText("先点「我的」")
        app.tabBars.buttons["我的"].tap()
        waitText("点「设置」")
        app.buttons["settings-link"].tap()
        waitText("使用指南在这里")
        next()

        waitText("点这里返回上一页")
        shot("back")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        waitText("点这里关闭")
        shot("close-sheet")
        tapTopmost("关闭")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testMealChapterSavesNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "meal", "-startTab", "2"])
        let before = counts
        waitText("点＋，记一餐")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()

        waitText("点一个食物，比如米饭")
        app.staticTexts["米饭"].firstMatch.tap()

        waitText("选单位，数量自己填")
        next()
        waitText("这里保存")
        shot("blocked-save-meal")
        next()

        waitText("点这里退出")
        tapTopmost("取消")
        waitText("再点这里关闭")
        tapTopmost("取消")
        waitText("＋里还能扫码、拍成分表")
        next()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testChapterListAndLabelScanChapter() {
        launch(["-startTab", "4"])
        let before = counts
        for _ in 0..<5 where !app.buttons["settings-link"].isHittable { app.swipeUp() }
        app.buttons["settings-link"].tap()
        app.buttons["tutorial-replay"].tap()
        XCTAssertTrue(app.buttons["tour-chapter-labelScan"].waitForExistence(timeout: 5))
        shot("chapters")
        app.buttons["tour-chapter-labelScan"].tap()

        waitText("先点「饮食」")
        app.tabBars.buttons["饮食"].tap()
        waitText("点＋，拍营养成分表")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()

        // 点「拍照」不开相机，直接出示例识别结果
        waitText("点这里拍照")
        app.buttons["相册"].tap()
        waitText("这几项识别有疑问")
        next()
        waitText("脂肪读成了 89 g")
        shot("misread-fat")
        next()
        waitText("能量没读到")
        next()
        waitText("保存时会问能否当食材")
        next()

        waitText("点这里存进食物库")
        shot("blocked-save-label")
        // 保存被拦下：点了还在这一步
        app.buttons["保存为我的成品"].tap()
        waitText("点这里存进食物库")
        next()

        waitText("点这里退出")
        tapTopmost("取消")
        waitText("存好的在＋→管理食材/成品")
        next()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")

        // 走完这一章打 ✓
        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.buttons["tour-chapter-labelScan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tour-chapter-labelScan"].images["已学"].exists
                      || app.buttons["tour-chapter-labelScan"].label.contains("已学"))
    }
}
