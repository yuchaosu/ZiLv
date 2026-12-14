import XCTest
@testable import ZiLv

final class TimingUnitTests: XCTestCase {
    func testDurationConversions() {
        XCTAssertEqual(DurationUnit.minute.toSeconds(30), 1800)
        XCTAssertEqual(DurationUnit.hour.value(fromSeconds: 5400), 1.5)
        XCTAssertEqual(DurationUnit.second.text(45), "45秒")
        XCTAssertEqual(DurationUnit.minute.text(1800), "30分")
        XCTAssertEqual(DurationUnit.minute.text(1830), "30.5分")
        XCTAssertEqual(DurationUnit.hour.text(5400), "1.5时")
        XCTAssertEqual(DurationUnit.minute.text(45), "0.75分")
        XCTAssertEqual(DurationUnit.hour.text(45000), "12.5时")
        XCTAssertEqual(DurationUnit.hour.text(900), "0.25时")
    }

    func testDistanceConversions() {
        XCTAssertEqual(DistanceUnit.mile.toKm(1), 1.609344, accuracy: 1e-9)
        XCTAssertEqual(DistanceUnit.meter.value(fromKm: 2.5), 2500, accuracy: 1e-9)
        XCTAssertEqual(DistanceUnit.km.text(4), "4km")
        XCTAssertEqual(DistanceUnit.meter.text(0.75), "750米")
    }

    func testDefaultsAndRememberedUnits() {
        let name = "测试动作-\(UUID().uuidString)"
        XCTAssertEqual(TimingUnitPrefs.duration(for: name, cardio: true), .minute)
        XCTAssertEqual(TimingUnitPrefs.duration(for: name, cardio: false), .second)
        TimingUnitPrefs.setDuration(.hour, for: name)
        XCTAssertEqual(TimingUnitPrefs.duration(for: name, cardio: false), .hour)
        TimingUnitPrefs.setDistance(.meter, for: name)
        XCTAssertEqual(TimingUnitPrefs.distance(for: name), .meter)
    }

    func testCardioSessionExerciseDefaultsToMinutes() throws {
        let e = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("椭圆机")))
        XCTAssertEqual(e.recordType, .time)
        XCTAssertEqual(e.durationUnit, TimingUnitPrefs.duration(for: "椭圆机", cardio: true))
        var plank = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("平板支撑")))
        plank.durationUnitRaw = DurationUnit.second.rawValue
        XCTAssertEqual(plank.summary(WorkoutSet(seconds: 60)), "60秒")
        plank.durationUnitRaw = DurationUnit.minute.rawValue
        XCTAssertEqual(plank.summary(WorkoutSet(seconds: 90)), "1.5分")
    }

    @MainActor
    func testUnitsTravelToWatchAndBack() throws {
        var e = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("划船机")))
        e.durationUnitRaw = DurationUnit.hour.rawValue
        e.distanceUnitRaw = DistanceUnit.meter.rawValue
        let w = PhoneSessionBridge.watchExercises([e])[0]
        XCTAssertEqual(w.durationUnit, .hour)
        XCTAssertEqual(w.distanceUnit, .meter)
        XCTAssertEqual(w.resolvedDuration(plan: nil), .hour)
        let back = PhoneSessionBridge.sessionExercises([w], existing: [])[0]
        XCTAssertEqual(back.durationUnit, .hour)
        XCTAssertEqual(back.distanceUnit, .meter)
    }

    func testCountUpTimer() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var t = SetTimerState(mode: .countUp, target: 0)
        t.start(at: t0)
        XCTAssertEqual(t.elapsed(at: t0.addingTimeInterval(30)), 30)
        t.pause(at: t0.addingTimeInterval(30))
        XCTAssertEqual(t.elapsed(at: t0.addingTimeInterval(100)), 30)   // 暂停时不走
        t.start(at: t0.addingTimeInterval(100))
        XCTAssertEqual(t.recordedSeconds(at: t0.addingTimeInterval(115.4)), 45)
        XCTAssertFalse(t.finished(at: t0.addingTimeInterval(10_000)))
    }

    func testCountDownTimer() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var t = SetTimerState(mode: .countDown, target: 60)
        t.start(at: t0)
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(20)), 40)
        XCTAssertFalse(t.finished(at: t0.addingTimeInterval(59)))
        XCTAssertTrue(t.finished(at: t0.addingTimeInterval(60)))
        // 到点后用户还没点完成：超出的时间照样记（不丢数据），显示 +mm:ss
        XCTAssertEqual(t.recordedSeconds(at: t0.addingTimeInterval(75)), 75)
        XCTAssertEqual(t.overtime(at: t0.addingTimeInterval(75)), 15)
        XCTAssertEqual(t.display(at: t0.addingTimeInterval(75)), "+00:15")
        XCTAssertEqual(t.display(at: t0.addingTimeInterval(20)), "00:40")
        // 快到点提示加时
        XCTAssertTrue(t.nearEnd(at: t0.addingTimeInterval(10), warn: 60))
        XCTAssertFalse(t.nearEnd(at: t0.addingTimeInterval(60), warn: 60), "到点了就不是「快到」")
        XCTAssertFalse(t.nearEnd(at: t0.addingTimeInterval(10), warn: 0), "关掉提示")
        // 加时：+5 分钟后又在倒计时
        var x = t
        x.adjust(by: 300)
        XCTAssertFalse(x.finished(at: t0.addingTimeInterval(75)))
        XCTAssertEqual(x.remaining(at: t0.addingTimeInterval(75)), 285)
        x.adjust(by: -10_000)
        XCTAssertEqual(x.target, 1, "减时最少留 1 秒")
        // 提前结束：按实际
        XCTAssertEqual(t.recordedSeconds(at: t0.addingTimeInterval(42)), 42)
        XCTAssertEqual(SetTimerState.clock(3725), "1:02:05")
        XCTAssertEqual(SetTimerState.clock(65), "01:05")
    }
}
