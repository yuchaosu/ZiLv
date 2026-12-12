import CoreGraphics
import Vision

/// 杠铃片候选：从侧面看是圆，略斜时是竖直方向更长的椭圆
struct PlateCandidate: Hashable, Sendable {
    /// 中心（像素，左上为原点，y 向下）
    var center: CGPoint
    /// 水平 / 竖直半轴（像素）。杠铃片绕竖直轴转动时竖直半轴不变，就是真实半径
    var rx: Double
    var ry: Double
    /// 轮廓点到拟合椭圆的平均相对误差（0 = 完美）
    var residual: Double
    /// 轮廓覆盖的角度比例（0–1）
    var coverage: Double
    var score: Double
}

/// 第一帧自动找杠铃片：轮廓检测（Vision）+ 椭圆评分（纯计算）。完全在本机运行
enum PlateDetector {
    // 以下都是经验阈值，需要用真实视频校准
    /// 竖直半径占画面短边的范围
    static let minRadiusFraction = 0.025
    static let maxRadiusFraction = 0.45
    /// 水平 / 竖直半轴之比：侧面拍为 1，斜着拍变小；明显更宽的不是杠铃片
    static let minAspect = 0.45
    static let maxAspect = 1.2
    /// 平均相对误差上限
    static let maxResidual = 0.12
    /// 至少覆盖的角度比例（被手、身体挡住一部分也能识别）
    static let minCoverage = 0.6
    static let angleBins = 24

    // MARK: 纯计算

    /// 评价一个闭合轮廓像不像杠铃片。用外接框作为轴对齐椭圆，计算轮廓点到椭圆的相对误差和角度覆盖。
    /// - Parameter points: 轮廓点（像素，y 向下）
    static func evaluate(_ points: [CGPoint], imageSize: CGSize) -> PlateCandidate? {
        guard points.count >= 16 else { return nil }
        let xs = points.map { Double($0.x) }, ys = points.map { Double($0.y) }
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let rx = (maxX - minX) / 2, ry = (maxY - minY) / 2
        let short = Double(min(imageSize.width, imageSize.height))
        guard ry >= minRadiusFraction * short, ry <= maxRadiusFraction * short, ry > 0, rx > 0 else { return nil }
        let aspect = rx / ry
        guard aspect >= minAspect, aspect <= maxAspect else { return nil }
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        var err = 0.0
        var bins = Set<Int>()
        for (x, y) in zip(xs, ys) {
            let u = (x - cx) / rx, v = (y - cy) / ry
            err += abs((u * u + v * v).squareRoot() - 1)
            let a = atan2(v, u) + .pi
            bins.insert(min(angleBins - 1, Int(a / (2 * .pi) * Double(angleBins))))
        }
        let residual = err / Double(points.count)
        let coverage = Double(bins.count) / Double(angleBins)
        guard residual <= maxResidual, coverage >= minCoverage else { return nil }
        // 越圆、越完整、越大越好（「最显眼的大圆」）
        let quality = coverage * (1 - residual / maxResidual) * (0.5 + 0.5 * min(aspect, 1))
        let score = quality * (ry / short).squareRoot()
        return PlateCandidate(center: CGPoint(x: cx, y: cy), rx: rx, ry: ry, residual: residual,
                              coverage: coverage, score: score)
    }

    /// 选出最可能的杠铃片。hint 为人体姿态估计的杠铃位置（像素），离它近的候选加分
    static func pick(_ candidates: [PlateCandidate], hint: CGPoint?) -> PlateCandidate? {
        candidates.max { rank($0, hint) < rank($1, hint) }
    }

    static func rank(_ c: PlateCandidate, _ hint: CGPoint?) -> Double {
        guard let hint else { return c.score }
        let d = hypot(Double(c.center.x - hint.x), Double(c.center.y - hint.y))
        // 杠铃片中心通常离肩 / 手不超过一个半径左右（侧视时杠铃端与身体重叠）
        return c.score * (1 + 1.5 * exp(-pow(d / (2.5 * c.ry), 2)))
    }

    // MARK: Vision

    /// 在第一帧里找杠铃片。
    /// - Parameter hint: 姿态估计的杠铃位置（归一化显示坐标），可为 nil
    /// - Returns: 归一化显示坐标的中心和竖直半径（相对画面宽度，与标记圆圈一致）
    static func detect(in image: CGImage, hint: CGPoint?) -> (center: CGPoint, radius: Double)? {
        let size = CGSize(width: image.width, height: image.height)
        var candidates: [PlateCandidate] = []
        // 深色片配浅色背景、浅色片配深色背景都试一次
        for darkOnLight in [true, false] {
            let request = VNDetectContoursRequest()
            request.contrastAdjustment = 2
            request.detectsDarkOnLight = darkOnLight
            request.maximumImageDimension = 512
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
                  let obs = request.results?.first else { continue }
            for i in 0..<min(obs.contourCount, 3000) {
                guard let contour = try? obs.contour(at: i), contour.pointCount >= 16 else { continue }
                let pts = contour.normalizedPoints.map {
                    CGPoint(x: Double($0.x) * size.width, y: (1 - Double($0.y)) * size.height)
                }
                if let c = evaluate(pts, imageSize: size) { candidates.append(c) }
            }
        }
        let hintPx = hint.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        guard let best = pick(candidates, hint: hintPx) else { return nil }
        return (CGPoint(x: best.center.x / size.width, y: best.center.y / size.height), best.ry / size.width)
    }
}
