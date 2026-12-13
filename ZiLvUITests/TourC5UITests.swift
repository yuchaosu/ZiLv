import XCTest

/// 使用指南：体重与身体数据、经期、Apple 健康与通知、日历与统计、数据与设置、小组件与手表。
/// 每章在真实页面上走一遍；保存 / 同步 / 清理 / 恢复被拦下；走完不产生任何数据、不弹权限
final class TourC5UITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-resetData", "YES", "-seedDemo", "YES",
                               "-tourDataProbe", "YES", "-startTab", "0"] + extra
        app.launch()
    }

    private func launchChapter(_ id: String, tab: Int, _ extra: [String] = []) {
        launch(["-debugScreen", "tour", "-debugTourChapter", id, "-startTab", "\(tab)"] + extra)
    }

    private var counts: String {
        let probe = app.otherElements["tour-data-probe"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.label
    }

    /// 章节列表变长了：往下滑直到这一章出现（列表是按需创建的）
    private func scrollToChapter(_ id: String) -> XCUIElement {
        let b = app.buttons["tour-chapter-\(id)"]
        _ = app.buttons["tour-chapter-quickStart"].waitForExistence(timeout: 5) || b.waitForExistence(timeout: 1)
        for _ in 0..<8 where !(b.exists && b.isHittable) { app.swipeUp() }
        return b
    }

    private func waitText(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[s].waitForExistence(timeout: 8), "没出现：\(s)", file: file, line: line)
    }

    private func next() { app.buttons["tour-next"].tap() }

    private func tapTopmost(_ label: String) {
        let hittable = app.buttons.matching(identifier: label).allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertFalse(hittable.isEmpty, "找不到可点的「\(label)」")
        hittable.last?.tap()
    }

    /// 点引导拦下的亮洞（无障碍里是一个以气泡标题命名的按钮）
    private func tapHole(_ title: String) {
        let hole = app.buttons[title]
        XCTAssertTrue(hole.waitForExistence(timeout: 5), "找不到亮洞：\(title)")
        sleep(1)
        let f = hole.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func assertTourGone() {
        XCTAssertFalse(app.otherElements["tour-bubble"].waitForExistence(timeout: 2))
    }

    /// 没有弹出任何系统权限询问
    private func assertNoSystemAlert(file: StaticString = #filePath, line: UInt = #line) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "不应弹权限询问", file: file, line: line)
        XCTAssertFalse(app.alerts.firstMatch.exists, file: file, line: line)
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TOUR_SHOTS"] else { return }
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testBodyDataChapter() {
        launchChapter("bodyData", tab: 4)
        let before = counts
        waitText("点「记录体重」")
        app.staticTexts["记录体重"].firstMatch.tap()

        waitText("填体重，可以改时间")
        next()
        waitText("这里保存")
        shot("c5-body-save-blocked")
        next()
        waitText("点这里退出")
        tapTopmost("取消")

        waitText("紫线体重，橙线体脂")
        shot("c5-body-chart")
        next()
        waitText("点「体重 / 体脂数据」")
        app.buttons["体重 / 体脂数据"].firstMatch.tap()
        waitText("选看 30 天到全部")
        next()
        waitText("每次称重一行")
        next()
        waitText("点这里返回")
        back()

        waitText("点「围度与体态照片」")
        app.buttons["围度与体态照片"].firstMatch.tap()
        waitText("点＋记围度、选照片")
        shot("c5-body-measure-blocked")
        next()
        waitText("点这里返回")
        back()
        assertTourGone()
        assertNoSystemAlert()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testCycleChapter() {
        launchChapter("cycle", tab: 0, ["-demoFemale", "YES"])
        let before = counts
        waitText("点「经期」卡片")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '经期'")).firstMatch.tap()

        waitText("来了点「月经来了」")
        next()
        waitText("点日历里的一天")
        tapHole("点日历里的一天")
        waitText("选经量，再勾症状")
        next()
        waitText("这里保存")
        shot("c5-cycle-save-blocked")
        next()
        waitText("点这里退出")
        tapTopmost("取消")

        waitText("这里是预测")
        shot("c5-cycle-predict")
        next()
        waitText("青色是易孕期")
        next()
        waitText("提醒在「⋯」→设置")
        next()
        waitText("点这里返回")
        back()
        assertTourGone()
        assertNoSystemAlert()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testCycleChapterHiddenForMale() {
        launch(["-startTab", "4"])
        for _ in 0..<5 where !app.buttons["settings-link"].isHittable { app.swipeUp() }
        app.buttons["settings-link"].tap()
        app.buttons["tutorial-replay"].tap()
        XCTAssertTrue(scrollToChapter("bodyData").exists)
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.buttons["tour-chapter-cycle"].exists, "男性资料不显示经期一章")
    }

    func testHealthNotifyChapterFromList() {
        launch(["-startTab", "4"])
        let before = counts
        for _ in 0..<5 where !app.buttons["settings-link"].isHittable { app.swipeUp() }
        app.buttons["settings-link"].tap()
        app.buttons["tutorial-replay"].tap()
        let chapter = scrollToChapter("healthNotify")
        XCTAssertTrue(chapter.exists)
        chapter.tap()

        // 从章节列表开始：先返回设置
        waitText("先点这里返回")
        back()
        waitText("点「Apple 健康」")
        app.buttons["Apple 健康"].firstMatch.tap()
        waitText("打开就会自动同步")
        next()
        waitText("这里立即同步")
        shot("c5-health-sync-blocked")
        app.staticTexts["立即同步"].firstMatch.tap()
        waitText("这里立即同步")
        next()
        waitText("点这里返回")
        back()

        waitText("点「通知提醒」")
        app.buttons["通知提醒"].firstMatch.tap()
        waitText("先看系统通知权限")
        next()
        waitText("蛋白质不够时提醒")
        tapHole("蛋白质不够时提醒")
        waitText("组间休息到点提醒")
        shot("c5-notify-rest")
        next()
        waitText("户外偏离路线提醒")
        next()
        waitText("点这里返回")
        back()
        assertTourGone()
        assertNoSystemAlert()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testCalendarChapter() {
        launchChapter("calendarStats", tab: 1)
        let before = counts
        waitText("日、周、月、年切换")
        next()
        waitText("每天一个圆环")
        shot("c5-calendar-week")
        next()
        waitText("月视图看整个月")
        next()
        waitText("点一天看当天")
        tapHole("点一天看当天")
        waitText("当天吃了、练了多少")
        next()
        waitText("明天的训练建议")
        shot("c5-calendar-advice")
        next()
        waitText("明天的饮食建议")
        next()
        waitText("随时点这里切换")
        next()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testDataSettingsChapter() {
        launchChapter("dataSettings", tab: 4)
        let before = counts
        waitText("点「设置」")
        app.buttons["settings-link"].tap()

        waitText("点「单位与营养标准」")
        app.buttons["单位与营养标准"].firstMatch.tap()
        for t in ["体重、训练单位分开选", "按器械单独设单位", "某个动作单独设单位", "＋ / − 每次加减多少", "液体：毫升或盎司"] {
            waitText(t)
            if t == "按器械单独设单位" { shot("c5-units-equipment") }
            next()
        }
        waitText("点这里返回")
        back()

        waitText("点「存储管理」")
        app.buttons["存储管理"].firstMatch.tap()
        waitText("各类数据各占多少")
        next()
        waitText("地图缓存在这里清理")
        next()
        waitText("点这里返回")
        back()

        waitText("点「备份与导出」")
        app.buttons["备份与导出"].firstMatch.tap()
        waitText("这里生成备份")
        next()
        waitText("导出表格（CSV）")
        next()
        waitText("这里从备份恢复")
        shot("c5-backup-restore-blocked")
        app.buttons["从备份恢复…"].firstMatch.tap()
        waitText("这里从备份恢复")
        next()
        waitText("点这里返回")
        back()

        waitText("点「关于紫律」")
        app.staticTexts["关于紫律"].firstMatch.tap()
        waitText("这里是版本号")
        shot("c5-about-version")
        next()
        waitText("这里是版权信息")
        next()
        waitText("数据与图片的来源")
        next()
        waitText("点这里返回")
        back()
        waitText("使用指南在这里")
        next()
        assertTourGone()
        XCTAssertFalse(app.sheets.firstMatch.exists, "没有打开文件选择")
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testWidgetsWatchChapter() {
        launchChapter("widgetsWatch", tab: 0)
        waitText("训练时锁屏显示进度")
        shot("c5-widgets-lock")
        for _ in 0..<20 where app.buttons["tour-next"].waitForExistence(timeout: 2) {
            if app.staticTexts["点 Ⓐ 打开自动记组"].exists { shot("c5-watch-autoset") }
            next()
        }
        assertTourGone()
    }
}
