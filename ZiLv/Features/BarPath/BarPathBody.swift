import Foundation
import CoreGraphics

// MARK: - 人体姿态与重心：纯计算部分（不依赖 Vision，便于单元测试）
//
// 坐标约定：与器械轨迹相同，归一化显示坐标（左上为原点，x 向右、y 向下）。
// x、y 分别相对画面宽、高归一化，不是等比例的；但加权平均、线段插值都是仿射运算，结果与像素坐标下一致。
// 需要长度（厘米 / 像素）时再乘以画面尺寸换算。

/// 用到的人体关节（Vision VNHumanBodyPoseObservation 的子集）
enum PoseJoint: Int, CaseIterable, Sendable {
    case nose, leftEar, rightEar, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist,
         leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

struct PoseJointPoint: Hashable, Sendable {
    var x: Double
    var y: Double
    /// 识别置信度 0–1
    var c: Double
    var point: CGPoint { CGPoint(x: x, y: y) }
}

/// 一帧的人体姿态。编码为紧凑数组 `[t, x0, y0, c0, x1, y1, c1, …]`，按 PoseJoint 顺序，缺失关节为 0
struct PoseFrame: Codable, Hashable, Sendable {
    var t: Double
    var joints: [PoseJoint: PoseJointPoint]

    /// 关节点置信度下限
    static let minConfidence = 0.3

    init(t: Double, joints: [PoseJoint: PoseJointPoint]) {
        self.t = t; self.joints = joints
    }

    /// 测试 / 构造用：全部关节置信度为 1
    init(t: Double, points: [PoseJoint: CGPoint]) {
        self.t = t
        joints = points.mapValues { PoseJointPoint(x: Double($0.x), y: Double($0.y), c: 1) }
    }

    func point(_ j: PoseJoint, minConfidence: Double = PoseFrame.minConfidence) -> CGPoint? {
        guard let p = joints[j], p.c >= minConfidence else { return nil }
        return p.point
    }

    init(from decoder: Decoder) throws {
        var box = try decoder.unkeyedContainer()
        t = try box.decode(Double.self)
        joints = [:]
        for j in PoseJoint.allCases {
            guard !box.isAtEnd else { break }
            let x = try box.decode(Double.self), y = try box.decode(Double.self), c = try box.decode(Double.self)
            if c > 0 { joints[j] = PoseJointPoint(x: x, y: y, c: c) }
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.unkeyedContainer()
        try box.encode((t * 1000).rounded() / 1000)
        for j in PoseJoint.allCases {
            let p = joints[j] ?? PoseJointPoint(x: 0, y: 0, c: 0)
            // 4 位小数（1080p 下约 0.2 像素）
            for v in [p.x, p.y, p.c] { try box.encode((v * 10_000).rounded() / 10_000) }
        }
    }

    static func encode(_ frames: [PoseFrame]) -> Data {
        frames.isEmpty ? Data() : (try? JSONEncoder().encode(frames)) ?? Data()
    }

    static func decode(_ data: Data) -> [PoseFrame] {
        data.isEmpty ? [] : (try? JSONDecoder().decode([PoseFrame].self, from: data)) ?? []
    }
}

// MARK: - 身体重心

enum BodyCOM {
    /// 节段质量占体重的比例与节段重心位置（从近端关节算起，占节段长度的比例）。
    ///
    /// 数据来源：de Leva P. (1996) Adjustments to Zatsiorsky-Seluyanov's segment inertia parameters.
    /// J Biomech 29(9):1223–1230，表 4（以关节中心为端点）。
    /// - 质量比例分男女；重心位置男女相差很小，这里统一用男性数值。
    /// - 躯干：de Leva 的端点是第 7 颈椎 → 两髋中点，这里用两肩中点代替第 7 颈椎（二维侧面图像里高度接近）。
    /// - 头颈：用两耳中点（缺失时用鼻子）近似头颈重心。
    /// - 手、脚：Vision 不给指尖、脚趾，分别放在手腕、脚踝处（两者合计约 4% 体重，误差有限）。
    struct Fractions: Sendable {
        var head: Double, trunk: Double, upperArm: Double, forearm: Double, hand: Double
        var thigh: Double, shank: Double, foot: Double

        static let male = Fractions(head: 0.0694, trunk: 0.4346, upperArm: 0.0271, forearm: 0.0162, hand: 0.0061,
                                    thigh: 0.1416, shank: 0.0433, foot: 0.0137)
        static let female = Fractions(head: 0.0668, trunk: 0.4257, upperArm: 0.0255, forearm: 0.0138, hand: 0.0056,
                                      thigh: 0.1478, shank: 0.0481, foot: 0.0129)
        /// 合计（应为 1）
        var total: Double { head + trunk + 2 * (upperArm + forearm + hand + thigh + shank + foot) }
    }

    /// 节段重心距近端关节的比例（de Leva 1996，男性）
    static let trunkCOM = 0.4486      // 颈 → 髋
    static let upperArmCOM = 0.5772   // 肩 → 肘
    static let forearmCOM = 0.4574    // 肘 → 腕
    static let thighCOM = 0.4095      // 髋 → 膝
    static let shankCOM = 0.4459      // 膝 → 踝

    /// 识别到的节段至少覆盖这么多体重才给出重心
    static let minMassCoverage = 0.8

    static func fractions(female: Bool) -> Fractions { female ? .female : .male }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ f: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    private static func mid(_ ps: [CGPoint]) -> CGPoint? {
        guard !ps.isEmpty else { return nil }
        return CGPoint(x: ps.map(\.x).reduce(0, +) / Double(ps.count), y: ps.map(\.y).reduce(0, +) / Double(ps.count))
    }

    /// 由二维关节坐标估计身体重心（节段法）。
    /// 侧面拍摄时远侧肢体常被遮挡：某侧关节缺失时用另一侧同名关节代替（两侧在侧视图里大致重合）。
    /// - Returns: 重心坐标与参与计算的质量比例；躯干、大腿、小腿缺失时返回 nil
    static func bodyCOM(_ f: PoseFrame, female: Bool = false) -> (point: CGPoint, coverage: Double)? {
        let m = fractions(female: female)
        /// [左, 右]；某侧缺失时用另一侧代替
        func pair(_ l: PoseJoint, _ r: PoseJoint) -> [CGPoint?] {
            let a = f.point(l), b = f.point(r)
            return [a ?? b, b ?? a]
        }
        let shoulders = pair(.leftShoulder, .rightShoulder)
        let hips = pair(.leftHip, .rightHip)
        let knees = pair(.leftKnee, .rightKnee)
        let ankles = pair(.leftAnkle, .rightAnkle)
        let elbows = pair(.leftElbow, .rightElbow)
        let wrists = pair(.leftWrist, .rightWrist)
        guard let neck = mid([f.point(.leftShoulder), f.point(.rightShoulder)].compactMap { $0 }),
              let pelvis = mid([f.point(.leftHip), f.point(.rightHip)].compactMap { $0 }) else { return nil }

        var parts: [(mass: Double, at: CGPoint)] = [(m.trunk, lerp(neck, pelvis, trunkCOM))]
        if let head = mid([f.point(.leftEar), f.point(.rightEar)].compactMap { $0 }) ?? f.point(.nose) {
            parts.append((m.head, head))
        }
        for side in 0..<2 {
            guard let s = shoulders[side], let h = hips[side] else { continue }
            if let e = elbows[side] {
                parts.append((m.upperArm, lerp(s, e, upperArmCOM)))
                if let w = wrists[side] {
                    parts.append((m.forearm, lerp(e, w, forearmCOM)))
                    parts.append((m.hand, w))
                }
            }
            if let k = knees[side] {
                parts.append((m.thigh, lerp(h, k, thighCOM)))
                if let a = ankles[side] {
                    parts.append((m.shank, lerp(k, a, shankCOM)))
                    parts.append((m.foot, a))
                }
            }
        }
        let mass = parts.map(\.mass).reduce(0, +)
        guard mass >= minMassCoverage * m.total else { return nil }
        let x = parts.map { $0.mass * Double($0.at.x) }.reduce(0, +) / mass
        let y = parts.map { $0.mass * Double($0.at.y) }.reduce(0, +) / mass
        return (CGPoint(x: x, y: y), mass / m.total)
    }

    /// 人 + 杠铃系统重心：按质量加权
    static func combined(body: CGPoint, bodyKg: Double, bar: CGPoint?, barKg: Double) -> CGPoint {
        guard let bar, barKg > 0, bodyKg > 0 else { return body }
        let total = bodyKg + barKg
        return CGPoint(x: (body.x * bodyKg + bar.x * barKg) / total, y: (body.y * bodyKg + bar.y * barKg) / total)
    }

    /// 由人体姿态粗略估计杠铃位置：杠铃深蹲 ≈ 两肩（上背）中点，其他动作和哑铃 / 壶铃 ≈ 两手腕中点。
    /// 与杠铃片中心有固定偏差，跟踪时用可靠帧学到的偏差校正（见 medianOffset）
    static func barEstimate(_ f: PoseFrame, exerciseName: String, implement: BarPathImplement = .barbell) -> CGPoint? {
        if implement == .barbell, LiftPathReport.kind(of: exerciseName) == .squat {
            return mid([f.point(.leftShoulder), f.point(.rightShoulder)].compactMap { $0 })
        }
        return mid([f.point(.leftWrist), f.point(.rightWrist)].compactMap { $0 })
    }

    /// 一组偏差的分量中位数（抗离群）
    static func medianOffset(_ offsets: [CGPoint]) -> CGPoint? {
        guard !offsets.isEmpty else { return nil }
        func med(_ v: [Double]) -> Double { let s = v.sorted(); return s[s.count / 2] }
        return CGPoint(x: med(offsets.map { Double($0.x) }), y: med(offsets.map { Double($0.y) }))
    }

    /// 是否对该动作估计站姿重心（卧推躺着，不适用）
    static func applies(to exerciseName: String) -> Bool { !exerciseName.contains("卧推") }
}

// MARK: - 脚掌中部参考线

enum MidFoot {
    /// 脚掌中部大约在外踝前方「小腿长 × 该比例」处。
    /// 依据：脚长约为身高的 15%，外踝约在脚长 25% 处，脚掌中部在 50% 处 → 约 0.04 × 身高；
    /// 小腿（膝 → 踝）约为身高的 24.6%（Drillis & Contini 1966），0.04 / 0.246 ≈ 0.17。经验值，需要用真实视频校准。
    static let offsetPerShank = 0.17

    /// 脚掌中部竖线的 x（归一化）。取各帧脚踝 x 的中位数（训练中脚不动），再按朝向向前移一点。
    /// - Parameter forwardSign: 「向前」在画面中的 x 方向；未知时返回 nil（无法判断脚尖朝哪边）
    static func line(poses: [PoseFrame], forwardSign: Double?, videoSize: CGSize) -> (ankleX: Double, midfootX: Double)? {
        guard let forwardSign, videoSize.width > 0 else { return nil }
        var ankles: [Double] = [], shanks: [Double] = []
        for f in poses {
            let a = [f.point(.leftAnkle), f.point(.rightAnkle)].compactMap { $0 }
            guard !a.isEmpty else { continue }
            ankles.append(a.map { Double($0.x) }.reduce(0, +) / Double(a.count))
            for (k, an) in [(PoseJoint.leftKnee, PoseJoint.leftAnkle), (.rightKnee, .rightAnkle)] {
                if let kp = f.point(k), let ap = f.point(an) {
                    let dx = Double(kp.x - ap.x) * videoSize.width, dy = Double(kp.y - ap.y) * videoSize.height
                    shanks.append((dx * dx + dy * dy).squareRoot())
                }
            }
        }
        guard ankles.count >= 3 else { return nil }
        let ankle = ankles.sorted()[ankles.count / 2]
        let shank = shanks.isEmpty ? 0 : shanks.sorted()[shanks.count / 2]
        return (ankle, ankle + forwardSign * offsetPerShank * shank / videoSize.width)
    }
}

// MARK: - 重心轨迹与每次动作的指标

struct COMSample: Hashable, Sendable {
    var t: Double
    /// 归一化显示坐标
    var x: Double
    var y: Double
    var point: CGPoint { CGPoint(x: x, y: y) }
}

/// 每次动作的身体相关指标（单位与器械轨迹相同：已标定为米，否则为像素；正 = 向前）
struct BodyRepMetrics: Hashable, Sendable {
    var barToMidfoot: Double
    var barToMidfootMax: Double
    var comToMidfoot: Double?
    var comToMidfootMax: Double?
}

/// 视频的人体分析结果：朝向、躯干前倾、重心轨迹、脚掌中部参考线、每次动作的指标
struct BarPathBodyAnalysis: Sendable {
    var pose = BarPathPose.Result()
    /// 系统重心（人 + 杠铃）轨迹，已应用手工调整
    var com: [COMSample] = []
    /// 未调整的重心轨迹（调整界面用来计算偏移）
    var comBase: [COMSample] = []
    var ankleX: Double?
    var midfootX: Double?
    var reps: [Int: BodyRepMetrics] = [:]

    /// 两个姿态帧之间超过该间隔（秒）就不插值
    static let maxGap = 0.4

    /// - Parameters:
    ///   - barAt: 某时刻的杠铃位置（归一化，已调整）
    ///   - xUnit: 归一化 x → 物理单位（米或像素）的比例
    static func compute(analysis: BarPathMetrics.Result, poses: [PoseFrame], exerciseName: String, videoSize: CGSize,
                        xUnit: Double, bodyKg: Double, barKg: Double, female: Bool,
                        comKeys: [AdjustKeyframe]) -> BarPathBodyAnalysis {
        var out = BarPathBodyAnalysis()
        guard !poses.isEmpty else { return out }
        let sorted = poses.sorted { $0.t < $1.t }
        let bottoms = analysis.reps.map { (rep: $0.index, t: $0.concentricStart) }
        out.pose = BarPathPose.derive(poses: sorted, bottoms: bottoms, videoSize: videoSize,
                                      torso: BarPathPose.applies(to: exerciseName))
        guard BodyCOM.applies(to: exerciseName) else { return out }

        // 重心轨迹：逐帧节段法 + 杠铃，再做轻度时间平滑
        var raw: [COMSample] = []
        for f in sorted {
            guard let body = BodyCOM.bodyCOM(f, female: female)?.point else { continue }
            let bar = barPosition(analysis, at: f.t)
            let c = BodyCOM.combined(body: body, bodyKg: bodyKg, bar: bar, barKg: barKg)
            raw.append(COMSample(t: f.t, x: c.x, y: c.y))
        }
        if raw.count >= 3 {
            let t = raw.map(\.t)
            let xs = BarPathMetrics.movingAverage(raw.map(\.x), times: t, halfWindow: 0.1)
            let ys = BarPathMetrics.movingAverage(raw.map(\.y), times: t, halfWindow: 0.1)
            raw = t.indices.map { COMSample(t: t[$0], x: xs[$0], y: ys[$0]) }
        }
        out.comBase = raw
        out.com = raw.map { s in
            let o = BarPathAdjustments.offset(at: s.t, keys: comKeys)
            return COMSample(t: s.t, x: s.x + o.dx, y: s.y + o.dy)
        }

        if let line = MidFoot.line(poses: sorted, forwardSign: out.pose.forwardSign, videoSize: videoSize),
           let sign = out.pose.forwardSign {
            out.ankleX = line.ankleX
            out.midfootX = line.midfootX
            out.reps = repMetrics(analysis: analysis, com: out.com, midfootX: line.midfootX,
                                  forwardSign: sign, xUnit: xUnit)
        }
        return out
    }

    /// 每次动作：最低点（向心开始）以及整次动作中偏离最大时，杠铃 / 重心相对脚掌中部竖线的水平位置
    static func repMetrics(analysis: BarPathMetrics.Result, com: [COMSample], midfootX: Double,
                           forwardSign: Double, xUnit: Double) -> [Int: BodyRepMetrics] {
        var out: [Int: BodyRepMetrics] = [:]
        func signedMax(_ v: [Double]) -> Double? { v.max { abs($0) < abs($1) } }
        for r in analysis.reps {
            let span = analysis.samples.filter { $0.t >= r.start && $0.t <= r.end }
            guard let bottomBar = barPosition(analysis, at: r.concentricStart),
                  let barMax = signedMax(span.map { forwardSign * ($0.nx - midfootX) * xUnit }) else { continue }
            let comSpan = com.filter { $0.t >= r.start && $0.t <= r.end }
            let comBottom = value(at: r.concentricStart, in: com)
            out[r.index] = BodyRepMetrics(
                barToMidfoot: forwardSign * (Double(bottomBar.x) - midfootX) * xUnit,
                barToMidfootMax: barMax,
                comToMidfoot: comBottom.map { forwardSign * (Double($0.x) - midfootX) * xUnit },
                comToMidfootMax: signedMax(comSpan.map { forwardSign * ($0.x - midfootX) * xUnit }))
        }
        return out
    }

    /// 平滑后的杠铃位置（归一化），线性插值
    static func barPosition(_ analysis: BarPathMetrics.Result, at t: Double) -> CGPoint? {
        let s = analysis.samples
        guard let first = s.first, let last = s.last, t >= first.t - 0.05, t <= last.t + 0.05 else { return nil }
        guard let i = s.firstIndex(where: { $0.t >= t }) else { return CGPoint(x: last.nx, y: last.ny) }
        if i == 0 { return CGPoint(x: first.nx, y: first.ny) }
        let a = s[i - 1], b = s[i]
        let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
        return CGPoint(x: a.nx + (b.nx - a.nx) * f, y: a.ny + (b.ny - a.ny) * f)
    }

    /// 重心轨迹在 t 时的值（线性插值；离最近的帧太远返回 nil）
    static func value(at t: Double, in series: [COMSample]) -> CGPoint? {
        guard let first = series.first, let last = series.last else { return nil }
        if t <= first.t { return t >= first.t - maxGap / 2 ? first.point : nil }
        if t >= last.t { return t <= last.t + maxGap / 2 ? last.point : nil }
        guard let i = series.firstIndex(where: { $0.t >= t }), i > 0 else { return first.point }
        let a = series[i - 1], b = series[i]
        guard b.t - a.t <= maxGap else { return nil }
        let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }
}

// MARK: - 手工调整

/// 一个调整关键帧：在 t 时把位置平移 (dx, dy)（归一化显示坐标）
struct AdjustKeyframe: Codable, Hashable, Sendable {
    var t: Double
    var dx: Double
    var dy: Double
}

/// 用户对杠铃位置和重心的手工修正。关键帧之间的平移量按时间线性插值，第一个之前 / 最后一个之后保持不变：
/// 只调一帧 = 整体平移；在每次最低点各调一次 = 分段修正。
struct BarPathAdjustments: Codable, Hashable, Sendable {
    var bar: [AdjustKeyframe] = []
    var com: [AdjustKeyframe] = []

    enum Target: Sendable { case bar, com }

    /// 同一时刻（相差不超过该秒数）的关键帧视为同一个
    static let sameFrame = 0.02

    var isEmpty: Bool { bar.isEmpty && com.isEmpty }

    static func offset(at t: Double, keys: [AdjustKeyframe]) -> (dx: Double, dy: Double) {
        guard let first = keys.first, let last = keys.last else { return (0, 0) }
        if t <= first.t { return (first.dx, first.dy) }
        if t >= last.t { return (last.dx, last.dy) }
        let i = keys.firstIndex { $0.t >= t }!
        let a = keys[i - 1], b = keys[i]
        let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
        return (a.dx + (b.dx - a.dx) * f, a.dy + (b.dy - a.dy) * f)
    }

    /// 设置（或替换）一个关键帧，保持按时间排序
    mutating func set(_ target: Target, t: Double, dx: Double, dy: Double) {
        var keys = target == .bar ? bar : com
        keys.removeAll { abs($0.t - t) <= Self.sameFrame }
        keys.append(AdjustKeyframe(t: t, dx: dx, dy: dy))
        keys.sort { $0.t < $1.t }
        if target == .bar { bar = keys } else { com = keys }
    }

    mutating func remove(_ target: Target, near t: Double) {
        if target == .bar { bar.removeAll { abs($0.t - t) <= Self.sameFrame } }
        else { com.removeAll { abs($0.t - t) <= Self.sameFrame } }
    }

    func has(_ target: Target, near t: Double) -> Bool {
        (target == .bar ? bar : com).contains { abs($0.t - t) <= Self.sameFrame }
    }

    /// 对器械轨迹应用调整。关键帧所在的帧由用户确认过，置信度设为 1
    func apply(to points: [BarPathPoint]) -> [BarPathPoint] {
        guard !bar.isEmpty else { return points }
        return points.map { p in
            var q = p
            let o = Self.offset(at: p.t, keys: bar)
            q.x += o.dx; q.y += o.dy
            if bar.contains(where: { abs($0.t - p.t) <= Self.sameFrame }) { q.c = 1 }
            return q
        }
    }

    /// 原始轨迹在 t 时的位置（线性插值）
    static func position(in points: [BarPathPoint], at t: Double) -> CGPoint? {
        guard let first = points.first, let last = points.last else { return nil }
        if t <= first.t { return CGPoint(x: first.x, y: first.y) }
        if t >= last.t { return CGPoint(x: last.x, y: last.y) }
        guard let i = points.firstIndex(where: { $0.t >= t }), i > 0 else { return CGPoint(x: first.x, y: first.y) }
        let a = points[i - 1], b = points[i]
        let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    static func encode(_ a: BarPathAdjustments) -> Data { a.isEmpty ? Data() : (try? JSONEncoder().encode(a)) ?? Data() }
    static func decode(_ data: Data) -> BarPathAdjustments {
        data.isEmpty ? BarPathAdjustments() : (try? JSONDecoder().decode(BarPathAdjustments.self, from: data)) ?? BarPathAdjustments()
    }
}
