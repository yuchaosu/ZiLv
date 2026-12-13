import AVFoundation
import CoreGraphics
import ImageIO
import Vision

struct BarPathVideoInfo {
    /// 正向显示时的像素尺寸（已应用 preferredTransform）
    var size: CGSize
    var fps: Double
    var duration: Double
}

enum BarPathError: LocalizedError {
    case noVideoTrack
    case readFailed(String)
    case noFrames

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: "文件里没有视频画面"
        case .readFailed(let reason): "读取视频失败：\(reason)"
        case .noFrames: "没有读到任何视频帧"
        }
    }
}

/// 用 Vision 逐帧跟踪器械（杠铃片 / 哑铃头 / 壶铃）（完全在本机运行）
enum BarPathTracker {
    /// 跟踪置信度低于该值时，下一帧改用最近一次可靠的位置重新起跟
    static let reacquireConfidence: Float = 0.15

    static func info(for url: URL) async throws -> BarPathVideoInfo {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw BarPathError.noVideoTrack }
        let (natural, transform, fps) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        return BarPathVideoInfo(size: CGSize(width: abs(rect.width), height: abs(rect.height)),
                                fps: Double(fps), duration: duration)
    }

    /// 第一帧（已按拍摄方向旋转）
    static func firstFrame(of url: URL) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        return try await generator.image(at: .zero).image
    }

    /// 由 preferredTransform 推出 Vision 需要的图像方向，使跟踪结果直接落在正向显示的画面坐标里
    static func orientation(of t: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (t.a.rounded(), t.b.rounded(), t.c.rounded(), t.d.rounded()) {
        case (0, 1, -1, 0): .right     // 竖拍（Home 键在下）
        case (0, -1, 1, 0): .left
        case (-1, 0, 0, -1): .down
        default: .up
        }
    }

    struct Source {
        var reader: AVAssetReader
        var output: AVAssetReaderTrackOutput
        var orientation: CGImagePropertyOrientation
        var duration: Double
        var fps: Double
    }

    /// 打开视频的逐帧解码
    static func openReader(url: URL) async throws -> Source {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw BarPathError.noVideoTrack }
        let (transform, fps) = try await track.load(.preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw BarPathError.readFailed("无法解码视频") }
        reader.add(output)
        guard reader.startReading() else {
            throw BarPathError.readFailed(reader.error?.localizedDescription ?? "未知错误")
        }
        return Source(reader: reader, output: output, orientation: orientation(of: transform),
                      duration: duration, fps: fps > 0 ? Double(fps) : 30)
    }

    struct TrackResult: Sendable {
        /// 每帧一个杠铃点
        var points: [BarPathPoint]
        /// 按约 15 Hz 抽帧（加上跟踪不可靠的帧）识别的人体姿态
        var poses: [PoseFrame]
    }

    /// 姿态回退点的置信度：高于 BarPathMetrics.minConfidence，参与计算，但单独标记
    static let fallbackConfidence = 0.35
    /// 还没学到「杠铃片 − 姿态估计」偏差时的回退点：低于可靠阈值，只用于短缺口插值以外的长缺口
    static let fallbackUncalibratedConfidence = 0.2
    /// 学习偏差时最多保留最近多少帧
    static let offsetHistory = 90

    /// 逐帧跟踪杠铃片，同时抽帧识别人体姿态。
    /// 回退：某帧跟踪置信度低于 BarPathMetrics.minConfidence 时，改用姿态估计的杠铃位置（深蹲取肩、其他取手腕）
    /// 加上从可靠帧学到的偏差，并把该点标记为姿态回退（BarPathPoint.s = 1）；跟丢时也在这个位置重新起跟。
    /// - Parameters:
    ///   - initialBox: 第一帧中杠铃片的框，归一化显示坐标（左上为原点，y 向下）
    ///   - progress: 进度 0–1，在后台线程回调
    static func track(url: URL, initialBox: CGRect, exerciseName: String, implement: BarPathImplement = .barbell,
                      progress: @escaping @Sendable (Double) -> Void) async throws -> TrackResult {
        let source = try await openReader(url: url)
        let reader = source.reader, duration = source.duration
        defer { if reader.status == .reading { reader.cancelReading() } }

        let orientation = source.orientation
        let poseEvery = max(1, Int((source.fps / BarPathPoseDetector.rate).rounded()))
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        // Vision 坐标原点在左下
        let startBox = CGRect(x: initialBox.minX, y: 1 - initialBox.maxY,
                              width: initialBox.width, height: initialBox.height).intersection(unit)
        var handler = VNSequenceRequestHandler()
        var observation = VNDetectedObjectObservation(boundingBox: startBox)
        var lastGood = startBox
        var points: [BarPathPoint] = []
        var poses: [PoseFrame] = []
        /// 可靠帧里「杠铃片中心 − 姿态估计」的偏差（显示坐标）
        var offsets: [CGPoint] = []
        var index = 0

        while let sample = source.output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            autoreleasepool {
                defer { index += 1 }
                var box: CGRect?
                var confidence = 0.0
                let request = VNTrackObjectRequest(detectedObjectObservation: observation)
                request.trackingLevel = .accurate
                if (try? handler.perform([request], on: pixels, orientation: orientation)) != nil,
                   let result = request.results?.first as? VNDetectedObjectObservation {
                    box = result.boundingBox
                    confidence = Double(result.confidence)
                    if result.confidence >= reacquireConfidence { observation = result }
                    if confidence >= BarPathMetrics.minConfidence { lastGood = result.boundingBox }
                }
                let reliable = box != nil && confidence >= BarPathMetrics.minConfidence

                // 姿态：定期抽帧；跟踪不可靠的帧也识别，用来回退
                var pose: PoseFrame?
                if index % poseEvery == 0 || !reliable {
                    pose = BarPathPoseDetector.detect(pixelBuffer: pixels, orientation: orientation, t: time)
                    if let pose { poses.append(pose) }
                }
                let poseBar = pose.flatMap { BodyCOM.barEstimate($0, exerciseName: exerciseName, implement: implement) }

                if reliable, let box {
                    points.append(BarPathPoint(t: time, x: box.midX, y: 1 - box.midY, c: confidence))
                    if let poseBar {
                        offsets.append(CGPoint(x: box.midX - poseBar.x, y: (1 - box.midY) - poseBar.y))
                        if offsets.count > offsetHistory { offsets.removeFirst() }
                    }
                    return
                }
                if let poseBar {
                    // 姿态回退
                    let learned = BodyCOM.medianOffset(offsets)
                    let o = learned ?? .zero
                    let p = CGPoint(x: poseBar.x + o.x, y: poseBar.y + o.y)
                    points.append(BarPathPoint(t: time, x: p.x, y: p.y,
                                               c: learned != nil ? fallbackConfidence : fallbackUncalibratedConfidence, s: 1))
                    if confidence < Double(reacquireConfidence), learned != nil {
                        // 在姿态估计的位置重新起跟
                        handler = VNSequenceRequestHandler()
                        let restart = CGRect(x: p.x - lastGood.width / 2, y: (1 - p.y) - lastGood.height / 2,
                                             width: lastGood.width, height: lastGood.height).intersection(unit)
                        observation = VNDetectedObjectObservation(boundingBox: restart.isEmpty ? lastGood : restart)
                    }
                } else if let box {
                    points.append(BarPathPoint(t: time, x: box.midX, y: 1 - box.midY, c: confidence))
                } else {
                    points.append(BarPathPoint(t: time, x: lastGood.midX, y: 1 - lastGood.midY, c: 0))
                }
                if confidence < Double(reacquireConfidence), poseBar == nil || BodyCOM.medianOffset(offsets) == nil {
                    // 跟丢了且没有姿态可用：从最近一次可靠的位置重新开始
                    handler = VNSequenceRequestHandler()
                    observation = VNDetectedObjectObservation(boundingBox: lastGood)
                }
            }
            if points.count % 10 == 0, duration > 0 { progress(min(1, time / duration)) }
        }
        if reader.status == .failed {
            throw BarPathError.readFailed(reader.error?.localizedDescription ?? "未知错误")
        }
        guard !points.isEmpty else { throw BarPathError.noFrames }
        progress(1)
        return TrackResult(points: points, poses: poses)
    }
}
