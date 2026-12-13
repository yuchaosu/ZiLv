import Foundation
import CoreLocation
import CoreMotion
import UIKit
import UserNotifications
import Observation

/// 户外实时记录：GPS 轨迹、气压计海拔、按计划路线导航（进度、偏离、折返提醒）
@MainActor
@Observable
final class OutdoorRecorder: NSObject {
    enum State { case idle, running, paused, finished }

    private(set) var state: State = .idle
    private(set) var track: [GeoPoint] = []
    private(set) var distance: Double = 0
    private(set) var ascent: Double = 0
    private(set) var descent: Double = 0
    private(set) var altitude: Double?
    private(set) var speed: Double = 0
    private(set) var startDate: Date?
    private(set) var movingSeconds: Double = 0
    private(set) var tracker: RouteTracker?
    private(set) var lastEvent: String?
    private(set) var authorizationDenied = false
    /// 最近一次定位的精度和时间（用于信号图标）
    private(set) var lastAccuracy: Double?
    private(set) var lastFix: Date?
    func signal(at now: Date = .now) -> SatelliteSignal { .from(accuracy: lastAccuracy, lastFix: lastFix, now: now) }
    var routeName: String?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var eleSamples: [Double] = []
    @ObservationIgnored private var baroBase: Double?
    @ObservationIgnored private var gpsBase: Double?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var pausedTotal: Double = 0
    @ObservationIgnored private let haptic = UINotificationFeedbackGenerator()

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
    }

    /// 打开记录页就开始定位（显示信号强弱、搜星），开始记录后才计入轨迹
    func warmUp() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    /// 计划路线（已展开）
    func setRoute(_ points: [GeoPoint], turnaround: Int?, name: String?) {
        tracker = points.count >= 2 ? RouteTracker(points: points, turnaroundIndex: turnaround) : nil
        routeName = name
    }

    func start() {
        guard state == .idle else { return }
        state = .running
        startDate = .now
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: authorizationDenied = true
        default: break
        }
        if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes").flatMap({ $0 as? [String] })?.contains("location") == true {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data else { return }
                MainActor.assumeIsolated { self.handleBarometer(data.relativeAltitude.doubleValue) }
            }
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "screenshotMode") { return }
        #endif
        // 锁屏时的偏离 / 折返提醒需要通知权限
        if tracker != nil {
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        }
    }

    func togglePause() {
        switch state {
        case .running:
            state = .paused
            pausedAt = .now
        case .paused:
            if let p = pausedAt { pausedTotal += Date.now.timeIntervalSince(p) }
            pausedAt = nil
            state = .running
        default: break
        }
    }

    func finish() {
        guard state == .running || state == .paused else { return }
        if let p = pausedAt { pausedTotal += Date.now.timeIntervalSince(p); pausedAt = nil }
        state = .finished
        manager.stopUpdatingLocation()
        altimeter.stopRelativeAltitudeUpdates()
        manager.allowsBackgroundLocationUpdates = false
    }

    /// 总用时（不含暂停）
    func elapsed(at now: Date = .now) -> Double {
        guard let startDate else { return 0 }
        let pausing = pausedAt.map { now.timeIntervalSince($0) } ?? 0
        return max(0, now.timeIntervalSince(startDate) - pausedTotal - pausing)
    }

    var averageSpeed: Double { movingSeconds > 0 ? distance / movingSeconds : 0 }

    /// 按目前平均速度估计到达时间
    var eta: Date? {
        guard let t = tracker, averageSpeed > 0.3, t.remaining > 0 else { return nil }
        return Date.now.addingTimeInterval(t.remaining / averageSpeed)
    }

    // MARK: 数据处理（单元测试可直接调用）

    func ingest(_ p: GeoPoint, accuracy: Double = 5) {
        lastAccuracy = accuracy
        lastFix = p.time ?? .now
        guard state == .running, accuracy >= 0, accuracy <= 30 else { return }
        if gpsBase == nil, let e = p.ele { gpsBase = e }
        if let last = track.last {
            let d = GeoMath.distance(last, p)
            guard d >= 3 else { return }   // 原地抖动
            let dt = max(0.5, (p.time ?? .now).timeIntervalSince(last.time ?? .now))
            distance += d
            speed = d / dt
            if speed > 0.4 && speed < 25 { movingSeconds += dt }
        }
        var point = p
        if baroBase != nil, let a = altitude { point.ele = a }   // 有气压计时用气压计海拔
        if var t = tracker {
            let events = t.update(point)
            tracker = t
            // 没有 GPS 海拔也没有气压计时，按路线上当前位置的海拔估计（未偏离路线时）
            if point.ele == nil, !t.isOffRoute, let e = t.currentElevation { point.ele = e }
            for e in events { notify(e) }
        }
        track.append(point)
        if baroBase == nil, let e = point.ele { recordElevation(e) }
    }

    private func handleBarometer(_ relative: Double) {
        if baroBase == nil { baroBase = (gpsBase ?? track.last?.ele ?? 0) }
        let a = (baroBase ?? 0) + relative
        altitude = a
        recordElevation(a)
    }

    private func recordElevation(_ e: Double) {
        if baroBase == nil { altitude = e }
        eleSamples.append(e)
        let c = GeoMath.elevationChange(eleSamples)
        ascent = c.up
        descent = c.down
    }

    private func notify(_ e: RouteTracker.Event) {
        let text: String
        switch e {
        case .offRoute(let d):
            text = "已偏离路线约 \(Int(d)) 米"
            haptic.notificationOccurred(.warning)
        case .backOnRoute:
            text = "已回到路线"
            haptic.notificationOccurred(.success)
        case .turnaround:
            text = "到达折返点，开始返程"
            haptic.notificationOccurred(.success)
        case .finished:
            text = "已到达终点"
            haptic.notificationOccurred(.success)
        }
        lastEvent = text
        // 锁屏或在其他 App 时用通知提醒
        if UIApplication.shared.applicationState != .active, NotifyPrefs.isOn(NotifyPrefs.outdoorEventsKey) {
            let c = UNMutableNotificationContent()
            c.title = routeName ?? "户外"
            c.body = text
            c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "outdoor-\(UUID())", content: c, trigger: nil))
        }
    }
}

extension OutdoorRecorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let pts = locations.map { (GeoPoint($0), $0.horizontalAccuracy) }
        Task { @MainActor in for (p, acc) in pts { self.ingest(p, accuracy: acc) } }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in self.authorizationDenied = (s == .denied || s == .restricted) }
    }
}
