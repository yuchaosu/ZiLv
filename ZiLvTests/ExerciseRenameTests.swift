import XCTest
import SwiftData
@testable import ZiLv

/// 动作库归类调整后旧数据（动作, 变体）的迁移
@MainActor
final class ExerciseRenameTests: XCTestCase {
    private func ex(_ name: String, _ variant: String?) -> SessionExercise {
        var e = SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: [WorkoutSet(weight: 10, reps: 8, done: true)])
        e.name = name
        e.variant = variant
        return e
    }

    private func planEx(_ name: String, _ variant: String?) -> PlanExercise {
        var p = PlanExercise(from: ExerciseLibrary.named(name)!)
        p.name = name
        p.variant = variant
        return p
    }

    func testTableIsConsistentWithLibrary() {
        XCTAssertGreaterThan(ExerciseRenames.table.count, 100)
        for (old, new) in ExerciseRenames.table {
            XCTAssertNotNil(old.variant, "\(old.displayName)：只迁移原来的变体")
            XCTAssertFalse(ExerciseLibrary.builtinVariants(of: old.base).contains(old.variant ?? ""),
                           "\(old.displayName) 在新库里还存在，迁移会有歧义")
            XCTAssertNotNil(ExerciseLibrary.named(new.base), "\(old.displayName) → 不存在的 \(new.base)")
            XCTAssertEqual(ExerciseLibrary.named(new.base)?.name, new.base)
            if let v = new.variant {
                XCTAssertTrue(ExerciseLibrary.builtinVariants(of: new.base).contains(v), "\(new.base) 没有变体 \(v)")
            }
            XCTAssertNil(ExerciseRenames.table[new], "迁移结果不能再被迁移：\(new.displayName)")
        }
    }

    func testMigratesSessionsAndPlansOnce() throws {
        let c = try ModelContainer(for: WorkoutSession.self, WorkoutPlan.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(c)
        let s = WorkoutSession(title: "t", exercises: [
            ex("毛巾划船", "超人"),            // 变体拆成独立动作
            ex("侧平举", "毛巾高难度"),         // 变体移到新动作下
            ex("悍马机划船", "单臂支撑俯身"),
            ex("坐姿划船", "V把"),             // 没变
            ex("三头臂屈伸", "坐姿"),          // 旧变体还在（其他叫法仍归这里）：不动
            ex("毛巾划船", nil),
        ])
        ctx.insert(s)
        let plan = WorkoutPlan(goal: .keepFit, title: "p", summary: "", days: [
            PlanDay(weekdayIndex: 0, title: "d", focus: "", isRest: false,
                    exercises: [planEx("侧平板支撑", "抬腿"), planEx("驴踢腿", "站姿"), planEx("卧推", "宽距")]),
        ])
        ctx.insert(plan)
        try ctx.save()

        let defaults = UserDefaults(suiteName: "ExerciseRenameTests")!
        defaults.removePersistentDomain(forName: "ExerciseRenameTests")
        ExerciseRenames.migrateIfNeeded(ctx, defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: ExerciseRenames.versionKey), ExerciseRenames.currentVersion)

        let got = s.exercises.map { ExerciseRef(base: $0.name, variant: $0.variant) }
        XCTAssertEqual(got, [
            ExerciseRef(base: "俯卧毛巾下拉", variant: nil),
            ExerciseRef(base: "毛巾侧平举", variant: "高难度"),
            ExerciseRef(base: "悍马俯身划船", variant: "单臂支撑"),
            ExerciseRef(base: "坐姿划船", variant: "V把"),
            ExerciseRef(base: "三头臂屈伸", variant: "坐姿"),
            ExerciseRef(base: "毛巾划船", variant: nil),
        ])
        XCTAssertEqual(s.exercises.first?.sets.first?.weight, 10, "组数据不变")
        XCTAssertEqual(s.exercises[1].displayName, "毛巾侧平举 · 高难度")

        let pe = plan.days[0].exercises.map { ExerciseRef(base: $0.name, variant: $0.variant) }
        XCTAssertEqual(pe, [
            ExerciseRef(base: "侧平板抬腿", variant: nil),
            ExerciseRef(base: "驴踢腿", variant: nil),
            ExerciseRef(base: "卧推", variant: "宽距"),
        ])

        // 再执行一次：没有可改的
        XCTAssertEqual(ExerciseRenames.migrate(ctx), 0)
        defaults.removePersistentDomain(forName: "ExerciseRenameTests")
    }

    func testOldWatchPayloadIsRemapped() {
        let f = WatchFinishedSession(uid: "u", title: "t", planWeekdayIndex: nil, startedAt: .now, endedAt: .now,
                                     exercises: [WatchFinishedExercise(name: "侧平举", recordType: .weightReps, restSeconds: 60,
                                                                       sets: [WatchSetDTO(weight: 5, reps: 12, done: true)],
                                                                       variant: "毛巾")],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        let e = WatchPayloadMapper.workoutSession(from: f).exercises.first
        XCTAssertEqual(e?.name, "毛巾侧平举")
        XCTAssertNil(e?.variant)
    }

    func testLegacyFullNamesResolveToNewBases() {
        XCTAssertEqual(ExerciseLibrary.resolve("毛巾超人划船"), ExerciseRef(base: "俯卧毛巾下拉", variant: nil))
        XCTAssertEqual(ExerciseLibrary.resolve("Y字绳索侧平举"), ExerciseRef(base: "绳索侧平举", variant: "Y字"))
        XCTAssertEqual(ExerciseLibrary.resolve("毛巾侧平举（高难度）"), ExerciseRef(base: "毛巾侧平举", variant: "高难度"))
        XCTAssertTrue(ExerciseLibrary.named("侧平板抬腿")!.isUnilateral)
        XCTAssertEqual(ExerciseLibrary.named("坐姿等长引体")?.recordType, .time)
    }
}
