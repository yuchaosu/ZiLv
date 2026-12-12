import Foundation
import CoreMotion
import Observation

/// 传感器回调线程写入、主线程定期取走的采样缓冲
private final class MotionBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [AutoSetSample] = []

    func reset() { lock.withLock { samples.removeAll(keepingCapacity: true) } }
    func append(_ s: AutoSetSample) { lock.withLock { samples.append(s) } }
    func drain() -> [AutoSetSample] {
        lock.withLock {
            let out = samples
            samples.removeAll(keepingCapacity: true)
            return out
        }
    }
}

/// 在后台串行执行检测（分析一个窗口约几毫秒到几十毫秒，不占主线程）
private actor AutoSetWorker {
    private var engine: AutoSetEngine?

    func configure(motion: AutoSetMotion, profile: AutoSetProfile, plannedReps: Int) {
        engine = AutoSetEngine(motion: motion, profile: profile, plannedReps: plannedReps)
    }

    func update(profile: AutoSetProfile, plannedReps: Int) {
        engine?.updateProfile(profile, plannedReps: plannedReps)
    }

    func step(_ batch: [AutoSetSample]) -> (events: [AutoSetEvent], live: Int) {
        guard var e = engine else { return ([], 0) }
        e.append(batch)
        let events = e.process()
        engine = e
        return (events, e.liveCount)
    }

    /// 手动完成了一组：取出可用于学习的动作，并丢弃进行中的检测（避免再自动记一次）
    func manualSetCompleted(count: Int) -> [AutoSetRep] {
        guard var e = engine else { return [] }
        let reps = e.repsForManualSet(count: count)
        e.resetSet()
        engine = e
        return reps
    }

    func resetSet() { engine?.resetSet() }
}

/// 自动记组的传感器部分：只在训练会话进行中、当前动作开了「自动记组」时采样（50 Hz 设备运动）
@MainActor
@Observable
final class AutoSetMonitor {
    /// 正在检测的动作
    private(set) var exerciseName: String?
    /// 当前这组已检测到的次数（组开始后才有）
    private(set) var liveReps = 0
    /// 这块手表没有运动传感器（模拟器）
    private(set) var unavailable = false
    var isRunning: Bool { exerciseName != nil }

    /// 检测到一组结束
    @ObservationIgnored var onSet: ((AutoSetEvent) -> Void)?

    static let sampleRate = 50.0
    /// 分析间隔（秒）
    static let interval = 1.5

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let queue = OperationQueue()
    @ObservationIgnored private let buffer = MotionBuffer()
    @ObservationIgnored private let worker = AutoSetWorker()
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// 当前配置（相同时不重复设置）
    @ObservationIgnored private var config: (name: String, planned: Int, profileCount: Int)?

    nonisolated static func sample(_ m: CMDeviceMotion) -> AutoSetSample {
        let w = WristPathRecorder.sample(m)
        return AutoSetSample(t: w.t, x: w.x, y: w.y, z: w.z, gx: m.gravity.x, gy: m.gravity.y, gz: m.gravity.z)
    }

    /// 开始（或更新）检测某个动作
    func start(exercise name: String, motion kind: AutoSetMotion, profile: AutoSetProfile, plannedReps: Int) {
        if exerciseName == name {
            if config?.planned != plannedReps || config?.profileCount != profile.count {
                config = (name, plannedReps, profile.count)
                Task { await worker.update(profile: profile, plannedReps: plannedReps) }
            }
            return
        }
        stop()
        guard motion.isDeviceMotionAvailable else { unavailable = true; return }
        unavailable = false
        exerciseName = name
        config = (name, plannedReps, profile.count)
        buffer.reset()
        let buffer = self.buffer
        motion.deviceMotionUpdateInterval = 1 / Self.sampleRate
        queue.maxConcurrentOperationCount = 1
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { m, _ in
            if let m { buffer.append(AutoSetMonitor.sample(m)) }
        }
        let worker = self.worker
        loop = Task { [weak self] in
            await worker.configure(motion: kind, profile: profile, plannedReps: plannedReps)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.interval))
                guard !Task.isCancelled else { return }
                let r = await worker.step(buffer.drain())
                guard !Task.isCancelled, let self, self.exerciseName == name else { return }
                self.liveReps = r.live
                for e in r.events { self.onSet?(e) }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        buffer.reset()
        exerciseName = nil
        config = nil
        liveReps = 0
        // 引擎留在 worker 里，下次 configure 时替换（避免与新的 configure 乱序）
    }

    func resetSet() {
        liveReps = 0
        Task { await worker.resetSet() }
    }

    /// 手动完成一组：返回可学习的动作（找不到为空）
    func manualSetCompleted(count: Int) async -> [AutoSetRep] {
        liveReps = 0
        guard isRunning else { return [] }
        return await worker.manualSetCompleted(count: count)
    }
}
