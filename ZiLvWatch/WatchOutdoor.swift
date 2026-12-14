import Foundation
import SwiftUI
import MapKit
import HealthKit
import CoreLocation
import CoreMotion
import WatchKit
import Observation

/// 手表上的有氧 / 户外记录：HKWorkoutSession（室内或户外）+ 户外 GPS 路线写入「健康」+ 气压计海拔 + 按路线导航提醒。
/// 室内 / 户外是项目的「变体」（跑步 · 室内 / 户外 / 越野，骑行 · 室内 / 户外…），开始前手动选，默认上次选的；
/// 开始后一分钟内还能改。户外变体开 GPS（轨迹 + 地图页），室内变体不开 GPS。
/// 室内跑步 / 快走的距离由手表估算（加速度计，户外跑步时会自动校准步幅），标「估算」，结束时可改为跑步机上的实际里程。
@MainActor
@Observable
final class WatchOutdoorSession: NSObject {
    let uid = UUID().uuidString
    let profile: CardioProfile
    let route: OutdoorRoutePayload?
    private(set) var variant: CardioProfile.Variant
    /// 已经开始（准备阶段为 false）
    private(set) var started = false
    /// 已经停止计时、等提交（结束表单）
    private(set) var stopped = false
    private(set) var switching = false
    private(set) var startDate = Date.now
    private(set) var endDate: Date?
    private(set) var track: [GeoPoint] = []
    /// GPS 距离（米）
    private(set) var distance: Double = 0
    /// 手表估算的距离（米；室内跑步 / 快走。没测到 = nil）
    private(set) var estimatedDistance: Double?
    private(set) var ascent: Double = 0
    private(set) var descent: Double = 0
    private(set) var altitude: Double?
    private(set) var speed: Double = 0
    private(set) var movingSeconds: Double = 0
    private(set) var heartRate: Double = 0
    private(set) var activeEnergy: Double = 0
    private(set) var tracker: RouteTracker?
    private(set) var lastEvent: String?
    private(set) var isPaused = false
    private(set) var lastAccuracy: Double?
    private(set) var lastFix: Date?
    /// 倒计时目标（秒；nil = 正计时）。到点不自动结束，继续记超出的时间
    private(set) var targetSeconds: Double?
    // 游泳（数据都取 HealthKit 给的：distanceSwimming、swimmingStrokeCount、lap 事件和泳姿元数据）
    /// 泳池长度（开始前填，记住上次的值）
    var poolLength = PoolLength.last()
    private(set) var swimDistance: Double?
    private(set) var strokes: Double?
    private(set) var laps = 0
    private(set) var strokeLaps: [Int: Int] = [:]
    var isSwim: Bool { profile.activityRaw == CardioActivityRaw.swimming }
    var isPool: Bool { isSwim && indoor }
    var swimSummary: SwimSummary {
        SwimSummary(pool: isPool, poolLength: isPool ? poolLength : nil, distanceM: swimDistance, laps: isPool ? laps : nil,
                    strokes: strokes, strokeLaps: strokeLaps, seconds: elapsed())
    }
    @ObservationIgnored private var goalTask: Task<Void, Never>?
    static let lastTargetKey = "cardioLastTargetMinutes"

    func signal(at now: Date = .now) -> SatelliteSignal { .from(accuracy: lastAccuracy, lastFix: lastFix, now: now) }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var locating = false
    @ObservationIgnored private var altimeterOn = false
    @ObservationIgnored private var eleSamples: [Double] = []
    @ObservationIgnored private var baroBase: Double?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var pausedTotal: Double = 0
    @ObservationIgnored private var hrSum = 0.0
    @ObservationIgnored private var hrCount = 0.0

    var indoor: Bool { variant.indoor }
    var mode: CardioProfile.Variant { variant }
    var activityName: String { profile.name }
    var displayName: String { profile.displayName(variant) }
    var distanceSource: DistanceSource? { CardioDistance.autoSource(indoor: indoor, mode: variant.distance) }
    /// 界面显示的距离（米；没有自动距离 = nil）
    var shownDistance: Double? {
        switch variant.distance {
        case .none: return nil
        case .gps: return distance
        case .estimated: return estimatedDistance
        case .swim: return swimDistance
        }
    }
    /// 还能不能换变体：开始前随时；开始后一分钟内（按路线走时不能改）
    func canSwitch(at now: Date = .now) -> Bool {
        profile.hasVariants && route == nil && !stopped
            && (!started || now.timeIntervalSince(startDate) < CardioProfiles.switchWindow)
    }

    init(profile: CardioProfile, route: OutdoorRoutePayload?) {
        self.profile = profile
        self.route = route
        // 按路线走：户外变体；否则默认上次选的变体
        variant = route != nil ? (profile.variants.first { !$0.indoor } ?? profile.variants[0]) : CardioProfiles.lastVariant(of: profile)
        if let route { tracker = RouteTracker(points: route.points, turnaroundIndex: route.turnaroundIndex) }
        super.init()
        location.delegate = self
        location.activityType = profile.activityRaw == CardioActivityRaw.cycling ? .otherNavigation : .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = 5
    }

    // MARK: 计时目标

    /// 开始前设倒计时（分钟；nil = 正计时）
    func setTarget(minutes: Int?) {
        targetSeconds = minutes.map { Double(max(1, $0)) * 60 }
        if let minutes { UserDefaults.standard.set(minutes, forKey: Self.lastTargetKey) }
        scheduleGoalAlerts()
    }

    /// 加 / 减时间（全程可用；iPhone 上点的也走这里）
    func adjustTarget(by s: Double) {
        guard targetSeconds != nil else { return }
        targetSeconds = CardioGoal.adjusted(targetSeconds, by: s)
        scheduleGoalAlerts()
        WatchStore.shared.publishLive()
    }

    /// 快到时、到点时振动（熄屏也提醒）；暂停时不提醒，继续后重新安排
    private func scheduleGoalAlerts() {
        goalTask?.cancel()
        guard started, !stopped, !isPaused, let t = targetSeconds else { return }
        let e = elapsed()
        let warn = TimerPrefs.warnSeconds
        goalTask = Task { [weak self] in
            if warn > 0, t - e > warn {
                try? await Task.sleep(for: .seconds(t - e - warn))
                guard !Task.isCancelled, self != nil else { return }
                WKInterfaceDevice.current().play(.directionUp)
            }
            let left = t - (self?.elapsed() ?? t)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled, self != nil else { return }
            WKInterfaceDevice.current().play(.notification)
        }
    }

    // MARK: 准备 / 开始

    /// 准备开始：户外变体先开定位让 GPS 搜星（室内不开）
    func prepare() {
        guard !indoor else { return }
        location.requestWhenInUseAuthorization()
        startLocation()
    }

    /// 换变体（开始前随时；开始后一分钟内）
    func choose(_ v: CardioProfile.Variant) {
        guard canSwitch(), v != variant else { return }
        if started {
            Task { await switchVariant(to: v) }
        } else {
            variant = v
            if v.indoor { stopLocation() } else { location.requestWhenInUseAuthorization(); startLocation() }
        }
    }

    func start() async {
        guard !started else { return }
        started = true
        startDate = .now
        if route == nil { CardioProfiles.remember(variant, of: profile) }
        if isPool { PoolLength.remember(poolLength) }
        scheduleGoalAlerts()
        if !indoor {
            startLocation()
            startAltimeter()
        } else {
            stopLocation()
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        let swimTypes: Set<HKQuantityType> = [HKQuantityType(.distanceSwimming), HKQuantityType(.swimmingStrokeCount)]
        let share: Set<HKSampleType> = Set([HKObjectType.workoutType(), HKSeriesType.workoutRoute(), distanceType]).union(swimTypes)
        let read: Set<HKObjectType> = Set([HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), distanceType,
                                           HKObjectType.workoutType()]).union(swimTypes)
        try? await store.requestAuthorization(toShare: share, read: read)
        await beginHealthSession()
        // 游泳：开防水锁（水中只靠数码表冠和按钮；结束时转表冠排水解锁）
        if isSwim { WKInterfaceDevice.current().enableWaterLock() }
    }

    private func beginHealthSession() async {
        let config = HKWorkoutConfiguration()
        config.activityType = HKWorkoutActivityType(rawValue: profile.activityRaw) ?? .other
        config.locationType = indoor ? .indoor : .outdoor
        if isSwim {
            // 和「体能训练」App 一样：泳池按泳池长度计趟数和距离，开放水域用 GPS
            config.locationType = indoor ? .unknown : .outdoor
            config.swimmingLocationType = indoor ? .pool : .openWater
            if indoor { config.lapLength = HKQuantity(unit: poolLength.unit == .meter ? .meter() : .yard(), doubleValue: poolLength.value) }
        }
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            // 室内跑步 / 快走：确保收集手表估算的距离
            if variant.distance == .estimated { source.enableCollection(for: HKQuantityType(.distanceWalkingRunning), predicate: nil) }
            if isSwim {
                source.enableCollection(for: HKQuantityType(.distanceSwimming), predicate: nil)
                source.enableCollection(for: HKQuantityType(.swimmingStrokeCount), predicate: nil)
            }
            b.dataSource = source
            b.delegate = self
            session = s
            builder = b
            routeBuilder = indoor ? nil : HKWorkoutRouteBuilder(healthStore: store, device: nil)
            s.startActivity(with: startDate)
            try await b.beginCollection(at: startDate)
            if isPaused { s.pause() }
        } catch {
            session = nil; builder = nil; routeBuilder = nil
        }
    }

    /// 开始后换变体：放弃刚开始的体能训练会话，按新的场地从同一开始时间重新开始（距离、轨迹重新算）
    private func switchVariant(to v: CardioProfile.Variant) async {
        guard started, !switching, v != variant else { return }
        switching = true
        defer { switching = false }
        if let s = session {
            s.end()
            builder?.discardWorkout()
            routeBuilder?.discard()
            for _ in 0..<30 where s.state != .ended { try? await Task.sleep(for: .milliseconds(100)) }
        }
        session = nil; builder = nil; routeBuilder = nil
        variant = v
        CardioProfiles.remember(v, of: profile)
        track = []; distance = 0; estimatedDistance = nil; speed = 0; movingSeconds = 0
        eleSamples = []; ascent = 0; descent = 0
        if indoor {
            stopLocation()
            stopAltimeter()
            altitude = nil; baroBase = nil
        } else {
            startLocation()
            startAltimeter()
        }
        lastEvent = "已改为" + displayName
        WKInterfaceDevice.current().play(.click)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { WatchStore.shared.publishLive(); return }
        #endif
        if HKHealthStore.isHealthDataAvailable() { await beginHealthSession() }
        WatchStore.shared.publishLive()
    }

    // MARK: 定位 / 气压计

    private func startLocation() {
        guard !locating else { return }
        locating = true
        location.startUpdatingLocation()
    }

    private func stopLocation() {
        guard locating else { return }
        locating = false
        location.stopUpdatingLocation()
    }

    private func startAltimeter() {
        guard !altimeterOn, CMAltimeter.isRelativeAltitudeAvailable() else { return }
        altimeterOn = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
            guard let self, let d else { return }
            MainActor.assumeIsolated { self.barometer(d.relativeAltitude.doubleValue) }
        }
    }

    private func stopAltimeter() {
        guard altimeterOn else { return }
        altimeterOn = false
        altimeter.stopRelativeAltitudeUpdates()
    }

    // MARK: 进行中

    func togglePause() {
        if isPaused {
            if let p = pausedAt { pausedTotal += Date.now.timeIntervalSince(p) }
            pausedAt = nil
            session?.resume()
        } else {
            pausedAt = .now
            session?.pause()
        }
        isPaused.toggle()
        scheduleGoalAlerts()
        WatchStore.shared.publishLive()
    }

    func elapsed(at now: Date = .now) -> Double {
        guard started else { return 0 }
        let t = stopped ? (endDate ?? now) : now
        if let b = builder { return b.elapsedTime(at: t) }
        return max(0, t.timeIntervalSince(startDate) - pausedTotal - (pausedAt.map { t.timeIntervalSince($0) } ?? 0))
    }

    /// 平均配速用的速度（米/秒）：户外按 GPS 当前速度，室内按估算距离 / 用时
    func paceSpeed(at now: Date = .now) -> Double {
        if variant.distance == .gps { return speed }
        guard let d = shownDistance, d > 0 else { return 0 }
        let e = elapsed(at: now)
        return e > 0 ? d / e : 0
    }

    /// 实时状态（发给 iPhone）
    func liveState(now: Date = .now) -> WatchLiveState {
        var o = OutdoorLive(activityName: displayName, routeID: route?.id, routeName: route?.name, distanceM: shownDistance ?? 0,
                            ascentM: ascent, descentM: descent, altitude: altitude, speed: paceSpeed(at: now),
                            fraction: tracker?.fraction, remainingM: tracker?.remaining, isOffRoute: tracker?.isOffRoute ?? false,
                            lastEvent: lastEvent, track: indoor ? [] : GeoMath.resample(track, maxPoints: 300))
        o.indoor = indoor
        o.distanceSource = shownDistance == nil ? nil : distanceSource
        o.targetSeconds = targetSeconds
        return WatchLiveState(uid: uid, title: route?.name ?? displayName, startedAt: startDate, elapsed: elapsed(at: now),
                              sentAt: now, heartRate: heartRate, activeEnergy: activeEnergy, exercises: [], current: 0,
                              currentSet: 0, restEnd: nil, restTotal: 0, isPaused: isPaused, outdoor: o)
    }

    /// 放弃（准备阶段取消 / iPhone 上初始化了紫律）：停止定位、气压计和体能训练会话，不保存到「健康」
    func discard() {
        goalTask?.cancel()
        stopLocation()
        stopAltimeter()
        session?.end()
        builder?.discardWorkout()
        routeBuilder?.discard()
        session = nil; builder = nil; routeBuilder = nil
    }

    /// 停止计时（进入结束提交表单）：停定位、结束会话和数据收集，还没写入「健康」
    func stop() async {
        guard started, !stopped else { return }
        goalTask?.cancel()
        stopLocation()
        stopAltimeter()
        let end = Date.now
        if let b = builder { readStatistics(b) }
        if let session, let builder {
            session.end()
            try? await builder.endCollection(at: end)
            readStatistics(builder)
        }
        endDate = end
        stopped = true
    }

    /// 提交：写入「健康」（含户外路线），返回发给 iPhone 的结果。
    /// - manualKm: 用户结束时填的距离（公里；没填 = nil，用自动的 GPS / 估算）
    /// - extras: 其他选填项（没填的不在里面）
    func save(manualKm: Double?, extras: [CardioField: Double]) async -> WatchOutdoorResult {
        if !stopped { await stop() }
        let end = endDate ?? .now
        let auto = shownDistance
        let final = CardioDistance.final(autoMeters: auto, autoSource: distanceSource, manualKm: manualKm)
        var healthID: String?
        if let builder {
            var meta: [String: Any] = [HKMetadataKeyIndoorWorkout: indoor]
            if final.source == .manual, let m = final.meters { meta["ZiLvManualDistanceMeters"] = m }
            try? await builder.addMetadata(meta)
            if let w = try? await builder.finishWorkout() {
                healthID = w.uuid.uuidString
                if !indoor { _ = try? await routeBuilder?.finishRoute(with: w, metadata: nil) }
            }
        }
        var r = WatchOutdoorResult(uid: uid, activityName: activityName, routeID: route?.id, routeName: route?.name,
                                   start: startDate, end: end, movingSeconds: movingSeconds, distanceM: final.meters ?? 0,
                                   ascentM: ascent, descentM: descent, activeEnergyKcal: activeEnergy,
                                   averageHeartRate: hrCount > 0 ? hrSum / hrCount : nil,
                                   track: indoor ? [] : GeoMath.resample(track, maxPoints: 4000), healthWorkoutID: healthID)
        r.indoor = indoor
        r.distanceSource = final.source
        r.autoDistanceM = final.source == .manual ? auto.flatMap { $0 > 0 ? $0 : nil } : nil
        let ex = Dictionary(uniqueKeysWithValues: extras.filter { $0.key != .distance }.map { ($0.key.rawValue, $0.value) })
        r.extras = ex.isEmpty ? nil : ex
        r.activityRaw = profile.activityRaw
        r.variant = variant.name
        if isSwim { r.swim = swimSummary }
        session = nil; builder = nil; routeBuilder = nil
        return r
    }

    // MARK: 数据

    fileprivate func ingest(_ locs: [CLLocation]) {
        if let l = locs.last { lastAccuracy = l.horizontalAccuracy; lastFix = l.timestamp }
        guard started, !stopped, !indoor, !isPaused else { return }
        let good = locs.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 30 }
        if !good.isEmpty { routeBuilder?.insertRouteData(good) { _, _ in } }
        for l in good {
            var p = GeoPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                             ele: l.verticalAccuracy >= 0 ? l.altitude : nil, time: l.timestamp)
            if let last = track.last {
                let d = GeoMath.distance(last, p)
                guard d >= 3 else { continue }
                let dt = max(0.5, l.timestamp.timeIntervalSince(last.time ?? l.timestamp))
                distance += d
                speed = d / dt
                if speed > 0.4 && speed < 25 { movingSeconds += dt }
            }
            if baroBase != nil, let a = altitude { p.ele = a }
            if var t = tracker {
                let events = t.update(p)
                tracker = t
                if p.ele == nil, !t.isOffRoute, let e = t.currentElevation { p.ele = e }
                for e in events { alert(e) }
            }
            track.append(p)
            if baroBase == nil, let e = p.ele { elevation(e) }
        }
    }

    private func barometer(_ relative: Double) {
        guard !indoor else { return }
        if baroBase == nil { baroBase = track.last?.ele ?? 0 }
        altitude = (baroBase ?? 0) + relative
        elevation(altitude!)
    }

    private func elevation(_ e: Double) {
        if baroBase == nil { altitude = e }
        eleSamples.append(e)
        let c = GeoMath.elevationChange(eleSamples)
        ascent = c.up
        descent = c.down
    }

    private func alert(_ e: RouteTracker.Event) {
        let device = WKInterfaceDevice.current()
        switch e {
        case .offRoute(let d):
            lastEvent = "偏离路线 \(Int(d)) 米"
            device.play(.failure)
        case .backOnRoute:
            lastEvent = "已回到路线"
            device.play(.success)
        case .turnaround:
            lastEvent = "到达折返点，开始返程"
            device.play(.directionDown)
        case .finished:
            lastEvent = "已到达终点"
            device.play(.success)
        }
    }

    fileprivate func readStatistics(_ b: HKLiveWorkoutBuilder) {
        guard b === builder else { return }
        if let hr = b.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute())) {
            heartRate = hr
            if !stopped { hrSum += hr; hrCount += 1 }
        }
        if let kcal = b.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            activeEnergy = kcal
        }
        if isSwim {
            if let m = b.statistics(for: HKQuantityType(.distanceSwimming))?.sumQuantity()?.doubleValue(for: .meter()) { swimDistance = m }
            if let n = b.statistics(for: HKQuantityType(.swimmingStrokeCount))?.sumQuantity()?.doubleValue(for: .count()) { strokes = n }
            // 趟数和泳姿：HealthKit 的 lap 事件（泳池），泳姿在事件元数据 HKMetadataKeySwimmingStrokeStyle
            let lapEvents = b.workoutEvents.filter { $0.type == .lap }
            laps = lapEvents.count
            var styles: [Int: Int] = [:]
            for e in lapEvents {
                if let n = e.metadata?[HKMetadataKeySwimmingStrokeStyle] as? NSNumber { styles[n.intValue, default: 0] += 1 }
            }
            strokeLaps = styles
        }
        if variant.distance == .estimated,
           let m = b.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) {
            estimatedDistance = m
        }
    }
}

extension WatchOutdoorSession: CLLocationManagerDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.ingest(locations) }
    }
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.readStatistics(workoutBuilder) }
    }
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // 游泳的趟（lap）和分段事件
        Task { @MainActor in self.readStatistics(workoutBuilder) }
    }
}

// MARK: - 界面

/// 有氧 / 户外：选路线或直接选项目
struct WatchOutdoorStartView: View {
    let store: WatchStore

    var body: some View {
        List {
            if !store.routes.isEmpty {
                Section("路线") {
                    ForEach(store.routes) { r in
                        Button {
                            store.startOutdoor(CardioProfiles.profile(activityRaw: r.activityRaw)
                                               ?? CardioProfiles.profile(activityRaw: CardioActivityRaw.hiking)!, route: r)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).lineLimit(2)
                                Text("\(r.mode.title) · \(String(format: "%.1f", r.distanceM / 1000)) km · ↑\(Int(r.ascentM)) m")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { store.removeRoutes(at: $0) }
                }
            }
            Section {
                ForEach(CardioProfiles.all) { p in
                    Button { store.startOutdoor(p, route: nil) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Label(p.name, systemImage: p.symbol)
                            if p.hasVariants, let n = CardioProfiles.lastVariant(of: p).name {
                                Text("上次：\(n)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("直接记录")
            } footer: {
                Text("跑步、快走、骑行开始前选室内 / 户外（默认上次的）。户外用 GPS 记录轨迹和地图。" + (store.routes.isEmpty ? "在 iPhone 的路线详情里点「发送到手表」，路线会出现在这里。" : ""))
            }
        }
        .navigationTitle("有氧 / 户外")
    }
}

/// 准备开始：选变体（室内 / 户外…，默认上次的），点「开始」
struct WatchCardioPrepareView: View {
    let store: WatchStore
    let session: WatchOutdoorSession

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Label(session.route?.name ?? session.profile.name, systemImage: session.profile.symbol)
                    .font(.headline).foregroundStyle(Color.brand).lineLimit(2)
                if session.canSwitch() {
                    // 变体按钮：两三个一行
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 4)], spacing: 4) {
                        ForEach(session.profile.variants) { v in
                            Button { session.choose(v) } label: {
                                Text(v.name ?? session.profile.name).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(session.variant == v ? .brand : .gray)
                        }
                    }
                } else {
                    Text(session.indoor ? "室内" : "户外").font(.caption).foregroundStyle(.secondary)
                }
                if !session.indoor {
                    TimelineView(.periodic(from: .now, by: 2)) { ctx in
                        SatelliteSignalView(signal: session.signal(at: ctx.date))
                    }
                }
                Text(modeHint).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if session.isPool { poolPicker }
                goalPicker
                Button { Task { await store.beginOutdoor() } } label: {
                    Label("开始", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.brand)
                Button("取消", role: .cancel) { store.cancelOutdoor() }.font(.footnote)
            }
        }
    }

    /// 泳池长度（默认上次的）：常用长度 + 微调；单位米 / 码
    @ViewBuilder
    private var poolPicker: some View {
        Text("泳池长度 \(session.poolLength.text)").font(.headline.monospacedDigit())
        HStack(spacing: 3) {
            ForEach(PoolLength.common, id: \.text) { p in
                Button(p.text) { session.poolLength = p }
                    .font(.system(size: 12, weight: .semibold))
                    .tint(session.poolLength == p ? .brand : .gray)
            }
        }
        .buttonStyle(.bordered).controlSize(.mini)
        HStack {
            Button("−1") { session.poolLength.value = max(PoolLength.range.lowerBound, session.poolLength.value - 1) }
            Button(session.poolLength.unit == .meter ? "改为码" : "改为米") {
                session.poolLength.unit = session.poolLength.unit == .meter ? .yard : .meter
            }
            Button("+1") { session.poolLength.value = min(PoolLength.range.upperBound, session.poolLength.value + 1) }
        }
        .buttonStyle(.bordered).controlSize(.mini).font(.system(size: 12))
        Text("开始后自动开防水锁；结束时转动数码表冠排水解锁").font(.caption2).foregroundStyle(.secondary)
    }

    /// 正计时 / 倒计时（分钟，默认上次的）
    @ViewBuilder
    private var goalPicker: some View {
        let minutes = session.targetSeconds.map { Int($0 / 60) }
        HStack(spacing: 4) {
            Button { session.setTarget(minutes: nil) } label: { Text("正计时").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity) }
                .tint(minutes == nil ? .brand : .gray)
            Button {
                let last = UserDefaults.standard.integer(forKey: WatchOutdoorSession.lastTargetKey)
                session.setTarget(minutes: last > 0 ? last : 30)
            } label: { Text("倒计时").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity) }
                .tint(minutes != nil ? .brand : .gray)
        }
        .buttonStyle(.bordered)
        if let m = minutes {
            HStack {
                Button("−5") { session.setTarget(minutes: max(1, m - 5)) }
                Text("\(m) 分钟").font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                Button("+5") { session.setTarget(minutes: m + 5) }
            }
            .buttonStyle(.bordered).controlSize(.mini)
        }
    }

    private var modeHint: String {
        switch session.variant.distance {
        case .gps: return "户外：GPS 记录距离、轨迹和地图"
        case .swim: return session.indoor ? "泳池：手表按泳池长度计趟数、距离和泳姿" : "开放水域：GPS 记录距离和轨迹，出发前在岸上等定位"
        case .estimated: return "室内：不开 GPS，距离由手表估算，结束时可改为跑步机上的里程"
        case .none:
            let f = session.variant.fields.map(\.title).joined(separator: "、")
            return "以计时为主" + (f.isEmpty ? "" : "，结束时可选填" + f)
        }
    }
}

/// 进行中：数据 / 地图（户外）/ 控制。
/// 户外：数据页（按项目配置的主指标 + 海拔爬升 + 心率区间）、地图页（当前位置、已走轨迹、路线，跟随朝向，表冠缩放，底部一行关键数据）。
/// 省电：地图只在地图页渲染；熄屏（常亮低亮度）时不画地图、数据每 15 秒刷新一次
struct WatchOutdoorView: View {
    let store: WatchStore
    let session: WatchOutdoorSession
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var page = 0
    @State private var mapStyleIndex = 0
    @State private var position: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var following = true
    /// 地图相机距离（米，表冠缩放）
    @State private var zoom: Double = 800
    @FocusState private var mapFocused: Bool

    init(store: WatchStore, session: WatchOutdoorSession) {
        self.store = store
        self.session = session
        // 按路线走时先看地图
        _page = State(initialValue: session.route != nil ? 1 : 0)
    }

    var body: some View {
        TabView(selection: $page) {
            metrics.tag(0)
            if !session.indoor { mapPage.tag(1) }
            controls.tag(2)
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: page) { _, p in mapFocused = p == 1 }
        .onAppear { mapFocused = page == 1 }
    }

    /// 刷新间隔：熄屏时降频
    private var tick: Double { dimmed ? 15 : 1 }

    private var metrics: some View {
        TimelineView(.periodic(from: .now, by: tick)) { ctx in
            let primary = session.mode.primary
            VStack(alignment: .leading, spacing: 3) {
                Text(session.displayName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                let e = session.elapsed(at: ctx.date)
                let clock = CardioGoal.display(elapsed: e, target: session.targetSeconds)
                let over = CardioGoal.reached(elapsed: e, target: session.targetSeconds)
                if primary.first == .distance, let d = session.shownDistance {
                    // 户外：距离最大，计时其次
                    Text(String(format: "%.2f km", d / 1000)).font(.system(.title2, design: .rounded).monospacedDigit().bold())
                        .foregroundStyle(Color.brand)
                    Text(clock).font(.system(.title3, design: .rounded).monospacedDigit())
                        .foregroundStyle(over ? Color.orange : .primary)
                } else {
                    Text(clock).font(.system(.title2, design: .rounded).monospacedDigit().bold())
                        .foregroundStyle(over ? Color.orange : Color.brand)
                }
                if !dimmed { goalBanner(elapsed: e) }
                if !session.indoor && !dimmed {
                    SatelliteSignalView(signal: session.signal(at: ctx.date), showsText: session.signal(at: ctx.date) != .strong)
                }
                if let t = session.tracker {
                    ProgressView(value: t.fraction).tint(t.isOffRoute ? .red : .brand)
                    Text("\(Int(t.fraction * 100))% · 剩 \(String(format: "%.2f", t.remaining / 1000)) km").font(.caption2)
                }
                ForEach(Array(primary.enumerated()), id: \.offset) { i, m in
                    if !(i == 0 && m == .distance) { metricRow(m, now: ctx.date) }
                }
                // 户外都显示海拔和爬升（项目主指标里没有时）
                if !session.indoor && !session.isSwim && !primary.contains(.ascent) { metricRow(.ascent, now: ctx.date) }
                if let e = session.lastEvent {
                    Text(e).font(.caption2.bold()).foregroundStyle(session.tracker?.isOffRoute == true ? .red : .orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { HeartRateBadge(bpm: session.heartRate) }
        }
    }

    /// 倒计时快到 / 到点：提示加时或完成（到点不自动结束，继续记超出的时间）
    @ViewBuilder
    private func goalBanner(elapsed e: Double) -> some View {
        if CardioGoal.reached(elapsed: e, target: session.targetSeconds) {
            HStack(spacing: 4) {
                Button("完成") { Task { await store.finishOutdoor() } }.tint(.brand)
                Button("+5 分") { session.adjustTarget(by: 300) }
            }
            .controlSize(.mini).buttonStyle(.borderedProminent)
        } else if CardioGoal.nearEnd(elapsed: e, target: session.targetSeconds, warn: TimerPrefs.warnSeconds) {
            HStack(spacing: 4) {
                Text("快到了").font(.caption2).foregroundStyle(.secondary)
                Button("+1") { session.adjustTarget(by: 60) }
                Button("+5") { session.adjustTarget(by: 300) }
            }
            .controlSize(.mini).buttonStyle(.bordered)
        }
    }

    /// 当前心率所在区间（1–5；没有心率或没有区间设置 = nil）
    private var zone: Int? {
        guard session.heartRate > 0, let m = store.plan?.heartRateZoneModel else { return nil }
        let z = m.zone(of: session.heartRate)
        return z > 0 ? z : nil
    }

    @ViewBuilder
    private func metricRow(_ m: CardioMetric, now: Date) -> some View {
        switch m {
        case .time:
            EmptyView()   // 计时已在最上面
        case .distance:
            row(session.distanceSource == .estimated ? "距离（估算）" : "距离",
                session.shownDistance.map { String(format: "%.2f km", $0 / 1000) } ?? "--")
        case .pace:
            row(session.distanceSource == .estimated ? "平均配速" : "配速", GeoMath.paceText(metersPerSecond: session.paceSpeed(at: now)))
        case .speed:
            row("速度", String(format: "%.1f km/h", session.paceSpeed(at: now) * 3.6))
        case .heartRate:
            row("心率", session.heartRate > 0 ? "\(Int(session.heartRate))" + (zone.map { " · 区间 \($0)" } ?? "") : "--")
        case .energy:
            row("消耗", "\(Int(session.activeEnergy)) 千卡")
        case .ascent:
            row("海拔", session.altitude.map { "\(Int($0)) m" } ?? "--")
            row("爬升", "↑\(Int(session.ascent)) ↓\(Int(session.descent)) m")
        case .laps:
            row("趟数", "\(session.laps)")
        case .swimPace:
            row("配速", session.swimSummary.paceText ?? "--")
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).monospacedDigit() }.font(.footnote)
    }

    private var mapStyle: MapStyle {
        switch mapStyleIndex {
        case 1: return .imagery(elevation: .realistic)
        case 2: return .hybrid(elevation: .realistic)
        default: return .standard(elevation: .realistic, emphasis: .muted)
        }
    }

    /// 地图页：熄屏时不画地图，只显示数据（省电）
    @ViewBuilder
    private var mapPage: some View {
        if dimmed {
            mapInfo(now: .now).frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            map
        }
    }

    private var map: some View {
        // 轨迹最多画 500 个点（长距离时省电）
        let shown = GeoMath.resample(session.track, maxPoints: 500)
        return Map(position: $position) {
            if let r = session.route, r.points.count >= 2 {
                MapPolyline(coordinates: r.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(.orange, style: StrokeStyle(lineWidth: 3, dash: [5, 4]))
            }
            if shown.count >= 2 {
                MapPolyline(coordinates: shown.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(Color.brand, lineWidth: 4)
            }
            UserAnnotation()
        }
        .mapStyle(mapStyle)
        .focusable()
        .focused($mapFocused)
        .digitalCrownRotation($zoom, from: 150, through: 10_000, by: 50, sensitivity: .medium, isContinuous: false,
                              isHapticFeedbackEnabled: true)
        .onChange(of: zoom) { _, d in
            // 表冠缩放：以当前位置为中心改相机距离（之后不再自动跟随，点定位按钮恢复）
            guard let c = session.track.last ?? session.route?.points.first else { return }
            position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon),
                                         distance: d, heading: 0, pitch: 0))
            following = false
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 4) {
                Button { mapStyleIndex = (mapStyleIndex + 1) % 3 } label: { Image(systemName: "square.3.layers.3d") }
                if !following {
                    Button {
                        position = .userLocation(followsHeading: true, fallback: .automatic)
                        following = true
                    } label: { Image(systemName: "location.north.line.fill") }
                    .accessibilityLabel("回到当前位置并跟随朝向")
                }
            }
            .buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.mini)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 3) {
                HeartRateBadge(bpm: session.heartRate)
                if let z = zone { Text("Z\(z)").font(.caption2.bold()).foregroundStyle(Color.brand) }
            }
            .padding(4).background(.black.opacity(0.5), in: Capsule())
        }
        .overlay(alignment: .bottom) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in mapInfo(now: ctx.date) }
        }
    }

    /// 地图底部一行：用时、距离、配速 / 速度、爬升，信号弱时提示
    private func mapInfo(now: Date) -> some View {
        let cycling = session.mode.primary.contains(.speed)
        return VStack(spacing: 1) {
            HStack(spacing: 6) {
                info(CardioGoal.display(elapsed: session.elapsed(at: now), target: session.targetSeconds),
                     session.targetSeconds == nil ? "用时" : "剩余")
                info(String(format: "%.2f", (session.shownDistance ?? 0) / 1000), "公里")
                info(cycling ? String(format: "%.1f", session.paceSpeed(at: now) * 3.6) : GeoMath.paceText(metersPerSecond: session.paceSpeed(at: now)),
                     cycling ? "km/h" : "配速")
                info("\(Int(session.ascent))", "爬升 m")
            }
            if session.signal(at: now) == .none || session.signal(at: now) == .weak {
                Text(session.signal(at: now).title).font(.system(size: 10)).foregroundStyle(.orange)
            }
            if let t = session.tracker, t.isOffRoute { Text(session.lastEvent ?? "偏离路线").font(.system(size: 10, weight: .bold)).foregroundStyle(.red) }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    private func info(_ v: String, _ k: String) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(k).font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var controls: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            VStack(spacing: 10) {
                Button { session.togglePause() } label: {
                    Label(session.isPaused ? "继续" : "暂停", systemImage: session.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                }
                .tint(.yellow)
                Button { Task { await store.finishOutdoor() } } label: {
                    Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .tint(.red)
                if session.targetSeconds != nil {
                    // 加 / 减时间：全程可用，和 iPhone 同步
                    HStack(spacing: 3) {
                        ForEach([-60.0, 60, 300, 600], id: \.self) { s in
                            Button((s < 0 ? "−" : "+") + "\(Int(abs(s) / 60))") { session.adjustTarget(by: s) }
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }
                if session.canSwitch(at: ctx.date) {
                    // 开始后一分钟内还能换变体（例如选错了室内 / 户外）
                    ForEach(session.profile.variants.filter { $0 != session.variant }) { v in
                        Button { session.choose(v) } label: {
                            Label("改为" + (v.name ?? session.profile.name), systemImage: v.indoor ? "house" : "sun.max")
                                .frame(maxWidth: .infinity)
                        }
                        .tint(.gray)
                        .disabled(session.switching)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

/// 结束提交：用时、消耗、自动距离（GPS / 估算，仅供参考），选填项（起始为空，不给建议值）
struct WatchCardioFinishView: View {
    let store: WatchStore
    let session: WatchOutdoorSession
    @State private var texts: [CardioField: String] = [:]
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Label(session.route?.name ?? session.displayName, systemImage: session.profile.symbol)
                    .font(.headline).foregroundStyle(Color.brand).lineLimit(2)
                Text("用时 \(watchClock(session.elapsed()))").monospacedDigit()
                if session.activeEnergy > 0 { Text("活动能量 \(Int(session.activeEnergy)) 千卡") }
                if let d = session.shownDistance, d > 0 {
                    Text(String(format: "%.2f km", d / 1000) + (session.distanceSource?.label.map { "（\($0)）" } ?? ""))
                        .font(.title3.bold()).monospacedDigit()
                }
                if session.isSwim {
                    ForEach(session.swimSummary.noteLines, id: \.self) { Text($0).font(.footnote) }
                }
                ForEach(session.mode.fields) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fieldTitle(f)).font(.caption2).foregroundStyle(.secondary)
                        TextField("可选", text: Binding(get: { texts[f] ?? "" }, set: { texts[f] = $0 }))
                        if let t = texts[f], !t.trimmingCharacters(in: .whitespaces).isEmpty, f.parse(t) == nil {
                            Text("不是有效的数字，不会记录").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
                if session.mode.fields.contains(.distance), let d = session.shownDistance, d > 0 {
                    Text("不填就用手表\(session.distanceSource == .estimated ? "估算" : "记录")的距离；填了以你填的为准。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Button {
                    saving = true
                    let values = Dictionary(uniqueKeysWithValues: session.mode.fields.compactMap { f in
                        f.parse(texts[f] ?? "").map { (f, $0) }
                    })
                    Task { await store.submitOutdoor(manualKm: values[.distance], extras: values) }
                } label: {
                    Label("保存", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.brand).disabled(saving).padding(.top, 4)
            }
        }
    }

    private func fieldTitle(_ f: CardioField) -> String {
        if f == .distance && session.mode.distance == .estimated { return "跑步机上显示的距离（公里）" }
        return "\(f.title)（\(f.unit)）"
    }
}

struct WatchOutdoorSummaryView: View {
    let result: WatchOutdoorResult
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Label(result.routeName ?? LocationNaming.displayName(result.activityName, variant: result.variant, indoor: result.indoor),
                      systemImage: "checkmark.circle.fill").foregroundStyle(Color.brand).font(.headline)
                if result.distanceM > 0 {
                    Text(String(format: "%.2f km", result.distanceM / 1000) + (result.distanceSource?.label.map { "（\($0)）" } ?? ""))
                        .font(.title2.bold())
                }
                Text("用时 \(watchClock(result.end.timeIntervalSince(result.start)))")
                if result.indoor != true { Text("爬升 \(Int(result.ascentM)) m · 下降 \(Int(result.descentM)) m") }
                if result.activeEnergyKcal > 0 { Text("活动能量 \(Int(result.activeEnergyKcal)) 千卡") }
                if let hr = result.averageHeartRate { Text("平均心率 \(Int(hr))") }
                if let line = CardioDistance.extrasLine(result.extras ?? [:]) { Text(line).font(.footnote) }
                if let sw = result.swim { ForEach(sw.noteLines, id: \.self) { Text($0).font(.footnote) } }
                Text("已保存，会同步到 iPhone").font(.caption2).foregroundStyle(.secondary)
                Button("完成", action: onDone).buttonStyle(.borderedProminent).tint(.brand).padding(.top, 6)
            }
        }
    }
}

/// iPhone 上进行中的户外记录：数据和地图，可在手表上暂停 / 结束
struct WatchPhoneOutdoorView: View {
    let store: WatchStore
    let state: WatchLiveState
    let outdoor: OutdoorLive
    @State private var confirmEnd = false

    var body: some View {
        TabView {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(alignment: .leading, spacing: 3) {
                    Label("iPhone 记录中", systemImage: "iphone").font(.caption2).foregroundStyle(.secondary)
                    Text(watchClock(state.elapsed(at: ctx.date))).font(.system(.title2, design: .rounded).monospacedDigit().bold())
                        .foregroundStyle(Color.brand)
                    if let f = outdoor.fraction {
                        ProgressView(value: f).tint(outdoor.isOffRoute ? .red : .brand)
                        Text("\(Int(f * 100))% · 剩 \(String(format: "%.2f", (outdoor.remainingM ?? 0) / 1000)) km").font(.caption2)
                    }
                    row("距离", String(format: "%.2f km", outdoor.distanceM / 1000))
                    row("配速", GeoMath.paceText(metersPerSecond: outdoor.speed))
                    row("海拔", outdoor.altitude.map { "\(Int($0)) m" } ?? "--")
                    row("爬升", "↑\(Int(outdoor.ascentM)) ↓\(Int(outdoor.descentM)) m")
                    if store.workout.isRunning {
                        row("心率", store.workout.heartRate > 0 ? "\(Int(store.workout.heartRate))" : "--")
                        row("消耗", "\(Int(store.workout.activeEnergy)) 千卡")
                    }
                    if let e = outdoor.lastEvent { Text(e).font(.caption2.bold()).foregroundStyle(outdoor.isOffRoute ? .red : .orange) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Map {
                if outdoor.track.count >= 2 {
                    MapPolyline(coordinates: outdoor.track.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                        .stroke(Color.brand, lineWidth: 4)
                }
                if let last = outdoor.track.last {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: last.lat, longitude: last.lon)) {
                        Image(systemName: "figure.hiking").foregroundStyle(.white).padding(4).background(Color.brand, in: Circle())
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, emphasis: .muted))
            VStack(spacing: 10) {
                Button { PhoneConnector.shared.sendPhoneCommand(.togglePause) } label: {
                    Label(state.isPaused ? "继续" : "暂停", systemImage: state.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                }
                .tint(.yellow)
                Button { confirmEnd = true } label: { Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .tint(.red)
                Button("只在手表上隐藏") { store.hidePhoneOutdoor() }.font(.footnote)
            }
            .buttonStyle(.borderedProminent)
        }
        .tabViewStyle(.verticalPage)
        .confirmationDialog("结束 iPhone 上的户外记录？", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("结束并保存") { PhoneConnector.shared.sendPhoneCommand(.finish) }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).monospacedDigit() }.font(.footnote)
    }
}
