import AVFoundation
import CoreGraphics
import Vision

/// 用 Vision 人体姿态识别估计每次动作最低点的躯干前倾角，以及人朝向画面的哪一边（完全在本机运行）
enum BarPathPose {
    struct Result: Sendable {
        /// 各次动作最低点躯干（髋 → 肩）与竖直方向的夹角（度）
        var torsoAngles: [Int: Double] = [:]
        /// 「向前」对应的画面 x 方向：+1 向右，-1 向左；nil = 判断不出
        var forwardSign: Double?
    }

    /// 关节点置信度下限
    static let minConfidence: Float = 0.3

    /// 只对深蹲、硬拉类（站姿、从侧面拍）做姿态分析
    static func applies(to exerciseName: String) -> Bool {
        exerciseName.contains("蹲") || exerciseName.contains("硬拉")
    }

    /// 躯干与竖直方向的夹角（度）。坐标为 Vision 归一化坐标（原点左下，y 向上），size 为画面像素尺寸
    static func torsoAngle(hip: CGPoint, shoulder: CGPoint, size: CGSize) -> Double {
        let dx = Double(shoulder.x - hip.x) * Double(size.width)
        let dy = Double(shoulder.y - hip.y) * Double(size.height)
        return atan2(abs(dx), dy) * 180 / .pi
    }

    /// - Parameter bottoms: (第几次, 最低点时间)
    static func analyze(url: URL, bottoms: [(rep: Int, t: Double)]) async -> Result {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        generator.maximumSize = CGSize(width: 720, height: 720)

        var result = Result()
        var facing = 0.0
        for (rep, t) in bottoms {
            guard !Task.isCancelled,
                  let image = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image else { continue }
            let request = VNDetectHumanBodyPoseRequest()
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
                  let body = request.results?.max(by: { $0.confidence < $1.confidence }),
                  let joints = try? body.recognizedPoints(.all) else { continue }
            // 取置信度更高的一侧（侧面拍摄时靠近镜头的一侧更可靠）
            let sides: [(VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)] =
                [(.leftHip, .leftShoulder, .leftKnee), (.rightHip, .rightShoulder, .rightKnee)]
            let best = sides.compactMap { h, s, k -> (VNRecognizedPoint, VNRecognizedPoint, VNRecognizedPoint?, Float)? in
                guard let hp = joints[h], let sp = joints[s], hp.confidence >= minConfidence, sp.confidence >= minConfidence else { return nil }
                let kp = joints[k].flatMap { $0.confidence >= minConfidence ? $0 : nil }
                return (hp, sp, kp, min(hp.confidence, sp.confidence))
            }.max { $0.3 < $1.3 }
            guard let (hip, shoulder, knee, _) = best else { continue }
            let pixelSize = CGSize(width: image.width, height: image.height)
            result.torsoAngles[rep] = torsoAngle(hip: hip.location, shoulder: shoulder.location, size: pixelSize)
            // 最低点时膝盖在髋的前方：据此判断人朝向哪边
            if let knee { facing += Double(knee.location.x - hip.location.x) }
        }
        if abs(facing) > 0.02 { result.forwardSign = facing > 0 ? 1 : -1 }
        return result
    }
}
