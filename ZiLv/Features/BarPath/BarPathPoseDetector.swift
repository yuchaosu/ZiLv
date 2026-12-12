import AVFoundation
import CoreGraphics
import ImageIO
import Vision

/// 用 Vision 人体姿态识别（VNDetectHumanBodyPoseRequest）得到关节坐标。完全在本机运行
enum BarPathPoseDetector {
    /// 逐帧姿态的目标采样率（Hz）：重心、脚掌位置变化慢，15 Hz 足够
    static let rate = 15.0

    static let names: [(PoseJoint, VNHumanBodyPoseObservation.JointName)] = [
        (.nose, .nose), (.leftEar, .leftEar), (.rightEar, .rightEar),
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.leftHip, .leftHip), (.rightHip, .rightHip), (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]

    private static func frame(from handler: VNImageRequestHandler, t: Double) -> PoseFrame? {
        let request = VNDetectHumanBodyPoseRequest()
        guard (try? handler.perform([request])) != nil,
              // 画面里有多个人时取识别置信度最高的（通常是离镜头最近、全身可见的训练者）
              let body = request.results?.max(by: { $0.confidence < $1.confidence }),
              let points = try? body.recognizedPoints(.all) else { return nil }
        var joints: [PoseJoint: PoseJointPoint] = [:]
        for (j, name) in names {
            guard let p = points[name], p.confidence > 0 else { continue }
            // Vision 原点在左下，换成显示坐标（y 向下）
            joints[j] = PoseJointPoint(x: Double(p.location.x), y: 1 - Double(p.location.y), c: Double(p.confidence))
        }
        return joints.isEmpty ? nil : PoseFrame(t: t, joints: joints)
    }

    static func detect(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, t: Double) -> PoseFrame? {
        frame(from: VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation), t: t)
    }

    /// image 已是正向显示的画面
    static func detect(image: CGImage, t: Double = 0) -> PoseFrame? {
        frame(from: VNImageRequestHandler(cgImage: image), t: t)
    }

    /// 单独跑一遍姿态识别（旧记录没有逐帧姿态时用），按 `rate` 抽帧
    static func extract(url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> [PoseFrame] {
        let source = try await BarPathTracker.openReader(url: url)
        defer { if source.reader.status == .reading { source.reader.cancelReading() } }
        let every = max(1, Int((source.fps / rate).rounded()))
        var frames: [PoseFrame] = []
        var index = 0
        while let sample = source.output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            defer { index += 1 }
            guard index % every == 0, let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            autoreleasepool {
                if let f = detect(pixelBuffer: pixels, orientation: source.orientation, t: t) { frames.append(f) }
            }
            if frames.count % 5 == 0, source.duration > 0 { progress(min(1, t / source.duration)) }
        }
        progress(1)
        return frames
    }
}
