import XCTest
import SwiftData
@testable import ZiLv

/// 训练中「录制轨迹」：哪些动作能录、结果挂到训练的哪个动作；训练工具页的引导步骤
final class BarPathRecordTests: XCTestCase {

    // MARK: 判定函数

    func testImplementByEquipment() {
        XCTAssertEqual(BarPathLift.implement(exerciseName: "任意", equipment: .barbell, recordType: .weightReps), .barbell)
        XCTAssertEqual(BarPathLift.implement(exerciseName: "任意", equipment: .smith, recordType: .weightReps), .barbell)
        XCTAssertEqual(BarPathLift.implement(exerciseName: "任意", equipment: .dumbbell, recordType: .weightReps), .dumbbell)
        XCTAssertEqual(BarPathLift.implement(exerciseName: "任意", equipment: .kettlebell, recordType: .weightReps), .kettlebell)
        for e in [Equipment.machine, .plateLoaded, .cable, .bodyweight, .band, .trx, .other, .none] {
            XCTAssertNil(BarPathLift.implement(exerciseName: "某器械动作", equipment: e, recordType: .weightReps), e.title)
        }
    }

    func testOnlyWeightRepsCanRecord() {
        for t in [RecordType.reps, .time, .distanceTime] {
            XCTAssertNil(BarPathLift.implement(exerciseName: "深蹲", equipment: .barbell, recordType: t), t.title)
        }
    }

    /// 器械不明（自建动作没填器械）时，按常见动作名判断；「其他」不算
    func testImplementByLiftNameWhenEquipmentUnknown() {
        XCTAssertEqual(BarPathLift.implement(exerciseName: "深蹲", equipment: nil, recordType: .weightReps), .barbell)
        XCTAssertEqual(BarPathLift.implement(exerciseName: "哑铃推举", equipment: Equipment.none, recordType: .weightReps), .dumbbell)
        XCTAssertEqual(BarPathLift.implement(exerciseName: "壶铃摆动", equipment: nil, recordType: .weightReps), .kettlebell)
        XCTAssertNil(BarPathLift.implement(exerciseName: "其他", equipment: nil, recordType: .weightReps))
        XCTAssertNil(BarPathLift.implement(exerciseName: "我的怪动作", equipment: nil, recordType: .weightReps))
    }

    func testSessionExerciseUsesLibraryAndCustomEquipment() throws {
        let squat = try XCTUnwrap(ExerciseLibrary.named("深蹲"))
        XCTAssertEqual(BarPathLift.implement(for: SessionExercise(exercise: squat), customs: []), .barbell)

        // 动作库里非自由重量、按重量记的动作（器械 / 绳索）不能录
        let machine = try XCTUnwrap(ExerciseLibrary.all.first {
            [.machine, .cable, .plateLoaded].contains($0.equipment) && $0.recordType == .weightReps
                && !BarPathLift.all.contains($0.name)
        })
        XCTAssertNil(BarPathLift.implement(for: SessionExercise(exercise: machine), customs: []), machine.name)

        // 自建动作：用自己的器械
        var mine = SessionExercise(exercise: squat)
        mine.name = "我的壶铃动作"
        let custom = CustomExercise(name: "我的壶铃动作", category: squat.category, met: 5, muscles: [])
        custom.equipmentRaw = Equipment.kettlebell.rawValue
        XCTAssertEqual(BarPathLift.implement(for: mine, customs: [custom]), .kettlebell)
        custom.equipmentRaw = Equipment.machine.rawValue
        XCTAssertNil(BarPathLift.implement(for: mine, customs: [custom]))
    }

    // MARK: 关联字段

    @MainActor
    func testLinkedExerciseFollowsWorkoutExercise() throws {
        let container = try ModelContainer(for: BarPathSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        // 分析页里把动作改成了「其他」名字：仍挂在训练里的「深蹲」下
        let a = BarPathSession(exerciseName: "低杠深蹲", weightKg: 100, videoFilename: "", fps: 60,
                               videoWidth: 1080, videoHeight: 1920, plateDiameterCm: 45, pixelsPerMetre: 0, points: [])
        a.workoutSessionUID = "w1"
        a.workoutExerciseName = "深蹲"
        // 旧记录 / 手表记录：没有 workoutExerciseName，按分析的动作名匹配
        let b = BarPathSession(exerciseName: "卧推", weightKg: 60, videoFilename: "", fps: 60,
                               videoWidth: 1080, videoHeight: 1920, plateDiameterCm: 45, pixelsPerMetre: 0, points: [])
        b.workoutSessionUID = "w1"
        ctx.insert(a); ctx.insert(b)
        try ctx.save()

        let all = try ctx.fetch(FetchDescriptor<BarPathSession>())
        let sa = try XCTUnwrap(all.first { $0.exerciseName == "低杠深蹲" })
        let sb = try XCTUnwrap(all.first { $0.exerciseName == "卧推" })
        XCTAssertEqual(sa.workoutExerciseName, "深蹲")
        XCTAssertNil(sb.workoutExerciseName, "新字段默认 nil")
        XCTAssertTrue(sa.belongs(toSession: "w1", exercise: "深蹲"))
        XCTAssertFalse(sa.belongs(toSession: "w1", exercise: "低杠深蹲"))
        XCTAssertFalse(sa.belongs(toSession: "w2", exercise: "深蹲"))
        XCTAssertTrue(sb.belongs(toSession: "w1", exercise: "卧推"))
        // 不在训练里发起的（uid 为空）不挂到任何训练
        let c = BarPathSession(exerciseName: "硬拉", weightKg: 0, videoFilename: "", fps: 60,
                               videoWidth: 0, videoHeight: 0, plateDiameterCm: 0, pixelsPerMetre: 0, points: [])
        XCTAssertFalse(c.belongs(toSession: "", exercise: "硬拉"))
    }

    // MARK: 训练工具页的引导

    /// 指向训练工具页里那几行的章节，前面都先有一步「点「训练工具」」
    func testChaptersEnterTrainingToolsFirst() {
        let toolRows = ["training.library", "training.groups", "training.prs", "training.barPath", "training.outdoor"]
        let all = TourChapter.all(TourChapter.Context(watchSupported: true, coachConfigured: true))
        var seen = 0
        for c in all {
            for (i, s) in c.steps.enumerated() where toolRows.contains(s.anchor?.id ?? "") {
                seen += 1
                XCTAssertGreaterThan(i, 0, "\(c.id).\(s.id)")
                let prev = c.steps[i - 1]
                XCTAssertEqual(prev.id, TourChapter.toolsStep, "\(c.id).\(s.id) 前面要先进训练工具")
                XCTAssertEqual(prev.anchor?.id, "training.tools")
                XCTAssertEqual(prev.kind, .go(.open(TourChapter.toolsScreen)))
            }
        }
        XCTAssertEqual(seen, 5)
    }
}
