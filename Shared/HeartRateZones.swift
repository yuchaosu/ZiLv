import Foundation

// MARK: - 心率区间（iPhone、手表共用的纯计算，不依赖 HealthKit）
//
// 方法和出处：
// - 最大心率：Tanaka H, Monahan KD, Seals DR. Age-predicted maximal heart rate revisited.
//   J Am Coll Cardiol. 2001;37(1):153–156：HRmax = 208 − 0.7 × 年龄（比 220 − 年龄 在中老年更准）。
// - 心率储备法（Karvonen）：Karvonen MJ et al. Ann Med Exp Biol Fenn. 1957;35:307–315：
//   目标心率 = 静息 + 强度 × (最大 − 静息)。ACSM's Guidelines for Exercise Testing and Prescription
//   （第 10/11 版）推荐用心率储备（%HRR）划分强度；Apple Watch（watchOS 9 起）的 5 个心率区间
//   也按心率储备、用「健康」里的年龄和静息心率自动计算。
// - 5 区间边界：50/60/70/80/90/100%（心率储备法用 %HRR，没有静息心率时用 %HRmax），
//   与常见 5 区模型（Edwards 1993 Heart Zone Training；Polar 等）一致；低于 50% 记为「区间以下」。
// - 中等 / 高强度（换算 WHO 2020 身体活动指南的 150–300 分钟中等或 75–150 分钟高强度）：
//   ACSM 强度分级：中等 = 40–59% HRR（或 64–76% HRmax），高强度 = ≥ 60% HRR（或 ≥ 77% HRmax）。
//   Garber CE et al. ACSM Position Stand. Med Sci Sports Exerc. 2011;43(7):1334–1359, Table 4.

/// 区间划分方法
enum HeartRateZoneMethod: String, Codable, Sendable {
    /// 心率储备法（Karvonen，有静息心率时）
    case reserve
    /// 最大心率百分比（没有静息心率时）
    case percentMax

    var title: String { self == .reserve ? "心率储备法" : "最大心率百分比" }
}

/// 一个人的心率区间模型
struct HeartRateZoneModel: Codable, Equatable, Sendable {
    var maxHR: Double
    /// 静息心率；nil = 没有，用最大心率百分比
    var restingHR: Double?

    /// 5 个区间的下界（强度比例）；Z5 上界为 100%
    static let lowerFractions: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9]
    static let zoneCount = 5

    var method: HeartRateZoneMethod { restingHR != nil ? .reserve : .percentMax }

    /// Tanaka 2001：208 − 0.7 × 年龄
    static func tanakaMax(age: Int) -> Double { 208 - 0.7 * Double(age) }

    /// 强度比例对应的心率
    func bpm(atFraction f: Double) -> Double {
        if let r = restingHR { return r + f * (maxHR - r) }
        return f * maxHR
    }

    /// 心率对应的强度比例（%HRR 或 %HRmax，0–1+）
    func fraction(of bpm: Double) -> Double {
        if let r = restingHR { return maxHR > r ? (bpm - r) / (maxHR - r) : 0 }
        return maxHR > 0 ? bpm / maxHR : 0
    }

    /// Z1–Z5 的下界心率（取整前）
    var lowerBounds: [Double] { Self.lowerFractions.map(bpm(atFraction:)) }

    /// 心率落在哪个区间：0 = 区间以下（< 50%），1–5
    func zone(of bpm: Double) -> Int {
        let f = fraction(of: bpm)
        var z = 0
        for (i, lo) in Self.lowerFractions.enumerated() where f >= lo - 1e-9 { z = i + 1 }
        return z
    }

    /// ACSM 强度分级：0 = 低于中等，1 = 中等，2 = 高强度
    func intensityLevel(of bpm: Double) -> Int {
        let f = fraction(of: bpm)
        let (moderate, vigorous) = restingHR != nil ? (0.40, 0.60) : (0.64, 0.77)
        return f >= vigorous ? 2 : (f >= moderate ? 1 : 0)
    }

    /// 区间显示：「Z2 121–134」（上界 = 下一区下界 − 1）
    func range(_ zone: Int) -> (low: Int, high: Int) {
        let b = lowerBounds.map { Int($0.rounded()) }
        let lo = b[zone - 1]
        let hi = zone < 5 ? b[zone] - 1 : Int(maxHR.rounded())
        return (lo, hi)
    }
}

/// 一个心率样本
struct HeartRateSample: Codable, Equatable, Sendable {
    var time: Date
    var bpm: Double
}

/// 一次训练的心率区间汇总（存在运动记录上；不存原始样本）
struct HeartRateZoneSummary: Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        /// 「健康」里的心率样本（紫律手表、Apple Watch、心率带…）
        case health
        /// 训练中手表 / 心率设备实时发来的心率（「健康」还没同步到时）
        case live
        /// 手表上算好的
        case watch
        /// 使用指南的示例
        case demo
    }

    var version = 1
    var methodRaw: String
    var maxHR: Double
    var restingHR: Double?
    /// 区间秒数：[区间以下, Z1, Z2, Z3, Z4, Z5]
    var zoneSeconds: [Double]
    /// ACSM 中等 / 高强度的秒数（WHO 周目标用）
    var moderateSeconds: Double
    var vigorousSeconds: Double
    var averageHR: Double
    var maxObservedHR: Double
    var minObservedHR: Double
    /// 有心率数据的秒数 / 训练时长
    var coveredSeconds: Double
    var durationSeconds: Double
    var start: Date
    /// 降采样的心率曲线：每 bucketSeconds 秒一个平均值，0 = 这段没有数据
    var bucketSeconds: Double
    var series: [Int]
    var sourceRaw: String
    /// 这次的消耗是不是按心率估算的（Keytel 公式；只在没有设备实测消耗时）
    var energyFromHeartRate: Bool? = nil

    var method: HeartRateZoneMethod { HeartRateZoneMethod(rawValue: methodRaw) ?? .percentMax }
    var source: Source { Source(rawValue: sourceRaw) ?? .health }
    var model: HeartRateZoneModel { HeartRateZoneModel(maxHR: maxHR, restingHR: method == .reserve ? restingHR : nil) }
    var coverage: Double { durationSeconds > 0 ? min(1, coveredSeconds / durationSeconds) : 0 }
    /// Z1–Z5 各区间秒数
    var zones: [Double] { Array(zoneSeconds.dropFirst().prefix(5)) }
    func seconds(inZones r: ClosedRange<Int>) -> Double { r.reduce(0) { $0 + (zoneSeconds.indices.contains($1) ? zoneSeconds[$1] : 0) } }
    /// 某区间占有数据时长的比例
    func fraction(_ zone: Int) -> Double { coveredSeconds > 0 ? seconds(inZones: zone...zone) / coveredSeconds : 0 }
    /// 时间最多的区间（1–5；都在区间以下为 0）
    var dominantZone: Int { (0...5).max { zoneSeconds[$0] < zoneSeconds[$1] } ?? 0 }
    /// 曲线上的点（时间, 心率），没有数据的段跳过
    var points: [(time: Date, bpm: Int)] {
        series.enumerated().compactMap { i, v in v > 0 ? (start.addingTimeInterval((Double(i) + 0.5) * bucketSeconds), v) : nil }
    }

    // MARK: 计算

    /// 两个样本间隔超过这个秒数，只把前一个样本算到这么久（其余当作没有数据）
    static let maxGap: TimeInterval = 30
    /// 合理心率范围（之外的是测量错误）
    static let validRange: ClosedRange<Double> = 25...250

    /// 由心率样本计算。每个样本的心率持续到下一个样本（最多 maxGap 秒），裁到 [start, end] 内。
    /// 有效数据少于 60 秒时返回 nil
    static func compute(samples raw: [HeartRateSample], start: Date, end: Date, model: HeartRateZoneModel,
                        source: Source, maxGap: TimeInterval = maxGap) -> HeartRateZoneSummary? {
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return nil }
        let samples = raw.filter { validRange.contains($0.bpm) && $0.time <= end && $0.time >= start.addingTimeInterval(-maxGap) }
            .sorted { $0.time < $1.time }
        guard !samples.isEmpty else { return nil }

        let bucket = bucketSize(for: duration)
        let bucketCount = Int((duration / bucket).rounded(.up))
        var bucketSum = [Double](repeating: 0, count: bucketCount)
        var bucketTime = [Double](repeating: 0, count: bucketCount)
        var zoneSeconds = [Double](repeating: 0, count: 6)
        var moderate = 0.0, vigorous = 0.0, covered = 0.0, weighted = 0.0
        var hi = 0.0, lo = Double.infinity

        for (i, s) in samples.enumerated() {
            let next = i + 1 < samples.count ? samples[i + 1].time : end
            let a = max(s.time, start)
            let b = min(next, s.time.addingTimeInterval(maxGap), end)
            let dt = b.timeIntervalSince(a)
            if s.time >= start { hi = max(hi, s.bpm); lo = min(lo, s.bpm) }
            guard dt > 0 else { continue }
            covered += dt
            weighted += s.bpm * dt
            zoneSeconds[model.zone(of: s.bpm)] += dt
            switch model.intensityLevel(of: s.bpm) {
            case 2: vigorous += dt
            case 1: moderate += dt
            default: break
            }
            // 按时间分到各桶（跨桶的段按重叠时长加权）
            var t = a.timeIntervalSince(start)
            let tEnd = b.timeIntervalSince(start)
            while t < tEnd {
                let k = min(bucketCount - 1, Int(t / bucket))
                let edge = min(tEnd, Double(k + 1) * bucket)
                let w = max(edge - t, 0)
                bucketSum[k] += s.bpm * w
                bucketTime[k] += w
                t = edge > t ? edge : tEnd
            }
        }
        guard covered >= 60 else { return nil }
        if hi == 0 { hi = weighted / covered; lo = hi }
        let series = zip(bucketSum, bucketTime).map { $1 > 0 ? Int(($0 / $1).rounded()) : 0 }
        return HeartRateZoneSummary(methodRaw: model.method.rawValue, maxHR: model.maxHR, restingHR: model.restingHR,
                                    zoneSeconds: zoneSeconds, moderateSeconds: moderate, vigorousSeconds: vigorous,
                                    averageHR: weighted / covered, maxObservedHR: hi, minObservedHR: lo,
                                    coveredSeconds: covered, durationSeconds: duration, start: start,
                                    bucketSeconds: bucket, series: series, sourceRaw: source.rawValue)
    }

    /// 曲线的采样间隔：30 分钟以内 5 秒，之后加大，最多约 720 个点
    static func bucketSize(for duration: TimeInterval) -> Double {
        let raw = max(5, duration / 720)
        return (raw / 5).rounded(.up) * 5
    }

    /// 用新的区间模型重新分区（改了最大 / 静息心率后，按存下的曲线重算；精度为曲线的采样间隔）
    func rezoned(_ m: HeartRateZoneModel) -> HeartRateZoneSummary {
        let samples = points.map { HeartRateSample(time: $0.time.addingTimeInterval(-bucketSeconds / 2), bpm: Double($0.bpm)) }
        guard var s = Self.compute(samples: samples, start: start, end: start.addingTimeInterval(durationSeconds), model: m,
                                   source: source, maxGap: bucketSeconds) else { return self }
        s.maxObservedHR = maxObservedHR
        s.minObservedHR = minObservedHR
        s.averageHR = averageHR
        s.energyFromHeartRate = energyFromHeartRate
        return s
    }

    // MARK: 心率恢复（组间 / 间歇后 60 秒心率下降）

    /// 每个用力段结束后 60 秒内的心率下降（次/分）。
    /// anchors：做完每组的时间（有就用它）；没有时在曲线上找局部峰值（前后各 60 秒内最高、且高于平均）。
    /// 运动后 1 分钟心率恢复（HRR60）见 Cole CR et al. N Engl J Med. 1999;341:1351–1357。
    func recoveryDrops(anchors: [Date] = []) -> [Double] {
        guard bucketSeconds > 0, series.count > 3 else { return [] }
        let perMin = max(1, Int((60 / bucketSeconds).rounded()))
        func value(at i: Int) -> Int? { series.indices.contains(i) && series[i] > 0 ? series[i] : nil }
        var peaks: [Int] = []
        let sortedAnchors = anchors.sorted().filter { $0 >= start }
        if sortedAnchors.count >= 2 {
            for a in sortedAnchors {
                let i = Int(a.timeIntervalSince(start) / bucketSeconds)
                // 做完一组前后的最高点（点完成可能晚几秒）
                let window = max(0, i - max(1, perMin / 3))...min(series.count - 1, i + max(1, perMin / 6))
                if let p = window.filter({ value(at: $0) != nil }).max(by: { series[$0] < series[$1] }) { peaks.append(p) }
            }
        } else {
            let avg = averageHR
            for i in series.indices {
                guard let v = value(at: i), Double(v) > avg else { continue }
                let lo = max(0, i - perMin), hi = min(series.count - 1, i + perMin)
                if (lo...hi).allSatisfy({ series[$0] <= v }), peaks.last.map({ i - $0 > perMin }) ?? true { peaks.append(i) }
            }
        }
        return peaks.compactMap { p -> Double? in
            guard let top = value(at: p), let after = value(at: p + perMin) ?? value(at: p + perMin - 1) else { return nil }
            return Double(top - after)
        }
    }
}

extension Array where Element == HeartRateZoneSummary {
    /// 多次训练合计的区间秒数 [以下, Z1…Z5]、中等 / 高强度秒数
    var totals: (zones: [Double], moderate: Double, vigorous: Double) {
        var z = [Double](repeating: 0, count: 6)
        var m = 0.0, v = 0.0
        for s in self {
            for i in 0..<Swift.min(6, s.zoneSeconds.count) { z[i] += s.zoneSeconds[i] }
            m += s.moderateSeconds; v += s.vigorousSeconds
        }
        return (z, m, v)
    }
}

/// WHO 2020 身体活动指南：每周 150–300 分钟中等强度，或 75–150 分钟高强度，或等量组合（1 分钟高强度 ≈ 2 分钟中等）
enum WHOActivity {
    static let moderateRange = 150.0...300.0
    /// 中等强度当量分钟
    static func equivalentMinutes(moderateSeconds: Double, vigorousSeconds: Double) -> Double {
        (moderateSeconds + 2 * vigorousSeconds) / 60
    }
}
