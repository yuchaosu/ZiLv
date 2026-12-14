import Foundation

// 「手表优先」：在 iPhone 上开始的训练，同时让手表开始体能训练会话，测量心率、活动能量。
// 本文件同时编译进 iOS App 和手表 App。新增的 WatchConnectivity 键旧版本不认识，会直接忽略；
// 所有新字段都是可选的，旧版本发来的数据照常解码。

/// iPhone → 手表：控制手表上为这场 iPhone 训练进行的测量（sendMessage 无回执；可连接时发送）
struct PhoneWorkoutControl: Codable, Sendable, Equatable {
    static let key = "phoneWorkoutControl"

    enum Action: String, Codable, Sendable {
        /// 结束并保存（手表写入「健康」后把结果回传）
        case end
        /// 放弃：不写入「健康」
        case discard
        case pause
        case resume
    }

    var uid: String
    var action: Action
}

/// 手表 → iPhone：测量中的实时数据（可连接时每几秒发送一次，只用于显示）
struct WatchWorkoutMetrics: Codable, Sendable, Equatable {
    static let key = "watchWorkoutMetrics"

    var uid: String
    var heartRate: Double
    var activeEnergy: Double
    var isPaused: Bool
    var sentAt: Date
    /// 跑步 / 步行的距离（米；室内为手表估算；没有 = nil）
    var distanceM: Double? = nil
    var indoor: Bool? = nil
}

/// 手表 → iPhone：这场 iPhone 训练在手表上的测量结果
/// （sendMessage 即时送达，同时 transferUserInfo 保证送达；iPhone 按 uid 去重）
struct WatchWorkoutResult: Codable, Sendable, Equatable {
    static let key = "watchWorkoutResult"

    var uid: String
    /// 手表写入「健康」的体能训练（放弃 / 保存失败时为 nil）
    var healthWorkoutUUID: String?
    var activeEnergyKcal: Double
    var averageHeartRate: Double?
    var maxHeartRate: Double?
    var startedAt: Date
    var endedAt: Date
    /// 手表没有保存（被放弃、没能开始测量）
    var discarded: Bool? = nil
    /// 没能开始测量的原因（例如没有「健康」权限）
    var failure: String? = nil
    /// 跑步 / 步行时手表测得的距离（米；室内为估算）。没测到 = nil（不是 0）
    var distanceM: Double? = nil
    /// 测量时的室内 / 户外
    var indoor: Bool? = nil
}

extension WatchLiveState {
    /// 请手表为这场 iPhone 训练测量（nil = 不请求）
    mutating func applyWatchMeasure(_ m: (activityRaw: UInt, indoor: Bool)?) {
        watchMeasure = m == nil ? nil : true
        activityTypeRaw = m?.activityRaw
        indoor = m?.indoor
    }
}

/// 手表端的规则（纯逻辑，便于在 iOS 单元测试里验证）
enum PhoneWorkoutRules {
    /// 由 startWatchApp 启动后，等待 iPhone 训练状态来绑定的最长时间
    static let bindTimeout: TimeInterval = 90

    /// 收到 iPhone 训练状态：是否要为它开始测量
    /// - ownSessionActive: 手表自己开始的训练 / 户外记录正在进行（不打扰）
    static func shouldStart(state s: WatchLiveState, boundUID: String?, workoutRunning: Bool,
                            ownSessionActive: Bool, finished: Set<String>) -> Bool {
        guard s.origin == .phone, s.watchMeasure == true, !ownSessionActive,
              !finished.contains(s.uid), boundUID == nil, !workoutRunning else { return false }
        return true
    }

    /// startWatchApp 启动的会话还没绑定 uid：收到的第一份请求测量的 iPhone 状态就绑定它
    static func shouldBind(state s: WatchLiveState, boundUID: String?, pendingBind: Bool, finished: Set<String>) -> Bool {
        pendingBind && boundUID == nil && s.origin == .phone && s.watchMeasure == true && !finished.contains(s.uid)
    }

    /// startWatchApp 传来的训练配置：是否接受（手表自己的训练进行中时不接受）
    static func acceptsLaunch(ownSessionActive: Bool, workoutRunning: Bool) -> Bool {
        !ownSessionActive && !workoutRunning
    }

    /// iPhone 上暂停 / 继续了（户外记录）：返回手表会话应处于的暂停状态；nil = 不用改。
    /// 只在 iPhone 的暂停状态**变化**时跟随，手表上自己按的暂停不会被下一份状态覆盖
    static func pauseTarget(phonePaused: Bool, lastPhonePaused: Bool?, workoutPaused: Bool) -> Bool? {
        guard let last = lastPhonePaused, last != phonePaused, phonePaused != workoutPaused else { return nil }
        return phonePaused
    }
}
