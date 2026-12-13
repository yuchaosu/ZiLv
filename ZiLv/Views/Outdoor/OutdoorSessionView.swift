import SwiftUI
import SwiftData

/// 户外实时记录：地图、进度、海拔、天气，结束后保存
struct OutdoorSessionView: View {
    let route: OutdoorRoute?
    let activity: String
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var recorder = OutdoorRecorder()
    @State private var follow = true
    @State private var confirmEnd = false
    @State private var weather: OutdoorWeather?
    @State private var saved: WorkoutRecord?
    @State private var showProfile = false
    /// 这次户外记录的标识（同步到手表用）
    @State private var liveUID = UUID().uuidString

    private var planned: (points: [GeoPoint], turnaround: Int?) { route?.expanded ?? ([], nil) }

    // 训练 / 记录进行中：不弹「第一次用这里？」的引导提示
    var body: some View { mainBody.tourBusy("outdoorSession") }

    private var mainBody: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OutdoorMapPanel(planned: planned.points, track: recorder.track,
                                markers: route.map { routeMarkers($0.path, mode: $0.mode, turnaround: $0.path.last) } ?? [],
                                followsUser: follow, fitKey: route?.uid ?? "free")
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 8) {
                            Button { follow.toggle() } label: {
                                Image(systemName: follow ? "location.fill" : "location").font(.title3).padding(10)
                                    .background(.regularMaterial, in: Circle())
                            }
                            TimelineView(.periodic(from: .now, by: 2)) { ctx in
                                SatelliteSignalView(signal: recorder.signal(at: ctx.date), showsText: recorder.state == .idle)
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(.regularMaterial, in: Capsule())
                            }
                        }
                        .padding(10)
                    }
                    .overlay(alignment: .bottom) { banners }
                panel
            }
            .navigationTitle(route?.name ?? activity)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if recorder.state == .idle { Button("关闭") { dismiss() } }
                }
            }
            .confirmationDialog("结束这次\(activity)？", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("结束并保存") { finish() }
                Button("放弃记录", role: .destructive) {
                    WatchSync.shared.sendPhoneLiveEnded(uid: liveUID)
                    LiveActivityManager.end(id: liveUID)
                    SafetyCheckIn.cancelOverdue()
                    recorder.finish(); dismiss()
                }
            }
            .sheet(item: $saved) { r in
                NavigationStack { OutdoorTrackView(record: r, profile: profile) }
                    .onDisappear { dismiss() }
            }
            .task {
                if let route { recorder.setRoute(planned.points, turnaround: planned.turnaround, name: route.name) }
                recorder.warmUp()
                PhoneSessionBridge.shared.outdoorHandler = { c in
                    switch c {
                    case .togglePause: recorder.togglePause(); publishToWatch()
                    case .finish: if recorder.state == .running || recorder.state == .paused { finish() }
                    default: break
                    }
                }
                #if DEBUG
                // 截图 / 界面测试：`-outdoorAutoStart YES` 打开即开始记录
                if UserDefaults.standard.bool(forKey: "outdoorAutoStart") { recorder.start(); showProfile = true }
                #endif
                if let p = route?.path.first {
                    weather = try? await WeatherService.fetch(lat: p.lat, lon: p.lon)
                }
            }
            .onDisappear {
                PhoneSessionBridge.shared.outdoorHandler = nil
                if recorder.state == .running || recorder.state == .paused { WatchSync.shared.sendPhoneLiveEnded(uid: liveUID) }
            }
            .task(id: recorder.state == .running || recorder.state == .paused) {
                // 记录中每 3 秒同步到手表（手表 App 开着时自动进入户外模式）
                while recorder.state == .running || recorder.state == .paused, !Task.isCancelled {
                    publishToWatch()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .onChange(of: recorder.track.count) { _, n in
                // 自由记录：拿到第一个位置后查天气
                if weather == nil, n == 1, let p = recorder.track.first {
                    Task { weather = try? await WeatherService.fetch(lat: p.lat, lon: p.lon) }
                }
            }
        }
    }

    @ViewBuilder private var banners: some View {
        VStack(spacing: 6) {
            if recorder.authorizationDenied {
                banner("没有定位权限：请在系统设置中允许「紫律」使用位置", .red)
            }
            if recorder.tracker?.isOffRoute == true {
                banner("已偏离路线，请回到橙色虚线", .red)
            } else if let e = recorder.lastEvent {
                banner(e, .brand)
            }
            if let w = weather, let warn = w.warnings().first { banner(warn, .orange) }
        }
        .padding(8)
    }

    private func banner(_ text: String, _ color: Color) -> some View {
        Text(text).font(.subheadline.bold()).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(color.opacity(0.9), in: Capsule())
    }

    private var panel: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 10) {
                if let t = recorder.tracker {
                    VStack(spacing: 4) {
                        ProgressView(value: t.fraction).tint(.brand)
                        HStack {
                            Text("已完成 \(Int(t.fraction * 100))%")
                            Spacer()
                            Text("剩余 \(GeoMath.distanceText(t.remaining))")
                            if let eta = recorder.eta { Text("· 约 \(eta.formatted(date: .omitted, time: .shortened)) 到达") }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        metric("用时", clock(recorder.elapsed(at: ctx.date)))
                        metric("距离", String(format: "%.2f", recorder.distance / 1000), unit: "公里")
                        metric(activity.contains("骑行") ? "速度" : "配速",
                               activity.contains("骑行") ? String(format: "%.1f", recorder.speed * 3.6) : GeoMath.paceText(metersPerSecond: recorder.speed),
                               unit: activity.contains("骑行") ? "公里/时" : "/公里")
                    }
                    GridRow {
                        metric("海拔", recorder.altitude.map { "\(Int($0))" } ?? "--", unit: "米")
                        metric("爬升", "\(Int(recorder.ascent))", unit: "米")
                        metric("下降", "\(Int(recorder.descent))", unit: "米")
                    }
                }
                if let route, showProfile {
                    ElevationProfileView(points: route.expanded.points, progress: recorder.tracker.map { $0.total * $0.fraction }, height: 130)
                }
                HStack(spacing: 12) {
                    if route != nil {
                        Button { withAnimation { showProfile.toggle() } } label: {
                            Image(systemName: "chart.xyaxis.line").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                    switch recorder.state {
                    case .idle:
                        Button { startRecording() } label: { Label("开始", systemImage: "play.fill").frame(maxWidth: .infinity).frame(height: 44) }
                            .buttonStyle(.borderedProminent).tint(.brand)
                    case .running, .paused:
                        Button { recorder.togglePause() } label: {
                            Label(recorder.state == .paused ? "继续" : "暂停", systemImage: recorder.state == .paused ? "play.fill" : "pause.fill")
                                .frame(maxWidth: .infinity).frame(height: 44)
                        }
                        .buttonStyle(.bordered)
                        Button { confirmEnd = true } label: { Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity).frame(height: 44) }
                            .buttonStyle(.borderedProminent).tint(.red)
                    case .finished:
                        EmptyView()
                    }
                }
            }
            .padding()
            .background(.bar)
        }
    }

    /// 开始记录；按路线时，预计结束 30 分钟后还没结束会提醒自己
    private func startRecording() {
        recorder.start()
        if let r = route {
            let t = r.totals
            let h = GeoMath.estimatedHours(distanceM: t.distance, ascentM: t.ascent, descentM: t.descent,
                                           speedKmh: OutdoorActivities.speedKmh(activity))
            SafetyCheckIn.scheduleOverdue(eta: .now.addingTimeInterval(h * 3600), routeName: r.name)
        }
    }

    private func metric(_ title: String, _ value: String, unit: String = "") -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title3.monospacedDigit().bold())
                if !unit.isEmpty { Text(unit).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func clock(_ s: Double) -> String {
        let t = Int(s)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%02d:%02d", t / 60, t % 60)
    }

    private func publishToWatch() {
        guard recorder.state == .running || recorder.state == .paused else { return }
        // 锁屏 / 灵动岛
        let frac = recorder.tracker?.fraction
        LiveActivityManager.update(id: liveUID, title: route?.name ?? activity, state: .init(
            kind: "outdoor",
            line1: activity + (frac.map { " · 已完成 \(Int($0 * 100))%" } ?? ""),
            line2: String(format: "%.2f km · ↑%d m", recorder.distance / 1000, Int(recorder.ascent))
                + (recorder.tracker.map { " · 剩 " + GeoMath.distanceText($0.remaining) } ?? ""),
            restEnd: nil, startedAt: recorder.startDate ?? .now, progress: frac ?? 0))
        let o = OutdoorLive(activityName: activity, routeID: route?.uid, routeName: route?.name, distanceM: recorder.distance,
                            ascentM: recorder.ascent, descentM: recorder.descent, altitude: recorder.altitude, speed: recorder.speed,
                            fraction: recorder.tracker?.fraction, remainingM: recorder.tracker?.remaining,
                            isOffRoute: recorder.tracker?.isOffRoute ?? false, lastEvent: recorder.lastEvent,
                            track: GeoMath.resample(recorder.track, maxPoints: 300))
        let now = Date.now
        WatchSync.shared.sendPhoneLive(WatchLiveState(uid: liveUID, title: route?.name ?? activity, startedAt: recorder.startDate ?? now,
                                                      elapsed: recorder.elapsed(at: now), sentAt: now, heartRate: 0, activeEnergy: 0,
                                                      exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 0,
                                                      isPaused: recorder.state == .paused, outdoor: o, origin: .phone))
    }

    private func finish() {
        let start = recorder.startDate ?? .now
        WatchSync.shared.sendPhoneLiveEnded(uid: liveUID)
        LiveActivityManager.end(id: liveUID)
        SafetyCheckIn.cancelOverdue()
        recorder.finish()
        let minutes = max(1, recorder.elapsed() / 60)
        let r = OutdoorSave.record(activity: activity, start: start, minutes: minutes, distanceM: recorder.distance,
                                   ascent: recorder.ascent, descent: recorder.descent, track: recorder.track,
                                   routeName: route?.name, profile: profile)
        context.insert(r)
        route?.lastUsedAt = .now
        try? context.save()
        if health.autoSync {
            let track = recorder.track
            Task {
                if let id = try? await health.saveOutdoorWorkout(type: OutdoorActivities.healthType(activity), start: start,
                                                                 end: start.addingTimeInterval(minutes * 60), calories: r.calories,
                                                                 distanceKm: r.distanceKm, track: track) {
                    r.healthWorkoutID = id.uuidString
                }
            }
        }
        saved = r
    }
}

/// 户外记录 → 运动记录（消耗 = 平地步行部分 + 爬升做功）
enum OutdoorSave {
    static func calories(activity: String, minutes: Double, ascent: Double, profile: UserProfile) -> (met: Double, kcal: Double) {
        let met = ExerciseLibrary.named(activity)?.met ?? 6
        // MET 本身已包含一般起伏；按 75% 计平地部分，再加上实际爬升做功
        let base = CalorieCalculator.exerciseCalories(met: max(3, met * 0.75), minutes: minutes, body: profile.body)
        return (met, base + GeoMath.climbKcal(ascentM: ascent, weightKg: profile.weightKg))
    }

    static func record(activity: String, start: Date, minutes: Double, distanceM: Double, ascent: Double, descent: Double,
                       track: [GeoPoint], routeName: String?, profile: UserProfile) -> WorkoutRecord {
        let c = calories(activity: activity, minutes: minutes, ascent: ascent, profile: profile)
        let r = WorkoutRecord(date: start, exerciseName: activity, category: .cardio, durationMinutes: minutes,
                              met: c.met, calories: c.kcal, distanceKm: distanceM / 1000,
                              note: routeName.map { "路线：\($0)" } ?? "")
        r.track = track
        r.ascentM = ascent
        r.descentM = descent
        r.routeName = routeName
        return r
    }
}

// MARK: - 轨迹详情

struct OutdoorTrackView: View {
    let record: WorkoutRecord
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var savedAsRoute = false

    var body: some View {
        let track = record.track
        List {
            Section {
                OutdoorMapPanel(track: track, markers: routeMarkers(track, mode: .oneWay), fitKey: "track")
                    .frame(height: 300).listRowInsets(EdgeInsets())
            }
            Section {
                LabeledContent("运动", value: record.exerciseName)
                if let n = record.routeName { LabeledContent("路线", value: n) }
                LabeledContent("距离", value: String(format: "%.2f 公里", record.distanceKm))
                LabeledContent("用时", value: hoursText(record.durationMinutes / 60))
                LabeledContent("累计爬升 / 下降", value: "\(Int(record.ascentM)) / \(Int(record.descentM)) 米")
                LabeledContent("消耗", value: "\(Int(record.calories)) 千卡")
                if record.distanceKm > 0 {
                    LabeledContent("平均配速", value: GeoMath.paceText(metersPerSecond: record.distanceKm * 1000 / (record.durationMinutes * 60)) + " /公里")
                }
            }
            Section("海拔") { ElevationProfileView(points: track) }
            Section {
                ShareLink(item: GPXFile(name: record.routeName ?? record.exerciseName, points: track),
                          preview: SharePreview("轨迹.gpx")) { Label("导出 GPX", systemImage: "square.and.arrow.up") }
                Button {
                    let r = OutdoorRoute(name: (record.routeName ?? record.exerciseName) + " · " + record.date.formatted(date: .abbreviated, time: .omitted),
                                         path: GeoMath.resample(track, maxPoints: 3000),
                                         mode: GeoMath.looksLikeLoop(track) ? .loop : .oneWay, source: .recorded,
                                         activityName: record.exerciseName)
                    context.insert(r)
                    savedAsRoute = true
                } label: { Label(savedAsRoute ? "已另存为路线" : "另存为路线", systemImage: "bookmark") }
                .disabled(savedAsRoute || track.count < 2)
            }
        }
        .navigationTitle(record.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
    }
}
