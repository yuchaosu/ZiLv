import Foundation
import CoreMotion
import Observation
import WatchKit

/// 采样缓冲（传感器回调在后台线程写入）
private final class SampleBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [WristBarPath.Sample] = []

    func reset() { lock.withLock { samples.removeAll(keepingCapacity: true) } }
    func append(_ s: [WristBarPath.Sample]) { lock.withLock { samples.append(contentsOf: s) } }
    func snapshot() -> [WristBarPath.Sample] { lock.withLock { samples } }
}

/// 用手表的运动传感器记录一组动作的腕部轨迹。
/// - 有进行中的体能训练会话且硬件支持（watchOS 10+，较新的手表）：CMBatchedSensorManager 设备运动 200 Hz（批量，约每秒送达一次）；
/// - 否则：CMMotionManager 设备运动 100 Hz，参考系 xArbitraryZVertical（z 竖直，水平朝向任意）。
@MainActor
@Observable
final class WristPathRecorder {
    enum State { case idle, recording, finished }

    private(set) var state = State.idle
    /// 录制中的实时分析（约每 1.5 秒更新）
    private(set) var live: WristBarPath.Result = .empty
    /// 结束后的最终结果
    private(set) var result: WristBarPath.Result?
    private(set) var sensor = ""
    private(set) var sampleRate: Double = 100
    private(set) var startedAt: Date?
    var error: String?

    /// 最长录制时间（秒），超过自动结束
    static let maxDuration: TimeInterval = 180

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let queue = OperationQueue()
    @ObservationIgnored private var batched: CMBatchedSensorManager?
    @ObservationIgnored private let buffer = SampleBuffer()
    @ObservationIgnored private var batchTask: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?

    /// CMDeviceMotion → 世界坐标系加速度
    nonisolated static func sample(_ m: CMDeviceMotion) -> WristBarPath.Sample {
        let r = m.attitude.rotationMatrix
        let w = WristBarPath.worldAcceleration(
            user: (m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z),
            gravity: (m.gravity.x, m.gravity.y, m.gravity.z),
            rotation: WristBarPath.Rotation(m11: r.m11, m12: r.m12, m13: r.m13,
                                            m21: r.m21, m22: r.m22, m23: r.m23,
                                            m31: r.m31, m32: r.m32, m33: r.m33))
        return WristBarPath.Sample(t: m.timestamp, x: w.x, y: w.y, z: w.z)
    }

    /// - Parameter workoutRunning: 是否有进行中的 HealthKit 体能训练会话（批量高频传感器需要）
    func start(workoutRunning: Bool) {
        guard state != .recording else { return }
        buffer.reset()
        live = .empty
        result = nil
        error = nil
        let buffer = self.buffer
        if workoutRunning, CMBatchedSensorManager.isDeviceMotionSupported {
            let manager = CMBatchedSensorManager()
            batched = manager
            sampleRate = Double(manager.deviceMotionDataFrequency)
            sensor = "设备运动 \(Int(sampleRate)) Hz"
            batchTask = Task.detached {
                do {
                    for try await batch in manager.deviceMotionUpdates() {
                        buffer.append(batch.map(WristPathRecorder.sample))
                    }
                } catch {
                    await MainActor.run { self.error = "传感器出错：\(error.localizedDescription)" }
                }
            }
        } else if motion.isDeviceMotionAvailable {
            sampleRate = 100
            sensor = "设备运动 100 Hz"
            motion.deviceMotionUpdateInterval = 1 / sampleRate
            queue.maxConcurrentOperationCount = 1
            motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { m, _ in
                if let m { buffer.append([WristPathRecorder.sample(m)]) }
            }
        } else {
            error = "这块手表没有可用的运动传感器"
            return
        }
        state = .recording
        startedAt = .now
        WKInterfaceDevice.current().play(.start)
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, self.state == .recording else { return }
                let samples = buffer.snapshot()
                let r = await Task.detached { WristBarPath.analyze(samples) }.value
                guard self.state == .recording else { return }
                if r.reps.count > self.live.reps.count { WKInterfaceDevice.current().play(.click) }
                self.live = r
                if let s = self.startedAt, Date.now.timeIntervalSince(s) > Self.maxDuration { _ = await self.stop() }
            }
        }
    }

    /// 结束录制并分析
    @discardableResult
    func stop() async -> WristBarPath.Result {
        stopSensors()
        let samples = buffer.snapshot()
        let r = await Task.detached { WristBarPath.analyze(samples) }.value
        result = r
        state = .finished
        WKInterfaceDevice.current().play(.stop)
        return r
    }

    /// 放弃（不分析、不发送）
    func cancel() {
        stopSensors()
        buffer.reset()
        state = .idle
    }

    private func stopSensors() {
        liveTask?.cancel(); liveTask = nil
        batchTask?.cancel(); batchTask = nil
        batched?.stopDeviceMotionUpdates(); batched = nil
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
    }
}
