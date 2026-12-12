import XCTest
@testable import ZiLv

final class CoordinateInputTests: XCTestCase {
    private func check(_ s: String, _ lat: Double, _ lon: Double, swapped: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        guard let p = CoordinateInput.parse(s) else { return XCTFail("无法解析：\(s)", file: file, line: line) }
        XCTAssertEqual(p.lat, lat, accuracy: 1e-5, s, file: file, line: line)
        XCTAssertEqual(p.lon, lon, accuracy: 1e-5, s, file: file, line: line)
        XCTAssertEqual(p.swapped, swapped, s, file: file, line: line)
    }

    func testDecimalFormats() {
        check("39.9042, 116.4074", 39.9042, 116.4074)
        check("39.9042 116.4074", 39.9042, 116.4074)
        check("39.9042，116.4074", 39.9042, 116.4074)
        check("-33.8568,151.2153", -33.8568, 151.2153)
        check("40.7128, -74.0060", 40.7128, -74.0060)
    }

    func testLonFirstIsSwapped() {
        // 高德复制的"经度,纬度"
        check("116.397428,39.90923", 39.90923, 116.397428, swapped: true)
    }

    func testHemisphereLetters() {
        check("39.9042N 116.4074E", 39.9042, 116.4074)
        check("N39.9042 E116.4074", 39.9042, 116.4074)
        check("33.8568S 151.2153E", -33.8568, 151.2153)
        check("40.7128° N, 74.0060° W", 40.7128, -74.0060)
        check("北纬39.9042 东经116.4074", 39.9042, 116.4074)
    }

    func testDMSAndDM() {
        let lat = 39 + 54.0 / 60 + 15.0 / 3600, lon = 116 + 24.0 / 60 + 27.0 / 3600
        check("39°54'15\"N 116°24'27\"E", lat, lon)
        check("39°54′15″N, 116°24′27″E", lat, lon)
        check("北纬39度54分15秒 东经116度24分27秒", lat, lon)
        check("39 54 15 116 24 27", lat, lon)
        check("N39 54.25 E116 24.45", 39 + 54.25 / 60, 116 + 24.45 / 60)
        check("39°54.25', 116°24.45'", 39 + 54.25 / 60, 116 + 24.45 / 60)
    }

    func testInvalid() {
        XCTAssertNil(CoordinateInput.parse(""))
        XCTAssertNil(CoordinateInput.parse("abc"))
        XCTAssertNil(CoordinateInput.parse("39.9"))
        XCTAssertNil(CoordinateInput.parse("120, 200"))
        XCTAssertNil(CoordinateInput.parse("39°75'00\"N 116°24'27\"E"), "分不能 ≥ 60")
    }

    /// 天安门：WGS-84 (39.90874, 116.39748) ↔ GCJ-02 约 (39.91014, 116.40372)
    /// 多余的数字（编号、海拔、时间）必须拒绝，不能并进度分秒
    func testExtraNumbersRejected() {
        for s in ["2. N39.9042 E116.4074", "第3点 39.9042N 116.4074E", "N39.9042 E116.4074 海拔 50",
                  "39.9042, 116.4074 (海拔 50)", "N30.5 E120.2 15:30", "39.5 30 116 24", "39.9 116.4 50"] {
            XCTAssertNil(CoordinateInput.parse(s), s)
        }
    }

    /// 负号和 S/W 同时出现：拒绝，不能两次取反变成正值
    func testSignWithHemisphere() {
        XCTAssertNil(CoordinateInput.parse("-33.86S 151.2E"))
        XCTAssertNil(CoordinateInput.parse("40.7N -74W"))
        check("-0 30 0 -78 30 0", -0.5, -78.5)
        check("-0.5, -78.5", -0.5, -78.5)
    }

    /// 逗号当小数点：拒绝，不能当成度分
    func testDecimalCommaRejected() {
        XCTAssertNil(CoordinateInput.parse("39,9 116,4"))
        XCTAssertNil(CoordinateInput.parse("45,5 9,19"))
    }

    func testAmbiguousFlag() {
        XCTAssertEqual(CoordinateInput.parse("2.35, 48.85")?.ambiguous, true)
        XCTAssertEqual(CoordinateInput.parse("39.9042, 116.4074")?.ambiguous, false)
        XCTAssertEqual(CoordinateInput.parse("N2.35 E48.85")?.ambiguous, false)
    }

    func testDatumConversion() {
        let g = CoordinateInput.wgsToGCJ(39.90874, 116.39748)
        XCTAssertEqual(g.lat - 39.90874, 0.0014, accuracy: 0.0003)
        XCTAssertEqual(g.lon - 116.39748, 0.0062, accuracy: 0.0003)
        // GCJ → WGS 迭代后回到原点（< 0.5 米）
        let w = CoordinateInput.toWGS84(lat: g.lat, lon: g.lon, from: .gcj02)
        XCTAssertEqual(w.lat, 39.90874, accuracy: 5e-6)
        XCTAssertEqual(w.lon, 116.39748, accuracy: 5e-6)
        // 境外不加偏
        let ny = CoordinateInput.toWGS84(lat: 40.7128, lon: -74.006, from: .gcj02)
        XCTAssertEqual(ny.lat, 40.7128); XCTAssertEqual(ny.lon, -74.006)
        // BD-09：GCJ-02 再按百度公式加偏，转回来应回到 WGS-84 原点
        let xPi = Double.pi * 3000 / 180
        let z = (g.lon * g.lon + g.lat * g.lat).squareRoot() + 0.00002 * sin(g.lat * xPi)
        let theta = atan2(g.lat, g.lon) + 0.000003 * cos(g.lon * xPi)
        let b = CoordinateInput.toWGS84(lat: z * sin(theta) + 0.006, lon: z * cos(theta) + 0.0065, from: .bd09)
        XCTAssertEqual(b.lat, 39.90874, accuracy: 2e-5)
        XCTAssertEqual(b.lon, 116.39748, accuracy: 2e-5)
    }
}
