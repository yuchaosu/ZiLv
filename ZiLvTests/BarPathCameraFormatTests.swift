import XCTest
@testable import ZiLv

final class BarPathCameraFormatTests: XCTestCase {
    typealias C = BarPathCameraFormat.Candidate

    /// 典型 iPhone 后置广角格式列表（同分辨率会有多个像素格式 / 帧率档）
    private let iPhoneFormats: [C] = [
        C(width: 640, height: 480, maxFps: 30),
        C(width: 1280, height: 720, maxFps: 240),
        C(width: 1920, height: 1080, maxFps: 30),
        C(width: 1920, height: 1080, maxFps: 60),
        C(width: 1920, height: 1080, maxFps: 60),
        C(width: 1920, height: 1080, maxFps: 240),
        C(width: 3840, height: 2160, maxFps: 60),
        C(width: 4032, height: 3024, maxFps: 30),
    ]

    func testPicks1080p60WithLowestMaxFps() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: iPhoneFormats))
        XCTAssertEqual(choice.index, 3, "应选第一个最高 60 帧的 1080p 格式，而不是 240 帧的合并格式")
        XCTAssertEqual(choice.fps, 60)
        XCTAssertTrue(choice.meetsTarget)
        XCTAssertNil(choice.warning)
        XCTAssertEqual(choice.badge, "1080p · 60 帧")
    }

    func testAcceptsOnly120Or240FpsFormatAt60() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [
            C(width: 1920, height: 1080, maxFps: 30),
            C(width: 1920, height: 1080, maxFps: 240),
            C(width: 1920, height: 1080, maxFps: 120),
        ]))
        XCTAssertEqual(choice.index, 2)
        XCTAssertEqual(choice.fps, 60)
    }

    func testToleratesNtscRates() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [C(width: 1920, height: 1080, maxFps: 59.94)]))
        XCTAssertEqual(choice.fps, 60)
    }

    func testPortraitDimensionsCountAs1080p() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [C(width: 1080, height: 1920, maxFps: 60)]))
        XCTAssertTrue(choice.meetsTarget)
    }

    func testFallsBackTo1080p30() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [
            C(width: 1280, height: 720, maxFps: 60),
            C(width: 1920, height: 1080, maxFps: 30),
            C(width: 3840, height: 2160, maxFps: 30),
        ]))
        XCTAssertEqual(choice.index, 1, "1080p 30 帧优先于 720p 60 帧")
        XCTAssertEqual(choice.fps, 30)
        XCTAssertFalse(choice.meetsTarget)
        XCTAssertEqual(choice.warning, "这台设备只支持 30 帧，速度测量精度会稍低")
        XCTAssertEqual(choice.badge, "1080p · 30 帧")
    }

    func testFallbackCapsAt30EvenIf1080pSupports50() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [C(width: 1920, height: 1080, maxFps: 50)]))
        XCTAssertEqual(choice.fps, 30)
    }

    func testFallbackBelow30UsesMaxFps() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [C(width: 1920, height: 1080, maxFps: 24)]))
        XCTAssertEqual(choice.fps, 24)
    }

    func testNo1080pPicksLargestBelow() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [
            C(width: 640, height: 480, maxFps: 60),
            C(width: 1280, height: 720, maxFps: 30),
            C(width: 1280, height: 720, maxFps: 60),
            C(width: 3840, height: 2160, maxFps: 30),
        ]))
        XCTAssertEqual(choice.index, 2)
        XCTAssertEqual(choice.fps, 60)
        XCTAssertEqual(choice.warning, "这台设备不支持 1080p，已改用 720p")
    }

    func testNo1080pOrSmallerPicksSmallestAbove() throws {
        let choice = try XCTUnwrap(BarPathCameraFormat.select(from: [
            C(width: 4032, height: 3024, maxFps: 30),
            C(width: 3840, height: 2160, maxFps: 30),
        ]))
        XCTAssertEqual(choice.index, 1)
        XCTAssertEqual(choice.fps, 30)
    }

    func testEmptyOrUnusable() {
        XCTAssertNil(BarPathCameraFormat.select(from: []))
        XCTAssertNil(BarPathCameraFormat.select(from: [C(width: 1920, height: 1080, maxFps: 0)]))
    }
}
