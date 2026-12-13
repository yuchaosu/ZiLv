import Foundation
import SwiftUI
import MapKit
import HealthKit
import CoreLocation
import CoreMotion
import WatchKit
import Observation

/// 手表上的户外运动类型
enum WatchOutdoorActivity: String, CaseIterable, Identifiable {
    case hiking = "徒步登山", running = "跑步", walking = "快走", cycling = "骑行（户外）"
    var id: String { rawValue }
    var hkType: HKWorkoutActivityType {
        switch self {
        case .hiking: return .hiking
        case .running: return .running
        case .walking: return .walking
        case .cycling: return .cycling
        }
    }
    var symbol: String {
        switch self {
        case .hiking: return "figure.hiking"
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .cycling: return "figure.outdoor.cycle"
        }
    }
    static func from(raw: UInt) -> WatchOutdoorActivity {
        switch HKWorkoutActivityType(rawValue: raw) {
        case .running?: return .running
        case .walking?: return .walking
        case .cycling?: return .cycling
        default: return .hiking
        }
    }
}

/// 手表户外记录：HKWorkoutSession（户外）+ GPS 路线写入「健康」+ 气压计海拔 + 按路线导航提醒
@MainActor
@Observable
final class WatchOutdoorSession: NSObject {
    let uid = UUID().uuidString
    let activity: WatchOutdoorActivity
    let route: OutdoorRoutePayload?
    private(set) var startDate = Date.now
    private(set) var track: [GeoPoint] = []
    private(set) var distance: Double = 0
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
    func signal(at now: Date = .now) -> SatelliteSignal { .from(accuracy: lastAccuracy, lastFix: lastFix, now: now) }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var eleSamples: [Double] = []
    @ObservationIgnored private var baroBase: Double?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var pausedTotal: Double = 0
    @ObservationIgnored private var hrSum = 0.0
    @ObservationIgnored private var hrCount = 0.0

    init(activity: WatchOutdoorActivity, route: OutdoorRoutePayload?) {
        self.activity = activity
        self.route = route
        if let route { tracker = RouteTracker(points: route.points, turnaroundIndex: route.turnaroundIndex) }
        super.init()
        location.delegate = self
        location.activityType = activity == .cycling ? .otherNavigation : .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = 5
    }

    func start() async {
        startDate = .now
        location.requestWhenInUseAuthorization()
        location.startUpdatingLocation()
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
                guard let self, let d else { return }
                MainActor.assumeIsolated { self.barometer(d.relativeAltitude.doubleValue) }
            }
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "skipHealthAuth") { return }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()]
        try? await store.requestAuthorization(toShare: share, read: read)
        let config = HKWorkoutConfiguration()
        config.activityType = activity.hkType
        config.locationType = .outdoor
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            b.delegate = self
            session = s
            builder = b
            routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
            s.startActivity(with: startDate)
            try await b.beginCollection(at: startDate)
        } catch {
            session = nil; builder = nil
        }
    }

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
        WatchStore.shared.publishLive()
    }

    func elapsed(at now: Date = .now) -> Double {
        if let b = builder { return b.elapsedTime(at: now) }
        return max(0, now.timeIntervalSince(startDate) - pausedTotal - (pausedAt.map { now.timeIntervalSince($0) } ?? 0))
    }

    /// 实时状态（发给 iPhone）
    func liveState(now: Date = .now) -> WatchLiveState {
        let o = OutdoorLive(activityName: activity.rawValue, routeID: route?.id, routeName: route?.name, distanceM: distance,
                            ascentM: ascent, descentM: descent, altitude: altitude, speed: speed,
                            fraction: tracker?.fraction, remainingM: tracker?.remaining, isOffRoute: tracker?.isOffRoute ?? false,
                            lastEvent: lastEvent, track: GeoMath.resample(track, maxPoints: 300))
        return WatchLiveState(uid: uid, title: route?.name ?? activity.rawValue, startedAt: startDate, elapsed: elapsed(at: now),
                              sentAt: now, heartRate: heartRate, activeEnergy: activeEnergy, exercises: [], current: 0,
                              currentSet: 0, restEnd: nil, restTotal: 0, isPaused: isPaused, outdoor: o)
    }

    /// 放弃（iPhone 上初始化了紫律）：停止定位、气压计和体能训练会话，不保存到「健康」
    func discard() {
        location.stopUpdatingLocation()
        altimeter.stopRelativeAltitudeUpdates()
        session?.end()
        builder?.discardWorkout()
        routeBuilder?.discard()
        session = nil; builder = nil; routeBuilder = nil
    }

    /// 结束：保存体能训练和路线到「健康」，返回发给 iPhone 的结果
    func finish() async -> WatchOutdoorResult {
        location.stopUpdatingLocation()
        altimeter.stopRelativeAltitudeUpdates()
        let end = Date.now
        var healthID: String?
        if let session, let builder {
            session.end()
            try? await builder.endCollection(at: end)
            if let w = try? await builder.finishWorkout() {
                healthID = w.uuid.uuidString
                _ = try? await routeBuilder?.finishRoute(with: w, metadata: nil)
            }
        }
        return WatchOutdoorResult(uid: uid, activityName: activity.rawValue, routeID: route?.id, routeName: route?.name,
                                  start: startDate, end: end, movingSeconds: movingSeconds, distanceM: distance,
                                  ascentM: ascent, descentM: descent, activeEnergyKcal: activeEnergy,
                                  averageHeartRate: hrCount > 0 ? hrSum / hrCount : nil,
                                  track: GeoMath.resample(track, maxPoints: 4000), healthWorkoutID: healthID)
    }

    // MARK: 数据

    fileprivate func ingest(_ locs: [CLLocation]) {
        if let l = locs.last { lastAccuracy = l.horizontalAccuracy; lastFix = l.timestamp }
        guard !isPaused else { return }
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

    fileprivate func updateStats(_ b: HKLiveWorkoutBuilder) {
        if let hr = b.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute())) {
            heartRate = hr
            hrSum += hr; hrCount += 1
        }
        if let kcal = b.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            activeEnergy = kcal
        }
    }
}

extension WatchOutdoorSession: CLLocationManagerDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.ingest(locations) }
    }
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.updateStats(workoutBuilder) }
    }
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

// MARK: - 界面

/// 选择路线或直接开始
struct WatchOutdoorStartView: View {
    let store: WatchStore

    var body: some View {
        List {
            if !store.routes.isEmpty {
                Section("路线") {
                    ForEach(store.routes) { r in
                        Button { store.startOutdoor(WatchOutdoorActivity.from(raw: r.activityRaw), route: r) } label: {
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
                ForEach(WatchOutdoorActivity.allCases) { a in
                    Button { store.startOutdoor(a, route: nil) } label: { Label(a.rawValue, systemImage: a.symbol) }
                }
            } header: {
                Text("直接记录")
            } footer: {
                if store.routes.isEmpty { Text("在 iPhone 的路线详情里点「发送到手表」，路线会出现在这里。") }
            }
        }
        .navigationTitle("户外")
    }
}

/// 户外进行中：数据 / 地图 / 控制 三页
struct WatchOutdoorView: View {
    let store: WatchStore
    let session: WatchOutdoorSession
    @State private var page = 0
    @State private var mapStyleIndex = 0

    var body: some View {
        TabView(selection: $page) {
            metrics.tag(0)
            map.tag(1)
            controls.tag(2)
        }
        .tabViewStyle(.verticalPage)
    }

    private var metrics: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 3) {
                Text(watchClock(session.elapsed(at: ctx.date))).font(.system(.title2, design: .rounded).monospacedDigit().bold())
                    .foregroundStyle(Color.brand)
                SatelliteSignalView(signal: session.signal(at: ctx.date), showsText: session.signal(at: ctx.date) != .strong)
                if let t = session.tracker {
                    ProgressView(value: t.fraction).tint(t.isOffRoute ? .red : .brand)
                    Text("\(Int(t.fraction * 100))% · 剩 \(String(format: "%.2f", t.remaining / 1000)) km").font(.caption2)
                }
                row("距离", String(format: "%.2f km", session.distance / 1000))
                row(session.activity == .cycling ? "速度" : "配速",
                    session.activity == .cycling ? String(format: "%.1f km/h", session.speed * 3.6) : GeoMath.paceText(metersPerSecond: session.speed))
                row("海拔", session.altitude.map { "\(Int($0)) m" } ?? "--")
                row("爬升", "↑\(Int(session.ascent)) ↓\(Int(session.descent)) m")
                if session.heartRate > 0 { row("心率", "\(Int(session.heartRate))") }
                if let e = session.lastEvent {
                    Text(e).font(.caption2.bold()).foregroundStyle(session.tracker?.isOffRoute == true ? .red : .orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { HeartRateBadge(bpm: session.heartRate) }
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

    private var map: some View {
        Map(initialPosition: .userLocation(followsHeading: true, fallback: .automatic)) {
            if let r = session.route, r.points.count >= 2 {
                MapPolyline(coordinates: r.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(.orange, style: StrokeStyle(lineWidth: 3, dash: [5, 4]))
            }
            if session.track.count >= 2 {
                MapPolyline(coordinates: session.track.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(Color.brand, lineWidth: 4)
            }
            UserAnnotation()
        }
        .mapStyle(mapStyle)
        .overlay(alignment: .topLeading) {
            Button { mapStyleIndex = (mapStyleIndex + 1) % 3 } label: { Image(systemName: "square.3.layers.3d") }
                .buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.mini)
        }
        .overlay(alignment: .topTrailing) {
            HeartRateBadge(bpm: session.heartRate).padding(4).background(.black.opacity(0.5), in: Capsule())
        }
        .overlay(alignment: .bottomLeading) {
            TimelineView(.periodic(from: .now, by: 2)) { ctx in
                SatelliteSignalView(signal: session.signal(at: ctx.date)).padding(4).background(.black.opacity(0.5), in: Capsule())
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Button { session.togglePause() } label: {
                Label(session.isPaused ? "继续" : "暂停", systemImage: session.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
            }
            .tint(.yellow)
            Button { Task { await store.finishOutdoor() } } label: {
                Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .tint(.red)
        }
        .buttonStyle(.borderedProminent)
    }
}

struct WatchOutdoorSummaryView: View {
    let result: WatchOutdoorResult
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Label(result.routeName ?? result.activityName, systemImage: "checkmark.circle.fill").foregroundStyle(Color.brand).font(.headline)
                Text(String(format: "%.2f km", result.distanceM / 1000)).font(.title2.bold())
                Text("用时 \(watchClock(result.end.timeIntervalSince(result.start)))")
                Text("爬升 \(Int(result.ascentM)) m · 下降 \(Int(result.descentM)) m")
                if result.activeEnergyKcal > 0 { Text("活动能量 \(Int(result.activeEnergyKcal)) 千卡") }
                if let hr = result.averageHeartRate { Text("平均心率 \(Int(hr))") }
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
