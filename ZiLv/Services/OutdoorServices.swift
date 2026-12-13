import Foundation
import MapKit

/// 联网请求统一的 User-Agent（不含个人信息）
enum OutdoorNet {
    static let userAgent = "ZiLv/1.0 (personal iOS fitness app)"
    static func request(_ url: URL, timeout: Double = 20) -> URLRequest {
        var r = URLRequest(url: url)
        r.timeoutInterval = timeout
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }
}

// MARK: - 海拔

/// 海拔补全：路线没有海拔时，用 Open-Meteo 海拔接口（免费、无需 Key）按路线抽样查询再插值
enum ElevationService {
    static let maxPerRequest = 100
    static let maxSamples = 300

    /// 已有 80% 以上的点带海拔时直接返回
    static func fill(_ pts: [GeoPoint]) async throws -> [GeoPoint] {
        guard pts.count >= 2 else { return pts }
        if pts.filter({ $0.ele != nil }).count * 5 >= pts.count * 4 { return pts }
        let cum = GeoMath.cumulative(pts)
        let total = cum.last ?? 0
        let n = min(maxSamples, max(2, pts.count))
        // 按距离均匀取样
        var sampleIdx: [Int] = []
        var j = 0
        for k in 0..<n {
            let target = total * Double(k) / Double(n - 1)
            while j < pts.count - 1 && cum[j] < target { j += 1 }
            if sampleIdx.last != j { sampleIdx.append(j) }
        }
        var eles: [Double] = []
        for chunk in stride(from: 0, to: sampleIdx.count, by: maxPerRequest) {
            let part = Array(sampleIdx[chunk..<min(chunk + maxPerRequest, sampleIdx.count)])
            eles += try await query(part.map { pts[$0] })
        }
        guard eles.count == sampleIdx.count else { return pts }
        return interpolate(pts, cumulative: cum, sampleIdx: sampleIdx, eles: eles)
    }

    static func interpolate(_ pts: [GeoPoint], cumulative cum: [Double], sampleIdx: [Int], eles: [Double]) -> [GeoPoint] {
        var out = pts
        var s = 0
        for i in pts.indices {
            while s < sampleIdx.count - 2 && cum[sampleIdx[s + 1]] < cum[i] { s += 1 }
            let a = sampleIdx[s], b = sampleIdx[min(s + 1, sampleIdx.count - 1)]
            let span = cum[b] - cum[a]
            let t = span > 0 ? max(0, min(1, (cum[i] - cum[a]) / span)) : 0
            out[i].ele = eles[s] + t * (eles[min(s + 1, eles.count - 1)] - eles[s])
        }
        return out
    }

    static func query(_ pts: [GeoPoint]) async throws -> [Double] {
        let lat = pts.map { String(format: "%.5f", $0.lat) }.joined(separator: ",")
        let lon = pts.map { String(format: "%.5f", $0.lon) }.joined(separator: ",")
        guard let url = URL(string: "https://api.open-meteo.com/v1/elevation?latitude=\(lat)&longitude=\(lon)") else { return [] }
        let (data, resp) = try await URLSession.shared.data(for: OutdoorNet.request(url))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return parse(data)
    }

    static func parse(_ data: Data) -> [Double] {
        ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["elevation"] as? [NSNumber])?.map(\.doubleValue) ?? []
    }
}

// MARK: - 天气

struct OutdoorWeather: Equatable {
    struct Hour: Equatable, Identifiable {
        var time: Date
        var temperature: Double
        var precipitationProbability: Int
        var code: Int
        var id: Date { time }
    }
    var temperature: Double
    var apparent: Double
    var windKmh: Double
    var gustKmh: Double
    var code: Int
    var hours: [Hour]
    var sunrise: Date?
    var sunset: Date?
    var fetchedAt: Date

    var maxRainChance: Int { hours.prefix(6).map(\.precipitationProbability).max() ?? 0 }
    var summary: String { Self.describe(code) }
    var symbol: String { Self.symbol(code) }

    /// WMO 天气代码
    static func describe(_ c: Int) -> String {
        switch c {
        case 0: return "晴"
        case 1: return "大部晴朗"
        case 2: return "多云"
        case 3: return "阴"
        case 45, 48: return "雾"
        case 51, 53, 55, 56, 57: return "毛毛雨"
        case 61, 63, 80, 81: return "雨"
        case 65, 82: return "大雨"
        case 66, 67: return "冻雨"
        case 71, 73, 75, 77, 85, 86: return "雪"
        case 95: return "雷阵雨"
        case 96, 99: return "雷暴冰雹"
        default: return "—"
        }
    }

    static func symbol(_ c: Int) -> String {
        switch c {
        case 0, 1: return "sun.max.fill"
        case 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud"
        }
    }

    /// 户外提醒：大风、降雨、高温、低温、日落
    func warnings(now: Date = .now) -> [String] {
        var w: [String] = []
        if maxRainChance >= 50 { w.append("未来 6 小时降水概率 \(maxRainChance)%") }
        if gustKmh >= 50 { w.append("阵风 \(Int(gustKmh)) 公里/时，山脊注意安全") }
        if apparent >= 33 { w.append("体感 \(Int(apparent))°，注意补水防暑") }
        if apparent <= 0 { w.append("体感 \(Int(apparent))°，注意保暖") }
        if let sunset, sunset > now, sunset.timeIntervalSince(now) < 2 * 3600 {
            w.append("约 \(Int(sunset.timeIntervalSince(now) / 60)) 分钟后日落，带好头灯")
        }
        return w
    }
}

/// 天气：Open-Meteo（免费、无需 Key）。只发送约 1 公里精度的坐标。
enum WeatherService {
    static func fetch(lat: Double, lon: Double) async throws -> OutdoorWeather {
        let la = String(format: "%.2f", lat), lo = String(format: "%.2f", lon)
        let q = "latitude=\(la)&longitude=\(lo)&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m"
            + "&hourly=temperature_2m,precipitation_probability,weather_code&daily=sunrise,sunset&timezone=auto&forecast_days=2&timeformat=unixtime"
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?" + q) else { throw URLError(.badURL) }
        let (data, resp) = try await URLSession.shared.data(for: OutdoorNet.request(url))
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let w = parse(data) else { throw URLError(.badServerResponse) }
        return w
    }

    static func parse(_ data: Data, now: Date = .now) -> OutdoorWeather? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = j["current"] as? [String: Any] else { return nil }
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        var hours: [OutdoorWeather.Hour] = []
        if let h = j["hourly"] as? [String: Any], let times = h["time"] as? [NSNumber] {
            let temps = (h["temperature_2m"] as? [Any]) ?? []
            let probs = (h["precipitation_probability"] as? [Any]) ?? []
            let codes = (h["weather_code"] as? [Any]) ?? []
            for (i, t) in times.enumerated() {
                let time = Date(timeIntervalSince1970: t.doubleValue)
                guard time >= now.addingTimeInterval(-3600), hours.count < 12 else { continue }
                hours.append(.init(time: time, temperature: i < temps.count ? num(temps[i]) : 0,
                                   precipitationProbability: i < probs.count ? Int(num(probs[i])) : 0,
                                   code: i < codes.count ? Int(num(codes[i])) : 0))
            }
        }
        let daily = j["daily"] as? [String: Any]
        let sunrises = ((daily?["sunrise"] as? [NSNumber]) ?? []).map { Date(timeIntervalSince1970: $0.doubleValue) }
        let sunsets = ((daily?["sunset"] as? [NSNumber]) ?? []).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return OutdoorWeather(temperature: num(cur["temperature_2m"]), apparent: num(cur["apparent_temperature"]),
                              windKmh: num(cur["wind_speed_10m"]), gustKmh: num(cur["wind_gusts_10m"]),
                              code: Int(num(cur["weather_code"])), hours: hours,
                              sunrise: sunrises.first { $0 > now.addingTimeInterval(-12 * 3600) },
                              sunset: sunsets.first { $0 > now } ?? sunsets.first, fetchedAt: now)
    }
}

// MARK: - 路线规划（沿步道 / 道路）

enum RouteDirections {
    /// 在相邻途经点之间按步行导航连线；某一段查不到时用直线
    static func walkingPath(through waypoints: [GeoPoint]) async -> [GeoPoint] {
        guard waypoints.count >= 2 else { return waypoints }
        var out: [GeoPoint] = [waypoints[0]]
        for (a, b) in zip(waypoints, waypoints.dropFirst()) {
            let seg = await segment(a, b)
            out += seg.dropFirst()
        }
        return out
    }

    private static func item(_ p: GeoPoint) -> MKMapItem {
        if #available(iOS 26.0, *) {
            return MKMapItem(location: CLLocation(latitude: p.lat, longitude: p.lon), address: nil)
        }
        return legacyItem(p)
    }

    @available(iOS, deprecated: 26.0)
    private static func legacyItem(_ p: GeoPoint) -> MKMapItem {
        MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)))
    }

    static func segment(_ a: GeoPoint, _ b: GeoPoint) async -> [GeoPoint] {
        let req = MKDirections.Request()
        req.source = item(a)
        req.destination = item(b)
        req.transportType = .walking
        guard let route = try? await MKDirections(request: req).calculate().routes.first else { return [a, b] }
        let poly = route.polyline
        var coords = [CLLocationCoordinate2D](repeating: .init(), count: poly.pointCount)
        poly.getCoordinates(&coords, range: NSRange(location: 0, length: poly.pointCount))
        let pts = coords.map { GeoPoint(lat: $0.latitude, lon: $0.longitude) }
        return pts.count >= 2 ? [a] + pts.dropFirst().dropLast() + [b] : [a, b]
    }
}

// MARK: - 地图样式与图块缓存

enum MapStyleOption: String, CaseIterable, Identifiable {
    case topo, standard, satellite, hybrid, terrain3D
    var id: String { rawValue }
    static let defaultsKey = "outdoor_map_style"

    var title: String {
        switch self {
        case .topo: return "地形图（等高线）"
        case .standard: return "标准"
        case .satellite: return "卫星"
        case .hybrid: return "卫星 + 路名"
        case .terrain3D: return "3D 地形"
        }
    }
    var symbol: String {
        switch self {
        case .topo: return "mountain.2"
        case .standard: return "map"
        case .satellite: return "globe.asia.australia"
        case .hybrid: return "square.stack.3d.up"
        case .terrain3D: return "cube"
        }
    }
    /// 需要显示的第三方地图版权
    var attribution: String? { self == .topo ? "© OpenTopoMap (CC-BY-SA) · © OpenStreetMap 贡献者" : nil }
    var usesTiles: Bool { self == .topo }
}

/// 地形图图块：OpenTopoMap，看过的图块缓存在本机；离线地图包按路线下载
final class MapTileStore: @unchecked Sendable {
    static let shared = MapTileStore()
    static let maxZoom = 17
    static let urlTemplate = "https://tile.opentopomap.org/{z}/{x}/{y}.png"

    struct Pack: Codable, Identifiable, Hashable {
        var id: String
        var name: String
        var createdAt: Date
        var tiles: [String]
        var bytes: Int
        /// 最近一次打开这条路线（旧数据没有 = 下载时间）
        var lastUsed: Date? = nil

        var lastActive: Date { lastUsed ?? createdAt }
        /// 超过 60 天没用
        func isStale(now: Date = .now) -> Bool { now.timeIntervalSince(lastActive) > 60 * 86400 }
    }

    /// 打开路线时记录使用时间
    func touch(packID: String) {
        var all = packs
        guard let i = all.firstIndex(where: { $0.id == packID }) else { return }
        all[i].lastUsed = .now
        savePacks(all)
    }

    let root: URL
    private let lock = NSLock()
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 2
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZiLvMapTiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.root.appendingPathComponent("tiles"), withIntermediateDirectories: true)
    }

    /// 初始化删掉缓存目录后重新建好图块目录
    func prepareDirectories() {
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("tiles"), withIntermediateDirectories: true)
    }

    static func key(z: Int, x: Int, y: Int) -> String { "\(z)/\(x)/\(y)" }
    func fileURL(_ key: String) -> URL { root.appendingPathComponent("tiles/\(key.replacingOccurrences(of: "/", with: "_")).png") }
    private var indexURL: URL { root.appendingPathComponent("packs.json") }

    // MARK: 图块

    func cached(_ key: String) -> Data? { try? Data(contentsOf: fileURL(key)) }

    func tile(z: Int, x: Int, y: Int) async throws -> Data {
        let k = Self.key(z: z, x: x, y: y)
        if let d = cached(k) { return d }
        let s = Self.urlTemplate.replacingOccurrences(of: "{z}", with: "\(z)")
            .replacingOccurrences(of: "{x}", with: "\(x)").replacingOccurrences(of: "{y}", with: "\(y)")
        guard let url = URL(string: s) else { throw URLError(.badURL) }
        let (data, resp) = try await session.data(for: OutdoorNet.request(url, timeout: 15))
        guard (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { throw URLError(.badServerResponse) }
        try? data.write(to: fileURL(k), options: .atomic)
        return data
    }

    // MARK: 离线地图包

    var packs: [Pack] {
        lock.lock(); defer { lock.unlock() }
        guard let d = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([Pack].self, from: d)) ?? []
    }

    private func savePacks(_ p: [Pack]) {
        lock.lock(); defer { lock.unlock() }
        try? JSONEncoder().encode(p).write(to: indexURL, options: .atomic)
    }

    /// 路线沿线需要的图块（缩放 11–15 级，沿路线两侧各约一个图块）
    static func tiles(along pts: [GeoPoint], zooms: ClosedRange<Int> = 11...15) -> [String] {
        var set = Set<String>()
        let sample = GeoMath.resample(pts, maxPoints: 400)
        for z in zooms {
            let n = Double(1 << z)
            for p in sample {
                let x = Int((p.lon + 180) / 360 * n)
                let latR = p.lat * .pi / 180
                let y = Int((1 - log(tan(latR) + 1 / cos(latR)) / .pi) / 2 * n)
                let r = z >= 14 ? 1 : 0
                for dx in -r...r { for dy in -r...r {
                    let tx = x + dx, ty = y + dy
                    if tx >= 0, ty >= 0, tx < Int(n), ty < Int(n) { set.insert(key(z: z, x: tx, y: ty)) }
                }}
            }
        }
        return set.sorted()
    }

    static let maxTilesPerPack = 3000

    /// 下载一个路线的离线地图包；progress(已完成, 总数)
    func download(name: String, id: String, along pts: [GeoPoint],
                  progress: @escaping @Sendable (Int, Int) -> Void) async throws -> Pack {
        let keys = Array(Self.tiles(along: pts).prefix(Self.maxTilesPerPack))
        var done = 0
        var failed = 0
        try await withThrowingTaskGroup(of: Bool.self) { group in
            var it = keys.makeIterator()
            func next() -> Bool {
                guard let k = it.next() else { return false }
                let parts = k.split(separator: "/").compactMap { Int($0) }
                group.addTask { [self] in
                    try Task.checkCancellation()
                    return (try? await tile(z: parts[0], x: parts[1], y: parts[2])) != nil
                }
                return true
            }
            for _ in 0..<4 { _ = next() }   // 最多 4 个并发，避免给免费图源造成压力
            while let ok = try await group.next() {
                done += 1
                if !ok { failed += 1 }
                progress(done, keys.count)
                _ = next()
            }
        }
        let stored = keys.filter { FileManager.default.fileExists(atPath: fileURL($0).path) }
        let bytes = stored.reduce(0) { $0 + ((try? fileURL($1).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let pack = Pack(id: id, name: name, createdAt: .now, tiles: stored, bytes: bytes)
        var all = packs.filter { $0.id != id }
        all.insert(pack, at: 0)
        savePacks(all)
        if failed > keys.count / 5 { throw URLError(.networkConnectionLost) }
        return pack
    }

    func pack(id: String) -> Pack? { packs.first { $0.id == id } }

    /// 删除地图包：只删不被其他包使用的图块
    func delete(packIDs: Set<String>) {
        let all = packs
        let keep = all.filter { !packIDs.contains($0.id) }
        let stillUsed = Set(keep.flatMap(\.tiles))
        for p in all where packIDs.contains(p.id) {
            for k in p.tiles where !stillUsed.contains(k) { try? FileManager.default.removeItem(at: fileURL(k)) }
        }
        savePacks(keep)
    }

    /// 浏览地图时顺带缓存、不属于任何地图包的图块
    func browseCacheBytes() -> (count: Int, bytes: Int) {
        let inPacks = Set(packs.flatMap(\.tiles).map { fileURL($0).lastPathComponent })
        let dir = root.appendingPathComponent("tiles")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var count = 0, bytes = 0
        for f in files where !inPacks.contains(f.lastPathComponent) {
            count += 1
            bytes += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return (count, bytes)
    }

    func clearBrowseCache() {
        let inPacks = Set(packs.flatMap(\.tiles).map { fileURL($0).lastPathComponent })
        let dir = root.appendingPathComponent("tiles")
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where !inPacks.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }
}

/// 地形图图层：先读本机缓存，没有再下载
final class CachedTileOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: MapTileStore.urlTemplate)
        maximumZ = MapTileStore.maxZoom
        canReplaceMapContent = true
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let z = path.z, x = path.x, y = path.y
        Task {
            do { result(try await MapTileStore.shared.tile(z: z, x: x, y: y), nil) } catch { result(nil, error) }
        }
    }
}

extension Int {
    /// 字节数 → "12.3 MB"
    var byteText: String { self == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file) }
}
