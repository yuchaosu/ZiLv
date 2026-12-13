import SwiftUI
import SwiftData
import HealthKit
import UniformTypeIdentifiers

/// 能开启户外模式的运动
enum OutdoorActivities {
    static let names = ["徒步登山", "快走", "散步", "跑步", "慢跑", "登山跑", "骑行（户外）"]
    static func supports(_ name: String) -> Bool { names.contains(name) }
    /// 预计用时的平地速度（公里/时）
    static func speedKmh(_ name: String) -> Double {
        switch name {
        case "跑步", "登山跑": return 9
        case "慢跑": return 7.5
        case "骑行（户外）": return 18
        case "快走": return 5.5
        case "散步": return 4
        default: return 4.5
        }
    }
    static func healthType(_ name: String) -> HKWorkoutActivityType { ExerciseLibrary.named(name)?.healthType ?? .hiking }
}

extension UTType {
    static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
    static let kml = UTType(importedAs: "com.google.earth.kml", conformingTo: .xml)
    static let kmz = UTType(importedAs: "com.google.earth.kmz", conformingTo: .zip)
    static let tcx = UTType(importedAs: "com.garmin.tcx", conformingTo: .xml)
    static let geojson = UTType(importedAs: "org.geojson.geojson", conformingTo: .json)
    static let routeFiles: [UTType] = [.gpx, .kml, .kmz, .tcx, .geojson, .json, .xml, .zip, .data]
}

/// 把导入的文件存成路线（补海拔、判断环线），返回保存的路线
@MainActor
enum RouteSaver {
    static func save(_ imported: [ImportedRoute], source: OutdoorRoute.Source, activity: String = "徒步登山",
                     healthWorkoutID: String? = nil, context: ModelContext) async -> [OutdoorRoute] {
        var saved: [OutdoorRoute] = []
        for r in imported {
            let path = (try? await ElevationService.fill(r.points)) ?? r.points
            let mode: RouteMode = GeoMath.looksLikeLoop(path) ? .loop : .oneWay
            let route = OutdoorRoute(name: r.name, path: path, mode: mode, source: source,
                                     waypoints: r.waypoints.map(\.point), activityName: activity)
            route.healthWorkoutID = healthWorkoutID
            context.insert(route)
            saved.append(route)
        }
        try? context.save()
        return saved
    }
}

// MARK: - 户外首页

struct OutdoorHomeView: View {
    @Bindable var profile: UserProfile
    var activity: String = "徒步登山"
    @Environment(\.modelContext) private var context
    @Query(sort: \OutdoorRoute.createdAt, order: .reverse) private var routes: [OutdoorRoute]
    @State private var importing = false
    @State private var importMessage: String?
    @State private var planning = false
    @State private var freeSession = false
    @State private var healthImport = false
    @State private var busy = false
    @State private var pendingImport: [ImportedRoute] = []

    var body: some View {
        List {
            Section {
                Button { planning = true } label: { Label("规划路线", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    .tourAnchor("outdoor.plan")
                Button { importing = true } label: { Label("导入路线文件（GPX / KML / KMZ / TCX / GeoJSON）", systemImage: "square.and.arrow.down") }
                    .tourAnchor("outdoor.import")
                Button { healthImport = true } label: { Label("从「健康」导入以前的户外轨迹", systemImage: "heart.text.square") }
                Button { freeSession = true } label: { Label("直接开始记录（不按路线）", systemImage: "record.circle") }
                if busy { HStack { ProgressView(); Text("正在读取路线文件…").foregroundStyle(.secondary) } }
                if let importMessage { Text(importMessage).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("AllTrails、Strava、两步路、六只脚、Garmin 等都能导出 GPX；在这些 App 里分享 GPX 文件时选择「紫律」也能直接导入。")
            }
            Section("我的路线（\(routes.count)）") {
                if routes.isEmpty {
                    Text("还没有路线。可以规划、导入，或记录一次后另存为路线。").foregroundStyle(.secondary)
                }
                ForEach(routes) { r in
                    NavigationLink { RouteDetailView(route: r, profile: profile) } label: { RouteRow(route: r) }
                }
                .onDelete { idx in
                    for i in idx {
                        MapTileStore.shared.delete(packIDs: [routes[i].uid])
                        context.delete(routes[i])
                    }
                }
            }
        }
        .navigationTitle("户外")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: UTType.routeFiles, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await importFiles(urls) }
        }
        .sheet(isPresented: $planning) { NavigationStack { RoutePlannerView(activity: activity) } }
        .sheet(isPresented: Binding(get: { !pendingImport.isEmpty }, set: { if !$0 { pendingImport = [] } })) {
            NavigationStack {
                RouteImportPreviewView(imported: pendingImport) { saved in
                    importMessage = "已保存 \(saved.count) 条路线。"
                    pendingImport = []
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { pendingImport = [] }.tourAnchor("outdoor.importCancel") } }
            }
        }
        .sheet(isPresented: $healthImport) { NavigationStack { HealthRouteImportView() } }
        .fullScreenCover(isPresented: $freeSession) {
            OutdoorSessionView(route: nil, activity: activity, profile: profile)
        }
        .tourScreen("outdoorHome")
        .onTourRequest("outdoor.openImportDemo") { pendingImport = [TourDemo.importedRoute] }
        .outdoorTourDemo(profile: profile)
    }

    private func importFiles(_ urls: [URL]) async {
        busy = true
        defer { busy = false }
        var parsedAll: [ImportedRoute] = []
        var errors: [String] = []
        for u in urls {
            do {
                parsedAll += try RouteImporter.load(url: u)
            } catch {
                errors.append("\(u.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        // 同一个文件 / 同一条轨迹导入过：直接跳过
        let fresh = RouteDedupe.filterNew(parsedAll, existing: routes.map(\.path))
        if fresh.skipped > 0 {
            errors.append(fresh.kept.isEmpty && fresh.skipped == 1 ? "已存在相同路线，已跳过。" : "已存在相同路线，跳过 \(fresh.skipped) 条。")
        }
        importMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        // 先预览：确认名称、运动类型和走法后再保存
        pendingImport = fresh.kept
    }
}

struct RouteRow: View {
    let route: OutdoorRoute
    var body: some View {
        let t = route.totals
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(route.name).font(.headline).lineLimit(1)
                Spacer()
                Label(route.mode.title, systemImage: route.mode.symbol).font(.caption).foregroundStyle(Color.brand)
            }
            Text("\(GeoMath.distanceText(t.distance)) · 爬升 \(Int(t.ascent)) 米 · 约 \(hoursText(GeoMath.estimatedHours(distanceM: t.distance, ascentM: t.ascent, descentM: t.descent, speedKmh: OutdoorActivities.speedKmh(route.activityName))))")
                .font(.caption).foregroundStyle(.secondary)
            Text("\(route.source.title) · \(route.activityName)").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

func hoursText(_ h: Double) -> String {
    let m = Int((h * 60).rounded())
    return m >= 60 ? "\(m / 60) 小时 \(m % 60) 分" : "\(m) 分钟"
}

// MARK: - 规划路线

struct RoutePlannerView: View {
    var activity: String = "徒步登山"
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var waypoints: [GeoPoint] = []
    @State private var path: [GeoPoint] = []
    @State private var followTrails = true
    @State private var mode: RouteMode = .outAndBack
    @State private var name = ""
    @State private var computing = false
    @State private var elevationReady = false
    @State private var fitKey = "start"
    @State private var task: Task<Void, Never>?
    @State private var addingWaypoint = false
    /// 用搜索 / 坐标加的点可能在当前视野外：路线算好后把地图缩放到整条路线
    @State private var refitAfterRebuild = false
    /// 路线名称是按搜索到的地标自动起的（用户没改过），新加地标时可以跟着更新
    @State private var autoName: String?

    var body: some View {
        let expanded = GeoMath.expand(path, mode: mode)
        VStack(spacing: 0) {
            OutdoorMapPanel(planned: expanded.points,
                            markers: routeMarkers(path, mode: mode) + waypoints.enumerated().map {
                                OutdoorMarker(id: "w\($0.offset)", kind: .waypoint, point: $0.element, title: "\($0.offset + 1)")
                            },
                            fitKey: fitKey,
                            onTap: { p in waypoints.append(p); rebuild() })
                .overlay(alignment: .top) {
                    if waypoints.isEmpty {
                        Text("在地图上依次点选途经点，或搜索地标、输入坐标").font(.footnote).padding(8)
                            .background(.regularMaterial, in: Capsule()).padding(.top, 10)
                    }
                }
            Form {
                Section {
                    Picker("走法", selection: $mode) {
                        ForEach(RouteMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("沿步道 / 道路连线", isOn: $followTrails).onChange(of: followTrails) { rebuild() }
                    Button { addingWaypoint = true } label: {
                        Label("搜索地标 / 输入 GPS 坐标", systemImage: "mappin.and.ellipse")
                    }
                    HStack {
                        Button("撤销上一个点") { if !waypoints.isEmpty { waypoints.removeLast(); rebuild() } }
                            .disabled(waypoints.isEmpty)
                        Spacer()
                        Button("清空", role: .destructive) {
                            task?.cancel(); computing = false; refitAfterRebuild = false
                            waypoints = []; path = []; elevationReady = false
                            if name == autoName { name = ""; autoName = nil }
                        }
                            .disabled(waypoints.isEmpty)
                    }
                    .buttonStyle(.borderless)
                }
                if path.count >= 2 {
                    Section {
                        let d = GeoMath.length(expanded.points)
                        let c = GeoMath.elevationChange(expanded.points.compactMap(\.ele))
                        LabeledContent("距离", value: GeoMath.distanceText(d))
                        LabeledContent("累计爬升 / 下降", value: elevationReady ? "\(Int(c.up)) / \(Int(c.down)) 米" : (computing ? "计算中…" : "—"))
                        LabeledContent("预计用时", value: hoursText(GeoMath.estimatedHours(distanceM: d, ascentM: c.up, descentM: c.down,
                                                                                            speedKmh: OutdoorActivities.speedKmh(activity))))
                        if elevationReady { ElevationProfileView(points: expanded.points, height: 150) }
                        TextField("路线名称", text: $name)
                    }
                }
            }
            .frame(height: 360)
        }
        .navigationTitle("规划路线")
        .navigationBarTitleDisplayMode(.inline)
        // 已经点了途经点：不允许下滑关闭（地图上拖动时容易误触），要点「取消」或「保存」
        .interactiveDismissDisabled(!waypoints.isEmpty)
        .sheet(isPresented: $addingWaypoint) {
            WaypointAddView(near: waypoints.last) { p, placeName in
                waypoints.append(p)
                if let placeName, waypoints.count >= 2, name.isEmpty || name == autoName {
                    name = "到" + placeName
                    autoName = name
                }
                if waypoints.count >= 2 { refitAfterRebuild = true } else { fitKey = UUID().uuidString }
                rebuild()
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }.disabled(path.count < 2 || computing)
            }
        }
    }

    private func rebuild() {
        task?.cancel()
        elevationReady = false
        guard waypoints.count >= 2 else { path = waypoints; computing = false; refitAfterRebuild = false; return }
        let wps = waypoints, trails = followTrails
        computing = true
        task = Task {
            var p = trails ? await RouteDirections.walkingPath(through: wps) : wps
            if Task.isCancelled { return }
            path = p
            if refitAfterRebuild { refitAfterRebuild = false; fitKey = UUID().uuidString }
            if let filled = try? await ElevationService.fill(p), !Task.isCancelled {
                p = filled
                path = p
                elevationReady = true
            }
            computing = false
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let r = OutdoorRoute(name: n.isEmpty ? "我的路线 \(Date.now.formatted(date: .abbreviated, time: .omitted))" : n,
                             path: path, mode: mode, source: .planned, waypoints: waypoints, activityName: activity)
        context.insert(r)
        try? context.save()
        dismiss()
    }
}

// MARK: - 路线详情

struct RouteDetailView: View {
    @Bindable var route: OutdoorRoute
    @Bindable var profile: UserProfile
    @Query(filter: #Predicate<WorkoutRecord> { $0.trackData != nil }) private var outdoorRecords: [WorkoutRecord]

    /// 按自己同类运动的历史记录拟合的配速
    private var personalFit: PaceProfile.Fit? {
        PaceProfile.fit(outdoorRecords.filter { $0.exerciseName == route.activityName }
            .map { ($0.distanceKm, $0.ascentM, $0.durationMinutes / 60) })
    }
    @Environment(\.modelContext) private var context
    @State private var weather: OutdoorWeather?
    @State private var weatherError: String?
    @State private var downloading = false
    @State private var downloadProgress: (Int, Int) = (0, 0)
    @State private var downloadError: String?
    @State private var pack: MapTileStore.Pack?
    @State private var starting = false
    @State private var sentToWatch = false

    var body: some View {
        let e = route.expanded
        let t = route.totals
        ScrollViewReader { proxy in
        List {
            Section {
                OutdoorMapPanel(planned: e.points, markers: routeMarkers(route.path, mode: route.mode, turnaround: route.path.last),
                                fitKey: route.uid + route.modeRaw)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                    .tourAnchor("route.map")
            }
            Section {
                Picker("走法", selection: Binding(get: { route.mode }, set: { route.mode = $0 })) {
                    ForEach(RouteMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .tourAnchor("route.mode")
                Picker("运动", selection: $route.activityName) {
                    ForEach(OutdoorActivities.names, id: \.self) { Text($0).tag($0) }
                }
                .tourAnchor("route.activity")
                LabeledContent("距离", value: GeoMath.distanceText(t.distance))
                    .tourAnchor("route.distance")
                LabeledContent("累计爬升 / 下降", value: "\(Int(t.ascent)) / \(Int(t.descent)) 米")
                if let lo = e.points.compactMap(\.ele).min(), let hi = e.points.compactMap(\.ele).max() {
                    LabeledContent("海拔", value: "\(Int(lo)) – \(Int(hi)) 米")
                }
                if let fit = personalFit {
                    LabeledContent("预计用时（按你的 \(fit.samples) 次记录）", value: hoursText(PaceProfile.hours(fit, distanceM: t.distance, ascentM: t.ascent)))
                    Text(String(format: "你的平路速度约 %.1f 公里/时，每小时爬升约 %d 米", fit.flatKmh, Int(fit.climbMph)))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    LabeledContent("预计用时", value: hoursText(GeoMath.estimatedHours(distanceM: t.distance, ascentM: t.ascent, descentM: t.descent,
                                                                                      speedKmh: OutdoorActivities.speedKmh(route.activityName))))
                }
            }
            Section("海拔剖面") { ElevationProfileView(points: e.points).tourAnchor("route.elevation").id("route.elevation") }
            Section("天气") { weatherSection.tourAnchor("route.weather").id("route.weather") }
            Section {
                if let pack {
                    LabeledContent("离线地图", value: "已下载 · \(pack.tiles.count) 块 · \(pack.bytes.byteText)")
                } else if downloading {
                    ProgressView(value: Double(downloadProgress.0), total: Double(max(downloadProgress.1, 1))) {
                        Text("下载中 \(downloadProgress.0) / \(downloadProgress.1)")
                    }
                }
                Button(pack == nil ? "下载沿线离线地图（地形图）" : "重新下载离线地图") { Task { await download() } }
                    .disabled(downloading)
                    .tourAnchor("route.download")
                    .id("route.download")
                if let downloadError { Text(downloadError).font(.footnote).foregroundStyle(.red) }
            } footer: {
                Text("约 \(MapTileStore.tiles(along: e.points).count) 块图块。没信号时也能看地形图；可在「我的 → 设置 → 存储管理」里删除。")
            }
            Section {
                Button { guard !TutorialCenter.isActive else { return }; WatchSync.shared.sendRoute(route.watchPayload(activityRaw: OutdoorActivities.healthType(route.activityName).rawValue)); sentToWatch = true } label: {
                    Label(sentToWatch ? "已发送到手表" : "发送到手表", systemImage: "applewatch")
                }
                ShareLink(item: SafetyCheckIn.message(routeName: route.name, activity: route.activityName, start: .now,
                                                      eta: .now.addingTimeInterval(expectedHours * 3600), startPoint: route.path.first)) {
                    Label("出发报备（发给家人朋友）", systemImage: "person.badge.shield.checkmark")
                }
                ShareLink(item: GPXFile(name: route.name, points: route.path), preview: SharePreview("\(route.name).gpx")) {
                    Label("导出 GPX", systemImage: "square.and.arrow.up")
                }
                TextField("路线名称", text: $route.name)
            }
        }
        .onTourRequest("route.scroll.elevation") { withAnimation { proxy.scrollTo("route.elevation", anchor: .center) } }
        .onTourRequest("route.scroll.weather") { withAnimation { proxy.scrollTo("route.weather", anchor: .center) } }
        .onTourRequest("route.scroll.download") { withAnimation { proxy.scrollTo("route.download", anchor: .center) } }
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { if !TutorialCenter.isActive { starting = true } } label: {
                Label("开始\(route.activityName)", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(.brand)
            .tourAnchor("route.start")
            .padding()
        }
        .fullScreenCover(isPresented: $starting) { OutdoorSessionView(route: route, activity: route.activityName, profile: profile) }
        .task {
            // 引导的示例路线：不联网（天气、海拔），不碰离线地图
            guard !TutorialCenter.isActive else { weatherError = "引导中不获取天气，出发前这里显示沿途天气。"; return }
            pack = MapTileStore.shared.pack(id: route.uid)
            MapTileStore.shared.touch(packID: route.uid)
            await loadWeather()
            if !route.hasElevation, let filled = try? await ElevationService.fill(route.path) { route.path = filled }
        }
    }

    /// 预计用时（小时）：优先按自己的历史
    private var expectedHours: Double {
        let t = route.totals
        if let fit = personalFit { return PaceProfile.hours(fit, distanceM: t.distance, ascentM: t.ascent) }
        return GeoMath.estimatedHours(distanceM: t.distance, ascentM: t.ascent, descentM: t.descent, speedKmh: OutdoorActivities.speedKmh(route.activityName))
    }

    @ViewBuilder private var weatherSection: some View {
        if let w = weather {
            HStack {
                Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.title)
                VStack(alignment: .leading) {
                    Text("\(Int(w.temperature))° \(w.summary)").font(.headline)
                    Text("体感 \(Int(w.apparent))° · 风 \(Int(w.windKmh)) 公里/时 · 未来 6 小时降水 \(w.maxRainChance)%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(w.hours) { h in
                        VStack(spacing: 4) {
                            Text(h.time.formatted(.dateTime.hour())).font(.caption2).foregroundStyle(.secondary)
                            Image(systemName: OutdoorWeather.symbol(h.code)).symbolRenderingMode(.multicolor)
                            Text("\(Int(h.temperature))°").font(.caption)
                            Text("\(h.precipitationProbability)%").font(.caption2).foregroundStyle(.blue)
                        }
                    }
                }
            }
            if let s = w.sunrise, let e = w.sunset {
                LabeledContent("日出 / 日落", value: "\(s.formatted(date: .omitted, time: .shortened)) / \(e.formatted(date: .omitted, time: .shortened))")
            }
            ForEach(w.warnings(), id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
        } else if let weatherError {
            Text(weatherError).font(.footnote).foregroundStyle(.secondary)
        } else {
            ProgressView()
        }
    }

    private func loadWeather() async {
        guard let p = route.path.first else { return }
        do { weather = try await WeatherService.fetch(lat: p.lat, lon: p.lon) }
        catch { weatherError = "天气获取失败（需要联网）。" }
    }

    private func download() async {
        guard !TutorialCenter.isActive else { return }
        downloading = true
        downloadError = nil
        defer { downloading = false }
        do {
            pack = try await MapTileStore.shared.download(name: route.name, id: route.uid, along: route.expanded.points) { done, total in
                Task { @MainActor in downloadProgress = (done, total) }
            }
        } catch {
            pack = MapTileStore.shared.pack(id: route.uid)
            downloadError = "部分图块下载失败，请在网络较好时重试。"
        }
    }
}

/// 分享用的 GPX 文件
struct GPXFile: Transferable {
    var name: String
    var points: [GeoPoint]
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .gpx) { f in
            let safe = f.name.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).gpx")
            try GPXWriter.gpx(name: f.name, points: f.points).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

// MARK: - 从「健康」导入

struct HealthRouteImportView: View {
    @Environment(HealthKitManager.self) private var health
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var workouts: [HKWorkout] = []
    @State private var loading = true
    @Query private var routes: [OutdoorRoute]
    @State private var imported: Set<UUID> = []
    @State private var working: UUID?
    /// 这次点了但轨迹和已有路线相同、没有再存的
    @State private var duplicates: Set<UUID> = []

    var body: some View {
        List {
            if loading { ProgressView() }
            else if workouts.isEmpty { Text("最近一年的「健康」里没有找到带路线的徒步、步行、跑步或骑行。").foregroundStyle(.secondary) }
            ForEach(workouts, id: \.uuid) { w in
                Button { Task { await importRoute(w) } } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(title(w)).foregroundStyle(.primary)
                            Text(w.startDate.formatted(date: .abbreviated, time: .shortened) + (w.sourceRevision.source.name.isEmpty ? "" : " · " + w.sourceRevision.source.name))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if working == w.uuid { ProgressView() }
                        else if duplicates.contains(w.uuid) { Text("已存在相同路线").font(.caption).foregroundStyle(.secondary) }
                        else if isImported(w) {
                            Label("已导入", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                        }
                    }
                }
                .disabled(isImported(w) || duplicates.contains(w.uuid) || working != nil)
            }
        }
        .navigationTitle("从「健康」导入")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .task {
            workouts = await health.outdoorWorkoutsWithRoutes()
            loading = false
        }
    }

    private func title(_ w: HKWorkout) -> String {
        let kind: String
        switch w.workoutActivityType {
        case .hiking: kind = "徒步"
        case .running: kind = "跑步"
        case .cycling: kind = "骑行"
        default: kind = "步行"
        }
        let km = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
            ?? w.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
        return kind + (km.map { String(format: " %.1f 公里", $0) } ?? "")
    }

    /// 这次或以前导入过（路线上记着这次训练的 UUID）
    private func isImported(_ w: HKWorkout) -> Bool {
        imported.contains(w.uuid) || routes.contains { $0.healthWorkoutID == w.uuid.uuidString }
    }

    private func importRoute(_ w: HKWorkout) async {
        working = w.uuid
        defer { working = nil }
        let pts = await health.route(for: w)
        guard pts.count >= 2 else { return }
        let points = GeoMath.resample(pts, maxPoints: 3000)
        // 同一条轨迹已经存过（如以前导入过它导出的 GPX）：不再存
        if let same = RouteDedupe.existing(points, in: routes) {
            if same.healthWorkoutID == nil, same.source == .health { same.healthWorkoutID = w.uuid.uuidString }
            duplicates.insert(w.uuid)
            return
        }
        let activity = w.workoutActivityType == .running ? "跑步" : w.workoutActivityType == .cycling ? "骑行（户外）" : "徒步登山"
        _ = await RouteSaver.save([ImportedRoute(name: "\(title(w)) · \(w.startDate.formatted(date: .abbreviated, time: .omitted))",
                                                 points: points)],
                                  source: .health, activity: activity, healthWorkoutID: w.uuid.uuidString, context: context)
        imported.insert(w.uuid)
    }
}
