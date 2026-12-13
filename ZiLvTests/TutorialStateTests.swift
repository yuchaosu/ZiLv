import XCTest
@testable import ZiLv

/// 使用指南（引导气泡）：启动询问、章节完成情况、步骤推进（独立的 UserDefaults，不碰真实设置）
final class TutorialStateTests: XCTestCase {
    var suite: String!
    var defaults: UserDefaults!

    override func setUp() {
        suite = "TutorialStateTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private let ctx = TourChapter.Context(watchSupported: true, coachConfigured: false)

    // MARK: 启动时询问

    func testFirstRunOffersTour() {
        let s = TutorialState(defaults: defaults)
        XCTAssertEqual(s.seenVersion, 0)
        XCTAssertEqual(s.launchAction(), .offerTour, "第一次使用先问要不要走引导，不直接开始")
    }

    func testDeclineOrFinishMarksSeen() {
        let s = TutorialState(defaults: defaults)
        s.markSeen()
        XCTAssertEqual(s.seenVersion, TutorialState.contentVersion)
        XCTAssertEqual(TutorialState(defaults: defaults).launchAction(), .none, "再次启动不再询问")
    }

    func testVersionBump() {
        TutorialState(defaults: defaults, contentVersion: 1).markSeen()
        let v3 = TutorialState(defaults: defaults, contentVersion: 3)
        XCTAssertEqual(v3.launchAction(), .whatsNew(versions: [2, 3]))
        v3.markSeen()
        XCTAssertEqual(v3.launchAction(), .none)
        // 看过旧版分页介绍（版本 1）的人升级后问一次「快速上手」
        XCTAssertEqual(TourChapter.whatsNew([2]), [TourChapter.quickStartID])
        XCTAssertTrue(TourChapter.whatsNew([99]).isEmpty)
    }

    func testChapterDoneAndReset() {
        let s = TutorialState(defaults: defaults)
        XCTAssertFalse(s.isDone("meal"))
        s.markDone("meal")
        s.markSeen()
        XCTAssertTrue(s.isDone("meal"))
        s.resetAll()
        XCTAssertFalse(s.isDone("meal"))
        XCTAssertEqual(s.launchAction(), .offerTour)
    }

    // MARK: 章节内容

    func testChaptersWellFormed() {
        let all = TourChapter.all(ctx)
        XCTAssertEqual(all.first?.id, TourChapter.quickStartID)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "章节 id 不重复")
        for c in all {
            XCTAssertFalse(c.steps.isEmpty, c.id)
            XCTAssertEqual(Set(c.steps.map(\.id)).count, c.steps.count, "\(c.id) 步骤 id 不重复")
            for s in c.steps {
                XCTAssertLessThanOrEqual(s.title.count, 15, "\(c.id).\(s.id) 标题太长")
                XCTAssertLessThanOrEqual(s.detail?.count ?? 0, 15, "\(c.id).\(s.id) 第二行太长")
                for target in s.retreat.values {
                    XCTAssertTrue(c.steps.contains { $0.id == target }, "\(c.id).\(s.id) 退回的步骤不存在")
                }
            }
            // 被拦下的保存 / 开始后面紧跟一步退出（取消 / 返回）
            for (i, s) in c.steps.enumerated() where s.kind == .blocked {
                guard c.steps.indices.contains(i + 1), case .go = c.steps[i + 1].kind else {
                    return XCTFail("\(c.id).\(s.id) 后面应引导退出")
                }
            }
        }
    }

    // MARK: 步骤推进

    private func progress(_ id: String) -> TourProgress { TourProgress(chapter: TourChapter.chapter(id, ctx)!) }

    func testPointsAtTabFirst() {
        let p = progress("meal")
        XCTAssertEqual(p.target(currentTab: 0), .tab(2))
        XCTAssertEqual(p.title(currentTab: 0), "先点「饮食」")
        XCTAssertTrue(p.passesThrough(currentTab: 0), "标签栏照常可点")
        XCTAssertEqual(p.target(currentTab: 2), "diet.add")
        XCTAssertFalse(p.passesThrough(currentTab: 2), "＋ 由引导拦下")
    }

    func testTapOpensDemoScreenAndBlockedSaveDoesNothing() {
        var p = progress("labelScan")
        // 在别的标签点亮洞（其实是标签栏）不算
        XCTAssertFalse(p.tapTarget(currentTab: 0).advanced)
        let r = p.tapTarget(currentTab: 2)
        XCTAssertTrue(r.advanced)
        XCTAssertEqual(r.action, "diet.openLabel", "＋ 被拦下，改由引导打开拍营养成分表")
        let cap = p.tapTarget(currentTab: 2)
        XCTAssertEqual(cap.action, "label.demoResult", "点拍照不开相机，直接出示例识别结果")
        for _ in 0..<20 where p.current?.kind != .blocked { p.advance() }
        XCTAssertEqual(p.current?.id, "save")
        XCTAssertFalse(p.tapTarget(currentTab: 2).advanced, "保存被拦下：点了没反应")
        XCTAssertTrue(p.showsNext(currentTab: 2), "只能点「下一步」")
        p.advance()
        XCTAssertEqual(p.current?.id, "cancel")
        XCTAssertTrue(p.handle(.close("labelScan")))
        XCTAssertEqual(p.current?.id, "where")
    }

    func testRetreatWhenSheetClosedEarly() {
        var p = progress("meal")
        p.tapTarget(currentTab: 2)
        XCTAssertEqual(p.current?.id, "pick")
        // 用户下滑关掉了搜索页：回到 ＋ 重新指
        XCTAssertTrue(p.handle(.close("foodSearch")))
        XCTAssertEqual(p.current?.id, "add")
        p.tapTarget(currentTab: 2)
        XCTAssertTrue(p.handle(.open("foodAmount")))
        XCTAssertEqual(p.current?.id, "amount")
        XCTAssertTrue(p.handle(.close("foodAmount")))
        XCTAssertEqual(p.current?.id, "pick")
        XCTAssertFalse(p.handle(.open("settings")), "无关的页面变化不影响")
    }

    func testDoingNextStepEarlyKeepsUp() {
        var p = progress(TourChapter.quickStartID)
        for _ in 0..<20 where p.current?.id != "guide" { p.advance() }
        // 还在讲「使用指南在这里」时就点了返回
        XCTAssertTrue(p.handle(.close("settings")))
        XCTAssertEqual(p.current?.id, "close")
    }

    func testMissingAnchor() {
        var p = progress(TourChapter.quickStartID)
        XCTAssertTrue(p.anchorMissing(), "说明步骤找不到控件就跳过")
        XCTAssertEqual(p.current?.id, "dietAdd")
        for _ in 0..<20 where p.current?.id != "settings" { p.advance() }
        XCTAssertFalse(p.anchorMissing(), "要用户去点的步骤保留")
    }

    // MARK: 询问与开始

    @MainActor
    func testOfferThenStartOrDecline() {
        let c = TutorialCenter()
        c.state = TutorialState(defaults: defaults)
        c.onLaunch()
        XCTAssertEqual(c.phase, .offer([TourChapter.quickStartID]))
        XCTAssertFalse(TutorialCenter.isActive)
        c.declineOffer()
        XCTAssertEqual(c.phase, .idle)
        XCTAssertEqual(c.state.launchAction(), .none, "跳过算看过")
        c.onLaunch()
        XCTAssertEqual(c.phase, .idle, "跳过后再启动不再询问")
    }

    @MainActor
    func testRunChapterToEndMarksDone() {
        let c = TutorialCenter()
        c.state = TutorialState(defaults: defaults)
        c.startChapter("labelScan")
        XCTAssertEqual(c.progress?.current?.id, "add")
        c.tabChanged(2)
        c.tapTarget()
        XCTAssertEqual(c.request?.action, "diet.openLabel")
        for _ in 0..<20 where c.progress?.current?.kind != .go(.close("labelScan")) { c.next() }
        XCTAssertEqual(c.progress?.current?.id, "cancel")
        c.screen("labelScan", open: false)
        XCTAssertEqual(c.progress?.current?.id, "where")
        c.next()
        XCTAssertNil(c.progress)
        XCTAssertTrue(c.state.isDone("labelScan"))
        XCTAssertEqual(c.state.seenVersion, TutorialState.contentVersion)
    }

    @MainActor
    func testExitDoesNotMarkChapterDone() {
        let c = TutorialCenter()
        c.state = TutorialState(defaults: defaults)
        c.startChapter("meal")
        c.finish()
        XCTAssertFalse(c.state.isDone("meal"))
        XCTAssertNil(c.request)
    }

    func testDemoLabelReadingHasMisreads() {
        let r = TourDemo.labelReading
        XCTAssertTrue(r.name.contains("示例"))
        XCTAssertFalse(r.found.contains("energy"), "能量没读到")
        XCTAssertEqual(r.per100.fat, 89)
        XCTAssertGreaterThanOrEqual(r.warnings.count, 2)
        XCTAssertNil(LabelEdit(r).kcal)
    }
}
