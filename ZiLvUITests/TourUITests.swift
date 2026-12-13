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
    // MARK: c2 训练类章节

    /// 点被引导拦下的亮洞（浮层上与步骤同名的按钮给出位置）
    private func tapHole(_ title: String) {
        let hole = app.buttons[title]
        XCTAssertTrue(hole.waitForExistence(timeout: 5), "没有亮洞：\(title)")
        // 等亮洞移动的动画和滚动停下，再按坐标点（和手指一样经过浮层窗口的点击判断）；直接点无障碍元素不会触发
        sleep(1)
        let f = hole.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func nextIfShown(_ title: String) {
        if app.staticTexts[title].waitForExistence(timeout: 3) { next() }
    }

    func testWorkoutSessionChapterUsesDemoSession() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "workoutSession", "-startTab", "3"])
        let before = counts
        waitText("点「开始训练」")
        shot("c2-session-start")
        tapHole("点「开始训练」")

        waitText("点这里换变体")
        XCTAssertTrue(app.staticTexts["示例训练"].exists || app.textFields["示例训练"].exists)
        tapHole("点这里换变体")
        waitText("单侧动作在⋯里打开")
        tapHole("单侧动作在⋯里打开")
        waitText("这里换 kg / lb")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '变体：' AND label != '变体：标准'")).firstMatch.exists,
                      "示例换了变体")
        XCTAssertTrue(app.staticTexts["单侧：每组分别记录左、右"].exists)
        next()
        waitText("点「加一组」")
        tapHole("点「加一组」")
        waitText("每组填重量和次数")
        next()
        waitText("做完一组点这里打勾")
        tapHole("做完一组点这里打勾")
        waitText("自动开始组间休息")
        XCTAssertTrue(app.staticTexts["组间休息"].exists)
        shot("c2-session-rest")
        next()
        waitText("练完点「完成」")
        next()
        waitText("点「收起」退出")
        tapTopmost("收起")
        assertTourGone()
        XCTAssertEqual(counts, before, "示例训练不应保存")
    }

    func testQuickWorkoutChapterStartsNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "quickWorkout", "-startTab", "3"])
        let before = counts
        waitText("点「随时练」")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '随时练'")).firstMatch.tap()
        waitText("选一个动作")
        shot("c2-quick-pick")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '查看'")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: -3, dy: 0.5)).tap()
        nextIfShown("这里可以选变体")
        waitText("点＋／−改组数")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '3 组' OR value CONTAINS '3 组'"))
            .firstMatch.waitForExistence(timeout: 3), "步进器可以试")
        next()
        waitText("点这里开始")
        shot("c2-quick-start-blocked")
        next()
        waitText("点这里返回")
        back()
        waitText("点「取消」关闭")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testExerciseLibraryChapterSavesNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "exerciseLibrary", "-startTab", "3"])
        let before = counts
        waitText("打开「动作库」")
        app.buttons["动作库"].tap()
        waitText("按部位筛选")
        shot("c2-library-filter")
        app.buttons["胸"].tap()
        next()
        waitText("也能按器械筛选")
        next()
        waitText("也可以直接搜")
        next()
        waitText("点它看详情")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '划船'")).firstMatch.tap()
        nextIfShown("点胶囊切换变体")
        waitText("点「编辑」改这个动作")
        app.navigationBars.buttons["编辑"].tap()
        waitText("改完点这里保存")
        shot("c2-library-edit-blocked")
        tapTopmost("保存")
        waitText("改完点这里保存")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        waitText("点这里返回动作库")
        back()
        waitText("点＋新建动作")
        app.navigationBars.buttons["新建动作"].tap()
        waitText("填名称、部位、器械")
        next()
        waitText("这里保存")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        waitText("点这里返回")
        back()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
        // 没有新建「我的动作」
        app.buttons["动作库"].tap()
        XCTAssertFalse(app.staticTexts["我的动作"].waitForExistence(timeout: 2))
    }

    func testTrainingStatsChapterSavesNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "trainingStats", "-startTab", "3"])
        let before = counts
        waitText("训练记录按天列在这")
        shot("c2-stats-record")
        tapHole("训练记录按天列在这")
        waitText("每个动作做了哪些组")
        next()
        waitText("改完点「保存」")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        waitText("点这里看部位统计")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '本周训练量'")).firstMatch.tap()
        waitText("本周各部位的组数")
        shot("c2-stats-week")
        next()
        nextIfShown("近 8 周的趋势")
        waitText("点这里返回")
        back()
        waitText("点「个人纪录」")
        app.buttons["个人纪录"].tap()
        waitText("最大重量和估算 1RM")
        shot("c2-stats-pr")
        next()
        waitText("1RM 曲线在动作详情")
        next()
        waitText("点这里返回")
        back()
        waitText("补记有氧点＋")
        app.navigationBars.buttons["快速记录有氧/运动"].tap()
        waitText("选一个运动")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'MET'")).firstMatch.tap()
        waitText("点＋／−改时长")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
        next()
        waitText("这里保存")
        shot("c2-stats-cardio-blocked")
        next()
        waitText("点这里返回")
        back()
        waitText("点「取消」关闭")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }
}
