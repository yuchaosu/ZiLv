import Foundation

// MARK: - 手表加速度计测量的腕部轨迹（纯计算，不依赖 CoreMotion，iPhone 和手表共用，便于测试）
//
// 思路：
// 1. 手表把 CMDeviceMotion 的 userAcceleration（设备坐标系，单位 g）用姿态旋转到世界坐标系（z 竖直向上，
//    x/y 水平、朝向任意），得到 m/s² 的三轴加速度；
// 2. 重采样、零相位低通去噪；
// 3. 找出静止段（每次动作顶端/底端短暂停顿、开始和结束），静止时速度为零（零速修正 ZUPT），
//    两个静止段之间把积分速度的线性漂移去掉（即去掉常值加速度偏置）；
// 4. 再积分得到位移；竖直方向一次完整往返（起点终点同高）时再做闭合修正；
// 5. 水平两轴做主成分分析：运动最多的水平方向记为「主方向」（深蹲/卧推通常是前后），垂直于它的是「侧向」；
// 6. 在竖直位移上按「上升 ≥ 最小行程」切分每次动作的向心阶段，计算行程、平均/峰值速度、水平偏移。
//
// 局限：测的是手腕，不是杠铃中心；二次积分对误差很敏感，数值是估计值（竖直较可靠，水平只供参考）。

enum WristBarPath {
    static let gravity = 9.80665

    /// 世界坐标系加速度（m/s²，z 向上）
    struct Sample: Sendable, Hashable {
        var t: Double
        var x: Double
        var y: Double
        var z: Double
    }

    /// 3×3 旋转矩阵（与 CMRotationMatrix 同样的 m11…m33 命名）
    struct Rotation: Sendable {
        var m11, m12, m13, m21, m22, m23, m31, m32, m33: Double

        static let identity = Rotation(m11: 1, m12: 0, m13: 0, m21: 0, m22: 1, m23: 0, m31: 0, m32: 0, m33: 1)

        /// R · v
        func apply(_ v: (Double, Double, Double)) -> (Double, Double, Double) {
            (m11 * v.0 + m12 * v.1 + m13 * v.2,
             m21 * v.0 + m22 * v.1 + m23 * v.2,
             m31 * v.0 + m32 * v.1 + m33 * v.2)
        }

        /// Rᵀ · v
        func applyTransposed(_ v: (Double, Double, Double)) -> (Double, Double, Double) {
            (m11 * v.0 + m21 * v.1 + m31 * v.2,
             m12 * v.0 + m22 * v.1 + m32 * v.2,
             m13 * v.0 + m23 * v.1 + m33 * v.2)
        }
    }

    /// 设备坐标系的 userAcceleration（g）→ 世界坐标系加速度（m/s²，z 向上）。
    /// 用同一时刻的重力向量（设备坐标系，g，指向地面）自检旋转方向：
    /// 正确的变换应把重力变成 (0, 0, -1)，取 R 与 Rᵀ 中更接近的一个，避免坐标约定弄反。
    static func worldAcceleration(user: (Double, Double, Double), gravity g: (Double, Double, Double),
                                  rotation r: Rotation) -> (x: Double, y: Double, z: Double) {
        let viaT = r.applyTransposed(g), viaR = r.apply(g)
        let useT = abs(viaT.2 + 1) <= abs(viaR.2 + 1)
        let a = useT ? r.applyTransposed(user) : r.apply(user)
        return (a.0 * gravity, a.1 * gravity, a.2 * gravity)
    }

    // MARK: 结果

    struct Config: Sendable {
        /// 内部处理采样率（Hz）
        var sampleRate: Double = 100
        /// 低通截止频率（Hz）
        var lowPassHz: Double = 6
        /// 加速度幅值低于此值（m/s²）视为静止
        var stillAccel: Double = 0.3
        /// 静止至少持续（秒）
        var stillMinDuration: Double = 0.25
        /// 一次动作的最小竖直行程（米）
        var minROM: Double = 0.1
        /// 静止段在去漂移后的平均速度超过此值（m/s）说明其实是匀速运动，不作为零速点
        var anchorMaxVelocity: Double = 0.1
        /// 输出轨迹的采样率（Hz）
        var outputRate: Double = 25
    }

    /// 一次动作（向心阶段 + 之前的离心阶段）
    struct Rep: Codable, Hashable, Identifiable, Sendable {
        var index: Int
        var id: Int { index }
        /// 本次动作轨迹的开始（秒，含离心阶段）
        var start: Double
        var concentricStart: Double
        var concentricEnd: Double
        /// 向心阶段竖直行程（米）
        var rom: Double
        /// 向心平均速度（m/s）
        var meanVelocity: Double
        /// 向心峰值速度（m/s）
        var peakVelocity: Double
        /// 相对本次开始位置，水平主方向（前后）上的最大偏移（米，带符号）
        var forwardMax: Double
        /// 侧向最大偏移（米，带符号）
        var sideMax: Double
        /// 向心结束时相对开始位置的水平主方向 / 侧向位移（米）
        var forwardNet: Double
        var sideNet: Double
        /// 主方向（前后）上的水平稳定度指标
        var horizontal = LiftHorizontal()

        var duration: Double { concentricEnd - concentricStart }
        /// 水平合偏移（米）
        var horizontalMax: Double { max(abs(forwardMax), abs(sideMax)) }
    }

    /// 轨迹点：[t, 主方向, 侧向, 竖直, 竖直速度]（米、m/s）
    struct PathPoint: Codable, Hashable, Sendable {
        var t: Double
        var forward: Double
        var side: Double
        var z: Double
        var vz: Double

        init(t: Double, forward: Double, side: Double, z: Double, vz: Double) {
            self.t = t; self.forward = forward; self.side = side; self.z = z; self.vz = vz
        }

        init(from decoder: Decoder) throws {
            var box = try decoder.unkeyedContainer()
            t = try box.decode(Double.self)
            forward = try box.decode(Double.self)
            side = try box.decode(Double.self)
            z = try box.decode(Double.self)
            vz = try box.decode(Double.self)
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.unkeyedContainer()
            try box.encode((t * 1000).rounded() / 1000)
            // 0.1 mm / 1 mm/s 精度足够
            for v in [forward, side, z, vz] { try box.encode((v * 10_000).rounded() / 10_000) }
        }
    }

    struct Result: Codable, Hashable, Sendable {
        var duration: Double
        var reps: [Rep]
        var path: [PathPoint]
        /// 识别出的静止段数量（越多零速修正越可靠）
        var stillCount: Int

        static let empty = Result(duration: 0, reps: [], path: [], stillCount: 0)

        var meanVelocity: Double? {
            reps.isEmpty ? nil : reps.map(\.meanVelocity).reduce(0, +) / Double(reps.count)
        }
        var bestVelocity: Double? { reps.map(\.meanVelocity).max() }
        /// 速度损失 %（最快一次 → 最后一次）
        var velocityLoss: Double? {
            guard reps.count >= 2, let best = bestVelocity, best > 0, let last = reps.last else { return nil }
            return max(0, (best - last.meanVelocity) / best * 100)
        }
        var meanROM: Double? { reps.isEmpty ? nil : reps.map(\.rom).reduce(0, +) / Double(reps.count) }
        var maxForward: Double { reps.map { abs($0.forwardMax) }.max() ?? 0 }
        var maxSide: Double { reps.map { abs($0.sideMax) }.max() ?? 0 }

        func rep(at t: Double) -> Rep? { reps.first { t >= $0.start && t <= $0.concentricEnd } }

        /// 生成总结用的指标（水平主方向的正负未知，只用相对指标：晃动和次与次之间的一致性）
        var liftMetrics: [LiftRepMetrics] {
            let devs = LiftHorizontal.pathDeviations(reps.map { path(of: $0).map(\.forward) })
            return reps.enumerated().map { i, r in
                LiftRepMetrics(index: r.index, rom: r.rom, meanVelocity: r.meanVelocity,
                               peakVelocity: r.peakVelocity, horizontal: r.horizontal, pathDeviation: devs?[i])
            }
        }
        func path(of rep: Rep) -> [PathPoint] { path.filter { $0.t >= rep.start && $0.t <= rep.concentricEnd } }
    }

    // MARK: 分析

    static func analyze(_ samples: [Sample], config c: Config = Config()) -> Result {
        let sorted = samples.sorted { $0.t < $1.t }
        guard let first = sorted.first, let last = sorted.last, last.t - first.t >= 1 else { return .empty }
        let fs = c.sampleRate, dt = 1 / fs
        let n = Int(((last.t - first.t) * fs).rounded(.down)) + 1
        let times = (0..<n).map { Double($0) * dt }

        // 重采样到均匀时间轴，去掉中位数（常值偏置），低通去噪
        var axes = [[Double]](repeating: [], count: 3)
        let raw = resample(sorted, start: first.t, dt: dt, count: n)
        for k in 0..<3 {
            let m = median(raw[k])
            axes[k] = filtfilt(raw[k].map { $0 - m }, cutoff: c.lowPassHz, sampleRate: fs)
        }

        // 静止段
        var anchors = stillRuns(axes, threshold: c.stillAccel, minCount: Int(c.stillMinDuration * fs))
        if anchors.first?.lowerBound != 0 { anchors.insert(0...0, at: 0) }
        if anchors.last?.upperBound != n - 1 { anchors.append((n - 1)...(n - 1)) }

        // 积分速度；剔除其实在匀速运动的「静止段」
        let rawV = axes.map { integrate($0, dt: dt) }
        var changed = true
        while changed && anchors.count > 2 {
            changed = false
            for k in 1..<(anchors.count - 1) {
                let span = anchors[k - 1].upperBound...anchors[k + 1].lowerBound
                let vz = detrend(rawV[2], span: span, times: times)
                let mean = anchors[k].map { abs(vz[$0 - span.lowerBound]) }.reduce(0, +) / Double(anchors[k].count)
                if mean > c.anchorMaxVelocity {
                    anchors.remove(at: k)
                    changed = true
                    break
                }
            }
        }

        // 零速修正后的速度与位移
        var vel = rawV.map { zupt($0, anchors: anchors, times: times) }
        var pos = vel.map { integrate($0, dt: dt) }

        // 竖直闭合修正：两个静止点之间回到原高度（一次完整往返）时，把残余高度差按半正弦分布到速度上
        for k in 0..<(anchors.count - 1) {
            let a = anchors[k].upperBound, b = anchors[k + 1].lowerBound
            guard b - a > 1 else { continue }
            let seg = pos[2][a...b]
            let range = (seg.max() ?? 0) - (seg.min() ?? 0)
            let net = pos[2][b] - pos[2][a]
            guard range >= c.minROM, abs(net) < 0.25 * range else { continue }
            let T = times[b] - times[a]
            let amp = net * .pi / (2 * T)
            for i in a...b { vel[2][i] -= amp * sin(.pi * (times[i] - times[a]) / T) }
        }
        pos[2] = integrate(vel[2], dt: dt)

        // 水平主方向：水平速度的主成分
        var cxx = 0.0, cyy = 0.0, cxy = 0.0
        for i in 0..<n { cxx += vel[0][i] * vel[0][i]; cyy += vel[1][i] * vel[1][i]; cxy += vel[0][i] * vel[1][i] }
        let theta = 0.5 * atan2(2 * cxy, cxx - cyy)
        var u = (cos(theta), sin(theta))
        func project(_ d: (Double, Double)) -> [Double] { (0..<n).map { pos[0][$0] * d.0 + pos[1][$0] * d.1 } }
        var fwd = project(u)
        var side = project((-u.1, u.0))

        // 切分每次动作
        var reps: [Rep] = []
        var windows: [ClosedRange<Int>] = []
        var prevEnd = 0
        for (lo, hi) in risingMoves(pos[2], minRise: c.minROM) {
            guard let peak = (lo...hi).max(by: { vel[2][$0] < vel[2][$1] }) else { continue }
            let eps = 0.02
            var cs = peak, ce = peak
            while cs > lo, vel[2][cs - 1] > eps { cs -= 1 }
            while ce < hi, vel[2][ce + 1] > eps { ce += 1 }
            guard times[ce] - times[cs] >= 0.2 else { continue }
            // 轨迹开始：上一次结束 / 向心开始之前最近的静止段末尾 / 最多往前 4 秒，取最晚的
            let lastStill = anchors.last { $0.upperBound <= cs }?.upperBound ?? 0
            let start = max(prevEnd, lastStill, cs - Int(4 * fs))
            let window = start...ce
            func extreme(_ a: [Double]) -> Double {
                window.map { a[$0] - a[start] }.max { abs($0) < abs($1) } ?? 0
            }
            let rom = pos[2][ce] - pos[2][cs]
            reps.append(Rep(index: reps.count + 1, start: times[start], concentricStart: times[cs],
                            concentricEnd: times[ce], rom: rom,
                            meanVelocity: rom / (times[ce] - times[cs]),
                            peakVelocity: vel[2][peak],
                            forwardMax: extreme(fwd), sideMax: extreme(side),
                            forwardNet: fwd[ce] - fwd[start], sideNet: side[ce] - side[start]))
            windows.append(window)
            prevEnd = ce
        }

        // 主方向的正负没有意义：统一让多数动作的最大偏移为正，图更好看
        if reps.map(\.forwardMax).reduce(0, +) < 0 {
            u = (-u.0, -u.1)
            fwd = fwd.map { -$0 }
            for i in reps.indices { reps[i].forwardMax *= -1; reps[i].forwardNet *= -1 }
        }
        if reps.map(\.sideMax).reduce(0, +) < 0 {
            side = side.map { -$0 }
            for i in reps.indices { reps[i].sideMax *= -1; reps[i].sideNet *= -1 }
        }

        for (i, w) in zip(reps.indices, windows) {
            reps[i].horizontal = LiftHorizontal.compute(h: Array(fwd[w]), z: Array(pos[2][w]))
        }

        let step = max(1, Int((fs / c.outputRate).rounded()))
        let path = stride(from: 0, to: n, by: step).map {
            PathPoint(t: times[$0], forward: fwd[$0], side: side[$0], z: pos[2][$0], vz: vel[2][$0])
        }
        let stillCount = anchors.filter { $0.count > 1 }.count
        return Result(duration: times[n - 1], reps: reps, path: path, stillCount: stillCount)
    }

    // MARK: 工具

    /// 线性插值重采样到均匀时间轴，返回三轴
    static func resample(_ s: [Sample], start: Double, dt: Double, count n: Int) -> [[Double]] {
        var out = [[Double]](repeating: [Double](repeating: 0, count: n), count: 3)
        var j = 0
        for i in 0..<n {
            let t = start + Double(i) * dt
            while j + 1 < s.count - 1, s[j + 1].t < t { j += 1 }
            let a = s[j], b = s[min(j + 1, s.count - 1)]
            let f = b.t > a.t ? min(max((t - a.t) / (b.t - a.t), 0), 1) : 0
            out[0][i] = a.x + (b.x - a.x) * f
            out[1][i] = a.y + (b.y - a.y) * f
            out[2][i] = a.z + (b.z - a.z) * f
        }
        return out
    }

    static func median(_ a: [Double]) -> Double {
        guard !a.isEmpty else { return 0 }
        let s = a.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// 二阶巴特沃斯低通，正反各滤一次（零相位）
    static func filtfilt(_ x: [Double], cutoff: Double, sampleRate: Double) -> [Double] {
        guard x.count > 2, cutoff > 0, cutoff < sampleRate / 2 else { return x }
        let w0 = 2 * Double.pi * cutoff / sampleRate
        let alpha = sin(w0) / (2 * (1 / 2.0.squareRoot()))
        let cw = cos(w0), a0 = 1 + alpha
        let b0 = (1 - cw) / 2 / a0, b1 = (1 - cw) / a0, b2 = b0
        let a1 = -2 * cw / a0, a2 = (1 - alpha) / a0
        func pass(_ x: [Double]) -> [Double] {
            var y = x
            var x1 = x[0], x2 = x[0], y1 = x[0], y2 = x[0]
            for i in x.indices {
                let v = b0 * x[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = x[i]; y2 = y1; y1 = v
                y[i] = v
            }
            return y
        }
        return Array(pass(Array(pass(x).reversed())).reversed())
    }

    /// 梯形积分，从 0 开始
    static func integrate(_ a: [Double], dt: Double) -> [Double] {
        var out = [Double](repeating: 0, count: a.count)
        for i in a.indices.dropFirst() { out[i] = out[i - 1] + (a[i] + a[i - 1]) / 2 * dt }
        return out
    }

    /// 三轴加速度幅值持续低于阈值的区间
    static func stillRuns(_ axes: [[Double]], threshold: Double, minCount: Int) -> [ClosedRange<Int>] {
        let n = axes[0].count
        var runs: [ClosedRange<Int>] = []
        var start: Int?
        for i in 0...n {
            let still = i < n && (axes[0][i] * axes[0][i] + axes[1][i] * axes[1][i] + axes[2][i] * axes[2][i]).squareRoot() < threshold
            if still, start == nil { start = i }
            if !still, let s = start {
                if i - s >= max(minCount, 2) { runs.append(s...(i - 1)) }
                start = nil
            }
        }
        return runs
    }

    /// 区间内的速度：两端都归零（去掉线性漂移），返回区间内的值
    static func detrend(_ v: [Double], span: ClosedRange<Int>, times: [Double]) -> [Double] {
        let a = span.lowerBound, b = span.upperBound
        let T = max(times[b] - times[a], 1e-9)
        return span.map { (v[$0] - v[a]) - (v[b] - v[a]) * (times[$0] - times[a]) / T }
    }

    /// 零速修正：静止段速度为 0，相邻静止段之间去掉线性漂移
    static func zupt(_ v: [Double], anchors: [ClosedRange<Int>], times: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: v.count)
        for k in 0..<(anchors.count - 1) {
            let span = anchors[k].upperBound...anchors[k + 1].lowerBound
            guard span.count > 1 else { continue }
            for (i, value) in zip(span, detrend(v, span: span, times: times)) { out[i] = value }
        }
        return out
    }

    /// 竖直位移中所有上升 ≥ minRise 的段（谷 → 峰），用滞回的锯齿法找转折点
    static func risingMoves(_ z: [Double], minRise: Double) -> [(Int, Int)] {
        guard z.count > 1 else { return [] }
        var turns: [(i: Int, isMax: Bool)] = []
        var lo = 0, hi = 0
        var dir = 0   // 1 = 上升中, -1 = 下降中, 0 = 未定
        for i in 1..<z.count {
            if z[i] > z[hi] { hi = i }
            if z[i] < z[lo] { lo = i }
            switch dir {
            case 0:
                if z[hi] - z[lo] >= minRise {
                    if lo < hi { turns.append((lo, false)); dir = 1; lo = i } else { turns.append((hi, true)); dir = -1; hi = i }
                }
            case 1:
                if z[hi] - z[i] >= minRise { turns.append((hi, true)); dir = -1; lo = i }
            default:
                if z[i] - z[lo] >= minRise { turns.append((lo, false)); dir = 1; hi = i }
            }
            if dir == 1, z[i] < z[lo] { lo = i }
            if dir == -1, z[i] > z[hi] { hi = i }
        }
        // 结尾还在上升：最后的峰也算
        if dir == 1, z[hi] - z[turns.last!.i] >= minRise { turns.append((hi, true)) }
        var out: [(Int, Int)] = []
        for k in 1..<max(turns.count, 1) where !turns[k - 1].isMax && turns[k].isMax {
            out.append((turns[k - 1].i, turns[k].i))
        }
        return out
    }
}

// MARK: - 手表 → iPhone

/// 手表测量的一组腕部轨迹
struct WatchBarPathPayload: Codable, Identifiable, Sendable {
    static let userInfoKey = "wristBarPath"

    var id: String { uid }
    var uid: String = UUID().uuidString
    var date: Date
    var exerciseName: String
    var weightKg: Double
    /// 关联的训练（WorkoutSession.uid）
    var workoutSessionUID: String
    /// 传感器说明，如「设备运动 200 Hz（批量）」
    var sensor: String
    var sampleRate: Double
    var result: WristBarPath.Result
}
