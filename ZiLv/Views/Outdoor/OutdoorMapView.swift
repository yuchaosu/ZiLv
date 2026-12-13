import SwiftUI
import MapKit
import Charts

/// 地图上的标记
struct OutdoorMarker: Equatable, Identifiable {
    enum Kind: String { case start, end, turnaround, waypoint, cursor }
    var id: String
    var kind: Kind
    var point: GeoPoint
    var title: String = ""
}

/// 户外地图：多种样式（默认地形图）、计划路线（虚线）、实际轨迹、标记、点选取点
struct OutdoorMapView: UIViewRepresentable {
    var style: MapStyleOption
    var planned: [GeoPoint] = []
    var track: [GeoPoint] = []
    var markers: [OutdoorMarker] = []
    var showsUser = true
    var followsUser = false
    /// 改变时把视野缩放到路线
    var fitKey: String = ""
    var onTap: ((GeoPoint) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsScale = true
        map.showsCompass = true
        map.pointOfInterestFilter = .excludingAll
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.onTap = onTap
        map.showsUserLocation = showsUser
        if followsUser, map.userTrackingMode == .none { map.setUserTrackingMode(.followWithHeading, animated: true) }
        if !followsUser, map.userTrackingMode != .none { map.setUserTrackingMode(.none, animated: false) }

        if c.style != style {
            c.style = style
            if let t = c.tileOverlay { map.removeOverlay(t); c.tileOverlay = nil }
            switch style {
            case .topo:
                map.preferredConfiguration = MKStandardMapConfiguration()
                let t = CachedTileOverlay()
                map.insertOverlay(t, at: 0, level: .aboveLabels)
                c.tileOverlay = t
            case .standard: map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
            case .satellite: map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
            case .hybrid: map.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .realistic)
            case .terrain3D:
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
                let cam = map.camera.copy() as! MKMapCamera
                cam.pitch = 60
                map.setCamera(cam, animated: true)
            }
        }

        if c.plannedCount != planned.count || c.plannedFirst != planned.first {
            if let o = c.plannedLine { map.removeOverlay(o) }
            c.plannedLine = nil
            if planned.count >= 2 {
                let l = MKPolyline(coordinates: planned.map(\.coordinate), count: planned.count)
                l.title = "planned"
                map.addOverlay(l, level: .aboveLabels)
                c.plannedLine = l
            }
            c.plannedCount = planned.count
            c.plannedFirst = planned.first
        }
        if c.trackCount != track.count {
            if let o = c.trackLine { map.removeOverlay(o) }
            c.trackLine = nil
            if track.count >= 2 {
                let l = MKPolyline(coordinates: track.map(\.coordinate), count: track.count)
                l.title = "track"
                map.addOverlay(l, level: .aboveLabels)
                c.trackLine = l
            }
            c.trackCount = track.count
        }
        if c.markers != markers {
            map.removeAnnotations(map.annotations.filter { $0 is MarkerAnnotation })
            map.addAnnotations(markers.map(MarkerAnnotation.init))
            c.markers = markers
        }
        if c.fitKey != fitKey {
            c.fitKey = fitKey
            let pts = planned.isEmpty ? track : planned
            if pts.count >= 2 {
                let line = MKPolyline(coordinates: pts.map(\.coordinate), count: pts.count)
                map.setVisibleMapRect(line.boundingMapRect, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: 60, right: 40), animated: false)
            } else if let p = pts.first ?? markers.first?.point {
                map.setRegion(MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000), animated: false)
            } else if let u = map.userLocation.location {
                map.setRegion(MKCoordinateRegion(center: u.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000), animated: false)
            } else {
                c.centerOnUserWhenAvailable = true   // 还没有定位：拿到位置后再居中
            }
        }
    }

    final class MarkerAnnotation: NSObject, MKAnnotation {
        let marker: OutdoorMarker
        var coordinate: CLLocationCoordinate2D { marker.point.coordinate }
        var title: String? { marker.title.isEmpty ? nil : marker.title }
        init(_ m: OutdoorMarker) { marker = m }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var style: MapStyleOption?
        var tileOverlay: MKTileOverlay?
        var plannedLine: MKPolyline?, trackLine: MKPolyline?
        var plannedCount = -1, trackCount = -1
        var plannedFirst: GeoPoint?
        var markers: [OutdoorMarker] = []
        var fitKey: String?
        var onTap: ((GeoPoint) -> Void)?
        var centerOnUserWhenAvailable = false

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard centerOnUserWhenAvailable, let l = userLocation.location else { return }
            centerOnUserWhenAvailable = false
            mapView.setRegion(MKCoordinateRegion(center: l.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000), animated: true)
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView, let onTap else { return }
            let c = map.convert(g.location(in: map), toCoordinateFrom: map)
            onTap(GeoPoint(lat: c.latitude, lon: c.longitude))
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let t = overlay as? MKTileOverlay { return MKTileOverlayRenderer(tileOverlay: t) }
            if let l = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: l)
                if l.title == "planned" {
                    r.strokeColor = UIColor.systemOrange.withAlphaComponent(0.9)
                    r.lineWidth = 4
                    r.lineDashPattern = [6, 5]
                } else {
                    r.strokeColor = UIColor(Color.brand)
                    r.lineWidth = 5
                }
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            guard let a = annotation as? MarkerAnnotation else { return nil }
            let v = MKMarkerAnnotationView(annotation: a, reuseIdentifier: a.marker.kind.rawValue)
            switch a.marker.kind {
            case .start: v.markerTintColor = .systemGreen; v.glyphImage = UIImage(systemName: "flag.fill")
            case .end: v.markerTintColor = .systemRed; v.glyphImage = UIImage(systemName: "flag.checkered")
            case .turnaround: v.markerTintColor = .systemOrange; v.glyphImage = UIImage(systemName: "arrow.uturn.backward")
            case .waypoint: v.markerTintColor = UIColor(Color.brand); v.glyphText = a.marker.title.isEmpty ? nil : String(a.marker.title.prefix(1))
            case .cursor: v.markerTintColor = .systemBlue; v.glyphImage = UIImage(systemName: "figure.hiking")
            }
            v.displayPriority = .required
            return v
        }
    }
}

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    init(_ l: CLLocation) {
        self.init(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                  ele: l.verticalAccuracy >= 0 ? l.altitude : nil, time: l.timestamp)
    }
}

/// 地图右上角的样式切换
struct MapStyleMenu: View {
    @Binding var style: MapStyleOption

    var body: some View {
        Menu {
            Picker("地图样式", selection: $style) {
                ForEach(MapStyleOption.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.title3)
                .padding(10)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel("地图样式")
    }
}

/// 地图 + 样式按钮 + 版权说明
struct OutdoorMapPanel: View {
    var planned: [GeoPoint] = []
    var track: [GeoPoint] = []
    var markers: [OutdoorMarker] = []
    var followsUser = false
    var fitKey = ""
    var onTap: ((GeoPoint) -> Void)? = nil
    @AppStorage(MapStyleOption.defaultsKey) private var styleRaw = MapStyleOption.topo.rawValue

    var body: some View {
        let style = Binding { MapStyleOption(rawValue: styleRaw) ?? .topo } set: { styleRaw = $0.rawValue }
        // 引导中不显示自己的位置（不弹定位权限）
        OutdoorMapView(style: style.wrappedValue, planned: planned, track: track, markers: markers,
                       showsUser: !TutorialCenter.isActive, followsUser: followsUser, fitKey: fitKey, onTap: onTap)
            .overlay(alignment: .topTrailing) { MapStyleMenu(style: style).padding(10) }
            .overlay(alignment: .bottomLeading) {
                if let a = style.wrappedValue.attribution {
                    Text(a).font(.system(size: 9)).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4)).padding(6)
                }
            }
    }
}

/// 起点、终点、折返点标记
func routeMarkers(_ pts: [GeoPoint], mode: RouteMode, turnaround: GeoPoint? = nil) -> [OutdoorMarker] {
    guard let first = pts.first, let last = pts.last else { return [] }
    var m = [OutdoorMarker(id: "start", kind: .start, point: first, title: "起点")]
    switch mode {
    case .oneWay: m.append(OutdoorMarker(id: "end", kind: .end, point: last, title: "终点"))
    case .outAndBack: m.append(OutdoorMarker(id: "turn", kind: .turnaround, point: turnaround ?? last, title: "折返点"))
    case .loop: break
    }
    return m
}

/// 海拔剖面图；progress 为当前所在距离（米）
struct ElevationProfileView: View {
    var points: [GeoPoint]
    var progress: Double? = nil
    var height: CGFloat = 170

    private struct Sample: Identifiable { var km: Double; var ele: Double; var id: Double { km } }

    var body: some View {
        let cum = GeoMath.cumulative(points)
        let samples = zip(points, cum).compactMap { p, d in p.ele.map { Sample(km: d / 1000, ele: $0) } }
        let thinned = samples.count > 400 ? stride(from: 0, to: samples.count, by: samples.count / 400 + 1).map { samples[$0] } : samples
        if thinned.count < 2 {
            Text("没有海拔数据").font(.footnote).foregroundStyle(.secondary).frame(height: height / 2)
        } else {
            let rawLo = thinned.map(\.ele).min()!, rawHi = thinned.map(\.ele).max()!
            // 纵轴至少留 40 米跨度并取整到 10 米，避免平路时刻度挤在一起
            let pad = max(5, (40 - (rawHi - rawLo)) / 2)
            let lo = ((rawLo - pad) / 10).rounded(.down) * 10, hi = ((rawHi + pad) / 10).rounded(.up) * 10
            Chart {
                ForEach(thinned) { s in
                    AreaMark(x: .value("距离", s.km), yStart: .value("底", lo), yEnd: .value("海拔", s.ele))
                        .foregroundStyle(LinearGradient(colors: [Color.brand.opacity(0.35), Color.brand.opacity(0.05)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("距离", s.km), y: .value("海拔", s.ele)).foregroundStyle(Color.brand)
                }
                if let progress {
                    RuleMark(x: .value("当前", progress / 1000)).foregroundStyle(.orange)
                        .annotation(position: .top) { Image(systemName: "figure.hiking").foregroundStyle(.orange) }
                }
            }
            .chartYScale(domain: lo...hi)
            // 刻度数量按图高决定，数字取整，避免重叠
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: max(2, Int(height / 45)))) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))").font(.caption2).monospacedDigit() } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Double.self) { Text(d < 10 ? String(format: "%g", (d * 10).rounded() / 10) : "\(Int(d))").font(.caption2) } }
                }
            }
            .chartXAxisLabel("公里")
            .chartYAxisLabel("米")
            .frame(height: max(height, 120))
        }
    }
}
