import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

/// 假的「健康」：固定的体能训练和距离样本合计（不碰真实「健康」）
@MainActor
private final class FakeHealth: HealthDistanceProvider {
    var workouts: [HealthDistance.Workout] = []
    /// 按种类的样本合计（米）
    var sums: [HealthDistance.Kind: Double] = [:]
    private(set) var sumCalls: [(HealthDistance.Kind, Date, Date)] = []

    func distanceWorkouts(start: Date, end: Date) async -> [HealthDistance.Workout] {
        workouts.filter { $0.end > start && $0.start < end }
    }

    func distanceSum(_ kind: HealthDistance.Kind, start: Date, end: Date) async -> Double? {
        sumCalls.append((kind, start, end))
        return sums[kind]
    }
}

@MainActor
final class HealthDistanceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func run(_ start: Date, minutes: Double, km: Double?, source: String = "体能训练",
                     activity: HKWorkoutActivityType = .running) -> HealthDistance.Workout {
        HealthDistance.Workout(id: UUID(), activity: activity, start: start, end: start.addingTimeInterval(minutes * 60),
                               distanceM: km.map { $0 * 1000 }, sourceName: source)
    }

    // MARK: 种类

    func testKindByName() {
        XCTAssertEqual(HealthDistance.kind(forName: "跑步"), .walkingRunning)
        XCTAssertEqual(HealthDistance.kind(forName: "跑步 · 室内"), .walkingRunning)
        XCTAssertEqual(HealthDistance.kind(forName: "出行 · 跑步"), .walkingRunning)
        XCTAssertEqual(HealthDistance.kind(forName: "跑步机"), .walkingRunning)
        XCTAssertEqual(HealthDistance.kind(forName: "快走"), .walkingRunning)
        XCTAssertEqual(HealthDistance.kind(forName: "骑行"), .cycling)
        XCTAssertEqual(HealthDistance.kind(forName: "游泳"), .swimming)
        XCTAssertNil(HealthDistance.kind(forName: "椭圆机"), "椭圆机「健康」没有距离")
        XCTAssertNil(HealthDistance.kind(forName: "卧推"))
    }

    // MARK: 取数顺序

    func testUsesOverlappingWorkoutDistance() async {
        let h = FakeHealth()
        h.workouts = [run(t0, minutes: 31, km: 5.234)]
        h.sums = [.walkingRunning: 7000]
        let f = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0.addingTimeInterval(60),
                                                  end: t0.addingTimeInterval(30 * 60)), provider: h)
        XCTAssertEqual(f?.km, 5.23, "有同时段的跑步训练：用训练的距离")
        XCTAssertNotNil(f?.workoutID)
        XCTAssertEqual(f?.sourceName, "体能训练")
        XCTAssertTrue(h.sumCalls.isEmpty, "有训练就不再汇总样本")
    }

    func testWorkoutOfOtherKindOrLongerSessionIgnored() async {
        let h = FakeHealth()
        // 骑行训练不能当跑步距离；一个 90 分钟的长跑里 10 分钟的一组不用整段训练的距离
        h.workouts = [run(t0, minutes: 30, km: 12, activity: .cycling), run(t0, minutes: 90, km: 15)]
        h.sums = [.walkingRunning: 1520]
        let f = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(10 * 60)), provider: h)
        XCTAssertEqual(f?.km, 1.52, "没有基本重合的同类训练：按时间段汇总样本")
        XCTAssertNil(f?.workoutID)
        XCTAssertEqual(h.sumCalls.first?.0, .walkingRunning)
    }

    func testSamplesUsedWhenNoWorkout() async {
        let h = FakeHealth()
        h.sums = [.cycling: 15_400]
        let f = await HealthDistance.lookup(.init(kind: .cycling, start: t0, end: t0.addingTimeInterval(3600)), provider: h)
        XCTAssertEqual(f?.km, 15.4)
        XCTAssertFalse(f?.fromWorkout ?? true)
    }

    func testNothingInHealthIsNil() async {
        let h = FakeHealth()
        let f = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(1800)), provider: h)
        XCTAssertNil(f, "取不到 = nil，不是 0")
        h.sums = [.walkingRunning: 3]
        let tiny = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(1800)), provider: h)
        XCTAssertNil(tiny, "几米的零碎样本不算")
        h.workouts = [run(t0, minutes: 30, km: nil)]
        let noDist = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(1800)), provider: h)
        XCTAssertNil(noDist, "训练没有距离、也没有样本：nil")
    }

    func testSamplesNotAllowed() async {
        let h = FakeHealth()
        h.sums = [.walkingRunning: 4000]
        let f = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(3600),
                                                  allowSamples: false), provider: h)
        XCTAssertNil(f, "力量 + 有氧混在一起：不按整段时间汇总样本")
        h.workouts = [run(t0, minutes: 55, km: 8)]
        let w = await HealthDistance.lookup(.init(kind: .walkingRunning, start: t0, end: t0.addingTimeInterval(3600),
                                                  allowSamples: false), provider: h)
        XCTAssertEqual(w?.km, 8, "同时段的训练仍然用")
    }

    // MARK: 一次训练的组

    private func runExercise(sets: [WorkoutSet]) -> SessionExercise {
        SessionExercise(exercise: ExerciseLibrary.named("跑步")!, sets: sets)
    }

    private func doneSet(seconds: Double, at: Date?, km: Double = 0) -> WorkoutSet {
        var s = WorkoutSet(seconds: seconds, distanceKm: km)
        s.done = true
        s.doneAt = at
        return s
    }

    func testFillSessionSetsFromHealth() async {
        let h = FakeHealth()
        h.workouts = [run(t0, minutes: 30, km: 5.02, source: "Apple Watch")]
        var ex = [runExercise(sets: [doneSet(seconds: 1800, at: t0.addingTimeInterval(1800))])]
        let filled = await HealthDistance.fill(&ex, sessionStart: t0, sessionEnd: t0.addingTimeInterval(1900), provider: h)
        XCTAssertTrue(filled)
        XCTAssertEqual(ex[0].sets[0].distanceKm, 5.02)
        XCTAssertEqual(ex[0].sets[0].distanceSource, .health)
        XCTAssertTrue(ex[0].sets[0].distanceFromHealth)
    }

    func testUserDistanceNotOverwritten() async {
        let h = FakeHealth()
        h.workouts = [run(t0, minutes: 30, km: 5.02)]
        var ex = [runExercise(sets: [doneSet(seconds: 1800, at: t0.addingTimeInterval(1800), km: 6)])]
        let filled = await HealthDistance.fill(&ex, sessionStart: t0, sessionEnd: t0.addingTimeInterval(1900), provider: h)
        XCTAssertFalse(filled)
        XCTAssertEqual(ex[0].sets[0].distanceKm, 6, "用户填的跑步机里程以用户为准")
        XCTAssertNil(ex[0].sets[0].distanceSource)
    }

    func testSetsWithoutTimesUseSessionOnlyWhenSingle() async {
        let h = FakeHealth()
        h.sums = [.walkingRunning: 3000]
        // 手表发来的组没有完成时间：只有一组时按整次训练取
        var one = [runExercise(sets: [doneSet(seconds: 1200, at: nil)])]
        let a = await HealthDistance.fill(&one, sessionStart: t0, sessionEnd: t0.addingTimeInterval(1300), provider: h)
        XCTAssertTrue(a)
        XCTAssertEqual(one[0].sets[0].distanceKm, 3)
        // 两组都没有时间：分不清每组跑了多少，不猜
        var two = [runExercise(sets: [doneSet(seconds: 600, at: nil), doneSet(seconds: 600, at: nil)])]
        let b = await HealthDistance.fill(&two, sessionStart: t0, sessionEnd: t0.addingTimeInterval(1300), provider: h)
        XCTAssertFalse(b)
        XCTAssertEqual(two[0].sets.map(\.distanceKm), [0, 0])
    }

    func testRecordDistanceSourceFromSets() {
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 0, healthKm: 5, measured: nil)?.source, .health)
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 0, healthKm: 5, measured: nil)?.km, 5)
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 2, healthKm: 3, measured: nil)?.source, .manual, "有用户填的：算用户")
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 2, healthKm: 3, measured: nil)?.km, 5)
        let watch = MeasuredWorkout(calories: 300, healthWorkoutID: nil, source: .watch, distanceM: 4800, indoor: true)
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 0, healthKm: 0, measured: watch)?.source, .estimated, "手表估算仍标估算")
        XCTAssertNil(WorkoutMeasurement.distance(setKm: 0, healthKm: 0, measured: nil))
    }

    func testSessionFinishMarksHealthSource() async throws {
        let c = try ModelContainer(for: UserProfile.self, WorkoutRecord.self, WorkoutPlan.self, WorkoutSession.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.keep.append(c)
        let ctx = c.mainContext
        let h = FakeHealth()
        h.sums = [.walkingRunning: 4210]
        let s = WorkoutSession(title: "", exercises: [runExercise(sets: [doneSet(seconds: 1500, at: t0.addingTimeInterval(1500))])],
                               startedAt: t0)
        ctx.insert(s)
        var ex = s.exercises
        _ = await HealthDistance.fill(&ex, sessionStart: t0, sessionEnd: t0.addingTimeInterval(1600), provider: h)
        s.exercises = ex
        s.endedAt = t0.addingTimeInterval(1600)
        let health = HealthKitManager.shared
        let was = health.autoSync
        health.autoSync = false
        defer { health.autoSync = was }
        _ = SessionStore.finish(s, profile: UserProfile(), sessions: [], context: ctx, health: health)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first)
        XCTAssertEqual(r.distanceKm, 4.21)
        XCTAssertEqual(r.distanceSource, .health)
        XCTAssertEqual(r.distanceText, "4.21 km（来自健康）")
        XCTAssertEqual(RecordStore.healthWrittenKm(r), 0, "从「健康」取的距离不再写回「健康」")
    }

    func testBackfillAfterWatchSession() async throws {
        let c = try ModelContainer(for: UserProfile.self, WorkoutRecord.self, WorkoutPlan.self, WorkoutSession.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.keep.append(c)
        let ctx = c.mainContext
        let s = WorkoutSession(title: "", exercises: [runExercise(sets: [doneSet(seconds: 1800, at: nil)])], startedAt: t0)
        s.endedAt = t0.addingTimeInterval(1800)
        ctx.insert(s)
        let r = WorkoutRecord(date: t0, exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 9, calories: 300)
        r.sessionUID = s.uid
        ctx.insert(r)
        XCTAssertTrue(SessionStore.needsHealthDistance(s))
        let h = FakeHealth()
        h.workouts = [run(t0, minutes: 30, km: 5.5, source: "紫律")]
        let ok = await SessionStore.backfillDistance(s, record: r, provider: h)
        XCTAssertTrue(ok)
        XCTAssertEqual(r.distanceKm, 5.5)
        XCTAssertEqual(r.distanceSource, .health)
        XCTAssertEqual(s.exercises[0].sets[0].distanceKm, 5.5)
        XCTAssertFalse(SessionStore.needsHealthDistance(s))
    }

    // MARK: 运动记录（快速记录、计划登记、编辑）

    func testRecordFillAndUserWins() async {
        let h = FakeHealth()
        h.workouts = [run(t0.addingTimeInterval(-120), minutes: 33, km: 6.1)]
        let r = WorkoutRecord(date: t0, exerciseName: "出行 · 跑步", category: .cardio, durationMinutes: 30, met: 9, calories: 300)
        let req = HealthDistance.request(for: r)
        XCTAssertEqual(req?.kind, .walkingRunning)
        XCTAssertEqual(req?.end, t0.addingTimeInterval(1800), "时间段 = 开始时间 + 时长")
        let f = await HealthDistance.fill(r, request: req, provider: h)
        XCTAssertTrue(f?.fromWorkout ?? false, "和健康的跑步训练明显重叠：用那个训练的距离")
        XCTAssertEqual(r.distanceKm, 6.1)
        XCTAssertEqual(r.distanceSource, .health)

        let mine = WorkoutRecord(date: t0, exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 9, calories: 300,
                                 distanceKm: 5)
        mine.distanceSource = .manual
        let none = await HealthDistance.fill(mine, request: HealthDistance.request(for: mine), provider: h)
        XCTAssertNil(none)
        XCTAssertEqual(mine.distanceKm, 5, "用户填的不被覆盖")
        XCTAssertEqual(mine.distanceSource, .manual)

        let empty = FakeHealth()
        let r2 = WorkoutRecord(date: t0, exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 9, calories: 300)
        let nothing = await HealthDistance.fill(r2, request: HealthDistance.request(for: r2), provider: empty)
        XCTAssertNil(nothing)
        XCTAssertEqual(r2.distanceKm, 0)
        XCTAssertNil(r2.distanceSource, "取不到：保持空")
        XCTAssertNil(HealthDistance.request(for: WorkoutRecord(date: t0, exerciseName: "卧推", category: .strength,
                                                               durationMinutes: 30, met: 5, calories: 200)))
    }

    func testFormAutoFill() {
        var f = HealthDistanceAutoFill()
        XCTAssertNil(f.km)
        XCTAssertNil(f.source)
        f.apply(HealthDistance.Found(km: 5.2, workoutID: UUID(), sourceName: "Apple Watch"))
        XCTAssertEqual(f.km, 5.2)
        XCTAssertEqual(f.source, .health)
        // 改了时间、健康里没有了：清掉自动填的
        f.apply(nil)
        XCTAssertNil(f.km)
        f.apply(HealthDistance.Found(km: 5.2, workoutID: nil, sourceName: nil))
        f.userSet(5.5)
        XCTAssertEqual(f.source, .manual, "改了以用户为准")
        XCTAssertFalse(f.wantsLookup)
        f.apply(HealthDistance.Found(km: 9, workoutID: nil, sourceName: nil))
        XCTAssertEqual(f.km, 5.5, "用户改过不再自动覆盖")
        f.userSet(nil)
        XCTAssertNil(f.km)
        XCTAssertNil(f.source)
    }

    func testImportedHealthWorkoutCarriesDistance() {
        let s = HealthWorkoutSummary(id: UUID(), type: .running, start: t0, durationMinutes: 30, calories: 320,
                                     distanceKm: 5.1, sourceName: "体能训练", indoor: true)
        let r = HealthAutoSync.record(from: s, exercise: ExerciseLibrary.fromHealth(.running), calories: 320)
        XCTAssertEqual(r.distanceKm, 5.1)
        XCTAssertEqual(r.distanceSource, .health)
        XCTAssertEqual(r.indoor, true)
        XCTAssertEqual(r.variant, "室内")
        let noDist = HealthWorkoutSummary(id: UUID(), type: .running, start: t0, durationMinutes: 30, calories: 320,
                                          distanceKm: nil, sourceName: "体能训练")
        let r2 = HealthAutoSync.record(from: noDist, exercise: ExerciseLibrary.fromHealth(.running), calories: 320)
        XCTAssertEqual(r2.distanceKm, 0)
        XCTAssertNil(r2.distanceSource)
    }

    func testHealthSourceLabel() {
        XCTAssertEqual(DistanceSource.health.label, "来自健康")
        XCTAssertEqual(DistanceSource.estimated.label, "估算")
    }

    private static var keep: [ModelContainer] = []
}
