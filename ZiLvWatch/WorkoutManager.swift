import Foundation
import HealthKit
import Observation

/// 手表上的体能训练：HKWorkoutSession + HKLiveWorkoutBuilder，实时测量心率和活动能量
@MainActor
@Observable
final class WorkoutManager: NSObject {
    /// 结束训练后的结果
    struct Result {
        var workoutUUID: UUID?
        var activeEnergyKcal: Double
        var averageHeartRate: Double?
        var maxHeartRate: Double? = nil
        var startDate: Date? = nil
        var endDate: Date
        /// 训练中的心率（算心率区间用，不保存）
        var heartRateSamples: [HeartRateSample] = []
        /// 跑步 / 步行的距离（米；室内为手表估算）。没测到 = nil
        var distanceM: Double? = nil
        var indoor: Bool? = nil
    }

    var heartRate: Double = 0
    var averageHeartRate: Double = 0
    var maxHeartRate: Double = 0
    /// 会话开始的时间
    private(set) var startDate: Date?
    /// 上次没能开始的原因
    private(set) var lastError: String?
    var activeEnergy: Double = 0
    /// 跑步 / 步行的距离（米；室内为估算）。没测到 = nil
    var distance: Double?
    /// 当前会话是不是室内
    private(set) var indoor = true
    var isPaused = false
    /// 是否有正在进行的 HealthKit 训练会话
    var isRunning: Bool { session != nil }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// 训练中收到的心率（每次统计更新记一个）
    @ObservationIgnored private var samples: [HeartRateSample] = []

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning)]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                       HKQuantityType(.distanceWalkingRunning), HKObjectType.workoutType()]
        try? await store.requestAuthorization(toShare: share, read: read)
    }

    /// 开始训练（默认室内）；返回是否已在测量
    @discardableResult
    func start(activityRaw: UInt, at date: Date, indoor: Bool = true) async -> Bool {
        #if DEBUG
        // 截图：`-skipHealthAuth YES` 不启动体能训练会话（避免「健康」授权弹窗）
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { lastError = "调试模式跳过「健康」"; return false }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else { lastError = "这台设备不支持「健康」"; return false }
        guard session == nil else { return true }
        lastError = nil
        await requestAuthorization()
        let config = HKWorkoutConfiguration()
        config.activityType = HKWorkoutActivityType(rawValue: activityRaw) ?? .traditionalStrengthTraining
        config.locationType = indoor ? .indoor : .outdoor
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            // 跑步 / 步行（含室内跑步机）：收集距离（室内由手表估算）
            if Self.measuresDistance(config.activityType) {
                source.enableCollection(for: HKQuantityType(.distanceWalkingRunning), predicate: nil)
            }
            b.dataSource = source
            attach(s, b)
            self.indoor = indoor
            startDate = date
            s.startActivity(with: date)
            try await b.beginCollection(at: date)
            return true
        } catch {
            lastError = error.localizedDescription
            reset()
            return false
        }
    }

    /// 暂停 / 继续到指定状态
    func setPaused(_ paused: Bool) {
        guard let session else { return }
        if paused, session.state == .running { session.pause() }
        if !paused, session.state == .paused { session.resume() }
    }

    /// App 被系统重新启动后，接回仍在进行的训练会话；接不回来就从现在重新开始一个
    func recover(activityRaw: UInt) async {
        guard HKHealthStore.isHealthDataAvailable(), session == nil else { return }
        let recovered: HKWorkoutSession? = await withCheckedContinuation { cont in
            store.recoverActiveWorkoutSession { s, _ in cont.resume(returning: s) }
        }
        if let recovered {
            attach(recovered, recovered.associatedWorkoutBuilder())
            startDate = recovered.startDate
        } else {
            await start(activityRaw: activityRaw, at: .now)
        }
    }

    /// 只接回仍在进行的会话（接不回来不新开）；返回是否接回
    func recoverExisting() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable(), session == nil else { return session != nil }
        let recovered: HKWorkoutSession? = await withCheckedContinuation { cont in
            store.recoverActiveWorkoutSession { s, _ in cont.resume(returning: s) }
        }
        guard let recovered else { return false }
        attach(recovered, recovered.associatedWorkoutBuilder())
        startDate = recovered.startDate
        return true
    }

    /// 已进行的时间（不含暂停）；没有会话时返回 nil
    func elapsed(at date: Date) -> TimeInterval? {
        builder?.elapsedTime(at: date)
    }

    func togglePause() {
        guard let session else { return }
        if session.state == .paused { session.resume() } else { session.pause() }
    }

    /// 结束会话并把体能训练保存到"健康"
    func end() async -> Result {
        let now = Date.now
        guard let session, let builder else {
            return Result(workoutUUID: nil, activeEnergyKcal: activeEnergy, averageHeartRate: nil, startDate: startDate, endDate: now)
        }
        session.end()
        // 等会话进入"已结束"状态（最多约 3 秒）
        for _ in 0..<30 where session.state != .ended {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await builder.endCollection(at: now)
        try? await builder.addMetadata([HKMetadataKeyIndoorWorkout: indoor])
        let workout = try? await builder.finishWorkout()
        readStatistics(from: builder)
        let result = Result(workoutUUID: workout?.uuid,
                            activeEnergyKcal: activeEnergy,
                            averageHeartRate: averageHeartRate > 0 ? averageHeartRate : nil,
                            maxHeartRate: maxHeartRate > 0 ? maxHeartRate : nil,
                            startDate: workout?.startDate ?? startDate,
                            endDate: workout?.endDate ?? now,
                            heartRateSamples: samples,
                            distanceM: distance.flatMap { $0 > 0 ? $0 : nil },
                            indoor: indoor)
        reset()
        return result
    }

    /// 放弃训练：结束会话，不保存
    func discard() {
        session?.end()
        builder?.discardWorkout()
        reset()
    }

    private func attach(_ s: HKWorkoutSession, _ b: HKLiveWorkoutBuilder) {
        session = s
        builder = b
        s.delegate = self
        b.delegate = self
        indoor = s.workoutConfiguration.locationType != .outdoor
        isPaused = s.state == .paused
        readStatistics(from: b)
    }

    private func reset() {
        session = nil
        builder = nil
        isPaused = false
        heartRate = 0
        averageHeartRate = 0
        maxHeartRate = 0
        activeEnergy = 0
        distance = nil
        startDate = nil
        samples = []
    }

    private func readStatistics(from b: HKLiveWorkoutBuilder) {
        let stats = Self.statistics(from: b)
        apply(stats)
    }

    nonisolated static func measuresDistance(_ t: HKWorkoutActivityType) -> Bool { t == .running || t == .walking }

    private func apply(_ stats: (hr: Double?, avg: Double?, max: Double?, kcal: Double?, meters: Double?)) {
        if let m = stats.meters { distance = m }
        if let hr = stats.hr {
            heartRate = hr
            if !isPaused, samples.last.map({ Date.now.timeIntervalSince($0.time) >= 1 }) ?? true {
                samples.append(HeartRateSample(time: .now, bpm: hr))
            }
        }
        if let avg = stats.avg { averageHeartRate = avg }
        if let m = stats.max { maxHeartRate = m }
        if let kcal = stats.kcal { activeEnergy = kcal }
    }

    nonisolated private static func statistics(from b: HKLiveWorkoutBuilder) -> (hr: Double?, avg: Double?, max: Double?, kcal: Double?, meters: Double?) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hr = b.statistics(for: HKQuantityType(.heartRate))
        let energy = b.statistics(for: HKQuantityType(.activeEnergyBurned))
        let dist = b.statistics(for: HKQuantityType(.distanceWalkingRunning))
        return (hr?.mostRecentQuantity()?.doubleValue(for: bpm),
                hr?.averageQuantity()?.doubleValue(for: bpm),
                hr?.maximumQuantity()?.doubleValue(for: bpm),
                energy?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                dist?.sumQuantity()?.doubleValue(for: .meter()))
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.isPaused = toState == .paused }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let stats = Self.statistics(from: workoutBuilder)
        Task { @MainActor in self.apply(stats) }
    }
}
