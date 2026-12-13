// 引导（使用指南）的示例结果也用这里的正面深蹲，Release 中也要有
import Foundation
import CoreGraphics

/// 调试页、单元测试和使用指南用的合成数据（没有视频文件）
enum BarPathSamples {
    static let frontSize = CGSize(width: 1080, height: 1920)

    /// 下蹲深度 0（站立）… 1（最低点）：每 1.5 秒一次，共 5 次
    static func depth(_ t: Double) -> Double {
        let phase = t.truncatingRemainder(dividingBy: 1.5) / 1.5
        return (1 - cos(phase * 2 * .pi)) / 2
    }

    /// 正面拍摄的杠铃深蹲（面向镜头，本人左侧在画面右边）：
    /// 右肩比左肩低约 5°（越蹲越低）、两手同样右低，下蹲时髋向本人左侧移动，右膝内扣
    static func frontSquatPoses(duration: Double = 7.5) -> [PoseFrame] {
        stride(from: 0.0, to: duration, by: 1 / 15).map { t in
            let d = depth(t)
            let sy = 0.33 + 0.17 * d
            let shift = 0.035 * d
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
            let tilt = 0.006 + 0.008 * d          // 右肩比左肩低（归一化 y）
            return PoseFrame(t: t, points: [
                .nose: p(0.5 + shift * 0.5, sy - 0.08), .leftEar: p(0.53 + shift * 0.5, sy - 0.085), .rightEar: p(0.47 + shift * 0.5, sy - 0.085),
                .leftShoulder: p(0.6 + shift * 0.6, sy), .rightShoulder: p(0.4 + shift * 0.6, sy + tilt),
                .leftElbow: p(0.68 + shift * 0.6, sy + 0.06), .rightElbow: p(0.32 + shift * 0.6, sy + 0.06 + tilt),
                .leftWrist: p(0.66 + shift * 0.6, sy - 0.01), .rightWrist: p(0.34 + shift * 0.6, sy - 0.01 + tilt),
                .leftHip: p(0.55 + shift, 0.55 + 0.17 * d), .rightHip: p(0.45 + shift, 0.55 + 0.17 * d),
                .leftKnee: p(0.57 + 0.015 * d, 0.74 + 0.02 * d), .rightKnee: p(0.435 + 0.06 * d, 0.74 + 0.02 * d),
                .leftAnkle: p(0.58, 0.92), .rightAnkle: p(0.42, 0.92),
            ])
        }
    }

    /// 跟踪的是画面右侧（本人左侧）的杠铃片
    static func frontSquatPoints(duration: Double = 7.5) -> [BarPathPoint] {
        (0..<Int(duration * 60)).map { i in
            let t = Double(i) / 60, d = depth(t)
            return BarPathPoint(t: t, x: 0.74 + 0.035 * 0.6 * d, y: 0.33 + 0.17 * d)
        }
    }

    /// 正面拍摄的合成记录：按身高 175 cm 标定，录像时手机横滚 0.8°
    static func frontSession() -> BarPathSession {
        let poses = frontSquatPoses()
        let ppm = BarPathScale.pixelsPerMetre(poses: poses, heightCm: 175, videoSize: frontSize)
        let s = BarPathSession(exerciseName: "深蹲", weightKg: 80, videoFilename: "missing.mov", fps: 60,
                               videoWidth: frontSize.width, videoHeight: frontSize.height, plateDiameterCm: 0,
                               pixelsPerMetre: ppm, points: frontSquatPoints())
        s.viewAngle = BarPathViewAngle.front.rawValue
        s.poseData = PoseFrame.encode(poses)
        s.deviceRollDeg = 0.8
        s.hasDeviceRoll = true
        s.updateSummary()
        return s
    }

    /// 侧面拍摄的哑铃深蹲（哑铃垂在身体两侧），标定按哑铃头 20 cm
    static func dumbbellSideSession() -> BarPathSession {
        let pts = (0..<450).map { i -> BarPathPoint in
            let t = Double(i) / 60, d = depth(t)
            return BarPathPoint(t: t, x: 0.5 + 0.02 * d * (1 + t / 4), y: 0.5 + 0.2 * d)
        }
        let s = BarPathSession(exerciseName: "哑铃深蹲", weightKg: 22, videoFilename: "missing.mov", fps: 60,
                               videoWidth: 1080, videoHeight: 1920, plateDiameterCm: 20,
                               pixelsPerMetre: BarPathScale.pixelsPerMetre(radius: 0.08, videoWidth: 1080, diameterCm: 20),
                               points: pts)
        s.implement = BarPathImplement.dumbbell.rawValue
        s.updateSummary()
        return s
    }
}
