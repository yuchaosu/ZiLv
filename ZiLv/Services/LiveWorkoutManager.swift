import Foundation
import HealthKit
import Observation

/// 「健身」App 中的体能训练类别（与 HKWorkoutActivityType 对应，名称与「健身」App 中文版一致）
struct FitnessActivity: Identifiable, Hashable {
    let type: HKWorkoutActivityType
    let name: String
    let symbol: String
    /// 是否区分室内 / 户外
    var hasLocation = false
    var id: UInt { type.rawValue }
}

enum FitnessActivities {
    static let all: [FitnessActivity] = [
        FitnessActivity(type: .traditionalStrengthTraining, name: "传统力量训练", symbol: "dumbbell"),
        FitnessActivity(type: .functionalStrengthTraining, name: "功能性力量训练", symbol: "figure.strengthtraining.functional"),
        FitnessActivity(type: .highIntensityIntervalTraining, name: "高强度间歇训练", symbol: "figure.highintensity.intervaltraining"),
        FitnessActivity(type: .coreTraining, name: "核心训练", symbol: "figure.core.training"),
        FitnessActivity(type: .running, name: "跑步", symbol: "figure.run", hasLocation: true),
        FitnessActivity(type: .walking, name: "步行", symbol: "figure.walk", hasLocation: true),
        FitnessActivity(type: .hiking, name: "徒步", symbol: "figure.hiking"),
        FitnessActivity(type: .cycling, name: "骑车", symbol: "figure.outdoor.cycle", hasLocation: true),
        FitnessActivity(type: .elliptical, name: "椭圆机", symbol: "figure.elliptical"),
        FitnessActivity(type: .rowing, name: "划船机", symbol: "figure.rower"),
        FitnessActivity(type: .stairClimbing, name: "爬楼梯", symbol: "figure.stair.stepper"),
        FitnessActivity(type: .stepTraining, name: "踏步训练", symbol: "figure.step.training"),
        FitnessActivity(type: .jumpRope, name: "跳绳", symbol: "figure.jumprope"),
        FitnessActivity(type: .mixedCardio, name: "混合有氧", symbol: "figure.mixed.cardio"),
        FitnessActivity(type: .cardioDance, name: "有氧舞蹈", symbol: "figure.dance"),
        FitnessActivity(type: .socialDance, name: "社交舞", symbol: "figure.socialdance"),
        FitnessActivity(type: .swimming, name: "游泳", symbol: "figure.pool.swim"),
        FitnessActivity(type: .yoga, name: "瑜伽", symbol: "figure.yoga"),
        FitnessActivity(type: .pilates, name: "普拉提", symbol: "figure.pilates"),
        FitnessActivity(type: .flexibility, name: "柔韧性训练", symbol: "figure.flexibility"),
        FitnessActivity(type: .cooldown, name: "整理放松", symbol: "figure.cooldown"),
        FitnessActivity(type: .taiChi, name: "太极", symbol: "figure.taichi"),
        FitnessActivity(type: .boxing, name: "拳击", symbol: "figure.boxing"),
        FitnessActivity(type: .martialArts, name: "武术", symbol: "figure.martial.arts"),
        FitnessActivity(type: .basketball, name: "篮球", symbol: "figure.basketball"),
        FitnessActivity(type: .soccer, name: "足球", symbol: "figure.indoor.soccer"),
        FitnessActivity(type: .badminton, name: "羽毛球", symbol: "figure.badminton"),
        FitnessActivity(type: .tableTennis, name: "乒乓球", symbol: "figure.table.tennis"),
        FitnessActivity(type: .tennis, name: "网球", symbol: "figure.tennis"),
        FitnessActivity(type: .volleyball, name: "排球", symbol: "figure.volleyball"),
        FitnessActivity(type: .pickleball, name: "匹克球", symbol: "figure.pickleball"),
        FitnessActivity(type: .other, name: "其他", symbol: "figure.mixed.cardio")
    ]

    static func activity(_ type: HKWorkoutActivityType) -> FitnessActivity {
        all.first { $0.type == type } ?? all.last!
    }

    /// 根据这次训练的动作推荐类别（有做完的组只看做过的动作）：
    /// - 有力量动作：「传统力量训练」（只有自重动作时「功能性力量训练」）。部位杂、名称叫「综合训练」的力量训练也一样——
    ///   「健身」里的「交叉训练」「混合有氧」都不是以力量为主的训练，标成它们反而不准
    /// - 只有有氧等：用实际项目的类别（跑步、骑车、跳绳…），几个项目时取用时最长的，不用笼统的「混合有氧」
    static func suggested(for exercises: [SessionExercise]) -> HKWorkoutActivityType {
        let done = exercises.filter { !$0.doneSets.isEmpty }
        let pairs = (done.isEmpty ? exercises : done).compactMap { e in ExerciseLibrary.named(e.name).map { (e, $0) } }
        let lib = pairs.map(\.1)
        if lib.isEmpty || lib.contains(where: \.isStrength) {
            let bodyweightOnly = !lib.isEmpty && lib.filter(\.isStrength).allSatisfy { $0.equipment == .bodyweight }
            return bodyweightOnly ? .functionalStrengthTraining : .traditionalStrengthTraining
        }
        var main = pairs[0]
        var best = -1.0
        for p in pairs {
            let secs = (p.0.doneSets.isEmpty ? p.0.sets : p.0.doneSets).reduce(0) { $0 + $1.totalSeconds }
            if secs > best { best = secs; main = p }
        }
        return main.1.healthType
    }

    /// 写入「健康」的类别：用户在训练里手动选过的优先，否则按动作推荐
    static func forSession(_ s: WorkoutSession) -> HKWorkoutActivityType {
        if s.activityTypeRaw > 0, let t = HKWorkoutActivityType(rawValue: UInt(s.activityTypeRaw)) { return t }
        return suggested(for: s.exercises)
    }
}

/// iPhone 上的实时体能训练（iOS 26+）：由系统按「健身」App 的方式记录活动能量，
/// 连接了心率设备时同时记录心率。结束后保存为一次体能训练写入「健康」。
@MainActor
@Observable
final class LiveWorkoutManager {
    static let shared = LiveWorkoutManager()

    /// 正在实时记录的训练（WorkoutSession.uid）
    private(set) var sessionUID: String?
    private(set) var activity: HKWorkoutActivityType = .traditionalStrengthTraining
    private(set) var startDate: Date?
    private(set) var location: HKWorkoutSessionLocationType = .indoor
    var activeEnergy: Double = 0
    var heartRate: Double?
    var lastError: String?

    private var hkSession: AnyObject?
    private var builder: AnyObject?
    private var delegate: AnyObject?

    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return HKHealthStore.isHealthDataAvailable() }
        return false
    }

    func isRecording(_ uid: String) -> Bool { sessionUID == uid }

    func start(uid: String, activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType) async {
        guard #available(iOS 26.0, *), sessionUID == nil else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return }
        #endif
        lastError = nil
        let store = HealthKitManager.shared.store
        do {
            try await store.requestAuthorization(
                toShare: [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceWalkingRunning)],
                read: [HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning)])
            let config = HKWorkoutConfiguration()
            config.activityType = activity
            config.locationType = location
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            if activity == .running || activity == .walking {
                source.enableCollection(for: HKQuantityType(.distanceWalkingRunning), predicate: nil)
            }
            b.dataSource = source
            let d = LiveWorkoutDelegate(manager: self)
            s.delegate = d
            b.delegate = d
            let now = Date.now
            s.prepare()
            s.startActivity(with: now)
            try await b.beginCollection(at: now)
            hkSession = s; builder = b; delegate = d
            sessionUID = uid
            self.activity = activity
            self.location = location
            startDate = now
            activeEnergy = 0
            heartRate = nil
        } catch {
            lastError = "无法开始实时记录：\(error.localizedDescription)"
        }
    }

    /// 结束并保存为体能训练；返回实测数据
    func finish() async -> MeasuredWorkout? {
        guard #available(iOS 26.0, *), let s = hkSession as? HKWorkoutSession,
              let b = builder as? HKLiveWorkoutBuilder else { reset(); return nil }
        let end = Date.now
        defer { reset() }
        do {
            s.stopActivity(with: end)
            try await b.endCollection(at: end)
            let kcal = b.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            let hrStats = b.statistics(for: HKQuantityType(.heartRate))
            let bpm = HKUnit.count().unitDivided(by: .minute())
            let meters = b.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
            try? await b.addMetadata([HKMetadataKeyIndoorWorkout: location != .outdoor])
            let workout = try await b.finishWorkout()
            s.end()
            guard let workout, kcal > 0 else { return nil }
            return MeasuredWorkout(calories: kcal, healthWorkoutID: workout.uuid, source: .iPhoneLive,
                                   averageHeartRate: hrStats?.averageQuantity()?.doubleValue(for: bpm),
                                   maxHeartRate: hrStats?.maximumQuantity()?.doubleValue(for: bpm),
                                   distanceM: meters.flatMap { $0 > 0 ? $0 : nil }, indoor: location != .outdoor)
        } catch {
            lastError = "保存实时记录失败：\(error.localizedDescription)"
            s.end()
            return nil
        }
    }

    /// 放弃这次实时记录（不写入「健康」）
    func discard() {
        if #available(iOS 26.0, *), let s = hkSession as? HKWorkoutSession, let b = builder as? HKLiveWorkoutBuilder {
            b.discardWorkout()
            s.end()
        }
        reset()
    }

    private func reset() {
        hkSession = nil; builder = nil; delegate = nil
        sessionUID = nil; startDate = nil
    }

    fileprivate func update(energy: Double?, heartRate: Double?) {
        if let energy { activeEnergy = energy }
        if let heartRate {
            self.heartRate = heartRate
            if let uid = sessionUID { HeartRateLiveBuffer.shared.append(uid: uid, bpm: heartRate) }
        }
    }

    fileprivate func failed(_ error: Error) {
        lastError = "实时记录出错：\(error.localizedDescription)"
    }
}

@available(iOS 26.0, *)
private final class LiveWorkoutDelegate: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    weak var manager: LiveWorkoutManager?
    init(manager: LiveWorkoutManager) { self.manager = manager }

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {}

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.manager?.failed(error) }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?
            .doubleValue(for: .kilocalorie())
        let hr = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.manager?.update(energy: energy, heartRate: hr) }
    }
}
