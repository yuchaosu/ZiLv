import XCTest
import CoreGraphics
@testable import ZiLv

final class LiftPathReportTests: XCTestCase {

    // MARK: - 水平指标

    func testHorizontalStatsOfStraightAndDriftingPaths() {
        let z = (0...100).map { Double($0) / 100 * 0.5 }
        let straight = LiftHorizontal.compute(h: z.map { _ in 0.3 }, z: z)
        XCTAssertEqual(straight.maxDeviation, 0, accuracy: 1e-12)
        XCTAssertEqual(straight.rms, 0, accuracy: 1e-12)
        XCTAssertEqual(straight.straightness, 1, accuracy: 1e-9)

        // 线性前移 6 cm：最大偏移 6 cm，均方根 ≈ 6/√3 cm
        let h = z.map { 0.3 + $0 / 0.5 * 0.06 }
        let s = LiftHorizontal.compute(h: h, z: z)
        XCTAssertEqual(s.maxDeviation, 0.06, accuracy: 1e-9)
        XCTAssertEqual(s.netDrift, 0.06, accuracy: 1e-9)
        XCTAssertEqual(s.rms, 0.06 / 3.0.squareRoot(), accuracy: 0.002)
        XCTAssertEqual(s.straightness, 0.5 / (0.5 * 0.5 + 0.06 * 0.06).squareRoot(), accuracy: 1e-6)
        XCTAssertEqual(s.flipped().maxDeviation, -0.06, accuracy: 1e-12)
    }

    func testVideoMetricsIncludeHorizontal() {
        // 视频：竖直 0.5 m，下蹲时向画面右侧移 6 cm 再回来
        let pts = BarPathTests.synth([(1, 0.9, 0.9), (1.2, 0.9, 0.4), (0.9, 0.4, 0.9), (0.5, 0.9, 0.9)], fps: 60)
            .map { p -> BarPathPoint in
                let depth = 0.9 - (1 - p.y)   // 0…0.5
                return BarPathPoint(t: p.t, x: 0.5 + depth / 0.5 * 0.06, y: p.y, c: p.c)
            }
        let r = BarPathMetrics.analyze(points: pts, xScale: 1, yScale: 1, minRepROM: 0.05)
        XCTAssertEqual(r.reps.count, 1)
        XCTAssertEqual(r.reps[0].horizontal.maxDeviation, 0.06, accuracy: 0.005)
        XCTAssertGreaterThan(r.reps[0].horizontal.rms, 0.02)
        // 人朝左（向前 = 画面左）时，向右偏移就是向后
        XCTAssertLessThan(r.liftMetrics(forwardSign: -1)[0].horizontal.maxDeviation, 0)
    }

    func testTorsoAngle() {
        let size = CGSize(width: 1000, height: 1000)
        XCTAssertEqual(BarPathPose.torsoAngle(hip: CGPoint(x: 0.5, y: 0.4), shoulder: CGPoint(x: 0.5, y: 0.7), size: size), 0, accuracy: 1e-9)
        XCTAssertEqual(BarPathPose.torsoAngle(hip: CGPoint(x: 0.5, y: 0.4), shoulder: CGPoint(x: 0.7, y: 0.6), size: size), 45, accuracy: 1e-9)
        // 竖拍画面（宽 < 高）：按像素计算
        XCTAssertEqual(BarPathPose.torsoAngle(hip: CGPoint(x: 0.5, y: 0.4), shoulder: CGPoint(x: 0.6, y: 0.4 + 0.1 * 1080 / 1920),
                                              size: CGSize(width: 1080, height: 1920)), 45, accuracy: 1e-6)
        XCTAssertTrue(BarPathPose.applies(to: "深蹲"))
        XCTAssertFalse(BarPathPose.applies(to: "卧推"))
    }

    // MARK: - 总结规则

    func rep(_ i: Int, rom: Double = 0.5, v: Double? = 0.6, dev: Double = 0.01, rms: Double = 0.005,
             torso: Double? = nil) -> LiftRepMetrics {
        LiftRepMetrics(index: i, rom: rom, meanVelocity: v, peakVelocity: v.map { $0 * 1.5 },
                       horizontal: LiftHorizontal(maxDeviation: dev, netDrift: 0, rms: rms, straightness: 0.98),
                       torsoAngle: torso)
    }

    func summarize(_ reps: [LiftRepMetrics], name: String = "深蹲", source: LiftPathReport.Source = .video,
                   metres: Bool = true, known: Bool = true) -> LiftSummary {
        LiftPathReport.summarize(exerciseName: name, source: source, metres: metres, directionKnown: known, reps: reps)
    }

    func testCleanSetIsStableWithAddWeightSuggestion() {
        let s = summarize((1...5).map { rep($0, v: 0.62 - Double($0) * 0.005) })
        XCTAssertEqual(s.stability, .stable)
        XCTAssertTrue(s.driftReps.isEmpty)
        XCTAssertTrue(s.headline.hasPrefix("5 次"))
        XCTAssertTrue(s.headline.contains("水平稳"))
        XCTAssertFalse(s.lines.contains { $0.level == .warning })
        XCTAssertTrue(s.lines.contains { $0.text.contains("速度保持得很好") })
        XCTAssertEqual(s.suggestions.count, 1)
        XCTAssertTrue(s.suggestions[0].contains("加重"))
    }

    func testForwardDriftFlagsRepsAndMentionsLean() {
        let s = summarize([rep(1), rep(2, dev: 0.03), rep(3, dev: 0.07, rms: 0.03), rep(4, dev: 0.09, rms: 0.045)])
        XCTAssertEqual(s.driftReps, [3, 4])
        let w = s.lines.first { $0.text.contains("第 3、第 4 次") }
        XCTAssertEqual(w?.level, .warning)
        XCTAssertTrue(w!.text.contains("向前"))
        XCTAssertTrue(w!.text.contains("前倾"))
        XCTAssertTrue(w!.text.contains("9.0 cm"))
        XCTAssertTrue(s.suggestions.contains { $0.contains("脚掌中部") })
    }

    func testDirectionUnknownDoesNotClaimForward() {
        let s = summarize([rep(1, dev: -0.08)], known: false)
        let w = s.lines.first { $0.level == .warning }!
        XCTAssertFalse(w.text.contains("向前"))
        XCTAssertFalse(w.text.contains("向后"))
    }

    func testStabilityRatingThresholds() {
        XCTAssertEqual(summarize([rep(1, rms: 0.015), rep(2, rms: 0.019)]).stability, .stable)
        XCTAssertEqual(summarize([rep(1, rms: 0.03), rep(2, rms: 0.035)]).stability, .fair)
        let shaky = summarize([rep(1, rms: 0.05), rep(2, rms: 0.06)], name: "卧推")
        XCTAssertEqual(shaky.stability, .shaky)
        XCTAssertTrue(shaky.suggestions.contains { $0.contains("晃动") })
        // 未标定：按行程比例（行程 500 px，均方根 15 px = 3% → 稳）
        let px = summarize([rep(1, rom: 500, v: nil, dev: 10, rms: 15), rep(2, rom: 500, v: nil, dev: 12, rms: 15)], metres: false)
        XCTAssertEqual(px.stability, .stable)
        XCTAssertTrue(px.lines.contains { $0.text.contains("未标定") })
        XCTAssertTrue(px.headline.contains("px"))
    }

    func testVelocityLossLevels() {
        func loss(_ last: Double) -> LiftSummary { summarize([rep(1, v: 0.6), rep(2, v: last)]) }
        XCTAssertTrue(loss(0.57).lines.contains { $0.level == .good && $0.text.contains("速度损失 5%") })
        XCTAssertTrue(loss(0.51).lines.contains { $0.level == .info && $0.text.contains("速度损失 15%") })
        XCTAssertTrue(loss(0.45).lines.contains { $0.level == .warning && $0.text.contains("疲劳明显") })
        let high = loss(0.36)
        XCTAssertTrue(high.lines.contains { $0.text.contains("接近力竭") })
        XCTAssertTrue(high.suggestions.contains { $0.contains("20%") })
        XCTAssertTrue(summarize([rep(1, v: 0.25)]).lines.contains { $0.text.contains("最大重量") })
    }

    func testShallowRepsAreNamed() {
        let s = summarize([rep(1), rep(2), rep(3, rom: 0.42), rep(4, rom: 0.40)])
        let w = s.lines.first { $0.text.contains("行程不一致") }
        XCTAssertNotNil(w)
        XCTAssertTrue(w!.text.contains("第 3、第 4 次明显偏浅"))
        XCTAssertTrue(s.suggestions.contains { $0.contains("相同深度") })
        XCTAssertTrue(summarize([rep(1), rep(2, rom: 0.51)]).lines.contains { $0.text.contains("每次行程一致") })
    }

    func testTorsoLeanRules() {
        let s = summarize([rep(1, torso: 40), rep(2, torso: 48), rep(3, torso: 58)])
        let w = s.lines.first { $0.text.contains("躯干") }!
        XCTAssertEqual(w.level, .warning)
        XCTAssertTrue(w.text.contains("第 3 次前倾超过 55°"))
        XCTAssertTrue(w.text.contains("越做越前倾"))
        XCTAssertTrue(s.suggestions.contains { $0.contains("前倾偏大") })
        // 非深蹲只报告，不判断
        let dl = summarize([rep(1, torso: 60)], name: "硬拉")
        XCTAssertEqual(dl.lines.first { $0.text.contains("躯干") }?.level, .info)
    }

    func testWatchSummaryHasWristCaveatAndNoTorso() {
        let r = WristBarPath.analyze(WristBarPathTests.synth([.init(), .init(up: 1.0)]))
        let s = LiftPathReport.summarize(exerciseName: "深蹲", source: .watch, metres: true, directionKnown: false,
                                         reps: r.liftMetrics)
        XCTAssertTrue(s.headline.hasPrefix("2 次"))
        XCTAssertTrue(s.lines.contains { $0.text.contains("手腕") })
        XCTAssertFalse(s.lines.contains { $0.text.contains("躯干") })
        // 合成数据前后 6 cm 的 sin² 鼓包：均方根 = 6 × √(3/8) ≈ 3.7 cm
        for rep in r.reps { XCTAssertEqual(rep.horizontal.rms, 0.06 * (3.0 / 8).squareRoot(), accuracy: 0.006) }
        XCTAssertNotEqual(s.stability, .stable)
        // 鼓包只有 2 cm → 稳
        let small = WristBarPath.analyze(WristBarPathTests.synth([.init(forward: 0.02), .init(forward: 0.02)]))
        XCTAssertEqual(LiftPathReport.summarize(exerciseName: "深蹲", source: .watch, metres: true, directionKnown: false,
                                                reps: small.liftMetrics).stability, .stable)
        XCTAssertLessThanOrEqual(s.suggestions.count, 2)
    }

    func testEmptySummary() {
        let s = summarize([])
        XCTAssertNil(s.stability)
        XCTAssertTrue(s.headline.contains("没有识别"))
    }
}
