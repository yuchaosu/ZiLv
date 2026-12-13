import XCTest
@testable import ZiLv

/// 轨迹分析：器械、标定、水平仪、横滚修正、水平位移、正面左右平衡
final class BarPathFrontalTests: XCTestCase {
    let size = CGSize(width: 1000, height: 1000)

    // MARK: - 倾斜角

    func testTiltSign() throws {
        // 左侧（本人左）低 → 正；与左点在画面哪边无关
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: CGPoint(x: 0.6, y: 0.5), right: CGPoint(x: 0.4, y: 0.4), size: size)),
                       atan(0.5) * 180 / .pi, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: CGPoint(x: 0.4, y: 0.5), right: CGPoint(x: 0.6, y: 0.4), size: size)),
                       atan(0.5) * 180 / .pi, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: CGPoint(x: 0.6, y: 0.4), right: CGPoint(x: 0.4, y: 0.6), size: size)), -45, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: CGPoint(x: 0.6, y: 0.5), right: CGPoint(x: 0.4, y: 0.5), size: size)), 0, accuracy: 1e-9)
        // 非正方形画面：在像素空间计算
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: CGPoint(x: 0.6, y: 0.5 + 0.2 * 1080 / 1920), right: CGPoint(x: 0.4, y: 0.5),
                                                         size: CGSize(width: 1080, height: 1920))), 45, accuracy: 1e-6)
        // 两点重合（侧面）没有意义
        XCTAssertNil(BarPathFrontal.tilt(left: CGPoint(x: 0.5, y: 0.5), right: CGPoint(x: 0.5, y: 0.4), size: size))
    }

    func testValgus() throws {
        // 左腿在画面右边（面向镜头），身体中线在左边（medialSign = -1）
        let hip = CGPoint(x: 0.6, y: 0.5), ankle = CGPoint(x: 0.6, y: 0.9)
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.valgus(hip: hip, knee: CGPoint(x: 0.6, y: 0.7), ankle: ankle, medialSign: -1, size: size)), 0, accuracy: 1e-9)
        // 膝盖向内（画面左）偏 0.2：两段各偏 45° → 投影角 90°
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.valgus(hip: hip, knee: CGPoint(x: 0.4, y: 0.7), ankle: ankle, medialSign: -1, size: size)), 90, accuracy: 1e-6)
        // 向外为负
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.valgus(hip: hip, knee: CGPoint(x: 0.8, y: 0.7), ankle: ankle, medialSign: -1, size: size)), -90, accuracy: 1e-6)
    }

    // MARK: - 水平仪与横滚修正

    func testLevelFromGravity() {
        func g(_ deg: Double, z: Double = 0) -> (x: Double, y: Double, z: Double) {
            // 竖持手机顺时针转 deg 度时的重力（设备坐标）
            let a = deg * .pi / 180, k = (1 - z * z).squareRoot()
            return (k * sin(a), -k * cos(a), z)
        }
        XCTAssertEqual(BarPathLevel.roll(gravity: g(0)), 0, accuracy: 1e-9)
        XCTAssertEqual(BarPathLevel.roll(gravity: g(3)), 3, accuracy: 1e-9)
        XCTAssertEqual(BarPathLevel.roll(gravity: g(-2.5)), -2.5, accuracy: 1e-9)
        // 横拍（逆时针 90°）再顺时针 3°：仍是 +3
        XCTAssertEqual(BarPathLevel.roll(gravity: g(-87)), 3, accuracy: 1e-9)
        XCTAssertEqual(BarPathLevel.roll(gravity: g(92)), 2, accuracy: 1e-9)
        XCTAssertEqual(BarPathLevel.pitch(gravity: g(0)), 0, accuracy: 1e-9)
        XCTAssertEqual(BarPathLevel.pitch(gravity: g(0, z: -sin(5 * .pi / 180))), 5, accuracy: 1e-6)
        XCTAssertTrue(BarPathLevel.isLevel(roll: 1.9, pitch: -2))
        XCTAssertFalse(BarPathLevel.isLevel(roll: 2.1, pitch: 0))
    }

    func testRollCorrection() throws {
        // 手机顺时针歪 3°：画面里真实水平的线逆时针歪 3°（右端高）。修正后应恢复水平
        let a = 3 * Double.pi / 180
        let l = CGPoint(x: 0.5 - 0.2 * cos(a), y: 0.5 + 0.2 * sin(a))
        let r = CGPoint(x: 0.5 + 0.2 * cos(a), y: 0.5 - 0.2 * sin(a))
        // 面向镜头：本人左侧在画面右边 → 测得「右侧低」-3°
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: r, right: l, size: size)), -3, accuracy: 1e-9)
        let lc = BarPathLevel.correct(l, roll: 3, size: size), rc = BarPathLevel.correct(r, roll: 3, size: size)
        XCTAssertEqual(try XCTUnwrap(BarPathFrontal.tilt(left: rc, right: lc, size: size)), 0, accuracy: 1e-9)
        // 不修正时不变；中心点不动
        XCTAssertEqual(BarPathLevel.correct(l, roll: 0, size: size), l)
        let c = BarPathLevel.correct(CGPoint(x: 0.5, y: 0.5), roll: 7, size: size)
        XCTAssertEqual(c.x, 0.5, accuracy: 1e-12); XCTAssertEqual(c.y, 0.5, accuracy: 1e-12)
        // 非正方形画面：在像素空间里转，长度不变
        let wide = CGSize(width: 1080, height: 1920)
        let p = BarPathLevel.correct(CGPoint(x: 0.9, y: 0.5), roll: 90, size: wide)
        XCTAssertEqual(p.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(p.y, 0.5 + 0.4 * 1080 / 1920, accuracy: 1e-9)
    }

    // MARK: - 尺寸标定

    func testScaleFromDiameter() {
        // 圆圈半径 0.1 × 1000 px → 直径 200 px = 20 cm → 1000 px/m
        XCTAssertEqual(BarPathScale.pixelsPerMetre(radius: 0.1, videoWidth: 1000, diameterCm: 20), 1000, accuracy: 1e-9)
        XCTAssertEqual(BarPathScale.pixelsPerMetre(radius: 0.1, videoWidth: 1000, diameterCm: 0), 0)
        XCTAssertEqual(BarPathImplement.dumbbell.defaultDiameterCm, 20)
        XCTAssertEqual(BarPathImplement.barbell.defaultDiameterCm, 45)
    }

    func testScaleFromHeight() throws {
        // 站直：肩 → 髋 → 膝 → 踝 竖直共 0.6 × 1000 = 600 px；身高 170 cm → 600 / (1.7 × 0.779)
        func frame(_ t: Double, squat: Double) -> PoseFrame {
            PoseFrame(t: t, points: [
                .leftShoulder: CGPoint(x: 0.5, y: 0.3 + squat), .leftHip: CGPoint(x: 0.5, y: 0.55 + squat),
                .leftKnee: CGPoint(x: 0.5 + squat, y: 0.75), .leftAnkle: CGPoint(x: 0.5, y: 0.9),
            ])
        }
        XCTAssertEqual(try XCTUnwrap(BarPathScale.bodyLengthPixels(frame(0, squat: 0), videoSize: size)), 600, accuracy: 1e-9)
        // 下蹲帧更短，取高分位数 = 站直时
        let poses = (0..<10).map { frame(Double($0), squat: $0 % 2 == 0 ? 0 : 0.1) }
        XCTAssertEqual(BarPathScale.pixelsPerMetre(poses: poses, heightCm: 170, videoSize: size), 600 / (1.7 * 0.779), accuracy: 1e-6)
        XCTAssertEqual(BarPathScale.pixelsPerMetre(poses: Array(poses.prefix(2)), heightCm: 170, videoSize: size), 0)
        XCTAssertEqual(BarPathScale.pixelsPerMetre(poses: poses, heightCm: 0, videoSize: size), 0)
    }

    // MARK: - 水平位移

    func testHorizontalSeries() {
        let pts = (0..<120).map { i -> BarPathPoint in
            let t = Double(i) / 60
            return BarPathPoint(t: t, x: 0.4 + 0.001 * Double(i), y: 0.5)
        }
        let r = BarPathMetrics.analyze(points: pts, videoSize: CGSize(width: 1000, height: 1000), pixelsPerMetre: 1000)
        let xUnit = 1.0   // 1000 px 宽 / 1000 px/m
        // 相对起点：中间一段（不受平滑边缘影响）每帧 1 mm
        let rel = r.horizontalSeries(xUnit: xUnit)
        XCTAssertEqual(rel.count, 120)
        XCTAssertEqual(rel[60].h - rel[50].h, 0.01, accuracy: 1e-9)
        // 相对参考线 0.45，向左为前（sign = -1）
        let ref = r.horizontalSeries(referenceX: 0.45, sign: -1, xUnit: xUnit)
        XCTAssertEqual(ref[60].h, -(r.samples[60].nx - 0.45), accuracy: 1e-12)
        XCTAssertEqual(ref[60].h, -0.01, accuracy: 1e-3)
        XCTAssertTrue(BarPathMetrics.Result().horizontalSeries(xUnit: 1).isEmpty)
    }

    // MARK: - 器械规则

    func testImplementRules() {
        XCTAssertEqual(BarPathImplement.guess(from: "哑铃推举"), .dumbbell)
        XCTAssertEqual(BarPathImplement.guess(from: "高脚杯深蹲"), .dumbbell)
        XCTAssertEqual(BarPathImplement.guess(from: "壶铃摆动"), .kettlebell)
        XCTAssertEqual(BarPathImplement.guess(from: "深蹲"), .barbell)
        XCTAssertEqual(BarPathImplement(stored: "???"), .barbell)
        // 脚掌中部规则
        XCTAssertTrue(BarPathImplement.barbell.midfootApplies(exerciseName: "深蹲"))
        XCTAssertTrue(BarPathImplement.dumbbell.midfootApplies(exerciseName: "哑铃深蹲"))
        XCTAssertFalse(BarPathImplement.dumbbell.midfootApplies(exerciseName: "高脚杯深蹲"))
        XCTAssertFalse(BarPathImplement.kettlebell.midfootApplies(exerciseName: "壶铃深蹲"))
        XCTAssertTrue(BarPathImplement.kettlebell.midfootApplies(exerciseName: "壶铃硬拉"))
        XCTAssertFalse(BarPathImplement.dumbbell.midfootApplies(exerciseName: "哑铃推举"))
        XCTAssertEqual(LiftPathReport.kind(of: "壶铃摆动"), .freePath)
        // 重心合成的器械质量
        XCTAssertEqual(BarPathImplement.dumbbell.loadKg(weightKg: 20, exerciseName: "哑铃深蹲"), 40)
        XCTAssertEqual(BarPathImplement.dumbbell.loadKg(weightKg: 20, exerciseName: "高脚杯深蹲"), 20)
        XCTAssertEqual(BarPathImplement.barbell.loadKg(weightKg: 100, exerciseName: "深蹲"), 100)
        // 哑铃 / 壶铃的姿态估计位置用手腕
        let f = PoseFrame(t: 0, points: [.leftShoulder: CGPoint(x: 0.5, y: 0.3), .rightShoulder: CGPoint(x: 0.5, y: 0.3),
                                         .leftWrist: CGPoint(x: 0.5, y: 0.6), .rightWrist: CGPoint(x: 0.5, y: 0.6)])
        XCTAssertEqual(BodyCOM.barEstimate(f, exerciseName: "深蹲")?.y ?? 0, 0.3, accuracy: 1e-9)
        XCTAssertEqual(BodyCOM.barEstimate(f, exerciseName: "哑铃深蹲", implement: .dumbbell)?.y ?? 0, 0.6, accuracy: 1e-9)
    }

    func testSummaryUsesImplementName() {
        let reps = (1...3).map { i in
            LiftRepMetrics(index: i, rom: 0.5, meanVelocity: 0.5, peakVelocity: 0.8, horizontal: LiftHorizontal(rms: 0.01),
                           pathDeviation: 0.005, barToMidfoot: 0.08, barToMidfootMax: 0.09, comToMidfoot: 0.01, comToMidfootMax: 0.02)
        }
        let db = LiftPathReport.summarize(exerciseName: "哑铃深蹲", source: .video, metres: true, directionKnown: true,
                                          reps: reps, implement: "哑铃")
        XCTAssertEqual(db.driftReps, [1, 2, 3])
        XCTAssertTrue(db.lines.contains { $0.text.contains("哑铃偏离脚掌中部") })
        XCTAssertFalse(db.lines.contains { $0.text.contains("杠铃") })
        // 高脚杯：器械本来就在前方，不按脚掌中部警告，只看重心
        let goblet = LiftPathReport.summarize(exerciseName: "高脚杯深蹲", source: .video, metres: true, directionKnown: true,
                                              reps: reps, implement: "哑铃", midfootApplies: false)
        XCTAssertTrue(goblet.driftReps.isEmpty)
        XCTAssertFalse(goblet.lines.contains { $0.text.contains("脚掌中部竖线") })
        XCTAssertTrue(goblet.lines.contains { $0.text.contains("最低点重心") })
    }

    // MARK: - 正面左右平衡

    func testFrontalSyntheticSquat() throws {
        let session = BarPathSamples.frontSession()
        let rec = BarPathRecording(session: session)
        XCTAssertTrue(rec.isFront)
        XCTAssertEqual(rec.deviceRoll ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(rec.analysis.reps.count, 5)
        let f = rec.frontal
        XCTAssertTrue(f.metres)
        XCTAssertEqual(f.leftSign, 1)       // 面向镜头：本人左侧在画面右边
        XCTAssertEqual(f.handsAsTilt, true)
        XCTAssertEqual(f.reps.count, 5)
        XCTAssertNotNil(f.feetMidX)
        // 合成数据：右肩低（负），重心偏左（正），右膝内扣更多
        let shoulder = try XCTUnwrap(f.overall[.shoulder])
        XCTAssertLessThan(shoulder.mean, -1)
        XCTAssertLessThan(shoulder.peak, shoulder.mean)
        let shift = try XCTUnwrap(f.overall[.shift])
        XCTAssertGreaterThan(shift.peak, 0.02)
        XCTAssertLessThan(shift.peak, 0.08)
        let hip = try XCTUnwrap(f.overall[.hip])
        // 髋线本身是水平的，只剩手机横滚修正量（0.8°）
        XCTAssertEqual(hip.mean, 0.8, accuracy: 0.05)
        let r3 = f.reps[2]
        XCTAssertGreaterThan(try XCTUnwrap(r3.valgusRight), try XCTUnwrap(r3.valgusLeft) + 5)
        XCTAssertGreaterThan(try XCTUnwrap(r3.valgusRight), 10)

        let summary = BarPathFrontal.summarize(f, analysis: rec.analysis, implement: .barbell)
        XCTAssertTrue(summary.headline.hasPrefix("5 次"))
        XCTAssertTrue(summary.lines.contains { $0.text.contains("肩线倾斜") && $0.text.contains("右侧低") })
        XCTAssertTrue(summary.lines.contains { $0.text.contains("重心左右偏移") && $0.text.contains("偏左") })
        XCTAssertTrue(summary.lines.contains { $0.text.contains("右膝更内扣") })
        XCTAssertTrue(summary.lines.contains { $0.text.contains("已按录像时手机倾斜 0.8° 修正") })
        XCTAssertNotNil(summary.badge)
        XCTAssertNotEqual(summary.badge?.text, "左右平衡")
        // 侧面指标不出现在正面
        XCTAssertTrue(rec.body.com.isEmpty)
        XCTAssertNil(rec.body.midfootX)
    }

    func testFrontalRollCorrectionMatters() throws {
        // 完全对称的人，手机顺时针歪 2°：不修正时肩线「右侧低」约 2°，修正后接近 0
        let a = 2 * Double.pi / 180
        func tilted(_ p: CGPoint) -> CGPoint {
            // 把真实画面逆时针转 2°（手机顺时针歪）
            let x = Double(p.x) - 0.5, y = Double(p.y) - 0.5
            return CGPoint(x: x * cos(a) + y * sin(a) + 0.5, y: -x * sin(a) + y * cos(a) + 0.5)
        }
        let poses = (0..<30).map { i in
            PoseFrame(t: Double(i) / 15, points: [
                .leftShoulder: tilted(CGPoint(x: 0.6, y: 0.3)), .rightShoulder: tilted(CGPoint(x: 0.4, y: 0.3)),
                .leftHip: tilted(CGPoint(x: 0.55, y: 0.55)), .rightHip: tilted(CGPoint(x: 0.45, y: 0.55)),
                .leftAnkle: tilted(CGPoint(x: 0.56, y: 0.9)), .rightAnkle: tilted(CGPoint(x: 0.44, y: 0.9)),
            ])
        }
        let raw = BarPathFrontal.compute(poses: poses, analysis: .init(), videoSize: size, pixelsPerMetre: 1000,
                                         roll: nil, implement: .barbell, exerciseName: "深蹲")
        XCTAssertEqual(try XCTUnwrap(raw.overall[.shoulder]).mean, -2, accuracy: 1e-6)
        let fixed = BarPathFrontal.compute(poses: poses, analysis: .init(), videoSize: size, pixelsPerMetre: 1000,
                                           roll: 2, implement: .barbell, exerciseName: "深蹲")
        XCTAssertEqual(try XCTUnwrap(fixed.overall[.shoulder]).mean, 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(fixed.overall[.shift]).mean, 0, accuracy: 1e-6)
        let s = BarPathFrontal.summarize(fixed, analysis: .init(), implement: .barbell)
        XCTAssertEqual(s.badge?.text, "左右平衡")
        XCTAssertTrue(s.headline.contains("左右基本平衡"))
        // 没有手腕：不比较两手；壶铃不比较两手
        XCTAssertNil(fixed.overall[.hands])
        XCTAssertNil(BarPathFrontal.compute(poses: poses, analysis: .init(), videoSize: size, pixelsPerMetre: 1000,
                                            roll: nil, implement: .kettlebell, exerciseName: "壶铃深蹲").handsAsTilt)
    }

    func testDumbbellHandHeightDifference() throws {
        // 两只哑铃：左手比右手低 0.04 × 1000 px = 40 px = 4 cm
        let poses = (0..<30).map { i in
            PoseFrame(t: Double(i) / 15, points: [
                .leftShoulder: CGPoint(x: 0.6, y: 0.3), .rightShoulder: CGPoint(x: 0.4, y: 0.3),
                .leftHip: CGPoint(x: 0.55, y: 0.55), .rightHip: CGPoint(x: 0.45, y: 0.55),
                .leftWrist: CGPoint(x: 0.65, y: 0.24), .rightWrist: CGPoint(x: 0.35, y: 0.2),
                .leftAnkle: CGPoint(x: 0.56, y: 0.9), .rightAnkle: CGPoint(x: 0.44, y: 0.9),
            ])
        }
        let r = BarPathFrontal.compute(poses: poses, analysis: .init(), videoSize: size, pixelsPerMetre: 1000,
                                       roll: nil, implement: .dumbbell, exerciseName: "哑铃推举")
        XCTAssertEqual(r.handsAsTilt, false)
        XCTAssertEqual(try XCTUnwrap(r.overall[.hands]).mean, 0.04, accuracy: 1e-9)
        let s = BarPathFrontal.summarize(r, analysis: .init(), implement: .dumbbell)
        XCTAssertTrue(s.lines.contains { $0.text.contains("两只哑铃高度差") && $0.text.contains("4.0 cm") && $0.text.contains("左侧低") })
    }

    func testFrontalNoPoses() {
        let r = BarPathFrontal.compute(poses: [], analysis: .init(), videoSize: size, pixelsPerMetre: 0,
                                       roll: nil, implement: .barbell, exerciseName: "深蹲")
        XCTAssertTrue(r.isEmpty)
        XCTAssertEqual(BarPathFrontal.summarize(r, analysis: .init(), implement: .barbell).headline, "没有识别到人体")
    }
}
