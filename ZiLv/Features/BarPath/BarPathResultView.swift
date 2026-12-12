import SwiftUI
import AVKit
import Charts

/// 结果页需要的全部数据：新分析和历史记录共用。修改姿态 / 调整 / 体重后自动重新计算
struct BarPathRecording {
    var videoURL: URL
    /// 原始跟踪轨迹（未调整）
    var rawPoints: [BarPathPoint] { didSet { recompute() } }
    var videoSize: CGSize
    var fps: Double
    var pixelsPerMetre: Double
    var exerciseName: String
    /// 逐帧人体姿态（约 15 Hz）
    var poses: [PoseFrame] { didSet { recompute() } }
    var adjustments: BarPathAdjustments { didSet { if adjustments != oldValue { recompute() } } }
    /// 体重、杠铃重量（kg），用于人 + 杠铃系统重心
    var bodyWeightKg: Double { didSet { if bodyWeightKg != oldValue { recompute() } } }
    var barWeightKg: Double
    var female: Bool { didSet { if female != oldValue { recompute() } } }

    /// 应用调整后的轨迹与分析
    private(set) var points: [BarPathPoint] = []
    private(set) var analysis = BarPathMetrics.Result()
    private(set) var body = BarPathBodyAnalysis()

    init(videoURL: URL, points: [BarPathPoint], videoSize: CGSize, fps: Double, pixelsPerMetre: Double,
         exerciseName: String = "", poses: [PoseFrame] = [], adjustments: BarPathAdjustments = BarPathAdjustments(),
         bodyWeightKg: Double = 0, barWeightKg: Double = 0, female: Bool = false) {
        self.exerciseName = exerciseName
        self.videoURL = videoURL
        self.rawPoints = points
        self.videoSize = videoSize
        self.fps = fps
        self.pixelsPerMetre = pixelsPerMetre
        self.poses = poses
        self.adjustments = adjustments
        self.bodyWeightKg = bodyWeightKg
        self.barWeightKg = barWeightKg
        self.female = female
        recompute()
    }

    init(session: BarPathSession) {
        self.init(videoURL: session.videoURL, points: session.rawPoints,
                  videoSize: CGSize(width: session.videoWidth, height: session.videoHeight),
                  fps: session.fps, pixelsPerMetre: session.pixelsPerMetre, exerciseName: session.exerciseName,
                  poses: session.poses, adjustments: session.adjustments,
                  bodyWeightKg: session.bodyWeightKg, barWeightKg: session.weightKg)
    }

    /// 归一化 x → 物理单位（米或像素）
    var xUnit: Double { Double(videoSize.width) / (pixelsPerMetre > 0 ? pixelsPerMetre : 1) }

    /// 姿态回退点占比
    var fallbackRatio: Double {
        rawPoints.isEmpty ? 0 : Double(rawPoints.filter(\.isPoseFallback).count) / Double(rawPoints.count)
    }

    private mutating func recompute() {
        points = adjustments.apply(to: rawPoints)
        analysis = BarPathMetrics.analyze(points: points, videoSize: videoSize, pixelsPerMetre: pixelsPerMetre)
        body = BarPathBodyAnalysis.compute(analysis: analysis, poses: poses, exerciseName: exerciseName,
                                           videoSize: videoSize, xUnit: xUnit,
                                           bodyKg: bodyWeightKg > 0 ? bodyWeightKg : 70, barKg: barWeightKg,
                                           female: female, comKeys: adjustments.com)
    }
}

/// 数值格式：已标定显示厘米 / 米每秒，未标定显示像素且不显示速度
struct BarPathFormat {
    var calibrated: Bool
    func length(_ v: Double) -> String {
        calibrated ? String(format: "%.1f cm", v * 100) : String(format: "%.0f px", v)
    }
    func velocity(_ v: Double?) -> String {
        guard calibrated, let v else { return "—" }
        return String(format: "%.2f m/s", v)
    }
    static func percent(_ v: Double?) -> String { v.map { String(format: "%.0f%%", $0) } ?? "—" }

    static let repColors: [Color] = [.orange, .cyan, .green, .pink, .yellow, .purple, .mint, .red]
    static func color(forRep index: Int?) -> Color {
        guard let index else { return .gray }
        return repColors[(index - 1) % repColors.count]
    }
}

/// 播放器 + 当前时间
@MainActor @Observable
final class BarPathPlayback {
    let player: AVPlayer
    var time: Double = 0
    @ObservationIgnored private var token: Any?

    init(url: URL) {
        player = AVPlayer(url: url)
        token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.time = t.seconds }
        }
    }

    func seek(to t: Double) {
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        time = t
    }

    func stop() {
        player.pause()
        if let token { player.removeTimeObserver(token) }
        token = nil
    }
}

struct BarPathResultView: View {
    @Binding var recording: BarPathRecording
    var title = "分析结果"
    /// 传入时在右上角显示「保存」
    var onSave: (() -> Void)?

    @State private var playback: BarPathPlayback?
    @State private var analyzingPose = false
    @State private var poseProgress: Double?
    @State private var poseTried = false
    @State private var showAdjust = false
    private var analysis: BarPathMetrics.Result { recording.analysis }
    private var bodyAnalysis: BarPathBodyAnalysis { recording.body }
    private var pose: BarPathPose.Result { recording.body.pose }
    private var kind: LiftPathReport.Kind { LiftPathReport.kind(of: recording.exerciseName) }
    private var format: BarPathFormat { BarPathFormat(calibrated: analysis.calibrated) }
    private var videoExists: Bool { FileManager.default.fileExists(atPath: recording.videoURL.path) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LiftSummaryCard(summary: liftSummary, analyzingPose: analyzingPose, poseProgress: poseProgress)
                videoSection
                summaryCard
                if !analysis.reps.isEmpty { repsCard }
                chartCard
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onSave {
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: onSave) }
            }
        }
        .task {
            if playback == nil, videoExists { playback = BarPathPlayback(url: recording.videoURL) }
        }
        .task {
            // 旧记录没有逐帧姿态：补做一次人体姿态识别（估计重心、脚掌位置、躯干前倾和朝向）
            guard recording.poses.isEmpty, !poseTried, videoExists, !analysis.reps.isEmpty else { return }
            poseTried = true
            analyzingPose = true
            let url = recording.videoURL
            let frames = try? await Task.detached(priority: .utility) {
                try await BarPathPoseDetector.extract(url: url) { p in
                    Task { @MainActor in poseProgress = p }
                }
            }.value
            analyzingPose = false
            poseProgress = nil
            if let frames, !frames.isEmpty { recording.poses = frames }
        }
        .sheet(isPresented: $showAdjust) {
            BarPathAdjustView(recording: $recording)
        }
        .onDisappear { playback?.stop(); playback = nil }
    }

    // MARK: 视频与轨迹叠加

    @ViewBuilder private var videoSection: some View {
        let aspect = recording.videoSize.height > 0 ? recording.videoSize.width / recording.videoSize.height : 9.0 / 16
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let playback {
                    VideoPlayer(player: playback.player) {
                        overlay(time: playback.time)
                    }
                } else {
                    ZStack {
                        Color.black
                        overlay(time: .infinity)
                        if !videoExists {
                            Text("视频文件不存在，仅显示轨迹").font(.caption).foregroundStyle(.white.opacity(0.7))
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(8)
                        }
                    }
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxHeight: 460)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            legend
            if videoExists, !recording.rawPoints.isEmpty {
                Button { showAdjust = true } label: {
                    Label(recording.adjustments.isEmpty ? "调整杠铃 / 重心位置" : "调整杠铃 / 重心位置（已调整）",
                          systemImage: "hand.draw")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func overlay(time: Double) -> BarPathOverlay {
        BarPathOverlay(analysis: analysis, time: time, com: bodyAnalysis.com, midfootX: bodyAnalysis.midfootX,
                       points: recording.points)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                legendItem(Circle().fill(BarPathFormat.color(forRep: 1)), "杠铃（按次着色）")
                if !bodyAnalysis.com.isEmpty {
                    legendItem(Rectangle().fill(BarPathOverlay.comColor).rotationEffect(.degrees(45)), "重心（人+杠铃）")
                }
                if bodyAnalysis.midfootX != nil {
                    legendItem(Rectangle().fill(.secondary).frame(width: 2), "脚掌中部")
                }
                if recording.fallbackRatio > 0 {
                    legendItem(Circle().fill(BarPathOverlay.fallbackColor), "姿态估计")
                }
            }
            .font(.caption2)
            if !bodyAnalysis.com.isEmpty {
                Text("重心由画面中的人体关节按节段质量比例（de Leva 1996）估计，再与杠铃按重量合成（体重 \(Int(recording.bodyWeightKg > 0 ? recording.bodyWeightKg : 70)) kg、杠铃 \(Int(recording.barWeightKg)) kg）。需要从侧面拍摄、全身可见，结果为估计值；可点「调整」手动修正。")
                    .font(.caption2).foregroundStyle(.tertiary)
            } else if BodyCOM.applies(to: recording.exerciseName), !recording.poses.isEmpty {
                Text("没有识别到完整的人体（需要侧面拍摄、全身入镜），无法估计重心。")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    private func legendItem(_ mark: some View, _ text: String) -> some View {
        HStack(spacing: 4) {
            mark.frame(width: 8, height: 8)
            Text(text).foregroundStyle(.secondary)
        }
    }

    // MARK: 总结

    private var metrics: [LiftRepMetrics] {
        analysis.liftMetrics(forwardSign: pose.forwardSign, torsoAngles: pose.torsoAngles, body: bodyAnalysis.reps)
    }

    private var liftSummary: LiftSummary {
        LiftPathReport.summarize(exerciseName: recording.exerciseName, source: .video, metres: analysis.calibrated,
                                 directionKnown: pose.forwardSign != nil, reps: metrics)
    }

    /// 已知朝向时让「向前」为正
    private func forwardDeviation(_ rep: BarPathMetrics.Rep) -> Double {
        (pose.forwardSign ?? 1) * rep.horizontal.maxDeviation
    }

    // MARK: 摘要

    private var summaryCard: some View {
        Card {
            HStack {
                Text("数据").font(.headline)
                Spacer()
                if let pattern = analysis.pattern { Text(pattern.rawValue).font(.caption).foregroundStyle(.secondary) }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                stat("次数", "\(analysis.reps.count)")
                stat("竖直总行程", format.length(analysis.totalROM))
                stat("最大水平偏移", format.length(analysis.maxHorizontalDeviation))
                stat("平均速度", format.velocity(analysis.meanVelocity))
                stat("最快一次", format.velocity(analysis.bestMeanVelocity))
                stat("速度损失", BarPathFormat.percent(analysis.velocityLossFromBest))
            }
            if analysis.reps.count >= 2 {
                Text("速度损失：首次→末次 \(BarPathFormat.percent(analysis.velocityLossFromFirst))，最快→末次 \(BarPathFormat.percent(analysis.velocityLossFromBest))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !analysis.calibrated {
                Label("未标定尺寸：距离以像素显示，不显示 m/s 速度", systemImage: "ruler")
                    .font(.caption).foregroundStyle(.orange)
            }
            if recording.fallbackRatio > 0.01 {
                Label(String(format: "有 %.0f%% 的帧杠铃片跟踪不可靠，改用人体姿态估计的杠铃位置（橙色点），精度较低", recording.fallbackRatio * 100),
                      systemImage: "figure.stand")
                    .font(.caption).foregroundStyle(.orange)
            }
            if analysis.lowConfidenceRatio > 0.1 {
                Label(String(format: "有 %.0f%% 的帧跟踪不可靠，结果可能偏差", analysis.lowConfidenceRatio * 100),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if analysis.reps.isEmpty {
                Text("没有识别到完整的动作次数。请确认杠铃端全程在画面内，且标记点在杠铃片中心。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(String(format: "%.0f×%.0f · %.0f fps · %d 帧", recording.videoSize.width, recording.videoSize.height,
                        recording.fps, recording.rawPoints.count))
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func summaryDrift(_ rep: BarPathMetrics.Rep) -> Bool { liftSummary.driftReps.contains(rep.index) }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 每次动作

    private func signed(_ v: Double?) -> String {
        guard let v else { return "—" }
        return (v < 0 ? "-" : "+") + format.length(abs(v))
    }

    private var repsCard: some View {
        let byIndex = Dictionary(uniqueKeysWithValues: metrics.map { ($0.index, $0) })
        let midfoot = kind != .freePath && !bodyAnalysis.reps.isEmpty
        let showCOM = midfoot && bodyAnalysis.reps.values.contains { $0.comToMidfoot != nil }
        let showTorso = !pose.torsoAngles.isEmpty
        return Card {
            Text("每次动作（向心阶段）").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("次").gridColumnAlignment(.leading)
                    Text("行程"); Text("均速"); Text("峰速")
                    if kind == .freePath {
                        Text("水平"); Text("偏离均值")
                    } else if midfoot {
                        Text("杠铃"); if showCOM { Text("重心") }; Text("晃动")
                    } else {
                        Text(pose.forwardSign != nil ? "前后" : "偏移"); Text("晃动")
                    }
                    if showTorso { Text("前倾") }
                }
                .font(.caption2).foregroundStyle(.secondary)
                ForEach(analysis.reps) { rep in
                    let m = byIndex[rep.index]
                    let b = bodyAnalysis.reps[rep.index]
                    GridRow {
                        HStack(spacing: 4) {
                            Circle().fill(BarPathFormat.color(forRep: rep.index)).frame(width: 8, height: 8)
                            Text("\(rep.index)")
                        }
                        Text(format.length(rep.rom))
                        Text(format.velocity(rep.meanVelocity))
                        Text(format.velocity(rep.peakVelocity))
                        if kind == .freePath {
                            Text(format.length(abs(rep.horizontal.maxDeviation)))
                            Text(m?.pathDeviation.map(format.length) ?? "—")
                        } else if midfoot {
                            Text(signed(b?.barToMidfoot)).foregroundStyle(summaryDrift(rep) ? .orange : .primary)
                            if showCOM { Text(signed(b?.comToMidfoot)) }
                            Text(format.length(rep.horizontal.rms))
                        } else {
                            Text(signed(forwardDeviation(rep))).foregroundStyle(summaryDrift(rep) ? .orange : .primary)
                            Text(format.length(rep.horizontal.rms))
                        }
                        if showTorso {
                            Text(pose.torsoAngles[rep.index].map { String(format: "%.0f°", $0) } ?? "—")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .contentShape(Rectangle())
                    .onTapGesture { playback?.seek(to: rep.start) }
                }
            }
            .frame(maxWidth: .infinity)
            Text(repsFootnote(midfoot: midfoot, com: showCOM))
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func repsFootnote(midfoot: Bool, com: Bool) -> String {
        var s = "点按某一行可跳到该次动作。"
        if kind == .freePath {
            s += "水平：该次动作中相对起点的最大水平移动（卧推 J 形、推举绕头都会有一定水平移动）；偏离均值：该次轨迹与整组平均轨迹的差别，越小越一致。"
        } else if midfoot {
            s += "杠铃 / 重心：最低点时相对脚掌中部竖线的水平位置（正 = 向前，由脚踝位置推算）；晃动：偏离起始竖线的均方根。"
            if com { s += "重心为人 + 杠铃系统重心的估计值。" }
        } else {
            s += "偏移：该次动作中相对起始竖线的最大水平偏移（从侧面拍摄时即前后方向\(pose.forwardSign != nil ? "，正 = 向前" : "，正 = 画面右侧")）；晃动：偏离起始竖线的均方根。"
        }
        if !pose.torsoAngles.isEmpty { s += "前倾：最低点躯干与竖直的夹角（人体姿态估计）。" }
        return s
    }

    // MARK: 速度曲线

    private struct ChartPoint: Identifiable {
        var id: Int
        var t: Double
        var v: Double
        var run: Int
        var rep: Int?
    }

    /// 抽稀到约 600 个点；按「连续属于同一次动作」分段着色
    private var chartPoints: [ChartPoint] {
        let samples = analysis.samples
        let step = max(1, samples.count / 600)
        var run = 0, lastRep: Int?? = .none
        return stride(from: 0, to: samples.count, by: step).map { i in
            let rep = analysis.rep(at: samples[i].t)?.index
            if let last = lastRep, last != rep { run += 1 }
            lastRep = .some(rep)
            return ChartPoint(id: i, t: samples[i].t, v: samples[i].vy, run: run, rep: rep)
        }
    }

    private var chartCard: some View {
        Card {
            Text(analysis.calibrated ? "竖直速度（m/s）" : "竖直速度（像素/秒，相对值）").font(.headline)
            Chart {
                ForEach(chartPoints) { p in
                    LineMark(x: .value("时间", p.t), y: .value("速度", p.v), series: .value("段", p.run))
                        .foregroundStyle(BarPathFormat.color(forRep: p.rep))
                }
                RuleMark(y: .value("零", 0)).foregroundStyle(.secondary.opacity(0.5))
                if let playback {
                    RuleMark(x: .value("当前", playback.time)).foregroundStyle(.primary.opacity(0.6))
                }
            }
            .chartXAxisLabel("秒")
            .frame(height: 200)
            Text("向上为正。彩色段为识别出的各次动作，颜色与视频中的轨迹一致。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

/// 视频上的轨迹叠加：浅色全程轨迹 + 到当前时刻为止的彩色轨迹 + 当前点；重心轨迹（虚线）和脚掌中部竖线
struct BarPathOverlay: View {
    let analysis: BarPathMetrics.Result
    let time: Double
    var com: [COMSample] = []
    var midfootX: Double?
    /// 用于标出姿态回退的帧
    var points: [BarPathPoint] = []

    static let comColor = Color(red: 0.85, green: 0.35, blue: 1)
    static let fallbackColor = Color.orange

    var body: some View {
        Canvas { ctx, size in
            if let midfootX {
                var line = Path()
                line.move(to: CGPoint(x: midfootX * size.width, y: 0))
                line.addLine(to: CGPoint(x: midfootX * size.width, y: size.height))
                ctx.stroke(line, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
            }

            if com.count >= 2 {
                func cp(_ s: COMSample) -> CGPoint { CGPoint(x: s.x * size.width, y: s.y * size.height) }
                var all = Path()
                all.addLines(com.map(cp))
                ctx.stroke(all, with: .color(Self.comColor.opacity(0.3)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                let played = com.filter { $0.t <= time }
                if played.count >= 2 {
                    var p = Path()
                    p.addLines(played.map(cp))
                    ctx.stroke(p, with: .color(Self.comColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 3]))
                }
                if let cur = BarPathBodyAnalysis.value(at: min(time, com.last!.t), in: com) {
                    let c = CGPoint(x: cur.x * size.width, y: cur.y * size.height)
                    var d = Path()
                    d.move(to: CGPoint(x: c.x, y: c.y - 7)); d.addLine(to: CGPoint(x: c.x + 7, y: c.y))
                    d.addLine(to: CGPoint(x: c.x, y: c.y + 7)); d.addLine(to: CGPoint(x: c.x - 7, y: c.y)); d.closeSubpath()
                    ctx.fill(d, with: .color(Self.comColor))
                    ctx.stroke(d, with: .color(.black.opacity(0.6)), lineWidth: 1.5)
                }
            }

            let samples = analysis.samples
            guard samples.count >= 2 else { return }
            func pt(_ s: BarPathMetrics.Sample) -> CGPoint { CGPoint(x: s.nx * size.width, y: s.ny * size.height) }

            var full = Path()
            full.addLines(samples.map(pt))
            ctx.stroke(full, with: .color(.white.opacity(0.25)), lineWidth: 1.5)

            // 按动作分段绘制已播放部分
            var i = 0
            while i < samples.count - 1, samples[i].t <= time {
                let rep = analysis.rep(at: samples[i].t)?.index
                var seg = Path()
                seg.move(to: pt(samples[i]))
                var j = i + 1
                while j < samples.count, samples[j].t <= time {
                    seg.addLine(to: pt(samples[j]))
                    if analysis.rep(at: samples[j].t)?.index != rep { break }
                    j += 1
                }
                ctx.stroke(seg, with: .color(BarPathFormat.color(forRep: rep)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                i = j
            }

            let currentIndex = samples.lastIndex { $0.t <= time } ?? 0
            let current = samples[currentIndex]
            let fallback = currentIndex < points.count && points[currentIndex].isPoseFallback
            let p = pt(current)
            let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            ctx.fill(dot, with: .color(fallback ? Self.fallbackColor : current.lowConfidence ? .gray : .white))
            ctx.stroke(dot, with: .color(.black.opacity(0.6)), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}
