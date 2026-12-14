import XCTest
import SwiftData
import HealthKit
@testable import ZiLv

/// 训练名称：「力量日 / 有氧」是日子的性质，训练显示实际做的项目；力量概括不了叫「综合训练」
@MainActor
final class WorkoutTitleTests: XCTestCase {
    func ex(_ name: String, done: Bool = true, seconds: Double = 0) -> SessionExercise {
        SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: [WorkoutSet(reps: 8, seconds: seconds, done: done)])
    }

    func session(_ title: String, _ list: [SessionExercise]) -> WorkoutSession {
        WorkoutSession(title: title, exercises: list)
    }

    func session(_ list: [SessionExercise]) -> WorkoutSession { session("", list) }

    // MARK: - 规则

    func testGenericTitles() {
        for t in ["", "力量日", "有氧日", "力量", "有氧", "休息日", "柔韧", "力量日（减量）", " 有氧 "] {
            XCTAssertTrue(WorkoutTitles.isGeneric(t), t)
        }
        for t in ["腿日", "上肢推", "HIIT", "随时练 · 平板支撑", "训练日 A", "胸 + 三头"] {
            XCTAssertFalse(WorkoutTitles.isGeneric(t), t)
        }
    }

    func testStoredTitleDropsDayNature() {
        XCTAssertEqual(WorkoutTitles.storedTitle("力量日"), "")
        XCTAssertEqual(WorkoutTitles.storedTitle("有氧"), "")
        XCTAssertEqual(WorkoutTitles.storedTitle("力量日", deload: true), "（减量）")
        XCTAssertEqual(WorkoutTitles.storedTitle("腿日", deload: true), "腿日（减量）")
        XCTAssertEqual(WorkoutTitles.storedTitle("有氧（减量）"), "（减量）", "手表发来的减量标题")
        XCTAssertEqual(WorkoutTitles.storedTitle("HIIT"), "HIIT", "HIIT 是训练方式，也用来识别 HIIT 日，保留")
    }

    func testCardioNames() {
        XCTAssertEqual(WorkoutTitles.namesLabel(["跑步"]), "跑步")
        XCTAssertEqual(WorkoutTitles.namesLabel(["跑步", "跳绳", "跑步"]), "跑步 + 跳绳")
        XCTAssertEqual(WorkoutTitles.namesLabel(["跑步", "跳绳", "动感单车"]), "跑步等 3 项")
        XCTAssertNil(WorkoutTitles.namesLabel([]))
    }

    func testStrengthParts() {
        XCTAssertEqual(WorkoutTitles.strengthLabel(["胸", "三头"]), "胸 + 三头")
        XCTAssertEqual(WorkoutTitles.strengthLabel(["胸", "背", "腿"]), "胸 + 背 + 腿")
        XCTAssertEqual(WorkoutTitles.strengthLabel(["胸", "背", "腿", "肩"]), "综合训练", "部位太多概括不了")
        XCTAssertEqual(WorkoutTitles.strengthLabel(["全身"]), "综合训练")
    }

    // MARK: - 训练

    func testStrengthSessionByBodyPart() {
        XCTAssertEqual(session([ex("卧推"), ex("绳索下压")]).displayTitle, "胸 + 三头")
        XCTAssertEqual(session([ex("二头弯举"), ex("高位下拉")]).displayTitle, "二头 + 背")
        XCTAssertEqual(session([ex("卧推"), ex("高位下拉"), ex("深蹲"), ex("哑铃推举")]).displayTitle, "综合训练")
        XCTAssertEqual(session([ex("力量训练（综合）")]).displayTitle, "综合训练")
    }

    func testCardioSessionShowsActualActivity() {
        XCTAssertEqual(session("有氧", [ex("跑步", seconds: 1800)]).displayTitle, "跑步", "旧数据自动写的「有氧」按实际项目显示")
        XCTAssertEqual(session("有氧日", [ex("跑步"), ex("跳绳")]).displayTitle, "跑步 + 跳绳")
        XCTAssertEqual(session([ex("跑步"), ex("跳绳"), ex("动感单车")]).displayTitle, "跑步等 3 项")
    }

    func testMixedStrengthAndCardio() {
        XCTAssertEqual(session("力量日", [ex("卧推"), ex("绳索下压"), ex("跑步")]).displayTitle, "胸 + 三头 + 跑步")
        XCTAssertEqual(session("力量日（减量）", [ex("深蹲")]).displayTitle, "腿（减量）")
    }

    func testOnlyDoneExercisesCountOnceStarted() {
        let s = session([ex("卧推"), ex("跑步", done: false)])
        XCTAssertEqual(s.displayTitle, "胸", "没做的计划动作不算进名称")
        XCTAssertEqual(session([ex("卧推", done: false), ex("跑步", done: false)]).displayTitle, "胸 + 跑步", "刚开始还没做：按计划")
        XCTAssertEqual(session([]).displayTitle, "训练")
    }

    func testUserTitleWins() {
        XCTAssertEqual(session("周一练胸", [ex("跑步")]).displayTitle, "周一练胸")
        XCTAssertEqual(session("HIIT", [ex("跑步")]).displayTitle, "HIIT")
    }

    // MARK: - 运动记录

    func testRecordDisplayNameFromNote() {
        let r = WorkoutRecord(date: .now, exerciseName: "有氧日", category: .cardio, durationMinutes: 30, met: 6, calories: 200,
                              note: "跑步（30 分钟）\n消耗来源：按 MET 估算")
        XCTAssertEqual(r.displayName, "跑步")
        let s = WorkoutRecord(date: .now, exerciseName: "力量日", category: .strength, durationMinutes: 30, met: 5, calories: 150,
                              note: "卧推：60kg×8，60kg×8\n坐姿划船 · V把（逐边）：40kg×10\n今天状态不错")
        XCTAssertEqual(s.displayName, "胸 + 背")
        let manual = WorkoutRecord(date: .now, exerciseName: "有氧", category: .cardio, durationMinutes: 20, met: 6, calories: 100,
                                   note: "强度：中")
        XCTAssertEqual(manual.displayName, "有氧", "看不出实际项目时不乱改")
        let named = WorkoutRecord(date: .now, exerciseName: "腿日", category: .strength, durationMinutes: 20, met: 5, calories: 100,
                                  note: "跑步（30 分钟）")
        XCTAssertEqual(named.displayName, "腿日")
    }

    func testMigrateSessionRecordNames() throws {
        let c = try ModelContainer(for: WorkoutSession.self, WorkoutRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let s = session("有氧", [ex("跑步")])
        s.endedAt = .now
        ctx.insert(s)
        let r = WorkoutRecord(date: .now, exerciseName: "有氧", category: .cardio, durationMinutes: 30, met: 6, calories: 200)
        r.sessionUID = s.uid
        ctx.insert(r)
        let manual = WorkoutRecord(date: .now, exerciseName: "有氧", category: .cardio, durationMinutes: 30, met: 6, calories: 200)
        ctx.insert(manual)
        XCTAssertEqual(WorkoutTitles.migrateRecordNames(ctx), 1)
        XCTAssertEqual(r.exerciseName, "跑步")
        XCTAssertEqual(manual.exerciseName, "有氧", "手动记录不改")
        XCTAssertEqual(s.title, "有氧", "训练里存的标题不改写，只在显示时按实际项目")
        XCTAssertEqual(WorkoutTitles.migrateRecordNames(ctx), 0, "重复执行不再改")
    }

    // MARK: - 手表

    func testWatchFinishedSessionStoresNoDayNature() {
        let f = WatchFinishedSession(uid: "w1", title: "有氧", planWeekdayIndex: -1, startedAt: .now, endedAt: .now,
                                     exercises: [WatchFinishedExercise(name: "跑步", recordType: .time, restSeconds: 0,
                                                                       sets: [WatchSetDTO(seconds: 600, done: true)])],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 0)
        let s = WatchPayloadMapper.workoutSession(from: f)
        XCTAssertEqual(s.title, "")
        XCTAssertEqual(s.displayTitle, "跑步")
    }

    func testWatchDisplayUsesPhoneParts() {
        var bench = WatchPayloadMapper.exercise(PlanExercise(from: ExerciseLibrary.named("卧推")!))!
        XCTAssertEqual(bench.titlePart, "胸")
        bench.sets = 3
        let pushdown = WatchPayloadMapper.exercise(PlanExercise(from: ExerciseLibrary.named("绳索下压")!))!
        let run = WatchPayloadMapper.exercise(PlanExercise(from: ExerciseLibrary.named("跑步")!))!
        XCTAssertNil(run.titlePart)
        let done = WatchSetDTO(reps: 8, done: true)
        let list = [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90, sets: [done]),
                    WatchFinishedExercise(name: "绳索下压", recordType: .weightReps, restSeconds: 90, sets: [done])]
        XCTAssertEqual(WorkoutTitles.watchDisplay("力量日", exercises: list, plan: [bench, pushdown]), "胸 + 三头")
        XCTAssertEqual(WorkoutTitles.watchDisplay("胸日", exercises: list, plan: [bench, pushdown]), "胸日")
        // 旧版 iPhone 没发部位：用动作名
        XCTAssertEqual(WorkoutTitles.watchDisplay("力量日", exercises: list, plan: []), "卧推 + 绳索下压")
        let cardio = [WatchFinishedExercise(name: "跑步", recordType: .distanceTime, restSeconds: 0, sets: [done])]
        XCTAssertEqual(WorkoutTitles.watchDisplay("有氧", exercises: cardio, plan: [run]), "跑步")
    }

    // MARK: - 「健康」类别

    func testHealthTypeSuggestion() {
        XCTAssertEqual(FitnessActivities.suggested(for: [ex("卧推"), ex("深蹲"), ex("高位下拉"), ex("哑铃推举")]),
                       .traditionalStrengthTraining, "综合训练仍记为传统力量训练")
        XCTAssertEqual(FitnessActivities.suggested(for: [ex("平板支撑")]), .functionalStrengthTraining, "只有自重")
        XCTAssertEqual(FitnessActivities.suggested(for: [ex("跳绳", seconds: 600)]), .jumpRope, "有氧用实际项目")
        XCTAssertEqual(FitnessActivities.suggested(for: [ex("跑步", seconds: 300), ex("动感单车", seconds: 1800)]), .cycling,
                       "几个有氧项目取用时最长的")
        XCTAssertEqual(FitnessActivities.suggested(for: [ex("跑步", done: false, seconds: 300), ex("跳绳", seconds: 60)]), .jumpRope,
                       "只看做过的")
    }

    func testHealthTypeRespectsManualChoice() {
        let s = session([ex("卧推")])
        XCTAssertEqual(FitnessActivities.forSession(s), .traditionalStrengthTraining)
        s.activityTypeRaw = Int(HKWorkoutActivityType.crossTraining.rawValue)
        XCTAssertEqual(FitnessActivities.forSession(s), .crossTraining, "手动选的类别优先")
    }
}
