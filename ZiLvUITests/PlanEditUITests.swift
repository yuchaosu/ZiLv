import XCTest

/// 界面测试：在训练计划中给某一天添加动作（验证动作库选择器的点按真正把动作加进去）
final class PlanEditUITests: XCTestCase {
    func testAddExerciseToPlanDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        // 进入本周第一天（周一）
        let monday = app.staticTexts["周一"].firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 15))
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

    /// 「自定义」新建的计划 7 天都是休息日：在休息日也能直接添加动作，添加后变成训练日
    func testAddExerciseToBlankCustomPlan() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-startTab", "3", "-training_segment", "1"]
        app.launch()

        let newPlan = app.buttons["新计划"]
        XCTAssertTrue(newPlan.waitForExistence(timeout: 15))
        newPlan.tap()
        app.buttons["自定义"].tap()

        let monday = app.staticTexts["周一"].firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.tap()

        let addOnRest = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加动作'")).firstMatch
        XCTAssertTrue(addOnRest.waitForExistence(timeout: 5), "休息日详情页没有「添加动作」")
        addOnRest.tap()

        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加动作'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "编辑页没有「添加动作」")
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "动作库没有打开")
        search.tap()
        search.typeText("深蹲")
        let squat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '深蹲'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.tap()

        XCTAssertTrue(app.staticTexts["动作（1）"].waitForExistence(timeout: 5), "添加后动作数不是 1")
    }
}
