import SwiftUI
import SwiftData

/// 导入路线文件后先预览：确认名称、运动类型（徒步 / 跑步 / 骑行…）、走法，再保存
struct RouteImportPreviewView: View {
    let imported: [ImportedRoute]
    var source: OutdoorRoute.Source = .imported
    /// 保存后回调（返回保存的路线）
    var onSaved: ([OutdoorRoute]) -> Void

    @Environment(\.modelContext) private var context
    @State private var drafts: [Draft] = []
    @State private var preparing = true
    @State private var saving = false

    struct Draft: Identifiable {
        let id = UUID()
        var name: String
        var path: [GeoPoint]
        var waypoints: [GeoPoint]
        var activity: String
        var mode: RouteMode
    }

    var body: some View {
        List {
            if preparing {
                HStack { ProgressView(); Text("正在读取路线并补全海拔…").foregroundStyle(.secondary) }
            }
            ForEach($drafts) { $d in
                let e = GeoMath.expand(d.path, mode: d.mode)
                let dist = GeoMath.length(e.points)
                let c = GeoMath.elevationChange(e.points.compactMap(\.ele))
                Section {
                    OutdoorMapPanel(planned: e.points, markers: routeMarkers(d.path, mode: d.mode, turnaround: d.path.last),
                                    fitKey: d.id.uuidString + d.mode.rawValue)
                        .frame(height: drafts.count == 1 ? 260 : 180)
                        .listRowInsets(EdgeInsets())
                    TextField("路线名称", text: $d.name)
                    Picker("运动", selection: $d.activity) {
                        ForEach(OutdoorActivities.names, id: \.self) { Text($0).tag($0) }
                    }
                    .tourAnchor(d.id == drafts.first?.id ? "routeImport.activity" : nil)
                    Picker("走法", selection: $d.mode) {
                        ForEach(RouteMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("距离", value: GeoMath.distanceText(dist))
                    LabeledContent("累计爬升 / 下降", value: "\(Int(c.up)) / \(Int(c.down)) 米")
                    LabeledContent("预计用时", value: hoursText(GeoMath.estimatedHours(distanceM: dist, ascentM: c.up, descentM: c.down,
                                                                                      speedKmh: OutdoorActivities.speedKmh(d.activity))))
                    ElevationProfileView(points: e.points)
                } footer: {
                    if let hint = RouteActivityGuess.hint(for: d.path) { Text(hint) }
                }
            }
        }
        .navigationTitle(imported.count > 1 ? "导入 \(imported.count) 条路线" : "导入路线")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { save() } label: {
                Label(drafts.count > 1 ? "保存 \(drafts.count) 条路线" : "保存路线", systemImage: "square.and.arrow.down")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tourAnchor("routeImport.save")
            .disabled(preparing || saving || drafts.isEmpty || drafts.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
            .padding()
            .background(.bar)
        }
        .task { await prepare() }
        .tourScreen("routeImport")
    }

    private func prepare() async {
        var result: [Draft] = []
        for r in imported {
            let path = (try? await ElevationService.fill(r.points)) ?? r.points
            result.append(Draft(name: r.name, path: path, waypoints: r.waypoints.map(\.point),
                                activity: RouteActivityGuess.guess(for: r.points),
                                mode: GeoMath.looksLikeLoop(path) ? .loop : .oneWay))
        }
        drafts = result
        preparing = false
    }

    private func save() {
        guard !TutorialCenter.isActive else { return }
        saving = true
        let saved = drafts.map { d in
            let route = OutdoorRoute(name: d.name.trimmingCharacters(in: .whitespaces), path: d.path, mode: d.mode,
                                     source: source, waypoints: d.waypoints, activityName: d.activity)
            context.insert(route)
            return route
        }
        try? context.save()
        if let last = drafts.last?.activity { RouteActivityGuess.remember(last) }
        saving = false
        onSaved(saved)
    }
}

/// 按轨迹推测运动类型：带时间的轨迹看平均移动速度；没有时间就用上次选的运动
enum RouteActivityGuess {
    static let lastKey = "outdoor_last_activity"

    /// 平均移动速度（公里/时），去掉停留；没有时间戳返回 nil
    static func movingSpeedKmh(_ pts: [GeoPoint]) -> Double? {
        let timed = pts.filter { $0.time != nil }
        guard timed.count >= 10 else { return nil }
        var dist = 0.0, secs = 0.0
        for (a, b) in zip(timed, timed.dropFirst()) {
            guard let ta = a.time, let tb = b.time else { continue }
            let dt = tb.timeIntervalSince(ta)
            let d = GeoMath.length([a, b])
            // 只算在移动的片段（速度 > 1.5 km/h，间隔 < 10 分钟）
            if dt > 0, dt < 600, d / dt * 3.6 > 1.5 { dist += d; secs += dt }
        }
        guard secs > 60 else { return nil }
        return dist / secs * 3.6
    }

    static func guess(for pts: [GeoPoint]) -> String {
        if let v = movingSpeedKmh(pts) {
            if v >= 13 { return "骑行（户外）" }
            if v >= 7.5 { return "跑步" }
            return "徒步登山"
        }
        let last = UserDefaults.standard.string(forKey: lastKey) ?? ""
        return OutdoorActivities.supports(last) ? last : "徒步登山"
    }

    static func remember(_ activity: String) { UserDefaults.standard.set(activity, forKey: lastKey) }

    static func hint(for pts: [GeoPoint]) -> String? {
        guard let v = movingSpeedKmh(pts) else { return nil }
        return String(format: "这条轨迹的平均移动速度约 %.1f 公里/时，已按此预选运动类型，可以改。", v)
    }
}
