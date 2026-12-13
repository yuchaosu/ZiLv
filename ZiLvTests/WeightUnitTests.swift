import XCTest
import SwiftUI
@testable import ZiLv

final class WeightUnitTests: XCTestCase {

    func testConversionsAndText() {
        let lb = WeightUnit.lb
        XCTAssertEqual(lb.fromKg(100), 220.462, accuracy: 0.001)
        XCTAssertEqual(lb.toKg(225), 102.058, accuracy: 0.001)
        XCTAssertEqual(lb.text(60), "132.3 lb")
        XCTAssertEqual(WeightUnit.kg.text(62.5), "62.5 kg")
        XCTAssertEqual(WeightUnit.kg.text(60, space: false), "60kg")
        XCTAssertEqual(lb.fineStep, 1)
        XCTAssertEqual(WeightUnit.kg.fineStep, 0.5)
        // 加减按钮：按器械、按重量动态
        XCTAssertEqual(WeightStep.auto(group: .barbell, unit: .kg, display: 100), 2.5)
        XCTAssertEqual(WeightStep.auto(group: .barbell, unit: .lb, display: 225), 5)
        XCTAssertEqual(WeightStep.auto(group: .dumbbell, unit: .kg, display: 8), 1)
        XCTAssertEqual(WeightStep.auto(group: .dumbbell, unit: .kg, display: 20), 2.5)
        XCTAssertEqual(WeightStep.auto(group: .dumbbell, unit: .lb, display: 10), 2.5)
        XCTAssertEqual(WeightStep.auto(group: .dumbbell, unit: .lb, display: 50), 5)
        XCTAssertEqual(WeightStep.auto(group: .kettlebell, unit: .kg, display: 24), 4)
        XCTAssertEqual(WeightStep.auto(group: .machine, unit: .kg, display: 50), 5)
        XCTAssertEqual(WeightStep.auto(group: .machine, unit: .lb, display: 30), 5)
        XCTAssertEqual(WeightStep.auto(group: nil, unit: .kg, display: 10), 2.5)
        XCTAssertEqual(WeightStep.step(group: .dumbbell, unit: .kg, display: 20, custom: 2), 2, "设置了固定步长就用固定值")
        XCTAssertEqual(lb.coarseStep(group: .barbell, weightKg: 100, custom: nil), 5)
    }

    func testInputRoundTripIsStable() {
        let lb = WeightUnit.lb
        // 输入 135 磅保存成公斤，再显示仍是 135
        for v in [45.0, 135, 225, 315, 2.5] {
            XCTAssertEqual(lb.number(lb.kgFromInput(v)), String(Int(v) == Int(v.rounded()) && v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : "\(v)"))
        }
        var kg = 0.0
        let b = Binding(get: { kg }, set: { kg = $0 }).inWeightUnit(lb)
        b.wrappedValue = 100
        XCTAssertEqual(kg, 45.359, accuracy: 0.001)
        XCTAssertEqual(b.wrappedValue, 100, accuracy: 0.01)
    }

    /// 测试会改动的设置：测试前后恢复原值（App 启动时已经迁移过）
    private static let keys = [WeightUnit.defaultsKey, WeightUnit.bodyKey, WeightUnit.trainingKey, WeightUnit.exerciseKey]
        + WeightEquipmentGroup.allCases.map { WeightUnit.equipmentKeyPrefix + $0.rawValue }
    private var saved: [String: Any] = [:]
    override func setUp() {
        saved = [:]
        for k in Self.keys { if let v = UserDefaults.standard.object(forKey: k) { saved[k] = v } }
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
    }
    override func tearDown() {
        for k in Self.keys { UserDefaults.standard.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.standard.set(v, forKey: k) }
    }

    func testUnitsAffectSummaries() {
        XCTAssertEqual(WatchSetDTO(weight: 100, reps: 5).summary(.weightReps, unit: .lb), "220.5lb×5")
        XCTAssertEqual(WatchSetDTO(weight: 100, reps: 5).summary(.weightReps, unit: .kg), "100kg×5")
        WeightUnit.setBody(.lb)
        XCTAssertEqual(FitnessGoal.rateLabel(0.5), "1.1 lb", "减重速度按体重单位")
        XCTAssertEqual(60.0.bodyWeightText, "132.3 lb")
        WeightUnit.setBody(.kg)
        XCTAssertEqual(60.0.bodyWeightText, "60 kg")
    }

    func testResolverPrecedence() {
        // 纯函数：动作 → 器械 → 训练单位
        XCTAssertEqual(WeightUnit.resolve(exercise: nil, equipment: nil, training: .kg), .kg)
        XCTAssertEqual(WeightUnit.resolve(exercise: nil, equipment: .lb, training: .kg), .lb)
        XCTAssertEqual(WeightUnit.resolve(exercise: .kg, equipment: .lb, training: .lb), .kg)

        WeightUnit.setTraining(.kg)
        WeightUnit.setBody(.lb)
        XCTAssertEqual(WeightUnit.forExercise("卧推"), .kg, "体重单位不影响训练")
        WeightUnit.setEquipmentOverride(.lb, for: .dumbbell)
        XCTAssertEqual(WeightUnit.forExercise("哑铃推举"), .lb, "哑铃按磅")
        XCTAssertEqual(WeightUnit.forExercise("卧推"), .kg, "杠铃仍跟随训练单位")
        // 史密斯、悍马机归到器械
        XCTAssertEqual(WeightEquipmentGroup.of("smith"), .machine)
        XCTAssertEqual(WeightEquipmentGroup.of("plateLoaded"), .machine)
        XCTAssertNil(WeightEquipmentGroup.of("bodyweight"))
        WeightUnit.setEquipmentOverride(.lb, for: .machine)
        XCTAssertEqual(WeightUnit.forExercise("悍马机推胸"), .lb)
        // 按动作：某台器械是公斤
        WeightUnit.setExerciseOverride(.kg, for: "悍马机推胸")
        XCTAssertEqual(WeightUnit.forExercise("悍马机推胸"), .kg)
        XCTAssertEqual(WeightUnit.exerciseOverrides, ["悍马机推胸": .kg])
        WeightUnit.setExerciseOverride(nil, for: "悍马机推胸")
        XCTAssertEqual(WeightUnit.forExercise("悍马机推胸"), .lb, "恢复后跟随器械")
        WeightUnit.setEquipmentOverride(nil, for: .dumbbell)
        XCTAssertEqual(WeightUnit.forExercise("哑铃推举"), .kg)
        // 训练中切换：按标准动作名记住，变体也一样
        let e = SessionExercise(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("V把"))
        e.weightUnit = .lb
        XCTAssertEqual(WeightUnit.exerciseOverride(e.baseName), .lb)
        XCTAssertEqual(e.summary(WorkoutSet(weight: 45.359, reps: 10)), "100lb×10")
    }

    func testMigrationFromSingleUnit() {
        let d = try! XCTUnwrap(UserDefaults(suiteName: "WeightUnitMigrationTest"))
        d.removePersistentDomain(forName: "WeightUnitMigrationTest")
        d.set("lb", forKey: WeightUnit.defaultsKey)
        WeightUnit.migrateIfNeeded(d)
        XCTAssertEqual(d.string(forKey: WeightUnit.bodyKey), "lb")
        XCTAssertEqual(d.string(forKey: WeightUnit.trainingKey), "lb")
        // 已迁移后改了设置，再次启动不覆盖
        d.set("kg", forKey: WeightUnit.bodyKey)
        WeightUnit.migrateIfNeeded(d)
        XCTAssertEqual(d.string(forKey: WeightUnit.bodyKey), "kg")
        // 新用户（没有旧设置）= 公斤
        d.removePersistentDomain(forName: "WeightUnitMigrationTest")
        WeightUnit.migrateIfNeeded(d)
        XCTAssertEqual(d.string(forKey: WeightUnit.trainingKey), "kg")
        d.removePersistentDomain(forName: "WeightUnitMigrationTest")
        // 还没迁移时读取也会回落到旧设置
        UserDefaults.standard.set("lb", forKey: WeightUnit.defaultsKey)
        XCTAssertEqual(WeightUnit.body, .lb)
        XCTAssertEqual(WeightUnit.training, .lb)
    }

    func testMixedUnitVolumeUsesTrainingUnit() {
        WeightUnit.setTraining(.kg)
        WeightUnit.setEquipmentOverride(.lb, for: .dumbbell)
        // 卧推 100kg×5 + 哑铃推举（磅）50lb×10
        let bench = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 100, reps: 5, done: true)])
        let db = SessionExercise(exercise: ExerciseLibrary.named("哑铃推举")!,
                                 sets: [WorkoutSet(weight: WeightUnit.lb.kgFromInput(50), reps: 10, done: true)])
        XCTAssertEqual(bench.weightUnit, .kg)
        XCTAssertEqual(db.weightUnit, .lb)
        // 哑铃推举默认「双手各一个」：重量按每手
        XCTAssertEqual(db.summary(db.sets[0]), "每手50lb×10", "动作按自己的单位显示")
        let s = WorkoutSession(title: "t", exercises: [bench, db])
        // 总容量按公斤保存：500 + 226.8 × 2（两手）
        XCTAssertEqual(s.totalVolume, 953.6, accuracy: 0.1)
        XCTAssertEqual(Int(WeightUnit.training.fromKg(s.totalVolume)), 953, "总容量按训练单位显示")
        WeightUnit.setTraining(.lb)
        XCTAssertEqual(Int(WeightUnit.training.fromKg(s.totalVolume)), 2102)
    }

    func testWatchPayloadCarriesExerciseUnit() throws {
        WeightUnit.setTraining(.kg)
        WeightUnit.setBody(.lb)
        WeightUnit.setEquipmentOverride(.lb, for: .dumbbell)
        let pe = try XCTUnwrap(MainActor.assumeIsolated { WatchPayloadMapper.exercise(PlanExercise(from: ExerciseLibrary.named("哑铃推举")!)) })
        XCTAssertEqual(pe.weightUnit, .lb)
        let bench = try XCTUnwrap(MainActor.assumeIsolated { WatchPayloadMapper.exercise(PlanExercise(from: ExerciseLibrary.named("卧推")!)) })
        XCTAssertEqual(bench.weightUnit, .kg)
        let day = WatchPlanDay(weekdayIndex: 0, title: "推", focus: "", isRest: false, exercises: [pe, bench])
        let p = WatchPlanPayload(planTitle: "t", generatedAt: .now, days: [day], previousSets: [:],
                                 weightUnit: WeightUnit.training, bodyWeightUnit: WeightUnit.body)
        let back = try XCTUnwrap(WatchCoding.decode(WatchPlanPayload.self, from: WatchCoding.encode(p)))
        XCTAssertEqual(back.days[0].exercises.map(\.weightUnit), [.lb, .kg])
        XCTAssertEqual(back.bodyWeightUnit, .lb)
        // 进行中的动作也带单位（替换 / iPhone 镜像）
        var list = [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90, sets: [WatchSetDTO()])]
        var plan = [bench]
        _ = TrainingEdits.replace(&list, plan: &plan, index: 0, with: pe, previous: [])
        XCTAssertEqual(list[0].weightUnit, .lb)
        let fe = try XCTUnwrap(WatchCoding.decode(WatchFinishedExercise.self, from: WatchCoding.encode(list[0])))
        XCTAssertEqual(fe.unit, .lb)
        XCTAssertEqual(fe.summary(WatchSetDTO(weight: WeightUnit.lb.kgFromInput(50), reps: 10)), "每手50lb×10", "双手各一个")
        // 旧版本没有单位：按训练单位
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"卧推","recordType":"weightReps","sets":3,"reps":8,"seconds":0,"restSeconds":90,"met":5,"isStrength":true,"weightStep":2.5,"healthActivityRaw":20,"prescription":""}"#
        let o = try XCTUnwrap(WatchCoding.decode(WatchPlanExercise.self, from: Data(old.utf8)))
        XCTAssertNil(o.weightUnit)
        XCTAssertEqual(o.unit, .kg)
        WeightUnit.setTraining(.lb)
        XCTAssertEqual(o.unit, .lb)
    }

    func testPlanPayloadCarriesUnitAndOldPayloadDecodes() throws {
        let p = WatchPlanPayload(planTitle: "t", generatedAt: .now, days: [], previousSets: [:], weightUnit: .lb)
        XCTAssertEqual(WatchCoding.decode(WatchPlanPayload.self, from: WatchCoding.encode(p))?.weightUnit, .lb)
        // 旧版本没有这个字段
        let old = #"{"planTitle":"t","generatedAt":1800000000,"days":[],"previousSets":{}}"#
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchPlanPayload.self, from: Data(old.utf8)))
        XCTAssertNil(decoded.weightUnit)
    }

    func testLiveCommandEditRemainingRoundTrip() {
        let c = WatchLiveCommand.editRemaining(exercise: 1, weight: 61.235, reps: 5)
        XCTAssertEqual(WatchCoding.decode(WatchLiveCommand.self, from: WatchCoding.encode(c)), c)
    }
}
