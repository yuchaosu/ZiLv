import XCTest

/// 训练结束后「本次和计划不同，要更新计划吗？」：按计划开始 → 改一组次数、少做一个动作 → 结束 →
/// 弹窗两项（默认全选）→ 取消一项 → 更新 → 计划只改了勾选的那一项
final class PlanDiffUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCableWeightAndCancelFinish() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES",
                               "-seedDemo", "YES", "-skipNotifyAuth", "YES", "-debugScreen", "sidemode-side"]
        app.launch()
        let kg = app.buttons["重量单位：kg"]
        let lb = app.buttons["重量单位：lb"]
        if kg.waitForExistence(timeout: 5) {
            kg.tap()
            app.buttons["磅（lb）"].tap()
        }
        XCTAssertTrue(lb.waitForExistence(timeout: 8), app.debugDescription)
        let weight = app.textFields["set.weight.left"].firstMatch
        weight.tap()
        let original = weight.value as? String ?? ""
        weight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count))
        weight.typeText("1")
        XCTAssertEqual(weight.value as? String, "1")
        weight.typeText("0")
        app.toolbars.buttons["完成"].firstMatch.tap()
        XCTAssertEqual(weight.value as? String, "10")
        let finish = app.navigationBars["训练中"].buttons["完成"]
        finish.tap()
        app.alerts.buttons["继续训练"].tap()
        XCTAssertTrue(finish.exists)
        XCTAssertEqual(weight.value as? String, "10")
        XCTAssertTrue(lb.exists)
    }

    func testUpdatePlanWithOnlySelectedDiff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-skipNotifyAuth", "YES",
                               "-debugScreen", "plandiff"]
        app.launch()

        // 首页「今日训练」：卧推 2 × 60kg×10、杠铃划船 1 × 50kg×10，点开直接开始训练
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '今日训练、推拉'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 20), "首页没有今天的计划")
        today.tap()

        // 卧推第 1 组照计划（不填，按灰色参考值）
        let done = app.buttons.matching(identifier: "set.done")
        XCTAssertTrue(done.firstMatch.waitForExistence(timeout: 10), "训练页没有打开")
        XCTAssertEqual(done.count, 3)
        done.element(boundBy: 0).tap()
        // 第 2 组只做了 8 次
        let reps = app.textFields.matching(identifier: "set.int").element(boundBy: 1)
        reps.tap()
        reps.typeText("8")
        app.toolbars.buttons["完成"].firstMatch.tap()
        done.element(boundBy: 1).tap()
        // 划船没做：结束训练
        app.navigationBars["训练中"].buttons["完成"].tap()

        app.alerts.buttons["结束训练"].tap()

        // 弹窗：两项，默认全选
        // 结束要等「健康」等查询（模拟器上较慢）
        let update = app.buttons["plan-diff-update"]
        _ = update.waitForExistence(timeout: 120)
        XCTAssertTrue(update.exists, "结束后没有问要不要更新计划")
        XCTAssertEqual(update.label, "更新计划（2 项）")
        let rows = app.buttons.matching(identifier: "plan-diff-row")
        XCTAssertEqual(rows.count, 2)
        let repsRow = rows.matching(NSPredicate(format: "label CONTAINS '第 2 组'")).firstMatch
        let rowRow = rows.matching(NSPredicate(format: "label CONTAINS '杠铃划船'")).firstMatch
        XCTAssertTrue(repsRow.exists)
        XCTAssertTrue(rowRow.exists)
        // 取消「划船没做」这一项
        XCTAssertEqual(rowRow.value as? String, "已勾选")
        rowRow.tap()
        XCTAssertEqual(rowRow.value as? String, "未勾选")
        XCTAssertEqual(repsRow.value as? String, "已勾选")
        XCTAssertEqual(update.label, "更新计划（1 项）")
        update.tap()

        // 汇总 → 完成，打开计划这一天：卧推第 2 组改成 8 次，划船还在
        let close = app.buttons["finish-summary-done"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        // 从首页开始的训练结束后回到首页：再打开今天的计划看
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        let bench = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '60kg×10 · 60kg×8'")).firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 10), "计划里卧推第 2 组没有更新")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 × 50kg×10'")).firstMatch.exists,
                      "没勾选的「划船没做」不该改计划")
    }
}
