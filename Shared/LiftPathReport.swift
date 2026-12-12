import Foundation

// MARK: - 杠铃轨迹报告：水平稳定度指标 + 本地规则生成的中文总结（视频和手表共用，纯计算，便于测试）

/// 一次动作的水平运动指标。h 为水平位移（主方向，单位与竖直相同），z 为竖直位移；都相对本次动作开始位置
struct LiftHorizontal: Codable, Hashable, Sendable {
    /// 相对开始位置的最大偏移（带符号：已知朝向时正 = 向前）
    var maxDeviation: Double = 0
    /// 结束时相对开始位置的偏移
    var netDrift: Double = 0
    /// 偏离开始竖线的均方根
    var rms: Double = 0
    /// 轨迹笔直度：竖直行程 / 轨迹总长（1 = 完全竖直直线）
    var straightness: Double = 1

    static func compute(h: [Double], z: [Double]) -> LiftHorizontal {
        guard let h0 = h.first, h.count == z.count, h.count >= 2 else { return LiftHorizontal() }
        let d = h.map { $0 - h0 }
        let maxDev = d.max { abs($0) < abs($1) } ?? 0
        let rms = (d.map { $0 * $0 }.reduce(0, +) / Double(d.count)).squareRoot()
        var vertical = 0.0, length = 0.0
        for i in 1..<h.count {
            let dh = h[i] - h[i - 1], dz = z[i] - z[i - 1]
            vertical += abs(dz)
            length += (dh * dh + dz * dz).squareRoot()
        }
        return LiftHorizontal(maxDeviation: maxDev, netDrift: d.last ?? 0, rms: rms,
                              straightness: length > 0 ? vertical / length : 1)
    }

    /// 方向取反（确定朝向后让「向前」为正）
    func flipped() -> LiftHorizontal {
        LiftHorizontal(maxDeviation: -maxDeviation, netDrift: -netDrift, rms: rms, straightness: straightness)
    }
}

/// 生成总结用的一次动作
struct LiftRepMetrics: Hashable, Sendable {
    var index: Int
    /// 竖直行程
    var rom: Double
    /// 向心平均 / 峰值速度（m/s，未标定为 nil）
    var meanVelocity: Double?
    var peakVelocity: Double?
    var horizontal: LiftHorizontal
    /// 动作最低点躯干与竖直方向的夹角（度，只有视频 + 人体姿态识别时有）
    var torsoAngle: Double?
}

enum LiftStability: String, Sendable {
    case stable = "稳"
    case fair = "一般"
    case shaky = "晃动大"
}

struct LiftSummary: Sendable {
    enum Level: Sendable { case good, info, warning }
    struct Line: Hashable, Sendable {
        var level: Level
        var text: String
    }

    var headline: String
    var stability: LiftStability?
    var lines: [Line]
    var suggestions: [String]
    /// 偏移超过阈值的动作序号
    var driftReps: [Int]
}

enum LiftPathReport {
    enum Source: Sendable { case video, watch }

    // 阈值（单位：米；未标定的视频改用相对竖直行程的比例）
    /// 杠铃应大致保持在脚掌中部上方：几厘米以内的偏移正常，超过 5 cm 视为明显偏离（深蹲常见原因是前倾 / 臀部先起）
    static let driftLimit = 0.05
    /// 偏移均方根：≤ 2 cm 稳，≤ 4 cm 一般，更大为晃动大
    static let stableRMS = 0.02
    static let fairRMS = 0.04
    /// 未标定时：相对行程的比例（按 50 cm 行程换算上面的厘米阈值）
    static let driftLimitRatio = 0.10
    static let stableRatio = 0.04
    static let fairRatio = 0.08
    /// 速度损失阈值 %（基于速度的训练常用：10–20% 偏力量 / 爆发，≥ 30% 接近力竭）
    static let lossMild = 10.0
    static let lossClear = 20.0
    static let lossHigh = 30.0
    /// 行程变异系数：≤ 5% 一致，> 10% 波动明显
    static let romCVGood = 0.05
    static let romCVBad = 0.10
    /// 深蹲最低点躯干前倾：> 55° 视为前倾很大；同一组内比第一次增加 ≥ 10° 视为越做越前倾
    static let torsoHigh = 55.0
    static let torsoIncrease = 10.0

    static func isSquat(_ name: String) -> Bool { name.contains("蹲") }

    /// - Parameters:
    ///   - metres: 长度单位是否为米（视频未标定时为像素）
    ///   - directionKnown: 水平方向的正负是否已知（正 = 向前）
    static func summarize(exerciseName: String, source: Source, metres: Bool, directionKnown: Bool,
                          reps: [LiftRepMetrics]) -> LiftSummary {
        guard !reps.isEmpty else {
            return LiftSummary(headline: "没有识别到完整的动作", stability: nil,
                               lines: [.init(level: .info, text: source == .watch
                                             ? "开始和结束时保持静止，每次动作的竖直行程至少 10 cm。"
                                             : "确认杠铃端全程在画面内，且标记点在杠铃片中心。")],
                               suggestions: [], driftReps: [])
        }
        func len(_ v: Double) -> String { metres ? String(format: "%.1f cm", abs(v) * 100) : String(format: "%.0f px", abs(v)) }
        func list(_ idx: [Int]) -> String { idx.map { "第 \($0)" }.joined(separator: "、") + " 次" }
        let squat = isSquat(exerciseName)
        var lines: [LiftSummary.Line] = []
        var suggestions: [String] = []
        var head: [String] = ["\(reps.count) 次"]

        // 速度
        let velocities = reps.compactMap(\.meanVelocity)
        if velocities.count == reps.count, let best = velocities.max(), let bestRep = reps.first(where: { $0.meanVelocity == best }) {
            let mean = velocities.reduce(0, +) / Double(velocities.count)
            let peak = reps.compactMap(\.peakVelocity).max() ?? best
            head.append(String(format: "均速 %.2f m/s", mean))
            lines.append(.init(level: .info, text: String(format: "向心平均速度 %.2f m/s，最快第 %d 次 %.2f m/s，峰值速度最高 %.2f m/s。",
                                                          mean, bestRep.index, best, peak)))
            if reps.count >= 2, best > 0, let last = velocities.last {
                let loss = max(0, (best - last) / best * 100)
                let text = String(format: "速度损失 %.0f%%（最快一次 → 最后一次）", loss)
                if loss < lossMild {
                    lines.append(.init(level: .good, text: text + "，速度保持得很好。"))
                } else if loss < lossClear {
                    lines.append(.init(level: .info, text: text + "，有一定疲劳，适合力量训练的范围。"))
                } else if loss < lossHigh {
                    lines.append(.init(level: .warning, text: text + "，疲劳明显。"))
                } else {
                    lines.append(.init(level: .warning, text: text + "，已接近力竭。"))
                    suggestions.append("速度损失超过 30%：以力量为目标时，可在速度比最快一次下降约 20% 时结束本组，或减少每组次数。")
                }
            }
            if mean < 0.3 {
                lines.append(.init(level: .info, text: "平均速度低于 0.3 m/s，接近这个动作的最大重量。"))
            }
        } else {
            lines.append(.init(level: .info, text: "未标定尺寸，不显示速度（m/s）。"))
        }

        // 行程一致性
        let roms = reps.map(\.rom)
        let meanROM = roms.reduce(0, +) / Double(roms.count)
        head.append("行程 " + len(meanROM))
        if reps.count >= 2, meanROM > 0 {
            let sd = (roms.map { ($0 - meanROM) * ($0 - meanROM) }.reduce(0, +) / Double(roms.count)).squareRoot()
            let cv = sd / meanROM
            let median = roms.sorted()[roms.count / 2]
            let shallow = reps.filter { $0.rom < 0.9 * median }.map(\.index)
            if cv <= romCVGood {
                lines.append(.init(level: .good, text: "每次行程一致（平均 \(len(meanROM))）。"))
            } else if cv <= romCVBad && shallow.isEmpty {
                lines.append(.init(level: .info, text: String(format: "行程略有波动（变异 %.0f%%）。", cv * 100)))
            } else {
                let extra = shallow.isEmpty ? "" : "，\(list(shallow))明显偏浅"
                lines.append(.init(level: .warning, text: String(format: "行程不一致（变异 %.0f%%）", cv * 100) + extra + "。"))
                suggestions.append(squat ? "每次蹲到相同深度，可以用箱子或镜子里的标记作参考。" : "保持每次动作的幅度一致，不要越做越短。")
            }
        }

        // 水平稳定度
        let rmsValues = reps.map(\.horizontal.rms).sorted()
        let medianRMS = rmsValues[rmsValues.count / 2]
        let stable = metres ? stableRMS : stableRatio * meanROM
        let fair = metres ? fairRMS : fairRatio * meanROM
        let stability: LiftStability = medianRMS <= stable ? .stable : medianRMS <= fair ? .fair : .shaky
        head.append("水平" + stability.rawValue)
        let straight = reps.map(\.horizontal.straightness).reduce(0, +) / Double(reps.count)
        let stabilityText = "水平稳定度：\(stability.rawValue)（偏离起始竖线的均方根 \(len(medianRMS))，轨迹笔直度 \(String(format: "%.0f%%", straight * 100))）。"
        lines.append(.init(level: stability == .stable ? .good : stability == .fair ? .info : .warning, text: stabilityText))

        // 前后偏移
        let limit = metres ? driftLimit : driftLimitRatio * meanROM
        let drift = reps.filter { abs($0.horizontal.maxDeviation) > limit }
        let driftIdx = drift.map(\.index)
        if drift.isEmpty {
            lines.append(.init(level: .good, text: "每次水平偏移都在 \(len(limit)) 以内，杠铃基本沿竖线移动。"))
        } else {
            let worst = drift.max { abs($0.horizontal.maxDeviation) < abs($1.horizontal.maxDeviation) }!
            let forward = directionKnown && drift.allSatisfy { $0.horizontal.maxDeviation > 0 }
            let backward = directionKnown && drift.allSatisfy { $0.horizontal.maxDeviation < 0 }
            let dir = forward ? "向前" : backward ? "向后" : ""
            var text = "\(list(driftIdx))杠铃\(dir)偏离起始竖线超过 \(len(limit))（最大第 \(worst.index) 次 \(len(worst.horizontal.maxDeviation))）"
            if squat && !backward { text += "，深蹲时这通常意味着身体前倾过多或起身时臀部先起" }
            lines.append(.init(level: .warning, text: text + "。"))
            suggestions.append(squat
                ? "让杠铃始终在脚掌中部上方：下蹲时膝盖向前、向外，起身时胸口和臀部同时上升。"
                : "控制杠铃沿竖直线移动，必要时稍降重量练习轨迹。")
        }
        if stability == .shaky, drift.isEmpty {
            suggestions.append("水平晃动较大：放慢离心、全程收紧核心和背部，稳定后再加速向上。")
        }

        // 躯干前倾（只有视频姿态识别）
        let angles = reps.compactMap { r in r.torsoAngle.map { (r.index, $0) } }
        if !angles.isEmpty {
            let mean = angles.map(\.1).reduce(0, +) / Double(angles.count)
            var text = String(format: "最低点躯干与竖直夹角平均 %.0f°", mean)
            var level = LiftSummary.Level.info
            if squat {
                let high = angles.filter { $0.1 > torsoHigh }.map(\.0)
                if !high.isEmpty {
                    text += "，\(list(high))前倾超过 \(Int(torsoHigh))°"
                    level = .warning
                }
                if let first = angles.first, let last = angles.last, angles.count >= 2, last.1 - first.1 >= torsoIncrease {
                    text += String(format: "，越做越前倾（第 %d 次比第 %d 次多 %.0f°）", last.0, first.0, last.1 - first.1)
                    level = .warning
                }
            }
            lines.append(.init(level: level, text: text + "（由画面中的人体姿态估计）。"))
            if level == .warning, squat, !suggestions.contains(where: { $0.contains("脚掌中部") }) {
                suggestions.append("前倾偏大：加强核心和上背部，挺胸，必要时降低重量或尝试稍宽站距。")
            }
        }

        if source == .watch {
            lines.append(.init(level: .info, text: "手表测的是手腕，不是杠铃中心；水平数据只供参考。"))
        }
        if suggestions.isEmpty {
            suggestions.append(stability == .stable ? "动作稳定、速度保持良好，可以考虑小幅加重。" : "整体不错，继续保持动作的一致性。")
        }
        return LiftSummary(headline: head.joined(separator: " · "), stability: stability, lines: lines,
                           suggestions: Array(suggestions.prefix(2)), driftReps: driftIdx)
    }
}
