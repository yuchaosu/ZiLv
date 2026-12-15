import Foundation
import HealthKit
import Observation
import os

/// 在 iPhone 上开始训练时同时启动手表（HKHealthStore.startWatchApp），由手表测量心率和活动能量；
/// 手表的实时数据显示在 iPhone 上，结束时优先采用手表的结果。手表不可用时安静地退回原来的做法（iPhone 实时记录或估算）。
@MainActor
@Observable
final class WatchWorkoutCoordinator {
    static let shared = WatchWorkoutCoordinator()
    nonisolated private static let log = Logger(subsystem: "com.ycsu.ZiLv", category: "WatchWorkout")

    // MARK: 设置

    static let settingKey = "watch_start_with_phone"
    /// 在 iPhone 开始训练时同时启动手表（默认开）
    static var settingOn: Bool {
        get { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    /// 自动启动只在训练刚开始时进行（之后打开训练页不再自动启动，可以手动点）
    nonisolated static let autoStartWindow: TimeInterval = 10 * 60

    // MARK: 决定是否启动

    enum Decision: Equatable {
        case launch
        case settingOff
        /// 使用指南进行中 / 示例训练
        case tutorial
        case healthUnavailable
        case noWatch
        case appNotInstalled
        /// 已经为这场训练启动过
        case alreadyRequested
        /// 训练开始很久了（自动启动只在刚开始时）
        case tooLate

        /// 给用户看的小提示（不需要提示的为 nil）
        var note: String? {
            switch self {
            case .noWatch: return "没有配对的 Apple Watch：用 iPhone 实时记录或按动作估算消耗。"
            case .appNotInstalled: return "Apple Watch 上没有安装紫律：用 iPhone 实时记录或按动作估算消耗。"
            case .healthUnavailable: return "这台设备不支持「健康」：按动作估算消耗。"
            default: return nil
            }
        }
    }

    /// 纯逻辑（便于测试）。manual = 用户手动点「在手表上测量」（不受设置和时间限制）
    nonisolated static func decide(settingOn: Bool, tourActive: Bool, isDemo: Bool, healthAvailable: Bool,
                                   isPaired: Bool, appInstalled: Bool, alreadyRequested: Bool,
                                   sinceStart: TimeInterval = 0, manual: Bool = false) -> Decision {
        if tourActive || isDemo { return .tutorial }
        if !manual && !settingOn { return .settingOff }
        if alreadyRequested { return .alreadyRequested }
        if !manual && sinceStart > autoStartWindow { return .tooLate }
        if !healthAvailable { return .healthUnavailable }
        if !isPaired { return .noWatch }
        if !appInstalled { return .appNotInstalled }
        return .launch
    }

    // MARK: 状态

    enum Status: Equatable {
        /// 已请求手表开始（等手表回传数据）
        case launching
        /// 手表正在测量（收到过实时数据）
        case measuring
        /// 手表不可用 / 没能启动（附提示）
        case unavailable(String)
        /// 手表已结束并回传结果
        case finished
    }

    private(set) var status: [String: Status] = [:]
    private(set) var metrics: [String: WatchWorkoutMetrics] = [:]
    @ObservationIgnored private var results: [String: WatchWorkoutResult] = [:]
    @ObservationIgnored private var waiters: [String: [CheckedContinuation<WatchWorkoutResult?, Never>]] = [:]
    /// 每场训练请求测量的类别和室内 / 户外（发给手表的训练状态里带上）
    @ObservationIgnored private var requests: [String: (activity: HKWorkoutActivityType, indoor: Bool)] = [:]
    /// iPhone 上放弃了的训练（手表的结果晚到时不再导入）
    @ObservationIgnored private var discardedUIDs: Set<String> = []

    /// 这场训练是否由手表测量（已请求或测量中）
    func isWatchMeasuring(_ uid: String) -> Bool {
        switch status[uid] {
        case .launching, .measuring: return true
        default: return false
        }
    }

    /// 发给手表的训练状态里要不要请手表测量
    func measureRequest(_ uid: String) -> (activityRaw: UInt, indoor: Bool)? {
        guard isWatchMeasuring(uid), let r = requests[uid] else { return nil }
        return (r.activity.rawValue, r.indoor)
    }

    func note(_ uid: String) -> String? {
        if case .unavailable(let s) = status[uid] { return s }
        return nil
    }

    func metrics(for uid: String) -> WatchWorkoutMetrics? { metrics[uid] }

    // MARK: 开始

    /// 训练开始 / 训练页打开时调用：按设置和手表状态决定是否启动手表
    @discardableResult
    func startIfNeeded(uid: String, startedAt: Date, activity: HKWorkoutActivityType, indoor: Bool,
                       isDemo: Bool, manual: Bool = false) -> Decision {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return .tutorial }
        #endif
        let a = WatchSync.shared.watchAvailability
        let d = Self.decide(settingOn: Self.settingOn, tourActive: TutorialCenter.isActive, isDemo: isDemo,
                            healthAvailable: HKHealthStore.isHealthDataAvailable(), isPaired: a.paired,
                            appInstalled: a.installed, alreadyRequested: isWatchMeasuring(uid) || status[uid] == .finished,
                            sinceStart: Date.now.timeIntervalSince(startedAt), manual: manual)
        switch d {
        case .launch:
            launch(uid: uid, activity: activity, indoor: indoor)
        case .noWatch, .appNotInstalled, .healthUnavailable:
            if status[uid] == nil, let n = d.note { status[uid] = .unavailable(n) }
        default:
            break
        }
        return d
    }

    private func launch(uid: String, activity: HKWorkoutActivityType, indoor: Bool) {
        requests[uid] = (activity, indoor)
        status[uid] = .launching
        let config = HKWorkoutConfiguration()
        config.activityType = activity
        config.locationType = indoor ? .indoor : .outdoor
        Self.log.info("启动手表测量 \(uid, privacy: .public)")
        HealthKitManager.shared.store.startWatchApp(with: config) { ok, error in
            Task { @MainActor in
                guard !ok else { return }
                Self.log.error("手表没能启动：\(error?.localizedDescription ?? "", privacy: .public)")
                // 手表已经在测量（例如手表 App 本来就开着、收到了训练状态）时不改状态
                if self.status[uid] == .launching {
                    self.status[uid] = .unavailable("没能启动 Apple Watch（\(error?.localizedDescription ?? "未知原因")）：用 iPhone 实时记录或按动作估算消耗。")
                }
            }
        }
    }

    // MARK: 暂停 / 结束

    func setPaused(_ paused: Bool, uid: String) {
        guard isWatchMeasuring(uid) else { return }
        WatchSync.shared.sendWorkoutControl(PhoneWorkoutControl(uid: uid, action: paused ? .pause : .resume))
    }

    /// 结束：请手表结束并保存，等它回传结果（最多 timeout 秒；没请求手表时立即返回 nil）
    func end(uid: String, timeout: TimeInterval = 8) async -> WatchWorkoutResult? {
        if let r = results[uid] { return r }
        guard isWatchMeasuring(uid) else { return nil }
        WatchSync.shared.sendWorkoutControl(PhoneWorkoutControl(uid: uid, action: .end))
        // 手表连不上时结果不会马上到：只稍等一下，之后晚到的结果会补到运动记录上
        let wait = WatchSync.shared.isReachable ? timeout : min(timeout, 1.5)
        let r: WatchWorkoutResult? = await withCheckedContinuation { cont in
            waiters[uid, default: []].append(cont)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(wait))
                self.resume(uid, with: self.results[uid])
            }
        }
        if r == nil { status[uid] = nil }
        return r
    }

    /// 放弃训练：手表也放弃（不写入「健康」）
    func discard(uid: String) {
        discardedUIDs.insert(uid)
        // 一律通知手表：iPhone 重启过、手表刚被唤起还没绑定时这里的状态可能不准；手表不认识这个 uid 会忽略
        WatchSync.shared.sendWorkoutControl(PhoneWorkoutControl(uid: uid, action: .discard))
        status[uid] = nil
        metrics[uid] = nil
    }

    func wasDiscarded(_ uid: String) -> Bool { discardedUIDs.contains(uid) }

    // MARK: 手表发来的

    func receive(_ m: WatchWorkoutMetrics) {
        if let cur = metrics[m.uid], cur.sentAt > m.sentAt { return }
        metrics[m.uid] = m
        if status[m.uid] != .finished { status[m.uid] = .measuring }
        // 实时心率留着算区间（「健康」还没同步到手表的心率样本时用）
        if !m.isPaused, m.heartRate > 0 { HeartRateLiveBuffer.shared.append(uid: m.uid, bpm: m.heartRate, at: m.sentAt) }
    }

    /// 收到结果；返回 true = 有正在等它的结束流程（由那边处理），false = 晚到的结果（需要补到运动记录上）
    @discardableResult
    func receive(_ r: WatchWorkoutResult) -> Bool {
        if let failure = r.failure, r.discarded == true {
            // 手表没能开始测量
            status[r.uid] = .unavailable("Apple Watch 没能开始测量（\(failure)）：用 iPhone 实时记录或按动作估算消耗。")
            resume(r.uid, with: nil)
            return true
        }
        results[r.uid] = r
        status[r.uid] = .finished
        metrics[r.uid] = nil
        return resume(r.uid, with: r)
    }

    @discardableResult
    private func resume(_ uid: String, with r: WatchWorkoutResult?) -> Bool {
        guard let list = waiters.removeValue(forKey: uid), !list.isEmpty else { return false }
        for c in list { c.resume(returning: r) }
        return true
    }

    /// 已经保存的结果（结束训练时先收到了，例如在手表上结束）
    func cachedResult(_ uid: String) -> WatchWorkoutResult? { results[uid] }

    /// 不是由训练会话生成的运动记录（户外记录）：结果晚到时补到这条上
    @ObservationIgnored private var lateRecords: [String: WorkoutRecord] = [:]
    func registerLateRecord(_ r: WorkoutRecord, uid: String) { lateRecords[uid] = r }
    func lateRecord(_ uid: String) -> WorkoutRecord? { lateRecords[uid] }

    /// 结束流程用完后清理
    func clear(uid: String) {
        results[uid] = nil
        metrics[uid] = nil
        requests[uid] = nil
        lateRecords[uid] = nil
    }

    #if DEBUG
    /// 测试用：直接设置状态
    func testSetStatus(_ s: Status?, uid: String, activity: HKWorkoutActivityType = .traditionalStrengthTraining, indoor: Bool = true) {
        status[uid] = s
        if s != nil { requests[uid] = (activity, indoor) }
    }
    #endif
}
