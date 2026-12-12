import CoreGraphics

/// 由逐帧人体姿态（BarPathPoseDetector 识别）估计每次动作最低点的躯干前倾角，以及人朝向画面的哪一边。纯计算
enum BarPathPose {
    struct Result: Sendable {
        /// 各次动作最低点躯干（髋 → 肩）与竖直方向的夹角（度）
        var torsoAngles: [Int: Double] = [:]
        /// 「向前」对应的画面 x 方向：+1 向右，-1 向左；nil = 判断不出
        var forwardSign: Double?
    }

    /// 最低点附近多少秒内的姿态帧可以用
    static let bottomWindow = 0.15

    /// 只对深蹲、硬拉类（站姿、从侧面拍）估计躯干前倾
    static func applies(to exerciseName: String) -> Bool {
        exerciseName.contains("蹲") || exerciseName.contains("硬拉")
    }

    /// 躯干与竖直方向的夹角（度）。坐标为 Vision 归一化坐标（原点左下，y 向上），size 为画面像素尺寸
    static func torsoAngle(hip: CGPoint, shoulder: CGPoint, size: CGSize) -> Double {
        let dx = Double(shoulder.x - hip.x) * Double(size.width)
        let dy = Double(shoulder.y - hip.y) * Double(size.height)
        return atan2(abs(dx), dy) * 180 / .pi
    }

    /// - Parameters:
    ///   - poses: 按时间排序的姿态帧（归一化显示坐标，y 向下）
    ///   - bottoms: (第几次, 最低点时间)
    ///   - torso: 是否估计躯干前倾
    static func derive(poses: [PoseFrame], bottoms: [(rep: Int, t: Double)], videoSize: CGSize,
                       torso: Bool = true) -> Result {
        var result = Result()
        var facing = 0.0
        for (rep, t) in bottoms {
            guard let f = poses.min(by: { abs($0.t - t) < abs($1.t - t) }), abs(f.t - t) <= bottomWindow else { continue }
            // 取置信度更高的一侧（侧面拍摄时靠近镜头的一侧更可靠）
            let sides: [(PoseJoint, PoseJoint, PoseJoint)] = [(.leftHip, .leftShoulder, .leftKnee), (.rightHip, .rightShoulder, .rightKnee)]
            let best = sides.compactMap { h, s, k -> (PoseJointPoint, PoseJointPoint, PoseJointPoint?, Double)? in
                guard let hp = f.joints[h], let sp = f.joints[s],
                      hp.c >= PoseFrame.minConfidence, sp.c >= PoseFrame.minConfidence else { return nil }
                let kp = f.joints[k].flatMap { $0.c >= PoseFrame.minConfidence ? $0 : nil }
                return (hp, sp, kp, min(hp.c, sp.c))
            }.max { $0.3 < $1.3 }
            guard let (hip, shoulder, knee, _) = best else { continue }
            if torso {
                // 显示坐标 y 向下，换成 y 向上再算
                result.torsoAngles[rep] = torsoAngle(hip: CGPoint(x: hip.x, y: 1 - hip.y),
                                                     shoulder: CGPoint(x: shoulder.x, y: 1 - shoulder.y), size: videoSize)
            }
            // 最低点时膝盖在髋的前方：据此判断人朝向哪边
            if let knee { facing += knee.x - hip.x }
        }
        if abs(facing) > 0.02 { result.forwardSign = facing > 0 ? 1 : -1 }
        return result
    }
}
