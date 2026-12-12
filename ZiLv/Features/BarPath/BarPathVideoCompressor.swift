import Foundation
import AVFoundation
import CoreMedia
import SwiftUI
import SwiftData
import UIKit

// MARK: - 设置：视频保存方式

/// 杠铃轨迹分析保存后，视频怎么存
enum BarPathVideoSaveMode: String, CaseIterable, Identifiable, Sendable {
    /// 后台转成 720p / 30 fps，只用来回看轨迹叠加
    case compressed
    /// 保留原始视频
    case original
    /// 删除视频，只保留轨迹点和数据
    case dataOnly

    var id: String { rawValue }
    static let defaultsKey = "barpath_video_save_mode"

    static var current: BarPathVideoSaveMode {
        BarPathVideoSaveMode(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .compressed
    }

    var title: String {
        switch self {
        case .compressed: "压缩保存"
        case .original: "保留原视频"
        case .dataOnly: "只保留数据"
        }
    }
}

// MARK: - 压缩

/// 把杠铃轨迹视频压缩成「够看轨迹」的版本。
///
/// 参数选择：短边 720（720p）。轨迹叠加用的是按原始精度保存的归一化坐标，与视频分辨率无关；
/// 结果页的人体姿态估计本来就把画面缩到 720 以内再识别，所以 720p 不影响重新打开时的前倾角分析，
/// 而 540p 下杠铃片边缘和关节已明显发糊，节省的空间（约再省 40%）不值得。
/// 帧率降到 30 fps：回看叠加足够流畅；时间戳沿用原视频时间轴，叠加按时间（秒）对齐，不受丢帧影响。
/// 码率：HEVC 1.5 Mbps（不支持时退回 H.264 2.5 Mbps）。固定机位的训练视频在这个码率下画面干净。
/// 音频丢弃（分析只用画面）。
enum BarPathVideoCompressor {
    struct Options: Sendable {
        var maxShortSide: Double = 720
        var maxFPS: Double = 30
        var hevcBitrate = 1_500_000
        var h264Bitrate = 2_500_000
        /// 测试用：强制 H.264
        var forceH264 = false
    }

    struct Report: Sendable {
        var inputBytes: Int64
        var outputBytes: Int64
        /// 编码尺寸（未应用 preferredTransform）
        var size: CGSize
        var fps: Double
        var codec: AVVideoCodecType
    }

    enum CompressError: LocalizedError {
        case noVideoTrack
        case cannotWrite(String)
        case notSmaller

        var errorDescription: String? {
            switch self {
            case .noVideoTrack: "视频里没有画面"
            case .cannotWrite(let m): "视频压缩失败：\(m)"
            case .notSmaller: "压缩后没有变小"
            }
        }
    }

    /// 是否值得压缩：分辨率、帧率或码率明显高于目标
    static func needsCompression(_ url: URL, options: Options = Options()) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (natural, fps, rate) = try? await track.load(.naturalSize, .nominalFrameRate, .estimatedDataRate)
        else { return false }
        let shortSide = min(abs(natural.width), abs(natural.height))
        return shortSide > options.maxShortSide + 8 || Double(fps) > options.maxFPS + 1
            || Double(rate) > Double(options.h264Bitrate) * 1.5
    }

    /// 偶数像素，编码器要求
    private static func even(_ v: Double) -> Int { max(2, Int((v / 2).rounded()) * 2) }

    /// 压缩 `input` 写到 `output`（已存在则覆盖）。保留原视频的 preferredTransform（按缩放比例换算平移量）与时长。
    static func compress(input: URL, output: URL, options: Options = Options()) async throws -> Report {
        try? FileManager.default.removeItem(at: output)
        if !options.forceH264 {
            do {
                return try await encode(input: input, output: output, codec: .hevc, bitrate: options.hevcBitrate, options: options)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // 设备不支持 HEVC 编码等情况：退回 H.264
                try? FileManager.default.removeItem(at: output)
            }
        }
        return try await encode(input: input, output: output, codec: .h264, bitrate: options.h264Bitrate, options: options)
    }

    private static func encode(input: URL, output: URL, codec: AVVideoCodecType, bitrate: Int,
                               options: Options) async throws -> Report {
        let asset = AVURLAsset(url: input)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CompressError.noVideoTrack }
        let (natural, transform, nominalFPS, trackRange) = try await track.load(.naturalSize, .preferredTransform,
                                                                                 .nominalFrameRate, .timeRange)
        let duration = try await asset.load(.duration)

        // 目标尺寸：保持原始（未旋转）方向按比例缩小，短边不超过 maxShortSide
        let nw = abs(natural.width), nh = abs(natural.height)
        let scale = min(1, options.maxShortSide / max(min(nw, nh), 1))
        let w = even(nw * scale), h = even(nh * scale)
        let sx = Double(w) / nw, sy = Double(h) / nh
        let fps = min(Double(nominalFPS > 0 ? nominalFPS : 30), options.maxFPS)

        // 视频合成负责缩放、按 1/fps 网格取帧（降帧率），并把 HDR（HLG / 杜比视界）转成 SDR BT.709
        let composition = AVMutableVideoComposition()
        composition.renderSize = CGSize(width: w, height: h)
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(CGAffineTransform(scaleX: sx, y: sy), at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]

        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [track],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        readerOutput.videoComposition = composition
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else { throw CompressError.cannotWrite("无法读取视频") }
        reader.add(readerOutput)

        let fileType: AVFileType = ["mp4", "m4v"].contains(output.pathExtension.lowercased()) ? .mp4 : .mov
        let writer = try AVAssetWriter(outputURL: output, fileType: fileType)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
            AVVideoMaxKeyFrameIntervalKey: Int(fps.rounded()) * 2,
        ]
        if codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let settings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw CompressError.cannotWrite("不支持 \(codec.rawValue) 编码")
        }
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        writerInput.expectsMediaDataInRealTime = false
        // 保留朝向：旋转部分不变，平移量随画面一起缩放
        writerInput.transform = CGAffineTransform(a: transform.a, b: transform.b, c: transform.c, d: transform.d,
                                                  tx: transform.tx * sx, ty: transform.ty * sy)
        guard writer.canAdd(writerInput) else { throw CompressError.cannotWrite("无法写入视频") }
        writer.add(writerInput)

        guard reader.startReading() else { throw CompressError.cannotWrite(reader.error?.localizedDescription ?? "读取失败") }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw CompressError.cannotWrite(writer.error?.localizedDescription ?? "写入失败")
        }
        writer.startSession(atSourceTime: .zero)

        let pump = Pump(reader: reader, output: readerOutput, input: writerInput)
        let ok = await withTaskCancellationHandler {
            await pump.run()
        } onCancel: {
            pump.cancel()
        }
        if Task.isCancelled || !ok || reader.status == .failed {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            if Task.isCancelled { throw CancellationError() }
            throw CompressError.cannotWrite(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "编码失败")
        }
        // 结束时间与原视频一致，保证时长不变（最后几帧被丢掉时也一样）
        writer.endSession(atSourceTime: CMTimeMaximum(trackRange.end, duration))
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: output)
            throw CompressError.cannotWrite(writer.error?.localizedDescription ?? "写入失败")
        }
        return Report(inputBytes: BarPathStorage.fileSize(input), outputBytes: BarPathStorage.fileSize(output),
                      size: CGSize(width: w, height: h), fps: fps, codec: codec)
    }

    /// 在专用队列上把读到的帧送进编码器
    private final class Pump: @unchecked Sendable {
        let reader: AVAssetReader
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
        private let queue = DispatchQueue(label: "barpath.compress", qos: .utility)
        private let lock = NSLock()
        private var cancelled = false

        init(reader: AVAssetReader, output: AVAssetReaderOutput, input: AVAssetWriterInput) {
            self.reader = reader; self.output = output; self.input = input
        }

        func cancel() { lock.withLock { cancelled = true } }
        private var isCancelled: Bool { lock.withLock { cancelled } }

        /// 返回是否全部写完
        func run() async -> Bool {
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                var finished = false
                input.requestMediaDataWhenReady(on: queue) { [self] in
                    guard !finished else { return }
                    while input.isReadyForMoreMediaData {
                        if isCancelled {
                            finished = true; input.markAsFinished(); cont.resume(returning: false); return
                        }
                        guard let sample = output.copyNextSampleBuffer() else {
                            finished = true; input.markAsFinished()
                            cont.resume(returning: reader.status == .completed); return
                        }
                        if !input.append(sample) {
                            finished = true; input.markAsFinished(); cont.resume(returning: false); return
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 存储：原地压缩

extension BarPathStorage {
    /// 把 Documents/BarPath/ 下的视频原地压缩。先写到临时文件，完成后原子替换；失败时原视频不动。
    /// 返回节省的字节数（不需要压缩或压缩后没变小时返回 0）。
    @discardableResult
    static func compressInPlace(_ filename: String,
                                options: BarPathVideoCompressor.Options = .init()) async throws -> Int64 {
        guard !filename.isEmpty else { return 0 }
        let original = url(for: filename)
        guard FileManager.default.fileExists(atPath: original.path),
              await BarPathVideoCompressor.needsCompression(original, options: options) else { return 0 }
        // 临时文件放在系统的替换目录（与原文件同一卷，且不在 BarPath 目录里，不会被清理孤儿文件误删）
        let tempDir = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                  appropriateFor: original, create: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let temp = tempDir.appending(path: "compressed." + (original.pathExtension.isEmpty ? "mov" : original.pathExtension))
        let report = try await BarPathVideoCompressor.compress(input: original, output: temp, options: options)
        guard report.outputBytes > 0, report.outputBytes < report.inputBytes else { return 0 }
        // 期间记录被删除：不再写回
        guard FileManager.default.fileExists(atPath: original.path) else { return 0 }
        _ = try FileManager.default.replaceItemAt(original, withItemAt: temp)
        return report.inputBytes - report.outputBytes
    }

    /// 目录下所有视频的总大小
    static var totalBytes: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return files.reduce(0) { $0 + fileSize(url(for: $1)) }
    }
}

// MARK: - 后台压缩队列

/// 保存后在后台逐个压缩视频；记录列表据此显示「压缩中」
@MainActor @Observable
final class BarPathVideoCompression {
    static let shared = BarPathVideoCompression()

    private(set) var pending: [String] = []
    private(set) var current: String?
    /// 本次启动以来节省的空间
    private(set) var savedBytes: Int64 = 0
    @ObservationIgnored private var worker: Task<Void, Never>?

    var isBusy: Bool { current != nil || !pending.isEmpty }
    func isCompressing(_ filename: String) -> Bool { !filename.isEmpty && (current == filename || pending.contains(filename)) }

    /// 刚保存的视频分析：按设置压缩、保留或删除视频
    func handleSaved(videoFilename: String, mode: BarPathVideoSaveMode = .current) {
        switch mode {
        case .compressed: enqueue([videoFilename])
        case .original: break
        case .dataOnly: BarPathStorage.delete(videoFilename)
        }
    }

    func enqueue(_ filenames: [String]) {
        for name in filenames where !name.isEmpty && !isCompressing(name) { pending.append(name) }
        guard worker == nil, !pending.isEmpty else { return }
        worker = Task { await drain() }
    }

    private func drain() async {
        while !pending.isEmpty {
            let name = pending.removeFirst()
            current = name
            // 切到后台时向系统申请一点时间把当前这个做完；超时就放弃，原视频不受影响，下次可再压缩
            var bgTask = UIBackgroundTaskIdentifier.invalid
            let job = Task.detached(priority: .utility) { try await BarPathStorage.compressInPlace(name) }
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "压缩杠铃轨迹视频") {
                job.cancel()
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
            if let saved = try? await job.value { savedBytes += saved }
            if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask) }
        }
        current = nil
        worker = nil
    }
}

// MARK: - 设置界面

/// 「我的」里的杠铃轨迹视频设置
struct BarPathVideoSettingsSection: View {
    @AppStorage(BarPathVideoSaveMode.defaultsKey) private var modeRaw = BarPathVideoSaveMode.compressed.rawValue
    @Query private var sessions: [BarPathSession]
    @State private var usage: Int64?
    private var compression: BarPathVideoCompression { .shared }

    var body: some View {
        Section {
            Picker("视频保存方式", selection: $modeRaw) {
                ForEach(BarPathVideoSaveMode.allCases) { Text($0.title).tag($0.rawValue) }
            }
            if let usage {
                LabeledContent("视频占用", value: ByteCountFormatter.string(fromByteCount: usage, countStyle: .file))
            }
            if compression.isBusy {
                HStack {
                    ProgressView()
                    Text("正在压缩，剩余 \(compression.pending.count + (compression.current == nil ? 0 : 1)) 个")
                        .foregroundStyle(.secondary)
                }
            } else if !videoFiles.isEmpty {
                Button("压缩已保存的视频") { compression.enqueue(videoFiles) }
            }
        } header: {
            Text("杠铃轨迹")
        } footer: {
            Text("压缩保存：分析完成并保存后，在后台把视频转成 720p、30 fps，通常只占原来的几分之一；轨迹和数据按原始精度保存，不受影响。保留原视频：不压缩。只保留数据：保存后删除视频，回看时只显示轨迹和数据。")
        }
        .task(id: compression.isBusy) {
            let bytes = await Task.detached(priority: .utility) { BarPathStorage.totalBytes }.value
            usage = bytes
        }
    }

    private var videoFiles: [String] {
        sessions.filter { !$0.isWrist && !$0.videoFilename.isEmpty }.map(\.videoFilename)
    }
}
