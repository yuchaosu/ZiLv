import Foundation
import HealthKit
import CoreLocation
import Observation

struct HealthWorkoutSummary: Identifiable {
    let id: UUID
    let type: HKWorkoutActivityType
    let start: Date
    let durationMinutes: Double
    let calories: Double?
    let distanceKm: Double?
    let sourceName: String
    /// 室内 / 户外（HKMetadataKeyIndoorWorkout；没标 = nil）
    var indoor: Bool? = nil
}

@MainActor
@Observable
final class HealthKitManager {
    static let shared = HealthKitManager()

    let store = HKHealthStore()
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var hasRequestedAuthorization = false
    var lastError: String?

    // 今日数据（供首页展示）
    var steps: Double = 0
    var activeEnergy: Double = 0
    /// 今天的活动能量样本（带来源），用于区分本 App 的训练、其他设备的训练和日常活动
    var todayEnergySamples: [ActivityEnergy.Sample] = []

    private static let autoSyncKey = "health_auto_sync"
    var autoSync: Bool {
        get { access(keyPath: \.autoSync); return UserDefaults.standard.object(forKey: Self.autoSyncKey) as? Bool ?? true }
        set { withMutation(keyPath: \.autoSync) { UserDefaults.standard.set(newValue, forKey: Self.autoSyncKey) } }
    }

    private let energy = HKQuantityType(.activeEnergyBurned)
    private let dietaryEnergy = HKQuantityType(.dietaryEnergyConsumed)
    private let protein = HKQuantityType(.dietaryProtein)
    private let carbs = HKQuantityType(.dietaryCarbohydrates)
    private let fat = HKQuantityType(.dietaryFatTotal)
    private let bodyMass = HKQuantityType(.bodyMass)
    private let height = HKQuantityType(.height)
    private let stepCount = HKQuantityType(.stepCount)
    private let distanceWalkRun = HKQuantityType(.distanceWalkingRunning)
    private let distanceCycling = HKQuantityType(.distanceCycling)
    private let distanceSwimming = HKQuantityType(.distanceSwimming)

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), energy, dietaryEnergy, protein, carbs, fat, bodyMass,
         distanceWalkRun, distanceCycling, distanceSwimming, HKSeriesType.workoutRoute()]
    }
    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), energy, dietaryEnergy, bodyMass, height, stepCount, HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
         HKQuantityType(.bodyFatPercentage), HKQuantityType(.leanBodyMass),
         distanceWalkRun, distanceCycling, distanceSwimming, HKSeriesType.workoutRoute()]
    }

    /// 初始化：停止后台推送、清掉「已申请过授权」和今日数据，之后不再自动读写「健康」（直到重新完成首次设置）。
    /// 系统授权本身 App 无法撤销，需要用户在「健康」App 里关闭
    func resetForAppReset() async {
        try? await store.disableAllBackgroundDelivery()
        hasRequestedAuthorization = false
        lastError = nil
        steps = 0
        activeEnergy = 0
        todayEnergySamples = []
    }

    func requestAuthorization() async {
        #if DEBUG
        // 截图 / 界面测试：`-skipHealthAuth YES` 时任何路径都不弹「健康」授权
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return }
        #endif
        guard isAvailable else { lastError = "此设备不支持\"健康\""; return }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            hasRequestedAuthorization = true
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - 读取

    func refreshToday() async {
        guard isAvailable else { return }
        steps = await sum(stepCount, unit: .count(), on: .now)
        activeEnergy = await sum(energy, unit: .kilocalorie(), on: .now)
        todayEnergySamples = await energySamples(on: .now)
        // 日常活动加成会改变今天的预算：同步给手表表盘和锁屏
        WatchSync.shared.pushToday()
    }

    /// 某天的活动能量样本；本 App（iPhone、手表）写入的标记出来
    func energySamples(on day: Date) async -> [ActivityEnergy.Sample] {
        let predicate = HKQuery.predicateForSamples(withStart: day.startOfDay, end: day.endOfDay)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: energy, predicate: predicate)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let myBundle = Bundle.main.bundleIdentifier ?? "com.ycsu.ZiLv"
        let start = day.startOfDay, end = day.endOfDay
        return ((try? await d.result(for: store)) ?? []).map { s in
            let bundle = s.sourceRevision.source.bundleIdentifier
            // 样本可能跨越零点：只取落在当天的部分
            let a = max(s.startDate, start), b = min(s.endDate, end)
            let full = s.endDate.timeIntervalSince(s.startDate)
            let kcal = s.quantity.doubleValue(for: .kilocalorie())
            let part = full > 0 ? kcal * max(0, b.timeIntervalSince(a)) / full : kcal
            return ActivityEnergy.Sample(start: a, end: max(a, b), kcal: part,
                                         fromThisApp: bundle == myBundle || bundle.hasPrefix(myBundle + "."))
        }
    }

    func sum(_ type: HKQuantityType, unit: HKUnit, on day: Date) async -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: day.startOfDay, end: day.endOfDay)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum)
        let result = try? await descriptor.result(for: store)
        return result?.sumQuantity()?.doubleValue(for: unit) ?? 0
    }

    func latestQuantity(_ type: HKQuantityType, unit: HKUnit) async -> Double? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1)
        let samples = try? await descriptor.result(for: store)
        return samples?.first?.quantity.doubleValue(for: unit)
    }

    struct BodySample {
        let uuid: UUID
        let date: Date
        let weightKg: Double
        var bodyFatPercent: Double?
        var leanMassKg: Double?
        let sourceName: String
    }

    /// 读取其他 App / 体脂秤（如 Renpho）写入「健康」的体重，并按时间就近合并体脂率、去脂体重
    func externalBodySamples(since start: Date) async -> [BodySample] {
        guard isAvailable else { return [] }
        let myBundle = Bundle.main.bundleIdentifier ?? ""
        func fetch(_ type: HKQuantityType) async -> [HKQuantitySample] {
            let d = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: .now))],
                sortDescriptors: [SortDescriptor(\.startDate)])
            return ((try? await d.result(for: store)) ?? []).filter { $0.sourceRevision.source.bundleIdentifier != myBundle }
        }
        let weights = await fetch(bodyMass)
        let fats = await fetch(HKQuantityType(.bodyFatPercentage))
        let leans = await fetch(HKQuantityType(.leanBodyMass))
        func nearest(_ list: [HKQuantitySample], _ date: Date) -> HKQuantitySample? {
            list.filter { abs($0.startDate.timeIntervalSince(date)) <= 300 }
                .min { abs($0.startDate.timeIntervalSince(date)) < abs($1.startDate.timeIntervalSince(date)) }
        }
        return weights.map { w in
            BodySample(uuid: w.uuid, date: w.startDate,
                       weightKg: w.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                       bodyFatPercent: nearest(fats, w.startDate).map { $0.quantity.doubleValue(for: .percent()) * 100 },
                       leanMassKg: nearest(leans, w.startDate).map { $0.quantity.doubleValue(for: .gramUnit(with: .kilo)) },
                       sourceName: w.sourceRevision.source.name)
        }
    }

    func latestWeightKg() async -> Double? { await latestQuantity(bodyMass, unit: .gramUnit(with: .kilo)) }
    func latestHeightCm() async -> Double? { await latestQuantity(height, unit: .meterUnit(with: .centi)) }

    /// 读取最近的体能训练（排除本 App 写入的，避免重复）
    func recentWorkouts(days: Int = 30) async -> [HealthWorkoutSummary] {
        let start = Date.now.adding(days: -days)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: .now)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 200)
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        let myBundle = Bundle.main.bundleIdentifier ?? ""
        return workouts
            .filter { $0.sourceRevision.source.bundleIdentifier != myBundle }
            .map { w in
                let kcal = w.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie())
                // 按项目取对应的距离（跑步取步行跑步距离、骑行取骑行距离…），没有再用 totalDistance
                let distance = Self.distanceMeters(of: w).map { $0 / 1000 }
                return HealthWorkoutSummary(id: w.uuid, type: w.workoutActivityType, start: w.startDate,
                                            durationMinutes: w.duration / 60, calories: kcal,
                                            distanceKm: distance, sourceName: w.sourceRevision.source.name,
                                            indoor: w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool)
            }
    }

    /// 找与这段时间重叠的、其他设备（如 Apple Watch「体能训练」）记录的体能训练，用它的实测消耗
    func overlappingExternalWorkout(start: Date, end: Date) async -> MeasuredWorkout? {
        guard isAvailable else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-15 * 60),
                                                    end: end.addingTimeInterval(15 * 60))
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        guard let workouts = try? await descriptor.result(for: store) else { return nil }
        let myBundle = Bundle.main.bundleIdentifier ?? ""
        let span = max(end.timeIntervalSince(start), 60)
        let best = workouts
            .filter { $0.sourceRevision.source.bundleIdentifier != myBundle }
            .map { w -> (HKWorkout, Double) in
                let overlap = min(w.endDate, end).timeIntervalSince(max(w.startDate, start))
                return (w, overlap / min(span, max(w.duration, 60)))
            }
            .filter { $0.1 >= 0.5 }
            .max { $0.1 < $1.1 }?.0
        guard let w = best,
              let kcal = w.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()), kcal > 0 else { return nil }
        let hr = w.statistics(for: HKQuantityType(.heartRate))
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return MeasuredWorkout(calories: kcal, healthWorkoutID: w.uuid,
                               source: .external(w.sourceRevision.source.name),
                               averageHeartRate: hr?.averageQuantity()?.doubleValue(for: bpm),
                               maxHeartRate: hr?.maximumQuantity()?.doubleValue(for: bpm))
    }

    // MARK: - 户外路线

    /// 写入一次带 GPS 路线的户外训练（「健康」和「健身」App 中能看到地图）
    func saveOutdoorWorkout(type: HKWorkoutActivityType, start: Date, end: Date, calories: Double,
                            distanceKm: Double, track: [GeoPoint]) async throws -> UUID? {
        guard isAvailable else { return nil }
        let config = HKWorkoutConfiguration()
        config.activityType = type
        config.locationType = .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        var samples: [HKSample] = [HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                                                    start: start, end: end)]
        if distanceKm > 0, let dType = distanceType(for: type) {
            samples.append(HKQuantitySample(type: dType, quantity: HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: distanceKm),
                                            start: start, end: end))
        }
        try await builder.addSamples(samples)
        try await builder.endCollection(at: end)
        guard let workout = try await builder.finishWorkout() else { return nil }
        let locations = track.compactMap { p -> CLLocation? in
            guard let t = p.time else { return nil }
            return CLLocation(coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), altitude: p.ele ?? 0,
                              horizontalAccuracy: 5, verticalAccuracy: p.ele == nil ? -1 : 5, timestamp: t)
        }
        if locations.count >= 2 {
            let rb = HKWorkoutRouteBuilder(healthStore: store, device: .local())
            try await rb.insertRouteData(locations)
            _ = try await rb.finishRoute(with: workout, metadata: nil)
        }
        return workout.uuid
    }

    /// 给已有的体能训练（例如手表写入的）补上 GPS 路线；失败（权限、来源限制）就算了
    func attachRoute(_ track: [GeoPoint], toWorkout id: String) async {
        guard isAvailable, let uuid = UUID(uuidString: id) else { return }
        let locations = track.compactMap { p -> CLLocation? in
            guard let t = p.time else { return nil }
            return CLLocation(coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), altitude: p.ele ?? 0,
                              horizontalAccuracy: 5, verticalAccuracy: p.ele == nil ? -1 : 5, timestamp: t)
        }
        guard locations.count >= 2 else { return }
        let d = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObjects(with: [uuid]))], sortDescriptors: [])
        guard let workout = try? await d.result(for: store).first else { return }
        let rb = HKWorkoutRouteBuilder(healthStore: store, device: .local())
        guard (try? await rb.insertRouteData(locations)) != nil else { return }
        _ = try? await rb.finishRoute(with: workout, metadata: nil)
    }

    /// 「健康」中带路线的户外训练（最近一年）
    func outdoorWorkoutsWithRoutes(limit: Int = 60) async -> [HKWorkout] {
        guard isAvailable else { return [] }
        try? await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType(), HKSeriesType.workoutRoute()])
        let types: [HKWorkoutActivityType] = [.hiking, .walking, .running, .cycling]
        let byType = NSCompoundPredicate(orPredicateWithSubpredicates: types.map { HKQuery.predicateForWorkouts(with: $0) })
        let since = HKQuery.predicateForSamples(withStart: Calendar.current.date(byAdding: .year, value: -1, to: .now), end: .now)
        let d = HKSampleQueryDescriptor(predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: [byType, since]))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: limit)
        return (try? await d.result(for: store)) ?? []
    }

    /// 读取一次训练的 GPS 路线
    func route(for workout: HKWorkout) async -> [GeoPoint] {
        let routes = HKSampleQueryDescriptor(predicates: [.sample(type: HKSeriesType.workoutRoute(),
                                                                  predicate: HKQuery.predicateForObjects(from: workout))],
                                             sortDescriptors: [], limit: 5)
        guard let list = (try? await routes.result(for: store))?.compactMap({ $0 as? HKWorkoutRoute }), !list.isEmpty else { return [] }
        var out: [GeoPoint] = []
        for r in list {
            let pts: [GeoPoint] = await withCheckedContinuation { cont in
                var acc: [GeoPoint] = []
                let q = HKWorkoutRouteQuery(route: r) { _, locs, done, _ in
                    acc += (locs ?? []).map { GeoPoint(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
                                                       ele: $0.verticalAccuracy >= 0 ? $0.altitude : nil, time: $0.timestamp) }
                    if done { cont.resume(returning: acc) }
                }
                store.execute(q)
            }
            out += pts
        }
        return out.sorted { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
    }

    // MARK: - 写入

    /// 写入一次体能训练，返回"健康"中的 UUID
    func saveWorkout(type: HKWorkoutActivityType, start: Date, minutes: Double,
                     calories: Double, distanceKm: Double) async throws -> UUID? {
        guard isAvailable else { return nil }
        let end = start.addingTimeInterval(minutes * 60)
        let config = HKWorkoutConfiguration()
        config.activityType = type
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)

        var samples: [HKSample] = [
            HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                             start: start, end: end)
        ]
        if distanceKm > 0, let dType = distanceType(for: type) {
            samples.append(HKQuantitySample(type: dType,
                                            quantity: HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: distanceKm),
                                            start: start, end: end))
        }
        try await builder.addSamples(samples)
        try await builder.endCollection(at: end)
        let workout = try await builder.finishWorkout()
        return workout?.uuid
    }

    private func distanceType(for type: HKWorkoutActivityType) -> HKQuantityType? {
        switch type {
        case .running, .walking, .hiking: return distanceWalkRun
        case .cycling: return distanceCycling
        case .swimming: return distanceSwimming
        default: return nil
        }
    }

    /// 写入一条饮食记录，返回各样本 UUID
    func saveFood(name: String, date: Date, nutrition: Nutrition) async throws -> [UUID] {
        guard isAvailable else { return [] }
        let meta: [String: Any] = [HKMetadataKeyFoodType: name]
        var samples: [HKQuantitySample] = []
        func add(_ type: HKQuantityType, _ unit: HKUnit, _ v: Double) {
            guard v > 0 else { return }
            samples.append(HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: v),
                                            start: date, end: date, metadata: meta))
        }
        add(dietaryEnergy, .kilocalorie(), nutrition.calories)
        add(protein, .gram(), nutrition.protein)
        add(carbs, .gram(), nutrition.carbs)
        add(fat, .gram(), nutrition.fat)
        guard !samples.isEmpty else { return [] }
        try await store.save(samples)
        return samples.map(\.uuid)
    }

    /// entry：输入的原值；按磅输入的按磅写入「健康」（不经换算）
    func saveWeight(_ kg: Double, entry: WeightAmount? = nil, date: Date) async throws -> UUID? {
        guard isAvailable else { return nil }
        let q = entry.flatMap { $0.unit == .lb && $0.matches(kg) ? HKQuantity(unit: .pound(), doubleValue: $0.value) : nil }
            ?? HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
        let sample = HKQuantitySample(type: bodyMass, quantity: q,
                                      start: date, end: date)
        try await store.save(sample)
        return sample.uuid
    }

    /// 删除本 App 写入的体能训练及其关联的能量/距离样本
    func deleteWorkout(id: String) async {
        guard isAvailable, let uuid = UUID(uuidString: id) else { return }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObjects(with: [uuid]))], sortDescriptors: [])
        if let workout = try? await descriptor.result(for: store).first {
            let associated = HKQuery.predicateForObjects(from: workout)
            for type in [energy, distanceWalkRun, distanceCycling, distanceSwimming] {
                _ = try? await store.deleteObjects(of: type, predicate: associated)
            }
            try? await store.delete(workout)
        }
    }

    /// 删除本 App 之前写入的样本
    func deleteSamples(ids: [String]) async {
        let uuids = Set(ids.compactMap(UUID.init(uuidString:)))
        guard isAvailable, !uuids.isEmpty else { return }
        let predicate = HKQuery.predicateForObjects(with: uuids)
        let types: [HKObjectType] = [HKObjectType.workoutType(), energy, dietaryEnergy, protein, carbs, fat, bodyMass,
                                     distanceWalkRun, distanceCycling, distanceSwimming]
        for type in types {
            _ = try? await store.deleteObjects(of: type, predicate: predicate)
        }
    }
}
