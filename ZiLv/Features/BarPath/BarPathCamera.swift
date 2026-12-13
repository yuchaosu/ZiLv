import AVFoundation
import SwiftUI
import UIKit

// MARK: - 相机控制

/// 轨迹分析专用相机：后置广角，固定 1080p · 60 帧，录到临时 .mov
///
/// - 不加音频输入：轨迹分析只用画面，也就不需要麦克风权限。
/// - 防抖关闭：防抖会裁切并逐帧扭曲画面，杠铃端的像素位置随之漂移，测出的位移和速度会失真。
///   拍摄时手机应固定在三脚架上，本来就不需要防抖。
/// - 录像方向写进轨道的 preferredTransform（connection.videoRotationAngle），不旋转像素，
///   BarPathTracker 读取 preferredTransform 的逻辑不变。
@Observable
final class BarPathCameraController: NSObject {
    enum State: Equatable {
        case starting
        case unauthorized
        case unavailable(String)
        case ready
        case recording
        case finishing
    }

    /// 单段录像的最长时长
    static let maxDuration: TimeInterval = 180

    var state: State = .starting
    var choice: BarPathCameraFormat.Choice?
    var recordingStart: Date?
    var errorMessage: String?

    @ObservationIgnored let previewLayer: AVCaptureVideoPreviewLayer
    @ObservationIgnored var onFinish: ((URL?) -> Void)?

    @ObservationIgnored private let session = AVCaptureSession()
    @ObservationIgnored private let movieOutput = AVCaptureMovieFileOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "ZiLv.BarPathCamera.session")
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var previewObservation: NSKeyValueObservation?
    @ObservationIgnored private var configured = false
    /// 用户取消时为 true：录完的文件直接丢弃
    @ObservationIgnored private var discardRecording = false

    override init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        // 完整显示画面（不裁切），方便确认杠铃端全程在画面内
        previewLayer.videoGravity = .resizeAspect
        super.init()
    }

    /// 临时录像目录；每次打开相机时清空上次留下的文件
    static var tempDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("BarPathCamera", isDirectory: true)
    }

    // MARK: 启动 / 停止

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.configureAndRun() } else { self.state = .unauthorized }
                }
            }
        default:
            state = .unauthorized
        }
    }

    func stop() {
        queue.async { [self] in
            if movieOutput.isRecording {
                discardRecording = true
                movieOutput.stopRecording()
            }
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configureAndRun() {
        queue.async { [self] in
            let result: Result<(AVCaptureDevice, BarPathCameraFormat.Choice), CameraError>
            if configured, let device = (session.inputs.first as? AVCaptureDeviceInput)?.device, let choice = choiceSnapshot {
                result = .success((device, choice))
            } else {
                result = configureSession()
            }
            if case .success = result {
                configured = true
                if !session.isRunning { session.startRunning() }
            }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success(let (device, choice)):
                    self.choice = choice
                    setUpRotation(device: device)
                    state = .ready
                case .failure(let error):
                    state = .unavailable(error.message)
                }
            }
        }
    }

    /// 只在 session 队列里读写
    @ObservationIgnored private var choiceSnapshot: BarPathCameraFormat.Choice?

    private struct CameraError: Error { let message: String }

    /// 在 session 队列里调用
    private func configureSession() -> Result<(AVCaptureDevice, BarPathCameraFormat.Choice), CameraError> {
        try? FileManager.default.removeItem(at: Self.tempDirectory)
        try? FileManager.default.createDirectory(at: Self.tempDirectory, withIntermediateDirectories: true)

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            return .failure(CameraError(message: "找不到后置摄像头"))
        }
        let formats = device.formats
        let candidates = formats.map { format -> BarPathCameraFormat.Candidate in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let maxFps = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            return .init(width: Int(size.width), height: Int(size.height), maxFps: maxFps)
        }
        guard let choice = BarPathCameraFormat.select(from: candidates) else {
            return .failure(CameraError(message: "摄像头没有可用的录像格式"))
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { return .failure(CameraError(message: "无法使用后置摄像头")) }
            session.addInput(input)
            guard session.canAddOutput(movieOutput) else { return .failure(CameraError(message: "无法录制视频")) }
            session.addOutput(movieOutput)

            // 输入输出都加好之后再设置格式和帧率（设置 activeFormat 会把 preset 切换为 .inputPriority）
            try device.lockForConfiguration()
            device.activeFormat = formats[choice.index]
            let frame = CMTime(value: 1, timescale: CMTimeScale(choice.fps))
            device.activeVideoMinFrameDuration = frame
            device.activeVideoMaxFrameDuration = frame
            // 对焦和曝光保持连续自动：杠铃位置不变，自动模式足够稳定
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        } catch {
            return .failure(CameraError(message: "摄像头配置失败：\(error.localizedDescription)"))
        }

        movieOutput.maxRecordedDuration = CMTime(seconds: Self.maxDuration, preferredTimescale: 600)
        if let connection = movieOutput.connection(with: .video) {
            // 关闭防抖：见类型说明
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .off }
            // HEVC 体积约为 H.264 的一半；不支持时用默认的 H.264
            if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
            }
        }
        choiceSnapshot = choice
        return .success((device, choice))
    }

    /// 方向：预览始终水平；录像时把手机的实际朝向写进视频元数据（界面固定竖屏也能横拍）
    private func setUpRotation(device: AVCaptureDevice) {
        guard rotation == nil else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotation = coordinator
        previewObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                guard let connection = self?.previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                connection.videoRotationAngle = angle
            }
        }
    }

    // MARK: 录制

    func startRecording() {
        guard state == .ready else { return }
        let angle = rotation?.videoRotationAngleForHorizonLevelCapture ?? 90
        let url = Self.tempDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        errorMessage = nil
        state = .recording
        recordingStart = Date()
        queue.async { [self] in
            discardRecording = false
            if let connection = movieOutput.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        guard state == .recording else { return }
        state = .finishing
        queue.async { [self] in movieOutput.stopRecording() }
    }

    /// 取消：正在录的文件丢弃
    func cancel() {
        stop()
        onFinish?(nil)
    }
}

extension BarPathCameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // 达到最长时长等情况会带着 error 结束，但文件是完整的
        var succeeded = error == nil
        if let error = error as NSError?, (error.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true {
            succeeded = true
        }
        let discard = discardRecording
        if discard || !succeeded { try? FileManager.default.removeItem(at: outputFileURL) }
        DispatchQueue.main.async { [self] in
            recordingStart = nil
            if discard { return }
            if succeeded {
                stop()
                onFinish?(outputFileURL)
            } else {
                state = .ready
                errorMessage = "录制失败：\(error?.localizedDescription ?? "未知错误")"
            }
        }
    }
}

// MARK: - 界面

/// 全屏录像界面；结束时通过 onFinish 返回临时文件 URL（取消返回 nil）和录制期间手机的平均横滚（度，读不到为 nil）
struct BarPathCameraView: View {
    var viewAngle: BarPathViewAngle = .side
    var onFinish: (URL?, Double?) -> Void

    @State private var camera = BarPathCameraController()
    @State private var level = BarPathLevelMonitor()
    @State private var useSystemCamera = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        if useSystemCamera {
            // 自定义相机无法配置时的退路：系统相机（≈1080p · 30 帧）
            BarPathVideoRecorder { url in onFinish(url, nil) }.ignoresSafeArea()
        } else {
            cameraBody
        }
    }

    private var cameraBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            BarPathCameraPreview(layer: camera.previewLayer).ignoresSafeArea()

            switch camera.state {
            case .unauthorized:
                message("没有相机权限", detail: "请在“设置”中允许紫律使用相机，以录制训练视频。") {
                    Button("去设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .unavailable(let reason):
                message("无法使用相机", detail: reason) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("使用系统相机") { useSystemCamera = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            default:
                EmptyView()
            }

            VStack(spacing: 10) {
                topBar
                if let warning = camera.choice?.warning {
                    Text(warning)
                        .font(.footnote)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.orange.opacity(0.85), in: Capsule())
                        .foregroundStyle(.white)
                }
                if let error = camera.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.red.opacity(0.85), in: Capsule())
                        .foregroundStyle(.white)
                }
                if camera.state != .unauthorized {
                    BarPathLevelIndicator(roll: level.roll, pitch: level.pitch, screenAngle: level.screenAngle,
                                          hint: viewAngle.recordingHint)
                }
                Spacer()
                recordButton
                    .padding(.bottom, 24)
            }
            .padding(.horizontal)
        }
        .statusBarHidden()
        .onAppear {
            camera.onFinish = { [level] url in onFinish(url, url == nil ? nil : level.endRecording()) }
            camera.start()
            level.start()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            camera.stop()
            level.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var topBar: some View {
        HStack {
            Button { camera.cancel() } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.4), in: Circle())
            }
            .foregroundStyle(.white)
            .disabled(camera.state == .finishing)
            .accessibilityLabel("取消")

            Spacer()

            if let start = camera.recordingStart {
                TimelineView(.periodic(from: start, by: 0.5)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(start))
                    Text(Duration.seconds(Int(elapsed)).formatted(.time(pattern: .minuteSecond)))
                        .font(.headline.monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.red, in: Capsule())
                        .foregroundStyle(.white)
                }
            }

            Spacer()

            if let choice = camera.choice {
                Text(choice.badge)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.4), in: Capsule())
                    .foregroundStyle(choice.meetsTarget ? .white : .orange)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
    }

    private var recordButton: some View {
        let recording = camera.state == .recording
        return VStack(spacing: 8) {
            Button {
                if recording {
                    camera.stopRecording()
                } else {
                    level.beginRecording()
                    camera.startRecording()
                }
            } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                    RoundedRectangle(cornerRadius: recording ? 6 : 31)
                        .fill(.red)
                        .frame(width: recording ? 30 : 62, height: recording ? 30 : 62)
                }
                .animation(.easeInOut(duration: 0.2), value: recording)
            }
            .disabled(camera.state != .ready && camera.state != .recording)
            .accessibilityLabel(recording ? "停止录制" : "开始录制")

            Text(recording ? "最长 3 分钟" : viewAngle == .side ? "固定手机，从侧面拍摄，器械全程在画面内" : "固定手机，正面拍摄，全身（含双脚）入镜")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .shadow(radius: 2)
        }
    }

    private func message<Actions: View>(_ title: String, detail: String,
                                        @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash").font(.largeTitle)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.8))
            actions()
        }
        .foregroundStyle(.white)
        .padding(32)
    }
}

/// 承载 AVCaptureVideoPreviewLayer 的视图
private struct BarPathCameraPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.layer.addSublayer(layer)
        view.previewLayer = layer
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        weak var previewLayer: AVCaptureVideoPreviewLayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}
