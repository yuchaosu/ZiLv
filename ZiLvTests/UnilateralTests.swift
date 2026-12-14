import XCTest
import SwiftData
@testable import ZiLv

/// 单侧模式（左右分开记录）与动作库补充
@MainActor
final class UnilateralTests: XCTestCase {
    private func sided(_ w: Double, _ l: Int, _ r: Int, rightWeight: Double? = nil, done: Bool = true) -> WorkoutSet {
        WorkoutSet(weight: w, reps: l, done: done, rightWeight: rightWeight, rightReps: r)
    }

    // MARK: 模型 / 迁移

    func testOldWorkoutSetJSONDecodesAsBilateral() throws {
        // 旧版本存下的组（没有 right* 键）
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":60,"reps":8,"seconds":0,"distanceKm":0,"done":true}"#
        let s = try JSONDecoder().decode(WorkoutSet.self, from: Data(json.utf8))
        XCTAssertFalse(s.isUnilateral)
        XCTAssertNil(s.rightReps)
        XCTAssertEqual(s.volume, 480)
        XCTAssertEqual(s.summary(.weightReps, unit: .kg), "60kg×8")
    }

    func testOldSessionExerciseDecodesWithoutUnilateralFlag() throws {
        let old = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 60, reps: 8, done: true)])
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        dict.removeValue(forKey: "unilateralRaw")
        let decoded = try JSONDecoder().decode(SessionExercise.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(decoded.unilateralRaw)
        XCTAssertFalse(decoded.isUnilateral)
    }

    func testSessionPersistsSidedSets() {
        let ex = SessionExercise(exercise: ExerciseLibrary.named("保加利亚分腿蹲")!, sets: [sided(20, 10, 8)])
        let session = WorkoutSession(title: "腿", exercises: [ex])
        XCTAssertEqual(session.exercises.first?.sets.first?.rightReps, 8)
        XCTAssertEqual(session.exercises.first?.isUnilateral, true)
    }

    func testLibraryUnilateralDefaults() {
        for n in ["保加利亚分腿蹲", "哑铃划船", "绳索侧平举", "单臂绳索下压", "单边绳索侧拉", "单臂牧师凳弯举", "单腿臀桥", "侧平板支撑"] {
            // 「单臂绳索下压」现在是绳索下压的「单臂」变体：按变体判断单侧
            XCTAssertEqual(ExerciseLibrary.named(n)?.isUnilateral(variant: ExerciseLibrary.impliedVariant(n)), true, n)
        }
        for n in ["深蹲", "卧推", "高位下拉", "坐姿划船"] {
            XCTAssertEqual(ExerciseLibrary.named(n)?.isUnilateral, false, n)
        }
        XCTAssertTrue(SessionExercise(exercise: ExerciseLibrary.named("哑铃保加利亚蹲")!).isUnilateral)
        XCTAssertFalse(SessionExercise(exercise: ExerciseLibrary.named("深蹲")!).isUnilateral)
    }

    func testTurningUnilateralOffClearsRightSide() {
        var e = SessionExercise(exercise: ExerciseLibrary.named("哑铃划船")!, sets: [sided(20, 10, 9)])
        e.isUnilateral = false
        XCTAssertFalse(e.sets[0].isUnilateral)
        XCTAssertEqual(e.volume, 200)
    }

    func testRightSideDefaultsToLeftUntilEdited() {
        var s = WorkoutSet(weight: 20, reps: 10)
        XCTAssertEqual(s.reps(.right), 10)
        XCTAssertEqual(s.weight(.right), 20)
        s.setWeight(20, .right)
        XCTAssertNil(s.rightWeight, "与左侧相同的重量不单独存")
        s.setWeight(18, .right)
        XCTAssertEqual(s.rightWeight, 18)
        s.done = true
        s.fillRightSide()
        XCTAssertEqual(s.rightReps, 10)
        XCTAssertTrue(s.isUnilateral)
    }

    // MARK: 容量 / 热量 / 纪录

    func testVolumeCountsBothSides() {
        XCTAssertEqual(sided(20, 10, 8).volume, 20 * 10 + 20 * 8)
        XCTAssertEqual(sided(20, 10, 10, rightWeight: 18).volume, 200 + 180)
        XCTAssertEqual(sided(20, 10, 8, done: false).volume, 0)
        var warm = sided(10, 10, 10); warm.kind = .warmup
        XCTAssertEqual(warm.volume, 0)
        XCTAssertEqual(sided(20, 10, 8).totalReps, 18)
        let e = SessionExercise(exercise: ExerciseLibrary.named("保加利亚分腿蹲")!, sets: [sided(20, 10, 8), sided(20, 10, 10)])
        let session = WorkoutSession(exercises: [e])
        XCTAssertEqual(session.totalVolume, 360 + 400)
    }

    /// 单侧动作只记了一行（没分左右）的组：容量按两侧算 ×2；分了左右的组照常两侧相加，不重复乘
    func testUnsplitUnilateralSetCountsTwice() {
        let ex = ExerciseLibrary.named("保加利亚分腿蹲")!
        let e = SessionExercise(exercise: ex, sets: [WorkoutSet(weight: 20, reps: 10, done: true), sided(20, 10, 8)])
        XCTAssertTrue(e.isUnilateral)
        XCTAssertEqual(e.volume, 20 * 10 * 2 + (200 + 160))
        // 双侧动作不受影响
        let squat = SessionExercise(exercise: ExerciseLibrary.named("深蹲")!, sets: [WorkoutSet(weight: 100, reps: 5, done: true)])
        XCTAssertEqual(squat.volume, 500)
        // 手表发来的：标了单侧但没有右侧数据
        var w = WatchFinishedExercise(name: "保加利亚分腿蹲", recordType: .weightReps, restSeconds: 90, sets: [WatchSetDTO(weight: 20, reps: 10, done: true)])
        w.unilateral = true
        XCTAssertEqual(w.volume, 400)
        w.unilateral = nil
        XCTAssertEqual(w.volume, 200)
    }

    func testCaloriesUseLongerTimeForUnilateralSets() {
        let ex = ExerciseLibrary.named("保加利亚分腿蹲")!
        var uni = SessionExercise(exercise: ex, sets: [sided(20, 10, 10), sided(20, 10, 10)])
        uni.restSeconds = 90
        var bi = SessionExercise(exercise: ex, sets: [WorkoutSet(weight: 20, reps: 10, done: true), WorkoutSet(weight: 20, reps: 10, done: true)])
        bi.restSeconds = 90
        bi.sideMode = .bilateral   // 逐边动作每组按两侧时间算；这里比较双侧
        XCTAssertEqual(uni.estimatedMinutes, 2 * (90 + 90) / 60, accuracy: 0.001)
        XCTAssertGreaterThan(uni.estimatedMinutes, bi.estimatedMinutes)

        let profile = UserProfile()
        let s1 = WorkoutSession(exercises: [uni]); s1.endedAt = nil
        let s2 = WorkoutSession(exercises: [bi]); s2.endedAt = nil
        let k1 = SessionStore.summary(s1, profile: profile, sessions: []).calories
        let k2 = SessionStore.summary(s2, profile: profile, sessions: []).calories
        XCTAssertGreaterThanOrEqual(k1, k2)
        XCTAssertEqual(SessionStore.summary(s1, profile: profile, sessions: []).volume, 800)
    }

    func testTimedUnilateralSummaryAndMinutes() {
        var e = SessionExercise(exercise: ExerciseLibrary.named("侧平板支撑")!,
                                sets: [WorkoutSet(seconds: 30, done: true, rightSeconds: 25)])
        e.restSeconds = 0
        e.durationUnitRaw = DurationUnit.second.rawValue
        XCTAssertEqual(e.estimatedMinutes, 55.0 / 60, accuracy: 0.001)
        XCTAssertTrue(e.summary(e.sets[0]).hasPrefix("左"))
        XCTAssertEqual(e.sideBalance?.text, "右侧少 5 秒")
    }

    func testPerSideBestAndProgressionUsesWeakerSide() {
        let ex = ExerciseLibrary.named("哑铃划船")!
        let e = SessionExercise(exercise: ex, sets: [sided(30, 8, 12, rightWeight: 32)])
        XCTAssertEqual(e.maxWeight, 32)
        XCTAssertEqual(e.best1RM, 32 * (1 + 12.0 / 30), accuracy: 0.01)
        let stat = ProgressionAdvisor.stat(e.sets)
        XCTAssertEqual(stat?.repsAtTop, [8], "加重建议以较弱一侧为准")

        let s = WorkoutSession(exercises: [e]); s.endedAt = .now
        let pr = PersonalRecords.all([s]).first
        XCTAssertEqual(pr?.maxWeight, 32)
        XCTAssertEqual(pr?.maxReps, 12)
        XCTAssertEqual(pr?.bestVolume ?? 0, 30 * 8 + 32 * 12, accuracy: 0.01)

        let bests = SideBests.of([e])
        XCTAssertEqual(bests?.left ?? 0, 30 * (1 + 8.0 / 30), accuracy: 0.01)
        XCTAssertEqual(bests?.right ?? 0, 32 * (1 + 12.0 / 30), accuracy: 0.01)
    }

    // MARK: 左右差距

    func testImbalanceText() {
        XCTAssertEqual(SideBalance.of([sided(20, 10, 8), sided(20, 10, 10)])?.text, "右侧少 2 次")
        XCTAssertEqual(SideBalance.of([sided(20, 7, 10)])?.text, "左侧少 3 次")
        XCTAssertEqual(SideBalance.of([sided(20, 10, 10)])?.text, "两侧均衡")
        XCTAssertEqual(SideBalance.of([sided(20, 10, 10, rightWeight: 16)])?.text, "右侧容量少 20%")
        XCTAssertNil(SideBalance.of([WorkoutSet(weight: 20, reps: 10, done: true)]))
        // 没完成的组、热身组不算
        var warm = sided(10, 10, 2); warm.kind = .warmup
        XCTAssertEqual(SideBalance.of([sided(20, 10, 10), sided(20, 10, 1, done: false), warm])?.text, "两侧均衡")
    }

    // MARK: 手表同步兼容

    func testOldWatchSetPayloadDecodes() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":20,"reps":10,"seconds":0,"distanceKm":0,"done":true}"#
        let d = try XCTUnwrap(WatchCoding.decode(WatchSetDTO.self, from: Data(json.utf8)))
        XCTAssertFalse(d.isUnilateral)
        XCTAssertEqual(d.volume, 200)
    }

    func testOldFinishedSessionForUnilateralExerciseStaysBilateral() throws {
        // 旧版手表发来的保加利亚分腿蹲：没有右侧数据，不能因为动作库默认单侧而被当成单侧
        let fe = WatchFinishedExercise(name: "保加利亚分腿蹲", recordType: .weightReps, restSeconds: 90,
                                       sets: [WatchSetDTO(weight: 20, reps: 10, done: true)])
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(WatchCoding.encode(fe))) as? [String: Any])
        dict.removeValue(forKey: "unilateral")
        let old = try XCTUnwrap(WatchCoding.decode(WatchFinishedExercise.self, from: JSONSerialization.data(withJSONObject: dict)))
        let f = WatchFinishedSession(uid: "u", title: "腿", planWeekdayIndex: nil, startedAt: .now, endedAt: .now,
                                     exercises: [old], healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        let s = WatchPayloadMapper.workoutSession(from: f)
        XCTAssertEqual(s.exercises.first?.isUnilateral, false)
        XCTAssertEqual(s.totalVolume, 200)
    }

    func testSidedSetsRoundTripPhoneWatch() throws {
        var e = SessionExercise(exercise: ExerciseLibrary.named("哑铃划船")!, sets: [sided(30, 10, 9, rightWeight: 28)])
        e.restSeconds = 60
        let w = PhoneSessionBridge.watchExercises([e])
        XCTAssertEqual(w.first?.unilateral, true)
        XCTAssertEqual(w.first?.sets.first?.rightReps, 9)
        let data = try XCTUnwrap(WatchCoding.encode(w))
        let back = try XCTUnwrap(WatchCoding.decode([WatchFinishedExercise].self, from: data))
        XCTAssertEqual(back.first?.volume, e.volume)
        let phone = PhoneSessionBridge.sessionExercises(back, existing: [])
        XCTAssertEqual(phone.first?.sets.first?.rightWeight, 28)
        XCTAssertTrue(phone.first?.isUnilateral ?? false)
        XCTAssertEqual(phone.first?.volume, e.volume)
    }

    func testPlanExerciseCarriesUnilateralToWatch() throws {
        let pe = PlanExercise(name: "保加利亚分腿蹲", categoryRaw: ExerciseCategory.strength.rawValue, met: 5, sets: 3,
                              reps: "10 次", durationMinutes: 0, restSeconds: 90, tip: "")
        XCTAssertEqual(WatchPayloadMapper.exercise(pe)?.unilateral, true)
        var off = pe; off.unilateralRaw = false
        XCTAssertNil(WatchPayloadMapper.exercise(off)?.unilateral)
        // 旧版计划里的动作没有 unilateral 键也能解码
        let plan = try XCTUnwrap(WatchPayloadMapper.exercise(pe))
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(WatchCoding.encode(plan))) as? [String: Any])
        dict.removeValue(forKey: "unilateral")
        let old = try XCTUnwrap(WatchCoding.decode(WatchPlanExercise.self, from: JSONSerialization.data(withJSONObject: dict)))
        XCTAssertNil(old.unilateral)
    }

    func testWatchFinalizeSidesAndInitialSetsFromPrevious() throws {
        let pe = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(
            name: "哑铃划船", categoryRaw: ExerciseCategory.strength.rawValue, met: 5, sets: 2, reps: "10 次",
            durationMinutes: 0, restSeconds: 60, tip: "")))
        var prev = WatchSetDTO(weight: 24, reps: 10, done: true); prev.rightReps = 8
        let sets = pe.initialSets(previous: [prev])
        XCTAssertEqual(sets.first?.hint, SetHint(weight: 24, reps: 10), "上次成绩只作参考值（右侧不预填）")
        XCTAssertNil(sets.first?.rightReps)
        var fe = WatchFinishedExercise(name: pe.name, recordType: pe.recordType, restSeconds: 60, sets: [WatchSetDTO(weight: 24, reps: 10)])
        fe.sets[0].done = true
        fe.finalizeSides(set: 0, plan: pe)
        XCTAssertEqual(fe.unilateral, true)
        XCTAssertEqual(fe.sets[0].rightReps, 10)
        XCTAssertEqual(fe.volume, 480)
        XCTAssertEqual(fe.sideBalance?.text, "两侧均衡")
    }

    // MARK: 动作库

    func testTemplateExercisesExistWithAliases() {
        let names = ["椭圆机（计时）", "弹力带肩部热身拉伸", "上斜哑铃卧推", "杠铃卧推", "哑铃推肩", "绳索侧平举（单边）",
                     "单臂侧姿绳索下压", "单边绳索侧拉", "划船机", "宽距高位下拉", "V-bar 下拉", "坐姿划船", "哑铃划船", "面拉",
                     "坐姿单手牧师凳弯举", "引体向上（辅助）", "深蹲", "哑铃保加利亚蹲", "坐姿器械提踵", "坐姿髋外展", "坐姿髋内收", "腿弯举"]
        for n in names {
            let e = ExerciseLibrary.named(n)
            XCTAssertNotNil(e, n)
            XCTAssertNotNil(ExerciseGuides.guide(for: n), "缺少指导：\(n)")
        }
        XCTAssertEqual(ExerciseLibrary.named("椭圆机（计时）")?.recordType, .time)
        XCTAssertEqual(ExerciseLibrary.named("划船机")?.recordType, .distanceTime)
        XCTAssertEqual(ExerciseLibrary.named("弹力带肩部热身拉伸")?.equipment, .band)
        XCTAssertEqual(ExerciseLibrary.named("杠铃卧推")?.name, "卧推")
    }

    func testAliasTableIsConsistent() {
        let names = Set(ExerciseLibrary.all.map(\.name))
        for (alias, ref) in ExerciseLibrary.nameEntries {
            XCTAssertFalse(names.contains(alias), "别名与动作重名：\(alias)")
            XCTAssertTrue(names.contains(ref.base), "别名指向不存在的动作：\(alias) → \(ref.base)")
        }
        for e in ExerciseLibrary.all {
            XCTAssertGreaterThan(e.met, 0, e.name)
            if e.isStrength, e.name != "力量训练（综合）" { XCTAssertFalse(e.muscles.isEmpty, "缺少肌群：\(e.name)") }
        }
    }

    func testSearchMatchesAliases() {
        let squat = ExerciseLibrary.named("保加利亚分腿蹲")!
        XCTAssertTrue(ExerciseLibrary.matches(squat, query: "保加利亚单腿蹲"))
        XCTAssertTrue(ExerciseLibrary.matches(ExerciseLibrary.named("V把下拉")!, query: "v-bar"))
        XCTAssertEqual(ExerciseLibrary.named("V把下拉")?.name, "高位下拉")
        XCTAssertFalse(ExerciseLibrary.matches(squat, query: "卧推"))
        XCTAssertEqual(ExerciseLibrary.named("悍马机推胸")?.equipment, .plateLoaded)
    }
}
