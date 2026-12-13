import Foundation
import Observation

/// 使用指南（首次使用的教学）与页面提示的状态，全部存在 UserDefaults：
/// - `tutorialSeenVersion`：看过（或跳过）的指南内容版本，0 = 从没看过
/// - `tip.<id>.seen`：某个页面提示已经显示过
/// - `tipsDisabled`：点过「不再提示」，之后不再显示任何页面提示（不影响指南）
///
/// 以后指南内容有更新时把 `contentVersion` 加 1，并在 `TutorialContent.whatsNew` 里写上新版本的内容：
/// 看过旧版本的人下次打开时只看「新功能」，没看过的人看完整指南。
struct TutorialState {
    /// 当前指南内容版本
    static let contentVersion = 1

    static let seenVersionKey = "tutorialSeenVersion"
    static let tipsDisabledKey = "tipsDisabled"
    static func tipKey(_ tip: TipID) -> String { "tip.\(tip.rawValue).seen" }

    let defaults: UserDefaults
    var contentVersion: Int

    init(defaults: UserDefaults = .standard, contentVersion: Int = TutorialState.contentVersion) {
        self.defaults = defaults
        self.contentVersion = contentVersion
    }

    /// 启动时该显示什么
    enum LaunchAction: Equatable {
        case none
        /// 完整指南
        case fullTutorial
        /// 只显示这些版本的新功能（看过旧版本的指南）
        case whatsNew(versions: [Int])
    }

    var seenVersion: Int { defaults.integer(forKey: Self.seenVersionKey) }

    func launchAction() -> LaunchAction {
        let seen = seenVersion
        if seen <= 0 { return .fullTutorial }
        if seen < contentVersion { return .whatsNew(versions: Array((seen + 1)...contentVersion)) }
        return .none
    }

    /// 看完或跳过：都算看过当前版本
    func markSeen() { defaults.set(contentVersion, forKey: Self.seenVersionKey) }

    // MARK: 页面提示

    var tipsDisabled: Bool { defaults.bool(forKey: Self.tipsDisabledKey) }

    func isTipSeen(_ tip: TipID) -> Bool { defaults.bool(forKey: Self.tipKey(tip)) }

    /// 这个提示现在能不能显示：没关掉提示、指南已看过、自己没显示过、排在它前面的提示已显示过
    func shouldShowTip(_ tip: TipID) -> Bool {
        guard !tipsDisabled, seenVersion > 0, !isTipSeen(tip) else { return false }
        if let before = tip.after, !isTipSeen(before) { return false }
        return true
    }

    func markTipSeen(_ tip: TipID) { defaults.set(true, forKey: Self.tipKey(tip)) }

    /// 「不再提示」：只关掉页面提示，指南状态不变
    func disableTips() { defaults.set(true, forKey: Self.tipsDisabledKey) }

    /// 设置里「重新显示页面提示」
    func resetTips() {
        defaults.removeObject(forKey: Self.tipsDisabledKey)
        for t in TipID.allCases { defaults.removeObject(forKey: Self.tipKey(t)) }
    }

    /// 调试：指南和提示都回到从没看过
    func resetAll() {
        defaults.removeObject(forKey: Self.seenVersionKey)
        resetTips()
    }
}

/// 页面提示（第一次进入某些页面时在按钮旁边弹出的小气泡）
enum TipID: String, CaseIterable, Identifiable {
    case dietAdd, trainingPlan, quickWorkout, coachRun
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dietAdd: "从这里记饮食"
        case .trainingPlan: "训练计划在这里"
        case .quickWorkout: "随时练"
        case .coachRun: "智能分析"
        }
    }

    var message: String {
        switch self {
        case .dietAdd: "搜索食物库、扫条码、拍营养成分表、自制菜谱都在 ＋ 里。数量由你自己填。"
        case .trainingPlan: "切到「计划」看滚动计划：今天休息、跳过、换成别的，出差时也能临时调整。"
        case .quickWorkout: "不在计划里？练一两个动作几组就走，照常记进历史，不打乱计划。"
        case .coachRun: "点一下分析最近的饮食和训练，结果显示在各页面原有的建议里。"
        }
    }

    var symbol: String {
        switch self {
        case .dietAdd: "plus.circle"
        case .trainingPlan: "calendar.badge.clock"
        case .quickWorkout: "bolt.fill"
        case .coachRun: "sparkles"
        }
    }

    /// 同一页有多个提示时，等前一个显示过再显示这个
    var after: TipID? {
        switch self {
        case .quickWorkout: .trainingPlan
        default: nil
        }
    }
}

/// 界面用的共享状态：指南是否正在显示、哪个提示正在显示（同一时间最多一个）
@Observable
final class TutorialCenter {
    static let shared = TutorialCenter()

    var state = TutorialState()
    /// 指南 / 新功能正在全屏显示（这时不弹页面提示）
    var presenting: TutorialPresentation?
    /// 正在显示的页面提示
    var activeTip: TipID?
    /// 变化时让各页面重新判断提示
    private(set) var revision = 0

    enum TutorialPresentation: Identifiable, Equatable {
        case full(replay: Bool)
        case whatsNew([Int])
        var id: String {
            switch self {
            case .full(let r): "full-\(r)"
            case .whatsNew(let v): "new-\(v.map(String.init).joined(separator: ","))"
            }
        }
    }

    /// 启动参数里要求跳过指南和页面提示（界面测试、调试截图）
    static var launchSuppressed: Bool {
        #if DEBUG
        let d = UserDefaults.standard
        // `-debugTip dietAdd|trainingPlan|quickWorkout|coachRun`：截图时强制显示这个提示
        if d.string(forKey: "debugTip") != nil { return false }
        return d.bool(forKey: "skipTutorial") || d.bool(forKey: "seedDemo") || d.bool(forKey: "resetData")
            || d.string(forKey: "debugScreen") != nil
        #else
        return false
        #endif
    }

    /// 主界面出现时调用：第一次使用显示完整指南，指南有新版本时显示新功能
    func onLaunch() {
        #if DEBUG
        // `-resetTutorial YES`：指南和提示都回到从没看过
        if UserDefaults.standard.bool(forKey: "resetTutorial") { state.resetAll() }
        if let raw = UserDefaults.standard.string(forKey: "debugTip"), let tip = TipID(rawValue: raw) {
            state.markSeen()
            state.defaults.removeObject(forKey: TutorialState.tipsDisabledKey)
            state.defaults.removeObject(forKey: TutorialState.tipKey(tip))
            if let before = tip.after { state.markTipSeen(before) }
            revision += 1
            return
        }
        #endif
        guard !Self.launchSuppressed, presenting == nil else { return }
        switch state.launchAction() {
        case .none: break
        case .fullTutorial: presenting = .full(replay: false)
        case .whatsNew(let v): presenting = .whatsNew(v)
        }
    }

    func replay() { presenting = .full(replay: true) }

    /// 看完 / 跳过 / 关闭
    func finish() {
        state.markSeen()
        presenting = nil
        revision += 1
    }

    func canShow(_ tip: TipID) -> Bool {
        _ = revision
        if presenting != nil || Self.launchSuppressed { return false }
        if let activeTip, activeTip != tip { return false }
        return state.shouldShowTip(tip)
    }

    func dismissTip(_ tip: TipID) {
        state.markTipSeen(tip)
        if activeTip == tip { activeTip = nil }
        revision += 1
    }

    func disableTips() {
        if let activeTip { state.markTipSeen(activeTip) }
        state.disableTips()
        activeTip = nil
        revision += 1
    }

    func resetTips() {
        state.resetTips()
        revision += 1
    }
}
