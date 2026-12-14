import XCTest

/// 使用指南：轨迹分析、户外模式两章。示例结果 / 示例路线只显示不保存，开始、保存、下载被拦下
final class TourUITestsC3: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ chapter: String) {
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-resetData", "YES", "-seedDemo", "YES",
                               "-tourDataProbe", "YES", "-startTab", "0",
                               "-debugScreen", "tour", "-debugTourChapter", chapter]
        app.launch()
    }

    private var counts: String {
        let probe = app.otherElements["tour-data-probe"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.label
    }

    private func waitText(_ s: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[s].waitForExistence(timeout: timeout), "没出现：\(s)", file: file, line: line)
    }

    private func next() { app.buttons["tour-next"].tap() }

    private func tapTopmost(_ label: String) {
        let hittable = app.buttons.matching(identifier: label).allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertFalse(hittable.isEmpty, "找不到可点的「\(label)」")
        hittable.last?.tap()
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func assertTourGone() {
        XCTAssertFalse(app.otherElements["tour-bubble"].waitForExistence(timeout: 2))
    }

    /// `TOUR_SHOTS=<目录>`（运行时用 TEST_RUNNER_TOUR_SHOTS）时存截图
    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TOUR_SHOTS"] else { return }
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testBarPathChapterSavesNothing() {
        launch("barPath")
        let before = counts
        waitText("先点「训练」")
        app.tabBars.buttons["训练"].tap()
        waitText("点「训练工具」")
        app.buttons["training-tools"].firstMatch.tap()
        waitText("点「轨迹分析」")
        app.buttons["轨迹分析"].firstMatch.tap()

        waitText("点＋，新建一次分析")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        waitText("先选器械")
        next()
        waitText("再选拍摄角度")
        next()
        waitText("点这里拍摄或选视频")
        app.buttons["相册"].tap()   // 引导拦下：打开录像界面的示意，不打开相册 / 相机

        waitText("录像时看水平仪")
        shot("barpath-level")
        next()
        waitText("这里开始录制")
        next()
        waitText("点这里关闭")
        tapTopmost("关闭")

        waitText("拍完要标定尺寸")
        next()
        waitText("点「取消」关闭")
        tapTopmost("取消")

        waitText("来看一个示例结果")
        next()
        // 示例结果第一次画图表、无障碍树较大，等久一点
        waitText("先看总结", timeout: 30)
        shot("barpath-summary")
        next()
        waitText("这是杠铃轨迹")
        next()
        waitText("水平位移曲线")
        next()
        waitText("换成正面拍的示例")
        next()
        waitText("这里看左右平衡")
        shot("barpath-balance")
        next()
        waitText("位置不准可手动调")
        next()
        waitText("这里保存")
        // 保存被拦下：点了还在这一步
        tapTopmost("保存")
        waitText("这里保存")
        next()
        waitText("点这里返回")
        back()
        waitText("再点返回")
        back()
        assertTourGone()

        XCTAssertEqual(counts, before, "引导不应产生任何数据")
        // 没有留下轨迹分析记录
        app.buttons["轨迹分析"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["还没有轨迹分析"].waitForExistence(timeout: 5))
    }

    func testOutdoorChapterSavesNothing() {
        launch("outdoor")
        let before = counts
        waitText("先点「训练」")
        app.tabBars.buttons["训练"].tap()
        waitText("点「训练工具」")
        app.buttons["training-tools"].firstMatch.tap()
        waitText("点「户外」")
        app.buttons["户外（地图 · 路线 · 海拔 · 天气）"].firstMatch.tap()
        let routes = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '我的路线'")).firstMatch
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        let routesBefore = routes.label

        waitText("先看一条示例路线")
        next()
        waitText("这是路线地图")
        shot("outdoor-map")
        next()
        waitText("选走法")
        next()
        waitText("选运动类型")
        next()
        waitText("距离、爬升、预计用时")
        next()
        waitText("海拔剖面")
        next()
        waitText("这里看沿途天气")
        shot("outdoor-weather")
        next()
        waitText("可下载离线地图")
        next()
        waitText("这里开始户外记录")
        app.buttons["开始徒步登山"].tap()   // 被拦下
        waitText("这里开始户外记录")
        next()
        waitText("点这里返回")
        back()

        waitText("导入别的 App 的路线")
        app.buttons["导入路线文件（GPX / KML / KMZ / TCX / GeoJSON）"].tap()
        waitText("核对运动和走法")
        shot("outdoor-import")
        next()
        waitText("这里保存路线")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        waitText("也可以自己规划")
        next()
        waitText("点这里返回")
        XCTAssertEqual(routes.label, routesBefore, "示例路线不应保存")
        back()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }
}
