import SwiftUI
import MapKit
import CoreLocation

/// 规划路线：搜索地标或输入 GPS 坐标，作为下一个途经点
struct WaypointAddView: View {
    /// 搜索时优先附近（最后一个途经点或当前位置）
    var near: GeoPoint?
    var onAdd: (GeoPoint, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("waypoint_add_tab") private var tab = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("方式", selection: $tab) {
                    Text("搜索地标").tag(0)
                    Text("输入坐标").tag(1)
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])
                if tab == 0 {
                    PlaceSearchList(near: near) { p, name in onAdd(p, name); dismiss() }
                } else {
                    CoordinateEntryForm { p in onAdd(p, nil); dismiss() }
                }
            }
            .navigationTitle("添加途经点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}

// MARK: - 搜索地标

private struct PlaceSearchList: View {
    var near: GeoPoint?
    var onPick: (GeoPoint, String) -> Void
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var message: String?
    @State private var searchID = 0

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("山峰、景点、停车场、地名…", text: $query)
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                    if searching { ProgressView() }
                }
            } footer: {
                Text("由 Apple 地图搜索，只发送你输入的关键词和大致区域。")
            }
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
            Section {
                ForEach(results, id: \.self) { item in
                    Button {
                        let c = item.placemark.coordinate
                        onPick(GeoPoint(lat: c.latitude, lon: c.longitude), item.name ?? query)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "未命名地点").foregroundStyle(.primary)
                            if let sub = subtitle(item) {
                                Text(sub).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func subtitle(_ item: MKMapItem) -> String? {
        var parts: [String] = []
        if let a = item.placemark.title, !a.isEmpty, a != item.name { parts.append(a) }
        if let near {
            let c = item.placemark.coordinate
            let d = CLLocation(latitude: near.lat, longitude: near.lon).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            parts.append("距离 " + GeoMath.distanceText(d))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searchID += 1
        let id = searchID
        searching = true
        defer { if id == searchID { searching = false } }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        req.resultTypes = [.pointOfInterest, .physicalFeature, .address]
        let center = near ?? CLLocationManager().location.map { GeoPoint(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) }
        if let center {
            req.region = MKCoordinateRegion(center: center.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        }
        do {
            let items = try await MKLocalSearch(request: req).start().mapItems
            guard id == searchID else { return }   // 已经有更新的搜索
            results = items
            message = results.isEmpty ? "没有找到「\(q)」，换个关键词试试。" : nil
        } catch {
            guard id == searchID else { return }
            results = []
            message = "搜索失败：没有找到结果或网络不可用。"
        }
    }
}

// MARK: - 输入坐标

private struct CoordinateEntryForm: View {
    var onAdd: (GeoPoint) -> Void
    @State private var text = ""
    @AppStorage("coordinate_datum") private var datumRaw = CoordinateDatum.wgs84.rawValue
    @State private var swapManually = false

    private var datum: CoordinateDatum { CoordinateDatum(rawValue: datumRaw) ?? .wgs84 }

    private var parsed: CoordinateInput.Parsed? {
        guard var p = CoordinateInput.parse(text) else { return nil }
        if swapManually {
            guard abs(p.lon) <= 90 else { return nil }
            (p.lat, p.lon) = (p.lon, p.lat)
            p.swapped.toggle()
            p.ambiguous = false
        }
        return p
    }

    private var result: GeoPoint? {
        guard let p = parsed else { return nil }
        let w = CoordinateInput.toWGS84(lat: p.lat, lon: p.lon, from: datum)
        return GeoPoint(lat: w.lat, lon: w.lon)
    }

    var body: some View {
        Form {
            Section {
                TextField("如 39.9042, 116.4074 或 39°54'15\"N 116°24'27\"E", text: $text, axis: .vertical)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } header: { Text("坐标") } footer: {
                Text("支持十进制度、度分、度分秒，可带 N/S/E/W 或「北纬 / 东经」。经度写在前面（如高德的「116.39,39.90」）会自动识别。")
            }
            Section {
                Picker("坐标系", selection: $datumRaw) {
                    ForEach(CoordinateDatum.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } footer: { Text(datum.hint + "。选错会偏差几百米。") }

            if !text.isEmpty {
                Section {
                    if let p = parsed, let r = result {
                        LabeledContent("纬度", value: hemisphere(p.lat, "N", "S"))
                        LabeledContent("经度", value: hemisphere(p.lon, "E", "W"))
                        if datum != .wgs84 {
                            LabeledContent("换算为 GPS 坐标", value: String(format: "%.6f, %.6f", r.lat, r.lon))
                        }
                        if p.swapped && !swapManually { Text("看起来经度写在了前面，已自动交换。").font(.caption).foregroundStyle(.orange) }
                        if p.ambiguous { Text("无法判断哪个是纬度，已按「纬度在前」理解；不对请打开下面的交换。").font(.caption).foregroundStyle(.orange) }
                    } else {
                        Text("无法识别这个坐标。请只输入两个坐标数（可带 N/S/E/W 或度分秒符号），不要带海拔、编号等其他数字；纬度 ±90°，经度 ±180°。").foregroundStyle(.orange)
                    }
                    // 放在外面：交换后变得无效时也能关掉
                    if CoordinateInput.parse(text) != nil { Toggle("交换纬度和经度", isOn: $swapManually) }
                }
                Section {
                    Button("添加为途经点") { if let r = result { onAdd(r) } }
                        .disabled(result == nil)
                }
            }
        }
        .onChange(of: text) { swapManually = false }
        #if DEBUG
        .onAppear { if text.isEmpty, let t = UserDefaults.standard.string(forKey: "debugCoordinate") { text = t } }
        #endif
    }

    private func hemisphere(_ v: Double, _ pos: String, _ neg: String) -> String {
        String(format: "%.6f° ", abs(v)) + (v >= 0 ? pos : neg)
    }
}
