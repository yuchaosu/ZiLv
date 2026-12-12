import XCTest
import CoreGraphics
@testable import ZiLv

/// 重心、脚掌中部、手工调整、杠铃片识别的纯计算测试（合成关节点，不依赖 Vision；最后一个用 Vision 识别画出来的圆）
final class BarPathBodyTests: XCTestCase {

    /// 侧面站立的火柴人（x = cx，脚在 y = 0.95，头顶约 0.05）
    static func standing(cx: Double = 0.5, t: Double = 0, bothSides: Bool = true) -> PoseFrame {
        var p: [PoseJoint: CGPoint] = [
            .nose: CGPoint(x: cx + 0.02, y: 0.12), .leftEar: CGPoint(x: cx, y: 0.12),
            .leftShoulder: CGPoint(x: cx, y: 0.25), .leftElbow: CGPoint(x: cx, y: 0.40), .leftWrist: CGPoint(x: cx, y: 0.53),
            .leftHip: CGPoint(x: cx, y: 0.52), .leftKnee: CGPoint(x: cx, y: 0.74), .leftAnkle: CGPoint(x: cx, y: 0.95),
        ]
        if bothSides {
            for (l, r) in [(PoseJoint.leftEar, PoseJoint.rightEar), (.leftShoulder, .rightShoulder), (.leftElbow, .rightElbow),
                           (.leftWrist, .rightWrist), (.leftHip, .rightHip), (.leftKnee, .rightKnee), (.leftAnkle, .rightAnkle)] {
                p[r] = p[l]
            }
        }
        return PoseFrame(t: t, points: p)
    }

    // MARK: - 节段质量

    func testDeLevaFractionsSumToOne() {
        XCTAssertEqual(BodyCOM.Fractions.male.total, 1, accuracy: 0.001)
        XCTAssertEqual(BodyCOM.Fractions.female.total, 1, accuracy: 0.001)
    }

    func testStandingCOMIsOnBodyLineNearHips() throws {
        let (c, coverage) = try XCTUnwrap(BodyCOM.bodyCOM(Self.standing()))
        XCTAssertEqual(c.x, 0.5, accuracy: 1e-9)
        // 站立时重心约在身高的 55% 处（从脚底算起），即骨盆附近
        XCTAssertGreaterThan(c.y, 0.40)
        XCTAssertLessThan(c.y, 0.52)
        XCTAssertEqual(coverage, 1, accuracy: 1e-9)
    }

    func testMissingFarSideIsMirrored() throws {
        let both = try XCTUnwrap(BodyCOM.bodyCOM(Self.standing()))
        let near = try XCTUnwrap(BodyCOM.bodyCOM(Self.standing(bothSides: false)))
        XCTAssertEqual(both.point.x, near.point.x, accuracy: 1e-9)
        XCTAssertEqual(both.point.y, near.point.y, accuracy: 1e-9)
    }

    func testCOMIsTranslationInvariantAndWeightsSegments() throws {
        let a = try XCTUnwrap(BodyCOM.bodyCOM(Self.standing(cx: 0.5))).point
        let b = try XCTUnwrap(BodyCOM.bodyCOM(Self.standing(cx: 0.6))).point
        XCTAssertEqual(b.x - a.x, 0.1, accuracy: 1e-9)
        // 只把两手腕前移 0.1：重心前移 0.1 × (手 + 前臂 × 0.4574) 的质量比例
        var f = Self.standing()
        for j in [PoseJoint.leftWrist, .rightWrist] { f.joints[j]!.x += 0.1 }
        let m = BodyCOM.Fractions.male
        let c = try XCTUnwrap(BodyCOM.bodyCOM(f)).point
        XCTAssertEqual(c.x - 0.5, 0.1 * 2 * (m.hand + m.forearm * BodyCOM.forearmCOM), accuracy: 1e-9)
    }

    func testCOMNeedsLegs() {
        var f = Self.standing()
        for j in [PoseJoint.leftKnee, .rightKnee, .leftAnkle, .rightAnkle] { f.joints[j] = nil }
        XCTAssertNil(BodyCOM.bodyCOM(f))
        // 低置信度的关节等于没有
        var g = Self.standing()
        for j in [PoseJoint.leftHip, .rightHip] { g.joints[j]!.c = 0.1 }
        XCTAssertNil(BodyCOM.bodyCOM(g))
    }

    func testCombinedCOMAndBarEstimate() {
        let c = BodyCOM.combined(body: CGPoint(x: 0.5, y: 0.5), bodyKg: 80, bar: CGPoint(x: 0.6, y: 0.3), barKg: 120)
        XCTAssertEqual(c.x, 0.56, accuracy: 1e-9)
        XCTAssertEqual(c.y, 0.38, accuracy: 1e-9)
        XCTAssertEqual(BodyCOM.combined(body: CGPoint(x: 0.5, y: 0.5), bodyKg: 80, bar: nil, barKg: 100), CGPoint(x: 0.5, y: 0.5))

        var f = Self.standing()
        f.joints[.rightShoulder]!.x = 0.54
        f.joints[.leftWrist]!.x = 0.6
        XCTAssertEqual(BodyCOM.barEstimate(f, exerciseName: "深蹲")?.x ?? 0, 0.52, accuracy: 1e-9)
        XCTAssertEqual(BodyCOM.barEstimate(f, exerciseName: "卧推")?.x ?? 0, 0.55, accuracy: 1e-9)
        XCTAssertEqual(BodyCOM.medianOffset([CGPoint(x: 1, y: 0), CGPoint(x: 2, y: 5), CGPoint(x: 9, y: 1)]), CGPoint(x: 2, y: 1))
        XCTAssertFalse(BodyCOM.applies(to: "卧推"))
    }

    // MARK: - 脚掌中部、朝向

    func testMidfootLine() throws {
        let poses = (0..<5).map { Self.standing(cx: 0.45, t: Double($0)) }
        let size = CGSize(width: 1000, height: 1000)
        // 小腿 0.21 × 1000 = 210 px → 脚掌中部在踝前 0.17 × 210 = 35.7 px
        let line = try XCTUnwrap(MidFoot.line(poses: poses, forwardSign: 1, videoSize: size))
        XCTAssertEqual(line.ankleX, 0.45, accuracy: 1e-9)
        XCTAssertEqual(line.midfootX, 0.45 + 0.0357, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(MidFoot.line(poses: poses, forwardSign: -1, videoSize: size)).midfootX, 0.45 - 0.0357, accuracy: 1e-6)
        XCTAssertNil(MidFoot.line(poses: poses, forwardSign: nil, videoSize: size))
    }

    func testDeriveFacingAndTorso() {
        var f = Self.standing(t: 1)
        for j in [PoseJoint.leftKnee, .rightKnee] { f.joints[j]!.x = 0.6 }      // 膝在髋前方（右）
        for j in [PoseJoint.leftShoulder, .rightShoulder] { f.joints[j] = PoseJointPoint(x: 0.6, y: 0.42, c: 1) }  // 髋 (0.5,0.52) → 肩前上 45°
        let r = BarPathPose.derive(poses: [f], bottoms: [(rep: 1, t: 1.05)], videoSize: CGSize(width: 1000, height: 1000))
        XCTAssertEqual(r.forwardSign, 1)
        XCTAssertEqual(r.torsoAngles[1] ?? 0, 45, accuracy: 1e-6)
        // 离最低点太远的帧不用
        XCTAssertTrue(BarPathPose.derive(poses: [f], bottoms: [(rep: 1, t: 2)], videoSize: CGSize(width: 1000, height: 1000)).torsoAngles.isEmpty)
    }

    // MARK: - 合成深蹲：重心、相对脚掌中部的指标、调整

    /// 合成深蹲：杠铃轨迹用 BarPathTests.squat，人体随下蹲深度弯曲，面朝画面右侧
    static func squatPoses(_ pts: [BarPathPoint]) -> [PoseFrame] {
        stride(from: 0, to: pts.count, by: 2).map { i in
            let p = pts[i]
            let s = (p.y - 0.1) / 0.5            // 0 站立 … 1 最低点
            let ankle = CGPoint(x: 0.45, y: 0.95)
            let knee = CGPoint(x: 0.45 + 0.12 * s, y: 0.75 + 0.02 * s)
            let hip = CGPoint(x: 0.45 - 0.08 * s, y: 0.55 + 0.2 * s)
            let shoulder = CGPoint(x: p.x - 0.02, y: p.y + 0.02)
            let elbow = CGPoint(x: shoulder.x + 0.03, y: shoulder.y + 0.08)
            let wrist = CGPoint(x: p.x, y: p.y)
            let ear = CGPoint(x: shoulder.x + 0.01, y: shoulder.y - 0.1)
            var j: [PoseJoint: CGPoint] = [.leftEar: ear]
            for (l, r, v) in [(PoseJoint.leftShoulder, PoseJoint.rightShoulder, shoulder), (.leftElbow, .rightElbow, elbow),
                              (.leftWrist, .rightWrist, wrist), (.leftHip, .rightHip, hip), (.leftKnee, .rightKnee, knee),
                              (.leftAnkle, .rightAnkle, ankle)] {
                j[l] = v; j[r] = v
            }
            return PoseFrame(t: p.t, points: j)
        }
    }

    func testBodyAnalysisOnSyntheticSquat() throws {
        let pts = BarPathTests.squat(fps: 30)
        let analysis = BarPathMetrics.analyze(points: pts, xScale: 1, yScale: 1, minRepROM: 0.05)
        XCTAssertEqual(analysis.reps.count, 3)
        let poses = Self.squatPoses(pts)
        let size = CGSize(width: 1000, height: 1000)
        func compute(_ keys: [AdjustKeyframe]) -> BarPathBodyAnalysis {
            BarPathBodyAnalysis.compute(analysis: analysis, poses: poses, exerciseName: "深蹲", videoSize: size, xUnit: 1,
                                        bodyKg: 80, barKg: 100, female: false, comKeys: keys)
        }
        let b = compute([])
        XCTAssertEqual(b.pose.forwardSign, 1)
        XCTAssertEqual(b.pose.torsoAngles.count, 3)
        XCTAssertFalse(b.com.isEmpty)
        let midfoot = try XCTUnwrap(b.midfootX)
        XCTAssertGreaterThan(midfoot, 0.45)
        XCTAssertEqual(b.reps.count, 3)
        for r in analysis.reps {
            let m = try XCTUnwrap(b.reps[r.index])
            let bar = try XCTUnwrap(BarPathBodyAnalysis.barPosition(analysis, at: r.concentricStart))
            XCTAssertEqual(m.barToMidfoot, Double(bar.x) - midfoot, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(abs(m.barToMidfootMax), abs(m.barToMidfoot) - 1e-9)
            XCTAssertNotNil(m.comToMidfoot)
        }
        // 手工把重心整体前移 0.1：每次最低点的重心位置都 +0.1
        let adjusted = compute([AdjustKeyframe(t: 0, dx: 0.1, dy: 0)])
        for r in analysis.reps {
            XCTAssertEqual(adjusted.reps[r.index]!.comToMidfoot! - b.reps[r.index]!.comToMidfoot!, 0.1, accuracy: 1e-6)
        }

        // 进入总结：以脚掌中部为参考
        let metrics = analysis.liftMetrics(forwardSign: b.pose.forwardSign, torsoAngles: b.pose.torsoAngles, body: b.reps)
        XCTAssertNotNil(metrics[0].barToMidfoot)
        XCTAssertNotNil(metrics[0].pathDeviation)
        let s = LiftPathReport.summarize(exerciseName: "深蹲", source: .video, metres: true, directionKnown: true, reps: metrics)
        XCTAssertTrue(s.lines.contains { $0.text.contains("脚掌中部") })
        XCTAssertFalse(s.lines.contains { $0.text.contains("未识别到脚的位置") })

        // 卧推不估计重心
        let bench = BarPathBodyAnalysis.compute(analysis: analysis, poses: poses, exerciseName: "卧推", videoSize: size, xUnit: 1,
                                                bodyKg: 80, barKg: 100, female: false, comKeys: [])
        XCTAssertTrue(bench.com.isEmpty)
        XCTAssertTrue(bench.reps.isEmpty)
    }

    // MARK: - 手工调整

    func testAdjustmentInterpolation() {
        var a = BarPathAdjustments()
        a.set(.bar, t: 1, dx: 0.1, dy: 0)
        // 只有一个关键帧：整体平移
        XCTAssertEqual(BarPathAdjustments.offset(at: 0, keys: a.bar).dx, 0.1, accuracy: 1e-12)
        XCTAssertEqual(BarPathAdjustments.offset(at: 5, keys: a.bar).dx, 0.1, accuracy: 1e-12)
        a.set(.bar, t: 3, dx: -0.1, dy: 0.2)
        XCTAssertEqual(BarPathAdjustments.offset(at: 2, keys: a.bar).dx, 0, accuracy: 1e-12)
        XCTAssertEqual(BarPathAdjustments.offset(at: 2, keys: a.bar).dy, 0.1, accuracy: 1e-12)
        // 同一时刻再设一次：替换
        a.set(.bar, t: 3.01, dx: 0, dy: 0)
        XCTAssertEqual(a.bar.count, 2)
        XCTAssertTrue(a.has(.bar, near: 3))
        XCTAssertFalse(a.has(.com, near: 3))

        let pts = (0..<5).map { BarPathPoint(t: Double($0), x: 0.5, y: 0.5, c: 0.1) }
        let out = a.apply(to: pts)
        XCTAssertEqual(out[0].x, 0.6, accuracy: 1e-12)
        // t = 2 位于关键帧 1 s（+0.1）与 3.01 s（0）之间
        XCTAssertEqual(out[2].x, 0.5 + 0.1 * 1.01 / 2.01, accuracy: 1e-12)
        XCTAssertEqual(out[1].c, 1)      // 用户确认过的帧
        XCTAssertEqual(out[2].c, 0.1)
        XCTAssertEqual(BarPathAdjustments.position(in: pts, at: 1.5), CGPoint(x: 0.5, y: 0.5))

        let decoded = BarPathAdjustments.decode(BarPathAdjustments.encode(a))
        XCTAssertEqual(decoded, a)
        XCTAssertEqual(BarPathAdjustments.encode(BarPathAdjustments()), Data())
        a.remove(.bar, near: 1)
        XCTAssertEqual(a.bar.count, 1)
    }

    func testRecordingRecomputesAfterAdjustment() {
        let pts = BarPathTests.squat(fps: 30)
        var rec = BarPathRecording(videoURL: URL(fileURLWithPath: "/dev/null"), points: pts,
                                   videoSize: CGSize(width: 1, height: 1), fps: 30, pixelsPerMetre: 1,
                                   exerciseName: "深蹲", poses: Self.squatPoses(pts), bodyWeightKg: 80, barWeightKg: 100)
        let before = rec.analysis.samples[0].nx
        rec.adjustments.set(.bar, t: 0, dx: 0.05, dy: 0)
        XCTAssertEqual(rec.analysis.samples[0].nx - before, 0.05, accuracy: 1e-9)
        XCTAssertEqual(rec.points[0].x - pts[0].x, 0.05, accuracy: 1e-12)
        XCTAssertEqual(rec.rawPoints[0].x, pts[0].x)
        XCTAssertFalse(rec.body.com.isEmpty)
    }

    // MARK: - 编码

    func testPoseFrameAndPointCoding() {
        let f = PoseFrame(t: 1.23456, joints: [.leftHip: PoseJointPoint(x: 0.123456, y: 0.5, c: 0.9)])
        let d = PoseFrame.decode(PoseFrame.encode([f]))
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d[0].t, 1.235, accuracy: 1e-9)
        XCTAssertEqual(d[0].joints[.leftHip]?.x ?? 0, 0.1235, accuracy: 1e-9)
        XCTAssertNil(d[0].joints[.rightHip])
        XCTAssertEqual(PoseFrame.encode([]), Data())

        // 姿态回退点多一个元素；旧的 4 元素数据照常读取
        let p = [BarPathPoint(t: 0, x: 0.5, y: 0.5, c: 0.35, s: 1), BarPathPoint(t: 0.1, x: 0.5, y: 0.5)]
        XCTAssertEqual(String(data: BarPathPoint.encode(p), encoding: .utf8), "[[0,0.5,0.5,0.35,1],[0.1,0.5,0.5,1]]")
        let back = BarPathPoint.decode(BarPathPoint.encode(p))
        XCTAssertTrue(back[0].isPoseFallback)
        XCTAssertFalse(back[1].isPoseFallback)
    }

    // MARK: - 杠铃片识别

    static func ellipse(cx: Double, cy: Double, rx: Double, ry: Double, n: Int = 120) -> [CGPoint] {
        (0..<n).map { k in
            let a = Double(k) / Double(n) * 2 * .pi
            return CGPoint(x: cx + rx * cos(a), y: cy + ry * sin(a))
        }
    }

    func testPlateScoring() throws {
        let size = CGSize(width: 640, height: 360)
        let circle = try XCTUnwrap(PlateDetector.evaluate(Self.ellipse(cx: 300, cy: 200, rx: 50, ry: 50), imageSize: size))
        XCTAssertEqual(circle.ry, 50, accuracy: 0.5)
        XCTAssertLessThan(circle.residual, 0.01)
        XCTAssertEqual(circle.coverage, 1)
        // 斜着拍的杠铃片（竖直更长）可以；明显更宽的不行
        XCTAssertNotNil(PlateDetector.evaluate(Self.ellipse(cx: 300, cy: 200, rx: 30, ry: 50), imageSize: size))
        XCTAssertNil(PlateDetector.evaluate(Self.ellipse(cx: 300, cy: 200, rx: 90, ry: 40), imageSize: size))
        // 矩形轮廓
        var rect: [CGPoint] = []
        for k in 0..<40 { let f = Double(k) / 40; rect += [CGPoint(x: 250 + 100 * f, y: 150), CGPoint(x: 350, y: 150 + 100 * f),
                                                           CGPoint(x: 350 - 100 * f, y: 250), CGPoint(x: 250, y: 250 - 100 * f)] }
        XCTAssertNil(PlateDetector.evaluate(rect, imageSize: size))
        // 半个圆（覆盖不足）
        XCTAssertNil(PlateDetector.evaluate(Array(Self.ellipse(cx: 300, cy: 200, rx: 50, ry: 50).prefix(50)), imageSize: size))
        // 太小
        XCTAssertNil(PlateDetector.evaluate(Self.ellipse(cx: 300, cy: 200, rx: 4, ry: 4), imageSize: size))

        // 大圆优先；有姿态提示时，提示附近的候选胜出
        let big = try XCTUnwrap(PlateDetector.evaluate(Self.ellipse(cx: 150, cy: 180, rx: 60, ry: 60), imageSize: size))
        let small = try XCTUnwrap(PlateDetector.evaluate(Self.ellipse(cx: 500, cy: 180, rx: 45, ry: 45), imageSize: size))
        XCTAssertEqual(PlateDetector.pick([small, big], hint: nil), big)
        XCTAssertEqual(PlateDetector.pick([small, big], hint: CGPoint(x: 505, y: 175)), small)
    }

    /// 白底上画一个深色杠铃片（带浅色中心孔）和一个深色矩形，用 Vision 轮廓检测找出杠铃片
    func testPlateDetectionOnRenderedFrame() throws {
        let w = 640, h = 360
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 0.92, green: 0.92, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1))
        // CGContext 原点在左下：显示坐标 (420, 160) → 上下翻转
        ctx.fillEllipse(in: CGRect(x: 420 - 70, y: Double(h) - 160 - 70, width: 140, height: 140))
        ctx.fill(CGRect(x: 60, y: 40, width: 160, height: 60))
        ctx.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 420 - 10, y: Double(h) - 160 - 10, width: 20, height: 20))
        let image = try XCTUnwrap(ctx.makeImage())

        let found = try XCTUnwrap(PlateDetector.detect(in: image, hint: nil))
        XCTAssertEqual(found.center.x * Double(w), 420, accuracy: 5)
        XCTAssertEqual(found.center.y * Double(h), 160, accuracy: 5)
        XCTAssertEqual(found.radius * Double(w), 70, accuracy: 5)
    }
}
