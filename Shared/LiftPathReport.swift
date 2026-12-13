import Foundation

// MARK: - 轨迹报告：水平稳定度指标 + 本地规则生成的中文总结（视频和手表共用，纯计算，便于测试）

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

    /// 各次动作轨迹相对整组平均轨迹的偏离（均方根，单位同输入）：衡量每次动作走的路线是否一致。
    /// 每次轨迹按时间比例重采样成 `samples` 个点，水平位移相对该次开始位置；不足 2 次返回 nil。
    /// 不关心轨迹本身是否竖直（卧推的 J 形、推举绕头都可以），也不依赖水平方向的正负。
    static func pathDeviations(_ paths: [[Double]], samples: Int = 30) -> [Double]? {
        let valid = paths.filter { $0.count >= 2 }
        guard paths.count >= 2, valid.count == paths.count else { return nil }
        let resampled = paths.map { h -> [Double] in
            (0..<samples).map { k in
                let f = Double(k) / Double(samples - 1) * Double(h.count - 1)
                let i = min(Int(f), h.count - 2), w = f - Double(i)
                return h[i] * (1 - w) + h[i + 1] * w - h[0]
            }
        }
        let mean = (0..<samples).map { k in resampled.map { $0[k] }.reduce(0, +) / Double(resampled.count) }
        return resampled.map { r in
            (zip(r, mean).map { ($0 - $1) * ($0 - $1) }.reduce(0, +) / Double(samples)).squareRoot()
        }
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
    /// 相对本次开始位置的水平指标
    var horizontal: LiftHorizontal
    /// 动作最低点躯干与竖直方向的夹角（度，只有视频 + 人体姿态识别时有）
    var torsoAngle: Double?
    /// 本次轨迹相对整组平均轨迹的偏离（均方根），衡量次与次之间是否一致
    var pathDeviation: Double?
    /// 杠铃相对脚掌中部竖线的水平位置（正 = 向前）：最低点时 / 整次动作中偏离最大时（带符号）。只有视频 + 人体姿态时有
    var barToMidfoot: Double?
    var barToMidfootMax: Double?
    /// 人 + 杠铃系统重心相对脚掌中部竖线的水平位置（正 = 向前）：最低点时 / 偏离最大时
    var comToMidfoot: Double?
    var comToMidfootMax: Double?
}

enum LiftStability: String, Sendable {
    case stable = "稳"
    case fair = "一般"
    case shaky = "晃动大"

    /// 用作「轨迹一致性」评级时的文字
    var consistencyText: String {
        switch self {
        case .stable: "一致"
        case .fair: "一般"
        case .shaky: "不一致"
        }
    }
}

struct LiftSummary: Sendable {
    enum Level: Sendable { case good, info, warning }
    struct Line: Hashable, Sendable {
        var level: Level
        var text: String
    }

    var headline: String
    /// 水平稳定度（相对每次开始的竖线）；卧推 / 推举等本来就不走竖线的动作为 nil
    var stability: LiftStability?
    var lines: [Line]
    var suggestions: [String]
    /// 偏移超过阈值的动作序号
    var driftReps: [Int]
    /// 次与次之间轨迹是否一致（至少 2 次）
    var consistency: LiftStability?
    /// 自定义评级标签（正面分析的左右平衡）
    var badgeOverride: (text: String, rating: LiftStability)? = nil
    /// 卡片右上角的评级标签
    var badge: (text: String, rating: LiftStability)? {
        if let badgeOverride { return badgeOverride }
        if let stability { return ("水平 " + stability.rawValue, stability) }
        if let consistency { return ("轨迹 " + consistency.consistencyText, consistency) }
        return nil
    }
}

enum LiftPathReport {
    enum Source: Sendable { case video, watch }

    /// 动作类型：决定用哪种参考线判断水平偏移
    enum Kind: Sendable {
        /// 深蹲：杠铃应在脚掌中部上方竖直移动
        case squat
        /// 硬拉类（含罗马尼亚硬拉）：同样应贴着脚掌中部上方的竖线
        case hinge
        /// 卧推、推举、划船等：轨迹本来就不是竖线（卧推 J 形、推举绕过头部），只看形状和一致性
        case freePath
    }

    static func kind(of name: String) -> Kind {
        if name.contains("蹲") { return .squat }
        if name.contains("硬拉") { return .hinge }
        return .freePath
    }

    // 以下阈值都是经验值，需要用真实视频继续校准。
    // 单位：米；未标定的视频改用相对竖直行程的比例（按 50 cm 行程换算）。
    /// 无脚部参考时的退路：杠铃相对本次开始位置的偏移超过 5 cm 视为明显偏离
    static let driftLimit = 0.05
    static let driftLimitRatio = 0.10
    /// 杠铃偏离脚掌中部竖线超过 5 cm 视为明显偏离（深蹲 / 硬拉时杠铃应大致在脚掌中部上方）
    static let midfootBarLimit = 0.05
    static let midfootBarLimitRatio = 0.10
    /// 最低点人 + 杠铃系统重心偏离脚掌中部超过 5 cm 视为重心明显前移 / 后移（站立时重心投影应落在脚掌内，越靠中部越稳）
    static let midfootCOMLimit = 0.05
    static let midfootCOMLimitRatio = 0.10
    /// 偏移均方根：≤ 2 cm 稳，≤ 4 cm 一般，更大为晃动大
    static let stableRMS = 0.02
    static let fairRMS = 0.04
    static let stableRatio = 0.04
    static let fairRatio = 0.08
    /// 轨迹一致性（每次轨迹相对整组平均轨迹的均方根）：≤ 1.5 cm 一致，≤ 3 cm 一般
    static let consistentDeviation = 0.015
    static let fairDeviation = 0.03
    static let consistentRatio = 0.03
    static let fairDeviationRatio = 0.06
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

    static func isSquat(_ name: String) -> Bool { kind(of: name) == .squat }

    /// - Parameters:
    ///   - metres: 长度单位是否为米（视频未标定时为像素）
    ///   - directionKnown: 水平方向的正负是否已知（正 = 向前）
    ///   - implement: 器械名（杠铃 / 哑铃 / 壶铃），用于总结文字
    ///   - midfootApplies: 「器械应在脚掌中部上方」是否适用（高脚杯深蹲等器械抱在胸前时不适用，只看重心）
    static func summarize(exerciseName: String, source: Source, metres: Bool, directionKnown: Bool,
                          reps: [LiftRepMetrics], implement: String = "杠铃", midfootApplies: Bool = true) -> LiftSummary {
        let bar = implement
        guard !reps.isEmpty else {
            return LiftSummary(headline: "没有识别到完整的动作", stability: nil,
                               lines: [.init(level: .info, text: source == .watch
                                             ? "开始和结束时保持静止，每次动作的竖直行程至少 10 cm。"
                                             : "确认\(bar)全程在画面内，且标记点在\(bar == "杠铃" ? "杠铃片" : bar)中心。")],
                               suggestions: [], driftReps: [])
        }
        func len(_ v: Double) -> String { metres ? String(format: "%.1f cm", abs(v) * 100) : String(format: "%.0f px", abs(v)) }
        func list(_ idx: [Int]) -> String { idx.map { "第 \($0)" }.joined(separator: "、") + " 次" }
        func side(_ v: Double) -> String { v >= 0 ? "前方" : "后方" }
        let kind = kind(of: exerciseName)
        let squat = kind == .squat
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

        // 轨迹一致性：每次轨迹相对整组平均轨迹（所有动作、视频和手表都适用）
        var consistency: LiftStability?
        let devs = reps.compactMap { r in r.pathDeviation.map { (r.index, $0) } }
        if devs.count == reps.count, devs.count >= 2 {
            let sorted = devs.map(\.1).sorted()
            let median = sorted[sorted.count / 2]
            let good = metres ? consistentDeviation : consistentRatio * meanROM
            let fair = metres ? fairDeviation : fairDeviationRatio * meanROM
            let rating: LiftStability = median <= good ? .stable : median <= fair ? .fair : .shaky
            consistency = rating
            let outliers = devs.filter { $0.1 > max(fair, 2 * median) }.map(\.0)
            var text = "每次轨迹的路线\(rating.consistencyText)（相对整组平均轨迹的偏离 \(len(median))）"
            if !outliers.isEmpty { text += "，\(list(outliers))和其他几次走的路线明显不同" }
            lines.append(.init(level: rating == .stable && outliers.isEmpty ? .good : rating == .shaky || !outliers.isEmpty ? .warning : .info,
                               text: text + "。"))
            if rating == .shaky || !outliers.isEmpty {
                suggestions.append("轨迹每次不一样：固定握距、站距和起始位置，先用较轻重量把路线练稳定。")
            }
        }

        var stability: LiftStability?
        var driftIdx: [Int] = []
        let rmsValues = reps.map(\.horizontal.rms).sorted()
        let medianRMS = rmsValues[rmsValues.count / 2]

        if kind == .freePath && source == .video {
            // 卧推 / 推举 / 划船：轨迹本来就不是竖线，不判断前后偏离，只描述形状
            let travel = reps.map { abs($0.horizontal.maxDeviation) }.reduce(0, +) / Double(reps.count)
            let straight = reps.map(\.horizontal.straightness).reduce(0, +) / Double(reps.count)
            var text = "轨迹形状：每次水平移动平均 \(len(travel))，笔直度 \(String(format: "%.0f%%", straight * 100))"
            if exerciseName.contains("卧推") {
                text += "。卧推的\(bar)通常从胸口斜向肩部上方推起（J 形），水平移动 5–15 cm 属正常"
            } else if exerciseName.contains("推举") {
                text += "。推举时\(bar)需要绕过头部，轨迹略弯属正常"
            }
            lines.append(.init(level: .info, text: text + "；这类动作不按竖线判断偏移，主要看每次是否一致。"))
            head.append(consistency.map { "轨迹" + $0.consistencyText } ?? "轨迹形状")
        } else {
            // 水平稳定度（相对每次开始的竖线）
            let stableLimit = metres ? stableRMS : stableRatio * meanROM
            let fairLimit = metres ? fairRMS : fairRatio * meanROM
            let rating: LiftStability = medianRMS <= stableLimit ? .stable : medianRMS <= fairLimit ? .fair : .shaky
            stability = rating
            head.append("水平" + rating.rawValue)
            let straight = reps.map(\.horizontal.straightness).reduce(0, +) / Double(reps.count)
            let what = source == .watch ? "水平晃动" : "水平稳定度"
            let note = source == .watch ? "（相对估计值）" : ""
            lines.append(.init(level: rating == .stable ? .good : rating == .fair ? .info : .warning,
                               text: "\(what)：\(rating.rawValue)（偏离起始竖线的均方根 \(len(medianRMS))，轨迹笔直度 \(String(format: "%.0f%%", straight * 100))）\(note)。"))

            if source == .video {
                let midfoot = reps.allSatisfy { $0.barToMidfootMax != nil && $0.barToMidfoot != nil }
                if midfoot {
                    // 以脚掌中部竖线为参考（由人体姿态估计的脚踝位置推算）
                    let limit = metres ? midfootBarLimit : midfootBarLimitRatio * meanROM
                    let off = midfootApplies ? reps.filter { abs($0.barToMidfootMax!) > limit } : []
                    driftIdx = off.map(\.index)
                    let bottom = reps.map { $0.barToMidfoot! }.reduce(0, +) / Double(reps.count)
                    if !midfootApplies {
                        // 器械抱在胸前（高脚杯等）本来就在脚掌前方，只看重心
                    } else if off.isEmpty {
                        lines.append(.init(level: .good, text: "\(bar)每次都在脚掌中部竖线 ±\(len(limit)) 以内（最低点平均在\(side(bottom)) \(len(bottom))）。"))
                    } else {
                        let worst = off.max { abs($0.barToMidfootMax!) < abs($1.barToMidfootMax!) }!
                        var text = "\(list(driftIdx))\(bar)偏离脚掌中部竖线超过 \(len(limit))（最大第 \(worst.index) 次，在\(side(worst.barToMidfootMax!)) \(len(worst.barToMidfootMax!))）"
                        if squat && worst.barToMidfootMax! > 0 { text += "，深蹲时这通常意味着身体前倾过多或起身时臀部先起" }
                        lines.append(.init(level: .warning, text: text + "。"))
                        suggestions.append(squat
                            ? "让\(bar)始终在脚掌中部上方：下蹲时膝盖向前、向外，起身时胸口和臀部同时上升。"
                            : "\(bar)贴近身体、沿脚掌中部上方的竖线移动，必要时稍降重量练习轨迹。")
                    }
                    let coms = reps.compactMap { r in r.comToMidfoot.map { (r.index, $0) } }
                    if !coms.isEmpty {
                        let comLimit = metres ? midfootCOMLimit : midfootCOMLimitRatio * meanROM
                        let forward = coms.filter { $0.1 > comLimit }.map(\.0)
                        let backward = coms.filter { $0.1 < -comLimit }.map(\.0)
                        let mean = coms.map(\.1).reduce(0, +) / Double(coms.count)
                        if forward.isEmpty && backward.isEmpty {
                            lines.append(.init(level: .good, text: "最低点重心（人 + \(bar)）都在脚掌中部 ±\(len(comLimit)) 以内（平均在\(side(mean)) \(len(mean))，由人体姿态估计）。"))
                        }
                        if !forward.isEmpty {
                            let worst = coms.filter { forward.contains($0.0) }.max { $0.1 < $1.1 }!
                            var text = "\(list(forward))最低点重心前移：在脚掌中部前方超过 \(len(comLimit))（最大第 \(worst.0) 次 \(len(worst.1))）"
                            if squat { text += "，容易被\(bar)带向前、脚跟离地" }
                            lines.append(.init(level: .warning, text: text + "（由人体姿态估计）。"))
                            suggestions.append(squat ? "重心前移：下蹲时重量压在整个脚掌，臀部向后坐，保持胸口抬起。"
                                                     : "重心前移：起始时让\(bar)位于脚掌中部上方，肩略在杠前，背部收紧。")
                        }
                        if !backward.isEmpty {
                            let worst = coms.filter { backward.contains($0.0) }.min { $0.1 < $1.1 }!
                            lines.append(.init(level: .warning, text: "\(list(backward))最低点重心后移：在脚掌中部后方超过 \(len(comLimit))（最大第 \(worst.0) 次 \(len(worst.1))），容易后仰、重心落到脚跟（由人体姿态估计）。"))
                        }
                    }
                } else {
                    // 没有脚部参考：退回以每次开始时的杠铃位置为参考
                    let limit = metres ? driftLimit : driftLimitRatio * meanROM
                    let drift = reps.filter { abs($0.horizontal.maxDeviation) > limit }
                    driftIdx = drift.map(\.index)
                    let ref = "（未识别到脚的位置，以每次开始时的\(bar)位置为参考）"
                    if drift.isEmpty {
                        lines.append(.init(level: .good, text: "每次水平偏移都在 \(len(limit)) 以内，\(bar)基本沿竖线移动\(ref)。"))
                    } else {
                        let worst = drift.max { abs($0.horizontal.maxDeviation) < abs($1.horizontal.maxDeviation) }!
                        let fwd = directionKnown && drift.allSatisfy { $0.horizontal.maxDeviation > 0 }
                        let bwd = directionKnown && drift.allSatisfy { $0.horizontal.maxDeviation < 0 }
                        let dir = fwd ? "向前" : bwd ? "向后" : ""
                        var text = "\(list(driftIdx))\(bar)\(dir)偏离起始竖线超过 \(len(limit))（最大第 \(worst.index) 次 \(len(worst.horizontal.maxDeviation))）"
                        if squat && !bwd { text += "，深蹲时这通常意味着身体前倾过多或起身时臀部先起" }
                        lines.append(.init(level: .warning, text: text + ref + "。"))
                        suggestions.append(squat
                            ? "让\(bar)始终在脚掌中部上方：下蹲时膝盖向前、向外，起身时胸口和臀部同时上升。"
                            : "控制\(bar)沿竖直线移动，必要时稍降重量练习轨迹。")
                    }
                }
            }
            if rating == .shaky, driftIdx.isEmpty {
                suggestions.append("水平晃动较大：放慢离心、全程收紧核心和背部，稳定后再加速向上。")
            }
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
            if level == .warning, squat, !suggestions.contains(where: { $0.contains("脚掌中部") || $0.contains("前倾") }) {
                suggestions.append("前倾偏大：加强核心和上背部，挺胸，必要时降低重量或尝试稍宽站距。")
            }
        }

        if source == .watch {
            lines.append(.init(level: .info, text: "手表测的是手腕，不是杠铃中心；水平位移由加速度积分得到，误差和信号同一量级、方向也不确定，只比较相对的晃动和每次是否一致，不判断前移或后移。"))
        }
        if suggestions.isEmpty {
            let fine = (stability ?? consistency ?? .stable) == .stable
            suggestions.append(fine ? "动作稳定、速度保持良好，可以考虑小幅加重。" : "整体不错，继续保持动作的一致性。")
        }
        return LiftSummary(headline: head.joined(separator: " · "), stability: stability, lines: lines,
                           suggestions: Array(suggestions.prefix(2)), driftReps: driftIdx, consistency: consistency)
    }
}
