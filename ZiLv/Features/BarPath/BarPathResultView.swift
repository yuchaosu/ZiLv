import SwiftUI
import AVKit
import Charts

/// 结果页需要的全部数据：新分析和历史记录共用
struct BarPathRecording {
    var videoURL: URL
    var points: [BarPathPoint]
    var videoSize: CGSize
    var fps: Double
    var pixelsPerMetre: Double
    var analysis: BarPathMetrics.Result
    var exerciseName: String

    init(videoURL: URL, points: [BarPathPoint], videoSize: CGSize, fps: Double, pixelsPerMetre: Double,
         exerciseName: String = "") {
        self.exerciseName = exerciseName
        self.videoURL = videoURL
        self.points = points
        self.videoSize = videoSize
        self.fps = fps
        self.pixelsPerMetre = pixelsPerMetre
        self.analysis = BarPathMetrics.analyze(points: points, videoSize: videoSize, pixelsPerMetre: pixelsPerMetre)
    }

    init(session: BarPathSession) {
        self.init(videoURL: session.videoURL, points: session.points,
                  videoSize: CGSize(width: session.videoWidth, height: session.videoHeight),
                  fps: session.fps, pixelsPerMetre: session.pixelsPerMetre, exerciseName: session.exerciseName)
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
    let recording: BarPathRecording
    var title = "分析结果"
    /// 传入时在右上角显示「保存」
    var onSave: (() -> Void)?

    @State private var playback: BarPathPlayback?
    @State private var pose: BarPathPose.Result?
    @State private var analyzingPose = false
    private var analysis: BarPathMetrics.Result { recording.analysis }
    private var format: BarPathFormat { BarPathFormat(calibrated: analysis.calibrated) }
    private var videoExists: Bool { FileManager.default.fileExists(atPath: recording.videoURL.path) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LiftSummaryCard(summary: liftSummary, analyzingPose: analyzingPose)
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
            // 深蹲 / 硬拉：识别每次最低点的人体姿态，估计躯干前倾并判断朝向
            guard pose == nil, videoExists, BarPathPose.applies(to: recording.exerciseName), !analysis.reps.isEmpty else { return }
            analyzingPose = true
            let bottoms = analysis.reps.map { (rep: $0.index, t: $0.concentricStart) }
            let url = recording.videoURL
            pose = await Task.detached(priority: .utility) { await BarPathPose.analyze(url: url, bottoms: bottoms) }.value
            analyzingPose = false
        }
        .onDisappear { playback?.stop(); playback = nil }
    }

    // MARK: 视频与轨迹叠加

    @ViewBuilder private var videoSection: some View {
        let aspect = recording.videoSize.height > 0 ? recording.videoSize.width / recording.videoSize.height : 9.0 / 16
        Group {
            if let playback {
                VideoPlayer(player: playback.player) {
                    BarPathOverlay(analysis: analysis, time: playback.time)
                }
            } else {
                ZStack {
                    Color.black
                    BarPathOverlay(analysis: analysis, time: .infinity)
                    if !videoExists {
                        Text("视频文件不存在，仅显示轨迹").font(.caption).foregroundStyle(.white.opacity(0.7))
                            .frame(maxHeight: .infinity, alignment: .bottom).padding(8)
                    }
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 460)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 总结

    private var liftSummary: LiftSummary {
        LiftPathReport.summarize(exerciseName: recording.exerciseName, source: .video, metres: analysis.calibrated,
                                 directionKnown: pose?.forwardSign != nil,
                                 reps: analysis.liftMetrics(forwardSign: pose?.forwardSign,
                                                            torsoAngles: pose?.torsoAngles ?? [:]))
    }

    /// 已知朝向时让「向前」为正
    private func forwardDeviation(_ rep: BarPathMetrics.Rep) -> Double {
        (pose?.forwardSign ?? 1) * rep.horizontal.maxDeviation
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
                        recording.fps, recording.points.count))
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

    private var repsCard: some View {
        Card {
            Text("每次动作（向心阶段）").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("次").gridColumnAlignment(.leading)
                    Text("行程"); Text("均速"); Text("峰速"); Text(pose?.forwardSign != nil ? "前后" : "偏移"); Text("晃动")
                    if pose?.torsoAngles.isEmpty == false { Text("前倾") }
                }
                .font(.caption2).foregroundStyle(.secondary)
                ForEach(analysis.reps) { rep in
                    GridRow {
                        HStack(spacing: 4) {
                            Circle().fill(BarPathFormat.color(forRep: rep.index)).frame(width: 8, height: 8)
                            Text("\(rep.index)")
                        }
                        Text(format.length(rep.rom))
                        Text(format.velocity(rep.meanVelocity))
                        Text(format.velocity(rep.peakVelocity))
                        Text((forwardDeviation(rep) < 0 ? "-" : "+") + format.length(abs(forwardDeviation(rep))))
                            .foregroundStyle(summaryDrift(rep) ? .orange : .primary)
                        Text(format.length(rep.horizontal.rms))
                        if let angles = pose?.torsoAngles, !angles.isEmpty {
                            Text(angles[rep.index].map { String(format: "%.0f°", $0) } ?? "—")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .contentShape(Rectangle())
                    .onTapGesture { playback?.seek(to: rep.start) }
                }
            }
            .frame(maxWidth: .infinity)
            Text("点按某一行可跳到该次动作。偏移：该次动作中相对起始竖线的最大水平偏移（从侧面拍摄时即前后方向\(pose?.forwardSign != nil ? "，正 = 向前" : "，正 = 画面右侧")）；晃动：偏离起始竖线的均方根；前倾：最低点躯干与竖直的夹角（人体姿态估计）。")
                .font(.caption2).foregroundStyle(.tertiary)
        }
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

/// 视频上的轨迹叠加：浅色全程轨迹 + 到当前时刻为止的彩色轨迹 + 当前点
struct BarPathOverlay: View {
    let analysis: BarPathMetrics.Result
    let time: Double

    var body: some View {
        Canvas { ctx, size in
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

            let current = samples.last { $0.t <= time } ?? samples[0]
            let p = pt(current)
            let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            ctx.fill(dot, with: .color(current.lowConfidence ? .gray : .white))
            ctx.stroke(dot, with: .color(.black.opacity(0.6)), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}
