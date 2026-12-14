import XCTest
@testable import ZiLv

final class TrainingSchemeTests: XCTestCase {
    private let r25: (Double) -> Double = { ($0 / 2.5).rounded() * 2.5 }

    func testSchemesGenerateExpectedShapes() {
        let up = TrainingScheme.pyramidUp.sets(baseWeight: 100, reps: 6, sets: 4, round: r25)
        XCTAssertEqual(up.map(\.weight), [80, 87.5, 92.5, 100], "逐组加重，最后一组最重")
        XCTAssertEqual(up.map(\.reps), [12, 10, 8, 6], "逐组减次数")
        let down = TrainingScheme.pyramidDown.sets(baseWeight: 100, reps: 6, sets: 3, round: r25)
        XCTAssertEqual(down.map(\.weight), [100, 90, 80])
        XCTAssertEqual(down.map(\.reps), [6, 8, 10])
        let drop = TrainingScheme.dropSet.sets(baseWeight: 100, reps: 8, sets: 3, round: r25)
        XCTAssertEqual(drop.map(\.kind), [.working, .working, .working, .drop, .drop])
        XCTAssertEqual(drop.suffix(2).map(\.weight), [80, 65])
        let rp = TrainingScheme.restPause.sets(baseWeight: 60, reps: 9, sets: 2, round: r25)
        XCTAssertEqual(rp.map(\.kind), [.working, .working, .failure, .failure])
        XCTAssertEqual(rp.last?.reps, 3)
        XCTAssertEqual(TrainingScheme.superset.sets(baseWeight: 50, reps: 10, sets: 3, round: r25).count, 3)
        XCTAssertEqual(TrainingScheme.pyramidUp.sets(baseWeight: 50, reps: 10, sets: 1, round: r25).first?.weight, 50)
    }

    func testPredictionFromHistory() {
        // 100 kg × 5 → Epley 1RM ≈ 116.7；预测 8 次、留余力：约 116.7 / 1.267 × 0.95 ≈ 87.5
        let e1 = TrainingScheme.e1RM([(100, 5), (90, 8)])
        XCTAssertEqual(e1, 116.67, accuracy: 0.01)
        XCTAssertEqual(r25(TrainingScheme.predictedWeight(e1RM: e1, reps: 8)), 87.5)
        XCTAssertEqual(TrainingScheme.predictedWeight(e1RM: 0, reps: 8), 0)
    }

    func testWatchInitialSetsUseSchemeAndPrediction() {
        let pe = WatchPlanExercise(name: "卧推", recordType: .weightReps, sets: 3, reps: 8, seconds: 0, restSeconds: 90, met: 5,
                                   isStrength: true, weightStep: 2.5, scheme: .pyramidDown, healthActivityRaw: 50, prescription: "")
        let prev = [WatchSetDTO(kind: .warmup, weight: 40, reps: 10, done: true), WatchSetDTO(weight: 100, reps: 5, done: true)]
        let sets = pe.initialSets(previous: prev)
        XCTAssertEqual(sets.map(\.hint?.weight), [87.5, 80, 70])
        XCTAssertEqual(sets.map(\.hint?.reps), [8, 10, 12])
        XCTAssertEqual(sets.map(\.weight), [0, 0, 0], "只作参考值")
        // 常规组：组数按计划，重量参考上次同一正式组
        var straight = pe; straight.scheme = nil
        XCTAssertEqual(straight.initialSets(previous: prev).map(\.hint?.weight), [100, 100, 100])
    }

    @MainActor
    func testSchemeSurvivesSyncAndOldDataDecodes() throws {
        var se = SessionExercise(exercise: ExerciseLibrary.named("卧推")!)
        se.scheme = .superset
        let w = PhoneSessionBridge.watchExercises([se])
        XCTAssertEqual(w.first?.scheme, .superset)
        XCTAssertEqual(PhoneSessionBridge.sessionExercises(w, existing: []).first?.scheme, .superset)
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"卧推","categoryRaw":"strength","met":5,"sets":3,"reps":"8-12","durationMinutes":10,"restSeconds":90,"tip":""}"#
        let pe = try JSONDecoder().decode(PlanExercise.self, from: Data(old.utf8))
        XCTAssertEqual(pe.scheme, .straight, "旧计划没有训练方式字段")
        var p2 = pe; p2.scheme = .dropSet
        XCTAssertTrue(p2.prescription.hasPrefix("力竭递减组"))
    }
}
