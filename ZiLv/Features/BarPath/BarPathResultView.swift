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
    var implement: BarPathImplement
    var viewAngle: BarPathViewAngle
    /// 录像时手机的平均横滚（度）；nil = 没有记录（相册导入）
    var deviceRoll: Double?

    /// 应用调整后的轨迹与分析
    private(set) var points: [BarPathPoint] = []
    private(set) var analysis = BarPathMetrics.Result()
    /// 侧面：重心、脚掌中部、前倾
    private(set) var body = BarPathBodyAnalysis()
    /// 正面：左右平衡
    private(set) var frontal = BarPathFrontal.Result()
    var isFront: Bool { viewAngle == .front }

    init(videoURL: URL, points: [BarPathPoint], videoSize: CGSize, fps: Double, pixelsPerMetre: Double,
         exerciseName: String = "", poses: [PoseFrame] = [], adjustments: BarPathAdjustments = BarPathAdjustments(),
         bodyWeightKg: Double = 0, barWeightKg: Double = 0, female: Bool = false,
         implement: BarPathImplement = .barbell, viewAngle: BarPathViewAngle = .side, deviceRoll: Double? = nil) {
        self.exerciseName = exerciseName
        self.implement = implement
        self.viewAngle = viewAngle
        self.deviceRoll = deviceRoll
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
                  bodyWeightKg: session.bodyWeightKg, barWeightKg: session.weightKg,
                  implement: session.implementKind, viewAngle: session.angle,
                  deviceRoll: session.hasDeviceRoll ? session.deviceRollDeg : nil)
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
        if isFront {
            body = BarPathBodyAnalysis()
            frontal = BarPathFrontal.compute(poses: poses, analysis: analysis, videoSize: videoSize,
                                             pixelsPerMetre: pixelsPerMetre, roll: deviceRoll,
                                             implement: implement, exerciseName: exerciseName)
        } else {
            frontal = BarPathFrontal.Result()
            body = BarPathBodyAnalysis.compute(analysis: analysis, poses: poses, exerciseName: exerciseName,
                                               videoSize: videoSize, xUnit: xUnit,
                                               bodyKg: bodyWeightKg > 0 ? bodyWeightKg : 70,
                                               barKg: implement.loadKg(weightKg: barWeightKg, exerciseName: exerciseName),
                                               female: female, comKeys: adjustments.com)
        }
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
        ScrollViewReader { proxy in
            ScrollView { content }
                .onTourRequest("barPath.scroll.horizontal") { withAnimation { proxy.scrollTo("barPath.horizontal", anchor: .center) } }
                .onTourRequest("barPath.scroll.balance") { withAnimation { proxy.scrollTo("barPath.balance", anchor: .center) } }
                .onTourRequest("barPath.scroll.adjust") { withAnimation { proxy.scrollTo("barPath.adjust", anchor: .center) } }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onSave {
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: onSave).tourAnchor("barPath.save") }
            }
        }
        .task {
            if playback == nil, videoExists { playback = BarPathPlayback(url: recording.videoURL) }
        }
        .task {
            // 旧记录没有逐帧姿态：补做一次人体姿态识别（估计重心、脚掌位置、躯干前倾和朝向）
            guard recording.poses.isEmpty, !poseTried, videoExists, !analysis.reps.isEmpty || recording.isFront else { return }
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

    private var content: some View {
        VStack(spacing: 16) {
            // 总结在前，细节在后
            LiftSummaryCard(summary: liftSummary, analyzingPose: analyzingPose, poseProgress: poseProgress)
                .tourAnchor("barPath.summary")
            videoSection
            summaryCard
            if recording.isFront {
                if !recording.frontal.isEmpty {
                    BarPathBalanceCard(frontal: recording.frontal, implement: recording.implement) { i in
                        if let r = analysis.reps.first(where: { $0.index == i }) { playback?.seek(to: r.start) }
                    }
                    .tourAnchor("barPath.balance")
                    .id("barPath.balance")
                    BarPathTiltChart(frontal: recording.frontal, analysis: analysis, time: playback?.time)
                }
            } else if !analysis.reps.isEmpty {
                repsCard
            }
            horizontalChartCard
                .tourAnchor("barPath.horizontal")
                .id("barPath.horizontal")
            chartCard
        }
        .padding()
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
                            Text(TutorialCenter.isActive ? "示例没有视频，只画轨迹" : "视频文件不存在，仅显示轨迹").font(.caption).foregroundStyle(.white.opacity(0.7))
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(8)
                        }
                    }
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxHeight: 460)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .tourAnchor("barPath.path")
            legend
            // 引导的示例结果没有视频，也显示调整按钮（引导中点了不会打开）
            if videoExists || TutorialCenter.isActive, !recording.rawPoints.isEmpty {
                Button { if !TutorialCenter.isActive { showAdjust = true } } label: {
                    let what = recording.isFront ? recording.implement.title + "位置" : recording.implement.title + " / 重心位置"
                    Label(recording.adjustments.isEmpty ? "调整" + what : "调整\(what)（已调整）",
                          systemImage: "hand.draw")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tourAnchor("barPath.adjust")
                .id("barPath.adjust")
            }
        }
    }

    private func overlay(time: Double) -> some View {
        ZStack {
            if recording.isFront {
                BarPathFrontalOverlay(pose: pose(at: time), feetMidX: recording.frontal.feetMidX)
            }
            BarPathOverlay(analysis: analysis, time: time, com: bodyAnalysis.com, midfootX: bodyAnalysis.midfootX,
                           points: recording.points)
        }
    }

    /// 离 t 最近的姿态帧（0.2 秒以内）；t 为无穷大（没有视频）时取中间一帧
    private func pose(at t: Double) -> PoseFrame? {
        let poses = recording.poses
        guard !poses.isEmpty else { return nil }
        if !t.isFinite { return poses[poses.count / 2] }
        guard let f = poses.min(by: { abs($0.t - t) < abs($1.t - t) }), abs(f.t - t) <= 0.2 else { return nil }
        return f
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                legendItem(Circle().fill(BarPathFormat.color(forRep: 1)), "\(recording.implement.title)（按次着色）")
                if recording.isFront {
                    legendItem(Capsule().fill(BarPathFrontalOverlay.shoulderColor), "肩线")
                    legendItem(Capsule().fill(BarPathFrontalOverlay.hipColor), "髋线")
                    legendItem(Capsule().fill(BarPathFrontalOverlay.handColor), "两手")
                }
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
            } else if recording.isFront {
                Text("虚线为两脚中点竖线和身体中线（两髋中点 → 两脚中点）。")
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
        if recording.isFront {
            return BarPathFrontal.summarize(recording.frontal, analysis: analysis, implement: recording.implement)
        }
        return LiftPathReport.summarize(exerciseName: recording.exerciseName, source: .video, metres: analysis.calibrated,
                                        directionKnown: pose.forwardSign != nil, reps: metrics,
                                        implement: recording.implement.title,
                                        midfootApplies: recording.implement.midfootApplies(exerciseName: recording.exerciseName))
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
                stat(recording.isFront ? "最大左右移动" : "最大水平偏移", format.length(analysis.maxHorizontalDeviation))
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
                Label(String(format: "有 %.0f%% 的帧%@跟踪不可靠，改用人体姿态估计的位置（橙色点），精度较低", recording.fallbackRatio * 100, recording.implement.markTarget),
                      systemImage: "figure.stand")
                    .font(.caption).foregroundStyle(.orange)
            }
            if analysis.lowConfidenceRatio > 0.1 {
                Label(String(format: "有 %.0f%% 的帧跟踪不可靠，结果可能偏差", analysis.lowConfidenceRatio * 100),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if analysis.reps.isEmpty {
                Text("没有识别到完整的动作次数。请确认\(recording.implement.markTarget)全程在画面内，且标记点在\(recording.implement.markTarget)中心。" + (recording.isFront ? "左右平衡仍按整个动作分析。" : ""))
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

    // MARK: 水平位移曲线

    /// 参考线与方向：侧面相对脚掌中部（正 = 向前），没有脚的位置时相对起点；正面相对起点（正 = 本人左侧）
    private var horizontalReference: (x: Double?, sign: Double, title: String, note: String) {
        if recording.isFront {
            // 跟踪的是器械一端（杠铃片 / 一只哑铃），不在身体中线上：相对起点看左右移动
            let f = recording.frontal
            return (nil, f.leftSign ?? 1, "左右位移（相对起点）",
                    f.leftSign != nil ? "正 = 训练者的左侧。" : "正 = 画面右侧。")
        }
        if let m = bodyAnalysis.midfootX, kind != .freePath {
            return (m, pose.forwardSign ?? 1, "水平位移（相对脚掌中部）", "正 = 向前。")
        }
        return (nil, pose.forwardSign ?? 1, "水平位移（相对起点）", pose.forwardSign != nil ? "正 = 向前。" : "正 = 画面右侧。")
    }

    private var horizontalPoints: [ChartPoint] {
        let ref = horizontalReference
        let series = analysis.horizontalSeries(referenceX: ref.x, sign: ref.sign, xUnit: recording.xUnit)
        let scale = analysis.calibrated ? 100.0 : 1   // 米 → 厘米
        let step = max(1, series.count / 600)
        var run = 0, lastRep: Int?? = .none
        return stride(from: 0, to: series.count, by: step).map { i in
            let rep = analysis.rep(at: series[i].t)?.index
            if let last = lastRep, last != rep { run += 1 }
            lastRep = .some(rep)
            return ChartPoint(id: i, t: series[i].t, v: series[i].h * scale, run: run, rep: rep)
        }
    }

    private var horizontalChartCard: some View {
        let ref = horizontalReference
        return Card {
            Text(ref.title + (analysis.calibrated ? "（cm）" : "（像素）")).font(.headline)
            Chart {
                ForEach(analysis.reps) { r in
                    RuleMark(x: .value("开始", r.start))
                        .foregroundStyle(BarPathFormat.color(forRep: r.index).opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                ForEach(horizontalPoints) { p in
                    LineMark(x: .value("时间", p.t), y: .value("位移", p.v), series: .value("段", p.run))
                        .foregroundStyle(BarPathFormat.color(forRep: p.rep))
                }
                RuleMark(y: .value("参考", 0)).foregroundStyle(.secondary.opacity(0.5))
                if let playback {
                    RuleMark(x: .value("当前", playback.time)).foregroundStyle(.primary.opacity(0.6))
                }
            }
            .chartXAxisLabel("秒")
            .frame(height: 180)
            Text("\(recording.implement.title)的\(recording.isFront ? "左右" : "水平")位置随时间变化，\(ref.note)彩色段为各次动作，虚线为每次开始。" + (!recording.isFront && recording.deviceRoll.map { abs($0) > BarPathLevel.tolerance } == true ? String(format: "录像时手机倾斜 %.1f°，水平位移会混入一部分竖直运动。", recording.deviceRoll!) : ""))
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
