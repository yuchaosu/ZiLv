import SwiftUI
import AVFoundation

/// 手工修正杠铃位置和重心：选一个关键帧（开始、每次最低点或任意时刻），在画面上拖动黄色圆点（杠铃）或紫色菱形（重心）。
/// 修正量在关键帧之间按时间线性插值；只改一帧等于整体平移。改完立即重新计算指标和总结。
struct BarPathAdjustView: View {
    @Binding var recording: BarPathRecording
    @Environment(\.dismiss) private var dismiss

    @State private var target = BarPathAdjustments.Target.bar
    @State private var time: Double = 0
    @State private var frame: CGImage?
    @State private var generator: AVAssetImageGenerator?
    /// 拖动中的位置（松手才写入调整，避免每一帧都重新计算）
    @State private var dragging: CGPoint?

    private struct KeyTime: Identifiable {
        var id: String { title }
        var title: String
        var t: Double
    }

    private var keyTimes: [KeyTime] {
        var out: [KeyTime] = []
        if let first = recording.analysis.samples.first { out.append(KeyTime(title: "开始", t: first.t)) }
        for r in recording.analysis.reps {
            out.append(KeyTime(title: "第 \(r.index) 次最低点", t: r.concentricStart))
        }
        return out
    }

    private var range: ClosedRange<Double> {
        let ts = recording.rawPoints.map(\.t)
        guard let lo = ts.min(), let hi = ts.max(), hi > lo else { return 0...1 }
        return lo...hi
    }

    /// 当前帧调整后的杠铃位置
    private var barPoint: CGPoint? { BarPathAdjustments.position(in: recording.points, at: time) }
    private var barBase: CGPoint? { BarPathAdjustments.position(in: recording.rawPoints, at: time) }
    private var comPoint: CGPoint? { BarPathBodyAnalysis.value(at: time, in: recording.body.com) }
    private var comBase: CGPoint? { BarPathBodyAnalysis.value(at: time, in: recording.body.comBase) }
    private var comAvailable: Bool { !recording.body.comBase.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if comAvailable {
                        Picker("拖动", selection: $target) {
                            Text("杠铃").tag(BarPathAdjustments.Target.bar)
                            Text("重心").tag(BarPathAdjustments.Target.com)
                        }
                        .pickerStyle(.segmented)
                    }
                    canvas.listRowInsets(EdgeInsets())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(keyTimes) { k in
                                Button {
                                    time = k.t
                                } label: {
                                    HStack(spacing: 3) {
                                        if recording.adjustments.has(.bar, near: k.t) || recording.adjustments.has(.com, near: k.t) {
                                            Image(systemName: "hand.draw.fill")
                                        }
                                        Text(k.title)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(abs(time - k.t) < 0.01 ? .accentColor : .secondary)
                            }
                        }
                        .font(.caption)
                    }
                    HStack {
                        Text(String(format: "%.2f 秒", time)).font(.caption.monospacedDigit()).frame(width: 64, alignment: .leading)
                        Slider(value: $time, in: range)
                    }
                } footer: {
                    Text(comAvailable
                         ? "选「杠铃」或「重心」后，在画面上点按或拖动到正确位置（杠铃 = 杠铃片中心）。建议在每次最低点各确认一次；只调一帧时整段轨迹一起平移。"
                         : "在画面上点按或拖动，把黄色圆点放到杠铃片中心。建议在每次最低点各确认一次；只调一帧时整段轨迹一起平移。")
                }

                Section {
                    LabeledContent("已调整", value: "杠铃 \(recording.adjustments.bar.count) 处 · 重心 \(recording.adjustments.com.count) 处")
                    Button("重置此帧") {
                        recording.adjustments.remove(target, near: time)
                    }
                    .disabled(!recording.adjustments.has(target, near: time))
                    Button("全部重置", role: .destructive) {
                        recording.adjustments = BarPathAdjustments()
                    }
                    .disabled(recording.adjustments.isEmpty)
                } footer: {
                    Text("重心是由人体关节估计的人 + 杠铃系统重心（需要侧面拍摄、全身可见），调整只影响本次记录的显示和总结。")
                }
            }
            .navigationTitle("调整位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .task {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: recording.videoURL))
                g.appliesPreferredTrackTransform = true
                g.requestedTimeToleranceBefore = .zero
                g.requestedTimeToleranceAfter = .zero
                g.maximumSize = CGSize(width: 1280, height: 1280)
                generator = g
                time = keyTimes.dropFirst().first?.t ?? range.lowerBound
                await loadFrame()
            }
            .onChange(of: time) { _, _ in Task { await loadFrame() } }
        }
    }

    private func loadFrame() async {
        guard let generator else { return }
        let t = time
        let image = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
        if t == time, let image { frame = image }
    }

    // MARK: 画面

    private var canvas: some View {
        let size = recording.videoSize
        let aspect = size.height > 0 ? size.width / size.height : 9.0 / 16
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                if let frame {
                    Image(decorative: frame, scale: 1).resizable().frame(width: w, height: h)
                } else {
                    Color.black
                }
                if let x = recording.body.midfootX {
                    Path { p in
                        p.move(to: CGPoint(x: x * w, y: 0)); p.addLine(to: CGPoint(x: x * w, y: h))
                    }
                    .stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                }
                if let c = (target == .com ? dragging : nil) ?? comPoint {
                    Image(systemName: "diamond.fill").font(.title3)
                        .foregroundStyle(BarPathOverlay.comColor)
                        .shadow(radius: 1)
                        .position(x: c.x * w, y: c.y * h)
                        .opacity(target == .com ? 1 : 0.6)
                }
                if let b = (target == .bar ? dragging : nil) ?? barPoint {
                    ZStack {
                        Circle().stroke(Color.yellow, lineWidth: 2).frame(width: 28, height: 28)
                        Image(systemName: "plus").font(.caption.bold()).foregroundStyle(.yellow)
                    }
                    .position(x: b.x * w, y: b.y * h)
                    .opacity(target == .bar ? 1 : 0.6)
                }
                if target == .com, comPoint == nil {
                    Text("这一帧没有识别到完整的人体").font(.caption).foregroundStyle(.white)
                        .padding(6).background(.black.opacity(0.5), in: Capsule())
                        .position(x: w / 2, y: 20)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = CGPoint(x: min(max(g.location.x / w, 0), 1), y: min(max(g.location.y / h, 0), 1))
                }
                .onEnded { _ in
                    defer { dragging = nil }
                    guard let p = dragging else { return }
                    commit(p)
                })
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 440)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    /// 关键帧的平移量 = 目标位置 − 自动结果（未调整）
    private func commit(_ p: CGPoint) {
        switch target {
        case .bar:
            guard let base = barBase else { return }
            recording.adjustments.set(.bar, t: time, dx: Double(p.x - base.x), dy: Double(p.y - base.y))
        case .com:
            guard let base = comBase else { return }
            recording.adjustments.set(.com, t: time, dx: Double(p.x - base.x), dy: Double(p.y - base.y))
        }
    }
}
