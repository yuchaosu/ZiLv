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
        _ = p.tapTarget(currentTab: 2)
        XCTAssertEqual(p.current?.id, "pick")
        // 用户下滑关掉了搜索页：回到 ＋ 重新指
        XCTAssertTrue(p.handle(.close("foodSearch")))
        XCTAssertEqual(p.current?.id, "add")
        _ = p.tapTarget(currentTab: 2)
        XCTAssertTrue(p.handle(.open("foodAmount")))
        XCTAssertEqual(p.current?.id, "amount")
        XCTAssertTrue(p.handle(.close("foodAmount")))
        XCTAssertEqual(p.current?.id, "pick")
        XCTAssertFalse(p.handle(.open("settings")), "无关的页面变化不影响")
    }

    func testDoingNextStepEarlyKeepsUp() {
        var p = progress(TourChapter.quickStartID)
        for _ in 0..<20 where p.current?.id != "training" { p.advance() }
        // 还在讲训练页时就自己点了「日历」
        XCTAssertTrue(p.handle(.tab(1)))
        XCTAssertEqual(p.current?.id, "settings")
    }

    func testQuickStartOnlyMainEntries() {
        let q = TourChapter.chapter(TourChapter.quickStartID, ctx)!
        XCTAssertLessThanOrEqual(q.steps.count, 7, "快速上手只讲主要入口")
        XCTAssertNil(q.trigger, "快速上手不在进入功能时提示")
        // 不深入具体功能：没有拦下的保存 / 开始，也不打开记录页
        XCTAssertFalse(q.steps.contains { $0.kind == .blocked })
        XCTAssertFalse(q.steps.contains { if case .tap = $0.kind { true } else { false } })
        for tab in [0, 2, 3, 4] { XCTAssertTrue(q.steps.contains { $0.tab == tab }, "讲到标签 \(tab)") }
        XCTAssertTrue(q.steps.contains { $0.anchor == .tab(1) }, "讲到日历")
        XCTAssertTrue(q.steps.contains { $0.anchor == .navBack }, "教返回")
    }

    func testChapterTriggers() {
        let all = TourChapter.all(ctx)
        XCTAssertEqual(TourChapter.triggered(by: .open("labelScan"), in: all)?.id, "labelScan")
        XCTAssertEqual(TourChapter.triggered(by: .open("foodSearch"), in: all)?.id, "meal")
        XCTAssertEqual(TourChapter.triggered(by: .open("barPathHome"), in: all)?.id, "barPath")
        XCTAssertEqual(TourChapter.triggered(by: .open("outdoorHome"), in: all)?.id, "outdoor")
        XCTAssertNil(TourChapter.triggered(by: .open("settings"), in: all))
        // 每个入口最多对应一章；从提示开始时跳过「怎么走到这里」
        let triggers = all.compactMap(\.trigger)
        XCTAssertEqual(Set(triggers).count, triggers.count)
        let label = TourChapter.chapter("labelScan", ctx)!
        XCTAssertEqual(label.steps[label.entryIndex].id, "capture")
        for c in all where c.entryStep != nil {
            XCTAssertTrue(c.steps.contains { $0.id == c.entryStep }, "\(c.id) 的起始步骤不存在")
        }
    }

    // MARK: 进入新功能时的提示

    func testPromptRules() {
        let s = TutorialState(defaults: defaults)
        XCTAssertTrue(s.shouldPrompt("meal"), "第一次跳过了快速上手也照样提示")
        // 以后再说：再问，最多 maxPromptLater 次
        for _ in 0..<TutorialState.maxPromptLater {
            XCTAssertTrue(s.shouldPrompt("meal"))
            s.promptLater("meal")
        }
        XCTAssertFalse(s.shouldPrompt("meal"), "「以后再说」到上限后不再提示")
        XCTAssertTrue(s.shouldPrompt("labelScan"), "只影响这一章")
        // 开始过（走完或中途退出）不再提示
        s.promptStarted("labelScan")
        XCTAssertFalse(s.shouldPrompt("labelScan"))
        // 学过的不提示
        s.markDone("barPath")
        XCTAssertFalse(s.shouldPrompt("barPath"))
        // 不再提示：全部关掉
        XCTAssertTrue(s.shouldPrompt("outdoor"))
        s.promptsDisabled = true
        XCTAssertFalse(s.shouldPrompt("outdoor"))
        s.promptsDisabled = false
        XCTAssertTrue(s.shouldPrompt("outdoor"))
        s.resetAll()
        XCTAssertTrue(s.shouldPrompt("meal"))
        XCTAssertTrue(s.shouldPrompt("labelScan"))
    }

    @MainActor
    private func center() -> TutorialCenter {
        let c = TutorialCenter()
        c.state = TutorialState(defaults: defaults)
        c.state.markSeen()
        c.promptDelay = .zero
        return c
    }

    @MainActor
    private func settle() async { for _ in 0..<5 { await Task.yield() } }

    @MainActor
    func testPromptOnFirstOpenThenStartFromCurrentScreen() async {
        let c = center()
        c.screen("labelScan", open: true)
        await settle()
        XCTAssertEqual(c.phase, .prompt(chapter: "labelScan", screen: "labelScan"))
        XCTAssertFalse(TutorialCenter.isActive, "提示不算引导进行中")
        c.acceptPrompt()
        XCTAssertEqual(c.progress?.chapter, "labelScan")
        XCTAssertEqual(c.progress?.current?.id, "capture", "已经在这一页：从「点这里拍照」开始")
        c.finish()
        // 中途退出后再进来不再提示
        c.screen("labelScan", open: false)
        c.screen("labelScan", open: true)
        await settle()
        XCTAssertEqual(c.phase, .idle)
    }

    @MainActor
    func testPromptLaterNeverAndClose() async {
        let c = center()
        // 以后再说：下次进来再问，到上限后不再问
        for _ in 0..<TutorialState.maxPromptLater {
            c.screen("foodSearch", open: true)
            await settle()
            XCTAssertEqual(c.phase, .prompt(chapter: "meal", screen: "foodSearch"))
            c.laterPrompt()
            XCTAssertEqual(c.phase, .idle)
            c.screen("foodSearch", open: false)
        }
        c.screen("foodSearch", open: true)
        await settle()
        XCTAssertEqual(c.phase, .idle)

        // 页面关了：提示一起收起，不算以后再说
        c.screen("barPathHome", open: true)
        await settle()
        XCTAssertEqual(c.phase, .prompt(chapter: "barPath", screen: "barPathHome"))
        c.screen("barPathHome", open: false)
        XCTAssertEqual(c.phase, .idle)
        XCTAssertEqual(c.state.promptLaterCount("barPath"), 0)

        // 不再提示：所有章节都不提示
        c.screen("barPathHome", open: true)
        await settle()
        c.neverPrompt()
        c.screen("outdoorHome", open: true)
        await settle()
        XCTAssertEqual(c.phase, .idle)
        XCTAssertTrue(c.state.promptsDisabled)
    }

    @MainActor
    func testNoPromptWhileBusyOrTouring() async {
        let c = center()
        // 训练中不提示
        c.setBusy("session", true)
        c.screen("labelScan", open: true)
        await settle()
        XCTAssertEqual(c.phase, .idle)
        c.setBusy("session", false)
        c.screen("labelScan", open: false)
        // 另一章引导进行中：引导自己打开的页面不提示
        c.startChapter("meal")
        c.screen("labelScan", open: true)
        await settle()
        XCTAssertEqual(c.progress?.chapter, "meal")
        c.finish()
        c.screen("labelScan", open: false)
        // 页面打开后马上又关了（还没等到提示）：不提示
        c.promptDelay = .milliseconds(200)
        c.screen("labelScan", open: true)
        c.screen("labelScan", open: false)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(c.phase, .idle)
        XCTAssertTrue(c.state.shouldPrompt("labelScan"), "没提示过，下次还会提示")
    }

    func testMissingAnchor() {
        var p = progress(TourChapter.quickStartID)
        XCTAssertTrue(p.anchorMissing(), "说明步骤找不到控件就跳过")
        XCTAssertEqual(p.current?.id, "dietAdd")
        for _ in 0..<20 where p.current?.id != "settings" { p.advance() }
        XCTAssertEqual(p.current?.id, "settings")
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

    /// 点亮洞的请求和下一步的 onEnter 都要送到（以前后一个会把前一个覆盖掉）
    @MainActor
    func testTapRequestNotOverwrittenByNextOnEnter() {
        let c = TutorialCenter()
        c.state = TutorialState(defaults: defaults)
        let chapter = TourChapter(id: "t", title: "t", symbol: "circle", steps: [
            TourStep("open", anchor: "x.open", "点这里", nil, .tap("x.open")),
            TourStep("scroll", anchor: "x.row", "看这一行", onEnter: "x.scroll"),
        ])
        c.phase = .running(TourProgress(chapter: chapter))
        c.tapTarget()
        XCTAssertEqual(c.requests.map(\.action), ["x.open", "x.scroll"], "按顺序排队")
        XCTAssertTrue(c.take("x.scroll"))
        XCTAssertEqual(c.requests.map(\.action), ["x.open"], "各页面取走自己的，不影响别的")
        XCTAssertTrue(c.take("x.open"))
        XCTAssertFalse(c.take("x.open"), "只执行一次")
        c.post("x.open")
        c.finish()
        XCTAssertTrue(c.requests.isEmpty, "退出时清掉没送到的请求")
    }
}
