import XCTest

/// 界面测试：自制菜谱添加食材（复现「加食材闪退」）
final class RecipeUITests: XCTestCase {
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-resetData", "YES", "-seedDemo", "YES", "-screenshotMode", "YES"] + extra
        app.launch()
        return app
    }

    private func addEgg(_ app: XCUIApplication) {
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS '添加食材'")).firstMatch
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable, "找不到「添加食材」")
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "食物选择器没有打开")
        search.tap()
        search.typeText("鸡蛋")
        let egg = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '鸡蛋'")).firstMatch
        XCTAssertTrue(egg.waitForExistence(timeout: 5))
        egg.tap()
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "添加食材后 App 闪退")
        // 回到菜谱编辑页（没有被关掉），鸡蛋出现在食材里
        let editor = app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS '新做一锅' OR identifier CONTAINS '新建菜谱'")).firstMatch
        XCTAssertTrue(editor.exists, "菜谱编辑页被关掉了")
        XCTAssertTrue(app.staticTexts["鸡蛋"].waitForExistence(timeout: 5), "食材里没有鸡蛋")
    }

    /// 已有菜谱「新做一锅」时添加食材
    func testAddIngredientToNewBatch() {
        let app = launch(["-debugScreen", "recipe"])
        XCTAssertTrue(app.navigationBars.element.waitForExistence(timeout: 15))
        addEgg(app)
    }

    /// 从饮食页新建菜谱并添加食材
    func testAddIngredientToNewRecipe() {
        let app = launch(["-startTab", "2"])
        let plus = app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1)
        XCTAssertTrue(plus.waitForExistence(timeout: 15))
        plus.tap()
        let menuItem = app.buttons.matching(NSPredicate(format: "label CONTAINS '菜谱'")).firstMatch
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5), "菜单里没有菜谱入口")
        menuItem.tap()
        let newRecipe = app.buttons.matching(NSPredicate(format: "label CONTAINS '新建菜谱'")).firstMatch
        if newRecipe.waitForExistence(timeout: 5) { newRecipe.tap() }
        addEgg(app)
    }
}
