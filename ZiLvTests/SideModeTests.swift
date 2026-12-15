import XCTest
@testable import ZiLv

/// 四种左右记录方式：双侧、双手各一个、交替、逐边
@MainActor
final class SideModeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // 单位设置是全局的：别的测试留下的 lb 会改变这里的文字，先清成默认（kg）
        let d = UserDefaults.standard
        for k in [WeightUnit.trainingKey, WeightUnit.defaultsKey, WeightUnit.exerciseKey] { d.removeObject(forKey: k) }
        for k in d.dictionaryRepresentation().keys where k.hasPrefix(WeightUnit.equipmentKeyPrefix) { d.removeObject(forKey: k) }
        UserDefaults.standard.removeObject(forKey: SideModePrefs.key)
        UserDefaults.standard.removeObject(forKey: SideSwitchPrefs.key)
        WeightUnit.setTraining(.kg)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: SideModePrefs.key)
        UserDefaults.standard.removeObject(forKey: SideSwitchPrefs.key)
        super.tearDown()
    }

    private func ex(_ name: String, _ mode: SideMode, _ sets: [WorkoutSet]) -> SessionExercise {
        var e = SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: sets)
        e.sideMode = mode
        return e
    }

    private func session(_ daysAgo: Int, _ items: [SessionExercise]) -> WorkoutSession {
        let d = Date().addingTimeInterval(Double(-daysAgo) * 86400)
        let s = WorkoutSession(title: "t", exercises: items, startedAt: d)
        s.endedAt = d.addingTimeInterval(3600)
        return s
    }

    private func lb(_ v: Double, _ reps: Int, done: Bool = true) -> WorkoutSet {
        var s = WorkoutSet(reps: reps, done: done)
        s.setWeight(v, in: .lb)
        return s
    }

    // MARK: 默认方式

    func testLibraryDefaults() {
        let cases: [(String, SideMode)] = [
            ("卧推", .bilateral), ("深蹲", .bilateral), ("坐姿划船", .bilateral), ("高位下拉", .bilateral),
            ("哑铃推举", .dual), ("哑铃卧推", .dual), ("二头弯举", .dual), ("侧平举", .dual), ("锤式弯举", .dual),
            ("高脚杯深蹲", .bilateral), ("仰卧屈臂上拉", .bilateral), ("三头臂屈伸", .bilateral), ("壶铃摇摆", .bilateral),
            ("箭步走", .alternating), ("弓步蹲", .alternating),
            ("绳索侧平举", .sideBySide), ("哑铃划船", .sideBySide), ("保加利亚分腿蹲", .sideBySide), ("单臂牧师凳弯举", .sideBySide),
            ("单腿罗马尼亚硬拉", .sideBySide), ("侧平板支撑", .sideBySide),
        ]
        for (name, mode) in cases {
            XCTAssertEqual(ExerciseLibrary.named(name)?.sideMode(variant: nil), mode, name)
        }
    }

    func testVariantDefaults() throws {
        let curl = try XCTUnwrap(ExerciseLibrary.named("二头弯举"))
        XCTAssertEqual(curl.sideMode(variant: "交替"), .alternating)
        XCTAssertEqual(curl.sideMode(variant: "高脚杯"), .bilateral, "一个哑铃双手握")
        // 名称表里的变体全名
        for (n, m) in [("哑铃交替弯举", SideMode.alternating), ("单臂哑铃侧平举", .sideBySide), ("坐姿交替壶铃弯举", .alternating)] {
            let e = try XCTUnwrap(ExerciseLibrary.named(n)).withVariant(ExerciseLibrary.impliedVariant(n))
            XCTAssertEqual(SessionExercise(exercise: e).sideMode, m, n)
        }
        XCTAssertEqual(SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("哑铃保加利亚蹲"))).sideMode, .sideBySide)
        // 杠铃动作的「哑铃」变体 → 双手各一个
        XCTAssertEqual(try XCTUnwrap(ExerciseLibrary.named("仰卧臂屈伸")).sideMode(variant: "哑铃"), .dual)
        // 名字推断（自建动作）
        XCTAssertEqual(SideMode.infer(name: "交替哑铃弯举", equipment: "dumbbell"), .alternating)
        XCTAssertEqual(SideMode.infer(name: "单臂绳索划船", equipment: "cable"), .sideBySide)
        XCTAssertEqual(SideMode.infer(name: "哑铃耸肩", equipment: "dumbbell"), .dual)
        XCTAssertEqual(SideMode.infer(name: "双壶铃前蹲", equipment: "kettlebell"), .dual, "成对的壶铃")
        XCTAssertEqual(SideMode.infer(name: "壶铃硬拉", equipment: "kettlebell"), .bilateral)
        XCTAssertEqual(SideMode.infer(name: "器械推胸", equipment: "machine"), .bilateral)
    }

    func testChangingVariantFollowsDefaultUntilSetsDone() throws {
        var e = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("二头弯举")))
        XCTAssertEqual(e.sideMode, .dual)
        e.setVariant("交替")
        XCTAssertEqual(e.sideMode, .alternating)
        e.setVariant(nil)
        XCTAssertEqual(e.sideMode, .dual)
    }

    func testRememberedPerExercise() throws {
        let press = try XCTUnwrap(ExerciseLibrary.named("哑铃推举"))
        var e = SessionExercise(exercise: press)
        e.changeSideMode(.alternating)
        XCTAssertEqual(SideModePrefs.get("哑铃推举", variant: nil), .alternating)
        XCTAssertEqual(SessionExercise(exercise: press).sideMode, .alternating, "下次同一动作默认用记住的")
        XCTAssertEqual(PlanExercise(from: press).sideMode, .alternating, "计划没单独设也按记住的")
        XCTAssertEqual(SideModePrefs.all.keys.sorted(), ["哑铃推举"], "设置里列出")
        // 改回动作库默认：不再记
        e.changeSideMode(.dual)
        XCTAssertNil(SideModePrefs.get("哑铃推举", variant: nil))
        XCTAssertTrue(SideModePrefs.all.isEmpty)
        // 变体分开记
        var curl = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("二头弯举")).withVariant("坐姿"))
        curl.changeSideMode(.sideBySide)
        XCTAssertEqual(SideModePrefs.all.keys.sorted(), ["二头弯举 · 坐姿"])
        XCTAssertEqual(try XCTUnwrap(ExerciseLibrary.named("二头弯举")).sideMode(variant: nil), .dual)
    }

    func testCustomExerciseDefaultMigratesFromUnilateralFlag() {
        let c = CustomExercise(name: "我的划船", category: .strength, met: 4, muscles: [])
        c.equipmentRaw = Equipment.dumbbell.rawValue
        XCTAssertNil(c.sideModeDefault)
        XCTAssertEqual(c.asExercise.baseSideMode, .dual, "没指定：按器械推断")
        c.unilateralDefault = true   // 旧版数据
        XCTAssertEqual(c.sideModeDefault, .sideBySide)
        XCTAssertEqual(c.asExercise.baseSideMode, .sideBySide)
        let c2 = CustomExercise(name: "单臂推", category: .strength, met: 4, muscles: [])
        c2.unilateralDefault = false   // 旧版明确选了「否」：名字带单臂也不按逐边
        XCTAssertEqual(c2.asExercise.baseSideMode, .bilateral)
        c2.sideModeDefault = .alternating
        XCTAssertEqual(c2.sideModeRaw, "alt")
        XCTAssertEqual(c2.unilateralDefault, true, "旧版本看到的开关")
        XCTAssertEqual(c2.asExercise.baseSideMode, .alternating)
    }

    // MARK: 迁移

    func testOldSessionDataMigrates() throws {
        func decoded(_ e: SessionExercise, removing keys: [String]) throws -> SessionExercise {
            var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
            for k in keys { dict.removeValue(forKey: k) }
            return try JSONDecoder().decode(SessionExercise.self, from: JSONSerialization.data(withJSONObject: dict))
        }
        // 旧的单侧开关 → 逐边
        var uni = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("哑铃推举")),
                                  sets: [WorkoutSet(weight: 12, reps: 10, done: true)])
        uni.sideModeRaw = nil; uni.unilateralRaw = true
        XCTAssertEqual(try decoded(uni, removing: ["sideModeRaw"]).sideMode, .sideBySide)
        // 没有开关但组里有右侧数据 → 逐边，显示不变
        var sided = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("卧推")),
                                    sets: [WorkoutSet(weight: 20, reps: 10, done: true, rightReps: 8)])
        sided.sideModeRaw = nil; sided.unilateralRaw = nil
        let s2 = try decoded(sided, removing: ["sideModeRaw", "unilateralRaw"])
        XCTAssertEqual(s2.sideMode, .sideBySide)
        XCTAssertEqual(s2.summary(s2.sets[0]), "20kg×左10/右8")
        XCTAssertEqual(s2.volume, 360)
        // 旧的哑铃动作（没开关、没右侧）：仍按双侧，容量不变
        var old = SessionExercise(exercise: try XCTUnwrap(ExerciseLibrary.named("哑铃推举")),
                                  sets: [WorkoutSet(weight: 24, reps: 10, done: true)])
        old.sideModeRaw = nil; old.unilateralRaw = nil
        let s3 = try decoded(old, removing: ["sideModeRaw", "unilateralRaw"])
        XCTAssertEqual(s3.sideMode, .bilateral)
        XCTAssertEqual(s3.volume, 240)
        // 旧组没有 leftDone 键
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"working","weight":60,"reps":8,"seconds":0,"distanceKm":0,"done":true}"#
        XCTAssertNil(try JSONDecoder().decode(WorkoutSet.self, from: Data(json.utf8)).leftDone)
    }

    func testOldPlansMigrate() throws {
        let press = try XCTUnwrap(ExerciseLibrary.named("哑铃推举"))
        var pe = PlanExercise(from: press)
        pe.unilateralRaw = true
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pe)) as? [String: Any])
        dict.removeValue(forKey: "sideModeRaw")
        let old = try JSONDecoder().decode(PlanExercise.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertEqual(old.sideMode, .sideBySide)
        XCTAssertTrue(old.isUnilateral)
        pe.unilateralRaw = false
        XCTAssertEqual(pe.sideMode, .bilateral, "旧版明确关掉")
        pe.unilateralRaw = nil
        XCTAssertEqual(pe.sideMode, .dual, "没设：按动作库默认")
        pe.sideMode = .alternating
        XCTAssertEqual(pe.sideModeRaw, "alt")
        XCTAssertEqual(pe.unilateralRaw, true, "旧版本看到的开关")
        // 计划 → 训练带上方式
        pe.sets = 2; pe.reps = "12"
        XCTAssertEqual(PlanSessionBuilder.exercises(from: [pe], sessions: [])[0].sideMode, .alternating)
        var legacy = PlanExercise(from: press); legacy.unilateralRaw = true; legacy.sets = 2; legacy.reps = "10"
        XCTAssertEqual(PlanSessionBuilder.exercises(from: [legacy], sessions: [])[0].sideMode, .sideBySide)
    }

    // MARK: 容量 / 1RM / 左右差距

    func testVolumePerMode() {
        XCTAssertEqual(ex("卧推", .bilateral, [WorkoutSet(weight: 60, reps: 8, done: true)]).volume, 480)
        XCTAssertEqual(ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10, done: true)]).volume, 250, "每手 × 2 × 次数")
        XCTAssertEqual(ex("哑铃卧推", .dual, [WorkoutSet(weight: 20, reps: 10, done: true, rightWeight: 17.5)]).volume, 375, "左右手不同")
        XCTAssertEqual(ex("二头弯举", .alternating, [WorkoutSet(weight: 10, reps: 12, done: true, rightReps: 11)]).volume, 230)
        XCTAssertEqual(ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12, done: true, rightWeight: 5, rightReps: 12)]).volume, 150)
        XCTAssertEqual(ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12, done: true)]).volume, 180, "只记了一行按两侧")
        XCTAssertEqual(ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10)]).volume, 0, "没完成不计")
        // 手表数据同样按方式
        var fe = WatchFinishedExercise(name: "哑铃推举", recordType: .weightReps, restSeconds: 60,
                                       sets: [WatchSetDTO(weight: 12.5, reps: 10, done: true)])
        fe.sideMode = .dual
        XCTAssertEqual(fe.volume, 250)
        // 一次训练的总容量
        let s = WorkoutSession(exercises: [ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10, done: true)]),
                                           ex("卧推", .bilateral, [WorkoutSet(weight: 60, reps: 8, done: true)])])
        XCTAssertEqual(s.totalVolume, 730)
    }

    func testOneRepMaxAndBalancePerMode() {
        // 双手各一个：1RM 按每手重量
        let dual = WorkoutSet(weight: 12.5, reps: 10, done: true)
        XCTAssertEqual(dual.estimated1RM, 12.5 * (1 + 10.0 / 30), accuracy: 0.001)
        XCTAssertNil(ex("哑铃推举", .dual, [dual]).sideBalance, "没展开：不算左右")
        // 展开左右手：每侧 1RM、左右差距（按容量）
        let split = ex("哑铃卧推", .dual, [WorkoutSet(weight: 20, reps: 10, done: true, rightWeight: 17.5)])
        let b = try! XCTUnwrap(split.sideBalance)
        XCTAssertTrue(b.byVolume)
        XCTAssertEqual(b.weaker, .right)
        let bests = try! XCTUnwrap(SideBests.of([split]))
        XCTAssertGreaterThan(bests.left, bests.right)
        XCTAssertEqual(bests.right, 17.5 * (1 + 10.0 / 30), accuracy: 0.001)
        // 交替：每边次数
        let alt = ex("二头弯举", .alternating, [WorkoutSet(weight: 10, reps: 12, done: true, rightReps: 10)])
        XCTAssertEqual(alt.sideBalance?.text, "右侧少 2 次")
        XCTAssertEqual(SideBests.of([alt])?.right ?? 0, 10 * (1 + 10.0 / 30), accuracy: 0.001)
        // 逐边
        let side = ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 10, done: true, rightReps: 12)])
        XCTAssertEqual(side.sideBalance?.weaker, .left)
    }

    func testSummariesAndNames() {
        let d = ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10, done: true)])
        XCTAssertEqual(d.summary(d.sets[0]), "每手12.5kg×10")
        XCTAssertEqual(d.nameWithMode, "哑铃推举（双手各一个）")
        let split = ex("哑铃卧推", .dual, [WorkoutSet(weight: 20, reps: 10, done: true, rightWeight: 17.5)])
        XCTAssertEqual(split.summary(split.sets[0]), "左20kg 右17.5kg×10")
        let alt = ex("二头弯举", .alternating, [WorkoutSet(weight: 10, reps: 12, done: true, rightReps: 11)])
        XCTAssertEqual(alt.summary(alt.sets[0]), "10kg×左12/右11")
        XCTAssertEqual(ex("卧推", .bilateral, []).nameWithMode, "卧推")
    }

    func testChangingModeDropsUnusedData() {
        var e = ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12, done: true, rightWeight: 5, rightReps: 11)])
        e.sideMode = .dual
        XCTAssertNil(e.sets[0].rightReps)
        XCTAssertEqual(e.sets[0].rightWeight, 5, "双手各一个保留右手重量")
        e.sideMode = .bilateral
        XCTAssertNil(e.sets[0].rightWeight)
        XCTAssertFalse(e.isUnilateral)
        e.isUnilateral = true
        XCTAssertEqual(e.sideMode, .sideBySide, "旧接口：开 = 逐边")
    }

    // MARK: 预填（每侧，带输入原值）

    func testPrefillPerSideCarriesUnits() throws {
        let row = try XCTUnwrap(ExerciseLibrary.named("哑铃划船"))
        var set = lb(50, 10)
        set.setWeight(45, in: .lb, .right)
        set.rightReps = 9
        let last = session(1, [ex("哑铃划船", .sideBySide, [set])])
        var pe = PlanExercise(from: row)
        pe.sets = 1; pe.reps = "10"
        let built = try XCTUnwrap(PlanSessionBuilder.exercises(from: [pe], sessions: [last]).first)
        XCTAssertEqual(built.sideMode, .sideBySide)
        XCTAssertEqual(built.sets[0].weightText(.left, in: .lb), "50 lb")
        XCTAssertEqual(built.sets[0].weightText(.right, in: .lb), "45 lb")
        XCTAssertEqual(built.sets[0].weightEntry(.right), WeightAmount(value: 45, unit: .lb))
        XCTAssertEqual(built.sets[0].rightReps, 9)
        XCTAssertFalse(built.sets[0].done)
        // 计划改成双手各一个：只带右手重量，不带右侧次数
        pe.sideMode = .dual
        let dual = try XCTUnwrap(PlanSessionBuilder.exercises(from: [pe], sessions: [last]).first)
        XCTAssertNil(dual.sets[0].rightReps)
        XCTAssertEqual(dual.sets[0].weightEntry(.right), WeightAmount(value: 45, unit: .lb))
        // 计划改成双侧：右侧都不带
        pe.sideMode = .bilateral
        XCTAssertFalse(try XCTUnwrap(PlanSessionBuilder.exercises(from: [pe], sessions: [last]).first).sets[0].hasSides)
        // 手表：上次的右侧带入（按方式）
        var wpe = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(from: row)))
        wpe.sets = 1
        let prev = [WatchPayloadMapper.dto(set)]
        let sets = wpe.initialSets(previous: prev)
        XCTAssertEqual(wpe.resolvedSideMode, .sideBySide)
        XCTAssertEqual(sets[0].weightEntry(.right), WeightAmount(value: 45, unit: .lb))
        XCTAssertEqual(sets[0].rightReps, 9)
        wpe.sideMode = .dual
        XCTAssertNil(wpe.initialSets(previous: prev)[0].rightReps)
    }

    // MARK: 换边计时

    func testSideSwitchTimerLogic() {
        XCTAssertEqual(SideSwitchPrefs.seconds, 10, "默认 10 秒")
        SideSwitchPrefs.seconds = 0
        XCTAssertEqual(SideSwitchPrefs.seconds, 0, "可以关掉")
        SideSwitchPrefs.seconds = 15
        var list = [ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12), WorkoutSet(weight: 7.5, reps: 12)])]
        list[0].restSeconds = 90
        var end: Date?, total = 0.0, sw = false
        // 左侧做完：换边倒计时
        list[0].sets[0].leftDone = true
        PhoneSessionBridge.apply(.startRest(seconds: 15, sideSwitch: true), to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertTrue(sw)
        XCTAssertEqual(total, 15)
        XCTAssertTrue(list[0].sets[0].isLeftDoneOnly)
        let state = LiveActivityManager.strengthState(list, startedAt: .now, restEnd: end, sideSwitch: sw)
        XCTAssertEqual(state.restLabel, "换边")
        XCTAssertTrue(state.line1.hasSuffix("右侧"), "锁屏标出正在做右侧")
        // 右侧做完：整组完成，组间休息
        PhoneSessionBridge.apply(.toggleSet(exercise: 0, set: 0), to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertFalse(sw)
        XCTAssertEqual(total, 90)
        XCTAssertTrue(list[0].sets[0].done)
        XCTAssertNil(list[0].sets[0].leftDone)
        XCTAssertEqual(list[0].sets[0].rightReps, 12, "右侧没改 = 同左侧")
        XCTAssertNil(LiveActivityManager.strengthState(list, startedAt: .now, restEnd: end).restLabel)
        XCTAssertTrue(LiveActivityManager.strengthState(list, startedAt: .now, restEnd: end).line1.hasSuffix("左侧"))
        // 跳过 / 旧命令（没有 sideSwitch）= 组间休息
        PhoneSessionBridge.apply(.startRest(seconds: 15, sideSwitch: true), to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        PhoneSessionBridge.apply(.skipRest, to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertFalse(sw)
        PhoneSessionBridge.apply(.startRest(seconds: 60), to: &list, restEnd: &end, restTotal: &total, sideSwitch: &sw)
        XCTAssertFalse(sw)
        // 手表完成一组时清掉左侧标记，补上右侧
        var fe = WatchFinishedExercise(name: "绳索侧平举", recordType: .weightReps, restSeconds: 60,
                                       sets: [WatchSetDTO(weight: 7.5, reps: 12, done: true, leftDone: true)])
        fe.sideMode = .sideBySide
        fe.finalizeSides(set: 0, plan: nil)
        XCTAssertNil(fe.sets[0].leftDone)
        XCTAssertEqual(fe.sets[0].rightReps, 12)
        XCTAssertEqual(fe.unilateral, true)
    }

    // MARK: 计划文字 / 动作组同步

    func testPlanTextPerMode() throws {
        var pe = PlanExercise(from: try XCTUnwrap(ExerciseLibrary.named("哑铃推举")))
        pe.restSeconds = 60
        pe.setPlannedSets(Array(repeating: PlannedSet(weightKg: 12.5, weightEntry: WeightAmount(value: 12.5, unit: .kg), reps: 12), count: 3))
        XCTAssertEqual(pe.prescription, "3 × 每手12.5kg×12 · 休息 60 秒")
        pe.sideMode = .sideBySide
        XCTAssertEqual(pe.prescription, "3 × 12.5kg×12（每边） · 休息 60 秒")
        pe.sideMode = .alternating
        XCTAssertEqual(pe.prescription, "3 × 每手12.5kg×12（每边） · 休息 60 秒")
        pe.sideMode = .bilateral
        XCTAssertEqual(pe.prescription, "3 × 12.5kg×12 · 休息 60 秒")
        pe.sideMode = .sideBySide
        pe.setPlannedSets(Array(repeating: PlannedSet(reps: 12), count: 3))
        XCTAssertEqual(pe.prescription, "3 × 12次（每边） · 休息 60 秒")
    }

    func testGroupSyncSignatureCarriesMode() throws {
        let row = try XCTUnwrap(ExerciseLibrary.named("坐姿划船"))
        var a = PlanExercise(from: row)
        var b = a
        b.sideMode = .sideBySide
        XCTAssertNotEqual(a.prescriptionSignature, b.prescriptionSignature)
        // 旧版开关和新方式写法一样的视为相同
        var legacy = a; legacy.unilateralRaw = true
        XCTAssertEqual(legacy.prescriptionSignature, b.prescriptionSignature)
        // 同步到计划、存为动作组
        let gid = UUID()
        a.groupID = gid; a.groupBlock = UUID(); a.groupName = "组"
        var day = PlanDay(weekdayIndex: 0, title: "力量日", focus: "", isRest: false, exercises: [a])
        XCTAssertTrue(day.syncGroup(id: gid, name: "组", old: [a.ungrouped], new: [b]))
        XCTAssertEqual(day.exercises[0].sideMode, .sideBySide)
        XCTAssertEqual(ExerciseGroupStore.draft(from: day).items[0].sideMode, .sideBySide)
    }

    // MARK: 手表数据兼容

    func testWatchPayloadCompat() throws {
        // 旧版 iPhone 发的计划动作：只有单侧开关
        var pe = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(from: try XCTUnwrap(ExerciseLibrary.named("卧推")))))
        pe.unilateral = true; pe.sideMode = nil
        var d = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pe)) as? [String: Any])
        d.removeValue(forKey: "sideMode")
        let old = try JSONDecoder().decode(WatchPlanExercise.self, from: JSONSerialization.data(withJSONObject: d))
        XCTAssertEqual(old.resolvedSideMode, .sideBySide)
        // 新版：两个都写，旧版手表只认 unilateral
        let dual = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(from: try XCTUnwrap(ExerciseLibrary.named("哑铃推举")))))
        XCTAssertEqual(dual.sideMode, .dual)
        XCTAssertNil(dual.unilateral)
        let alt = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(from: try XCTUnwrap(ExerciseLibrary.named("箭步走")))))
        XCTAssertEqual(alt.unilateral, true)
        // 旧版手表发来的完成动作
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"哑铃划船","recordType":"weightReps","restSeconds":60,"sets":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FE","kind":"working","weight":20,"reps":10,"seconds":0,"distanceKm":0,"done":true,"rightReps":9}]}"#
        let fe = try JSONDecoder().decode(WatchFinishedExercise.self, from: Data(json.utf8))
        XCTAssertNil(fe.sideMode)
        XCTAssertEqual(fe.sideMode(plan: nil), .sideBySide)
        XCTAssertEqual(fe.volume, 380)
        let f = WatchFinishedSession(uid: "u", title: "t", planWeekdayIndex: nil, startedAt: .now, endedAt: .now, exercises: [fe],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        XCTAssertEqual(WatchPayloadMapper.workoutSession(from: f).exercises[0].sideMode, .sideBySide)
        // 新字段往返
        var nfe = fe; nfe.setSideMode(.dual)
        let back = try JSONDecoder().decode(WatchFinishedExercise.self, from: JSONEncoder().encode(nfe))
        XCTAssertEqual(back.sideMode, .dual)
        XCTAssertNil(back.sets[0].rightReps)
        XCTAssertEqual(PhoneSessionBridge.sessionExercises([back], existing: [])[0].sideMode, .dual)
        // 旧命令（没有 sideSwitch 键）
        let cmd = try JSONDecoder().decode(WatchLiveCommand.self, from: Data(#"{"startRest":{"seconds":90}}"#.utf8))
        XCTAssertEqual(cmd, .startRest(seconds: 90))
        let newCmd = try JSONDecoder().decode(WatchLiveCommand.self, from: JSONEncoder().encode(WatchLiveCommand.startRest(seconds: 10, sideSwitch: true)))
        XCTAssertEqual(newCmd, .startRest(seconds: 10, sideSwitch: true))
        // 旧计划没有换边时间
        let payload = WatchPlanPayload(planTitle: "p", generatedAt: .now, days: [], previousSets: [:])
        var pd = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchCoding.encode(payload)!) as? [String: Any])
        pd.removeValue(forKey: "sideSwitchSeconds")
        XCTAssertNil(WatchCoding.decode(WatchPlanPayload.self, from: try JSONSerialization.data(withJSONObject: pd))?.sideSwitchSeconds)
        // 手表镜像 iPhone：实时状态标出换边
        let s = WorkoutSession(title: "t", exercises: [ex("绳索侧平举", .sideBySide, [WorkoutSet(weight: 7.5, reps: 12)])])
        let st = PhoneSessionBridge.state(session: s, exercises: s.exercises, restEnd: .now.addingTimeInterval(10), restTotal: 10,
                                          heartRate: 0, energy: 0, previous: [:], sideSwitch: true)
        XCTAssertEqual(st.restIsSideSwitch, true)
        XCTAssertEqual(st.exercises[0].sideMode, .sideBySide)
    }

    // MARK: 导出 / 建议

    func testCSVDescribesMode() {
        let s = session(1, [ex("哑铃推举", .dual, [WorkoutSet(weight: 12.5, reps: 10, done: true)]),
                            ex("卧推", .bilateral, [WorkoutSet(weight: 60, reps: 8, done: true)]),
                            ex("哑铃卧推", .dual, [WorkoutSet(weight: 20, reps: 10, done: true, rightWeight: 17.5)])])
        let csv = BackupService.workoutsCSV([s], records: [])
        XCTAssertTrue(csv.contains(",左右记录"))
        XCTAssertTrue(csv.contains("双手各一个（重量按每手）"))
        XCTAssertTrue(csv.contains(",17.5,"), "左右手不同重量列出右手")
    }

    func testProgressionAdvisorPerMode() throws {
        let full = [WorkoutSet(weight: 12.5, reps: 12, done: true), WorkoutSet(weight: 12.5, reps: 12, done: true)]
        // 双手各一个：按哑铃步长，建议写每手（器械本来是杠铃也按哑铃步长）
        let a = try XCTUnwrap(ProgressionAdvisor.advise(history: [full, full], goal: .gainMuscle, recordType: .weightReps,
                                                        group: .barbell, unit: .kg, mode: .dual))
        XCTAssertEqual(a.weight, 15)
        XCTAssertTrue(a.title.contains("每手"), a.title)
        // 只比较同一种方式的训练
        let old = session(3, [ex("哑铃推举", .bilateral, [WorkoutSet(weight: 25, reps: 12, done: true), WorkoutSet(weight: 25, reps: 12, done: true)])])
        let s1 = session(2, [ex("哑铃推举", .dual, full)])
        let s2 = session(1, [ex("哑铃推举", .dual, full)])
        let adv = try XCTUnwrap(ProgressionAdvisor.advice(for: "哑铃推举", goal: .gainMuscle, sessions: [old, s1, s2]))
        XCTAssertEqual(adv.weight, 15)
        XCTAssertNil(ProgressionAdvisor.advice(for: "哑铃推举", goal: .gainMuscle, sessions: [old, s2]), "双侧的旧记录不算")
    }
}
