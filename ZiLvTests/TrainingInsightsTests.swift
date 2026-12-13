import XCTest
@testable import ZiLv

final class TrainingInsightsTests: XCTestCase {
    override func tearDown() {
        for k in [DeloadPlanner.untilKey, DeloadPlanner.lastKey, DeloadPlanner.dismissedKey] { UserDefaults.standard.removeObject(forKey: k) }
    }

    private func session(_ date: Date, _ items: [(String, [WorkoutSet])]) -> WorkoutSession {
        let s = WorkoutSession(title: "t", exercises: items.map { SessionExercise(exercise: ExerciseLibrary.named($0.0)!, sets: $0.1) }, startedAt: date)
        s.endedAt = date.addingTimeInterval(3600)
        return s
    }
    private func done(_ w: Double, _ r: Int, _ k: SetKind = .working, rir: Int? = nil) -> WorkoutSet { WorkoutSet(kind: k, weight: w, reps: r, done: true, rir: rir) }

    func testWeeklyVolumeCountsWorkingSetsThisWeek() {
        let now = Date()
        let lastWeek = Calendar.current.date(byAdding: .day, value: -8, to: now)!
        let ss = [session(now, [("卧推", [done(40, 10, .warmup), done(60, 8), done(60, 8), done(60, 7)]), ("深蹲", [done(80, 5)])]),
                  session(lastWeek, [("卧推", [done(60, 8)])])]
        let sets = WeeklyVolume.sets(in: ss, weekContaining: now)
        XCTAssertEqual(sets[.chest], 3, "热身组不计、上周不计")
        XCTAssertEqual(sets[.legs], 1)
        XCTAssertEqual(WeeklyVolume.status(8, goal: .gainMuscle), .low)
        XCTAssertEqual(WeeklyVolume.status(15, goal: .gainMuscle), .good)
        XCTAssertEqual(WeeklyVolume.status(22, goal: .gainMuscle), .high)
        XCTAssertEqual(WeeklyVolume.status(5, goal: .keepFit), .good, "维持期少量即可")
        XCTAssertEqual(Set(WeeklyVolume.trainedParts(ss)), [.chest, .legs])
    }

    func testPersonalRecordsAndDetection() {
        let d1 = Date(timeIntervalSince1970: 1_800_000_000), d2 = d1.addingTimeInterval(86400 * 3)
        let ss = [session(d1, [("卧推", [done(60, 8), done(60, 8)])]), session(d2, [("卧推", [done(62.5, 5), done(55, 12)])])]
        let r = PersonalRecords.all(ss).first { $0.name == "卧推" }!
        XCTAssertEqual(r.maxWeight, 62.5)
        XCTAssertEqual(r.maxWeightDate, d2)
        XCTAssertEqual(r.best1RM, 55 * (1 + 12.0 / 30), accuracy: 0.01)
        XCTAssertEqual(r.bestVolume, 62.5 * 5 + 55 * 12, "第二次的容量更大")
        XCTAssertNotNil(PersonalRecords.isRecord(done(65, 3), previous: r, unit: .kg))
        XCTAssertNotNil(PersonalRecords.isRecord(done(60, 12), previous: r, unit: .kg), "1RM 新纪录")
        XCTAssertNil(PersonalRecords.isRecord(done(60, 8), previous: r, unit: .kg))
        XCTAssertNil(PersonalRecords.isRecord(done(80, 1, .warmup), previous: r, unit: .kg), "热身组不算")
        // 余力计入估算 1RM
        let withRIR = PersonalRecords.all([session(d1, [("卧推", [done(60, 8, rir: 2)])])]).first!
        XCTAssertEqual(withRIR.best1RM, 60 * (1 + 10.0 / 30), accuracy: 0.01)
    }

    func testDeloadSuggestionAfterSixWeeksAndApply() {
        // 同一周内重跑时，上次测试留下的"本周不用"会让建议为空：先清掉
        UserDefaults.standard.removeObject(forKey: DeloadPlanner.dismissedKey)
        UserDefaults.standard.removeObject(forKey: DeloadPlanner.lastKey)
        let cal = Calendar.mondayFirst
        let now = Date()
        let thisWeek = cal.interval(.week, containing: now).start
        var ss: [WorkoutSession] = []
        for w in 1...6 {
            let start = cal.date(byAdding: .weekOfYear, value: -w, to: thisWeek)!
            ss.append(session(start.addingTimeInterval(3600 * 20), [("卧推", [done(60, 8)])]))
            ss.append(session(start.addingTimeInterval(3600 * 70), [("深蹲", [done(80, 5)])]))
        }
        XCTAssertEqual(DeloadPlanner.consecutiveWeeks(ss, now: now), 6)
        XCTAssertNotNil(DeloadPlanner.suggestion(ss, goal: .gainMuscle, now: now))
        XCTAssertEqual(DeloadPlanner.consecutiveWeeks(Array(ss.prefix(8)), now: now), 4)
        DeloadPlanner.dismiss(now: now)
        XCTAssertNil(DeloadPlanner.suggestion(ss, goal: .gainMuscle, now: now), "本周点了不用")
        DeloadPlanner.start(now: now)
        XCTAssertTrue(DeloadPlanner.isActive)
        let reduced = DeloadPlanner.apply([WorkoutSet(kind: .warmup, weight: 40, reps: 10)] + Array(repeating: WorkoutSet(weight: 100, reps: 5), count: 5)
                                          + [WorkoutSet(kind: .drop, weight: 80, reps: 8)], group: .barbell, unit: .kg)
        XCTAssertEqual(reduced.filter { $0.kind == .working }.count, 3, "5 组 → 3 组")
        XCTAssertEqual(reduced.filter { $0.kind == .working }.first?.weight, 90)
        XCTAssertFalse(reduced.contains { $0.kind == .drop }, "减量周不做递减组")
        XCTAssertEqual(reduced.first?.weight, 40, "热身组不变")
        DeloadPlanner.cancel()
        XCTAssertFalse(DeloadPlanner.isActive)
    }
}
