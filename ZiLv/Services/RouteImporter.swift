import Foundation
import Compression

/// 从其他 App / 网站导出的文件中读出的路线
struct ImportedRoute: Equatable {
    var name: String
    var points: [GeoPoint]
    /// 途经点 / 标注（名称 + 位置）
    var waypoints: [NamedPoint] = []
    /// 文件里的点带时间：是一次实际记录的轨迹
    var hasTimes: Bool { points.contains { $0.time != nil } }

    struct NamedPoint: Equatable { var name: String; var point: GeoPoint }
}

enum RouteImportError: LocalizedError {
    case unsupported(String), noTrack, badArchive
    var errorDescription: String? {
        switch self {
        case .unsupported(let ext): return "不支持的文件格式：\(ext)。支持 GPX、KML、KMZ、TCX、GeoJSON。"
        case .noTrack: return "文件里没有找到轨迹或路线。"
        case .badArchive: return "KMZ 文件无法解压。"
        }
    }
}

/// 路线导入：GPX（AllTrails、Strava、两步路、六只脚、Garmin 等通用）、KML / KMZ（Google 地球、两步路）、
/// TCX（Garmin）、GeoJSON。全部在本机解析。
enum RouteImporter {
    static let fileExtensions = ["gpx", "kml", "kmz", "tcx", "geojson", "json"]

    static func load(url: URL) throws -> [ImportedRoute] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let fallback = url.deletingPathExtension().lastPathComponent
        return try parse(data, ext: url.pathExtension.lowercased(), fallbackName: fallback)
    }

    static func parse(_ data: Data, ext: String, fallbackName: String = "导入的路线") throws -> [ImportedRoute] {
        var kind = ext
        if !fileExtensions.contains(kind) || kind == "json" { kind = sniff(data) ?? kind }
        let routes: [ImportedRoute]
        switch kind {
        case "gpx", "tcx", "kml": routes = XMLRouteParser.parse(data, format: kind)
        case "kmz":
            guard let kml = ZipReader.firstFile(in: data, withExtension: "kml") else { throw RouteImportError.badArchive }
            routes = XMLRouteParser.parse(kml, format: "kml")
        case "geojson", "json": routes = parseGeoJSON(data)
        default: throw RouteImportError.unsupported(ext.isEmpty ? "未知" : ext)
        }
        let valid = routes.map { r -> ImportedRoute in
            var r = r
            r.points = r.points.filter(\.isValid)
            if r.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { r.name = fallbackName }
            return r
        }.filter { $0.points.count >= 2 }
        guard !valid.isEmpty else { throw RouteImportError.noTrack }
        return valid
    }

    /// 根据内容判断格式（分享过来的文件有时没有正确的扩展名）
    static func sniff(_ data: Data) -> String? {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return "kmz" }
        let head = String(decoding: data.prefix(2000), as: UTF8.self).lowercased()
        if head.contains("<gpx") { return "gpx" }
        if head.contains("<kml") { return "kml" }
        if head.contains("<trainingcenterdatabase") { return "tcx" }
        if head.contains("\"type\"") && (head.contains("feature") || head.contains("linestring")) { return "geojson" }
        return nil
    }

    // MARK: GeoJSON

    static func parseGeoJSON(_ data: Data) -> [ImportedRoute] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var routes: [ImportedRoute] = []
        var waypoints: [ImportedRoute.NamedPoint] = []
        func point(_ c: Any) -> GeoPoint? {
            guard let a = c as? [Any], a.count >= 2,
                  let lon = (a[0] as? NSNumber)?.doubleValue, let lat = (a[1] as? NSNumber)?.doubleValue else { return nil }
            return GeoPoint(lat: lat, lon: lon, ele: a.count > 2 ? (a[2] as? NSNumber)?.doubleValue : nil)
        }
        func handle(geometry: [String: Any]?, name: String) {
            guard let g = geometry, let type = g["type"] as? String else { return }
            switch type {
            case "LineString":
                routes.append(ImportedRoute(name: name, points: ((g["coordinates"] as? [Any]) ?? []).compactMap(point)))
            case "MultiLineString":
                let lines = (g["coordinates"] as? [Any]) ?? []
                routes.append(ImportedRoute(name: name, points: lines.flatMap { (($0 as? [Any]) ?? []).compactMap(point) }))
            case "Point":
                if let c = g["coordinates"], let p = point(c) { waypoints.append(.init(name: name, point: p)) }
            case "GeometryCollection":
                for sub in (g["geometries"] as? [[String: Any]]) ?? [] { handle(geometry: sub, name: name) }
            default: break
            }
        }
        func name(_ f: [String: Any]) -> String { ((f["properties"] as? [String: Any])?["name"] as? String) ?? "" }
        switch root["type"] as? String {
        case "FeatureCollection":
            for f in (root["features"] as? [[String: Any]]) ?? [] { handle(geometry: f["geometry"] as? [String: Any], name: name(f)) }
        case "Feature":
            handle(geometry: root["geometry"] as? [String: Any], name: name(root))
        default:
            handle(geometry: root, name: "")
        }
        if !waypoints.isEmpty, !routes.isEmpty { routes[0].waypoints = waypoints }
        return routes
    }
}

/// GPX / KML / TCX 的 XML 解析
private final class XMLRouteParser: NSObject, XMLParserDelegate {
    private let format: String
    private var routes: [ImportedRoute] = []
    private var waypoints: [ImportedRoute.NamedPoint] = []
    private var docName = ""
    private var stack: [String] = []
    private var text = ""
    // 当前轨迹
    private var current: [GeoPoint] = []
    private var currentName = ""
    private var routeFallback: [GeoPoint] = []   // GPX <rte>，没有 <trk> 时使用
    // 当前点
    private var pt: GeoPoint?
    private var ptName = ""
    private var tcxLat: Double?, tcxLon: Double?, tcxEle: Double?, tcxTime: Date?
    private var gxWhens: [Date] = []

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    static func date(_ s: String) -> Date? { iso.date(from: s) ?? isoFrac.date(from: s) }

    init(format: String) { self.format = format }

    static func parse(_ data: Data, format: String) -> [ImportedRoute] {
        let d = XMLRouteParser(format: format)
        let p = XMLParser(data: data)
        p.delegate = d
        p.parse()
        d.finishTrack()
        if d.routes.isEmpty, d.routeFallback.count >= 2 {
            d.routes.append(ImportedRoute(name: d.docName, points: d.routeFallback))
        }
        if !d.waypoints.isEmpty, !d.routes.isEmpty { d.routes[0].waypoints = d.waypoints }
        for i in d.routes.indices where d.routes[i].name.isEmpty { d.routes[i].name = d.docName }
        return d.routes
    }

    private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased() }

    private func finishTrack() {
        if current.count >= 2 { routes.append(ImportedRoute(name: currentName, points: current)) }
        current = []; currentName = ""
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
                attributes a: [String: String] = [:]) {
        let el = local(elementName)
        stack.append(el)
        text = ""
        switch (format, el) {
        case ("gpx", "trk"):
            finishTrack()
        case ("gpx", "trkpt"), ("gpx", "rtept"), ("gpx", "wpt"):
            if let lat = a["lat"].flatMap(Double.init), let lon = a["lon"].flatMap(Double.init) { pt = GeoPoint(lat: lat, lon: lon) }
            ptName = ""
        case ("kml", "placemark"):
            finishTrack()
            gxWhens = []
        case ("tcx", "trackpoint"):
            tcxLat = nil; tcxLon = nil; tcxEle = nil; tcxTime = nil
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let el = local(elementName)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.dropLast().last ?? ""
        defer { stack.removeLast(); text = "" }
        switch format {
        case "gpx":
            switch el {
            case "ele": pt?.ele = Double(value)
            case "time": if pt != nil { pt?.time = Self.date(value) }
            case "name":
                if pt != nil { ptName = value }
                else if parent == "trk" && currentName.isEmpty { currentName = value }
                else if (parent == "metadata" || parent == "gpx" || parent == "rte") && docName.isEmpty { docName = value }
            case "trkpt": if let p = pt { current.append(p) }; pt = nil
            case "rtept": if let p = pt { routeFallback.append(p) }; pt = nil
            case "wpt": if let p = pt { waypoints.append(.init(name: ptName, point: p)) }; pt = nil
            case "trk": finishTrack()
            default: break
            }
        case "kml":
            switch el {
            case "name":
                if parent == "placemark" { currentName = value }
                else if docName.isEmpty && (parent == "document" || parent == "folder") { docName = value }
            case "coordinates":
                let pts = value.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" }).compactMap { tuple -> GeoPoint? in
                    let c = tuple.split(separator: ",").compactMap { Double($0) }
                    return c.count >= 2 ? GeoPoint(lat: c[1], lon: c[0], ele: c.count > 2 ? c[2] : nil) : nil
                }
                if parent == "point" || (stack.contains("point") && !stack.contains("linestring")) {
                    if let p = pts.first { waypoints.append(.init(name: currentName, point: p)) }
                } else {
                    current += pts
                }
            case "when": if let d = Self.date(value) { gxWhens.append(d) }
            case "coord":   // gx:Track 的 "经度 纬度 海拔"
                let c = value.split(separator: " ").compactMap { Double($0) }
                if c.count >= 2 {
                    let t = current.count < gxWhens.count ? gxWhens[current.count] : nil
                    current.append(GeoPoint(lat: c[1], lon: c[0], ele: c.count > 2 ? c[2] : nil, time: t))
                }
            case "placemark": finishTrack()
            default: break
            }
        case "tcx":
            switch el {
            case "latitudedegrees": tcxLat = Double(value)
            case "longitudedegrees": tcxLon = Double(value)
            case "altitudemeters": if parent == "trackpoint" { tcxEle = Double(value) }
            case "time": if parent == "trackpoint" { tcxTime = Self.date(value) }
            case "id", "name": if docName.isEmpty { docName = value }
            case "trackpoint":
                if let la = tcxLat, let lo = tcxLon { current.append(GeoPoint(lat: la, lon: lo, ele: tcxEle, time: tcxTime)) }
            default: break
            }
        default: break
        }
    }
}

/// 最小的 ZIP 读取（KMZ 用）：通过中央目录定位文件，支持存储和 Deflate 两种压缩方式
enum ZipReader {
    static func firstFile(in data: Data, withExtension ext: String) -> Data? {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < b.count ? u16(o) | u16(o + 2) << 16 : 0 }
        // 末尾的「中央目录结束」记录
        guard b.count > 22 else { return nil }
        var eocd = -1
        for i in stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1) where u32(i) == 0x06054b50 { eocd = i; break }
        guard eocd >= 0 else { return nil }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<count {
            guard u32(p) == 0x02014b50 else { return nil }
            let method = u16(p + 10), csize = u32(p + 20), usize = u32(p + 24)
            let nlen = u16(p + 28), xlen = u16(p + 30), clen = u16(p + 32), local = u32(p + 42)
            guard p + 46 + nlen <= b.count else { return nil }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + xlen + clen
            guard name.lowercased().hasSuffix("." + ext), u32(local) == 0x04034b50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + csize <= b.count else { return nil }
            let raw = Data(b[start..<(start + csize)])
            switch method {
            case 0: return raw
            case 8: return inflate(raw, expected: usize)
            default: return nil
            }
        }
        return nil
    }

    /// 原始 Deflate 解压（COMPRESSION_ZLIB 即不带头的 Deflate）
    static func inflate(_ data: Data, expected: Int) -> Data? {
        let cap = max(expected, data.count * 8, 1024)
        var out = [UInt8](repeating: 0, count: cap)
        let n = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&out, cap, base, data.count, nil, COMPRESSION_ZLIB)
        }
        return n > 0 ? Data(out.prefix(n)) : nil
    }
}

/// 导出 GPX（把自己的路线 / 轨迹带到其他 App）
enum GPXWriter {
    static func gpx(name: String, points: [GeoPoint]) -> Data {
        let f = ISO8601DateFormatter()
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var s = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="紫律" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(esc(name))</name><trkseg>

        """
        for p in points {
            s += "<trkpt lat=\"\(p.lat)\" lon=\"\(p.lon)\">"
            if let e = p.ele { s += "<ele>\(String(format: "%.1f", e))</ele>" }
            if let t = p.time { s += "<time>\(f.string(from: t))</time>" }
            s += "</trkpt>\n"
        }
        s += "</trkseg></trk>\n</gpx>\n"
        return Data(s.utf8)
    }
}
