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

        waitText("点「日历」")
        app.tabBars.buttons["日历"].tap()

        waitText("先点「我的」")
        app.tabBars.buttons["我的"].tap()
        waitText("点「设置」")
        app.buttons["settings-link"].tap()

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

        waitText("点一个食物")
        // 点亮着的那一行（食物库第一行；按拼音排序，不一定是米饭）
        app.buttons["food.first"].firstMatch.tap()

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
        waitText("脂肪读成了 89 克")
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
        waitText("存好的在＋→管理食物库")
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
        waitText("左右记录方式在⋯里选")
        tapHole("左右记录方式在⋯里选")
        waitText("这里换 kg / lb")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '变体：' AND label != '变体：标准'")).firstMatch.exists,
                      "示例换了变体")
        XCTAssertTrue(app.staticTexts["逐边：先做左侧，勾选后换边，再做右侧"].exists)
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
        waitText("点「训练工具」")
        app.buttons["training-tools"].firstMatch.tap()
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
        // 没有新建「我的动作」（返回后在训练工具页）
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
        waitText("点「训练工具」")
        app.buttons["training-tools"].firstMatch.tap()
        waitText("点「个人纪录」")
        app.buttons["个人纪录"].tap()
        waitText("最大重量和估算 1RM")
        shot("c2-stats-pr")
        next()
        waitText("1RM 曲线在动作详情")
        next()
        waitText("点这里返回")
        back()
        waitText("再点返回")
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

    // MARK: c1：扫条码、自制菜谱、管理食物库、快餐店

    private func startChapter(_ id: String) {
        launch(["-debugScreen", "tour", "-debugTourChapter", id, "-startTab", "2"])
    }

    /// 被引导拦下的亮洞（无障碍元素的名字就是气泡标题）
    private func tapHoleC1(_ title: String) {
        let hole = app.buttons[title]
        XCTAssertTrue(hole.waitForExistence(timeout: 8), "没有亮洞：\(title)")
        hole.tap()
    }

    private func tapPlus() {
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
    }

    /// 推入页面左上角的返回按钮（标题为 navTitle 的导航栏）
    private func tapBack(_ navTitle: String) {
        let bar = app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS %@", navTitle)).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "没有导航栏：\(navTitle)")
        bar.buttons.element(boundBy: 0).tap()
    }

    private func tapFirst(_ query: XCUIElementQuery, _ predicate: String) {
        let e = query.matching(NSPredicate(format: predicate)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 8), "找不到：\(predicate)")
        // 按坐标点（上面盖着引导浮层，元素本身不算「可点」，也不要让测试去滚动）
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func testBarcodeChapterSavesNothing() {
        startChapter("barcode")
        let before = counts
        waitText("点＋，选扫条码")
        tapPlus()
        waitText("条码对准这个取景框")
        // 亮洞在取景框上（屏幕上方三分之一处）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        waitText("这是查到的营养数据")
        shot("c1-barcode-result")
        next()
        waitText("点这里核对")
        app.buttons["核对并保存为我的食物"].tap()
        waitText("包装食品选「成品」")
        next()
        waitText("也能作为食材吗？")
        shot("c1-barcode-usable")
        next()
        waitText("这里保存")
        tapHoleC1("这里保存")
        waitText("这里保存")
        next()
        waitText("点这里退出")
        tapTopmost("取消")
        waitText("再点这里关闭")
        tapTopmost("取消")
        waitText("存好的在＋菜单里")
        next()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testRecipeChapterSavesNothing() {
        startChapter("recipe")
        let before = counts
        waitText("点＋，选自制菜谱")
        tapPlus()
        waitText("点「新建菜谱」")
        tapFirst(app.buttons, "label CONTAINS '新建菜谱'")
        waitText("点「添加食材」")
        // 亮洞（新建菜谱页的「添加食材」）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.347)).tap()
        waitText("点一个食材")
        app.buttons["food.first"].firstMatch.tap()
        waitText("填数量，点单位切换")
        next()
        waitText("做好后称整锅熟重")
        shot("c1-recipe-weight")
        next()
        waitText("这里保存菜谱")
        next()
        waitText("点这里返回")
        tapBack("新建菜谱")
        waitText("点这道示例菜")
        app.staticTexts["示例番茄炖牛肉"].firstMatch.tap()
        waitText("进度条：已吃和还剩")
        shot("c1-recipe-progress")
        next()
        waitText("填这顿吃了几克")
        next()
        waitText("剩下的一次吃完点这")
        next()
        waitText("这里记录这一顿")
        tapHoleC1("这里记录这一顿")
        waitText("这里记录这一顿")
        next()
        waitText("点这里返回")
        tapBack("示例番茄炖牛肉")
        waitText("点这里关闭")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
        // 示例菜谱没有进入自己的菜谱
        tapPlus()
        tapFirst(app.buttons, "label CONTAINS '自制菜谱'")
        XCTAssertTrue(app.navigationBars["自制菜谱"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["示例番茄炖牛肉"].exists, "示例菜谱不应保存")
    }

    func testMyFoodsChapterSavesNothing() {
        startChapter("myFoods")
        let before = counts
        waitText("点＋，管理食物库")
        tapPlus()
        waitText("食材｜成品在这切换")
        shot("c1-myfoods-kind")
        next()
        waitText("点开这条自定义食材")
        tapFirst(app.staticTexts, "label BEGINSWITH '示例鸡蛋'")
        waitText("它复制自内置食物")
        next()
        waitText("顶部切换食材/成品")
        next()
        waitText("一个食材可有多个单位")
        shot("c1-myfoods-units")
        next()
        waitText("这里保存")
        next()
        waitText("点这里退出")
        tapTopmost("取消")
        waitText("点这里返回")
        tapBack("管理食物库")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testRestaurantChapterSavesNothing() {
        startChapter("restaurant")
        let before = counts
        waitText("点＋，选快餐店")
        tapPlus()
        waitText("点一家快餐店")
        tapFirst(app.staticTexts, "label CONTAINS '个菜品'")
        waitText("点一个菜品")
        tapFirst(app.buttons, "label CONTAINS '千卡' AND label CONTAINS '蛋白'")
        waitText("按＋－选份数")
        shot("c1-restaurant-servings")
        next()
        waitText("这里记录")
        shot("c1-restaurant-record")
        next()
        waitText("点这里退出")
        tapTopmost("取消")
        waitText("点这里返回")
        app.navigationBars.matching(NSPredicate(format: "identifier != '饮食'")).firstMatch.buttons.element(boundBy: 0).tap()
        waitText("再点这里关闭")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }
    // MARK: c4

    /// 点引导拦下的亮洞（无障碍标签就是这一步的标题）
    private func tapHoleC4(_ title: String) {
        let hole = app.buttons[title]
        XCTAssertTrue(hole.waitForExistence(timeout: 8), "找不到亮洞：\(title)")
        // 亮洞在引导自己的浮层窗口里，XCTest 算不出点击位置：按它的位置点（等亮洞移动、滚动停下）
        sleep(1)
        let f = hole.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
    }

    private func navBackC4() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    func testAIChapterDemoOnly() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "ai", "-startTab", "4"])
        let before = counts
        waitText("点「设置」")
        app.buttons["settings-link"].tap()
        waitText("点「AI 设置」")
        app.buttons["AI 设置"].tap()

        waitText("选你用的服务商")
        app.buttons["DeepSeek"].tap()
        waitText("点这里填你自己的 Key")
        app.secureTextFields.firstMatch.tap()
        waitText("每家的 Key 分开存")
        app.secureTextFields.firstMatch.typeText("sk-demo")
        next()

        waitText("发送前先征得你同意")
        tapHoleC4("发送前先征得你同意")
        waitText("同意后才会发送")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '示例服务商'")).firstMatch.exists)
        shot("ai-consent-blocked")
        // 「同意」被拦下：点了还在这一步
        app.buttons["同意并继续"].tap()
        waitText("同意后才会发送")
        next()
        waitText("点「取消」关闭")
        tapTopmost("取消")

        waitText("填好后点这里保存")
        next()
        waitText("点这里返回")
        navBackC4()
        waitText("再返回「我的」")
        navBackC4()

        waitText("先点「饮食」")
        app.tabBars.buttons["饮食"].tap()
        tapHoleC4("＋里有「拍照识别」")
        tapHoleC4("拍照或从相册选")
        waitText("认错了就改菜名")
        XCTAssertTrue(app.textFields["示例番茄炒蛋盖饭"].exists || app.textFields.element(boundBy: 0).exists)
        next()
        waitText("份量逐项改")
        shot("ai-photo-amount")
        next()
        waitText("核对好点这里记录")
        next()
        waitText("点这里退出")
        tapTopmost("取消")

        waitText("先点「我的」")
        app.tabBars.buttons["我的"].tap()
        waitText("这里选用哪家分析")
        next()
        tapHoleC4("点「智能分析」")
        waitText("建议写进原有建议框")
        shot("ai-coach-box")
        next()
        waitText("长按反馈有用或不适用")
        next()
        waitText("点这里看详情")
        app.buttons["智能建议详情与教练记忆"].tap()
        waitText("每条建议都有依据")
        next()
        waitText("点「教练记忆」")
        shot("ai-coach-memory-link")
        let memory = app.staticTexts["教练记忆"].firstMatch
        for _ in 0..<3 where !memory.isHittable { app.swipeUp() }
        memory.tap()
        waitText("模型记下的长期规律")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '示例：'")).firstMatch.waitForExistence(timeout: 3))
        next()
        waitText("点这里返回")
        navBackC4()
        waitText("再点返回")
        navBackC4()
        waitText("点这里关闭示例")
        tapTopmost("关闭")

        waitText("先点「日历」")
        app.tabBars.buttons["日历"].tap()
        waitText("日历建议也能用 AI 优化")
        shot("ai-calendar-optimize")
        next()
        waitText("点「首页」结束")
        app.tabBars.buttons["首页"].tap()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
    }

    func testDietModeChapterChangesNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "dietMode", "-startTab", "4"])
        let before = counts
        waitText("点「饮食模式」")
        let link = app.buttons["dietmode-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        let modeBefore = link.label
        link.tap()
        waitText("16:8、5:2、低碳……")
        next()

        waitText("不知道选哪个？")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '帮我推荐' OR label CONTAINS '重新回答'")).firstMatch.tap()
        waitText("想减多少、用几周")
        shot("dietmode-quiz-fast")
        next()
        tapHoleC4("点「查看推荐」")
        waitText("最适合你的前三种")
        shot("dietmode-top3")
        next()
        waitText("点「关闭」")
        tapTopmost("关闭")

        waitText("液断要先看完整警示")
        shot("dietmode-vlcd-row")
        tapHoleC4("液断要先看完整警示")
        waitText("风险、禁忌要读完")
        next()
        waitText("确认后才会开启")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        waitText("点这里返回")
        navBackC4()

        tapHoleC4("每周减多少在「编辑」里")
        waitText("每周速度可以自己填")
        shot("dietmode-rate-warning")
        next()
        waitText("太快时保存要再确认")
        app.buttons["保存"].tap()
        waitText("太快时保存要再确认")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
        XCTAssertEqual(app.buttons["dietmode-link"].label, modeBefore, "饮食模式不应改变")
    }


    // MARK: groups
    func testExerciseGroupChapterChangesNothing() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "exerciseGroups", "-startTab", "3"])
        let before = counts
        let groupProbe = app.otherElements["group-data-probe"]
        XCTAssertTrue(groupProbe.waitForExistence(timeout: 10))
        let groupsBefore = groupProbe.label

        waitText("点「训练工具」")
        app.buttons["training-tools"].firstMatch.tap()
        waitText("点「动作组」")
        app.buttons["动作组"].firstMatch.tap()
        waitText("点＋新建动作组")
        app.navigationBars.buttons["新建动作组"].tap()

        waitText("点动作填组数、次数")
        shot("groups-new")
        next()
        waitText("这里继续加动作")
        next()
        waitText("这里保存")
        app.navigationBars.buttons["保存"].firstMatch.tap()   // 拦下：还在这一步
        waitText("这里保存")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")

        waitText("点开示例动作组")
        app.staticTexts["示例 · 推"].firstMatch.tap()
        waitText("保存时先选「覆盖」")
        next()
        waitText("或选「另存为」")
        shot("groups-saveas")
        next()
        waitText("这里保存")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")

        waitText("力量日里点这里")
        let addGroup = app.staticTexts.matching(NSPredicate(format: "label == %@", "添加动作组")).allElementsBoundByIndex
            .filter { $0.frame.minY > 0 && !$0.frame.isEmpty }
        XCTAssertFalse(addGroup.isEmpty, "找不到「添加动作组」")
        addGroup.last?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("groups-picker")
        waitText("选一个动作组")
        let rows = app.staticTexts.matching(NSPredicate(format: "label == %@", "示例 · 推")).allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertFalse(rows.isEmpty)
        rows.last?.tap()
        waitText("整组加在这里")
        shot("groups-block")
        next()
        waitText("左滑可「取消关联」")
        next()
        waitText("点「取消」退出")
        tapTopmost("取消")

        waitText("点这里返回")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")
        XCTAssertEqual(groupProbe.label, groupsBefore, "引导不应保存动作组或改计划")
    }
    // MARK: end groups

    // MARK: 进入新功能时的提示

    /// 第一次打开「拍营养成分表」：顶部提示 → 开始 → 从「点这里拍照」走到底，不产生数据；之后不再提示
    func testJustInTimePromptStartsChapterHere() {
        launch(["-tourPrompts", "YES", "-resetTutorial", "YES", "-startTab", "2"])
        let before = counts
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        app.buttons["成品（拍营养成分表）"].tap()

        XCTAssertTrue(app.buttons["tour-prompt-start"].waitForExistence(timeout: 8))
        waitText("第一次用这里？跟着走一遍")
        shot("jit-prompt")
        app.buttons["tour-prompt-start"].tap()

        waitText("点这里拍照")
        app.buttons["相册"].tap()
        waitText("这几项识别有疑问")
        next()
        waitText("脂肪读成了 89 克")
        next()
        waitText("能量没读到")
        next()
        waitText("保存时会问能否当食材")
        next()
        waitText("点这里存进食物库")
        next()
        waitText("点这里退出")
        tapTopmost("取消")
        waitText("存好的在＋→管理食物库")
        next()
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")

        // 再进来不再提示
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        app.buttons["成品（拍营养成分表）"].tap()
        XCTAssertFalse(app.buttons["tour-prompt-start"].waitForExistence(timeout: 3))
    }

    /// 「不再提示」：别的功能也不再提示；设置 → 使用指南 里的开关能再打开
    func testJustInTimeNeverPrompt() {
        launch(["-tourPrompts", "YES", "-resetTutorial", "YES", "-startTab", "2"])
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        app.buttons["搜索食物库"].tap()
        XCTAssertTrue(app.buttons["tour-prompt-never"].waitForExistence(timeout: 8))
        app.buttons["tour-prompt-never"].tap()
        XCTAssertFalse(app.buttons["tour-prompt-start"].exists)
        tapTopmost("取消")

        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        app.buttons["成品（拍营养成分表）"].tap()
        XCTAssertFalse(app.buttons["tour-prompt-start"].waitForExistence(timeout: 3), "不再提示对所有功能生效")
        tapTopmost("取消")

        app.tabBars.buttons["我的"].tap()
        for _ in 0..<5 where !app.buttons["settings-link"].isHittable { app.swipeUp() }
        app.buttons["settings-link"].tap()
        for _ in 0..<5 where !app.buttons["tutorial-replay"].isHittable { app.swipeUp() }
        app.buttons["tutorial-replay"].tap()
        let toggle = app.switches["tour-prompts-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        shot("chapters-toggle")
    }

    // MARK: c6

    /// 滚动计划：示例计划只在内存里；删除 / 设为使用中 / 保存 / 创建都被拦下，走完计划列表仍是空的
    func testRollingPlanChapter() {
        launch(["-debugScreen", "tour", "-debugTourChapter", "rollingPlan", "-startTab", "3"])
        let before = counts
        // 示例计划页每步都会重算排程，模拟器上可能要等几秒
        func wait(_ t: String, line: UInt = #line) {
            XCTAssertTrue(app.staticTexts[t].waitForExistence(timeout: 20), "没出现：\(t)", line: line)
        }
        func nx(_ line: UInt = #line) {
            let b = app.buttons["tour-next"]
            XCTAssertTrue(b.waitForExistence(timeout: 20), "没有「下一步」", line: line)
            if b.exists { b.tap() }
        }
        /// 刚关掉弹出页时辅助功能可能还当它挡着（不可点）：按位置点在文字上（亮洞只包住文字）
        func tapAt(_ label: String) {
            let e = app.buttons[label].firstMatch
            XCTAssertTrue(e.waitForExistence(timeout: 10), "找不到「\(label)」")
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: e.frame.minX + 40, dy: e.frame.midY)).tap()
        }
        /// 计划页的滚动请求等弹出页收起后才滚（约 0.6 秒）：等控件滚进屏幕、可点了再点
        func tapWhenHittable(_ q: XCUIElementQuery, _ name: String, line: UInt = #line) {
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                if let e = q.allElementsBoundByIndex.last(where: \.isHittable) { e.tap(); return }
                usleep(300_000)
            }
            XCTFail("找不到可点的「\(name)」", line: line)
        }
        func nextIfShown(_ s: String) { if app.staticTexts[s].waitForExistence(timeout: 3) { nx() } }

        wait("点「计划」")
        app.segmentedControls.buttons["计划"].tap()
        wait("点＋新建计划")
        app.buttons["新建计划"].firstMatch.tap()
        wait("先选一个模板")
        app.staticTexts["上下肢"].tap()
        nx()
        wait("这里创建计划")
        app.buttons["创建"].tap()
        wait("这里创建计划")
        nx()
        wait("点「取消」退出")
        tapTopmost("取消")

        wait("「使用中」的计划")
        shot("plans-active")
        nx()
        wait("左滑删除，右滑设为使用中")
        app.staticTexts["示例全身计划"].swipeRight()
        if app.buttons["设为使用中"].waitForExistence(timeout: 3) { app.buttons["设为使用中"].tap() }
        nx()
        wait("点开示例计划")
        app.staticTexts["示例滚动计划"].tap()

        wait("本周预览：每天练什么")
        nx()
        wait("循环按顺序往下练")
        nx()
        nextIfShown("✓ = 本轮已练")
        wait("右滑「从这天继续」")
        nx()
        wait("点「调整过去的日子」")
        tapWhenHittable(app.buttons.matching(identifier: "调整过去的日子"), "调整过去的日子")
        if app.staticTexts["点这里标成「休息」"].waitForExistence(timeout: 5) { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '周三 · '")).firstMatch.tap() }
        wait("看「调整后」的安排")
        shot("past-effect")
        nx()
        wait("这里保存")
        tapTopmost("保存")
        wait("这里保存")
        nx()
        wait("点「取消」退出")
        tapTopmost("取消")

        wait("点「调整进度」")
        tapAt("调整进度")
        wait("下一次练哪天")
        nx()
        nextIfShown("本周哪天休息过")
        wait("看「接上之后」")
        nx()
        wait("点「完成」保存")
        nx()
        wait("点「跳过」退出")
        tapTopmost("跳过")

        wait("附加项目：有氧等")
        nx()
        wait("出行点这里添加")
        // 保存被拦下：点了还在这一步
        tapAt("添加出行")
        wait("出行点这里添加")
        nx()
        wait("点「安排」")
        tapWhenHittable(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '安排：'")), "安排")
        wait("安排方式")
        nx()
        nextIfShown("每周休息几天")
        wait("减量周：练量约 60%")
        nx()
        wait("点这里返回")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        wait("点「首页」")
        app.tabBars.buttons["首页"].tap()
        wait("首页显示今日训练")
        nx()
        wait("今天休息：占本周预算")
        shot("today-rest")
        app.buttons["今天休息"].firstMatch.tap()
        wait("跳过：这天划掉不练")
        nx()
        wait("换成…：先练别的日子")
        nx()
        wait("只做有氧：循环顺延")
        nx()
        wait("这里也能调整过去")
        tapWhenHittable(app.buttons.matching(identifier: "调整过去的日子"), "调整过去的日子")
        wait("点「取消」退出")
        tapTopmost("取消")
        assertTourGone()
        XCTAssertEqual(counts, before, "引导不应产生任何数据")

        // 示例计划没有留下：计划列表里没有示例计划
        app.tabBars.buttons["训练"].tap()
        XCTAssertTrue(app.staticTexts["动作组"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["示例滚动计划"].exists)
        XCTAssertFalse(app.staticTexts["示例全身计划"].exists)
    }
}
