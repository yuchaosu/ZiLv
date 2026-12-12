import XCTest
import UIKit
@testable import ZiLv

/// 固定种子的伪随机数，保证每次生成的"噪点照片"相同、测试可重复
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// Apple Vision 端到端：渲染营养成分表图片 → VNRecognizeTextRequest 识别 → 按行归并 → 解析数值
final class VisionOCRTests: XCTestCase {

    /// 按表格排版渲染标签：每行"项目 / 数值 / 百分比"分三列（真实标签就是这样，Vision 会识别成多个文本块）
    private func renderLabel(_ rows: [[String]], title: String, rotation: CGFloat = 0, noisy: Bool = false,
                             seed: UInt64 = 42, noiseDots: Int = 4000) -> UIImage {
        let size = CGSize(width: 720, height: 120 + CGFloat(rows.count) * 54)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            (noisy ? UIColor(white: 0.93, alpha: 1) : UIColor.white).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            if rotation != 0 {
                cg.translateBy(x: size.width / 2, y: size.height / 2)
                cg.rotate(by: rotation)
                cg.translateBy(x: -size.width / 2, y: -size.height / 2)
            }
            let titleFont = UIFont.systemFont(ofSize: 40, weight: .black)
            (title as NSString).draw(at: CGPoint(x: 40, y: 30), withAttributes: [.font: titleFont, .foregroundColor: UIColor.black])
            let font = UIFont.systemFont(ofSize: 28, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            for (i, row) in rows.enumerated() {
                let y = 100 + CGFloat(i) * 54
                cg.setFillColor(UIColor.black.cgColor)
                cg.fill(CGRect(x: 40, y: y - 6, width: 640, height: 1.5))
                let xs: [CGFloat] = [40, 380, 580]
                for (j, cell) in row.enumerated() where j < xs.count {
                    (cell as NSString).draw(at: CGPoint(x: xs[j], y: y + 6), withAttributes: attrs)
                }
            }
            if noisy {
                // 轻微噪点，模拟拍照
                var rng = SeededRNG(seed: seed)
                for _ in 0..<noiseDots {
                    let p = CGPoint(x: CGFloat.random(in: 0..<size.width, using: &rng), y: CGFloat.random(in: 0..<size.height, using: &rng))
                    UIColor(white: CGFloat.random(in: 0.5...0.9, using: &rng), alpha: 0.5).setFill()
                    cg.fill(CGRect(origin: p, size: CGSize(width: 1.5, height: 1.5)))
                }
            }
        }
    }

    private let usRows = [
        ["Serving size", "2/3 cup (55g)", ""],
        ["Calories", "230", ""],
        ["Total Fat", "8g", "10%"],
        ["Saturated Fat", "1g", "5%"],
        ["Trans Fat", "0g", ""],
        ["Cholesterol", "0mg", "0%"],
        ["Sodium", "160mg", "7%"],
        ["Total Carbohydrate", "37g", "13%"],
        ["Dietary Fiber", "4g", "14%"],
        ["Total Sugars", "12g", ""],
        ["Protein", "3g", ""],
    ]

    private let chinaRows = [
        ["项目", "每100克", "NRV%"],
        ["能量", "1520千焦", "18%"],
        ["蛋白质", "6.5克", "11%"],
        ["脂肪", "20.1克", "34%"],
        ["碳水化合物", "55.0克", "18%"],
        ["钠", "400毫克", "20%"],
    ]

    func testUSNutritionFactsFromImage() async throws {
        let lines = try await TextRecognizer.lines(in: renderLabel(usRows, title: "Nutrition Facts"))
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.format, "美国 Nutrition Facts", "识别行：\(lines)")
        XCTAssertEqual(r.servingGrams, 55, "识别行：\(lines)")
        let k = 100.0 / 55
        XCTAssertEqual(r.per100.kcal, 230 * k, accuracy: 1, "识别行：\(lines)")
        XCTAssertEqual(r.per100.fat, 8 * k, accuracy: 0.1)
        XCTAssertEqual(r.per100.carbs, 37 * k, accuracy: 0.1)
        XCTAssertEqual(r.per100.protein, 3 * k, accuracy: 0.1)
        XCTAssertEqual(r.sodiumMg ?? -1, 160 * k, accuracy: 1)
    }

    func testChinaLabelFromImage() async throws {
        let lines = try await TextRecognizer.lines(in: renderLabel(chinaRows, title: "营养成分表"))
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.per100.kcal, 1520 / 4.184, accuracy: 1, "识别行：\(lines)")
        XCTAssertEqual(r.per100.protein, 6.5, accuracy: 0.01, "识别行：\(lines)")
        XCTAssertEqual(r.per100.fat, 20.1, accuracy: 0.01)
        XCTAssertEqual(r.per100.carbs, 55.0, accuracy: 0.01)
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.01)
    }

    /// 拍得歪一点、有噪点：中国标签仍应识别出主要数值
    func testChinaLabelTiltedNoisyPhoto() async throws {
        let img = renderLabel(chinaRows, title: "营养成分表", rotation: 3 * .pi / 180, noisy: true)
        let lines = try await TextRecognizer.lines(in: img)
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.per100.protein, 6.5, accuracy: 0.01, "识别行：\(lines)")
        XCTAssertEqual(r.per100.carbs, 55.0, accuracy: 0.01, "识别行：\(lines)")
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.01, "识别行：\(lines)")
    }

    func testUSLabelTiltedNoisyPhoto() async throws {
        let img = renderLabel(usRows, title: "Nutrition Facts", rotation: -3 * .pi / 180, noisy: true)
        let lines = try await TextRecognizer.lines(in: img)
        let r = NutritionLabelParser.parse(lines: lines)
        let k = 100.0 / 55
        XCTAssertEqual(r.per100.kcal, 230 * k, accuracy: 1, "识别行：\(lines)")
        XCTAssertEqual(r.per100.fat, 8 * k, accuracy: 0.1, "识别行：\(lines)")
        XCTAssertEqual(r.sodiumMg ?? -1, 160 * k, accuracy: 1, "识别行：\(lines)")
    }

    func testUSLabelTilted6Degrees() async throws {
        let img = renderLabel(usRows, title: "Nutrition Facts", rotation: -6 * .pi / 180)
        let lines = try await TextRecognizer.lines(in: img)
        let r = NutritionLabelParser.parse(lines: lines)
        let k = 100.0 / 55
        XCTAssertEqual(r.per100.fat, 8 * k, accuracy: 0.1, "识别行：\(lines)")
        XCTAssertEqual(r.per100.carbs, 37 * k, accuracy: 0.1, "识别行：\(lines)")
        XCTAssertEqual(r.sodiumMg ?? -1, 160 * k, accuracy: 1, "识别行：\(lines)")
    }

    func testChinaLabelTilted6Degrees() async throws {
        let img = renderLabel(chinaRows, title: "营养成分表", rotation: 6 * .pi / 180)
        let lines = try await TextRecognizer.lines(in: img)
        let r = NutritionLabelParser.parse(lines: lines)
        XCTAssertEqual(r.per100.fat, 20.1, accuracy: 0.01, "识别行：\(lines)")
        XCTAssertEqual(r.sodiumMg ?? -1, 400, accuracy: 0.01, "识别行：\(lines)")
    }

    /// 模拟贴在罐子/瓶子上的标签：横向按圆柱投影压缩两侧，行向两侧弯（bow 是边缘相对中间下沉的像素，按 1x 计）
    static func cylinderWarp(_ img: UIImage, bow: CGFloat, wrap: CGFloat = 1.1) -> UIImage {
        guard let cg = img.cgImage else { return img }
        let w = cg.width, h = cg.height
        let cs = CGColorSpaceCreateDeviceRGB()
        var src = [UInt8](repeating: 255, count: w * h * 4)
        var dst = [UInt8](repeating: 255, count: w * h * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        src.withUnsafeMutableBytes { buf in
            let c = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info)!
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let bowPx = bow * img.scale
        let half = CGFloat(w) / 2
        for x in 0..<w {
            // 输出列 x 在圆柱上的角度 → 原图列
            let u = (CGFloat(x) - half) / half            // -1…1（屏幕上的位置）
            let theta = asin(max(-1, min(1, u * sin(wrap))))   // wrap：可见范围的半角（弧度）
            let sx = Int(half + half * theta / wrap)
            guard sx >= 0, sx < w else { continue }
            let dy = Int(bowPx * u * u)
            for y in 0..<h {
                let sy = y - dy
                guard sy >= 0, sy < h else { continue }
                let si = (sy * w + sx) * 4, di = (y * w + x) * 4
                dst[di] = src[si]; dst[di + 1] = src[si + 1]; dst[di + 2] = src[si + 2]; dst[di + 3] = 255
            }
        }
        let out = dst.withUnsafeMutableBytes { buf in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info)!.makeImage()!
        }
        return UIImage(cgImage: out, scale: img.scale, orientation: .up)
    }

    func testCurvedDebugDump() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUMP_CURVED"] != nil)
        let img = Self.cylinderWarp(renderLabel(usRows, title: "Nutrition Facts"), bow: 35)
        let (blocks, aspect) = try await TextRecognizer.textBlocks(in: img)
        for b in blocks { print("BLK", b.text, String(format: "x=%.3f y=%.3f h=%.3f bl=(%.3f,%.3f) br=(%.3f,%.3f)", b.box.midX, b.box.midY, b.box.height, b.bottomLeft.x, b.bottomLeft.y, b.bottomRight.x, b.bottomRight.y)) }
        print("ASPECT", aspect, "CURV", TextRecognizer.estimateCurvature(blocks, aspect: aspect))
    }

    /// 曲面（罐子、瓶子）：行向两侧弯，左右两边被压窄
    func testCurvedLabels() async throws {
        var failures: [String] = []
        for bow in [20.0, 35.0, 50.0] {
            for isUS in [false, true] {
                let flat = renderLabel(isUS ? usRows : chinaRows, title: isUS ? "Nutrition Facts" : "营养成分表")
                let img = Self.cylinderWarp(flat, bow: CGFloat(bow))
                if ProcessInfo.processInfo.environment["DUMP_CURVED"] != nil,
                   let d = img.pngData() { try? d.write(to: URL(fileURLWithPath: "/tmp/curved-\(isUS ? "us" : "cn")-\(Int(bow)).png")) }
                let rec = try await TextRecognizer.recognize(in: img)
                let r = NutritionLabelParser.parse(lines: rec.lines, blocks: rec.blocks, rows: rec.rows)
                let k = isUS ? 100.0 / 55 : 1
                let expected: [(String, Double, Double)] = isUS
                    ? [("能量", r.per100.kcal, 230 * k), ("脂肪", r.per100.fat, 8 * k), ("碳水", r.per100.carbs, 37 * k), ("钠", r.sodiumMg ?? -1, 160 * k)]
                    : [("能量", r.per100.kcal, 1520 / 4.184), ("蛋白质", r.per100.protein, 6.5), ("脂肪", r.per100.fat, 20.1), ("钠", r.sodiumMg ?? -1, 400)]
                let wrong = expected.filter { abs($0.1 - $0.2) > max(1, $0.2 * 0.01) }
                if !wrong.isEmpty {
                    failures.append("弯曲 \(Int(bow))（\(isUS ? "美国" : "中国")）：" + wrong.map { "\($0.0) 读成 \($0.1)，应为 \($0.2)" }.joined(separator: "；")
                                    + "\n  行：\(rec.lines)\n  曲线行：\(rec.rows)")
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "曲面识别失败 \(failures.count)/6：\n" + failures.joined(separator: "\n"))
    }

    /// 鲁棒性：10 个种子，每个种子随机决定标签类型（美国 / 中国）、倾斜角（±6°）和噪点密度。
    /// 种子固定，结果可重复；哪个种子失败就在报告里写明，可以用同一种子原样复现。
    func testRobustnessAcrossSeeds() async throws {
        var failures: [String] = []
        for seed in UInt64(1)...10 {
            var rng = SeededRNG(seed: seed &* 7919)
            let isUS = Bool.random(using: &rng)
            let degrees = Double.random(in: -6...6, using: &rng)
            let dots = Int.random(in: 1000...8000, using: &rng)
            let img = renderLabel(isUS ? usRows : chinaRows, title: isUS ? "Nutrition Facts" : "营养成分表",
                                  rotation: CGFloat(degrees * .pi / 180), noisy: true, seed: seed, noiseDots: dots)
            let lines = try await TextRecognizer.lines(in: img)
            let r = NutritionLabelParser.parse(lines: lines)
            let k = isUS ? 100.0 / 55 : 1
            let expected: [(String, Double, Double)] = isUS
                ? [("脂肪", r.per100.fat, 8 * k), ("碳水", r.per100.carbs, 37 * k), ("钠", r.sodiumMg ?? -1, 160 * k)]
                : [("蛋白质", r.per100.protein, 6.5), ("脂肪", r.per100.fat, 20.1), ("钠", r.sodiumMg ?? -1, 400)]
            let wrong = expected.filter { abs($0.1 - $0.2) > max(0.1, $0.2 * 0.01) }
            if !wrong.isEmpty {
                failures.append("种子 \(seed)（\(isUS ? "美国" : "中国")，倾斜 \(String(format: "%.1f", degrees))°，噪点 \(dots)）："
                                + wrong.map { "\($0.0) 读成 \($0.1)，应为 \($0.2)" }.joined(separator: "；")
                                + "\n  识别行：\(lines)")
            }
        }
        XCTAssertTrue(failures.isEmpty, "鲁棒性测试失败 \(failures.count)/10：\n" + failures.joined(separator: "\n"))
    }
}

/// 条码查询联网测试：默认跳过（CI 不依赖外网）。本地运行：TEST_RUNNER_OFF_LIVE=1 xcodebuild test …
final class OpenFoodFactsLiveTests: XCTestCase {
    func testLookupRealBarcode() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OFF_LIVE"] == "1", "联网测试默认跳过")
        // Nutella 400 g（Open Food Facts 收录最完整的商品之一）
        let r = try await OpenFoodFacts.lookup("3017620422003")
        XCTAssertFalse(r.name.isEmpty)
        XCTAssertEqual(r.per100.kcal, 539, accuracy: 15)
        XCTAssertEqual(r.per100.fat, 30.9, accuracy: 2)
        // 不存在的条码
        do {
            _ = try await OpenFoodFacts.lookup("0000000000017")
            XCTFail("不存在的条码应报错")
        } catch { }
    }
}
