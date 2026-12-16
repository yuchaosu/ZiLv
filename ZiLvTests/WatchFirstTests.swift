import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

/// 手表优先：iPhone 开始训练时启动手表测量；消耗 / 心率的取用优先级；新 WatchConnectivity 数据的兼容性
@MainActor
final class WatchFirstTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func m(_ kcal: Double, _ source: MeasuredWorkout.Source, id: UUID? = UUID(), avg: Double? = nil, max: Double? = nil) -> MeasuredWorkout {
        MeasuredWorkout(calories: kcal, healthWorkoutID: id, source: source, averageHeartRate: avg, maxHeartRate: max)
    }

    // MARK: 优先级

    func testWatchBeatsExternalAndIPhoneLive() {
        let watch = m(320, .watch)
        let p = WorkoutMeasurement.plan(watch: watch, external: m(300, .external("体能训练")), iPhoneLiveRecording: true)
        XCTAssertEqual(p.measured, watch, "紫律手表的测量最优先")
        XCTAssertEqual(p.liveAction, .discard, "手表已测量：iPhone 实时记录放弃，不再写一条「健康」体能训练")
        XCTAssertNil(p.linkHealthWorkoutID)
        XCTAssertFalse(p.usesEstimate)
    }

    func testExternalBeatsIPhoneLive() {
        let ext = m(280, .external("体能训练"))
        let p = WorkoutMeasurement.plan(watch: nil, external: ext, iPhoneLiveRecording: true)
        XCTAssertEqual(p.measured, ext)
        XCTAssertEqual(p.liveAction, .discard)
    }

    func testIPhoneLiveBeatsEstimate() {
        let p = WorkoutMeasurement.plan(watch: nil, external: nil, iPhoneLiveRecording: true)
        XCTAssertNil(p.measured)
        XCTAssertEqual(p.liveAction, .finishAndUse, "没有手表数据：采用 iPhone 实时记录")
        XCTAssertFalse(p.usesEstimate)
    }

    func testNothingMeasuredEstimates() {
        let p = WorkoutMeasurement.plan(watch: nil, external: nil, iPhoneLiveRecording: false)
        XCTAssertNil(p.measured)
        XCTAssertEqual(p.liveAction, .none)
        XCTAssertNil(p.linkHealthWorkoutID)
        XCTAssertTrue(p.usesEstimate)
    }

    func testWatchSavedButNoEnergyLinksInsteadOfDuplicating() {
        // 手表写入了「健康」，但没测到消耗（没戴好）：估算消耗，引用手表那条；iPhone 实时记录也放弃（只留一条体能训练）
        let id = UUID()
        let p = WorkoutMeasurement.plan(watch: m(0, .watch, id: id), external: nil, iPhoneLiveRecording: true)
        XCTAssertNil(p.measured)
        XCTAssertEqual(p.linkHealthWorkoutID, id)
        XCTAssertEqual(p.liveAction, .discard)
        XCTAssertTrue(p.usesEstimate)
    }

    func testLowCoverageWatchFallsBack() {
        // 手表中途才开始、只覆盖了 30%：消耗偏少，不采用；有其他设备的完整记录就用它
        let id = UUID()
        let watch = m(80, .watch, id: id)
        let ext = m(300, .external("体能训练"))
        XCTAssertEqual(WorkoutMeasurement.plan(watch: watch, watchCoverage: 0.3, external: ext, iPhoneLiveRecording: false).measured, ext)
        let p = WorkoutMeasurement.plan(watch: watch, watchCoverage: 0.3, external: nil, iPhoneLiveRecording: false)
        XCTAssertNil(p.measured)
        XCTAssertEqual(p.linkHealthWorkoutID, id, "仍引用手表那条，iPhone 不另写")
    }

    func testCoverage() {
        let c = WorkoutMeasurement.coverage(sessionStart: t0, sessionEnd: t0 + 3600, watchStart: t0 + 30, watchEnd: t0 + 3600)
        XCTAssertEqual(c, 3570.0 / 3600, accuracy: 0.001)
        XCTAssertEqual(WorkoutMeasurement.coverage(sessionStart: t0, sessionEnd: t0 + 3600, watchStart: t0 + 1800, watchEnd: t0 + 3600), 0.5, accuracy: 0.001)
        XCTAssertEqual(WorkoutMeasurement.coverage(sessionStart: t0, sessionEnd: t0 + 3600, watchStart: t0 + 4000, watchEnd: t0 + 5000), 0)
        XCTAssertEqual(WorkoutMeasurement.coverage(sessionStart: t0, sessionEnd: t0 + 30, watchStart: t0, watchEnd: t0 + 10), 1, "很短的训练不按覆盖率判断")
    }

    func testWatchResultToMeasured() throws {
        let id = UUID()
        let r = WatchWorkoutResult(uid: "u", healthWorkoutUUID: id.uuidString, activeEnergyKcal: 250, averageHeartRate: 131,
                                   maxHeartRate: 164, startedAt: t0, endedAt: t0 + 1800)
        let mw = try XCTUnwrap(r.measured)
        XCTAssertEqual(mw.source, .watch)
        XCTAssertEqual(mw.healthWorkoutID, id)
        XCTAssertEqual(mw.sourceText, "Apple Watch（紫律）")
        XCTAssertEqual(mw.heartRateText, "平均心率 131，最高 164")
        XCTAssertTrue(mw.isOtherSource, "手表写入的体能训练删除运动记录时不跟着删")
        var d = r; d.discarded = true
        XCTAssertNil(d.measured, "放弃了的不算")
        XCTAssertNil(WatchWorkoutResult(uid: "u", activeEnergyKcal: 0, startedAt: t0, endedAt: t0).measured, "没写入也没测到")
    }

    // MARK: 晚到的手表结果

    func testLateResultAdoptsWatchAndDeletesAppWorkout() {
        // 按估算保存并写入了「健康」（本 App 那条），手表结果后到：改为引用手表那条，删掉本 App 那条
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: "W", watchCalories: 300, coverage: 1, recordWorkoutID: "APP",
                                               importedFromHealth: false, autoCalories: true),
                       .adopt(oldAppWorkoutID: "APP", replaceCalories: true))
        // 用户手动改过消耗：只换引用，不改消耗
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: "W", watchCalories: 300, coverage: 1, recordWorkoutID: "APP",
                                               importedFromHealth: false, autoCalories: false),
                       .adopt(oldAppWorkoutID: "APP", replaceCalories: false))
        // 已经是这条（重复送达）/ 已用其他设备的实测：不动
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: "W", watchCalories: 300, coverage: 1, recordWorkoutID: "W",
                                               importedFromHealth: true, autoCalories: false), .ignore)
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: "W", watchCalories: 300, coverage: 1, recordWorkoutID: "EXT",
                                               importedFromHealth: true, autoCalories: false), .ignore)
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: nil, watchCalories: 300, coverage: 1, recordWorkoutID: nil,
                                               importedFromHealth: false, autoCalories: true), .ignore)
        // 还没写入「健康」（关了自动同步）：直接引用手表的
        XCTAssertEqual(WorkoutMeasurement.late(watchWorkoutID: "W", watchCalories: 300, coverage: 0.2, recordWorkoutID: nil,
                                               importedFromHealth: false, autoCalories: true),
                       .adopt(oldAppWorkoutID: nil, replaceCalories: false))
    }

    // MARK: 保存：只留一条，不重复计算

    private func container() throws -> ModelContainer {
        try ModelContainer(for: WorkoutSession.self, WorkoutRecord.self, WorkoutPlan.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func doneSession(_ ctx: ModelContext) -> WorkoutSession {
        var e = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 60, reps: 8), WorkoutSet(weight: 60, reps: 8)])
        for i in e.sets.indices { e.sets[i].done = true }
        let s = WorkoutSession(title: "上肢", exercises: [e], startedAt: .now.addingTimeInterval(-1800))
        ctx.insert(s)
        return s
    }

    func testFinishWithWatchMeasurementLinksAndRemovesAutoImportedDuplicate() throws {
        let c = try container()
        let ctx = c.mainContext
        let s = doneSession(ctx)
        let wid = UUID()
        // 「健康」自动同步在训练结束前就把手表那条当作其他设备的训练导入了
        ctx.insert(WorkoutRecord(date: s.startedAt, exerciseName: "传统力量训练", category: .strength, durationMinutes: 30, met: 5,
                                 calories: 260, healthWorkoutID: wid.uuidString, importedFromHealth: true))
        let measured = m(260, .watch, id: wid, avg: 128, max: 160)
        let sum = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: HealthKitManager.shared, measured: measured)
        try ctx.save()
        XCTAssertEqual(sum.calories, 260)
        XCTAssertEqual(sum.source, "Apple Watch（紫律）")
        XCTAssertEqual(sum.averageHeartRate, 128)
        XCTAssertEqual(sum.maxHeartRate, 160)
        let records = try ctx.fetch(FetchDescriptor<WorkoutRecord>())
        XCTAssertEqual(records.count, 1, "自动导入的重复记录被删掉，消耗只算一次")
        let r = try XCTUnwrap(records.first)
        XCTAssertEqual(r.sessionUID, s.uid)
        XCTAssertEqual(r.healthWorkoutID, wid.uuidString)
        XCTAssertTrue(r.importedFromHealth, "引用手表那条，iPhone 不再写入「健康」")
        XCTAssertTrue(r.note.contains("消耗来源：Apple Watch（紫律），平均心率 128，最高 160"))
    }

    func testFinishEstimateLinkedToWatchWorkout() throws {
        let c = try container()
        let ctx = c.mainContext
        let s = doneSession(ctx)
        let wid = UUID()
        _ = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: HealthKitManager.shared,
                                measured: nil, linkHealthWorkoutID: wid)
        let r = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutRecord>()).first)
        XCTAssertEqual(r.healthWorkoutID, wid.uuidString)
        XCTAssertTrue(r.importedFromHealth)
        XCTAssertFalse(r.caloriesEdited, "消耗是估算的")
        XCTAssertTrue(r.note.contains("消耗来源：按 MET 估算"))
    }

    func testLateWatchResultUpgradesEstimatedRecord() throws {
        let c = try container()
        let ctx = c.mainContext
        let s = doneSession(ctx)
        let health = HealthKitManager.shared
        let autoSync = health.autoSync
        health.autoSync = false
        defer { health.autoSync = autoSync }
        _ = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: health)
        let r = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutRecord>()).first)
        XCTAssertNil(r.healthWorkoutID)
        let wid = UUID().uuidString
        let result = WatchWorkoutResult(uid: s.uid, healthWorkoutUUID: wid, activeEnergyKcal: 333, averageHeartRate: 120,
                                        maxHeartRate: 150, startedAt: r.date, endedAt: r.date.addingTimeInterval(r.durationMinutes * 60))
        WatchSync.shared.receiveWorkoutResult(result, context: ctx)
        XCTAssertEqual(r.healthWorkoutID, wid)
        XCTAssertTrue(r.importedFromHealth)
        XCTAssertEqual(r.calories, 333)
        XCTAssertTrue(r.note.contains("消耗来源：Apple Watch（紫律），平均心率 120，最高 150"))
        XCTAssertEqual(r.note.components(separatedBy: "消耗来源").count, 2, "来源只留一行")
        // 重复送达（transferUserInfo 那一份）：不变
        WatchSync.shared.receiveWorkoutResult(result, context: ctx)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).count, 1)
        XCTAssertEqual(r.calories, 333)
        WatchWorkoutCoordinator.shared.clear(uid: s.uid)
    }

    // MARK: 是否启动手表

    private func decide(setting: Bool = true, tour: Bool = false, demo: Bool = false, health: Bool = true, paired: Bool = true,
                        installed: Bool = true, requested: Bool = false, since: TimeInterval = 5, manual: Bool = false)
        -> WatchWorkoutCoordinator.Decision {
        WatchWorkoutCoordinator.decide(settingOn: setting, tourActive: tour, isDemo: demo, healthAvailable: health, isPaired: paired,
                                       appInstalled: installed, alreadyRequested: requested, sinceStart: since, manual: manual)
    }

    func testStartWatchDecision() {
        XCTAssertEqual(decide(), .launch)
        XCTAssertEqual(decide(setting: false), .settingOff, "设置关闭")
        XCTAssertEqual(decide(tour: true), .tutorial, "使用指南进行中不启动")
        XCTAssertEqual(decide(demo: true), .tutorial, "示例训练不启动")
        XCTAssertEqual(decide(tour: true, manual: true), .tutorial, "使用指南中手动点也不启动")
        XCTAssertEqual(decide(paired: false), .noWatch)
        XCTAssertNotNil(WatchWorkoutCoordinator.Decision.noWatch.note, "没配对手表：显示小提示")
        XCTAssertEqual(decide(installed: false), .appNotInstalled)
        XCTAssertEqual(decide(health: false), .healthUnavailable)
        XCTAssertEqual(decide(requested: true), .alreadyRequested, "同一场训练只启动一次")
        XCTAssertEqual(decide(since: 3600), .tooLate, "训练开始很久后打开训练页不再自动启动")
        XCTAssertEqual(decide(setting: false, since: 3600, manual: true), .launch, "手动点不受设置和时间限制")
        XCTAssertNil(WatchWorkoutCoordinator.Decision.settingOff.note)
    }

    func testSettingDefaultsOn() {
        let key = WatchWorkoutCoordinator.settingKey
        let old = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertTrue(WatchWorkoutCoordinator.settingOn, "默认开")
        WatchWorkoutCoordinator.settingOn = false
        XCTAssertFalse(WatchWorkoutCoordinator.settingOn)
    }

    func testDemoSessionNeverStartsWatch() {
        let c = WatchWorkoutCoordinator.shared
        let d = c.startIfNeeded(uid: "demo-x", startedAt: .now, activity: .traditionalStrengthTraining, indoor: true, isDemo: true)
        XCTAssertNotEqual(d, .launch)
        XCTAssertFalse(c.isWatchMeasuring("demo-x"))
    }

    func testCoordinatorWaitsForResultAndFallsBack() async {
        let c = WatchWorkoutCoordinator.shared
        // 没请求手表：立即返回 nil（不等待）
        let none = await c.end(uid: "never", timeout: 5)
        XCTAssertNil(none)
        // 已请求：结果送到就返回
        c.testSetStatus(.measuring, uid: "w1")
        XCTAssertNotNil(c.measureRequest("w1"), "测量中：发给手表的状态带上测量请求")
        let r = WatchWorkoutResult(uid: "w1", healthWorkoutUUID: UUID().uuidString, activeEnergyKcal: 200, startedAt: t0, endedAt: t0 + 600)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            c.receive(r)
        }
        let got = await c.end(uid: "w1", timeout: 5)
        XCTAssertEqual(got, r)
        c.clear(uid: "w1")
        // 等不到：超时返回 nil，退回实时记录 / 估算
        c.testSetStatus(.launching, uid: "w2")
        let timedOut = await c.end(uid: "w2", timeout: 0.2)
        XCTAssertNil(timedOut)
        XCTAssertFalse(c.isWatchMeasuring("w2"))
        // 手表没能开始测量：状态变为不可用并带提示
        c.testSetStatus(.launching, uid: "w3")
        c.receive(WatchWorkoutResult(uid: "w3", activeEnergyKcal: 0, startedAt: t0, endedAt: t0, discarded: true, failure: "没有「健康」权限"))
        XCTAssertFalse(c.isWatchMeasuring("w3"))
        XCTAssertNotNil(c.note("w3"))
        c.testSetStatus(nil, uid: "w3")
    }

    func testMetricsMarkMeasuringAndIgnoreStale() {
        let c = WatchWorkoutCoordinator.shared
        c.testSetStatus(.launching, uid: "m1")
        c.receive(WatchWorkoutMetrics(uid: "m1", heartRate: 120, activeEnergy: 50, isPaused: false, sentAt: t0 + 10))
        XCTAssertEqual(c.status["m1"], .measuring)
        c.receive(WatchWorkoutMetrics(uid: "m1", heartRate: 99, activeEnergy: 40, isPaused: false, sentAt: t0 + 5))
        XCTAssertEqual(c.metrics(for: "m1")?.heartRate, 120, "乱序到达的旧数据不覆盖")
        c.testSetStatus(nil, uid: "m1")
        c.clear(uid: "m1")
    }

    // MARK: 数据兼容

    /// 旧版手表 / iPhone 的 WatchLiveState（没有新字段）
    private struct OldLiveState: Codable {
        var uid: String
        var title: String
        var startedAt: Date
        var elapsed: Double
        var sentAt: Date
        var heartRate: Double
        var activeEnergy: Double
        var exercises: [WatchFinishedExercise]
        var current: Int
        var currentSet: Int
        var restEnd: Date?
        var restTotal: Double
        var isPaused: Bool
        var origin: LiveOrigin?
    }

    func testLiveStatePayloadCompatibility() throws {
        // 新 iPhone → 旧手表：多出的键被忽略
        var s = WatchLiveState(uid: "p", title: "上肢", startedAt: t0, elapsed: 0, sentAt: t0, heartRate: 0, activeEnergy: 0,
                               exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 90, isPaused: false, origin: .phone)
        s.applyWatchMeasure((HKWorkoutActivityType.traditionalStrengthTraining.rawValue, true))
        let data = try XCTUnwrap(WatchCoding.encode(s))
        let old = try XCTUnwrap(WatchCoding.decode(OldLiveState.self, from: data))
        XCTAssertEqual(old.uid, "p")
        let back = try XCTUnwrap(WatchCoding.decode(WatchLiveState.self, from: data))
        XCTAssertEqual(back.watchMeasure, true)
        XCTAssertEqual(back.activityTypeRaw, HKWorkoutActivityType.traditionalStrengthTraining.rawValue)
        XCTAssertEqual(back.indoor, true)
        // 旧 iPhone → 新手表：没有新字段 = 不请求测量
        let oldData = try XCTUnwrap(WatchCoding.encode(OldLiveState(uid: "o", title: "", startedAt: t0, elapsed: 0, sentAt: t0, heartRate: 0,
                                                                    activeEnergy: 0, exercises: [], current: 0, currentSet: 0,
                                                                    restEnd: nil, restTotal: 0, isPaused: false, origin: .phone)))
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchLiveState.self, from: oldData))
        XCTAssertNil(decoded.watchMeasure)
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: decoded, boundUID: nil, workoutRunning: false, ownSessionActive: false, finished: []))
        // 不请求时不带这些键
        s.applyWatchMeasure(nil)
        XCTAssertNil(s.watchMeasure)
        XCTAssertNil(s.activityTypeRaw)
    }

    func testNewMessagesRoundTripAndOptionalFields() throws {
        let c = PhoneWorkoutControl(uid: "u", action: .pause)
        XCTAssertEqual(WatchCoding.decode(PhoneWorkoutControl.self, from: WatchCoding.encode(c)), c)
        let mtr = WatchWorkoutMetrics(uid: "u", heartRate: 130, activeEnergy: 88, isPaused: true, sentAt: t0)
        XCTAssertEqual(WatchCoding.decode(WatchWorkoutMetrics.self, from: WatchCoding.encode(mtr)), mtr)
        // 结果：可选字段缺省也能解码
        let minimal = #"{"uid":"u","activeEnergyKcal":12.5,"startedAt":1800000000,"endedAt":1800000600}"#.data(using: .utf8)
        let r = try XCTUnwrap(WatchCoding.decode(WatchWorkoutResult.self, from: minimal))
        XCTAssertNil(r.healthWorkoutUUID)
        XCTAssertNil(r.averageHeartRate)
        XCTAssertNil(r.discarded)
        XCTAssertNil(r.failure)
        // 新键与旧键不冲突（旧版本按键名分派，不认识就忽略）
        let keys = [PhoneWorkoutControl.key, WatchWorkoutMetrics.key, WatchWorkoutResult.key]
        let existing = [PhoneLive.stateKey, PhoneLive.endedKey, PhoneLive.commandKey, WatchLiveState.key, WatchLiveState.endedKey,
                        WatchLiveCommand.key, WatchFinishedSession.userInfoKey, WatchSyncRequest.key, WatchPlanPayload.contextKey]
        XCTAssertTrue(Set(keys).isDisjoint(with: existing))
        XCTAssertEqual(Set(keys).count, 3)
    }

    func testPhoneStateCarriesMeasureRequest() {
        let s = WorkoutSession(title: "上肢", exercises: [SessionExercise(exercise: ExerciseLibrary.named("卧推")!)])
        let plain = PhoneSessionBridge.state(session: s, exercises: s.exercises, restEnd: nil, restTotal: 90, heartRate: 0, energy: 0, previous: [:])
        XCTAssertNil(plain.watchMeasure)
        let req = PhoneSessionBridge.state(session: s, exercises: s.exercises, restEnd: nil, restTotal: 90, heartRate: 0, energy: 0,
                                           previous: [:], watchMeasure: (HKWorkoutActivityType.functionalStrengthTraining.rawValue, true))
        XCTAssertEqual(req.watchMeasure, true)
        XCTAssertEqual(req.activityTypeRaw, HKWorkoutActivityType.functionalStrengthTraining.rawValue)
    }

    // MARK: 手表端规则

    private func phoneState(_ uid: String, measure: Bool = true, paused: Bool = false, origin: LiveOrigin = .phone) -> WatchLiveState {
        var s = WatchLiveState(uid: uid, title: "", startedAt: t0, elapsed: 0, sentAt: t0, heartRate: 0, activeEnergy: 0, exercises: [],
                               current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: paused, origin: origin)
        if measure { s.applyWatchMeasure((HKWorkoutActivityType.traditionalStrengthTraining.rawValue, true)) }
        return s
    }

    func testWatchStartRules() {
        XCTAssertTrue(PhoneWorkoutRules.shouldStart(state: phoneState("a"), boundUID: nil, workoutRunning: false, ownSessionActive: false, finished: []))
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: phoneState("a", measure: false), boundUID: nil, workoutRunning: false, ownSessionActive: false, finished: []),
                       "iPhone 没请求（设置关闭 / 没启动）")
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: phoneState("a"), boundUID: nil, workoutRunning: false, ownSessionActive: true, finished: []),
                       "手表自己的训练进行中不打扰")
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: phoneState("a"), boundUID: "a", workoutRunning: true, ownSessionActive: false, finished: []),
                       "已在测量")
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: phoneState("a"), boundUID: nil, workoutRunning: false, ownSessionActive: false, finished: ["a"]),
                       "已结束的不再开始（迟到的状态）")
        XCTAssertFalse(PhoneWorkoutRules.shouldStart(state: phoneState("a", origin: .watch), boundUID: nil, workoutRunning: false, ownSessionActive: false, finished: []))
    }

    func testWatchBindAndLaunchRules() {
        XCTAssertTrue(PhoneWorkoutRules.shouldBind(state: phoneState("a"), boundUID: nil, pendingBind: true, finished: []))
        XCTAssertFalse(PhoneWorkoutRules.shouldBind(state: phoneState("a"), boundUID: nil, pendingBind: false, finished: []))
        XCTAssertFalse(PhoneWorkoutRules.shouldBind(state: phoneState("a"), boundUID: "b", pendingBind: true, finished: []))
        XCTAssertFalse(PhoneWorkoutRules.shouldBind(state: phoneState("a", measure: false), boundUID: nil, pendingBind: true, finished: []))
        XCTAssertTrue(PhoneWorkoutRules.acceptsLaunch(ownSessionActive: false, workoutRunning: false))
        XCTAssertFalse(PhoneWorkoutRules.acceptsLaunch(ownSessionActive: true, workoutRunning: false))
        XCTAssertFalse(PhoneWorkoutRules.acceptsLaunch(ownSessionActive: false, workoutRunning: true))
    }

    func testPauseFollowsPhoneChangesOnly() {
        // 第一份状态只记下来
        XCTAssertNil(PhoneWorkoutRules.pauseTarget(phonePaused: true, lastPhonePaused: nil, workoutPaused: false))
        // iPhone 暂停了 → 手表暂停；继续 → 手表继续
        XCTAssertEqual(PhoneWorkoutRules.pauseTarget(phonePaused: true, lastPhonePaused: false, workoutPaused: false), true)
        XCTAssertEqual(PhoneWorkoutRules.pauseTarget(phonePaused: false, lastPhonePaused: true, workoutPaused: true), false)
        // iPhone 没变（力量训练 iPhone 上一直是未暂停）：手表上自己按的暂停不被覆盖
        XCTAssertNil(PhoneWorkoutRules.pauseTarget(phonePaused: false, lastPhonePaused: false, workoutPaused: true))
    }

    // MARK: 手表上结束、iPhone 训练页没打开

    private func bridgeContainer() throws -> ModelContainer {
        try ModelContainer(for: UserProfile.self, WorkoutSession.self, WorkoutRecord.self, WorkoutPlan.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// 等异步收尾完成（最多 timeout 秒）
    private func waitUntil(_ timeout: TimeInterval = 10, _ done: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done(), Date.now < deadline { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// 以前训练页没打开时手表的「结束」被忽略：手表结束了、iPhone 还在计时。现在在后台结束并保存
    func testWatchFinishEndsPhoneSessionWhenPageClosed() async throws {
        let c = try bridgeContainer()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let s = doneSession(ctx)
        let bridge = PhoneSessionBridge.shared
        let (oldContainer, oldHandler) = (bridge.container, bridge.handler)
        defer { bridge.container = oldContainer; bridge.handler = oldHandler }
        bridge.container = c
        bridge.handler = nil
        _ = bridge.handle(.finish, uid: s.uid)
        await waitUntil { !s.isActive }
        XCTAssertFalse(s.isActive, "手表上结束后 iPhone 上的训练也要结束")
        let records = try ctx.fetch(FetchDescriptor<WorkoutRecord>())
        XCTAssertEqual(records.filter { $0.sessionUID == s.uid }.count, 1, "生成一条运动记录")
    }

    /// 别的训练的「结束」（uid 不符）不结束当前训练
    func testWatchFinishForOtherSessionIgnored() async throws {
        let c = try bridgeContainer()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let s = doneSession(ctx)
        let bridge = PhoneSessionBridge.shared
        let (oldContainer, oldHandler) = (bridge.container, bridge.handler)
        defer { bridge.container = oldContainer; bridge.handler = oldHandler }
        bridge.container = c
        bridge.handler = nil
        _ = bridge.handle(.finish, uid: "another")
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(s.isActive)
    }
}
