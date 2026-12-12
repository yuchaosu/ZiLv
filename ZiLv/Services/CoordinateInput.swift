import Foundation

/// 坐标系：GPS 设备与本 App 内部用 WGS-84；国内地图 App 显示 / 复制的坐标多为加偏后的 GCJ-02（高德、腾讯）或 BD-09（百度）
enum CoordinateDatum: String, CaseIterable, Identifiable {
    case wgs84, gcj02, bd09
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wgs84: return "WGS-84"
        case .gcj02: return "GCJ-02"
        case .bd09: return "BD-09"
        }
    }
    var hint: String {
        switch self {
        case .wgs84: return "GPS 设备、手表、两步路 / 六只脚导出的轨迹、Google 地球、国外地图"
        case .gcj02: return "高德、腾讯地图里复制的坐标"
        case .bd09: return "百度地图里复制的坐标"
        }
    }
}

/// 手动输入的坐标解析：支持
/// - 十进制度：`39.9042, 116.4074`、`39.9042 116.4074`、`-33.86,151.21`
/// - 带方向：`39.9042N 116.4074E`、`N39.9042 E116.4074`、`北纬39.9042 东经116.4074`
/// - 度分秒：`39°54'15"N 116°24'27"E`、`39度54分15秒 116度24分27秒`
/// - 度分：`N39 54.25 E116 24.45`、`39°54.25' 116°24.45'`
/// - 高德等"经度,纬度"顺序：第一个数超过 90 时自动交换
enum CoordinateInput {
    struct Parsed: Equatable {
        var lat: Double
        var lon: Double
        /// 输入是"经度在前"，已自动交换
        var swapped = false
        /// 没有方向字母、两个数都不超过 90：无法判断哪个是纬度，按"纬度在前"处理，需要用户确认
        var ambiguous = false
    }

    /// 解析失败一律返回 nil（宁可让用户改，也不要静默地放到错误的位置）
    static func parse(_ raw: String) -> Parsed? {
        var t = raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let replacements: [(String, String)] = [
            ("，", ","), ("；", ","), (";", ","), ("、", ","),
            ("º", "°"), ("˚", "°"), ("度", "°"), ("′", "'"), ("’", "'"), ("‘", "'"), ("分", "'"),
            ("″", "\""), ("”", "\""), ("“", "\""), ("''", "\""), ("秒", "\""),
            ("北纬", "N"), ("北緯", "N"), ("南纬", "S"), ("南緯", "S"), ("东经", "E"), ("東經", "E"), ("西经", "W"), ("西經", "W"),
            ("−", "-"), ("+", ""),
        ]
        for (a, b) in replacements { t = t.replacingOccurrences(of: a, with: b) }
        // 只允许数字、小数点、负号、空白、逗号、度分秒符号和方向字母；"海拔 50""第3点""15:30" 之类一律拒绝
        guard !t.isEmpty, t.allSatisfy({ "0123456789.-, \t°'\"NSEW".contains($0) }) else { return nil }

        let letters = t.filter { "NSEW".contains($0) }
        if !letters.isEmpty {
            guard letters.count == 2,
                  letters.contains(where: { "NS".contains($0) }), letters.contains(where: { "EW".contains($0) }) else { return nil }
            let chars = Array(t)
            let segs: [String]
            if "NSEW".contains(chars.first!) {
                // 前缀：N39.9 E116.4
                guard let i = chars.indices.dropFirst().first(where: { "NSEW".contains(chars[$0]) }) else { return nil }
                segs = [String(chars[..<i]), String(chars[i...])]
            } else if "NSEW".contains(chars.last!) {
                // 后缀：39.9N 116.4E
                guard let i = chars.indices.first(where: { "NSEW".contains(chars[$0]) }), i < chars.count - 1 else { return nil }
                segs = [String(chars[...i]), String(chars[(i + 1)...])]
            } else { return nil }
            var lat: Double?, lon: Double?
            for seg in segs {
                let seg = seg.replacingOccurrences(of: ",", with: " ")
                guard let h = seg.first(where: { "NSEW".contains($0) }),
                      !seg.contains("-"),                       // 已经有方向字母，再带负号容易两次取反，拒绝
                      let v = component(seg.filter { !"NSEW".contains($0) }) else { return nil }
                switch h {
                case "N": lat = v
                case "S": lat = -v
                case "E": lon = v
                default: lon = -v
                }
            }
            guard let lat, let lon else { return nil }
            return valid(Parsed(lat: lat, lon: lon))
        }

        // 没有方向字母
        var pair: (Double, Double)?
        if t.contains(",") {
            // 必须正好两段；"39,9 116,4"（逗号当小数点）会切出三段，拒绝
            let parts = t.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, let a = component(parts[0]), let b = component(parts[1]) else { return nil }
            pair = (a, b)
        } else if t.contains("°") || t.contains("'") || t.contains("\"") {
            // 39°54'15" 116°24'27"：在第二个数的"度"开始处切开
            let re = try! NSRegularExpression(pattern: #"-?\d+(?:\.\d+)?\s*°"#)
            let ns = t as NSString
            let ms = re.matches(in: t, range: NSRange(location: 0, length: ns.length))
            guard ms.count == 2, let a = component(ns.substring(to: ms[1].range.location)),
                  let b = component(ns.substring(from: ms[1].range.location)) else { return nil }
            pair = (a, b)
        } else {
            let tokens = t.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            switch tokens.count {
            case 2, 4, 6:
                let half = tokens.count / 2
                guard let a = component(tokens[..<half].joined(separator: " ")),
                      let b = component(tokens[half...].joined(separator: " ")) else { return nil }
                pair = (a, b)
            default: return nil
            }
        }
        guard let (a, b) = pair else { return nil }
        // 经度在前（高德"116.39,39.90"）
        if abs(a) > 90, abs(b) <= 90 { return valid(Parsed(lat: b, lon: a, swapped: true)) }
        return valid(Parsed(lat: a, lon: b, ambiguous: abs(a) <= 90 && abs(b) <= 90 && abs(b) > 0 && abs(a) != abs(b)))
    }

    /// 一个坐标分量："度"、"度 分"或"度 分 秒"；只有最后一项可以带小数；负号只能在最前面
    static func component(_ s: String) -> Double? {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        let negative = trimmed.hasPrefix("-")
        let body = negative ? String(trimmed.dropFirst()) : trimmed
        guard !body.contains("-") else { return nil }
        let re = try! NSRegularExpression(pattern: #"\d+(?:\.\d+)?"#)
        let ns = body as NSString
        let ms = re.matches(in: body, range: NSRange(location: 0, length: ns.length))
        // 除了数字和度分秒符号、空白以外不能有别的
        let rest = re.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        guard !ms.isEmpty, ms.count <= 3, rest.allSatisfy({ " \t°'\"".contains($0) }) else { return nil }
        let parts = ms.map { ns.substring(with: $0.range) }
        guard parts.dropLast().allSatisfy({ !$0.contains(".") }) else { return nil }   // 39.5 30 这种不合法
        let n = parts.compactMap(Double.init)
        let d = n[0], m = n.count > 1 ? n[1] : 0, sec = n.count > 2 ? n[2] : 0
        guard m < 60, sec < 60 else { return nil }
        let v = d + m / 60 + sec / 3600
        return negative ? -v : v
    }

    private static func valid(_ p: Parsed) -> Parsed? {
        guard p.lat.isFinite, p.lon.isFinite, abs(p.lat) <= 90, abs(p.lon) <= 180 else { return nil }
        return p
    }

    // MARK: 坐标系转换（公开的 GCJ-02 / BD-09 近似算法，误差约 1–2 米）

    /// 转成 WGS-84
    static func toWGS84(lat: Double, lon: Double, from datum: CoordinateDatum) -> (lat: Double, lon: Double) {
        switch datum {
        case .wgs84: return (lat, lon)
        case .gcj02: return gcjToWGS(lat, lon)
        case .bd09:
            let g = bdToGCJ(lat, lon)
            return gcjToWGS(g.lat, g.lon)
        }
    }

    /// 中国境外不加偏
    static func outOfChina(_ lat: Double, _ lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    static func wgsToGCJ(_ lat: Double, _ lon: Double) -> (lat: Double, lon: Double) {
        guard !outOfChina(lat, lon) else { return (lat, lon) }
        let a = 6378245.0, ee = 0.00669342162296594323
        var dLat = transformLat(lon - 105, lat - 35)
        var dLon = transformLon(lon - 105, lat - 35)
        let radLat = lat / 180 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = magic.squareRoot()
        dLat = (dLat * 180) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180) / (a / sqrtMagic * cos(radLat) * .pi)
        return (lat + dLat, lon + dLon)
    }

    /// GCJ-02 → WGS-84：反复迭代逼近（偏移量随位置变化很慢，几次即可收敛到厘米级）
    static func gcjToWGS(_ lat: Double, _ lon: Double) -> (lat: Double, lon: Double) {
        guard !outOfChina(lat, lon) else { return (lat, lon) }
        var w = (lat: lat, lon: lon)
        for _ in 0..<6 {
            let g = wgsToGCJ(w.lat, w.lon)
            w = (w.lat - (g.lat - lat), w.lon - (g.lon - lon))
        }
        return w
    }

    static func bdToGCJ(_ lat: Double, _ lon: Double) -> (lat: Double, lon: Double) {
        let xPi = Double.pi * 3000 / 180
        let x = lon - 0.0065, y = lat - 0.006
        let z = (x * x + y * y).squareRoot() - 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) - 0.000003 * cos(x * xPi)
        return (z * sin(theta), z * cos(theta))
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var r = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * abs(x).squareRoot()
        r += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        r += (20 * sin(y * .pi) + 40 * sin(y / 3 * .pi)) * 2 / 3
        r += (160 * sin(y / 12 * .pi) + 320 * sin(y * .pi / 30)) * 2 / 3
        return r
    }

    private static func transformLon(_ x: Double, _ y: Double) -> Double {
        var r = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * abs(x).squareRoot()
        r += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        r += (20 * sin(x * .pi) + 40 * sin(x / 3 * .pi)) * 2 / 3
        r += (150 * sin(x / 12 * .pi) + 300 * sin(x / 30 * .pi)) * 2 / 3
        return r
    }
}
