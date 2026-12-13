import CoreMotion
import SwiftUI

/// 录像时的水平仪：CoreMotion 重力向量 → 横滚 / 俯仰；录制期间累计平均横滚，存到记录里用于修正倾斜
@MainActor @Observable
final class BarPathLevelMonitor {
    /// 横滚、俯仰（度）；nil = 读不到（模拟器、设备不支持）
    var roll: Double?
    var pitch: Double?
    /// 重力在屏幕平面内的方向角（度），画水平线用
    var screenAngle: Double = 0

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var sum = 0.0
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var accumulating = false

    var available: Bool { manager.isDeviceMotionAvailable }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            let v = (x: g.x, y: g.y, z: g.z)
            let r = BarPathLevel.roll(gravity: v)
            roll = r
            pitch = BarPathLevel.pitch(gravity: v)
            screenAngle = BarPathLevel.screenAngle(gravity: v)
            if accumulating { sum += r; count += 1 }
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    func beginRecording() { sum = 0; count = 0; accumulating = true }

    /// 结束录制，返回录制期间的平均横滚；没有数据时为 nil
    func endRecording() -> Double? {
        accumulating = false
        return count > 0 ? sum / Double(count) : nil
    }
}

/// 水平仪小部件：白色短线为手机当前方向的「水平」，彩色线为真实水平线；两者重合即水平
struct BarPathLevelIndicator: View {
    var roll: Double?
    var pitch: Double?
    var screenAngle: Double
    var hint: String

    var body: some View {
        let level = roll.map { BarPathLevel.isLevel(roll: $0, pitch: pitch ?? 0) } ?? false
        let color: Color = roll == nil ? .gray : level ? .green : .orange
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(.white.opacity(0.5), lineWidth: 1)
                    // 手机当前方向对应的水平（最近的竖拍 / 横拍方向）
                    Capsule().fill(.white.opacity(0.6)).frame(width: 34, height: 2)
                        .rotationEffect(.degrees(-(screenAngle - (roll ?? 0))))
                    // 真实水平线
                    Capsule().fill(color).frame(width: 44, height: 3)
                        .rotationEffect(.degrees(-screenAngle))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if let roll, let pitch {
                        Text(String(format: "横滚 %+.1f°", roll))
                        Text(String(format: "俯仰 %+.1f°", pitch))
                    } else {
                        Text("水平仪不可用")
                    }
                }
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
            }
            Text(hint).font(.caption2).foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
