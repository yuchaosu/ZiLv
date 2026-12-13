import Foundation
import CoreGraphics

// MARK: - 器械、拍摄角度、尺寸标定、水平仪：纯逻辑（便于单元测试）

/// 跟踪的器械。跟踪器只跟一个框，框放在杠铃片 / 哑铃头 / 壶铃球体上都能用
enum BarPathImplement: String, CaseIterable, Identifiable, Sendable {
    case barbell, dumbbell, kettlebell
    var id: String { rawValue }

    init(stored: String) { self = BarPathImplement(rawValue: stored) ?? .barbell }

    var title: String {
        switch self {
        case .barbell: "杠铃"
        case .dumbbell: "哑铃"
        case .kettlebell: "壶铃"
        }
    }

    /// 标记、标定用的部位
    var markTarget: String {
        switch self {
        case .barbell: "杠铃片"
        case .dumbbell: "哑铃头"
        case .kettlebell: "壶铃球体"
        }
    }

    /// 标定尺寸的默认直径（cm）。
    /// 杠铃：标准大片 45 cm。哑铃：常见圆头哑铃 10–30 kg 的哑铃头约 15–24 cm，取 20 cm。
    /// 壶铃：竞技壶铃各重量统一约 21 cm（普通铸铁壶铃随重量变化，16 kg 约 19–21 cm）。都请按实物量一下
    var defaultDiameterCm: Double {
        switch self {
        case .barbell: 45
        case .dumbbell: 20
        case .kettlebell: 21
        }
    }

    /// 由动作名推断器械（训练模式中发起分析时预填）
    static func guess(from exerciseName: String) -> BarPathImplement {
        if exerciseName.contains("哑铃") || exerciseName.contains("高脚杯") { return .dumbbell }
        if exerciseName.contains("壶铃") { return .kettlebell }
        return .barbell
    }

    /// 常见动作
    var lifts: [String] {
        switch self {
        case .barbell: ["深蹲", "卧推", "硬拉", "推举", "杠铃划船", "罗马尼亚硬拉", "其他"]
        case .dumbbell: ["哑铃深蹲", "高脚杯深蹲", "哑铃卧推", "哑铃推举", "哑铃罗马尼亚硬拉", "哑铃划船", "哑铃弯举", "其他"]
        case .kettlebell: ["壶铃硬拉", "壶铃摆动", "壶铃深蹲", "壶铃推举", "其他"]
        }
    }

    /// 杠铃 / 器械「应在脚掌中部上方」的规则是否适用：
    /// 杠铃深蹲、硬拉适用；哑铃垂在身体两侧的深蹲、哑铃 / 壶铃硬拉在两脚之间，也适用；
    /// 高脚杯、壶铃深蹲把器械抱在胸前，本来就在脚掌前方，只看重心
    func midfootApplies(exerciseName: String) -> Bool {
        switch LiftPathReport.kind(of: exerciseName) {
        case .freePath: false
        case .hinge: true
        case .squat: self == .barbell || (self == .dumbbell && !exerciseName.contains("高脚杯"))
        }
    }

    /// 合成重心时器械的质量：哑铃双手各一只（单臂、高脚杯只有一只）
    func loadKg(weightKg: Double, exerciseName: String) -> Double {
        guard self == .dumbbell else { return weightKg }
        return exerciseName.contains("单臂") || exerciseName.contains("高脚杯") ? weightKg : 2 * weightKg
    }
}

/// 拍摄角度：侧面看前后（轨迹、脚掌中部、前倾），正面看左右平衡
enum BarPathViewAngle: String, CaseIterable, Identifiable, Sendable {
    case side, front
    var id: String { rawValue }

    init(stored: String) { self = BarPathViewAngle(rawValue: stored) ?? .side }

    var title: String { self == .side ? "侧面" : "正面" }

    /// 录像界面的提示
    var recordingHint: String {
        self == .side ? "手机与杠铃同高、侧对" : "保持手机水平、正对身体"
    }
}

/// 尺寸标定方式
enum BarPathScaleMode: String, CaseIterable, Identifiable, Sendable {
    /// 按跟踪对象（杠铃片 / 哑铃头 / 壶铃）的直径：与跟踪对象在同一平面，最准
    case size
    /// 按身高：由人体姿态估计身体在画面里的长度，适合正面拍摄或不知道器械尺寸时
    case height
    case none
    var id: String { rawValue }

    var title: String {
        switch self {
        case .size: "按器械直径"
        case .height: "按身高"
        case .none: "不标定"
        }
    }
}

enum BarPathScale {
    /// 按直径标定：圆圈半径（相对画面宽度）× 画面宽 × 2 = 直径像素
    static func pixelsPerMetre(radius: Double, videoWidth: Double, diameterCm: Double) -> Double {
        guard radius > 0, videoWidth > 0, diameterCm > 0 else { return 0 }
        return 2 * radius * videoWidth / (diameterCm / 100)
    }

    /// 肩 → 髋 → 膝 → 踝三段长度之和约为身高的 77.9%
    /// （Drillis & Contini 1966：肩高 0.818 H、踝高 0.039 H）。经验值，误差约 ±5–10%
    static let shoulderToAnkleRatio = 0.779
    /// 取各帧三段长度的这个分位数：直立时最长；更高的分位数容易受个别错误识别影响
    static let heightPercentile = 0.9

    /// 一帧的「肩 → 髋 → 膝 → 踝」长度（像素）：两侧都识别到时取平均，缺一侧用另一侧
    static func bodyLengthPixels(_ f: PoseFrame, videoSize: CGSize) -> Double? {
        func d(_ a: CGPoint, _ b: CGPoint) -> Double {
            hypot(Double(a.x - b.x) * videoSize.width, Double(a.y - b.y) * videoSize.height)
        }
        let sides: [[PoseJoint]] = [[.leftShoulder, .leftHip, .leftKnee, .leftAnkle],
                                    [.rightShoulder, .rightHip, .rightKnee, .rightAnkle]]
        let lengths = sides.compactMap { js -> Double? in
            let ps = js.compactMap { f.point($0) }
            guard ps.count == 4 else { return nil }
            return d(ps[0], ps[1]) + d(ps[1], ps[2]) + d(ps[2], ps[3])
        }
        guard !lengths.isEmpty else { return nil }
        return lengths.reduce(0, +) / Double(lengths.count)
    }

    /// 按身高标定：各帧取「肩 → 踝」长度的高分位数（站直时最长，下蹲时大腿透视缩短不影响），除以身高 × 0.779。
    /// 至少要有 3 帧完整识别到一侧的肩、髋、膝、踝
    static func pixelsPerMetre(poses: [PoseFrame], heightCm: Double, videoSize: CGSize) -> Double {
        guard heightCm > 0 else { return 0 }
        let lengths = poses.compactMap { bodyLengthPixels($0, videoSize: videoSize) }.sorted()
        guard lengths.count >= 3 else { return 0 }
        let i = min(lengths.count - 1, Int(Double(lengths.count - 1) * heightPercentile))
        return lengths[i] / (heightCm / 100 * shoulderToAnkleRatio)
    }
}

// MARK: - 水平仪

/// 由 CoreMotion 的重力向量（设备坐标，单位 g）算手机姿态。与横拍 / 竖拍无关
enum BarPathLevel {
    /// 视为水平的容差（度）
    static let tolerance = 2.0

    /// 重力在屏幕平面内的方向角（度）：竖持手机直立为 0，顺时针转动为正（面对屏幕看）
    static func screenAngle(gravity g: (x: Double, y: Double, z: Double)) -> Double {
        atan2(g.x, -g.y) * 180 / .pi
    }

    /// 横滚（度）：相对最近的竖拍 / 横拍方向，手机绕镜头轴顺时针转为正。
    /// 录像按最近的方向写入视频，所以画面里水平线会逆时针倾斜同样的角度
    static func roll(gravity g: (x: Double, y: Double, z: Double)) -> Double {
        let a = screenAngle(gravity: g)
        return a - 90 * (a / 90).rounded()
    }

    /// 俯仰（度）：手机竖直时为 0，镜头朝下（屏幕朝上倾）为正
    static func pitch(gravity g: (x: Double, y: Double, z: Double)) -> Double {
        atan2(-g.z, hypot(g.x, g.y)) * 180 / .pi
    }

    static func isLevel(roll: Double, pitch: Double) -> Bool {
        abs(roll) <= tolerance && abs(pitch) <= tolerance
    }

    /// 修正手机横滚：把画面中的点（归一化显示坐标，y 向下）绕画面中心顺时针转 roll 度（在像素空间里转，结果再归一化）
    static func correct(_ p: CGPoint, roll: Double, size: CGSize) -> CGPoint {
        guard roll != 0, size.width > 0, size.height > 0 else { return p }
        let a = roll * .pi / 180
        let x = (Double(p.x) - 0.5) * size.width, y = (Double(p.y) - 0.5) * size.height
        let xr = x * cos(a) - y * sin(a), yr = x * sin(a) + y * cos(a)
        return CGPoint(x: xr / size.width + 0.5, y: yr / size.height + 0.5)
    }

    static func correct(_ f: PoseFrame, roll: Double, size: CGSize) -> PoseFrame {
        guard roll != 0 else { return f }
        var out = f
        for (j, p) in f.joints {
            let c = correct(p.point, roll: roll, size: size)
            out.joints[j] = PoseJointPoint(x: Double(c.x), y: Double(c.y), c: p.c)
        }
        return out
    }
}
