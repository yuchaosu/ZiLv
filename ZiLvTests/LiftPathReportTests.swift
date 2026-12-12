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
        // 没有姿态（脚的位置）时退回以起始位置为参考，并说明
        XCTAssertTrue(w!.text.contains("未识别到脚的位置"))
    }

    func rep(_ i: Int, bar: Double, barMax: Double, com: Double?, dev: Double = 0.01) -> LiftRepMetrics {
        var r = rep(i, dev: dev)
        r.barToMidfoot = bar; r.barToMidfootMax = barMax
        r.comToMidfoot = com; r.comToMidfootMax = com
        return r
    }

    func testMidfootReferenceForSquat() {
        // 相对起点几乎不动（dev 1 cm），但相对脚掌中部前移 8 cm：应按脚掌中部判断
        let s = summarize([rep(1, bar: 0.01, barMax: 0.02, com: 0.01), rep(2, bar: 0.06, barMax: 0.08, com: 0.07),
                           rep(3, bar: -0.01, barMax: -0.02, com: -0.07)])
        XCTAssertEqual(s.driftReps, [2])
        let bar = s.lines.first { $0.text.contains("偏离脚掌中部竖线") }
        XCTAssertEqual(bar?.level, .warning)
        XCTAssertTrue(bar!.text.contains("第 2 次"))
        XCTAssertTrue(bar!.text.contains("前方 8.0 cm"))
        let fwd = s.lines.first { $0.text.contains("重心前移") }
        XCTAssertTrue(fwd!.text.contains("第 2 次"))
        XCTAssertTrue(fwd!.text.contains("7.0 cm"))
        XCTAssertTrue(s.lines.contains { $0.text.contains("第 3 次最低点重心后移") })
        XCTAssertFalse(s.lines.contains { $0.text.contains("未识别到脚的位置") })

        let good = summarize([rep(1, bar: 0.01, barMax: 0.02, com: 0.01), rep(2, bar: 0.0, barMax: 0.03, com: -0.02)], name: "硬拉")
        XCTAssertTrue(good.driftReps.isEmpty)
        XCTAssertTrue(good.lines.contains { $0.level == .good && $0.text.contains("脚掌中部竖线 ±5.0 cm") })
        XCTAssertTrue(good.lines.contains { $0.level == .good && $0.text.contains("最低点重心") })
    }

    func testBenchAndPressHaveNoDriftWarnings() {
        // 卧推 J 形：水平移动 12 cm 很正常
        var reps = (1...4).map { rep($0, dev: 0.12, rms: 0.06) }
        for i in reps.indices { reps[i].pathDeviation = 0.008 }
        let s = summarize(reps, name: "卧推")
        XCTAssertNil(s.stability)
        XCTAssertEqual(s.consistency, .stable)
        XCTAssertEqual(s.badge?.text, "轨迹 一致")
        XCTAssertTrue(s.driftReps.isEmpty)
        XCTAssertFalse(s.lines.contains { $0.level == .warning })
        XCTAssertFalse(s.lines.contains { $0.text.contains("偏离起始竖线") || $0.text.contains("向前") })
        XCTAssertTrue(s.lines.contains { $0.text.contains("J 形") })
        XCTAssertTrue(s.headline.contains("轨迹一致"))

        // 推举：某一次路线明显不同
        var press = (1...4).map { rep($0, dev: 0.08) }
        for i in press.indices { press[i].pathDeviation = i == 2 ? 0.05 : 0.01 }
        let p = summarize(press, name: "推举")
        XCTAssertTrue(p.lines.contains { $0.level == .warning && $0.text.contains("第 3 次和其他几次走的路线明显不同") })
        XCTAssertTrue(p.lines.contains { $0.text.contains("绕过头部") })
        XCTAssertTrue(p.driftReps.isEmpty)
    }

    func testPathDeviations() {
        let a = (0...20).map { Double($0) / 20 * 0.1 }
        for d in LiftHorizontal.pathDeviations([a, a, a])! { XCTAssertEqual(d, 0, accuracy: 1e-12) }
        XCTAssertNil(LiftHorizontal.pathDeviations([a]))
        // 起点不同但形状相同：一致
        XCTAssertEqual(LiftHorizontal.pathDeviations([a, a.map { $0 + 0.3 }])![1], 0, accuracy: 1e-12)
        // 不同采样数也能比较；一次路线整体多偏 6 cm 的线性漂移
        let b = (0...40).map { Double($0) / 40 * 0.16 }
        let d = LiftHorizontal.pathDeviations([a, a, b])!
        // 三次里两次相同：不同的那次偏离是另外两次的 2 倍
        XCTAssertEqual(d[2], 2 * d[0], accuracy: 1e-12)
        XCTAssertGreaterThan(d[2], 0.01)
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
        let shaky = summarize([rep(1, rms: 0.05), rep(2, rms: 0.06)], name: "硬拉")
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
        // 手表不给前后偏移的结论，只有相对指标
        XCTAssertTrue(s.driftReps.isEmpty)
        XCTAssertFalse(s.lines.contains { $0.text.contains("偏离起始竖线超过") || $0.text.contains("向前") || $0.text.contains("脚掌中部") })
        XCTAssertNotNil(s.consistency)
        XCTAssertTrue(s.lines.contains { $0.text.contains("每次轨迹的路线") })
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
