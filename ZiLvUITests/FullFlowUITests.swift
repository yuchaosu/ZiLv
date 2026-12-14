import XCTest

/// 全功能界面压力测试：各标签主要流程走一遍 + 随机乱点
final class FullFlowUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-screenshotMode", "YES"]
    }

    private func alive(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        if app.state != .runningForeground {
            XCTAssertNotEqual(app.state, .notRunning, "「\(step)」之后 App 闪退", file: file, line: line)
            app.activate()
        }
    }

    private func tab(_ name: String) { app.tabBars.buttons[name].tap(); alive("切换到\(name)") }

    @discardableResult
    private func tap(_ label: String, contains: Bool = true, scroll: Bool = true, timeout: Double = 3) -> Bool {
        let q = app.descendants(matching: .any).matching(NSPredicate(format: contains ? "label CONTAINS %@" : "label == %@", label))
        let e = q.matching(NSPredicate(format: "isEnabled == true")).firstMatch
        guard e.waitForExistence(timeout: timeout) else { return false }
        if scroll { for _ in 0..<6 where !e.isHittable { app.swipeUp() } }
        guard e.isHittable else { return false }
        e.tap(); alive("点 \(label)")
        return true
    }

    private func closeSheet() {
        for name in ["取消", "关闭", "完成", "返回"] where tap(name, contains: false, scroll: false, timeout: 1) { return }
        app.swipeDown(velocity: .fast)
    }

    private func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists, b.isHittable { b.tap() }
        alive("返回")
    }

    // MARK: - 首页 / 日历

    func testHomeAndCalendar() {
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["首页"].waitForExistence(timeout: 15))
        tap("计入运动"); tap("不计运动"); tap("计入运动")
        app.swipeUp(); app.swipeUp(); app.swipeDown(); app.swipeDown()
        tab("日历")
        for k in ["日", "周", "月", "年", "月"] {
            let seg = app.segmentedControls.buttons[k]
            if seg.exists { seg.tap(); alive("日历\(k)视图"); app.swipeUp(); app.swipeDown() }
        }
        // 前后翻页
        for _ in 0..<12 { if !tap("上一", scroll: false, timeout: 0.5) { app.swipeRight() } }
        for _ in 0..<12 { if !tap("下一", scroll: false, timeout: 0.5) { app.swipeLeft() } }
        alive("日历翻页")
    }

    // MARK: - 饮食

    func testDietFlows() {
        app.launch(); tab("饮食")
        // 搜索食物库
        XCTAssertTrue(tap("添加早餐") || tap("添加"), "找不到添加入口")
        if tap("搜索食物库") {
            let s = app.searchFields.firstMatch
            if s.waitForExistence(timeout: 3) { s.tap(); s.typeText("米饭") }
            tap("米饭"); alive("选米饭")
            tap("添加", contains: false) || tap("保存") || tap("记录")
            closeSheet()
        } else { closeSheet() }
        // 快餐店
        tap("添加午餐") || tap("添加")
        if tap("快餐店") {
            app.cells.element(boundBy: 0).tap(); alive("进入第一家快餐店")
            app.swipeUp(); app.cells.element(boundBy: 2).tap(); alive("选一个餐品")
            closeSheet(); closeSheet()
        } else { closeSheet() }
        // 手动输入
        tap("添加晚餐") || tap("添加")
        if tap("手动输入") {
            let f = app.textFields.firstMatch
            if f.waitForExistence(timeout: 2) { f.tap(); f.typeText("压力测试餐") }
            closeSheet()
        } else { closeSheet() }
        // 成品（拍营养成分表）—— 模拟器没有相机，确认不闪退
        tap("添加") ; if tap("成品") { sleep(1); closeSheet() } else { closeSheet() }
        app.swipeUp(); app.swipeDown()
        alive("饮食流程结束")
    }

    // MARK: - 训练

    func testTrainingFlows() {
        app.launch(); tab("训练")
        let rec = app.segmentedControls.buttons["记录"]
        if rec.waitForExistence(timeout: 5) { rec.tap() }
        // 开始训练 → 加动作 → 加组 → 完成
        if tap("开始训练") {
            tap("空白") ; alive("选择训练方式")
            if tap("添加动作") {
                let s = app.searchFields.firstMatch
                if s.waitForExistence(timeout: 3) { s.tap(); s.typeText("卧推") }
                tap("卧推"); alive("选卧推")
            }
            for _ in 0..<3 { tap("加一组", scroll: true, timeout: 1) }
            let fields = app.textFields.allElementsBoundByIndex.prefix(4)
            for f in fields where f.isHittable { f.tap(); f.typeText("9999") }
            tap("完成", contains: false, scroll: false); alive("完成训练")
            closeSheet()
        }
        // 快速记录有氧
        if tap("快速记录") { tap("跑步"); closeSheet(); closeSheet() }
        // 训练工具 → 动作库 → 详情 → 编辑 → 取消
        tap("训练工具")
        if tap("动作库") {
            app.cells.element(boundBy: 1).tap(); alive("动作详情")
            if tap("编辑", contains: false, scroll: false) { closeSheet() }
            back(); back()
        }
        if tap("部位训练统计") { app.swipeUp(); back() }
        // 计划
        tab("训练"); tab("训练")   // 再点一次标签回到顶层
        let plan = app.segmentedControls.buttons["计划"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5), "训练页没有「记录 | 计划」切换")
        plan.tap(); alive("切到计划")
        tap("使用中", scroll: false)
        if tap("周一") {
            if tap("编辑", contains: false, scroll: false) {
                for k in ["有氧日", "休息日", "力量日"] { tap(k, contains: false, scroll: false, timeout: 1) }
                closeSheet()
            }
            back()
        }
        back()
        if tap("新建计划") { tap("按目标"); sleep(1); closeSheet() }
        alive("训练流程结束")
    }

    // MARK: - 我的

    func testProfileFlows() {
        app.launch(); tab("我的")
        if tap("编辑", contains: false, scroll: false) {
            // 填入越界数字，确认不会闪退
            for f in app.textFields.allElementsBoundByIndex.prefix(4) where f.isHittable {
                f.tap(); f.typeText(XCUIKeyboardKey.delete.rawValue + "99999")
            }
            tap("完成", contains: false, scroll: false, timeout: 1)
            tap("取消", contains: false, scroll: false)
        }
        for item in ["记体重", "动作库"] {
            if tap(item) { sleep(1); closeSheet(); back() }
        }
        // 设置及其二级菜单
        if tap("设置", contains: false) {
            for item in ["通知提醒", "Apple 健康", "单位与营养标准", "日历圆环配色", "AI 设置", "存储管理", "备份与导出", "关于紫律"] {
                if tap(item) { sleep(1); closeSheet(); back() }
            }
            back()
        }
        app.swipeUp(); app.swipeUp(); app.swipeDown()
        alive("我的流程结束")
    }

    // MARK: - 乱点

    /// 在 5 个标签里随机点、滑 400 次，检查不闪退
    func testMonkey() {
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        var seed: UInt64 = 20261211
        func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let tabs = ["首页", "日历", "饮食", "训练", "我的"]
        var log: [String] = []
        let win = app.windows.firstMatch
        for i in 0..<400 {
            let r = rnd(100)
            var action: String
            if r < 8 {
                let t = tabs[rnd(tabs.count)]
                action = "标签 \(t)"
                if app.tabBars.buttons[t].isHittable { app.tabBars.buttons[t].tap() } else { closeSheet() }
            } else if r < 16 {
                action = "上滑"; win.swipeUp()
            } else if r < 20 {
                action = "下滑"; win.swipeDown()
            } else if r < 26 {
                action = "关闭/返回"; closeSheet()
            } else {
                let x = 0.05 + Double(rnd(90)) / 100, y = 0.08 + Double(rnd(80)) / 100
                action = String(format: "点 (%.2f, %.2f)", x, y)
                win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
            }
            log.append("\(i): \(action)")
            if app.state == .notRunning {
                XCTFail("第 \(i) 步闪退，最近操作：\n" + log.suffix(15).joined(separator: "\n"))
                return
            }
            if app.state != .runningForeground { app.activate() }  // 打开了外部链接等
            // 系统弹窗（相机、照片权限）直接关掉
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            for b in ["不允许", "Don’t Allow", "Don't Allow", "好", "OK"] where springboard.buttons[b].exists {
                springboard.buttons[b].tap(); break
            }
        }
        print("MONKEY 完成 400 步，未闪退")
    }
}
