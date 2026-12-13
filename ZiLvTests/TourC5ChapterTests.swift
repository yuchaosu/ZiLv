import XCTest
@testable import ZiLv

/// 使用指南：体重、经期、健康与通知、日历、数据与设置、手表几章的结构和示例数据
@MainActor
final class TourC5ChapterTests: XCTestCase {
    private let ids = ["bodyData", "cycle", "healthNotify", "calendarStats", "dataSettings", "widgetsWatch"]
    private let ctx = TourChapter.Context(watchSupported: true, coachConfigured: false)

    override func tearDown() { TourDemo.cycleOverride = nil }

    private func chapter(_ id: String, _ c: TourChapter.Context? = nil) -> TourChapter? {
        TourChapter.chapter(id, c ?? ctx)
    }

    func testChaptersWellFormed() {
        TourDemo.cycleOverride = true
        for id in ids {
            guard let c = chapter(id) else { return XCTFail("缺少章节 \(id)") }
            XCTAssertEqual(Set(c.steps.map(\.id)).count, c.steps.count, "\(id) 步骤 id 不重复")
            for s in c.steps {
                XCTAssertLessThanOrEqual(s.title.count, 15, "\(id).\(s.id) 标题太长")
                XCTAssertLessThanOrEqual(s.detail?.count ?? 0, 15, "\(id).\(s.id) 第二行太长")
                for t in s.retreat.values { XCTAssertTrue(c.steps.contains { $0.id == t }, "\(id).\(s.id) 退回的步骤不存在") }
            }
            for (i, s) in c.steps.enumerated() where s.kind == .blocked {
                guard c.steps.indices.contains(i + 1), case .go = c.steps[i + 1].kind else {
                    return XCTFail("\(id).\(s.id) 后面应引导退出")
                }
            }
        }
    }

    func testCycleOnlyWhenAvailable() {
        TourDemo.cycleOverride = false
        XCTAssertNil(chapter("cycle"), "不是女性或关了经期功能：没有经期一章")
        TourDemo.cycleOverride = true
        XCTAssertNotNil(chapter("cycle"))
    }

    func testWidgetChapterIsCenteredInfoAndSkipsWatchWithoutWatch() {
        let c = chapter("widgetsWatch")!
        XCTAssertTrue(c.steps.allSatisfy { $0.anchor == nil && $0.kind == .info }, "只有居中的说明")
        let noWatch = chapter("widgetsWatch", TourChapter.Context(watchSupported: false))!
        XCTAssertLessThan(noWatch.steps.count, c.steps.count)
        XCTAssertFalse(noWatch.steps.contains { $0.id == "autoSet" })
    }

    /// 保存 / 同步 / 清理 / 恢复都被拦下
    func testBlockedSteps() {
        TourDemo.cycleOverride = true
        let blocked = ["bodyData": ["save", "measureAdd"], "cycle": ["save"], "healthNotify": ["syncNow"],
                       "dataSettings": ["clean", "restore"]]
        for (id, steps) in blocked {
            let c = chapter(id)!
            for s in steps { XCTAssertEqual(c.steps.first { $0.id == s }?.kind, .blocked, "\(id).\(s)") }
        }
    }

    func testBodyDataWalkthrough() {
        var p = TourProgress(chapter: chapter("bodyData")!)
        XCTAssertEqual(p.target(currentTab: 0), .tab(4))
        XCTAssertTrue(p.handle(.open("weightEntry")))
        p.advance()
        XCTAssertEqual(p.current?.id, "save")
        XCTAssertFalse(p.tapTarget(currentTab: 4).advanced, "保存被拦下")
        // 下滑关掉了记录页：跳到下一步（不退回）
        XCTAssertTrue(p.handle(.close("weightEntry")))
        XCTAssertEqual(p.current?.id, "chart")
    }

    func testSettingsChaptersOpenSettingsFirst() {
        for id in ["healthNotify", "dataSettings"] {
            let first = chapter(id)!.steps[0]
            XCTAssertEqual(first.kind, .go(.open("settings")), id)
            XCTAssertEqual(first.tab, 4)
        }
    }

    func testDemoDataHasGapsAndExampleNames() {
        let w = TourDemo.weights()
        XCTAssertGreaterThanOrEqual(w.count, 2)
        XCTAssertTrue(w.contains { $0.bodyFatPercent > 0 } && w.contains { $0.bodyFatPercent <= 0 }, "有的有体脂、有的没有")
        XCTAssertTrue(w.filter { $0.bodyFatPercent > 0 }.allSatisfy { $0.sourceName.contains("示例") })
        XCTAssertEqual(w.map(\.date), w.map(\.date).sorted())
        let days = TourDemo.periodDays()
        XCTAssertFalse(days.isEmpty)
        XCTAssertTrue(days.allSatisfy { $0.note == "示例" && $0.flow.isPeriod })
        let predictor = CyclePredictor(flowDays: days.map { ($0.date, $0.flow) })
        XCTAssertNotNil(predictor.nextPeriodStart, "示例经期能算出预测")
    }
}
