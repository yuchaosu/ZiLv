import Foundation
import CoreGraphics

// MARK: - 正面拍摄：左右平衡（纯计算，便于单元测试）
//
// 由逐帧人体姿态估计整个动作过程中：肩线、髋线倾斜，两手（杠铃 / 哑铃）高度差，身体重心相对两脚中点的左右偏移，
// 以及深蹲类动作最低点的膝内扣。左右指训练者自己的左右（Vision 的关节标签就是本人的左右），与画面方向无关。
// 带符号的值：倾斜 / 高度差正 = 左侧低；偏移正 = 偏向左侧；膝内扣正 = 膝盖向内。

enum BarPathFrontal {
    // 以下阈值都是经验估计，偏保守（姿态识别本身的噪声约 1–2° / 1–2 cm），需要用真实视频继续校准
    /// 肩线 / 髋线 / 杠铃平均倾斜：≤ 3° 基本水平，≤ 6° 轻微，更大为明显
    static let tiltGood = 3.0
    static let tiltClear = 6.0
    /// 单次动作中倾斜峰值超过 8° 单独指出
    static let tiltPeak = 8.0
    /// 两只哑铃高度差、重心左右偏移（米）：≤ 3 cm 基本平衡，≤ 6 cm 轻微，更大为明显；峰值超过 8 cm 单独指出
    static let lengthGood = 0.03
    static let lengthClear = 0.06
    static let lengthPeak = 0.08
    /// 最低点膝内扣（正面投影角）：> 10° 提示，> 15° 明显；左右相差 > 8° 视为不对称
    static let valgusNote = 10.0
    static let valgusClear = 15.0
    static let valgusAsymmetry = 8.0
    /// 平滑窗口半宽（秒）
    static let smoothing = 0.1
    /// 找最低点姿态帧的时间窗（秒）
    static let bottomWindow = 0.2

    /// 一项指标的统计（带符号）
    struct Stat: Hashable, Sendable {
        var mean: Double
        /// 绝对值最大的那个值（带符号）
        var peak: Double
        var count: Int
    }

    struct Frame: Hashable, Sendable {
        var t: Double
        var shoulderTilt: Double?
        var hipTilt: Double?
        /// 两手腕连线倾斜（度）
        var handTilt: Double?
        /// 两手腕高度差（米或像素）
        var handDiff: Double?
        /// 重心相对两脚中点的左右偏移（米或像素）
        var shift: Double?
    }

    enum Metric: String, CaseIterable, Sendable {
        case shoulder = "肩线", hip = "髋线", hands = "两手", shift = "重心左右"
    }

    struct RepBalance: Hashable, Sendable, Identifiable {
        var index: Int
        var id: Int { index }
        var stats: [Metric: Stat] = [:]
        /// 最低点膝内扣（度）
        var valgusLeft: Double?
        var valgusRight: Double?
    }

    struct Result: Sendable {
        var frames: [Frame] = []
        /// 整个动作过程（全部帧）
        var overall: [Metric: Stat] = [:]
        var reps: [RepBalance] = []
        /// 长度单位是否为米（否则为像素）
        var metres = false
        /// 两手用倾斜角（杠铃）还是高度差（哑铃）；nil = 不比较两手（壶铃、单臂）
        var handsAsTilt: Bool?
        /// 两脚中点（归一化 x，未修正横滚），用于叠加绘制
        var feetMidX: Double?
        /// 本人左侧在画面中的 x 方向（+1 右，-1 左）
        var leftSign: Double?
        /// 用于修正的手机横滚（度）；nil = 没有记录
        var roll: Double?

        var isEmpty: Bool { frames.isEmpty }
    }

    // MARK: 单帧

    /// 左右两点连线的倾斜（度，正 = 左侧低）。坐标为归一化显示坐标（y 向下），在像素空间里计算
    static func tilt(left l: CGPoint, right r: CGPoint, size: CGSize) -> Double? {
        let dx = abs(Double(l.x - r.x)) * size.width, dy = Double(l.y - r.y) * size.height
        guard dx > 1 else { return nil }
        return atan(dy / dx) * 180 / .pi
    }

    /// 膝内扣：髋 - 膝 - 踝在画面中的夹角偏离 180° 的度数（正面投影角，FPPA）；膝盖在髋踝连线内侧（靠身体中线）为正
    /// - Parameter medialSign: 身体中线在该腿的哪一侧（画面 x 方向：+1 右，-1 左）
    static func valgus(hip: CGPoint, knee: CGPoint, ankle: CGPoint, medialSign: Double, size: CGSize) -> Double? {
        let ax = Double(hip.x - knee.x) * size.width, ay = Double(hip.y - knee.y) * size.height
        let bx = Double(ankle.x - knee.x) * size.width, by = Double(ankle.y - knee.y) * size.height
        let la = hypot(ax, ay), lb = hypot(bx, by)
        guard la > 1, lb > 1, abs(Double(ankle.y - hip.y)) > 0 else { return nil }
        let angle = acos(max(-1, min(1, (ax * bx + ay * by) / (la * lb)))) * 180 / .pi
        // 膝盖相对髋踝连线的水平偏移（在膝的高度上）
        let f = Double(knee.y - hip.y) / Double(ankle.y - hip.y)
        let lineX = Double(hip.x) + f * Double(ankle.x - hip.x)
        let offset = (Double(knee.x) - lineX) * medialSign
        return (180 - angle) * (offset >= 0 ? 1 : -1)
    }

    /// 本人左侧在画面中的 x 方向（+1 右，-1 左）：各帧左髋 - 右髋（缺失时用肩）的中位数
    static func leftSign(_ poses: [PoseFrame]) -> Double? {
        let d = poses.compactMap { f -> Double? in
            if let l = f.point(.leftHip), let r = f.point(.rightHip) { return Double(l.x - r.x) }
            if let l = f.point(.leftShoulder), let r = f.point(.rightShoulder) { return Double(l.x - r.x) }
            return nil
        }.sorted()
        guard !d.isEmpty else { return nil }
        let m = d[d.count / 2]
        return abs(m) < 0.005 ? nil : (m > 0 ? 1 : -1)
    }

    /// 两脚中点（归一化 x）：各帧两踝中点的中位数（训练中脚不动）
    static func feetMidX(_ poses: [PoseFrame]) -> Double? {
        let xs = poses.compactMap { f -> Double? in
            guard let l = f.point(.leftAnkle), let r = f.point(.rightAnkle) else { return nil }
            return Double(l.x + r.x) / 2
        }.sorted()
        return xs.count >= 3 ? xs[xs.count / 2] : nil
    }

    static func stat(_ v: [Double]) -> Stat? {
        guard !v.isEmpty else { return nil }
        return Stat(mean: v.reduce(0, +) / Double(v.count), peak: v.max { abs($0) < abs($1) }!, count: v.count)
    }

    // MARK: 整体

    /// - Parameters:
    ///   - poses: 逐帧姿态（归一化显示坐标）
    ///   - pixelsPerMetre: 0 = 未标定，长度以像素表示
    ///   - roll: 录像时手机的平均横滚（度），nil = 没有记录（不修正）
    static func compute(poses: [PoseFrame], analysis: BarPathMetrics.Result, videoSize: CGSize, pixelsPerMetre: Double,
                        roll: Double?, implement: BarPathImplement, exerciseName: String) -> Result {
        var out = Result()
        out.roll = roll
        out.metres = pixelsPerMetre > 0
        let singleHand = implement == .kettlebell || exerciseName.contains("单臂") || exerciseName.contains("高脚杯")
        let handsAsTilt: Bool? = singleHand ? nil : implement == .barbell
        out.handsAsTilt = handsAsTilt
        let raw = poses.sorted { $0.t < $1.t }
        guard !raw.isEmpty, videoSize.width > 0, videoSize.height > 0 else { return out }
        out.feetMidX = feetMidX(raw)
        let sorted = raw.map { BarPathLevel.correct($0, roll: roll ?? 0, size: videoSize) }
        guard let left = leftSign(sorted) else { return out }
        out.leftSign = left
        let feet = feetMidX(sorted)
        let unit = pixelsPerMetre > 0 ? pixelsPerMetre : 1
        func length(_ dNorm: Double, _ along: Double) -> Double { dNorm * along / unit }

        var frames: [Frame] = sorted.map { f in
            var fr = Frame(t: f.t)
            if let l = f.point(.leftShoulder), let r = f.point(.rightShoulder) { fr.shoulderTilt = tilt(left: l, right: r, size: videoSize) }
            if let l = f.point(.leftHip), let r = f.point(.rightHip) { fr.hipTilt = tilt(left: l, right: r, size: videoSize) }
            if handsAsTilt != nil, let l = f.point(.leftWrist), let r = f.point(.rightWrist) {
                fr.handTilt = tilt(left: l, right: r, size: videoSize)
                fr.handDiff = length(Double(l.y - r.y), videoSize.height)
            }
            if let feet {
                // 身体重心（节段法，正面同样适用）；识别不全时用两髋中点
                let c: Double? = BodyCOM.bodyCOM(f).map { Double($0.point.x) }
                    ?? { () -> Double? in
                        guard let l = f.point(.leftHip), let r = f.point(.rightHip) else { return nil }
                        return Double(l.x + r.x) / 2
                    }()
                if let c { fr.shift = length((c - feet) * left, videoSize.width) }
            }
            return fr
        }
        frames = smooth(frames)
        out.frames = frames

        func values(_ m: Metric, _ fs: [Frame]) -> [Double] {
            fs.compactMap { f in
                switch m {
                case .shoulder: f.shoulderTilt
                case .hip: f.hipTilt
                case .hands: handsAsTilt == true ? f.handTilt : f.handDiff
                case .shift: f.shift
                }
            }
        }
        for m in Metric.allCases { out.overall[m] = stat(values(m, frames)) }

        let squat = LiftPathReport.kind(of: exerciseName) == .squat || exerciseName.contains("弓步")
        for rep in analysis.reps {
            let span = frames.filter { $0.t >= rep.start && $0.t <= rep.end }
            var rb = RepBalance(index: rep.index)
            for m in Metric.allCases { rb.stats[m] = stat(values(m, span)) }
            if squat, let f = sorted.min(by: { abs($0.t - rep.concentricStart) < abs($1.t - rep.concentricStart) }),
               abs(f.t - rep.concentricStart) <= bottomWindow {
                // 左腿的内侧（身体中线）在本人右侧方向 = -left
                if let h = f.point(.leftHip), let k = f.point(.leftKnee), let a = f.point(.leftAnkle) {
                    rb.valgusLeft = valgus(hip: h, knee: k, ankle: a, medialSign: -left, size: videoSize)
                }
                if let h = f.point(.rightHip), let k = f.point(.rightKnee), let a = f.point(.rightAnkle) {
                    rb.valgusRight = valgus(hip: h, knee: k, ankle: a, medialSign: left, size: videoSize)
                }
            }
            out.reps.append(rb)
        }
        return out
    }

    /// 各项分别按时间滑动平均（只在有值的帧之间）
    static func smooth(_ frames: [Frame]) -> [Frame] {
        var out = frames
        let paths: [WritableKeyPath<Frame, Double?>] = [\.shoulderTilt, \.hipTilt, \.handTilt, \.handDiff, \.shift]
        for kp in paths {
            let idx = frames.indices.filter { frames[$0][keyPath: kp] != nil }
            guard idx.count >= 3 else { continue }
            let v = BarPathMetrics.movingAverage(idx.map { frames[$0][keyPath: kp]! }, times: idx.map { frames[$0].t },
                                                 halfWindow: smoothing)
            for (k, i) in idx.enumerated() { out[i][keyPath: kp] = v[k] }
        }
        return out
    }

    // MARK: 总结

    static func side(_ v: Double, lower: Bool) -> String {
        lower ? (v >= 0 ? "左侧低" : "右侧低") : (v >= 0 ? "偏左" : "偏右")
    }

    static func summarize(_ r: Result, analysis: BarPathMetrics.Result, implement: BarPathImplement) -> LiftSummary {
        guard !r.isEmpty else {
            return LiftSummary(headline: "没有识别到人体", stability: nil,
                               lines: [.init(level: .info, text: "正面分析需要全身（含双脚）在画面内、正对镜头。可以重新拍摄，或改用侧面分析。")],
                               suggestions: [], driftReps: [])
        }
        func len(_ v: Double) -> String { r.metres ? String(format: "%.1f cm", abs(v) * 100) : String(format: "%.0f px", abs(v)) }
        func deg(_ v: Double) -> String { String(format: "%.1f°", abs(v)) }
        func list(_ idx: [Int]) -> String { idx.map { "第 \($0)" }.joined(separator: "、") + " 次" }

        var lines: [LiftSummary.Line] = []
        var suggestions: [String] = []
        var worst = LiftStability.stable
        var lowSides: [String] = []
        var head = ["\(analysis.reps.count) 次"]
        if analysis.calibrated, let v = analysis.meanVelocity { head.append(String(format: "均速 %.2f m/s", v)) }

        /// 一项指标：平均（系统性偏向）决定评级；单次峰值过大单独指出
        func judge(_ m: Metric, name: String, angle: Bool, lower: Bool) {
            guard let s = r.overall[m] else { return }
            // 长度指标未标定时没有可比的阈值，只描述
            let good = angle ? tiltGood : r.metres ? lengthGood : .infinity
            let clear = angle ? tiltClear : r.metres ? lengthClear : .infinity
            let peakLimit = angle ? tiltPeak : r.metres ? lengthPeak : .infinity
            let fmt = angle ? deg : len
            let rating: LiftStability = abs(s.mean) <= good ? .stable : abs(s.mean) <= clear ? .fair : .shaky
            let peakReps = r.reps.filter { abs($0.stats[m]?.peak ?? 0) > peakLimit }.map(\.index)
            var text = "\(name)：平均 \(fmt(s.mean))（\(side(s.mean, lower: lower))），最大 \(fmt(s.peak))（\(side(s.peak, lower: lower))）"
            switch rating {
            case .stable: text += "，在 ±\(fmt(good)) 以内，基本对称"
            case .fair: text += "，轻微\(lower ? "倾斜" : "偏移")"
            case .shaky: text += "，明显\(lower ? "倾斜" : "偏移")"
            }
            if !peakReps.isEmpty { text += "；\(list(peakReps))峰值超过 \(fmt(peakLimit))" }
            if rating != .stable { lowSides.append(side(s.mean, lower: lower)) }
            if rating == .shaky || (rating == .fair && worst == .stable) { worst = rating }
            if !peakReps.isEmpty, worst == .stable { worst = .fair }
            lines.append(.init(level: rating == .stable && peakReps.isEmpty ? .good : rating == .shaky ? .warning : .info,
                               text: text + "。"))
        }
        judge(.shoulder, name: "肩线倾斜", angle: true, lower: true)
        judge(.hip, name: "髋线倾斜", angle: true, lower: true)
        if let tilt = r.handsAsTilt {
            if tilt {
                judge(.hands, name: "杠铃倾斜（两手腕连线）", angle: true, lower: true)
            } else {
                judge(.hands, name: "两只\(implement.title)高度差（手腕）", angle: false, lower: true)
            }
        }
        judge(.shift, name: "重心左右偏移（相对两脚中点）", angle: false, lower: false)

        // 膝内扣
        let vl = r.reps.compactMap(\.valgusLeft), vr = r.reps.compactMap(\.valgusRight)
        if !vl.isEmpty || !vr.isEmpty {
            func avg(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
            let l = avg(vl), rr = avg(vr)
            let parts = [l.map { "左膝 \(String(format: "%.0f°", $0))" }, rr.map { "右膝 \(String(format: "%.0f°", $0))" }].compactMap { $0 }
            var text = "最低点膝内扣（髋-膝-踝正面投影角，正 = 向内）：" + parts.joined(separator: "、")
            var level = LiftSummary.Level.good
            let maxV = max(l ?? -.infinity, rr ?? -.infinity)
            if maxV > valgusClear {
                text += "，内扣明显"; level = .warning
                suggestions.append("膝盖内扣：下蹲和起身时让膝盖对准脚尖方向，可加强臀中肌（弹力带侧走、蚌式开合）。")
            } else if maxV > valgusNote {
                text += "，略有内扣"; level = .info
            }
            if let l, let rr, abs(l - rr) > valgusAsymmetry {
                text += String(format: "；左右相差 %.0f°，%@更内扣", abs(l - rr), l > rr ? "左膝" : "右膝")
                level = .warning
            }
            lines.append(.init(level: level, text: text + "。"))
            if level == .warning, worst != .shaky { worst = .fair }
        }

        if worst != .stable {
            if Set(lowSides).count == 1, let s = lowSides.first { head.append(s) } else { head.append("左右不平衡") }
            suggestions.insert("两侧发力不均：先用较轻重量、对着镜子练习保持肩髋水平；可加入单侧训练（保加利亚分腿蹲、单臂推举 / 划船）补强弱侧。", at: 0)
        } else {
            head.append("左右基本平衡")
        }
        if let s = r.overall[.shift], r.metres, abs(s.mean) > lengthGood {
            suggestions.append("重心偏向\(s.mean > 0 ? "左" : "右")侧：检查站距和脚尖角度是否对称，双脚均匀踩地。")
        }
        if suggestions.isEmpty { suggestions.append("左右基本对称，保持现在的动作。") }

        var note = "以上由画面中的人体姿态估计，阈值为经验值（偏保守），仅供参考"
        if let roll = r.roll {
            note += String(format: "；已按录像时手机倾斜 %.1f° 修正", roll)
        } else {
            note += "；这段视频没有手机水平数据，没有修正手机倾斜——手机歪 1° 肩线就会差约 1°"
        }
        lines.append(.init(level: .info, text: note + "。"))
        if !r.metres {
            lines.append(.init(level: .info, text: "未标定尺寸：左右偏移以像素显示，不按厘米判断。"))
        }
        var summary = LiftSummary(headline: head.joined(separator: " · "), stability: nil, lines: lines,
                                  suggestions: Array(suggestions.prefix(2)), driftReps: [])
        summary.badgeOverride = (worst == .stable ? "左右平衡" : worst == .fair ? "轻微不平衡" : "明显不平衡", worst)
        return summary
    }
}
