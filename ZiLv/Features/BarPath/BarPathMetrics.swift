import Foundation
import CoreGraphics

/// 轨迹（杠铃 / 哑铃 / 壶铃）的纯计算部分：补帧、平滑、速度、分次与各项指标。不依赖 UI 和 Vision，便于单元测试。
///
/// 坐标约定：输入为归一化画面坐标（y 向下）；计算时换成物理单位并让 y 向上——
/// 已标定时单位为米，未标定时为像素。所有时间都取自视频帧时间戳，慢动作视频同样适用。
enum BarPathMetrics {
    /// 低于该置信度的帧视为跟踪不可靠
    static let minConfidence = 0.3
    /// 不超过该时长（秒）的不可靠片段用前后可靠帧线性插值
    static let maxGapSeconds = 0.5
    /// 平滑窗口半宽（秒）
    static let smoothingHalfWindow = 0.05
    /// 向心阶段的起止：速度高于峰值速度的该比例
    static let activeVelocityFraction = 0.05

    struct Sample {
        var t: Double
        /// 平滑后的位置（物理单位，y 向上）
        var x: Double
        var y: Double
        /// 竖直速度（单位/秒，向上为正）
        var vy: Double
        /// 平滑后的归一化画面坐标（y 向下），用于叠加绘制
        var nx: Double
        var ny: Double
        var lowConfidence: Bool
    }

    enum Pattern: String {
        case downUp = "先下后上（深蹲/卧推类）"
        case upDown = "先上后下（硬拉类）"
    }

    struct Rep: Identifiable, Hashable {
        /// 从 1 开始的序号
        var index: Int
        var id: Int { index }
        /// 整次动作（离心 + 向心）的时间范围，用于着色
        var start: Double
        var end: Double
        var concentricStart: Double
        var concentricEnd: Double
        /// 竖直行程
        var rom: Double
        /// 向心平均速度、峰值速度
        var meanVelocity: Double
        var peakVelocity: Double
        /// 本次动作内相对起点的最大水平偏移
        var horizontalDeviation: Double
        /// 水平稳定度指标（画面水平方向，向右为正；从侧面拍摄时即前后方向）
        var horizontal = LiftHorizontal()
        var duration: Double { concentricEnd - concentricStart }
    }

    struct Result {
        var samples: [Sample] = []
        var reps: [Rep] = []
        var pattern: Pattern?
        var totalROM: Double = 0
        /// 相对起始 x 的最大水平偏移
        var maxHorizontalDeviation: Double = 0
        /// 低置信度帧占比
        var lowConfidenceRatio: Double = 0
        /// 是否已标定（单位为米）
        var calibrated = false

        var meanVelocity: Double? {
            reps.isEmpty ? nil : reps.map(\.meanVelocity).reduce(0, +) / Double(reps.count)
        }
        var bestMeanVelocity: Double? { reps.map(\.meanVelocity).max() }
        /// 速度损失 %：第一次 → 最后一次
        var velocityLossFromFirst: Double? {
            guard reps.count >= 2, let first = reps.first?.meanVelocity, let last = reps.last?.meanVelocity,
                  first > 0 else { return nil }
            return (first - last) / first * 100
        }
        /// 速度损失 %：最快一次 → 最后一次
        var velocityLossFromBest: Double? {
            guard reps.count >= 2, let best = bestMeanVelocity, let last = reps.last?.meanVelocity,
                  best > 0 else { return nil }
            return (best - last) / best * 100
        }

        func rep(at t: Double) -> Rep? { reps.first { t >= $0.start && t <= $0.end } }

        /// 水平位移曲线（平滑后）：相对参考竖线的水平位移（物理单位）。
        /// - Parameters:
        ///   - referenceX: 参考竖线（归一化 x，如脚掌中部）；nil = 起点位置
        ///   - sign: 乘到结果上的方向（侧面拍摄时让「向前」为正）
        ///   - xUnit: 归一化 x → 物理单位（米或像素）
        func horizontalSeries(referenceX: Double? = nil, sign: Double = 1, xUnit: Double) -> [(t: Double, h: Double)] {
            guard let first = samples.first else { return [] }
            let ref = referenceX ?? first.nx
            return samples.map { (t: $0.t, h: sign * ($0.nx - ref) * xUnit) }
        }

        /// 生成总结用的指标。
        /// - Parameters:
        ///   - forwardSign: 画面中「向前」对应的 x 方向（+1 向右，-1 向左，nil = 未知）
        ///   - torsoAngles: 各次动作最低点的躯干前倾角（度）
        ///   - body: 各次动作相对脚掌中部的杠铃 / 重心位置（人体姿态估计）
        func liftMetrics(forwardSign: Double? = nil, torsoAngles: [Int: Double] = [:],
                         body: [Int: BodyRepMetrics] = [:]) -> [LiftRepMetrics] {
            let devs = LiftHorizontal.pathDeviations(reps.map { r in
                samples.filter { $0.t >= r.start && $0.t <= r.end }.map(\.x)
            })
            return reps.enumerated().map { i, r in
                let b = body[r.index]
                return LiftRepMetrics(index: r.index, rom: r.rom,
                                      meanVelocity: calibrated ? r.meanVelocity : nil,
                                      peakVelocity: calibrated ? r.peakVelocity : nil,
                                      horizontal: (forwardSign ?? 1) < 0 ? r.horizontal.flipped() : r.horizontal,
                                      torsoAngle: torsoAngles[r.index], pathDeviation: devs?[i],
                                      barToMidfoot: b?.barToMidfoot, barToMidfootMax: b?.barToMidfootMax,
                                      comToMidfoot: b?.comToMidfoot, comToMidfootMax: b?.comToMidfootMax)
            }
        }
    }

    // MARK: - 入口

    /// 用视频尺寸和标定比例换算单位后分析
    static func analyze(points: [BarPathPoint], videoSize: CGSize, pixelsPerMetre: Double) -> Result {
        let calibrated = pixelsPerMetre > 0
        let perUnit = calibrated ? pixelsPerMetre : 1
        var r = analyze(points: points,
                        xScale: Double(videoSize.width) / perUnit,
                        yScale: Double(videoSize.height) / perUnit,
                        minRepROM: calibrated ? 0.05 : 0.03 * Double(videoSize.height))
        r.calibrated = calibrated
        return r
    }

    /// - Parameters:
    ///   - xScale / yScale: 归一化坐标 → 物理单位的比例（画面宽 / 高对应多少单位）
    ///   - minRepROM: 一次动作的最小竖直行程（物理单位）
    static func analyze(points: [BarPathPoint], xScale: Double, yScale: Double, minRepROM: Double) -> Result {
        let pts = points.sorted { $0.t < $1.t }
        guard pts.count >= 3, xScale > 0, yScale > 0 else { return Result() }
        let t = pts.map(\.t)
        let filled = fillGaps(pts)
        let xs = movingAverage(filled.map { $0.x * xScale }, times: t, halfWindow: smoothingHalfWindow)
        let ys = movingAverage(filled.map { (1 - $0.y) * yScale }, times: t, halfWindow: smoothingHalfWindow)
        let vy = movingAverage(derivative(ys, times: t), times: t, halfWindow: smoothingHalfWindow)

        var result = Result()
        result.samples = pts.indices.map {
            Sample(t: t[$0], x: xs[$0], y: ys[$0], vy: vy[$0],
                   nx: xs[$0] / xScale, ny: 1 - ys[$0] / yScale, lowConfidence: filled[$0].low)
        }
        result.lowConfidenceRatio = Double(filled.filter(\.low).count) / Double(pts.count)
        result.totalROM = (ys.max() ?? 0) - (ys.min() ?? 0)
        result.maxHorizontalDeviation = xs.map { abs($0 - xs[0]) }.max() ?? 0
        segmentReps(t: t, xs: xs, ys: ys, vy: vy, minRepROM: minRepROM, into: &result)
        return result
    }

    // MARK: - 分次

    private static func segmentReps(t: [Double], xs: [Double], ys: [Double], vy: [Double],
                                    minRepROM: Double, into result: inout Result) {
        guard result.totalROM >= minRepROM else { return }
        let ext = turningPoints(ys, threshold: max(minRepROM, 0.2 * result.totalROM))
        guard ext.count >= 2 else { return }
        let swings = zip(ext, ext.dropFirst()).map { (from: $0, to: $1, amp: ys[$1] - ys[$0]) }
        let maxUp = swings.map(\.amp).max() ?? 0
        let repThreshold = max(minRepROM, 0.5 * maxUp)
        // 第一段明显的运动方向决定动作模式
        guard let first = swings.first(where: { abs($0.amp) >= repThreshold }) else { return }
        let pattern: Pattern = first.amp < 0 ? .downUp : .upDown
        result.pattern = pattern

        for (k, s) in swings.enumerated() where s.amp >= repThreshold {
            let (cs, ce) = activeSegment(vy, from: s.from, to: s.to, sign: 1)
            guard t[ce] > t[cs] else { continue }
            var start = t[cs], end = t[ce], spanStart = cs, spanEnd = ce
            // 深蹲类：把前一段下降（离心）算进这一次；硬拉类：把后一段下降算进这一次
            if pattern == .downUp, k > 0, swings[k - 1].amp < 0 {
                let (es, _) = activeSegment(vy, from: swings[k - 1].from, to: swings[k - 1].to, sign: -1)
                start = t[es]; spanStart = es
            } else if pattern == .upDown, k + 1 < swings.count, swings[k + 1].amp < 0 {
                let (_, ee) = activeSegment(vy, from: swings[k + 1].from, to: swings[k + 1].to, sign: -1)
                end = t[ee]; spanEnd = ee
            }
            let peak = vy[cs...ce].max() ?? 0
            let drift = xs[spanStart...spanEnd].map { abs($0 - xs[spanStart]) }.max() ?? 0
            result.reps.append(Rep(index: result.reps.count + 1, start: start, end: end,
                                   concentricStart: t[cs], concentricEnd: t[ce], rom: s.amp,
                                   meanVelocity: (ys[ce] - ys[cs]) / (t[ce] - t[cs]),
                                   peakVelocity: peak, horizontalDeviation: drift,
                                   horizontal: LiftHorizontal.compute(h: Array(xs[spanStart...spanEnd]),
                                                                      z: Array(ys[spanStart...spanEnd]))))
        }
    }

    /// 在 [from, to] 内找出以速度峰值为中心、速度持续超过峰值 5% 的连续区间。
    /// sign = 1 找上升段，-1 找下降段。这样可以去掉杠铃静止（如硬拉起始、锁定停顿）的时间。
    static func activeSegment(_ v: [Double], from: Int, to: Int, sign: Double) -> (Int, Int) {
        let lo = min(from, to), hi = max(from, to)
        guard hi > lo else { return (lo, hi) }
        let p = (lo...hi).max { sign * v[$0] < sign * v[$1] } ?? lo
        let threshold = activeVelocityFraction * sign * v[p]
        var s = p, e = p
        while s > lo, sign * v[s - 1] > threshold { s -= 1 }
        while e < hi, sign * v[e + 1] > threshold { e += 1 }
        if s == e { return (lo, hi) }
        return (s, e)
    }

    /// 之字形转折点：幅度超过 threshold 的交替极小 / 极大值下标（含首尾段端点）
    static func turningPoints(_ y: [Double], threshold h: Double) -> [Int] {
        guard y.count >= 2 else { return [] }
        var ext: [Int] = []
        var dir = 0, cand = 0, minI = 0, maxI = 0
        for i in 1..<y.count {
            switch dir {
            case 0:
                if y[i] < y[minI] { minI = i }
                if y[i] > y[maxI] { maxI = i }
                if y[i] - y[minI] >= h { ext.append(minI); dir = 1; cand = i }
                else if y[maxI] - y[i] >= h { ext.append(maxI); dir = -1; cand = i }
            case 1:
                if y[i] > y[cand] { cand = i } else if y[cand] - y[i] >= h { ext.append(cand); dir = -1; cand = i }
            default:
                if y[i] < y[cand] { cand = i } else if y[i] - y[cand] >= h { ext.append(cand); dir = 1; cand = i }
            }
        }
        if dir != 0 { ext.append(cand) }
        return ext
    }

    // MARK: - 信号处理

    /// 低置信度帧：短缺口用前后可靠帧线性插值；长缺口保留原始跟踪值（仍标记为低置信度）
    static func fillGaps(_ pts: [BarPathPoint], minConfidence: Double = minConfidence,
                         maxGap: Double = maxGapSeconds) -> [(x: Double, y: Double, low: Bool)] {
        var out = pts.map { (x: $0.x, y: $0.y, low: $0.c < minConfidence) }
        let good = pts.indices.filter { !out[$0].low }
        guard let firstGood = good.first, let lastGood = good.last else { return out }
        // 首尾缺口：用最近的可靠值
        for i in 0..<firstGood where pts[firstGood].t - pts[i].t <= maxGap {
            out[i].x = out[firstGood].x; out[i].y = out[firstGood].y
        }
        for i in (lastGood + 1)..<pts.count where pts[i].t - pts[lastGood].t <= maxGap {
            out[i].x = out[lastGood].x; out[i].y = out[lastGood].y
        }
        for (a, b) in zip(good, good.dropFirst()) where b - a > 1 {
            let dt = pts[b].t - pts[a].t
            guard dt > 0, dt <= maxGap else { continue }
            for i in (a + 1)..<b {
                let f = (pts[i].t - pts[a].t) / dt
                out[i].x = out[a].x + f * (out[b].x - out[a].x)
                out[i].y = out[a].y + f * (out[b].y - out[a].y)
            }
        }
        return out
    }

    /// 按时间窗口的滑动平均（窗口为 t ± halfWindow，适应任意帧率）
    static func movingAverage(_ v: [Double], times t: [Double], halfWindow w: Double) -> [Double] {
        var out = v
        var lo = 0, hi = 0, sum = 0.0
        for i in v.indices {
            while hi < v.count, t[hi] <= t[i] + w { sum += v[hi]; hi += 1 }
            while t[lo] < t[i] - w { sum -= v[lo]; lo += 1 }
            out[i] = sum / Double(hi - lo)
        }
        return out
    }

    /// 中心差分求导，首尾用单侧差分
    static func derivative(_ v: [Double], times t: [Double]) -> [Double] {
        guard v.count >= 2 else { return v.map { _ in 0 } }
        return v.indices.map { i in
            let a = max(i - 1, 0), b = min(i + 1, v.count - 1)
            let dt = t[b] - t[a]
            return dt > 0 ? (v[b] - v[a]) / dt : 0
        }
    }
}
