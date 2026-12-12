import XCTest
import AVFoundation
import CoreVideo
@testable import ZiLv

final class BarPathCompressionTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "BarPathCompressionTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - 合成视频

    /// iPhone 竖拍视频的 preferredTransform：横向编码 1920×1080，顺时针旋转 90° 显示为 1080×1920
    static let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)

    /// 生成 1080p60 H.264 视频：噪声背景（逼近真实视频的高码率）+ 一个上下运动的白色方块
    static func makeVideo(at url: URL, seconds: Double = 2, fps: Int32 = 60, bitrate: Int = 20_000_000) async throws {
        let w = 1920, h = 1080
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate],
        ])
        input.expectsMediaDataInRealTime = false
        input.transform = portrait
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        let frames = Int(seconds * Double(fps))
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let pb = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pb, [])
            let base = CVPixelBufferGetBaseAddress(pb)!
            let rowBytes = CVPixelBufferGetBytesPerRow(pb)
            // 8×8 像素块的随机灰度噪声
            for by in stride(from: 0, to: h, by: 8) {
                let first = (base + by * rowBytes).assumingMemoryBound(to: UInt32.self)
                for bx in stride(from: 0, to: w, by: 8) {
                    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                    let g = UInt32(seed & 0x7F) + 64
                    (first + bx).update(repeating: 0xFF00_0000 | g << 16 | g << 8 | g, count: min(8, w - bx))
                }
                // 同一块行的其余 7 行直接复制
                for y in (by + 1)..<min(by + 8, h) { memcpy(base + y * rowBytes, first, w * 4) }
            }
            // 运动的方块（模拟杠铃片）
            let cy = Int(540 + 300 * sin(Double(i) / Double(fps) * .pi))
            for y in max(0, cy - 60)..<min(h, cy + 60) {
                let row = (base + y * rowBytes).assumingMemoryBound(to: UInt32.self)
                for x in 900..<1020 { row[x] = 0xFFFF_FFFF }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            XCTAssertTrue(adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: fps))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "")
    }

    private struct Probe {
        var natural: CGSize
        var transform: CGAffineTransform
        var fps: Float
        var duration: Double
        var frameCount: Int
        var lastFrameTime: Double
    }

    private func probe(_ url: URL) async throws -> Probe {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let (natural, transform, fps) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(out)
        reader.startReading()
        var count = 0, last = 0.0
        while let s = out.copyNextSampleBuffer() {
            if CMSampleBufferGetNumSamples(s) > 0 { count += 1; last = max(last, s.presentationTimeStamp.seconds) }
        }
        return Probe(natural: natural, transform: transform, fps: fps, duration: duration, frameCount: count, lastFrameTime: last)
    }

    // MARK: - 测试

    func testCompress1080p60To720p30() async throws {
        let src = dir.appending(path: "src.mov"), dst = dir.appending(path: "dst.mov")
        try await Self.makeVideo(at: src)
        let before = try await probe(src)
        XCTAssertEqual(before.natural, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(before.fps, 60, accuracy: 0.5)

        let needs = await BarPathVideoCompressor.needsCompression(src)
        XCTAssertTrue(needs)
        let report = try await BarPathVideoCompressor.compress(input: src, output: dst)
        let after = try await probe(dst)

        // 分辨率：原始方向按比例缩到短边 720
        XCTAssertEqual(after.natural, CGSize(width: 1280, height: 720))
        // 朝向：旋转部分不变，平移量随画面缩放，显示尺寸为 720×1280 竖屏
        XCTAssertEqual(after.transform.a, before.transform.a); XCTAssertEqual(after.transform.b, before.transform.b)
        XCTAssertEqual(after.transform.c, before.transform.c); XCTAssertEqual(after.transform.d, before.transform.d)
        let display = CGRect(origin: .zero, size: after.natural).applying(after.transform)
        XCTAssertEqual(abs(display.width), 720, accuracy: 0.5)
        XCTAssertEqual(abs(display.height), 1280, accuracy: 0.5)
        XCTAssertEqual(display.minX, 0, accuracy: 0.5); XCTAssertEqual(display.minY, 0, accuracy: 0.5)
        // 帧率与时长：约 30 fps，时长不变（叠加按时间对齐）
        XCTAssertEqual(after.fps, 30, accuracy: 1)
        XCTAssertEqual(after.frameCount, 60, accuracy: 2)
        XCTAssertEqual(after.duration, before.duration, accuracy: 1.0 / 30)
        XCTAssertEqual(after.lastFrameTime, before.lastFrameTime, accuracy: 1.0 / 30 + 0.001)
        // 体积明显变小
        XCTAssertLessThan(report.outputBytes, report.inputBytes / 4)
        print(String(format: "[BarPath 压缩] %@ %.0f×%.0f@%.0ffps：%.2f MB → %.2f MB（%.1f%%，缩小 %.1f 倍）",
                     report.codec.rawValue, report.size.width, report.size.height, report.fps,
                     Double(report.inputBytes) / 1e6, Double(report.outputBytes) / 1e6,
                     100 * Double(report.outputBytes) / Double(report.inputBytes),
                     Double(report.inputBytes) / Double(report.outputBytes)))

        // 压缩后的视频不需要再压缩
        let again = await BarPathVideoCompressor.needsCompression(dst)
        XCTAssertFalse(again)
    }

    func testH264Fallback() async throws {
        let src = dir.appending(path: "src.mov"), dst = dir.appending(path: "dst.mp4")
        try await Self.makeVideo(at: src, seconds: 1)
        var options = BarPathVideoCompressor.Options()
        options.forceH264 = true
        let report = try await BarPathVideoCompressor.compress(input: src, output: dst, options: options)
        XCTAssertEqual(report.codec, .h264)
        let after = try await probe(dst)
        XCTAssertEqual(after.natural, CGSize(width: 1280, height: 720))
        XCTAssertEqual(after.fps, 30, accuracy: 1)
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
    }

    /// 原地压缩：替换后文件名不变；失败（非视频文件）时原文件保留
    func testCompressInPlaceKeepsOriginalOnFailure() async throws {
        let name = "test-\(UUID().uuidString).mov"
        let url = BarPathStorage.url(for: name)
        defer { BarPathStorage.delete(name) }
        try Data("not a video".utf8).write(to: url)
        let saved = try? await BarPathStorage.compressInPlace(name)
        XCTAssertEqual(saved ?? 0, 0)
        XCTAssertEqual(try Data(contentsOf: url), Data("not a video".utf8))

        try FileManager.default.removeItem(at: url)
        try await Self.makeVideo(at: url, seconds: 1)
        let size = BarPathStorage.fileSize(url)
        let saved2 = try await BarPathStorage.compressInPlace(name)
        XCTAssertGreaterThan(saved2, 0)
        XCTAssertEqual(BarPathStorage.fileSize(url), size - saved2)
        let after = try await probe(url)
        XCTAssertEqual(after.natural, CGSize(width: 1280, height: 720))
    }

    func testSaveModeDefault() {
        let key = BarPathVideoSaveMode.defaultsKey
        let old = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(BarPathVideoSaveMode.current, .compressed)
        UserDefaults.standard.set("dataOnly", forKey: key)
        XCTAssertEqual(BarPathVideoSaveMode.current, .dataOnly)
        UserDefaults.standard.set("garbage", forKey: key)
        XCTAssertEqual(BarPathVideoSaveMode.current, .compressed)
    }

    @MainActor
    func testDataOnlyDeletesVideo() throws {
        let name = "test-\(UUID().uuidString).mov"
        let url = BarPathStorage.url(for: name)
        try Data([1, 2, 3]).write(to: url)
        BarPathVideoCompression.shared.handleSaved(videoFilename: name, mode: .dataOnly)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(BarPathVideoCompression.shared.isCompressing(name))
    }
}
