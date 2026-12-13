import XCTest
@testable import ZiLv

/// 使用指南与页面提示的状态（独立的 UserDefaults，不碰真实设置）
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

    func testFirstRunShowsFullTutorial() {
        let s = TutorialState(defaults: defaults)
        XCTAssertEqual(s.seenVersion, 0)
        XCTAssertEqual(s.launchAction(), .fullTutorial)
    }

    func testSkipOrFinishMarksSeen() {
        let s = TutorialState(defaults: defaults)
        s.markSeen()
        XCTAssertEqual(s.seenVersion, TutorialState.contentVersion)
        XCTAssertEqual(s.launchAction(), .none)
        // 再次启动仍然不显示
        XCTAssertEqual(TutorialState(defaults: defaults).launchAction(), .none)
    }

    func testReplayKeepsSeenState() {
        let s = TutorialState(defaults: defaults)
        s.markSeen()
        // 设置里重看：看完再记一次，仍是当前版本，不会触发新功能
        s.markSeen()
        XCTAssertEqual(s.launchAction(), .none)
        XCTAssertEqual(s.seenVersion, 1)
    }

    func testVersionBumpShowsWhatsNew() {
        TutorialState(defaults: defaults, contentVersion: 1).markSeen()
        let v3 = TutorialState(defaults: defaults, contentVersion: 3)
        XCTAssertEqual(v3.launchAction(), .whatsNew(versions: [2, 3]))
        v3.markSeen()
        XCTAssertEqual(v3.launchAction(), .none)
        // 从没看过的人在新版本上仍看完整指南
        let fresh = UserDefaults(suiteName: suite + "-fresh")!
        defer { fresh.removePersistentDomain(forName: suite + "-fresh") }
        XCTAssertEqual(TutorialState(defaults: fresh, contentVersion: 3).launchAction(), .fullTutorial)
    }

    func testCurrentContentHasPagesAndWhatsNew() {
        XCTAssertTrue((5...7).contains(TutorialContent.pages.count))
        XCTAssertFalse(TutorialContent.whatsNewPages([TutorialState.contentVersion]).isEmpty)
    }

    func testTipsWaitForTutorialAndShowOnce() {
        let s = TutorialState(defaults: defaults)
        XCTAssertFalse(s.shouldShowTip(.dietAdd), "指南没看过时不弹提示")
        s.markSeen()
        XCTAssertTrue(s.shouldShowTip(.dietAdd))
        s.markTipSeen(.dietAdd)
        XCTAssertFalse(s.shouldShowTip(.dietAdd))
        XCTAssertTrue(s.shouldShowTip(.coachRun))
    }

    func testTipOrderingOnSameScreen() {
        let s = TutorialState(defaults: defaults)
        s.markSeen()
        XCTAssertFalse(s.shouldShowTip(.quickWorkout), "随时练提示排在训练计划提示之后")
        s.markTipSeen(.trainingPlan)
        XCTAssertTrue(s.shouldShowTip(.quickWorkout))
    }

    func testDisableTipsResetsNothingElse() {
        let s = TutorialState(defaults: defaults)
        s.markSeen()
        s.markTipSeen(.dietAdd)
        s.disableTips()
        for t in TipID.allCases { XCTAssertFalse(s.shouldShowTip(t)) }
        XCTAssertEqual(s.launchAction(), .none, "不再提示不影响指南状态")
        XCTAssertTrue(s.isTipSeen(.dietAdd))
        XCTAssertFalse(s.isTipSeen(.coachRun))
        // 设置里重新显示页面提示
        s.resetTips()
        XCTAssertTrue(s.shouldShowTip(.dietAdd))
        XCTAssertEqual(s.launchAction(), .none)
    }

    func testResetAll() {
        let s = TutorialState(defaults: defaults)
        s.markSeen(); s.markTipSeen(.coachRun); s.disableTips()
        s.resetAll()
        XCTAssertEqual(s.launchAction(), .fullTutorial)
        XCTAssertFalse(s.tipsDisabled)
        XCTAssertFalse(s.isTipSeen(.coachRun))
    }
}
