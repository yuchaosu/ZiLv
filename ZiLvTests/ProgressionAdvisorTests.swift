import XCTest
@testable import ZiLv

final class ProgressionAdvisorTests: XCTestCase {
    private func sets(_ w: Double, _ reps: [Int], warmup: Bool = true) -> [WorkoutSet] {
        (warmup ? [WorkoutSet(kind: .warmup, weight: w / 2, reps: 10, done: true)] : [])
            + reps.map { WorkoutSet(weight: w, reps: $0, done: true) }
    }

    func testTwoForTwoAddsWeightByBodyRegion() throws {
        let h = [sets(60, [12, 12, 12]), sets(60, [12, 12, 13]), sets(60, [10, 9, 9])]
        let upper = try XCTUnwrap(ProgressionAdvisor.advise(history: h, goal: .gainMuscle, recordType: .weightReps, unit: .kg))
        XCTAssertEqual(upper.kind, .addWeight)
        XCTAssertEqual(upper.weight, 62.5, "上肢 +2.5%，至少一个步长")
        XCTAssertEqual(upper.reps, 8, "加重后次数从 8 次起")
        let lower = try XCTUnwrap(ProgressionAdvisor.advise(history: [sets(100, [12, 12]), sets(100, [12, 12])],
                                                            goal: .gainMuscle, recordType: .weightReps, lowerBody: true, unit: .kg))
        XCTAssertEqual(lower.weight, 105, "下肢 +5%")
        // 哑铃按动态步长：10 kg 以上 2.5 一档
        let db = try XCTUnwrap(ProgressionAdvisor.advise(history: [sets(20, [12, 12]), sets(20, [12, 12])],
                                                         goal: .gainMuscle, recordType: .weightReps, group: .dumbbell, unit: .kg))
        XCTAssertEqual(db.weight, 22.5)
        // 轻哑铃 1 kg 一档
        let light = try XCTUnwrap(ProgressionAdvisor.advise(history: [sets(6, [12, 12]), sets(6, [12, 12])],
                                                            goal: .gainMuscle, recordType: .weightReps, group: .dumbbell, unit: .kg))
        XCTAssertEqual(light.weight, 7)
    }

    func testOnlyOneFullSessionIsNotEnough() {
        XCTAssertNil(ProgressionAdvisor.advise(history: [sets(60, [12, 12, 12]), sets(60, [11, 10, 10])],
                                               goal: .gainMuscle, recordType: .weightReps, unit: .kg))
        XCTAssertNil(ProgressionAdvisor.advise(history: [sets(60, [12, 12])], goal: .gainMuscle, recordType: .weightReps, unit: .kg))
    }

    func testStagnationByGoal() throws {
        let stuck3 = [sets(60, [8, 8, 7]), sets(60, [8, 8, 7]), sets(60, [8, 8, 8])]
        let gain = try XCTUnwrap(ProgressionAdvisor.advise(history: stuck3, goal: .gainMuscle, recordType: .weightReps, unit: .kg))
        XCTAssertEqual(gain.kind, .addReps)
        XCTAssertEqual(gain.reps, 8, "先加次数：最少那组 +1")
        let stuck4 = stuck3 + [sets(60, [8, 8, 8])]
        XCTAssertEqual(ProgressionAdvisor.advise(history: stuck4, goal: .gainMuscle, recordType: .weightReps, unit: .kg)?.kind, .addSet)
        XCTAssertEqual(ProgressionAdvisor.advise(history: stuck4, goal: .loseFat, recordType: .weightReps, unit: .kg)?.kind, .keep,
                       "减脂期保持就是成功，不建议加组")
        XCTAssertNil(ProgressionAdvisor.advise(history: stuck4, goal: .keepFit, recordType: .weightReps, unit: .kg), "维持期不打扰")
        // 已经 5 组：增肌不再建议加组
        let five = Array(repeating: sets(60, [8, 8, 8, 8, 8]), count: 4)
        XCTAssertEqual(ProgressionAdvisor.advise(history: five, goal: .gainMuscle, recordType: .weightReps, unit: .kg)?.kind, .addReps)
    }

    func testDeloadAfterThreeDeclines() throws {
        let h = [sets(55, [8, 7]), sets(57.5, [8, 8]), sets(60, [9, 8])]
        let a = try XCTUnwrap(ProgressionAdvisor.advise(history: h, goal: .loseFat, recordType: .weightReps, unit: .kg))
        XCTAssertEqual(a.kind, .deload)
        XCTAssertEqual(a.weight, 50, "约 90%，按步长取整")
        XCTAssertTrue(a.reason.contains("减脂期"))
    }

    func testPoundsRoundToPlates() throws {
        // 60 kg ≈ 132.3 lb，加重后按 5 磅取整
        let a = try XCTUnwrap(ProgressionAdvisor.advise(history: [sets(60, [12, 12]), sets(60, [12, 12])],
                                                        goal: .gainMuscle, recordType: .weightReps, unit: .lb))
        let lb = WeightUnit.lb.fromKg(a.weight ?? 0)
        XCTAssertEqual(lb.truncatingRemainder(dividingBy: 5), 0, accuracy: 0.01)
        XCTAssertGreaterThan(lb, 132.3)
    }

    func testBodyweightAndApply() throws {
        let bw = [sets(0, [20, 20, 20], warmup: false), sets(0, [20, 21, 20], warmup: false)]
        XCTAssertEqual(ProgressionAdvisor.advise(history: bw, goal: .gainMuscle, recordType: .reps, unit: .kg)?.kind, .addSet)
        // 采用：只改没做的正式组，加组复制正式组
        var s = [WorkoutSet(kind: .warmup, weight: 30, reps: 10), WorkoutSet(weight: 60, reps: 12, done: true),
                 WorkoutSet(weight: 60, reps: 12), WorkoutSet(kind: .drop, weight: 40, reps: 12)]
        ProgressionAdvisor.apply(ProgressionAdvice(kind: .addWeight, title: "", reason: "", weight: 62.5, reps: 8, extraSets: 1), to: &s)
        XCTAssertEqual(s.map(\.weight), [30, 60, 62.5, 40, 62.5])
        XCTAssertEqual(s[2].reps, 8)
        XCTAssertEqual(s[1].weight, 60, "做过的组不改")
        XCTAssertEqual(s[4].kind, .working)
    }
}
