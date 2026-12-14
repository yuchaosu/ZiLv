import Foundation

/// 地理点：经纬度（WGS-84）、海拔（米，可无）、时间（轨迹点才有）
struct GeoPoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
    var ele: Double?
    var time: Date?

    init(lat: Double, lon: Double, ele: Double? = nil, time: Date? = nil) {
        self.lat = lat; self.lon = lon; self.ele = ele; self.time = time
    }

    var isValid: Bool { (-90...90).contains(lat) && (-180...180).contains(lon) && !(lat == 0 && lon == 0) }
}

/// 路线走法
enum RouteMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case oneWay, outAndBack, loop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .oneWay: return "单程"
        case .outAndBack: return "往返"
        case .loop: return "环线"
        }
    }
    var symbol: String {
        switch self {
        case .oneWay: return "arrow.right"
        case .outAndBack: return "arrow.left.arrow.right"
        case .loop: return "arrow.triangle.2.circlepath"
        }
    }
}

/// 发给手表的路线（已按走法展开、已抽稀）
struct OutdoorRoutePayload: Codable, Identifiable, Hashable, Sendable {
    static let userInfoKey = "outdoorRoute"
    static let removeKey = "outdoorRouteRemove"

    var id: String
    var name: String
    var mode: RouteMode
    /// 完整要走的路径（往返已包含回程，环线已闭合）
    var points: [GeoPoint]
    var distanceM: Double
    var ascentM: Double
    var descentM: Double
    /// 往返路线的折返点在 points 中的下标
    var turnaroundIndex: Int?
    var activityRaw: UInt
}

/// 手表户外训练的结果（和力量训练走同一个待同步队列）
struct WatchOutdoorResult: Codable, Identifiable, Sendable {
    static let messageKey = "outdoorResult"

    var id: String { uid }
    var uid: String
    var activityName: String
    var routeID: String?
    var routeName: String?
    var start: Date
    var end: Date
    var movingSeconds: Double
    var distanceM: Double
    var ascentM: Double
    var descentM: Double
    var activeEnergyKcal: Double
    var averageHeartRate: Double?
    var track: [GeoPoint]
    var healthWorkoutID: String?
    /// 室内 / 户外（旧版本没有 = nil，按户外）
    var indoor: Bool? = nil
    /// 距离来源（nil = 没有距离 / 旧版本按 GPS）
    var distanceSource: DistanceSource? = nil
    /// 用户改了距离时，手表原来估算 / GPS 的距离（米），留作参考
    var autoDistanceM: Double? = nil
    /// 结束时选填的其他项（CardioField.rawValue → 数值；没填的不在里面）
    var extras: [String: Double]? = nil
    /// HKWorkoutActivityType 原始值（旧版本没有）
    var activityRaw: UInt? = nil
    /// 变体（「室内」「户外」「越野」；只有一种做法 / 旧版本 = nil）
    var variant: String? = nil
    /// 游泳的汇总（趟数、划水、泳姿、配速、SWOLF；不是游泳 = nil）
    var swim: SwimSummary? = nil
}

/// 路线上的位置
struct RouteProgress: Equatable, Sendable {
    /// 沿路线已走距离（米）
    var along: Double
    /// 离路线的距离（米）
    var offset: Double
    /// 所在线段起点下标
    var index: Int
}

enum GeoMath {
    static let earthRadius = 6_371_000.0

    /// 两点间大圆距离（米）
    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let φ1 = a.lat * .pi / 180, φ2 = b.lat * .pi / 180
        let dφ = φ2 - φ1, dλ = (b.lon - a.lon) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// 每个点距起点的累计距离
    static func cumulative(_ pts: [GeoPoint]) -> [Double] {
        var out = [Double](repeating: 0, count: pts.count)
        for i in pts.indices.dropFirst() { out[i] = out[i - 1] + distance(pts[i - 1], pts[i]) }
        return out
    }

    static func length(_ pts: [GeoPoint]) -> Double { cumulative(pts).last ?? 0 }

    /// 累计爬升 / 下降：只在变化超过阈值时才计入，过滤 GPS 和气压计的抖动
    static func elevationChange(_ eles: [Double], threshold: Double = 3) -> (up: Double, down: Double) {
        guard var ref = eles.first(where: { $0.isFinite }) else { return (0, 0) }
        var up = 0.0, down = 0.0
        for e in eles where e.isFinite {
            let d = e - ref
            if d >= threshold { up += d; ref = e } else if d <= -threshold { down -= d; ref = e }
        }
        return (up, down)
    }

    /// 起终点相距很近（200 米内，或不到全长 5%）视为环线
    static func looksLikeLoop(_ pts: [GeoPoint]) -> Bool {
        guard pts.count > 3, let a = pts.first, let b = pts.last else { return false }
        let gap = distance(a, b)
        return gap < 200 || gap < length(pts) * 0.05
    }

    /// 按走法展开：往返 = 去程 + 原路返回；环线 = 闭合到起点
    static func expand(_ path: [GeoPoint], mode: RouteMode) -> (points: [GeoPoint], turnaround: Int?) {
        guard path.count > 1 else { return (path, nil) }
        switch mode {
        case .oneWay:
            return (path, nil)
        case .outAndBack:
            return (path + path.reversed().dropFirst(), path.count - 1)
        case .loop:
            if let a = path.first, let b = path.last, distance(a, b) > 5 { return (path + [a], nil) }
            return (path, nil)
        }
    }

    /// 点到路线的投影。hint 是上次所在线段、fromAlong 是上次进度：往返路线去程和回程重叠，
    /// 距离差不多的线段里，选紧接着上次进度往前的那一段（不会跳到回程，也不会退回去程）。
    static func project(_ p: GeoPoint, onto path: [GeoPoint], cumulative cum: [Double],
                        hint: Int? = nil, fromAlong: Double? = nil) -> RouteProgress? {
        guard path.count > 1, cum.count == path.count else { return nil }
        func candidates(in range: Range<Int>) -> [RouteProgress] {
            let k = cos(p.lat * .pi / 180)
            return range.compactMap { i -> RouteProgress? in
                guard i + 1 < path.count else { return nil }
                let a = path[i], b = path[i + 1]
                // 局部平面近似（米）
                let ax = (a.lon - p.lon) * k * 111_320, ay = (a.lat - p.lat) * 110_540
                let bx = (b.lon - p.lon) * k * 111_320, by = (b.lat - p.lat) * 110_540
                let dx = bx - ax, dy = by - ay
                let len2 = dx * dx + dy * dy
                let t = len2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / len2)) : 0
                let cx = ax + t * dx, cy = ay + t * dy
                return RouteProgress(along: cum[i] + t * (cum[i + 1] - cum[i]), offset: sqrt(cx * cx + cy * cy), index: i)
            }
        }
        func pick(_ list: [RouteProgress]) -> RouteProgress? {
            guard let nearest = list.min(by: { $0.offset < $1.offset }) else { return nil }
            guard let from = fromAlong else { return nearest }
            let close = list.filter { $0.offset <= nearest.offset + 15 && $0.along >= from - 25 }
            return close.min(by: { $0.along < $1.along }) ?? nearest
        }
        if let hint {
            let lo = max(0, hint - 3), hi = min(path.count - 1, hint + 80)
            if lo < hi, let r = pick(candidates(in: lo..<hi)), r.offset < 60 { return r }
        }
        return pick(candidates(in: 0..<(path.count - 1)))
    }

    /// 按距离均匀抽稀到最多 maxPoints 个点（保留首尾）
    static func resample(_ pts: [GeoPoint], maxPoints: Int) -> [GeoPoint] {
        guard pts.count > maxPoints, maxPoints >= 2 else { return pts }
        let cum = cumulative(pts)
        let total = cum.last ?? 0
        guard total > 0 else { return [pts.first!, pts.last!] }
        var out: [GeoPoint] = []
        var j = 0
        for k in 0..<maxPoints {
            let target = total * Double(k) / Double(maxPoints - 1)
            while j < pts.count - 2 && cum[j + 1] < target { j += 1 }
            out.append(pts[j + (cum[j + 1] - target < target - cum[j] ? 1 : 0)])
        }
        return out
    }

    /// 预计用时（小时）：平路按速度计算，每爬升 600 米加 1 小时、每下降 1000 米加 0.5 小时
    static func estimatedHours(distanceM: Double, ascentM: Double, descentM: Double = 0, speedKmh: Double = 4.5) -> Double {
        guard speedKmh > 0 else { return 0 }
        return distanceM / 1000 / speedKmh + ascentM / 600 + descentM / 2000
    }

    /// 坡度修正后的额外消耗（千卡）：克服重力做功，肌肉效率约 25%
    static func climbKcal(ascentM: Double, weightKg: Double) -> Double {
        max(0, ascentM) * weightKg * 9.81 / 0.25 / 4184
    }

    /// 速度（米/秒）→ 配速文字「分'秒"/公里」
    static func paceText(metersPerSecond v: Double) -> String {
        guard v > 0.3 else { return "--" }
        let s = Int((1000 / v).rounded())
        return "\(s / 60)'\(String(format: "%02d", s % 60))\""
    }

    static func distanceText(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.2f 公里", m / 1000) : "\(Int(m.rounded())) 米"
    }
}

/// 计划路线 + 实时位置 → 进度、剩余、偏离、折返提醒（手机和手表共用）
struct RouteTracker: Sendable {
    let points: [GeoPoint]
    let cumulative: [Double]
    let turnaroundIndex: Int?
    /// 偏离多远算偏离路线（米）
    var offRouteThreshold: Double = 50
    private(set) var last: RouteProgress?
    private(set) var reachedTurnaround = false

    init(points: [GeoPoint], turnaroundIndex: Int? = nil) {
        self.points = points
        self.cumulative = GeoMath.cumulative(points)
        self.turnaroundIndex = turnaroundIndex
    }

    var total: Double { cumulative.last ?? 0 }

    enum Event: Equatable { case offRoute(Double), backOnRoute, turnaround, finished }

    /// 更新位置，返回需要提醒的事件
    mutating func update(_ p: GeoPoint) -> [Event] {
        guard let r = GeoMath.project(p, onto: points, cumulative: cumulative, hint: last?.index, fromAlong: last?.along) else { return [] }
        var events: [Event] = []
        let wasOff = (last?.offset ?? 0) > offRouteThreshold
        let isOff = r.offset > offRouteThreshold
        if isOff && !wasOff { events.append(.offRoute(r.offset)) }
        if !isOff && wasOff { events.append(.backOnRoute) }
        // 进度只往前走（GPS 抖动不回退）
        var progress = r
        if let last, r.along < last.along, !isOff { progress.along = max(r.along, last.along - 20) }
        if let t = turnaroundIndex, !reachedTurnaround, !isOff, progress.along >= cumulative[t] - 30 {
            reachedTurnaround = true
            events.append(.turnaround)
        }
        if (last?.along ?? 0) < total - 30, progress.along >= total - 30, !isOff { events.append(.finished) }
        last = progress
        return events
    }

    /// 路线在某距离处的海拔（线性插值；路线没有海拔时为 nil）
    func elevation(at along: Double) -> Double? {
        guard let i = cumulative.lastIndex(where: { $0 <= along }) else { return points.first?.ele }
        guard i + 1 < points.count else { return points[i].ele }
        guard let a = points[i].ele, let b = points[i + 1].ele else { return points[i].ele ?? points[i + 1].ele }
        let span = cumulative[i + 1] - cumulative[i]
        return span > 0 ? a + (b - a) * (along - cumulative[i]) / span : a
    }

    /// 当前位置在路线上的海拔
    var currentElevation: Double? { last.flatMap { elevation(at: $0.along) } }

    var fraction: Double { total > 0 ? min(1, max(0, (last?.along ?? 0) / total)) : 0 }
    var remaining: Double { max(0, total - (last?.along ?? 0)) }
    var isOffRoute: Bool { (last?.offset ?? 0) > offRouteThreshold }
}

/// 卫星定位信号（iPhone / Apple Watch 自动组合 GPS、北斗、GLONASS、Galileo、QZSS；App 只能拿到定位精度）
enum SatelliteSignal: Int, Sendable {
    case none, weak, fair, strong

    /// accuracy：水平精度（米，负数表示无效）；lastFix：最近一次定位时间
    static func from(accuracy: Double?, lastFix: Date?, now: Date = .now) -> SatelliteSignal {
        guard let a = accuracy, a >= 0, let t = lastFix, now.timeIntervalSince(t) < 20 else { return .none }
        if a <= 10 { return .strong }
        if a <= 30 { return .fair }
        return .weak
    }

    var title: String {
        switch self {
        case .none: return "无定位信号"
        case .weak: return "定位信号弱"
        case .fair: return "定位信号中等"
        case .strong: return "定位信号强"
        }
    }
    /// 信号格（0–1）
    var bars: Double { Double(rawValue) / 3 }
}
