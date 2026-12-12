import Foundation

/// 杠铃轨迹录像的格式选择（纯逻辑，便于单元测试；模拟器没有摄像头）
///
/// 目标是 1080p · 60 帧：帧率越高，速度（位移 / 时间）的时间分辨率越好。
enum BarPathCameraFormat {
    static let targetLongSide = 1920
    static let targetShortSide = 1080
    static let targetFps = 60
    static let fallbackFps = 30

    /// 一个摄像头格式的摘要：分辨率（AVFoundation 给出的是横向尺寸，这里不区分方向）和最高帧率
    struct Candidate: Equatable {
        var width: Int
        var height: Int
        var maxFps: Double
    }

    /// 选中的格式：`index` 是在候选列表（即 `device.formats`）里的位置
    struct Choice: Equatable {
        var index: Int
        var width: Int
        var height: Int
        var fps: Int

        var longSide: Int { max(width, height) }
        var shortSide: Int { min(width, height) }
        var is1080p: Bool { longSide == BarPathCameraFormat.targetLongSide && shortSide == BarPathCameraFormat.targetShortSide }
        /// 是否达到 1080p · 60 帧的目标
        var meetsTarget: Bool { is1080p && fps >= BarPathCameraFormat.targetFps }

        /// 徽标文字，例如「1080p · 60 帧」
        var badge: String { "\(shortSide)p · \(fps) 帧" }

        /// 没达到目标时给用户的提示；达到目标返回 nil
        var warning: String? {
            if meetsTarget { return nil }
            if fps < BarPathCameraFormat.targetFps {
                return "这台设备只支持 \(fps) 帧，速度测量精度会稍低"
            }
            return "这台设备不支持 1080p，已改用 \(shortSide)p"
        }
    }

    /// 浮点帧率的容差（设备报告的最高帧率可能是 59.94 之类）
    private static let fpsTolerance = 0.5

    /// 从候选格式里选出录像格式：
    /// 1. 1080p 且支持 60 帧 → 60 帧；有多个时选最高帧率最低的那个
    ///    （能跑 120/240 帧的格式往往是像素合并（binned）的，画质较差）
    /// 2. 1080p 但不支持 60 帧 → 30 帧（不足 30 帧则用它的最高帧率）
    /// 3. 没有 1080p → 选最接近 1080p 的格式（不超过 1080p 的最大者，否则超过 1080p 的最小者），
    ///    支持 60 帧就用 60 帧，否则用 30 帧
    /// 候选列表为空或都不可用时返回 nil。
    static func select(from candidates: [Candidate]) -> Choice? {
        let usable = candidates.enumerated().filter { $0.element.maxFps >= 1 && $0.element.width > 0 && $0.element.height > 0 }
        guard !usable.isEmpty else { return nil }

        func is1080p(_ c: Candidate) -> Bool {
            max(c.width, c.height) == targetLongSide && min(c.width, c.height) == targetShortSide
        }
        func supports(_ c: Candidate, _ fps: Int) -> Bool { c.maxFps + fpsTolerance >= Double(fps) }
        func choice(_ item: (offset: Int, element: Candidate), fps: Int) -> Choice {
            Choice(index: item.offset, width: item.element.width, height: item.element.height, fps: fps)
        }
        /// 不超过目标帧率时用它能达到的最高整数帧率
        func cappedFps(_ c: Candidate, _ cap: Int) -> Int { min(cap, max(1, Int((c.maxFps + fpsTolerance).rounded(.down)))) }

        let full = usable.filter { is1080p($0.element) }

        // 1. 1080p · 60 帧（min(by:) 在并列时保留第一个）
        if let best = full.filter({ supports($0.element, targetFps) }).min(by: { $0.element.maxFps < $1.element.maxFps }) {
            return choice(best, fps: targetFps)
        }

        // 2. 1080p · 30 帧
        if let best = full.max(by: { cappedFps($0.element, fallbackFps) < cappedFps($1.element, fallbackFps) }) {
            return choice(best, fps: cappedFps(best.element, fallbackFps))
        }

        // 3. 最接近 1080p 的其它格式
        let targetArea = targetLongSide * targetShortSide
        func area(_ c: Candidate) -> Int { c.width * c.height }
        let smaller = usable.filter { area($0.element) <= targetArea }
        let picked: (offset: Int, element: Candidate)?
        if !smaller.isEmpty {
            // 面积最大者；同面积时优先能跑 60 帧的
            picked = smaller.max { a, b in
                area(a.element) != area(b.element) ? area(a.element) < area(b.element)
                    : cappedFps(a.element, targetFps) < cappedFps(b.element, targetFps)
            }
        } else {
            picked = usable.min { a, b in
                area(a.element) != area(b.element) ? area(a.element) < area(b.element)
                    : cappedFps(a.element, targetFps) > cappedFps(b.element, targetFps)
            }
        }
        guard let picked else { return nil }
        let fps = supports(picked.element, targetFps) ? targetFps : cappedFps(picked.element, fallbackFps)
        return choice(picked, fps: fps)
    }
}
