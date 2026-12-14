import SwiftUI

extension TourChapter {
    /// 轨迹分析：新建（器械、角度、拍摄）→ 录像界面（示意，不开相机）→ 示例结果（侧面、正面）→ 退出
    static func barPath(_ c: Context) -> TourChapter? {
        let home = "barPathHome", new = "barPathNew", camera = TourDemo.barPathCameraScreen, result = TourDemo.barPathResultScreen
        let inNew: [TourEvent: String] = [.close(new): "add"]
        let inResult: [TourEvent: String] = [.close(result): "demo"]
        return TourChapter(id: "barPath", title: "轨迹分析", symbol: "point.topleft.down.to.point.bottomright.curvepath", steps: [
            TourStep(TourChapter.toolsStep, tab: 3, anchor: "training.tools", "点「训练工具」", "轨迹分析在这里面",
                     .go(.open(TourChapter.toolsScreen)), onEnter: "training.showRecords"),
            TourStep("entry", anchor: "training.barPath", "点「轨迹分析」", "拍视频画出器械轨迹",
                     .go(.open(home))),
            TourStep("add", anchor: "barPath.add", "点＋，新建一次分析", nil, .go(.open(new)),
                     retreat: [.close(home): "entry"]),
            TourStep("implement", anchor: "barPath.implement", "先选器械", "杠铃、哑铃、壶铃都行",
                     retreat: inNew),
            TourStep("angle", anchor: "barPath.angle", "再选拍摄角度", "侧面看轨迹，正面看平衡",
                     retreat: inNew),
            TourStep("video", anchor: "barPath.video", "点这里拍摄或选视频", "先看看录像界面",
                     .tap(TourDemo.openBarPathCamera), retreat: inNew),
            TourStep("level", anchor: "barPathMock.level", "录像时看水平仪", "变绿说明手机放正了",
                     retreat: [.close(camera): "video", .close(new): "add"]),
            TourStep("record", anchor: "barPathMock.record", "这里开始录制", "引导中不打开相机", .blocked,
                     retreat: [.close(camera): "video", .close(new): "add"]),
            TourStep("closeCamera", anchor: "barPathMock.close", "点这里关闭", nil, .go(.close(camera))),
            TourStep("scale", "拍完要标定尺寸", "按杠铃片直径或身高", retreat: inNew),
            TourStep("cancel", anchor: "barPath.cancel", "点「取消」关闭", "示例里没有视频", .go(.close(new))),
            TourStep("demo", "来看一个示例结果", "合成的深蹲，不会保存"),
            TourStep("summary", anchor: "barPath.summary", "先看总结", "哪次偏了、慢了一眼可见",
                     onEnter: TourDemo.openBarPathResult, retreat: inResult),
            TourStep("path", anchor: "barPath.path", "这是杠铃轨迹", "按次着色，菱形是重心",
                     retreat: inResult),
            TourStep("horizontal", anchor: "barPath.horizontal", "水平位移曲线", "越贴近 0 线越稳",
                     onEnter: "barPath.scroll.horizontal", retreat: inResult),
            TourStep("front", "换成正面拍的示例", "正面看左右是否平衡",
                     onEnter: TourDemo.showBarPathFront, retreat: inResult),
            TourStep("balance", anchor: "barPath.balance", "这里看左右平衡", "肩、髋、杠铃有没有歪",
                     onEnter: "barPath.scroll.balance", retreat: inResult),
            TourStep("adjust", anchor: "barPath.adjust", "位置不准可手动调", "拖动杠铃或重心标记",
                     onEnter: "barPath.scroll.adjust", retreat: inResult),
            TourStep("save", anchor: "barPath.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: inResult),
            TourStep("back", anchor: .navBack, "点这里返回", "示例结果不会留下", .go(.close(result))),
            TourStep("backHome", anchor: .navBack, "再点返回", "回到训练工具", .go(.close(home))),
        ])
        // 第一次打开这个功能时提示，从当前页面开始
        .triggered(by: .open(home), startingAt: "add")
    }
}

// MARK: - 示例数据

extension TourDemo {
    static let barPathCameraScreen = "barPathCamera"
    static let barPathResultScreen = "barPathResult"
    static let openBarPathCamera: TourAction = "barPath.openCameraMock"
    static let openBarPathResult: TourAction = "barPath.openDemo"
    static let showBarPathFront: TourAction = "barPath.demoFront"

    /// 没有视频文件的示例（结果页只画轨迹）
    static let barPathVideoURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tour-demo-no-video.mov")

    /// 侧面拍摄的杠铃深蹲（人朝画面右边）：5 次，后两次杠铃往前飘、速度变慢；按 45 cm 杠铃片标定
    static let barPathSide: BarPathRecording = {
        let size = CGSize(width: 1080, height: 1920)
        // 每次 1.5 秒，后面几次稍慢（速度损失）
        let periods = [1.4, 1.45, 1.5, 1.6, 1.75]
        let starts = periods.indices.map { i in periods[..<i].reduce(0, +) }
        let total = periods.reduce(0, +)
        func phase(_ t: Double) -> (rep: Int, depth: Double) {
            let i = max(0, (starts.lastIndex { $0 <= t }) ?? 0)
            let p = min(max((t - starts[i]) / periods[i], 0), 1)
            return (i, (1 - cos(p * 2 * .pi)) / 2)
        }
        // 站立 → 最低点之间线性插值的关节位置（归一化显示坐标）
        func lerp(_ a: (Double, Double), _ b: (Double, Double), _ d: Double) -> CGPoint {
            CGPoint(x: a.0 + (b.0 - a.0) * d, y: a.1 + (b.1 - a.1) * d)
        }
        let poses = stride(from: 0.0, to: total, by: 1 / 15).map { t -> PoseFrame in
            let (rep, d) = phase(t)
            let drift = 0.004 * Double(rep) * d
            return PoseFrame(t: t, points: [
                .nose: lerp((0.50, 0.27), (0.58 + drift, 0.43), d),
                .leftEar: lerp((0.46, 0.27), (0.54 + drift, 0.43), d),
                .leftShoulder: lerp((0.465, 0.33), (0.52 + drift, 0.48), d),
                .leftElbow: lerp((0.42, 0.38), (0.47 + drift, 0.53), d),
                .leftWrist: lerp((0.44, 0.33), (0.49 + drift, 0.48), d),
                .leftHip: lerp((0.45, 0.55), (0.36, 0.70), d),
                .leftKnee: lerp((0.45, 0.72), (0.56, 0.72), d),
                .leftAnkle: lerp((0.42, 0.90), (0.42, 0.90), d),
            ])
        }
        let points = (0..<Int(total * 60)).map { i -> BarPathPoint in
            let t = Double(i) / 60
            let (rep, d) = phase(t)
            return BarPathPoint(t: t, x: 0.47 + d * (0.004 + 0.008 * Double(rep)), y: 0.33 + 0.15 * d)
        }
        return BarPathRecording(videoURL: barPathVideoURL, points: points, videoSize: size, fps: 60,
                                pixelsPerMetre: BarPathScale.pixelsPerMetre(radius: 0.1, videoWidth: size.width, diameterCm: 45),
                                exerciseName: "深蹲", poses: poses, bodyWeightKg: 70, barWeightKg: 80,
                                implement: .barbell, viewAngle: .side)
    }()

    /// 正面拍摄的杠铃深蹲：右肩低、髋向左移、右膝内扣（和调试页、单元测试用的同一组合成数据）
    static let barPathFront: BarPathRecording = {
        let size = BarPathSamples.frontSize
        let poses = BarPathSamples.frontSquatPoses()
        return BarPathRecording(videoURL: barPathVideoURL, points: BarPathSamples.frontSquatPoints(), videoSize: size, fps: 60,
                                pixelsPerMetre: BarPathScale.pixelsPerMetre(poses: poses, heightCm: 175, videoSize: size),
                                exerciseName: "深蹲", poses: poses, bodyWeightKg: 70, barWeightKg: 80,
                                implement: .barbell, viewAngle: .front, deviceRoll: 0.8)
    }()
}

// MARK: - 页面接入（只在引导里出现）

extension View {
    /// 轨迹分析首页：引导打开示例结果
    func barPathTourDemo() -> some View { modifier(BarPathTourDemoHost()) }
    /// 新的分析：引导打开录像界面的示意（不开相机）
    func barPathTourCamera(viewAngle: BarPathViewAngle) -> some View { modifier(BarPathTourCameraHost(viewAngle: viewAngle)) }
}

private struct BarPathTourDemoHost: ViewModifier {
    @State private var showDemo = false

    func body(content: Content) -> some View {
        content
            .onTourRequest(TourDemo.openBarPathResult) { showDemo = true }
            .navigationDestination(isPresented: $showDemo) { BarPathTourDemoResult() }
    }
}

/// 示例结果：真实的结果页，数据是合成的；不保存、不写入数据库
private struct BarPathTourDemoResult: View {
    @State private var recording = TourDemo.barPathSide

    var body: some View {
        BarPathResultView(recording: $recording, title: recording.isFront ? "示例（正面）" : "示例（侧面）") {
            // 示例从不保存（引导中保存按钮也被拦下）
        }
        .onTourRequest(TourDemo.showBarPathFront) { recording = TourDemo.barPathFront }
        .tourScreen(TourDemo.barPathResultScreen)
    }
}

private struct BarPathTourCameraHost: ViewModifier {
    var viewAngle: BarPathViewAngle
    @State private var show = false

    func body(content: Content) -> some View {
        content
            .onTourRequest(TourDemo.openBarPathCamera) { show = true }
            .fullScreenCover(isPresented: $show) { BarPathTourCameraMock(viewAngle: viewAngle) }
    }
}

/// 录像界面的静态示意：不打开相机、不读传感器
private struct BarPathTourCameraMock: View {
    var viewAngle: BarPathViewAngle
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.18), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.system(size: 160, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.18))
                .accessibilityHidden(true)
            VStack(spacing: 10) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                    .foregroundStyle(.white)
                    .accessibilityLabel("关闭")
                    .tourAnchor("barPathMock.close")
                    Spacer()
                    Text("示例画面")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.black.opacity(0.4), in: Capsule())
                        .foregroundStyle(.white)
                }
                BarPathLevelIndicator(roll: 0.4, pitch: -1.2, screenAngle: 0, hint: viewAngle.recordingHint)
                    .tourAnchor("barPathMock.level")
                Spacer()
                VStack(spacing: 8) {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                        RoundedRectangle(cornerRadius: 31).fill(.red).frame(width: 62, height: 62)
                    }
                    .accessibilityElement()
                    .accessibilityLabel("开始录制")
                    .tourAnchor("barPathMock.record")
                    Text(viewAngle == .side ? "固定手机，从侧面拍摄，器械全程在画面内" : "固定手机，正面拍摄，全身（含双脚）入镜")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal)
        }
        .tourScreen(TourDemo.barPathCameraScreen)
    }
}

// MARK: - 滚到这一行（列表没有 ScrollViewReader 时用）

extension View {
    /// 引导请求 `action` 时，把这个控件滚到所在列表的可见区域中间（避开导航栏、标签栏）
    func tourRevealOnRequest(_ action: TourAction) -> some View { modifier(TourRevealModifier(action: action)) }
}

private struct TourRevealModifier: ViewModifier {
    let action: TourAction
    @State private var holder = TourRevealHolder()

    func body(content: Content) -> some View {
        content
            .background { TourRevealProbe(holder: holder).allowsHitTesting(false).accessibilityHidden(true) }
            .onTourRequest(action) { holder.reveal() }
    }
}

private final class TourRevealHolder {
    weak var view: UIView?

    @MainActor func reveal() {
        guard let v = view else { return }
        var s = v.superview
        while let p = s, !(p is UIScrollView) { s = p.superview }
        guard let scroll = s as? UIScrollView else { return }
        let r = v.convert(v.bounds, to: scroll)
        let inset = scroll.adjustedContentInset
        let visible = scroll.bounds.height - inset.top - inset.bottom
        let minY = -inset.top, maxY = max(minY, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
        let y = min(max(r.midY - inset.top - visible / 2, minY), maxY)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: true)
    }
}

private struct TourRevealProbe: UIViewRepresentable {
    let holder: TourRevealHolder
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        holder.view = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) { holder.view = uiView }
}
