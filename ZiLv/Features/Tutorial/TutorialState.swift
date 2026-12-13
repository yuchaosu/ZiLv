import Foundation
import UIKit
import Observation
import WatchConnectivity

/// 使用指南（引导气泡）的状态，存在 UserDefaults：
/// - `tutorialSeenVersion`：看过（或跳过）的指南内容版本，0 = 从没看过
///
/// 以后指南内容有更新时把 `contentVersion` 加 1，并在 `TourStep.whatsNew` 里写上新版本要走的步骤：
/// 看过旧版本的人下次打开时只走新步骤，没看过的人走完整引导。
struct TutorialState {
    /// 当前指南内容版本。1 = 分页介绍（已换成引导气泡），2 = 引导气泡
    static let contentVersion = 2

    static let seenVersionKey = "tutorialSeenVersion"

    let defaults: UserDefaults
    var contentVersion: Int

    init(defaults: UserDefaults = .standard, contentVersion: Int = TutorialState.contentVersion) {
        self.defaults = defaults
        self.contentVersion = contentVersion
    }

    /// 启动时该显示什么（都会先问一句要不要走引导，选了「开始引导」才开始）
    enum LaunchAction: Equatable {
        case none
        /// 完整引导
        case offerTour
        /// 只走这些版本的新步骤（看过旧版本的指南）
        case whatsNew(versions: [Int])
    }

    var seenVersion: Int { defaults.integer(forKey: Self.seenVersionKey) }

    func launchAction() -> LaunchAction {
        let seen = seenVersion
        if seen <= 0 { return .offerTour }
        if seen < contentVersion { return .whatsNew(versions: Array((seen + 1)...contentVersion)) }
        return .none
    }

    /// 走完、跳过或退出：都算看过当前版本
    func markSeen() { defaults.set(contentVersion, forKey: Self.seenVersionKey) }

    // MARK: 章节完成情况（使用指南列表里打 ✓）

    static func chapterKey(_ id: String) -> String { "tour.done.\(id)" }
    func isDone(_ chapter: String) -> Bool { defaults.bool(forKey: Self.chapterKey(chapter)) }
    func markDone(_ chapter: String) { defaults.set(true, forKey: Self.chapterKey(chapter)) }

    // MARK: 进入新功能时的提示（「第一次用这里？跟着走一遍」）

    static let promptsDisabledKey = "tour.prompts.disabled"
    static func promptLaterKey(_ id: String) -> String { "tour.prompt.later.\(id)" }
    static func promptStartedKey(_ id: String) -> String { "tour.prompt.started.\(id)" }
    /// 「以后再说」最多几次；之后这一章不再提示（仍可在 设置 → 使用指南 里看）
    static let maxPromptLater = 2

    /// 「不再提示」/ 设置里关掉「进入新功能时提示引导」：所有章节都不再提示
    var promptsDisabled: Bool {
        get { defaults.bool(forKey: Self.promptsDisabledKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.promptsDisabledKey) }
    }

    func promptLaterCount(_ chapter: String) -> Int { defaults.integer(forKey: Self.promptLaterKey(chapter)) }

    /// 进入这一章的功能时要不要提示：没关提示、没学过、没从提示开始过、「以后再说」没到上限
    func shouldPrompt(_ chapter: String) -> Bool {
        !promptsDisabled && !isDone(chapter) && !defaults.bool(forKey: Self.promptStartedKey(chapter))
            && promptLaterCount(chapter) < Self.maxPromptLater
    }

    /// 「以后再说」：下次进来再问
    func promptLater(_ chapter: String) {
        defaults.set(promptLaterCount(chapter) + 1, forKey: Self.promptLaterKey(chapter))
    }

    /// 从提示开始了这一章（走完或中途退出都不再提示）
    func promptStarted(_ chapter: String) { defaults.set(true, forKey: Self.promptStartedKey(chapter)) }

    /// 调试：回到从没看过
    func resetAll() {
        defaults.removeObject(forKey: Self.seenVersionKey)
        defaults.removeObject(forKey: Self.promptsDisabledKey)
        for c in TourChapter.allIDs {
            defaults.removeObject(forKey: Self.chapterKey(c))
            defaults.removeObject(forKey: Self.promptLaterKey(c))
            defaults.removeObject(forKey: Self.promptStartedKey(c))
        }
    }
}


// MARK: - 引导步骤

/// 引导要指向的控件。在控件上加 `.tourAnchor("diet.add")` 登记位置；标签栏按钮和导航栏返回按钮由 `BarLocator` 找
struct TourAnchor: Hashable, ExpressibleByStringLiteral, CustomStringConvertible {
    let id: String
    init(_ id: String) { self.id = id }
    init(stringLiteral value: String) { id = value }
    static func tab(_ i: Int) -> TourAnchor { TourAnchor("tab.\(i)") }
    /// 当前最上层页面导航栏左上角的返回按钮
    static let navBack = TourAnchor("nav.back")
    var tabIndex: Int? { id.hasPrefix("tab.") ? Int(id.dropFirst(4)) : nil }
    var description: String { id }
}

/// 页面变化（打开 / 关闭某个页面、切标签），由页面上的 `.tourScreen(...)` 报告。只换页面，不产生数据
struct TourEvent: Hashable, ExpressibleByStringLiteral, CustomStringConvertible {
    let id: String
    init(_ id: String) { self.id = id }
    init(stringLiteral value: String) { id = value }
    static func open(_ screen: String) -> TourEvent { TourEvent(screen + ".open") }
    static func close(_ screen: String) -> TourEvent { TourEvent(screen + ".close") }
    static func tab(_ i: Int) -> TourEvent { TourEvent("tab.\(i)") }
    var description: String { id }
}

/// 引导让页面做的事（打开某个页面、滚到某一行、换成演示数据），页面用 `.onTourRequest(...)` 响应
struct TourAction: Hashable, ExpressibleByStringLiteral, CustomStringConvertible {
    let id: String
    init(_ id: String) { self.id = id }
    init(stringLiteral value: String) { id = value }
    var description: String { id }
}

/// 引导的一步：一句话指令，指向真实控件。
///
/// 引导只是演示，绝不产生数据：
/// - `.tap`：点亮洞由引导拦下，不触发控件；可以顺带让页面打开某个页面（如打开演示的识别结果）
/// - `.go`：只换页面的控件（标签栏、进入设置、取消、返回、关闭）照常生效，页面换过来后进入下一步
/// - `.blocked`：保存 / 开始之类的按钮：点了没反应，气泡里只有「下一步」，接着引导用户退出
/// - `.info`：说明，点「下一步」
/// - `.explore`：说明，但亮洞里的控件可以试着用（如改一个识别错的数，不会保存），点「下一步」
struct TourStep: Equatable, Identifiable {
    enum Kind: Equatable {
        case tap(TourAction?)
        case go(TourEvent)
        case blocked
        case info
        case explore
    }

    let id: String
    /// 这一步在哪个标签；不在这个标签时先指向标签栏
    var tab: Int?
    /// nil = 居中显示
    var anchor: TourAnchor?
    let title: String
    var detail: String?
    var kind: Kind
    /// 进入这一步时让页面做的事（如滚到这一行）
    var onEnter: TourAction?
    /// 页面提前关了（如用户下滑关掉了弹出页）：回到哪一步重新指
    var retreat: [TourEvent: String] = [:]

    init(_ id: String, tab: Int? = nil, anchor: TourAnchor? = nil, _ title: String, _ detail: String? = nil,
         _ kind: Kind = .info, onEnter: TourAction? = nil, retreat: [TourEvent: String] = [:]) {
        self.id = id; self.tab = tab; self.anchor = anchor; self.title = title; self.detail = detail
        self.kind = kind; self.onEnter = onEnter; self.retreat = retreat
    }

    /// 点亮洞时交给真实控件
    var passesThrough: Bool {
        switch kind {
        case .go, .explore: true
        case .tap, .blocked, .info: false
        }
    }
    /// 气泡显示「下一步」（否则显示「跳过这步」，等用户去点）
    var showsNext: Bool { kind == .info || kind == .blocked || kind == .explore }
}

/// 使用指南的一章
struct TourChapter: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
    let steps: [TourStep]
    /// 第一次进入这个功能时（页面打开 / 切到标签）提示「第一次用这里？跟着走一遍」；nil = 只在使用指南列表里
    var trigger: TourEvent? = nil
    /// 从提示开始时从哪一步开始（已经在这个页面了，跳过「怎么走到这里」的几步）；nil = 第一步
    var entryStep: String? = nil

    /// 从提示开始时先让当前页面做的事（如把真实页面换成示例数据）
    var entryAction: TourAction? = nil

    /// 声明进入功能时的提示：`TourChapter(...).triggered(by: .open("labelScan"), startingAt: "capture")`
    /// `prepare`：从提示开始时先发给当前页面的请求（如 "myFoods.useDemo" 换成示例数据），nil = 不用
    func triggered(by event: TourEvent, startingAt step: String? = nil, prepare: TourAction? = nil) -> TourChapter {
        var c = self
        c.trigger = event
        c.entryStep = step
        c.entryAction = prepare
        return c
    }

    /// 从提示开始时的第一步
    var entryIndex: Int { entryStep.flatMap { id in steps.firstIndex { $0.id == id } } ?? 0 }

    /// 这个页面变化会提示哪一章（没学过、没关提示……由 `TutorialState.shouldPrompt` 再判断）
    static func triggered(by event: TourEvent, in chapters: [TourChapter]) -> TourChapter? {
        chapters.first { $0.trigger == event }
    }
}

/// 引导进行到哪一步（纯数据，便于测试）
struct TourProgress: Equatable {
    var chapter: String
    var steps: [TourStep]
    var index = 0

    init(chapter: TourChapter, index: Int = 0) {
        self.chapter = chapter.id
        self.steps = chapter.steps
        self.index = index
    }

    var current: TourStep? { steps.indices.contains(index) ? steps[index] : nil }
    var isFinished: Bool { index >= steps.count }
    var isLast: Bool { index == steps.count - 1 }
    /// 「2/7」
    var counter: String { "\(min(index + 1, steps.count))/\(steps.count)" }

    /// 当前要先切到的标签（nil = 已在正确的标签）
    func pendingTab(currentTab: Int) -> Int? {
        guard let t = current?.tab, t != currentTab else { return nil }
        return t
    }

    /// 现在该指向的控件：不在这一步的标签时先指向标签栏
    func target(currentTab: Int) -> TourAnchor? {
        if let t = pendingTab(currentTab: currentTab) { return .tab(t) }
        return current?.anchor
    }

    /// 点亮洞时是否交给真实控件（切标签、换页面）；否则由引导拦下
    func passesThrough(currentTab: Int) -> Bool {
        pendingTab(currentTab: currentTab) != nil || (current?.passesThrough ?? false)
    }

    func showsNext(currentTab: Int) -> Bool {
        pendingTab(currentTab: currentTab) == nil && (current?.showsNext ?? false)
    }

    /// 气泡标题：要先切标签时是「先点「训练」」
    func title(currentTab: Int) -> String {
        if let t = pendingTab(currentTab: currentTab) { return "先点「\(TourChapter.tabNames[t])」" }
        return current?.title ?? ""
    }

    func detail(currentTab: Int) -> String? {
        if pendingTab(currentTab: currentTab) != nil { return current?.title }
        return current?.detail
    }

    /// 点了被引导拦下的亮洞。返回要让页面做的事
    mutating func tapTarget(currentTab: Int) -> (advanced: Bool, action: TourAction?) {
        guard !passesThrough(currentTab: currentTab), let s = current else { return (false, nil) }
        switch s.kind {
        case .tap(let a): index += 1; return (true, a)
        case .info: index += 1; return (true, nil)
        case .blocked, .go, .explore: return (false, nil)   // 保存 / 开始：点了没反应
        }
    }

    /// 页面变化：是这一步要的就进入下一步；用户提前做了下一步要的也跟上；页面提前关了就退回去重新指
    @discardableResult
    mutating func handle(_ event: TourEvent) -> Bool {
        guard let s = current else { return false }
        if s.kind == .go(event) { index += 1; return true }
        if steps.indices.contains(index + 1), steps[index + 1].kind == .go(event) { index += 2; return true }
        if let back = s.retreat[event], let i = steps.firstIndex(where: { $0.id == back }) { index = i; return true }
        return false
    }

    /// 「下一步」/「跳过这步」
    @discardableResult
    mutating func advance() -> Bool {
        guard !isFinished else { return false }
        index += 1
        return true
    }

    /// 一直找不到要指向的控件：说明步骤跳过；其他步骤保留（显示不挡操作的小气泡）
    @discardableResult
    mutating func anchorMissing() -> Bool {
        guard let s = current, s.kind == .info || s.kind == .explore, s.anchor != nil else { return false }
        index += 1
        return true
    }
}

/// 页面请求：引导让某个页面做某件事（打开、滚动、换成演示数据）
struct TourRequest: Equatable {
    let id = UUID()
    let action: TourAction
}

/// 界面用的共享状态
@MainActor
@Observable
final class TutorialCenter {
    static let shared = TutorialCenter()

    var state = TutorialState()

    enum Phase: Equatable {
        case idle
        /// 先问要不要走引导（「快速上手」）
        case offer([String])
        /// 进入新功能时的提示（不挡操作）：这一章、在哪个页面提示的
        case prompt(chapter: String, screen: String?)
        case running(TourProgress)
    }

    var phase: Phase = .idle
    /// 主界面当前标签（MainTabView 同步过来）
    private(set) var tab = 0
    /// 登记的控件位置（窗口坐标）
    var anchors: [TourAnchor: CGRect] = [:]
    /// 控件对应的 UIKit 探针：引导进行中定时直接读位置（页面推入 / 返回、滚动时 SwiftUI 的位置回调可能漏掉）
    @ObservationIgnored var anchorProbes: [TourAnchor: TourProbeRef] = [:]
    /// 正在显示的页面（`.tourScreen`）
    private(set) var openScreens: Set<String> = []
    /// 正在做的事（训练中、户外记录中……）：这时不提示引导
    private(set) var busy: Set<String> = []
    @ObservationIgnored private var promptTask: Task<Void, Never>?
    /// 页面打开后等多久再提示（等弹出 / 推入动画结束）；测试里设为 0
    @ObservationIgnored var promptDelay: Duration = .milliseconds(800)
    /// 等页面响应的请求（按顺序排队：点亮洞的请求和下一步的 onEnter 都会送到）
    var requests: [TourRequest] = []
    /// 最早的一个（测试用）
    var request: TourRequest? { requests.first }

    func post(_ action: TourAction) { requests.append(TourRequest(action: action)) }

    /// 页面取走发给它的请求（同一个动作排了几次只执行一次）
    func take(_ action: TourAction) -> Bool {
        guard requests.contains(where: { $0.action == action }) else { return false }
        requests.removeAll { $0.action == action }
        return true
    }
    /// 演示页（教怎么关闭弹出的页面）
    var demoSheet = false
    /// 浮层可以点的区域（浮层窗口据此决定触摸给浮层还是给下面的 App）
    @ObservationIgnored var hitRegion = TourHitRegion()

    var progress: TourProgress? {
        if case .running(let p) = phase { return p }
        return nil
    }

    /// 引导进行中：保存 / 开始之类的操作一律不执行（保险）
    static var isActive: Bool { shared.progress != nil }

    /// 启动参数里要求跳过引导（界面测试、调试截图）
    static var launchSuppressed: Bool {
        #if DEBUG
        let d = UserDefaults.standard
        if let s = d.string(forKey: "debugScreen") { return !debugTourScreens.contains(s) }
        return d.bool(forKey: "skipTutorial") || d.bool(forKey: "seedDemo") || d.bool(forKey: "resetData")
        #else
        return false
        #endif
    }

    /// 进入新功能时的提示：界面测试、调试截图时不提示（`-tourPrompts YES` 强制打开）
    static var promptsSuppressed: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "tourPrompts") { return false }
        #endif
        return launchSuppressed
    }

    /// 由引导自己处理、不走调试全屏页的 `-debugScreen`
    nonisolated static let debugTourScreens: Set<String> = ["tour", "touroffer", "tourlist"]

    static var context: TourChapter.Context {
        TourChapter.Context(watchSupported: WCSession.isSupported(), coachConfigured: CoachSettings.isConfigured)
    }

    /// 主界面出现时调用：第一次使用 / 指南有新版本时先问要不要走引导
    func onLaunch() {
        #if DEBUG
        let d = UserDefaults.standard
        // `-resetTutorial YES`：回到从没看过
        if d.bool(forKey: "resetTutorial") { state.resetAll() }
        switch d.string(forKey: "debugScreen") {
        case "touroffer":
            phase = .offer([TourChapter.quickStartID]); return
        case "tour":
            // `-debugTourChapter <id>`（默认快速上手）`-debugTourStep N`：直接从这一章第 N 步开始（从 0 开始）
            let id = d.string(forKey: "debugTourChapter") ?? TourChapter.quickStartID
            if let c = TourChapter.chapter(id, Self.context) {
                start(TourProgress(chapter: c, index: min(max(0, d.integer(forKey: "debugTourStep")), c.steps.count - 1)))
            }
            return
        default: break
        }
        #endif
        guard !Self.launchSuppressed, phase == .idle else { return }
        switch state.launchAction() {
        case .none: break
        case .offerTour: phase = .offer([TourChapter.quickStartID])
        case .whatsNew(let v):
            let ids = TourChapter.whatsNew(v)
            if ids.isEmpty { state.markSeen() } else { phase = .offer(ids) }
        }
    }

    /// 初始化：回到没开始过任何引导（看过哪些章节存在 UserDefaults，已一并清空）
    func resetForAppReset() {
        promptTask?.cancel()
        requests = []
        demoSheet = false
        phase = .idle
    }

    /// 「开始引导」
    func acceptOffer() {
        guard case .offer(let ids) = phase, let id = ids.first, let c = TourChapter.chapter(id, Self.context) else { return finish() }
        start(TourProgress(chapter: c))
    }

    /// 「跳过」：算看过，以后在设置里可以再看
    func declineOffer() { finish() }

    /// 使用指南里点某一章
    func startChapter(_ id: String) {
        guard let c = TourChapter.chapter(id, Self.context) else { return }
        start(TourProgress(chapter: c))
    }

    func tabChanged(_ t: Int) {
        tab = t
        event(.tab(t))
    }

    func screen(_ name: String, open: Bool) {
        if open { openScreens.insert(name) } else { openScreens.remove(name) }
        if name == TourChapter.demoSheetScreen, !open { demoSheet = false }
        // 提示所在的页面关了：提示一起收起（不算「以后再说」）
        if !open, case .prompt(_, let s) = phase, s == name { dismissPrompt() }
        event(open ? .open(name) : .close(name))
    }

    /// 训练中、户外记录中等：`.tourBusy("session")` 报告，这时不提示引导
    func setBusy(_ name: String, _ on: Bool) {
        if on { busy.insert(name); if case .prompt = phase { dismissPrompt() } } else { busy.remove(name) }
    }

    // MARK: 进入新功能时的提示

    /// 页面变化：是某一章的入口、这一章还该提示，就等页面稳定后提示（同一次进入最多提示一次）
    private func maybePrompt(_ e: TourEvent) {
        guard phase == .idle, busy.isEmpty, !Self.promptsSuppressed,
              let c = TourChapter.triggered(by: e, in: TourChapter.all(Self.context)), state.shouldPrompt(c.id) else { return }
        let screen: String? = e.id.hasSuffix(".open") ? String(e.id.dropLast(5)) : nil
        promptTask?.cancel()
        promptTask = Task { @MainActor [weak self] in
            // 等弹出 / 推入动画结束；期间页面又关了、开始了别的引导、开始训练了都不提示
            try? await Task.sleep(for: self?.promptDelay ?? .zero)
            guard let self, !Task.isCancelled, self.phase == .idle, self.busy.isEmpty else { return }
            if let screen, !self.openScreens.contains(screen) { return }
            if e.id.hasPrefix("tab."), self.tab != Int(e.id.dropFirst(4)) { return }
            self.phase = .prompt(chapter: c.id, screen: screen)
        }
    }

    var promptChapter: TourChapter? {
        guard case .prompt(let id, _) = phase else { return nil }
        return TourChapter.chapter(id, Self.context)
    }

    /// 「开始」：从当前页面开始这一章
    func acceptPrompt() {
        guard let c = promptChapter else { return dismissPrompt() }
        state.promptStarted(c.id)
        if let a = c.entryAction { post(a) }
        start(TourProgress(chapter: c, index: c.entryIndex))
    }

    /// 「以后再说」：下次进来再问（有次数上限）
    func laterPrompt() {
        if let c = promptChapter { state.promptLater(c.id) }
        dismissPrompt()
    }

    /// 「不再提示」：所有进入新功能时的提示都关掉（设置 → 使用指南 里可以再打开）
    func neverPrompt() {
        state.promptsDisabled = true
        dismissPrompt()
    }

    private func dismissPrompt() {
        guard case .prompt = phase else { return }
        phase = .idle
        hitRegion = TourHitRegion()
    }

    func isOpen(_ screen: String) -> Bool { openScreens.contains(screen) }

    private func event(_ e: TourEvent) {
        if progress != nil { update { $0.handle(e) } } else { maybePrompt(e) }
    }

    /// 点了被引导拦下的亮洞
    func tapTarget() {
        guard var p = progress else { return }
        let r = p.tapTarget(currentTab: tab)
        guard r.advanced else { return }
        if let a = r.action { post(a) }
        apply(p)
    }

    /// 「下一步」/「跳过这步」
    func next() { update { $0.advance() } }

    func anchorMissing() { update { $0.anchorMissing() } }

    /// 走完：这一章打 ✓
    private func complete(_ p: TourProgress) {
        state.markDone(p.chapter)
        finish()
    }

    /// 「退出引导」/ 走完
    func finish() {
        state.markSeen()
        phase = .idle
        demoSheet = false
        requests = []
        hitRegion = TourHitRegion()
    }

    private func start(_ p: TourProgress) { apply(p) }

    private func update(_ change: (inout TourProgress) -> Bool) {
        guard var p = progress, change(&p) else { return }
        apply(p)
    }

    private func apply(_ p: TourProgress) {
        if p.isFinished { complete(p); return }
        phase = .running(p)
        guard let s = p.current else { return }
        if let a = s.onEnter { post(a) }
        if s.onEnter == TourChapter.openDemoSheet { demoSheet = true }
        // 这一步要的页面已经是那样了（比如已经在设置页、已经关了）：直接进入下一步
        if case .go(let e) = s.kind, alreadySatisfied(e) { update { $0.advance() } }
    }

    private func alreadySatisfied(_ e: TourEvent) -> Bool {
        if e.id.hasPrefix("tab."), let t = Int(e.id.dropFirst(4)) { return tab == t }
        if e.id.hasSuffix(".open") { return openScreens.contains(String(e.id.dropLast(5))) }
        return false
    }
}

/// 浮层窗口的点击区域（窗口坐标）
struct TourHitRegion: Equatable {
    /// 压暗了整屏（亮洞以外的地方点了没反应）
    var dimmed = false
    var hole: CGRect?
    /// 亮洞交给下面的真实控件
    var holePassesThrough = false
    var bubble: CGRect?

    /// 这一点的触摸归浮层（true）还是交给下面的 App（false）
    func blocks(_ p: CGPoint) -> Bool {
        if bubble?.contains(p) == true { return true }
        if let hole, hole.contains(p) { return !holePassesThrough }
        return dimmed
    }
}

/// 控件位置探针的弱引用
final class TourProbeRef {
    weak var view: UIView?
    init(_ view: UIView) { self.view = view }
}
