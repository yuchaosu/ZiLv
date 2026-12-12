import XCTest
import AVFoundation
import CoreGraphics
@testable import ZiLv

final class BarPathTests: XCTestCase {

    // MARK: - 合成数据

    /// 一段竖直运动：(时长, 起点高度, 终点高度)，用半余弦插值，峰值速度出现在中点
    typealias Phase = (duration: Double, from: Double, to: Double)

    /// 按给定帧率采样，返回归一化坐标的点（xScale = yScale = 1 时单位即"米"）
    static func synth(_ phases: [Phase], fps: Double, sway: Double = 0, noise: Double = 0,
                      x0: Double = 0.5) -> [BarPathPoint] {
        let total = phases.map(\.duration).reduce(0, +)
        var seed: UInt64 = 42
        func rand() -> Double {   // 确定性的伪随机数，范围 -1…1
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53) * 2 - 1
        }
        return stride(from: 0.0, through: total, by: 1 / fps).map { t in
            var start = 0.0, height = phases.last!.to
            for p in phases {
                if t <= start + p.duration {
                    let f = (t - start) / p.duration
                    height = p.from + (p.to - p.from) * (1 - cos(.pi * f)) / 2
                    break
                }
                start += p.duration
            }
            let x = x0 + sway * sin(2 * .pi * t / 3) + noise * rand()
            return BarPathPoint(t: t, x: x, y: 1 - height + noise * rand(), c: 0.9)
        }
    }

    /// 深蹲：站立 → 3 次（下 1.2 s，起 0.8/0.9/1.0 s，顶部停 0.5 s）
    static func squat(fps: Double, noise: Double = 0) -> [BarPathPoint] {
        let top = 0.9, bottom = 0.4
        var phases: [Phase] = [(1, top, top)]
        for up in [0.8, 0.9, 1.0] { phases += [(1.2, top, bottom), (up, bottom, top), (0.5, top, top)] }
        return synth(phases, fps: fps, sway: 0.03, noise: noise)
    }

    func analyze(_ pts: [BarPathPoint]) -> BarPathMetrics.Result {
        BarPathMetrics.analyze(points: pts, xScale: 1, yScale: 1, minRepROM: 0.05)
    }

    // MARK: - 指标

    func testSquatRepsAndVelocities() {
        for fps in [30.0, 240.0] {
            let r = analyze(Self.squat(fps: fps))
            XCTAssertEqual(r.pattern, .downUp)
            XCTAssertEqual(r.reps.count, 3, "fps \(fps)")
            XCTAssertEqual(r.totalROM, 0.5, accuracy: 0.02)
            for (rep, up) in zip(r.reps, [0.8, 0.9, 1.0]) {
                XCTAssertEqual(rep.rom, 0.5, accuracy: 0.02)
                // 平均速度 = 0.5 / 用时；去掉首尾极慢部分后略高，容差 8%
                XCTAssertEqual(rep.meanVelocity, 0.5 / up, accuracy: 0.08 * 0.5 / up, "fps \(fps)")
                // 半余弦峰值速度 = π/2 × 平均速度（平滑会略微削峰）
                XCTAssertEqual(rep.peakVelocity, .pi / 2 * 0.5 / up, accuracy: 0.06 * .pi / 2 * 0.5 / up)
                XCTAssertEqual(rep.duration, up, accuracy: 0.12 * up)
                // 着色范围包含离心阶段
                XCTAssertLessThan(rep.start, rep.concentricStart - 0.8)
            }
            // 速度损失：(1/0.8 − 1/1.0) / (1/0.8) = 20%
            XCTAssertEqual(r.velocityLossFromFirst ?? 0, 20, accuracy: 3)
            XCTAssertEqual(r.velocityLossFromBest ?? 0, 20, accuracy: 3)
            XCTAssertEqual(r.maxHorizontalDeviation, 0.03, accuracy: 0.004)
        }
    }

    func testDeadliftPattern() {
        let floor = 0.2, top = 0.75
        var phases: [Phase] = [(1, floor, floor)]
        for _ in 0..<3 { phases += [(0.7, floor, top), (0.6, top, top), (0.9, top, floor), (0.8, floor, floor)] }
        let r = analyze(Self.synth(phases, fps: 60))
        XCTAssertEqual(r.pattern, .upDown)
        XCTAssertEqual(r.reps.count, 3)
        for rep in r.reps {
            XCTAssertEqual(rep.rom, 0.55, accuracy: 0.02)
            XCTAssertEqual(rep.meanVelocity, 0.55 / 0.7, accuracy: 0.08 * 0.55 / 0.7)
            // 硬拉类：着色范围包含之后的下放
            XCTAssertGreaterThan(rep.end, rep.concentricEnd + 0.6)
        }
        XCTAssertEqual(r.velocityLossFromFirst ?? 99, 0, accuracy: 3)
    }

    func testNoiseAndLowConfidenceGaps() {
        var pts = Self.squat(fps: 60, noise: 0.003)
        // 中间 0.2 秒跟丢：坐标乱跳、置信度很低
        for i in 200..<212 { pts[i].x = 0.9; pts[i].y = 0.1; pts[i].c = 0.05 }
        let r = analyze(pts)
        XCTAssertEqual(r.reps.count, 3)
        XCTAssertEqual(r.maxHorizontalDeviation, 0.03, accuracy: 0.01)
        XCTAssertTrue(r.samples[205].lowConfidence)
        XCTAssertEqual(r.lowConfidenceRatio, 12 / Double(pts.count), accuracy: 1e-9)
        for (rep, up) in zip(r.reps, [0.8, 0.9, 1.0]) {
            XCTAssertEqual(rep.meanVelocity, 0.5 / up, accuracy: 0.1 * 0.5 / up)
        }
    }

    func testStillBarHasNoReps() {
        let r = analyze(Self.synth([(3, 0.5, 0.5)], fps: 30, noise: 0.002))
        XCTAssertTrue(r.reps.isEmpty)
        XCTAssertNil(r.velocityLossFromFirst)
    }

    func testFillGapsInterpolates() {
        let pts = (0..<10).map { (i: Int) -> BarPathPoint in
            let c: Double = (i == 4 || i == 5) ? 0 : 1
            return BarPathPoint(t: Double(i) * 0.1, x: Double(i), y: 0, c: c)
        }
        let filled = BarPathMetrics.fillGaps(pts)
        XCTAssertEqual(filled[4].x, 4, accuracy: 1e-9)
        XCTAssertEqual(filled[5].x, 5, accuracy: 1e-9)
        XCTAssertTrue(filled[4].low)
    }

    func testCalibratedUnits() {
        // 1080×1920 画面，每米 600 像素 → 归一化 y 的 1 等于 3.2 m
        let pts = Self.squat(fps: 30).map { BarPathPoint(t: $0.t, x: $0.x, y: 0.5 + ($0.y - 0.5) / 3.2, c: $0.c) }
        let r = BarPathMetrics.analyze(points: pts, videoSize: CGSize(width: 1080, height: 1920), pixelsPerMetre: 600)
        XCTAssertTrue(r.calibrated)
        XCTAssertEqual(r.reps.count, 3)
        XCTAssertEqual(r.totalROM, 0.5, accuracy: 0.02)
        let px = BarPathMetrics.analyze(points: pts, videoSize: CGSize(width: 1080, height: 1920), pixelsPerMetre: 0)
        XCTAssertFalse(px.calibrated)
        XCTAssertEqual(px.totalROM, 300, accuracy: 12)
        XCTAssertEqual(px.reps.count, 3)
    }

    func testPointsRoundTrip() {
        let pts = [BarPathPoint(t: 0.0333333, x: 0.123456789, y: 0.5, c: 0.8)]
        let decoded = BarPathPoint.decode(BarPathPoint.encode(pts))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].x, 0.12346, accuracy: 1e-9)
        XCTAssertEqual(String(data: BarPathPoint.encode(pts), encoding: .utf8), "[[0.03333,0.12346,0.5,0.8]]")
    }

    func testOrientation() {
        XCTAssertEqual(BarPathTracker.orientation(of: .identity), .up)
        XCTAssertEqual(BarPathTracker.orientation(of: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)), .right)
        XCTAssertEqual(BarPathTracker.orientation(of: CGAffineTransform(rotationAngle: .pi)), .down)
    }

    // MARK: - 端到端：合成视频 → Vision 跟踪 → 指标

    /// 浅色背景上一个深色"杠铃片"（带白色中心孔和辐条纹理）做 3 次深蹲式运动。
    /// 在模拟器上 Vision 跟踪器会跑在 CPU 上，结果与真机略有差异，因此容差放宽。
    func testEndToEndTracking() async throws {
        try await runEndToEnd(portrait: false)
    }

    /// 竖拍视频（缓冲区横向 + preferredTransform 旋转 90°），验证方向换算
    func testEndToEndTrackingPortrait() async throws {
        try await runEndToEnd(portrait: true)
    }

    private func runEndToEnd(portrait: Bool) async throws {
        let fps = 30.0
        let truth = Self.squat(fps: fps)   // 显示坐标中的真实中心（y 向下）
        let url = FileManager.default.temporaryDirectory.appending(path: "barpath-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        // 显示画面 360×640（竖）或 640×360（横）
        let display = portrait ? CGSize(width: 360, height: 640) : CGSize(width: 640, height: 360)
        let plateRadius = 36.0
        try await Self.writeVideo(to: url, display: display, portrait: portrait, fps: fps, radius: plateRadius,
                                   count: truth.count) { i in
            // 在横屏画面里把 0.4–0.9 的高度映射到画面中部
            CGPoint(x: truth[i].x * display.width, y: (0.25 + 0.7 * (truth[i].y - 0.1)) * display.height)
        }

        let info = try await BarPathTracker.info(for: url)
        XCTAssertEqual(info.size.width, display.width, accuracy: 1)
        XCTAssertEqual(info.size.height, display.height, accuracy: 1)

        let c0 = CGPoint(x: truth[0].x, y: 0.25 + 0.7 * (truth[0].y - 0.1))
        let w = 2 * plateRadius / display.width, h = 2 * plateRadius / display.height
        let points = try await BarPathTracker.track(url: url, initialBox: CGRect(x: c0.x - w / 2, y: c0.y - h / 2,
                                                                                 width: w, height: h),
                                                     exerciseName: "深蹲") { _ in }.points
        // 画面里没有人：不应出现姿态回退点
        XCTAssertFalse(points.contains { $0.isPoseFallback })
        XCTAssertEqual(points.count, truth.count, accuracy: 2)

        var errors: [Double] = []
        for (p, q) in zip(points, truth) {
            let dx = (p.x - q.x) * display.width
            let dy = (p.y - (0.25 + 0.7 * (q.y - 0.1))) * display.height
            errors.append((dx * dx + dy * dy).squareRoot())
        }
        let meanError = errors.reduce(0, +) / Double(errors.count)
        print("端到端跟踪（\(portrait ? "竖" : "横")）：平均误差 \(meanError) px，最大 \(errors.max() ?? 0) px")
        XCTAssertLessThan(meanError, 8, "平均跟踪误差（像素）")

        let r = BarPathMetrics.analyze(points: points, videoSize: display, pixelsPerMetre: 0)
        XCTAssertEqual(r.reps.count, 3)
        XCTAssertEqual(r.pattern, .downUp)
    }

    private static func writeVideo(to url: URL, display: CGSize, portrait: Bool, fps: Double, radius: Double,
                                   count: Int, center: (Int) -> CGPoint) async throws {
        // 缓冲区始终是横向的；竖拍时通过 transform 旋转显示
        let buffer = CGSize(width: max(display.width, display.height), height: min(display.width, display.height))
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: buffer.width, AVVideoHeightKey: buffer.height
        ])
        input.expectsMediaDataInRealTime = false
        if portrait { input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: buffer.height, ty: 0) }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: buffer.width, kCVPixelBufferHeightKey as String: buffer.height
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        for i in 0..<count {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            let pixels = pb!
            CVPixelBufferLockBaseAddress(pixels, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: Int(buffer.width),
                                height: Int(buffer.height), bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            // 改成左上角原点
            ctx.translateBy(x: 0, y: buffer.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.setFillColor(gray: 0.85, alpha: 1)
            ctx.fill(CGRect(origin: .zero, size: buffer))
            // 背景上的几条竖线，模拟深蹲架
            ctx.setFillColor(gray: 0.6, alpha: 1)
            for k in 0..<4 { ctx.fill(CGRect(x: Double(k) * buffer.width / 4 + 20, y: 0, width: 6, height: buffer.height)) }

            // 显示坐标 → 缓冲区坐标：竖拍（顺时针 90°）时 bx = dy, by = W_display − dx
            let d = center(i)
            let c = portrait ? CGPoint(x: d.y, y: display.width - d.x) : d
            ctx.setFillColor(gray: 0.12, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
            ctx.setStrokeColor(gray: 0.5, alpha: 1)
            ctx.setLineWidth(3)
            for k in 0..<6 {
                let a = Double(k) * .pi / 3
                ctx.move(to: c)
                ctx.addLine(to: CGPoint(x: c.x + cos(a) * radius * 0.85, y: c.y + sin(a) * radius * 0.85))
            }
            ctx.strokePath()
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "")
    }
}
