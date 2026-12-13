import XCTest

/// 编辑成品 / 食材时条码栏已有数字，点扫码图标要能弹出扫描页；扫到同一个条码时给出提示
/// （模拟器没有实时扫码，用 DEBUG 的 -debugFakeScanner 假扫描页；数据在内存里，不写入）
final class BarcodeScanUITests: XCTestCase {
    private func launch(_ screen: String, code: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipHealthAuth", "YES", "-skipTutorial", "YES", "-debugScreen", screen, "-debugFakeScanner", code]
        app.launch()
        return app
    }

    /// 成品（条码栏已有 6901234567892）：先在条码栏里输入（键盘弹出），再点扫码图标
    func testProductFormScanWithExistingBarcode() {
        let app = launch("productform", code: "6901234567892")
        let field = app.textFields["条码（可选）"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "6901234567892")
        field.tap()
        let scan = app.buttons["form-scan-barcode"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scan.tap()
        let fake = app.buttons["模拟扫到 6901234567892"]
        XCTAssertTrue(fake.waitForExistence(timeout: 5), "扫描页没有弹出")
        fake.tap()
        let note = app.staticTexts["barcode-scan-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertTrue(note.label.contains("相同"))
        // 再点一次仍能弹出
        scan.tap()
        XCTAssertTrue(fake.waitForExistence(timeout: 5), "第二次没有弹出")
        app.buttons["取消"].firstMatch.tap()
    }

    /// 食材（条码栏在「其他来源」里）：扫到不同的条码 → 换上
    func testIngredientFormScanReplacesBarcode() {
        let app = launch("ingredientform", code: "4006381333931")
        XCTAssertTrue(app.navigationBars["编辑食材"].waitForExistence(timeout: 10))
        let field = app.textFields["条码（可选）"]
        for _ in 0..<8 where !(field.exists && field.isHittable) { app.swipeUp() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("12345678")
        let scan = app.buttons["form-scan-barcode"]
        scan.tap()
        let fake = app.buttons["模拟扫到 4006381333931"]
        XCTAssertTrue(fake.waitForExistence(timeout: 5), "扫描页没有弹出")
        fake.tap()
        XCTAssertTrue(app.staticTexts["barcode-scan-note"].waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "4006381333931")
    }
}
