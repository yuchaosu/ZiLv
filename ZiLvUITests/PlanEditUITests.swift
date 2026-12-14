import XCTest

/// 界面测试：在训练计划中给某一天添加动作（验证动作库选择器的点按真正把动作加进去）
final class PlanEditUITests: XCTestCase {
    func testAddExerciseToPlanDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        // 计划列表 → 使用中的计划 → 本周第一天（周一）
        let active = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "使用中")).firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        active.tap()
        let monday = app.staticTexts["周一"].firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.tap()

        // 编辑
        let edit = app.navigationBars.buttons["编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()

        // 记下当前动作数：分区标题「动作（N）」
        let header = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '动作（'")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        let before = Int(header.label.filter(\.isNumber)) ?? -1

        // 添加动作 → 在动作库里点「深蹲」
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加动作'")).firstMatch
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable, "找不到「添加动作」按钮")
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "动作库没有打开")
        search.tap()
        search.typeText("深蹲")
        let squat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '深蹲'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5), "动作库里找不到「深蹲」")
        squat.tap()

        // 回到编辑页，动作数 +1，并且列表里出现深蹲
        for _ in 0..<6 { app.swipeDown() }
        let after = app.staticTexts["动作（\(before + 1)）"]
        XCTAssertTrue(after.waitForExistence(timeout: 5), "添加后动作数没有变成 \(before + 1)")
        for _ in 0..<6 where !app.staticTexts["深蹲"].exists { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["深蹲"].exists, "列表里没有出现深蹲")
    }

    /// 「新建计划 → 自定义」：打开编辑页 → 创建 → 接入现在的进度（跳过）→ 进入新计划页，能给训练日加动作；列表里它是使用中
    func testCreateCustomPlanFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        let newPlan = app.buttons["新建计划"]
        XCTAssertTrue(newPlan.waitForExistence(timeout: 15))
        let before = app.buttons.matching(NSPredicate(format: "label CONTAINS ' 创建'")).count
        newPlan.tap()
        app.buttons["自定义"].tap()

        XCTAssertTrue(app.navigationBars["自定义计划"].waitForExistence(timeout: 5), "没有打开自定义计划编辑页")
        app.buttons["创建"].tap()

        XCTAssertTrue(app.navigationBars["接入现在的进度"].waitForExistence(timeout: 5), "创建后没有「接入现在的进度」")
        app.buttons["跳过"].tap()

        XCTAssertTrue(app.navigationBars["我的训练计划"].waitForExistence(timeout: 5), "没有进入新计划页")
        let day = app.staticTexts["训练日 A"].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加动作'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "训练日详情页没有「添加动作」")
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "动作库没有打开")
        search.tap()
        search.typeText("深蹲")
        let squat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '深蹲'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.tap()
        XCTAssertTrue(app.staticTexts["深蹲"].waitForExistence(timeout: 5), "动作没有加进训练日")

        // 回到列表：多了一个计划，只有一个使用中
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '我的训练计划'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS ' 创建'")).count, before + 1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS '使用中'")).count, 1)
    }

    /// 自定义编辑页点「取消」：不留下空计划
    func testCancelCustomPlanLeavesNothing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        let newPlan = app.buttons["新建计划"]
        XCTAssertTrue(newPlan.waitForExistence(timeout: 15))
        let before = app.buttons.matching(NSPredicate(format: "label CONTAINS ' 创建'")).count
        XCTAssertGreaterThan(before, 0)
        newPlan.tap()
        app.buttons["自定义"].tap()
        XCTAssertTrue(app.navigationBars["自定义计划"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertTrue(newPlan.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS ' 创建'")).count, before)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '我的训练计划'")).firstMatch.exists)
    }

    /// 逐组编辑：加一组（复制上一组）、改一组的重量和次数，返回列表后显示逐组文字
    func testEditSetsPerRow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        let active = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "使用中")).firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        active.tap()
        let monday = app.staticTexts["周一"].firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.tap()
        let edit = app.navigationBars.buttons["编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()

        // 加一个深蹲（加在最后），打开它
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加动作'")).firstMatch
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("深蹲")
        let squat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '深蹲'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.tap()
        sleep(1)
        for _ in 0..<6 { app.swipeUp() }
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '深蹲'")).allElementsBoundByIndex
        let row = try XCTUnwrap(rows.last(where: \.isHittable), "列表里没有新加的深蹲")
        row.tap()

        // 默认 3 组；加一组（复制上一组）→ 4 组
        XCTAssertTrue(app.staticTexts["每组（3 组）"].waitForExistence(timeout: 5), "没有逐组编辑")
        app.buttons["planSets.add"].tap()
        XCTAssertTrue(app.staticTexts["每组（4 组）"].waitForExistence(timeout: 3))
        // 第 1 组改成 60 × 8（已有数值时获得焦点全选，直接输入即覆盖）
        let w = app.textFields["planSets.weight.0"]
        XCTAssertTrue(w.waitForExistence(timeout: 3))
        w.tap(); sleep(1); w.typeText("60")
        let r = app.textFields["planSets.reps.0"]
        r.tap(); sleep(1); r.typeText("8")
        XCTAssertEqual(r.value as? String, "8", "获得焦点没有全选")
        app.buttons["完成"].firstMatch.tap()

        // 回到编辑页：逐组文字
        app.navigationBars.buttons.firstMatch.tap()
        let text = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '60kg×8 · '")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), "列表没有逐组显示")
    }
}
