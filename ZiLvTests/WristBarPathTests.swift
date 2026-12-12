import XCTest
import SwiftData
@testable import ZiLv

final class WristBarPathTests: XCTestCase {

    // MARK: - 合成数据

    /// 一次动作：顶端停顿 → 下降 → 上升（半余弦插值），同时水平方向有一个前后鼓包和更小的侧向鼓包
    struct RepSpec {
        var pause = 1.0
        var down = 1.2
        var up = 0.9
        var depth = 0.5
        var forward = 0.06
        var side = 0.015
    }

    /// 生成世界坐标系加速度：真实位移的二阶差分 + 偏置 + 高斯噪声。水平方向整体绕竖直轴转 yaw（模拟朝向任意）
    static func synth(_ reps: [RepSpec], rate: Double = 200, noise: Double = 0.1,
                      bias: (Double, Double, Double) = (0.05, -0.04, 0.06), yawDegrees: Double = 30,
                      tailPause: Double = 1.0, deadlift: Bool = false) -> [WristBarPath.Sample] {
        // 每段：(开始时间, 规格)
        var starts: [Double] = []
        var t = 0.0
        for r in reps { starts.append(t); t += r.pause + r.down + r.up }
        let total = t + tailPause
        func s(_ f: Double) -> Double { (1 - cos(.pi * min(max(f, 0), 1))) / 2 }
        /// 真实位移（主方向, 侧向, 竖直）
        func position(_ time: Double) -> (Double, Double, Double) {
            for (start, r) in zip(starts, reps) where time >= start && time < start + r.pause + r.down + r.up {
                let m = time - start - r.pause
                guard m > 0 else { return (0, 0, 0) }
                let moving = r.down + r.up
                let bump = sin(.pi * m / moving)
                let bump2 = bump * bump
                let z: Double
                if deadlift {
                    // 硬拉：先拉起再放下
                    z = m < r.up ? r.depth * s(m / r.up) : r.depth * (1 - s((m - r.up) / r.down))
                } else {
                    z = m < r.down ? -r.depth * s(m / r.down) : -r.depth + r.depth * s((m - r.down) / r.up)
                }
                return (r.forward * bump2, r.side * bump2, z)
            }
            return (0, 0, 0)
        }
        let yaw = yawDegrees * .pi / 180
        var seed: UInt64 = 7
        func gauss() -> Double {
            func u() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return (Double(seed >> 11) + 0.5) / Double(1 << 53)
            }
            return (-2 * log(u())).squareRoot() * cos(2 * .pi * u())
        }
        let h = 1e-3
        return stride(from: 0.0, through: total, by: 1 / rate).map { t in
            let p0 = position(t - h), p1 = position(t), p2 = position(t + h)
            let af = (p0.0 - 2 * p1.0 + p2.0) / (h * h)
            let al = (p0.1 - 2 * p1.1 + p2.1) / (h * h)
            let az = (p0.2 - 2 * p1.2 + p2.2) / (h * h)
            let ax = af * cos(yaw) - al * sin(yaw)
            let ay = af * sin(yaw) + al * cos(yaw)
            return WristBarPath.Sample(t: t, x: ax + bias.0 + noise * gauss(), y: ay + bias.1 + noise * gauss(),
                                       z: az + bias.2 + noise * gauss())
        }
    }

    // MARK: - 指标

    func testSquatROMVelocityAndHorizontalDrift() {
        let ups = [0.8, 0.85, 0.9, 1.0, 1.1]
        let r = WristBarPath.analyze(Self.synth(ups.map { RepSpec(up: $0) }))
        XCTAssertEqual(r.reps.count, 5)
        XCTAssertGreaterThanOrEqual(r.stillCount, 5)
        for (rep, up) in zip(r.reps, ups) {
            XCTAssertEqual(rep.rom, 0.5, accuracy: 0.03, "第 \(rep.index) 次")
            XCTAssertEqual(rep.meanVelocity, 0.5 / up, accuracy: 0.1 * 0.5 / up, "第 \(rep.index) 次")
            // 半余弦：峰值速度 = π/2 × 平均速度
            XCTAssertEqual(rep.peakVelocity, .pi / 2 * 0.5 / up, accuracy: 0.1 * .pi / 2 * 0.5 / up)
            XCTAssertEqual(rep.duration, up, accuracy: 0.1)
            // 水平：主方向（前后）6 cm，侧向 1.5 cm，结束时回到原位
            XCTAssertEqual(rep.forwardMax, 0.06, accuracy: 0.02, "第 \(rep.index) 次")
            XCTAssertEqual(abs(rep.sideMax), 0.015, accuracy: 0.015)
            XCTAssertLessThan(abs(rep.forwardNet), 0.02)
        }
        XCTAssertEqual(r.velocityLoss!, (1 - 0.8 / 1.1) * 100, accuracy: 8)
    }

    func testSustainedForwardDriftIsMeasured() {
        // 每次起身时杠铃（手腕）往前多走 4 cm 并停在那里
        let samples = Self.synth([RepSpec(forward: 0)], noise: 0.05)
        let yaw = 30.0 * .pi / 180
        // 在原始数据上叠加一段 0.9 s 内完成的 4 cm 前移（加速度 = 位移的二阶导）
        let start = 1.0 + 1.2, T = 0.9, D = 0.04
        let shifted = samples.map { s -> WristBarPath.Sample in
            var s = s
            let m = s.t - start
            if m > 0 && m < T {
                let a = D * .pi * .pi / (2 * T * T) * cos(.pi * m / T)
                s.x += a * cos(yaw); s.y += a * sin(yaw)
            }
            return s
        }
        let r = WristBarPath.analyze(shifted)
        XCTAssertEqual(r.reps.count, 1)
        XCTAssertEqual(abs(r.reps[0].forwardNet), 0.04, accuracy: 0.015)
        XCTAssertEqual(r.reps[0].rom, 0.5, accuracy: 0.03)
    }

    func testDeadliftStartsFromBottom() {
        let r = WristBarPath.analyze(Self.synth([RepSpec(down: 1.0, up: 0.7, depth: 0.45),
                                                 RepSpec(down: 1.0, up: 0.8, depth: 0.45)], deadlift: true))
        XCTAssertEqual(r.reps.count, 2)
        for rep in r.reps { XCTAssertEqual(rep.rom, 0.45, accuracy: 0.03) }
        XCTAssertEqual(r.reps[0].meanVelocity, 0.45 / 0.7, accuracy: 0.07)
    }

    func testTouchAndGoWithoutPauses() {
        // 连续动作、中间不停顿：只有开始和结束是静止的，误差会更大（竖直仍可用，水平这时不可靠，不做断言）
        var specs = (0..<4).map { _ in RepSpec(pause: 0, up: 0.9) }
        specs[0].pause = 1
        let r = WristBarPath.analyze(Self.synth(specs, noise: 0.15, bias: (0.1, -0.08, 0.12)))
        XCTAssertEqual(r.reps.count, 4)
        for rep in r.reps {
            XCTAssertEqual(rep.rom, 0.5, accuracy: 0.06)
            XCTAssertEqual(rep.meanVelocity, 0.5 / 0.9, accuracy: 0.1)
        }
    }

    func testGrinderSlowConstantSpeedIsNotTreatedAsStill() {
        // 慢速匀速起身：中段加速度几乎为零，但不能当成静止
        let r = WristBarPath.analyze(Self.synth([RepSpec(down: 1.2, up: 2.5)], noise: 0.08))
        XCTAssertEqual(r.reps.count, 1)
        XCTAssertEqual(r.reps[0].rom, 0.5, accuracy: 0.04)
        XCTAssertEqual(r.reps[0].meanVelocity, 0.2, accuracy: 0.03)
    }

    func testStillWristHasNoReps() {
        let r = WristBarPath.analyze(Self.synth([], tailPause: 8))
        XCTAssertTrue(r.reps.isEmpty)
        XCTAssertLessThan(r.path.map { abs($0.z) }.max() ?? 0, 0.02)
    }

    func testTooShortReturnsEmpty() {
        XCTAssertEqual(WristBarPath.analyze([WristBarPath.Sample(t: 0, x: 0, y: 0, z: 0)]), .empty)
    }

    func testLowSampleRateFallback() {
        // 100 Hz（无批量传感器的手表）结果应一致
        let r = WristBarPath.analyze(Self.synth([RepSpec(), RepSpec(up: 1.0)], rate: 100))
        XCTAssertEqual(r.reps.count, 2)
        XCTAssertEqual(r.reps[0].rom, 0.5, accuracy: 0.03)
    }

    // MARK: - 坐标变换

    func testWorldAccelerationUsesGravityToPickRotation() {
        // 设备绕 x 轴转 90°：参考系 → 设备的旋转 R
        let a = Double.pi / 2
        let r = WristBarPath.Rotation(m11: 1, m12: 0, m13: 0,
                                      m21: 0, m22: cos(a), m23: sin(a),
                                      m31: 0, m32: -sin(a), m33: cos(a))
        // 世界重力 (0,0,-1) 与世界竖直向上 1 g 的加速度在设备坐标系中的表示
        let gDevice = r.apply((0, 0, -1))
        let upDevice = r.apply((0, 0, 1))
        let w = WristBarPath.worldAcceleration(user: upDevice, gravity: gDevice, rotation: r)
        XCTAssertEqual(w.z, WristBarPath.gravity, accuracy: 1e-9)
        XCTAssertEqual(w.x, 0, accuracy: 1e-9)
        XCTAssertEqual(w.y, 0, accuracy: 1e-9)
        // 约定相反（矩阵是设备 → 参考系）时也能自动纠正
        let gDevice2 = r.applyTransposed((0, 0, -1))
        let upDevice2 = r.applyTransposed((0, 0, 1))
        let w2 = WristBarPath.worldAcceleration(user: upDevice2, gravity: gDevice2, rotation: r)
        XCTAssertEqual(w2.z, WristBarPath.gravity, accuracy: 1e-9)
    }

    // MARK: - 编码

    func testPayloadRoundTrip() throws {
        let r = WristBarPath.analyze(Self.synth([RepSpec()]))
        let p = WatchBarPathPayload(date: Date(timeIntervalSince1970: 1_700_000_000), exerciseName: "深蹲", weightKg: 100,
                                    workoutSessionUID: "abc", sensor: "设备运动 200 Hz", sampleRate: 200, result: r)
        let data = try XCTUnwrap(WatchCoding.encode(p))
        // 轨迹 25 Hz、约 4 秒 → 数据很小，适合 WatchConnectivity
        XCTAssertLessThan(data.count, 20_000)
        let back = try XCTUnwrap(WatchCoding.decode(WatchBarPathPayload.self, from: data))
        XCTAssertEqual(back.result.reps.count, 1)
        XCTAssertEqual(back.result.reps[0].rom, r.reps[0].rom, accuracy: 1e-9)
        XCTAssertEqual(back.result.path.count, r.path.count)
        XCTAssertEqual(back.result.path[10].z, r.path[10].z, accuracy: 1e-4)
    }

    // MARK: - iPhone 端保存

    @MainActor
    func testPhoneStoresWristSessionOnce() throws {
        let container = try ModelContainer(for: BarPathSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let r = WristBarPath.analyze(Self.synth([RepSpec(), RepSpec(up: 1.1)]))
        let p = WatchBarPathPayload(date: .now, exerciseName: "深蹲", weightKg: 100, workoutSessionUID: "w1",
                                    sensor: "设备运动 100 Hz", sampleRate: 100, result: r)
        WatchSync.shared.receive(p, context: ctx)
        WatchSync.shared.receive(p, context: ctx)   // 重复送达
        let all = try ctx.fetch(FetchDescriptor<BarPathSession>())
        XCTAssertEqual(all.count, 1)
        let s = try XCTUnwrap(all.first)
        XCTAssertTrue(s.isWrist)
        XCTAssertTrue(s.isCalibrated)
        XCTAssertEqual(s.workoutSessionUID, "w1")
        XCTAssertEqual(s.repCount, 2)
        XCTAssertEqual(s.meanVelocity, r.meanVelocity!, accuracy: 1e-9)
        XCTAssertEqual(s.wristPayload?.result.reps.count, 2)
        // 视频记录默认来源
        let v = BarPathSession(exerciseName: "卧推", weightKg: 60, videoFilename: "a.mov", fps: 30, videoWidth: 1080,
                               videoHeight: 1920, plateDiameterCm: 45, pixelsPerMetre: 0, points: [])
        XCTAssertFalse(v.isWrist)
        XCTAssertNil(v.wristPayload)
    }
}
