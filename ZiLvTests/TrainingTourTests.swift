import XCTest
@testable import ZiLv

/// 使用指南的训练类章节：「试一试」步骤、示例训练只在内存里
final class TrainingTourTests: XCTestCase {
    private let ctx = TourChapter.Context(watchSupported: true, coachConfigured: false)

    private func progress(_ id: String) -> TourProgress { TourProgress(chapter: TourChapter.chapter(id, ctx)!) }

    func testChaptersRegistered() {
        let ids = TourChapter.all(ctx).map(\.id)
        for id in ["workoutSession", "quickWorkout", "exerciseLibrary", TourChapter.trainingStatsID] {
            XCTAssertTrue(ids.contains(id), id)
        }
    }

    func testExploreStepPassesThroughWithNextButton() {
        var p = progress("quickWorkout")
        for _ in 0..<20 where p.current?.kind != .explore { p.advance() }
        XCTAssertEqual(p.current?.id, "sets")
        XCTAssertTrue(p.passesThrough(currentTab: 3), "步进器交给真实控件")
        XCTAssertTrue(p.showsNext(currentTab: 3), "试完点「下一步」")
        XCTAssertFalse(p.tapTarget(currentTab: 3).advanced)
        XCTAssertTrue(p.anchorMissing(), "找不到控件就跳过")
        XCTAssertEqual(p.current?.id, "start")
    }

    func testStartWorkoutOpensDemoSessionInsteadOfRealOne() {
        var p = progress("workoutSession")
        XCTAssertFalse(p.passesThrough(currentTab: 3), "「开始训练」被拦下，不建训练")
        let r = p.tapTarget(currentTab: 3)
        XCTAssertEqual(r.action, "training.openDemoSession")
        XCTAssertEqual(p.current?.id, "variant")
        // 训练界面提前关了：回到「开始训练」
        XCTAssertTrue(p.handle(.close("session")))
        XCTAssertEqual(p.current?.id, "start")
    }

    @MainActor func testDemoSessionsAreMarkedAndNamedDemo() {
        let live = TourDemo.liftSession()
        XCTAssertTrue(TourDemo.isDemo(live))
        XCTAssertTrue(live.isActive)
        XCTAssertTrue(live.title.contains("示例"))
        XCTAssertNil(live.modelContext, "不插入数据库")
        XCTAssertFalse(live.exercises.isEmpty)
        XCTAssertFalse(live.exercises[0].isUnilateral)
        XCTAssertFalse(ExerciseLibrary.builtinVariants(of: live.exercises[0].baseName).isEmpty, "第一个动作有变体可换")
        XCTAssertNotEqual(TourDemo.liftSession().uid, live.uid, "每次新建")

        let record = TourDemo.liftRecordSession()
        XCTAssertTrue(TourDemo.isDemo(record))
        XCTAssertFalse(record.isActive)
        XCTAssertGreaterThan(record.doneSetCount, 0)
        XCTAssertTrue(TourDemo.liftRecord.exerciseName.contains("示例"))
    }

    @MainActor
    func testDemoHistoryFeedsStatsAndRecords() {
        let h = TourDemo.liftHistory
        XCTAssertTrue(h.allSatisfy { TourDemo.isDemo($0) && !$0.isActive && $0.modelContext == nil })
        XCTAssertTrue(h.allSatisfy { $0.startedAt <= .now })
        XCTAssertFalse(PersonalRecords.all(h).isEmpty)
        XCTAssertFalse(TourDemo.isDemo(WorkoutSession()))
    }
}
