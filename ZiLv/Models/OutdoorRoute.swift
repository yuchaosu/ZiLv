import Foundation
import SwiftData

/// 保存的户外路线：自己规划、从文件导入、从「健康」导入，或由一次户外记录另存
@Model
final class OutdoorRoute {
    enum Source: String, CaseIterable { case planned, imported, health, recorded
        var title: String {
            switch self {
            case .planned: return "规划"
            case .imported: return "导入"
            case .health: return "健康"
            case .recorded: return "记录"
            }
        }
    }

    var uid: String = UUID().uuidString
    var name: String
    var createdAt: Date = Date.now
    var lastUsedAt: Date?
    var modeRaw: String = RouteMode.oneWay.rawValue
    var sourceRaw: String = Source.planned.rawValue
    /// 一趟的路径（[GeoPoint] JSON；往返 / 环线在使用时展开）
    var pathData: Data = Data()
    /// 规划时点选的途经点（便于再编辑）
    var waypointsData: Data?
    /// 默认运动（动作库名称）
    var activityName: String = "徒步登山"
    var distanceM: Double = 0
    var ascentM: Double = 0
    var descentM: Double = 0
    var note: String = ""
    /// 从「健康」导入时那次体能训练的 UUID（避免重复导入；旧数据 / 其他来源为 nil）
    var healthWorkoutID: String?

    init(name: String, path: [GeoPoint], mode: RouteMode, source: Source, waypoints: [GeoPoint] = [], activityName: String = "徒步登山") {
        self.name = name
        self.modeRaw = mode.rawValue
        self.sourceRaw = source.rawValue
        self.activityName = activityName
        self.path = path
        if !waypoints.isEmpty { self.waypointsData = try? JSONEncoder().encode(waypoints) }
    }

    var mode: RouteMode {
        get { RouteMode(rawValue: modeRaw) ?? .oneWay }
        set { modeRaw = newValue.rawValue }
    }
    var source: Source { Source(rawValue: sourceRaw) ?? .planned }

    var path: [GeoPoint] {
        get { (try? JSONDecoder().decode([GeoPoint].self, from: pathData)) ?? [] }
        set {
            pathData = (try? JSONEncoder().encode(newValue)) ?? Data()
            recomputeStats(newValue)
        }
    }

    var waypoints: [GeoPoint] {
        waypointsData.flatMap { try? JSONDecoder().decode([GeoPoint].self, from: $0) } ?? []
    }

    func recomputeStats(_ p: [GeoPoint]? = nil) {
        let pts = p ?? path
        distanceM = GeoMath.length(pts)
        let c = GeoMath.elevationChange(pts.compactMap(\.ele))
        ascentM = c.up
        descentM = c.down
    }

    /// 按走法展开后的完整路径
    var expanded: (points: [GeoPoint], turnaround: Int?) { GeoMath.expand(path, mode: mode) }

    /// 按走法计算的总距离、爬升、下降
    var totals: (distance: Double, ascent: Double, descent: Double) {
        switch mode {
        case .oneWay: return (distanceM, ascentM, descentM)
        case .outAndBack: return (distanceM * 2, ascentM + descentM, descentM + ascentM)
        case .loop:
            let p = path
            let closing = (p.first != nil && p.last != nil) ? GeoMath.distance(p.first!, p.last!) : 0
            return (distanceM + (closing > 5 ? closing : 0), ascentM, descentM)
        }
    }

    var hasElevation: Bool { path.filter { $0.ele != nil }.count * 5 >= path.count * 4 }

    /// 发给手表：展开并抽稀到 600 个点以内
    func watchPayload(activityRaw: UInt) -> OutdoorRoutePayload {
        let e = GeoMath.expand(GeoMath.resample(path, maxPoints: mode == .outAndBack ? 300 : 600), mode: mode)
        let t = totals
        return OutdoorRoutePayload(id: uid, name: name, mode: mode, points: e.points, distanceM: t.distance,
                                   ascentM: t.ascent, descentM: t.descent, turnaroundIndex: e.turnaround, activityRaw: activityRaw)
    }
}

/// 判断两条轨迹是不是同一条路线（重复导入同一个文件 / 同一次训练）：
/// 起点、终点都在几十米内，点数和长度也基本一致
enum RouteDedupe {
    /// 起终点容差（米）
    static let endpointTolerance: Double = 30
    /// 点数容差：相差不超过 2% 或 3 个点
    static func sameCount(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= max(3, Int(Double(max(a, b)) * 0.02)) }
    /// 长度容差：相差不超过 2% 或 50 米
    static func sameLength(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= max(50, max(a, b) * 0.02) }

    static func isSame(_ a: [GeoPoint], _ b: [GeoPoint]) -> Bool {
        guard let a0 = a.first, let a1 = a.last, let b0 = b.first, let b1 = b.last else { return false }
        return GeoMath.distance(a0, b0) <= endpointTolerance
            && GeoMath.distance(a1, b1) <= endpointTolerance
            && sameCount(a.count, b.count)
            && sameLength(GeoMath.length(a), GeoMath.length(b))
    }

    /// 已有路线里和这条轨迹相同的一条
    static func existing(_ points: [GeoPoint], in routes: [OutdoorRoute]) -> OutdoorRoute? {
        routes.first { isSame($0.path, points) }
    }

    /// 去掉和已有路线（以及同一批里前面的）相同的轨迹；返回留下的和跳过的条数
    static func filterNew(_ imported: [ImportedRoute], existing: [[GeoPoint]]) -> (kept: [ImportedRoute], skipped: Int) {
        var seen = existing
        var kept: [ImportedRoute] = []
        for r in imported {
            if seen.contains(where: { isSame($0, r.points) }) { continue }
            seen.append(r.points)
            kept.append(r)
        }
        return (kept, imported.count - kept.count)
    }
}
