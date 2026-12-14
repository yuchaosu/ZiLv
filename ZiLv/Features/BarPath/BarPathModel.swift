import Foundation
import SwiftData

/// 轨迹中的一个点：视频时间（秒）、归一化坐标（相对正向显示的画面，左上角为原点，y 向下）、跟踪置信度 0–1
/// 编码为紧凑的 JSON 数组 `[t, x, y, c]`；来自姿态回退的点多一个元素 `[t, x, y, c, 1]`（旧数据兼容）
struct BarPathPoint: Codable, Hashable, Sendable {
    var t: Double
    var x: Double
    var y: Double
    var c: Double
    /// 位置来源：0 = 杠铃片跟踪，1 = 跟丢时用人体姿态估计（回退）
    var s: Int = 0

    var isPoseFallback: Bool { s == 1 }

    init(t: Double, x: Double, y: Double, c: Double = 1, s: Int = 0) {
        self.t = t; self.x = x; self.y = y; self.c = c; self.s = s
    }

    init(from decoder: Decoder) throws {
        var box = try decoder.unkeyedContainer()
        t = try box.decode(Double.self)
        x = try box.decode(Double.self)
        y = try box.decode(Double.self)
        c = try box.decode(Double.self)
        s = box.isAtEnd ? 0 : try box.decode(Int.self)
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.unkeyedContainer()
        // 保留 5 位小数（1080p 下约 0.01 像素），减小存储体积
        for v in [t, x, y, c] { try box.encode((v * 100_000).rounded() / 100_000) }
        if s != 0 { try box.encode(s) }
    }

    static func encode(_ points: [BarPathPoint]) -> Data {
        (try? JSONEncoder().encode(points)) ?? Data()
    }

    static func decode(_ data: Data) -> [BarPathPoint] {
        (try? JSONDecoder().decode([BarPathPoint].self, from: data)) ?? []
    }
}

/// 一次轨迹分析记录（杠铃 / 哑铃 / 壶铃）
@Model
final class BarPathSession {
    var date: Date
    var exerciseName: String
    var weightKg: Double
    /// 视频文件名，位于 Documents/BarPath/
    var videoFilename: String
    var fps: Double
    var videoWidth: Double
    var videoHeight: Double
    var plateDiameterCm: Double
    /// 每米对应的像素数（正向显示画面的像素）；0 表示未标定
    var pixelsPerMetre: Double
    /// `[BarPathPoint]` 的 JSON
    var pointsData: Data
    var repCount: Int
    /// 各次向心平均速度的均值（m/s，未标定为 0）
    var meanVelocity: Double
    /// 最快一次的向心平均速度（m/s，未标定为 0）
    var bestVelocity: Double
    /// 速度损失 %（最快一次 → 最后一次）
    var velocityLossPercent: Double
    var note: String
    /// 在训练模式中发起分析时，关联的训练（WorkoutSession.uid）
    var workoutSessionUID: String = ""
    /// 训练中从某个动作发起录制时，那个动作在训练里的名字（`SessionExercise.name`）；
    /// 分析页里改了动作名也仍挂在这个动作下。nil = 旧记录 / 不是从训练动作发起的，按 exerciseName 匹配
    var workoutExerciseName: String? = nil
    /// 数据来源：video = 视频分析，watch = Apple Watch 加速度计（腕部轨迹）
    var source: String = "video"
    /// 手表测量的 `WatchBarPathPayload` JSON（视频分析为空）
    var wristData: Data = Data()
    /// 手表传来的记录 uid，用于去重
    var sourceUID: String = ""
    /// 逐帧人体姿态 `[PoseFrame]` 的 JSON（约 15 Hz；空 = 还没识别，打开结果页时补做）
    var poseData: Data = Data()
    /// 手工调整（杠铃位置、重心）`BarPathAdjustments` 的 JSON；空 = 未调整
    var adjustmentsData: Data = Data()
    /// 分析时的体重（kg），用于人 + 杠铃系统重心；0 = 未记录，用个人资料里的体重
    var bodyWeightKg: Double = 0
    /// 器械 `BarPathImplement.rawValue`（旧记录都是杠铃）
    var implement: String = "barbell"
    /// 拍摄角度 `BarPathViewAngle.rawValue`：side = 侧面（轨迹），front = 正面（左右平衡）
    var viewAngle: String = "side"
    /// 录像时手机的平均横滚（度，顺时针为正），用于修正倾斜；只有在 App 内录像时有
    var deviceRollDeg: Double = 0
    var hasDeviceRoll: Bool = false

    init(date: Date = .now, exerciseName: String, weightKg: Double, videoFilename: String,
         fps: Double, videoWidth: Double, videoHeight: Double, plateDiameterCm: Double,
         pixelsPerMetre: Double, points: [BarPathPoint], note: String = "") {
        self.date = date
        self.exerciseName = exerciseName
        self.weightKg = weightKg
        self.videoFilename = videoFilename
        self.fps = fps
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.plateDiameterCm = plateDiameterCm
        self.pixelsPerMetre = pixelsPerMetre
        self.pointsData = BarPathPoint.encode(points)
        self.note = note
        self.repCount = 0
        self.meanVelocity = 0
        self.bestVelocity = 0
        self.velocityLossPercent = 0
        updateSummary()
    }

    /// 手表加速度计测量的腕部轨迹
    convenience init(wrist p: WatchBarPathPayload) {
        self.init(date: p.date, exerciseName: p.exerciseName, weightKg: p.weightKg, videoFilename: "",
                  fps: p.sampleRate, videoWidth: 0, videoHeight: 0, plateDiameterCm: 0, pixelsPerMetre: 0, points: [])
        source = "watch"
        sourceUID = p.uid
        workoutSessionUID = p.workoutSessionUID
        wristData = WatchCoding.encode(p) ?? Data()
        updateSummary()
    }

    var isWrist: Bool { source == "watch" }
    /// 关联到训练里的哪个动作（没有单独记录时就是分析的动作名）
    var linkedExerciseName: String { workoutExerciseName ?? exerciseName }

    /// 是否属于某次训练的某个动作
    func belongs(toSession uid: String, exercise name: String) -> Bool {
        !uid.isEmpty && workoutSessionUID == uid && linkedExerciseName == name
    }
    var implementKind: BarPathImplement { BarPathImplement(stored: implement) }
    var angle: BarPathViewAngle { BarPathViewAngle(stored: viewAngle) }
    var wristPayload: WatchBarPathPayload? { isWrist ? WatchCoding.decode(WatchBarPathPayload.self, from: wristData) : nil }

    /// 原始跟踪轨迹（未调整）
    var rawPoints: [BarPathPoint] { BarPathPoint.decode(pointsData) }
    /// 应用手工调整后的轨迹
    var points: [BarPathPoint] { adjustments.apply(to: rawPoints) }
    var adjustments: BarPathAdjustments { BarPathAdjustments.decode(adjustmentsData) }
    var poses: [PoseFrame] { PoseFrame.decode(poseData) }
    /// 手表数据本身就是米，视为已标定
    var isCalibrated: Bool { pixelsPerMetre > 0 || isWrist }
    var videoURL: URL { BarPathStorage.url(for: videoFilename) }

    var analysis: BarPathMetrics.Result {
        BarPathMetrics.analyze(points: points, videoSize: CGSize(width: videoWidth, height: videoHeight),
                               pixelsPerMetre: pixelsPerMetre)
    }

    /// 根据轨迹重新计算摘要字段
    func updateSummary() {
        if isWrist {
            let r = wristPayload?.result ?? .empty
            repCount = r.reps.count
            meanVelocity = r.meanVelocity ?? 0
            bestVelocity = r.bestVelocity ?? 0
            velocityLossPercent = r.velocityLoss ?? 0
            return
        }
        let r = analysis
        repCount = r.reps.count
        meanVelocity = isCalibrated ? r.meanVelocity ?? 0 : 0
        bestVelocity = isCalibrated ? r.bestMeanVelocity ?? 0 : 0
        velocityLossPercent = r.velocityLossFromBest ?? 0
    }
}

/// 常见动作（三种器械合并，训练模式里判断能否分析轨迹）
enum BarPathLift {
    static let all = BarPathImplement.allCases.flatMap(\.lifts).filter { $0 != "其他" }

    /// 训练中的这个动作能不能录轨迹；能的话按哪种器械跟踪。nil = 不能
    /// - 只看「重量 × 次数」的动作（自重、计时、有氧没有可跟踪的器械）
    /// - 器械是杠铃 / 史密斯 → 杠铃，哑铃 → 哑铃，壶铃 → 壶铃
    /// - 器械不明（自建动作没填等）时，名字是常见动作（深蹲、卧推、哑铃推举…）也算
    static func implement(exerciseName: String, equipment: Equipment?, recordType: RecordType) -> BarPathImplement? {
        guard recordType == .weightReps else { return nil }
        switch equipment {
        case .barbell, .smith: return .barbell
        case .dumbbell: return .dumbbell
        case .kettlebell: return .kettlebell
        default: break
        }
        let base = ExerciseLibrary.canonicalName(exerciseName)
        return BarPathImplement.allCases.first { i in
            [exerciseName, base].contains { $0 != "其他" && i.lifts.contains($0) }
        }
    }

    /// 训练里的动作：自建动作（或改过的内置动作）用自己的器械，否则用动作库的
    static func implement(for exercise: SessionExercise, customs: [CustomExercise]) -> BarPathImplement? {
        let equipment = customs.first { $0.name == exercise.baseName || $0.name == exercise.name }
            .flatMap { Equipment(rawValue: $0.equipmentRaw) } ?? ExerciseLibrary.named(exercise.name)?.equipment
        return implement(exerciseName: exercise.name, equipment: equipment, recordType: exercise.recordType)
    }
}

/// 视频文件存放在 Documents/BarPath/，随 App 数据一起保留
enum BarPathStorage {
    static var directory: URL {
        let dir = URL.documentsDirectory.appending(path: "BarPath", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for filename: String) -> URL {
        directory.appending(path: filename, directoryHint: .notDirectory)
    }

    /// 把视频复制到 App 目录，返回新文件名
    static func importVideo(from source: URL) throws -> String {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        try FileManager.default.copyItem(at: source, to: url(for: name))
        return name
    }

    /// 文件大小（字节），不存在时为 0
    static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func delete(_ filename: String) {
        guard !filename.isEmpty else { return }
        try? FileManager.default.removeItem(at: url(for: filename))
    }

    /// 删除没有被任何记录引用的视频（例如分析到一半退出时留下的文件）
    static func removeOrphans(keeping used: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where !used.contains(name) { delete(name) }
    }
}
