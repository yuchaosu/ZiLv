// 功能展示视频剪辑（AVFoundation，不需要 ffmpeg）
//
//   swift tools/ShowcaseEdit.swift [--raw] <输出.mp4> <片段1.mp4> <标记1.txt> [<片段2.mp4> <标记2.txt> …]
//   --raw：只把几段按顺序拼起来（只去掉每段开头安装 / 启动 App 的时间，不加字幕）
//
// 标记文件由 ZiLvUITests/ShowcaseUITests.swift 写出，每行「unix时间戳<TAB>类型<TAB>文字」：
//   rec    录屏开始（由录屏脚本写入）
//   seg    一段开始，文字是字幕
//   cut    开始一段要剪掉的空白（App 启动 / 加载）
//   resume 空白结束
//   end    结束
// 几段录屏按顺序拼接；剪掉 cut…resume 之间（保留首尾各 0.3 秒）、片头 2 秒标题卡、每段底部烧入字幕，H.264、原分辨率、无音轨。
import AVFoundation
import AppKit
import CoreText
import QuartzCore

var args = Array(CommandLine.arguments.dropFirst())
let rawMode = args.first == "--raw"
if rawMode { args.removeFirst() }
guard args.count >= 3, args.count % 2 == 1 else {
    print("用法：swift ShowcaseEdit.swift [--raw] 输出.mp4 片段1.mp4 标记1.txt [片段2.mp4 标记2.txt …]")
    exit(1)
}
let outURL = URL(fileURLWithPath: args[0])
let title = "紫律 · 功能展示", titleSeconds = rawMode ? 0.0 : 2.0
let purple = CGColor(srgbRed: 0x6E / 255, green: 0x56 / 255, blue: 0xCF / 255, alpha: 1)

// MARK: 标记
struct Mark { let t: Double; let kind: String; let text: String }
func readMarks(_ path: String) -> [Mark] {
    (try! String(contentsOfFile: path, encoding: .utf8)).split(separator: "\n").compactMap { line in
        let p = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard p.count >= 2, let t = Double(p[0]) else { return nil }
        return Mark(t: t, kind: p[1], text: p.count > 2 ? p[2] : "")
    }.sorted { $0.t < $1.t }
}

/// 素材要一直持有：AVAssetTrack 只弱引用它的 asset
var assets: [AVURLAsset] = []
func load(_ url: URL) -> (AVAssetTrack, Double, CGSize, CGAffineTransform) {
    let asset = AVURLAsset(url: url)
    assets.append(asset)
    let sem = DispatchSemaphore(value: 0)
    var r: (AVAssetTrack, Double, CGSize, CGAffineTransform)!
    Task {
        let t = try! await asset.loadTracks(withMediaType: .video).first!
        r = (t, try! await asset.load(.duration).seconds, try! await t.load(.naturalSize), try! await t.load(.preferredTransform))
        sem.signal()
    }
    sem.wait()
    return r
}

// MARK: 拼接
let comp = AVMutableComposition()
let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
let ts = CMTimeScale(600)
var at = CMTime(seconds: titleSeconds, preferredTimescale: ts)
var transform = CGAffineTransform.identity
var natural = CGSize.zero
/// 输出时间轴上的字幕（开始时间, 文字）
var segs: [(Double, String)] = []

for k in stride(from: 1, to: args.count, by: 2) {
    let (track, total, size, tf) = load(URL(fileURLWithPath: args[k]))
    if k == 1 { transform = tf; natural = size }
    let marks = readMarks(args[k + 1])
    let rec = marks.first(where: { $0.kind == "rec" })?.t ?? marks.first?.t ?? 0
    // 原始视频里要保留的区间：剪掉 cut…resume（App 启动、加载），各留 0.3 秒
    var keep: [(Double, Double)] = []
    // 录屏开始到第一幕出现之间（xcodebuild 安装、启动测试）也剪掉
    var cursor = 0.0, cutStart: Double? = rawMode ? nil : 0
    if !rawMode {
        for m in marks {
            let t = max(0, min(total, m.t - rec))
            if m.kind == "cut", cutStart == nil { cutStart = t }
            if m.kind == "resume", let s = cutStart {
                let a = s == 0 ? 0 : s + 0.3, b = t - 0.3
                if b - a > 0.5 { if a > cursor { keep.append((cursor, a)) }; cursor = max(cursor, b) }
                cutStart = nil
            }
        }
    }
    var endT = total
    // 最后一个 cut 之后没有 resume：录到这里结束
    if let s = cutStart { endT = min(total, s + 0.3) }
    // --raw：只去掉开头（安装、启动 App），从第一幕出现开始
    if rawMode, let first = marks.first(where: { $0.kind == "resume" }) { cursor = max(0, min(total, first.t - rec - 0.3)) }
    if endT > cursor { keep.append((cursor, endT)) }
    let base = at.seconds
    func mapTime(_ t: Double) -> Double? {
        var out = base
        for (a, b) in keep {
            if t < a { return out }
            if t <= b { return out + (t - a) }
            out += b - a
        }
        return nil
    }
    for m in marks where m.kind == "seg" { if let o = mapTime(m.t - rec) { segs.append((o, m.text)) } }
    for (a, b) in keep {
        let r = CMTimeRange(start: CMTime(seconds: a, preferredTimescale: ts), end: CMTime(seconds: b, preferredTimescale: ts))
        try! vTrack.insertTimeRange(r, of: track, at: at)
        at = at + r.duration
    }
}
let outDuration = at
// 片头 2 秒：第一段从 2 秒处插入，前面留空，由标题卡盖住
vTrack.preferredTransform = transform
let rendered = natural.applying(transform)
let W = abs(rendered.width), H = abs(rendered.height)
let total = outDuration.seconds

// MARK: 字幕层
/// 文字先画成位图再放进图层（离线导出时 CATextLayer 不会被渲染）
func textLayer(_ s: String, fontSize: CGFloat, color: CGColor, width: CGFloat) -> CALayer {
    let h = fontSize * 1.5
    let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
    let ctx = CGContext(data: nil, width: Int(width), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let bounds = CTLineGetBoundsWithOptions(line, [])
    ctx.textPosition = CGPoint(x: (width - bounds.width) / 2 - bounds.minX, y: (h - bounds.height) / 2 - bounds.minY)
    CTLineDraw(line, ctx)
    let l = CALayer()
    l.contents = ctx.makeImage()
    l.frame = CGRect(x: 0, y: 0, width: width, height: h)
    return l
}
func fade(_ layer: CALayer, from: Double, to: Double) {
    layer.opacity = 0
    let a = CAKeyframeAnimation(keyPath: "opacity")
    let d = to - from
    let f = min(0.25, d / 4)
    a.values = [0, 1, 1, 0]
    a.keyTimes = [0, NSNumber(value: f / d), NSNumber(value: 1 - f / d), 1]
    a.beginTime = from == 0 ? AVCoreAnimationBeginTimeAtZero : from
    a.duration = d
    a.isRemovedOnCompletion = false
    a.fillMode = .both
    layer.add(a, forKey: "fade")
}

let parent = CALayer(), videoLayer = CALayer()
parent.frame = CGRect(x: 0, y: 0, width: W, height: H)
videoLayer.frame = parent.frame
parent.addSublayer(videoLayer)

// 片头标题卡
let card = CALayer()
card.frame = parent.frame
card.backgroundColor = purple
let t1 = textLayer(title, fontSize: W * 0.085, color: .white, width: W)
t1.frame.origin = CGPoint(x: 0, y: H * 0.5)
let t2 = textLayer("饮食 · 训练 · 轨迹分析 · 户外", fontSize: W * 0.04, color: CGColor(gray: 1, alpha: 0.85), width: W)
t2.frame.origin = CGPoint(x: 0, y: H * 0.5 - W * 0.09)
card.addSublayer(t1); card.addSublayer(t2)
card.opacity = 1
let cardAnim = CAKeyframeAnimation(keyPath: "opacity")
cardAnim.values = [1, 1, 0]; cardAnim.keyTimes = [0, 0.85, 1]
cardAnim.beginTime = AVCoreAnimationBeginTimeAtZero; cardAnim.duration = titleSeconds
cardAnim.isRemovedOnCompletion = false; cardAnim.fillMode = .forwards
card.add(cardAnim, forKey: "out")
if !rawMode { parent.addSublayer(card) }

// 每段字幕
let outEnd = outDuration.seconds
var captionLog: [String] = []
for (i, (start, text)) in (rawMode ? [] : segs).enumerated() {
    let end = i + 1 < segs.count ? segs[i + 1].0 : outEnd
    guard end - start > 0.5 else { continue }
    let fontSize = W * 0.042
    let label = textLayer(text, fontSize: fontSize, color: .white, width: W * 0.86)
    let bar = CALayer()
    let barH = fontSize * 2.3
    bar.frame = CGRect(x: W * 0.05, y: H * 0.115, width: W * 0.9, height: barH)
    bar.backgroundColor = CGColor(gray: 0, alpha: 0.62)
    bar.cornerRadius = barH * 0.3
    label.frame = CGRect(x: W * 0.02, y: (barH - fontSize * 1.5) / 2 - fontSize * 0.05, width: W * 0.86, height: fontSize * 1.5)
    bar.addSublayer(label)
    fade(bar, from: start, to: end)
    parent.addSublayer(bar)
    captionLog.append(String(format: "%02d:%04.1f  %@", Int(start) / 60, start.truncatingRemainder(dividingBy: 60), text))
}

// MARK: 导出
let vc = AVMutableVideoComposition()
vc.renderSize = CGSize(width: W, height: H)
vc.frameDuration = CMTime(value: 1, timescale: 30)
let instr = AVMutableVideoCompositionInstruction()
instr.timeRange = CMTimeRange(start: .zero, duration: outDuration)
let li = AVMutableVideoCompositionLayerInstruction(assetTrack: vTrack)
li.setTransform(transform, at: .zero)
instr.layerInstructions = [li]
vc.instructions = [instr]
vc.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)

try? FileManager.default.removeItem(at: outURL)
let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)!
if !rawMode { export.videoComposition = vc }
export.outputURL = outURL
export.outputFileType = .mp4
let done = DispatchSemaphore(value: 0)
export.exportAsynchronously { done.signal() }
done.wait()
if export.status != .completed { print("导出失败：\(String(describing: export.error))"); exit(1) }
print(String(format: "输出 %.1f 秒（片头 %.0f 秒）", outEnd, titleSeconds))
captionLog.forEach { print($0) }
