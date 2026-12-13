import XCTest
@testable import ZiLv

/// 使用指南「轨迹分析」「户外模式」两章的示例数据：结果页、路线页要显示的内容都算得出来，且不联网、不入库
final class TourDemoC3Tests: XCTestCase {
    func testBarPathSideDemoHasPathCOMAndMidfoot() {
        let r = TourDemo.barPathSide
        XCTAssertFalse(r.isFront)
        XCTAssertTrue(r.analysis.calibrated)
        XCTAssertEqual(r.analysis.reps.count, 5)
        XCTAssertEqual(r.body.pose.forwardSign, 1, "人朝画面右边")
        XCTAssertNotNil(r.body.midfootX, "有脚掌中部参考线")
        XCTAssertFalse(r.body.com.isEmpty, "有重心轨迹")
        XCTAssertFalse(FileManager.default.fileExists(atPath: r.videoURL.path), "示例没有视频")
        // 后几次杠铃往前飘
        let reps = r.analysis.reps
        XCTAssertGreaterThan(abs(reps.last!.horizontal.maxDeviation), abs(reps.first!.horizontal.maxDeviation))
    }

    func testBarPathFrontDemoHasBalance() {
        let r = TourDemo.barPathFront
        XCTAssertTrue(r.isFront)
        XCTAssertFalse(r.frontal.isEmpty)
        XCTAssertGreaterThan(r.analysis.reps.count, 0)
    }

    func testDemoRouteHasElevationAndIsNotStored() {
        let route = TourDemo.route()
        XCTAssertTrue(route.name.contains("示例"))
        XCTAssertNil(route.modelContext, "示例路线不入库")
        XCTAssertTrue(route.hasElevation, "带海拔，不用联网补")
        XCTAssertGreaterThan(route.totals.distance, 1000)
        XCTAssertGreaterThan(route.totals.ascent, 100)
        // 全部点都有海拔：ElevationService.fill 直接返回，不联网
        XCTAssertTrue(route.path.allSatisfy { $0.ele != nil })
    }

    func testDemoImportGuessesHiking() {
        let r = TourDemo.importedRoute
        XCTAssertTrue(r.name.contains("示例"))
        XCTAssertTrue(r.hasTimes)
        XCTAssertTrue(r.points.allSatisfy { $0.ele != nil })
        XCTAssertEqual(RouteActivityGuess.guess(for: r.points), "徒步登山")
    }
}
