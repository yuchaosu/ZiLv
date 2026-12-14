import XCTest
@testable import ZiLv

final class SetHintTests: XCTestCase {
    func testAdoptHintFillsOnlyUnfilledFields() {
        var s = WorkoutSet()
        s.hint = SetHint(weight: 60, reps: 10)
        s.markFilled(.reps)          // 用户明确填了 0 次
        s.adoptHint()
        XCTAssertEqual(s.weight, 60)
        XCTAssertEqual(s.reps, 0)
    }

    func testLegacyNonZeroCountsAsFilled() {
        var s = WorkoutSet(weight: 50, reps: 8)
        s.hint = SetHint(weight: 60, reps: 10)
        XCTAssertTrue(s.isFilled(.weight))
        s.adoptHint()
        XCTAssertEqual(s.weight, 50)
        XCTAssertEqual(s.reps, 8)
    }

    @MainActor func testRoundTripThroughWatchDTO() {
        var s = WorkoutSet()
        s.hint = SetHint(weight: 40, reps: 12)
        s.markFilled(.weight)
        let back = WatchPayloadMapper.workoutSet(WatchPayloadMapper.dto(s))
        XCTAssertEqual(back.hint, s.hint)
        XCTAssertEqual(back.filled, s.filled)
    }

    func testOldPayloadDecodesWithoutHint() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":60,"reps":8,"seconds":0,"distanceKm":0,"done":false}"#
        let d = try JSONDecoder().decode(WatchSetDTO.self, from: Data(json.utf8))
        XCTAssertNil(d.hint); XCTAssertNil(d.filled)
        XCTAssertTrue(d.isFilled(.reps))
    }
}
