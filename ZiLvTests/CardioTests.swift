import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

/// 有氧按项目配置、室内 / 户外自动判断、距离保存 / 覆盖、一组计时同步
@MainActor
final class CardioTests: XCTestCase {

    // MARK: 项目表

    func testActivityRawValuesMatchHealthKit() {
        XCTAssertEqual(CardioActivityRaw.running, HKWorkoutActivityType.running.rawValue)
        XCTAssertEqual(CardioActivityRaw.walking, HKWorkoutActivityType.walking.rawValue)
        XCTAssertEqual(CardioActivityRaw.hiking, HKWorkoutActivityType.hiking.rawValue)
        XCTAssertEqual(CardioActivityRaw.cycling, HKWorkoutActivityType.cycling.rawValue)
        XCTAssertEqual(CardioActivityRaw.elliptical, HKWorkoutActivityType.elliptical.rawValue)
        XCTAssertEqual(CardioActivityRaw.rowing, HKWorkoutActivityType.rowing.rawValue)
        XCTAssertEqual(CardioActivityRaw.stairClimbing, HKWorkoutActivityType.stairClimbing.rawValue)
        XCTAssertEqual(CardioActivityRaw.jumpRope, HKWorkoutActivityType.jumpRope.rawValue)
        XCTAssertEqual(CardioActivityRaw.hiit, HKWorkoutActivityType.highIntensityIntervalTraining.rawValue)
        XCTAssertEqual(CardioActivityRaw.cardioDance, HKWorkoutActivityType.cardioDance.rawValue)
        XCTAssertEqual(CardioActivityRaw.swimming, HKWorkoutActivityType.swimming.rawValue)
    }

    func testProfilesPerActivityAndVariant() throws {
        let run = try XCTUnwrap(CardioProfiles.profile(activityRaw: CardioActivityRaw.running))
        XCTAssertEqual(run.variants.map(\.name), ["户外", "室内", "越野"])
        let out = try XCTUnwrap(run.variant(named: "户外")), inside = try XCTUnwrap(run.variant(named: "室内"))
        XCTAssertFalse(out.indoor)
        XCTAssertEqual(out.distance, .gps)
        XCTAssertEqual(out.primary.first, .distance, "户外跑步主显示距离")
        XCTAssertTrue(inside.indoor)
        XCTAssertEqual(inside.distance, .estimated, "室内跑步距离由手表估算")
        XCTAssertEqual(inside.primary.first, .time, "室内以计时为主")
        XCTAssertTrue(inside.fields.contains(.distance), "结束时可改为跑步机里程")
        XCTAssertEqual(run.variant(named: "越野")?.primary.contains(.ascent), true)
        XCTAssertEqual(run.displayName(inside), "跑步 · 室内")
        let bike = try XCTUnwrap(CardioProfiles.profile(activityRaw: CardioActivityRaw.cycling))
        XCTAssertEqual(bike.name, "骑行")
        XCTAssertEqual(bike.variant(named: "室内")?.distance, CardioProfile.DistanceMode.none)
        XCTAssertEqual(bike.variant(named: "户外")?.primary.prefix(2), [.distance, .speed])
        let hike = try XCTUnwrap(CardioProfiles.profile(activityRaw: CardioActivityRaw.hiking))
        XCTAssertFalse(hike.hasVariants)
        XCTAssertFalse(hike.variants[0].indoor, "徒步只有户外")
        for raw in [CardioActivityRaw.elliptical, CardioActivityRaw.rowing, CardioActivityRaw.stairClimbing, CardioActivityRaw.jumpRope, CardioActivityRaw.hiit] {
            let p = try XCTUnwrap(CardioProfiles.profile(activityRaw: raw))
            XCTAssertFalse(p.hasVariants)
            XCTAssertTrue(p.variants[0].indoor)
            XCTAssertEqual(p.variants[0].distance, .none, "\(p.name) 手表没有可靠距离")
            XCTAssertEqual(p.variants[0].primary.first, .time, "\(p.name) 以计时为主")
        }
        // 项目名都在动作库里；变体都在动作库的变体表里（和力量训练同一套变体机制）
        for p in CardioProfiles.all {
            XCTAssertNotNil(ExerciseLibrary.named(p.name), p.name)
            for v in p.variants { if let n = v.name { XCTAssertTrue(ExerciseLibrary.builtinVariants(of: p.name).contains(n), "\(p.name) 没有变体 \(n)") } }
        }
        XCTAssertEqual(ExerciseLibrary.resolve("室内跑步"), ExerciseRef(base: "跑步", variant: "室内"))
        XCTAssertEqual(ExerciseLibrary.resolve("越野跑"), ExerciseRef(base: "跑步", variant: "越野"))
        XCTAssertEqual(ExerciseLibrary.resolve("骑行台"), ExerciseRef(base: "骑行", variant: "室内"))
    }

    func testVariantDecidesLocation() {
        XCTAssertEqual(CardioProfiles.indoor(base: "跑步", variant: "室内"), true)
        XCTAssertEqual(CardioProfiles.indoor(base: "跑步", variant: "越野"), false)
        XCTAssertEqual(CardioProfiles.indoor(base: "骑行", variant: "户外"), false)
        XCTAssertEqual(CardioProfiles.indoor(base: "快走", variant: "跑步机"), true, "旧变体「跑步机」算室内")
        XCTAssertNil(CardioProfiles.indoor(base: "跑步", variant: nil), "没选变体：不猜")
        XCTAssertEqual(CardioProfiles.indoor(base: "动感单车", variant: nil), true)
        XCTAssertNil(CardioProfiles.indoor(base: "卧推", variant: "宽距"))
        var e = SessionExercise(exercise: ExerciseLibrary.named("跑步")!)
        XCTAssertNil(SessionStore.variantIndoor([e]))
        e.setVariant("户外")
        XCTAssertEqual(SessionStore.variantIndoor([e]), false)
    }

    func testRememberLastVariant() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "cardio-test-\(UUID().uuidString)"))
        let run = CardioProfiles.profile(activityRaw: CardioActivityRaw.running)!
        XCTAssertEqual(CardioProfiles.lastVariant(of: run, defaults: d).name, "户外", "没选过用表里的第一个")
        CardioProfiles.remember(run.variant(named: "室内")!, of: run, defaults: d)
        XCTAssertEqual(CardioProfiles.lastVariant(of: run, defaults: d).name, "室内")
        d.set("不存在", forKey: CardioProfiles.lastVariantKey(run.activityRaw))
        XCTAssertEqual(CardioProfiles.lastVariant(of: run, defaults: d).name, "户外", "旧的 / 无效值回到默认")
    }

    func testFieldParsingKeepsEmptyAsNil() {
        XCTAssertNil(CardioField.distance.parse(""), "没填 = 不记录")
        XCTAssertNil(CardioField.distance.parse("  "))
        XCTAssertNil(CardioField.distance.parse("0"), "0 公里不当作有效距离")
        XCTAssertNil(CardioField.distance.parse("abc"))
        XCTAssertEqual(CardioField.distance.parse("5.2"), 5.2)
        XCTAssertEqual(CardioField.distance.parse("5，2"), 5.2)
        XCTAssertEqual(CardioField.incline.parse("0"), 0, "坡度 0% 是有效值")
        XCTAssertNil(CardioField.resistance.parse("1000"))
    }

    func testDisplayNames() {
        XCTAssertEqual(LocationNaming.displayName("跑步", indoor: true), "跑步 · 室内")
        XCTAssertEqual(LocationNaming.displayName("跑步", indoor: false), "跑步 · 户外")
        XCTAssertEqual(LocationNaming.displayName("跑步", variant: "越野", indoor: false), "跑步 · 越野")
        XCTAssertEqual(LocationNaming.displayName("快走", indoor: true), "快走 · 室内")
        XCTAssertEqual(LocationNaming.displayName("跑步", indoor: nil), "跑步", "旧数据不加")
        XCTAssertEqual(LocationNaming.displayName("动感单车", indoor: true), "动感单车")
        XCTAssertEqual(LocationNaming.displayName("骑行（户外）", indoor: false), "骑行（户外）")
        XCTAssertEqual(LocationNaming.displayName("椭圆机", indoor: true), "椭圆机")
        XCTAssertEqual(LocationNaming.displayName("腿日", indoor: true), "腿日", "训练标题不加")
    }

    // MARK: 距离保存 / 覆盖

    func testFinalDistanceManualWins() {
        let a = CardioDistance.final(autoMeters: 4800, autoSource: .estimated, manualKm: 5.0)
        XCTAssertEqual(a.meters, 5000)
        XCTAssertEqual(a.source, .manual, "填了以用户为准")
        let b = CardioDistance.final(autoMeters: 4800, autoSource: .estimated, manualKm: nil)
        XCTAssertEqual(b.meters, 4800)
        XCTAssertEqual(b.source, .estimated, "没填用估算并标估算")
        let c = CardioDistance.final(autoMeters: nil, autoSource: nil, manualKm: nil)
        XCTAssertNil(c.meters, "都没有 = nil，不是 0")
        XCTAssertNil(c.source)
        let d = CardioDistance.final(autoMeters: 0, autoSource: .estimated, manualKm: nil)
        XCTAssertNil(d.meters, "估算为 0（没测到）不当作距离")
        XCTAssertEqual(CardioDistance.autoSource(indoor: true, mode: .estimated), .estimated)
        XCTAssertEqual(CardioDistance.autoSource(indoor: false, mode: .gps), .gps)
        XCTAssertNil(CardioDistance.autoSource(indoor: true, mode: .none))
    }

    func testSessionDistanceFromSetsOrWatch() {
        let watch = MeasuredWorkout(calories: 300, healthWorkoutID: nil, source: .watch, distanceM: 4800, indoor: true)
        let a = WorkoutMeasurement.distance(setKm: 0, measured: watch)
        XCTAssertEqual(a?.km, 4.8)
        XCTAssertEqual(a?.source, .estimated)
        let b = WorkoutMeasurement.distance(setKm: 5, measured: watch)
        XCTAssertEqual(b?.km, 5)
        XCTAssertEqual(b?.source, .manual, "组里填的距离优先")
        XCTAssertNil(WorkoutMeasurement.distance(setKm: 0, measured: nil))
        let outdoor = MeasuredWorkout(calories: 300, healthWorkoutID: nil, source: .watch, distanceM: 6000, indoor: false)
        XCTAssertEqual(WorkoutMeasurement.distance(setKm: 0, measured: outdoor)?.source, .gps)
    }

    func testWatchResultCarriesDistance() {
        let r = WatchWorkoutResult(uid: "u", healthWorkoutUUID: UUID().uuidString, activeEnergyKcal: 200, startedAt: .now,
                                   endedAt: .now, distanceM: 3000, indoor: true)
        let back = WatchCoding.decode(WatchWorkoutResult.self, from: WatchCoding.encode(r))
        XCTAssertEqual(back?.measured?.distanceM, 3000)
        XCTAssertEqual(back?.measured?.indoor, true)
    }

    /// 容器留到测试进程结束：结束训练时写入「健康」的后台任务可能在测试结束后才访问记录
    private static var keep: [ModelContainer] = []

    private func container() throws -> ModelContainer {
        let c = try ModelContainer(for: UserProfile.self, WorkoutRecord.self, WorkoutPlan.self, WorkoutSession.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.keep.append(c)
        return c
    }

    private func result(uid: String, distance: Double, source: DistanceSource?, auto: Double? = nil,
                        indoor: Bool?, name: String = "跑步", variant: String? = nil, extras: [String: Double]? = nil) -> WatchOutdoorResult {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var o = WatchOutdoorResult(uid: uid, activityName: name, routeID: nil, routeName: nil, start: start,
                                   end: start.addingTimeInterval(1800), movingSeconds: 0, distanceM: distance, ascentM: 0, descentM: 0,
                                   activeEnergyKcal: 280, averageHeartRate: 140, track: [], healthWorkoutID: nil)
        o.indoor = indoor
        o.distanceSource = source
        o.autoDistanceM = auto
        o.extras = extras
        o.variant = variant
        return o
    }

    func testReceiveIndoorRunWithEstimatedDistance() throws {
        let c = try container()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let o = result(uid: "in1", distance: 4800, source: .estimated, indoor: true, variant: "室内")
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchOutdoorResult.self, from: WatchCoding.encode(o)))
        WatchSync.shared.receiveOutdoor(decoded, context: ctx)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == "in1" })
        XCTAssertEqual(r.indoor, true)
        XCTAssertEqual(r.variant, "室内")
        XCTAssertEqual(r.displayName, "跑步 · 室内")
        XCTAssertEqual(r.distanceKm, 4.8, accuracy: 0.001)
        XCTAssertEqual(r.distanceSource, .estimated)
        XCTAssertEqual(r.distanceText, "4.80 km（估算）")
        XCTAssertTrue(r.track.isEmpty)
        XCTAssertEqual(r.calories, 280)
    }

    func testReceiveIndoorRunWithManualTreadmillDistance() throws {
        let c = try container()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let o = result(uid: "in2", distance: 5000, source: .manual, auto: 4800, indoor: true, extras: ["incline": 2])
        WatchSync.shared.receiveOutdoor(o, context: ctx)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == "in2" })
        XCTAssertEqual(r.distanceKm, 5, accuracy: 0.001, "以用户填的为准")
        XCTAssertEqual(r.distanceSource, .manual)
        XCTAssertEqual(r.distanceText, "5.00 km")
        XCTAssertTrue(r.note.contains("手动填写"))
        XCTAssertTrue(r.note.contains("4.80"), "保留手表估算作参考")
        XCTAssertTrue(r.note.contains("坡度 2 %"))
    }

    func testReceiveEllipticalWithoutDistance() throws {
        let c = try container()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let o = result(uid: "el1", distance: 0, source: nil, indoor: true, name: "椭圆机")
        WatchSync.shared.receiveOutdoor(o, context: ctx)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == "el1" })
        XCTAssertEqual(r.distanceKm, 0)
        XCTAssertNil(r.distanceSource, "没有距离 = nil")
        XCTAssertNil(r.distanceText)
        XCTAssertNil(r.indoor, "椭圆机没有室内户外之分")
        XCTAssertEqual(r.displayName, "椭圆机")
    }

    func testReceiveOutdoorRunMarkedOutdoorGPS() throws {
        let c = try container()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        let o = result(uid: "out1", distance: 6000, source: .gps, indoor: false)
        WatchSync.shared.receiveOutdoor(o, context: ctx)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == "out1" })
        XCTAssertEqual(r.displayName, "跑步 · 户外", "旧版手表没带变体：按室内户外补上")
        XCTAssertEqual(r.distanceSource, .gps)
        XCTAssertEqual(r.distanceText, "6.00 km")
    }

    func testOldWatchResultStillDecodes() throws {
        // 旧版手表没有新字段
        let json = #"{"uid":"x","activityName":"徒步登山","start":0,"end":60,"movingSeconds":0,"distanceM":100,"ascentM":0,"descentM":0,"activeEnergyKcal":0,"track":[]}"#
        let o = try JSONDecoder().decode(WatchOutdoorResult.self, from: Data(json.utf8))
        XCTAssertNil(o.indoor)
        XCTAssertNil(o.distanceSource)
    }

    func testSessionFinishUsesWatchDistanceForIndoorRun() throws {
        let c = try container()
        let ctx = c.mainContext
        var e = SessionExercise(exercise: ExerciseLibrary.named("跑步")!, sets: [WorkoutSet(seconds: 1800)])
        e.sets[0].done = true
        let s = WorkoutSession(title: "跑步", exercises: [e], startedAt: .now.addingTimeInterval(-1900))
        s.activityTypeRaw = Int(HKWorkoutActivityType.running.rawValue)
        s.indoor = true
        ctx.insert(s)
        let measured = MeasuredWorkout(calories: 300, healthWorkoutID: nil, source: .watch, distanceM: 5100, indoor: true)
        _ = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: HealthKitManager.shared, measured: measured)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == s.uid })
        XCTAssertEqual(r.distanceKm, 5.1, accuracy: 0.001)
        XCTAssertEqual(r.distanceSource, .estimated)
        XCTAssertEqual(r.indoor, true)
        XCTAssertEqual(r.displayName, "跑步 · 室内")
    }

    func testSessionVariantDecidesIndoor() throws {
        let c = try container()
        let ctx = c.mainContext
        var e = SessionExercise(exercise: ExerciseLibrary.named("骑行")!, sets: [WorkoutSet(seconds: 2400)])
        e.setVariant("户外")
        e.sets[0].done = true
        let s = WorkoutSession(title: "骑行", exercises: [e], startedAt: .now.addingTimeInterval(-2500))
        s.indoor = true   // 训练页的旧开关：变体优先
        ctx.insert(s)
        _ = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: HealthKitManager.shared)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == s.uid })
        XCTAssertEqual(r.indoor, false)
        XCTAssertNil(r.distanceSource, "没填距离也没测到：没有距离")
        XCTAssertEqual(r.distanceKm, 0)
    }

    // MARK: 有氧距离不预填

    func testDistanceTimeSetsDoNotCarryPreviousDistance() {
        let pe = WatchPlanExercise(name: "跑步", recordType: .distanceTime, sets: 1, reps: 0, seconds: 1800, restSeconds: 0, met: 9.8,
                                   isStrength: false, healthActivityRaw: 37, prescription: "")
        var prev = WatchSetDTO()
        prev.distanceKm = 5
        prev.seconds = 1700
        let sets = pe.initialSets(previous: [prev])
        XCTAssertEqual(sets.first?.distanceKm, 0, "距离起始为空，不给建议值")
        XCTAssertEqual(sets.first?.seconds, 1800, "按计划时长")
    }

    // MARK: 计时同步

    func testSetTimerSyncRoundTripAndLocate() throws {
        let id = UUID()
        var st = SetTimerState(mode: .countDown, target: 60)
        st.start(at: Date(timeIntervalSince1970: 1000))
        let t = SetTimerSync(exercise: 0, set: 1, setID: id, state: st)
        var live = WatchLiveState(uid: "p", title: "t", startedAt: .now, elapsed: 0, sentAt: .now, heartRate: 0, activeEnergy: 0,
                                  exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: false)
        live.setTimer = t
        let back = try XCTUnwrap(WatchCoding.decode(WatchLiveState.self, from: WatchCoding.encode(live)))
        XCTAssertEqual(back.setTimer, t, "同一个开始时间：两台设备显示同一个计时")
        XCTAssertEqual(back.setTimer?.state.remaining(at: Date(timeIntervalSince1970: 1020)), 40)
        let cmd = try XCTUnwrap(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(WatchLiveCommand.setTimer(t))))
        XCTAssertEqual(cmd, .setTimer(t))
        XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(WatchLiveCommand.finishTimer)), .finishTimer)

        // 按组 id 找（动作顺序变了也对）
        var a = WatchSetDTO(); a.id = UUID()
        var b = WatchSetDTO(); b.id = id
        let list = [WatchFinishedExercise(name: "平板支撑", recordType: .time, restSeconds: 60, sets: [a]),
                    WatchFinishedExercise(name: "跑步", recordType: .distanceTime, restSeconds: 0, sets: [b])]
        XCTAssertTrue(SetTimerRules.locate(t, in: list)! == (1, 0))
        var gone = t; gone.setID = UUID()
        XCTAssertNil(SetTimerRules.locate(gone, in: list), "这组被删了：不记到别的组")
    }

    func testFinishTimerFromWatchRecordsIntoPhoneSet() {
        var e = SessionExercise(exercise: ExerciseLibrary.named("平板支撑")!, sets: [WorkoutSet(), WorkoutSet()])
        e.restSeconds = 45
        var list = [e]
        let id = list[0].sets[1].id
        var st = SetTimerState(mode: .countUp, target: 60)
        st.start(at: .now.addingTimeInterval(-42))
        // 手表开始了计时（iPhone 上的训练）
        _ = PhoneSessionBridge.shared.handle(.setTimer(SetTimerSync(exercise: 0, set: 1, setID: id, state: st)))
        XCTAssertEqual(PhoneSessionBridge.shared.setTimer?.setID, id)
        var end: Date?, total = 0.0, sw = false
        PhoneSessionBridge.apply(.finishTimer, to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertNil(PhoneSessionBridge.shared.setTimer)
        XCTAssertEqual(list[0].sets[1].seconds, 42, accuracy: 1)
        XCTAssertTrue(list[0].sets[1].done)
        XCTAssertFalse(list[0].sets[0].done)
        XCTAssertEqual(total, 45, "完成这组后开始组间休息")
        XCTAssertNotNil(end)
        // 再结束一次（重复送达）不会重复记录
        PhoneSessionBridge.apply(.finishTimer, to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertEqual(list[0].sets[1].seconds, 42, accuracy: 1)
    }

    func testPhoneStatePublishesTimer() {
        let s = WorkoutSession(title: "核心", exercises: [], startedAt: .now)
        var st = SetTimerState(mode: .countUp, target: 0)
        st.start()
        let t = SetTimerSync(exercise: 0, set: 0, setID: UUID(), state: st)
        let live = PhoneSessionBridge.state(session: s, exercises: [], restEnd: nil, restTotal: 0, heartRate: 0, energy: 0,
                                            previous: [:], setTimer: t)
        XCTAssertEqual(live.setTimer, t)
    }

    // MARK: 计时类：倒计时加时、到点继续记超出

    func testCardioGoalCountdownKeepsOvertime() {
        XCTAssertEqual(CardioGoal.display(elapsed: 125, target: nil), "02:05", "正计时")
        XCTAssertEqual(CardioGoal.display(elapsed: 1500, target: 1800), "05:00")
        XCTAssertTrue(CardioGoal.nearEnd(elapsed: 1750, target: 1800, warn: 60))
        XCTAssertFalse(CardioGoal.nearEnd(elapsed: 1700, target: 1800, warn: 60))
        XCTAssertFalse(CardioGoal.reached(elapsed: 1799, target: 1800))
        XCTAssertTrue(CardioGoal.reached(elapsed: 1800, target: 1800))
        XCTAssertEqual(CardioGoal.display(elapsed: 1865, target: 1800), "+01:05", "到点后显示超出，不丢时间")
        XCTAssertEqual(CardioGoal.overtime(elapsed: 1865, target: 1800), 65)
        XCTAssertEqual(CardioGoal.adjusted(1800, by: 300), 2100, "+5 分钟")
        XCTAssertEqual(CardioGoal.adjusted(120, by: -600), 60, "最少 1 分钟")
        XCTAssertNil(CardioGoal.adjusted(nil, by: 60), "正计时没有目标可加")
        XCTAssertFalse(CardioGoal.reached(elapsed: 99_999, target: nil))
    }

    func testAdjustTargetAndTimerAdjustSync() throws {
        let c = try XCTUnwrap(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(WatchLiveCommand.adjustTarget(300))))
        XCTAssertEqual(c, .adjustTarget(300))
        var o = OutdoorLive(activityName: "椭圆机", routeID: nil, routeName: nil, distanceM: 0, ascentM: 0, descentM: 0, altitude: nil,
                            speed: 0, fraction: nil, remainingM: nil, isOffRoute: false, lastEvent: nil, track: [])
        o.targetSeconds = 1800
        XCTAssertEqual(WatchCoding.decode(OutdoorLive.self, from: WatchCoding.encode(o))?.targetSeconds, 1800)
        // 一组倒计时加时：目标随计时同步
        var st = SetTimerState(mode: .countDown, target: 60)
        st.start(at: Date(timeIntervalSince1970: 0))
        st.adjust(by: 60)
        let t = SetTimerSync(exercise: 0, set: 0, setID: UUID(), state: st)
        XCTAssertEqual(t.state.remaining(at: Date(timeIntervalSince1970: 90)), 30)
    }

    // MARK: 游泳

    func testSwimProfileAndHealthKitValues() throws {
        let swim = try XCTUnwrap(CardioProfiles.profile(activityRaw: CardioActivityRaw.swimming))
        XCTAssertEqual(swim.name, "游泳")
        XCTAssertEqual(swim.variants.map(\.name), ["泳池", "开放水域"])
        XCTAssertEqual(swim.variant(named: "泳池")?.distance, .swim)
        XCTAssertTrue(swim.variant(named: "泳池")!.indoor, "泳池不开 GPS")
        XCTAssertFalse(swim.variant(named: "开放水域")!.indoor, "开放水域用 GPS")
        XCTAssertEqual(CardioDistance.autoSource(indoor: true, mode: .swim), .pool)
        XCTAssertEqual(CardioDistance.autoSource(indoor: false, mode: .swim), .gps)
        XCTAssertEqual(ExerciseLibrary.resolve("泳池游泳"), ExerciseRef(base: "游泳", variant: "泳池"))
        // 泳姿原始值与 HealthKit 一致
        XCTAssertEqual(SwimStroke.freestyle.rawValue, HKSwimmingStrokeStyle.freestyle.rawValue)
        XCTAssertEqual(SwimStroke.backstroke.rawValue, HKSwimmingStrokeStyle.backstroke.rawValue)
        XCTAssertEqual(SwimStroke.breaststroke.rawValue, HKSwimmingStrokeStyle.breaststroke.rawValue)
        XCTAssertEqual(SwimStroke.butterfly.rawValue, HKSwimmingStrokeStyle.butterfly.rawValue)
        XCTAssertEqual(SwimStroke.mixed.rawValue, HKSwimmingStrokeStyle.mixed.rawValue)
        XCTAssertEqual(SwimStroke.kickboard.rawValue, HKSwimmingStrokeStyle.kickboard.rawValue)
        XCTAssertEqual(PoolUnit.yard.meters, HKQuantity(unit: .yard(), doubleValue: 1).doubleValue(for: .meter()), accuracy: 1e-9)
    }

    func testPoolLengthRememberAndValidate() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "swim-test-\(UUID().uuidString)"))
        XCTAssertEqual(PoolLength.last(d), PoolLength(value: 25, unit: .meter), "没填过：25 米")
        PoolLength.remember(PoolLength(value: 25, unit: .yard), d)
        XCTAssertEqual(PoolLength.last(d), PoolLength(value: 25, unit: .yard))
        PoolLength.remember(PoolLength(value: 500, unit: .meter), d)
        XCTAssertEqual(PoolLength.last(d).value, 25, "无效长度不记")
        XCTAssertEqual(PoolLength(value: 25, unit: .yard).meters, 22.86, accuracy: 0.001)
    }

    func testSwimSummaryPaceSwolfAndStrokes() {
        let s = SwimSummary(pool: true, poolLength: PoolLength(value: 25, unit: .meter), distanceM: 1000, laps: 40, strokes: 720,
                            strokeLaps: [SwimStroke.freestyle.rawValue: 30, SwimStroke.breaststroke.rawValue: 10], seconds: 1200)
        XCTAssertEqual(s.pacePer100, 120, "1000 米 20 分钟 = 2:00 /100 米")
        XCTAssertEqual(s.paceText, "2:00 /100 米")
        XCTAssertEqual(s.swolf, 48, "每趟 30 秒 + 每趟 18 次划水")
        XCTAssertEqual(s.strokeText, "自由泳 30 趟，蛙泳 10 趟")
        XCTAssertTrue(s.noteLines.contains("趟数 40"))
        XCTAssertTrue(s.noteLines.first!.contains("泳池 25 米"))
        // 码泳池：配速按 100 码
        let y = SwimSummary(pool: true, poolLength: PoolLength(value: 25, unit: .yard), distanceM: 914.4, laps: 40, strokes: nil, seconds: 1000)
        XCTAssertEqual(y.pacePer100!, 100, accuracy: 0.01)
        XCTAssertNil(y.swolf, "没有划水次数算不了 SWOLF")
        // 开放水域：没有趟数和 SWOLF
        let o = SwimSummary(pool: false, poolLength: nil, distanceM: 1500, laps: nil, strokes: 900, seconds: 1800)
        XCTAssertNil(o.swolf)
        XCTAssertEqual(o.noteLines.first, "开放水域游泳")
        let empty = SwimSummary(pool: true, poolLength: PoolLength(value: 25, unit: .meter), distanceM: nil, laps: 0, strokes: nil, seconds: 60)
        XCTAssertNil(empty.pacePer100, "没有距离 = 没有配速（不是 0）")
    }

    func testReceivePoolSwim() throws {
        let c = try container()
        let ctx = c.mainContext
        ctx.insert(UserProfile())
        var o = result(uid: "sw1", distance: 1000, source: .pool, indoor: true, name: "游泳", variant: "泳池")
        o.swim = SwimSummary(pool: true, poolLength: PoolLength(value: 25, unit: .meter), distanceM: 1000, laps: 40, strokes: 720,
                             strokeLaps: [2: 40], seconds: 1200)
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchOutdoorResult.self, from: WatchCoding.encode(o)))
        WatchSync.shared.receiveOutdoor(decoded, context: ctx)
        let r = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutRecord>()).first { $0.sessionUID == "sw1" })
        XCTAssertEqual(r.displayName, "游泳 · 泳池")
        XCTAssertEqual(r.distanceKm, 1, accuracy: 0.001)
        XCTAssertEqual(r.distanceSource, .pool)
        XCTAssertEqual(r.distanceText, "1.00 km", "泳池距离不标估算")
        XCTAssertTrue(r.note.contains("趟数 40"))
        XCTAssertTrue(r.note.contains("自由泳 40 趟"))
        XCTAssertTrue(r.note.contains("SWOLF"))
    }

    override func tearDown() {
        PhoneSessionBridge.shared.updateSetTimer(nil)
        super.tearDown()
    }
}
