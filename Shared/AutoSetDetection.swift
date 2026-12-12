import Foundation

// MARK: - 手表自动记组（纯计算，不依赖 CoreMotion，iPhone 和手表共用，便于测试）
//
// 流程：
// 1. 手表在训练会话中以 50 Hz 采集设备运动：世界坐标系加速度（同 WristBarPath）+ 设备坐标系重力方向（手腕姿态）；
// 2. AutoSetEngine 每约 1.5 秒对最近 14 秒做一次 WristBarPath.analyze，取出「已稳定」的新动作（竖直上升 ≥ 10 cm）；
// 3. 每次动作提取特征：行程、向心时长、水平偏移、手腕姿态，用该动作的 AutoSetProfile 判断像不像这个动作
//    （还没学到时按动作类别的默认范围），走路、挂杠、装片、甩手这类动作大多在这一步被排除；
// 4. AutoSetSegmenter：连续 2~3 次相似的动作才算一组开始，之后约 7 秒没有新动作算一组结束；
// 5. 手表把检测到的次数与计划比较后自动记录（可撤销 / 调整），并用这组的动作更新 profile（越练越准）。

/// 动作的运动类别：决定默认接受范围，以及是否支持自动记组
enum AutoSetMotion: String, Codable, CaseIterable, Sendable {
    /// 推（卧推、推举…）
    case press
    /// 拉（划船、下拉…）
    case pull
    /// 下肢 / 全身（深蹲、硬拉、臀推、壶铃摇摆…：手随身体一起上下）
    case legs
    /// 手臂 / 孤立（弯举、臂屈伸、平举…）
    case arms
    /// 手腕基本不动（腿举、腿屈伸、提踵、引体向上、俯卧撑、核心…），不支持
    case unsupported

    var isSupported: Bool { self != .unsupported }

    /// 没有学到个人数据时的默认范围
    var defaultROM: ClosedRange<Double> {
        switch self {
        case .press: return 0.12...0.9
        case .pull: return 0.12...1.0
        case .legs: return 0.15...1.1
        case .arms: return 0.10...0.8
        case .unsupported: return 1...0
        }
    }

    /// 向心阶段时长默认范围（秒）
    var defaultDuration: ClosedRange<Double> {
        switch self {
        case .legs: return 0.3...5.0
        case .arms: return 0.25...3.5
        default: return 0.3...4.0
        }
    }

    /// 手腕基本不动、无法检测的动作关键词
    static let unsupportedKeywords = ["腿举", "腿屈伸", "腿弯举", "提踵", "髋外展", "髋内收", "器械臀推", "臀桥", "卷腹",
                                      "举腿", "平板", "死虫", "鸟狗", "驴踢腿", "蚌式", "后踢腿", "俄罗斯转体", "健腹轮",
                                      "农夫", "箭步走", "引体向上", "双杠臂屈伸", "俯卧撑", "反向划船", "跳绳", "战绳",
                                      "开合跳", "波比", "登山跑", "跳箱", "深蹲跳"]

    /// 按动作名 + 动作库信息分类。bodyPart / equipment 是 iPhone 动作库的原始值（手表上没有时传 nil，只看名字）
    static func classify(name: String, recordType: WatchRecordType, bodyPart: String? = nil,
                         equipment: String? = nil) -> AutoSetMotion {
        guard recordType == .weightReps || recordType == .reps else { return .unsupported }
        if unsupportedKeywords.contains(where: name.contains) { return .unsupported }
        if bodyPart == "core" { return .unsupported }
        // 腿部 / 臀部器械：手握扶手不动（哈克深蹲这类手随身体移动的除外）
        if bodyPart == "legs" || bodyPart == "glutes", equipment == "machine", !name.contains("蹲") { return .unsupported }
        if ["cardio", "sports", "flexibility", "daily"].contains(bodyPart ?? "") { return .unsupported }

        let arms = ["弯举", "臂屈伸", "下压", "平举", "飞鸟", "夹胸", "耸肩", "面拉", "腕"]
        let legs = ["蹲", "硬拉", "臀推", "弓步", "摇摆", "高翻", "抓举", "挺举", "早安", "挺身", "起立"]
        let pull = ["划船", "下拉", "引体"]
        let press = ["推", "卧推"]
        if arms.contains(where: name.contains) { return .arms }
        if legs.contains(where: name.contains) { return .legs }
        if pull.contains(where: name.contains) { return .pull }
        if press.contains(where: name.contains) { return .press }
        switch bodyPart {
        case "chest", "shoulders": return .press
        case "back": return .pull
        case "legs", "glutes", "fullBody": return .legs
        case "arms": return .arms
        default: return .press
        }
    }
}

/// 检测到的一次动作的特征
struct AutoSetRep: Codable, Hashable, Sendable {
    /// 向心结束的时间（秒，与采样时间同一时间轴）
    var t: Double
    /// 竖直行程（米）
    var rom: Double
    /// 向心阶段时长（秒）
    var duration: Double
    /// 水平最大偏移（米）
    var horizontal: Double
    /// 这次动作期间手腕的平均重力方向（设备坐标系，单位向量）
    var gx: Double
    var gy: Double
    var gz: Double

    init(t: Double, rom: Double, duration: Double, horizontal: Double = 0, gravity: (Double, Double, Double) = (0, 0, -1)) {
        self.t = t; self.rom = rom; self.duration = duration; self.horizontal = horizontal
        let n = max((gravity.0 * gravity.0 + gravity.1 * gravity.1 + gravity.2 * gravity.2).squareRoot(), 1e-9)
        gx = gravity.0 / n; gy = gravity.1 / n; gz = gravity.2 / n
    }

    /// 与另一个方向的夹角（度）
    func angle(to g: (Double, Double, Double)) -> Double {
        let n = max((g.0 * g.0 + g.1 * g.1 + g.2 * g.2).squareRoot(), 1e-9)
        let c = (gx * g.0 + gy * g.1 + gz * g.2) / n
        return acos(min(max(c, -1), 1)) * 180 / .pi
    }
}

// MARK: - 个人动作档案（简单统计，不是模型）

/// 某个动作的个人档案：行程、向心时长、手腕姿态的指数加权均值和方差。
/// 学到足够多次后，用「均值 ± 3σ（有下限）」代替类别默认范围，接受范围随之变窄。
struct AutoSetProfile: Codable, Hashable, Sendable {
    /// 至少学过这么多次动作后才用个人范围
    static let minLearnedReps = 6
    /// 加权平均的有效样本数上限（越小越快适应最近的变化）
    static let maxWeight = 30

    var count = 0
    var romMean = 0.0
    var romVar = 0.0
    var durationMean = 0.0
    var durationVar = 0.0
    /// 平均重力方向（未归一化）
    var gx = 0.0, gy = 0.0, gz = 0.0
    /// 与平均方向夹角的均方（度²）
    var angleVar = 0.0

    var isLearned: Bool { count >= Self.minLearnedReps }
    var romSD: Double { romVar.squareRoot() }
    var durationSD: Double { durationVar.squareRoot() }
    var angleSD: Double { angleVar.squareRoot() }
    var gravity: (Double, Double, Double) { (gx, gy, gz) }

    mutating func learn(_ reps: [AutoSetRep]) {
        for r in reps { learn(r) }
    }

    mutating func learn(_ r: AutoSetRep) {
        let n = min(count + 1, Self.maxWeight)
        let a = 1 / Double(n)
        func update(_ mean: inout Double, _ variance: inout Double, _ x: Double) {
            if count == 0 { mean = x; variance = 0; return }
            let d = x - mean
            mean += a * d
            variance = (1 - a) * (variance + a * d * d)
        }
        update(&romMean, &romVar, r.rom)
        update(&durationMean, &durationVar, r.duration)
        if count == 0 {
            gx = r.gx; gy = r.gy; gz = r.gz; angleVar = 0
        } else {
            let ang = r.angle(to: gravity)
            angleVar = (1 - a) * angleVar + a * ang * ang
            gx += a * (r.gx - gx); gy += a * (r.gy - gy); gz += a * (r.gz - gz)
        }
        count += 1
    }

    /// 当前的接受范围（说明 / 调试用）
    func romRange(_ motion: AutoSetMotion) -> ClosedRange<Double> {
        guard isLearned else { return motion.defaultROM }
        let tol = max(3 * romSD, 0.3 * romMean, 0.04)
        return max(0.1, romMean - tol)...(romMean + tol)
    }

    func durationRange(_ motion: AutoSetMotion) -> ClosedRange<Double> {
        guard isLearned else { return motion.defaultDuration }
        // 最后几次吃力时会明显变慢，上限放宽
        let lo = max(0.15, min(durationMean - 3 * durationSD, durationMean * 0.4))
        let hi = max(durationMean + 3 * durationSD, durationMean * 2.5)
        return lo...hi
    }

    /// 手腕姿态允许的最大偏差（度）
    var maxAngle: Double { max(25, min(3 * angleSD, 45)) }

    /// 这次动作像不像这个动作
    func accepts(_ r: AutoSetRep, motion: AutoSetMotion) -> Bool {
        guard motion.isSupported else { return false }
        guard romRange(motion).contains(r.rom), durationRange(motion).contains(r.duration) else { return false }
        // 水平移动远大于竖直行程：挂杠、走动、装卸杠铃片
        guard r.horizontal <= max(0.15, 1.5 * r.rom) else { return false }
        if isLearned, r.angle(to: gravity) > maxAngle { return false }
        return true
    }
}

// MARK: - 分组

/// 检测到的一组
struct AutoSetEvent: Hashable, Sendable {
    var reps: [AutoSetRep]
    var count: Int { reps.count }
    var start: Double { reps.first?.t ?? 0 }
    var end: Double { reps.last?.t ?? 0 }
}

/// 把一串动作切成组：连续 startReps 次相似的动作开始一组，setEndTimeout 秒没有新动作结束一组
struct AutoSetSegmenter: Sendable {
    /// 一组结束：最后一次动作后这么久没有新动作（秒）
    static let setEndTimeout = 7.0
    /// 组开始前，相邻两次动作的最大间隔（秒）
    static let startMaxGap = 6.0

    /// 开始一组需要的连续次数
    var startReps = 3
    /// 还没确认开始的连续动作
    private(set) var pending: [AutoSetRep] = []
    /// 进行中的一组（nil = 没有）
    private(set) var active: [AutoSetRep]?

    init(startReps: Int = 3) { self.startReps = max(1, startReps) }

    /// 实时显示的次数：进行中的组的次数（未开始时为 0）
    var liveCount: Int { active?.count ?? 0 }

    /// 与已有动作是否相似（行程、节奏一致）
    static func consistent(_ r: AutoSetRep, with reps: [AutoSetRep]) -> Bool {
        guard !reps.isEmpty else { return true }
        let rom = WristBarPath.median(reps.map(\.rom)), dur = WristBarPath.median(reps.map(\.duration))
        return r.rom >= 0.55 * rom && r.rom <= 1.7 * rom && r.duration >= 0.33 * dur && r.duration <= 3.5 * dur
    }

    /// 新动作（accepted = 档案认为像这个动作）。可能先结束上一组并返回它
    mutating func add(_ r: AutoSetRep, accepted: Bool) -> AutoSetEvent? {
        let ended = tick(now: r.t)
        if var set = active {
            // 组进行中：不像的动作（挂杠、甩手）忽略
            if accepted, Self.consistent(r, with: set) {
                set.append(r)
                active = set
            }
            return ended
        }
        guard accepted else {
            // 夹在中间的杂乱动作：重新计数
            pending.removeAll()
            return ended
        }
        if let last = pending.last, r.t - last.t > Self.startMaxGap || !Self.consistent(r, with: pending) {
            pending.removeAll()
        }
        pending.append(r)
        if pending.count >= startReps {
            active = pending
            pending.removeAll()
        }
        return ended
    }

    /// 时间推进：进行中的组超时则结束（待定的动作不在这里清除：动作的确认有延迟，等下一次动作到来时再按间隔判断）
    mutating func tick(now: Double) -> AutoSetEvent? {
        guard let set = active, let last = set.last, now - last.t >= Self.setEndTimeout else { return nil }
        active = nil
        return AutoSetEvent(reps: set)
    }

    /// 丢弃进行中的组和待定动作（手动完成一组、换动作时）
    mutating func reset() {
        pending.removeAll()
        active = nil
    }
}

// MARK: - 与计划比较

enum AutoSetComparison: Equatable, Sendable {
    case asPlanned
    case more(Int)
    case fewer(Int)

    init(detected: Int, planned: Int) {
        if planned <= 0 || detected == planned { self = .asPlanned }
        else if detected > planned { self = .more(detected - planned) }
        else { self = .fewer(planned - detected) }
    }

    /// 提示文字（与计划一致时为 nil）
    var note: String? {
        switch self {
        case .asPlanned: return nil
        case .more(let n): return "比计划多 \(n) 次"
        case .fewer(let n): return "比计划少 \(n) 次"
        }
    }
}

// MARK: - 实时引擎

/// 一个采样：世界坐标系加速度（m/s²，z 向上）+ 设备坐标系重力方向（g）
struct AutoSetSample: Sendable {
    var t: Double
    var x: Double, y: Double, z: Double
    var gx: Double, gy: Double, gz: Double
}

/// 滑动窗口实时检测：缓存最近的采样，定期分析，输出检测到的组
struct AutoSetEngine: Sendable {
    /// 分析窗口（秒）
    static let windowSeconds = 20.0
    /// 动作结束后至少再等这么久才采用（等后面的静止段，结果更稳定）
    static let settleSeconds = 1.5
    /// 采样时间间隔上限：超过说明中断过（暂停、传感器停止），清空缓存
    static let maxSampleGap = 1.0
    /// 动作偶尔要多等一两个窗口才被确认：超时判断再留这么多余量（秒）
    static let confirmMargin = 1.5
    /// 确认时刻最多落后于最新采样多久（秒）
    static let maxLag = 5.0
    /// 保留最近多久的动作（手动完成一组时用来学习）
    static let candidateMemory = 120.0

    var motion: AutoSetMotion
    var profile: AutoSetProfile
    var config = WristBarPath.Config(sampleRate: 50)
    private(set) var segmenter: AutoSetSegmenter
    private var samples: [AutoSetSample] = []
    /// 分析结果已经稳定到的时刻（最近的真正静止点）
    private var horizon = -Double.infinity
    /// 已经处理过的最后一次动作的结束时间
    private var lastRepEnd = -Double.infinity
    /// 最近检测到的全部动作（含被档案排除的）
    private(set) var candidates: [(rep: AutoSetRep, accepted: Bool)] = []

    init(motion: AutoSetMotion, profile: AutoSetProfile, plannedReps: Int = 0) {
        self.motion = motion
        self.profile = profile
        segmenter = AutoSetSegmenter(startReps: Self.startReps(profile: profile, plannedReps: plannedReps))
    }

    /// 开始一组需要的连续次数：学到个人档案后 2 次，否则 3 次；计划只有 1~2 次时按 2 次
    static func startReps(profile: AutoSetProfile, plannedReps: Int) -> Int {
        let base = profile.isLearned ? 2 : 3
        return plannedReps > 0 ? min(base, max(plannedReps, 2)) : base
    }

    mutating func setPlannedReps(_ n: Int) {
        segmenter.startReps = Self.startReps(profile: profile, plannedReps: n)
    }

    mutating func updateProfile(_ p: AutoSetProfile, plannedReps: Int) {
        profile = p
        setPlannedReps(plannedReps)
    }

    var liveCount: Int { segmenter.liveCount }

    mutating func append(_ batch: [AutoSetSample]) {
        for s in batch {
            if let last = samples.last {
                if s.t <= last.t { continue }
                if s.t - last.t > Self.maxSampleGap { samples.removeAll() }
            }
            samples.append(s)
        }
    }

    /// 丢弃进行中的组（手动完成、撤销、换动作时）
    mutating func resetSet() {
        segmenter.reset()
    }

    /// 分析最近的窗口，返回结束的组
    mutating func process() -> [AutoSetEvent] {
        guard let now = samples.last?.t else { return [] }
        let cut = now - Self.windowSeconds
        if let first = samples.first, first.t < cut {
            samples.removeFirst(samples.firstIndex { $0.t >= cut } ?? 0)
        }
        candidates.removeAll { $0.rep.t < now - Self.candidateMemory }
        var events: [AutoSetEvent] = []
        if let start = samples.first?.t, now - start >= 2 {
            let result = WristBarPath.analyze(samples.map { WristBarPath.Sample(t: $0.t, x: $0.x, y: $0.y, z: $0.z) },
                                              config: config)
            // 真正的静止点（零速修正后速度恒为 0 的连续段）。窗口两端是人为当作静止的，可能落在动作中间，
            // 只采用前后都有真正静止点的动作；没采用的等后面的窗口再看
            let p = result.path
            let anchors = p.indices.dropLast().filter { abs(p[$0].vz) < 1e-9 && abs(p[$0 + 1].vz) < 1e-9 }.map { p[$0].t }
            if let last = anchors.last { horizon = max(horizon, min(start + last, now - Self.settleSeconds) - Self.confirmMargin) }
            for rep in result.reps {
                guard anchors.contains(where: { $0 <= rep.concentricStart }),
                      anchors.contains(where: { $0 >= rep.concentricEnd }) else { continue }
                let end = start + rep.concentricEnd
                // 同一次动作在不同窗口里的结果略有不同：向心开始必须在上一次动作结束之后
                guard end <= now - Self.settleSeconds, start + rep.concentricStart > lastRepEnd - 0.1 else { continue }
                let g = meanGravity(from: start + rep.start, to: end)
                let r = AutoSetRep(t: end, rom: rep.rom, duration: rep.duration, horizontal: rep.horizontalMax, gravity: g)
                let ok = profile.accepts(r, motion: motion)
                candidates.append((r, ok))
                lastRepEnd = end
                if let e = segmenter.add(r, accepted: ok) { events.append(e) }
            }
        }
        // 动作要等后面出现静止点才确认，所以组的超时按「已确认到的时刻」计算；一直在动（走路）时最多滞后 maxLag 秒
        horizon = max(horizon, now - Self.maxLag)
        if let e = segmenter.tick(now: horizon) { events.append(e) }
        return events
    }

    private func meanGravity(from a: Double, to b: Double) -> (Double, Double, Double) {
        var sx = 0.0, sy = 0.0, sz = 0.0
        for s in samples where s.t >= a && s.t <= b { sx += s.gx; sy += s.gy; sz += s.gz }
        return (sx, sy, sz)
    }

    /// 用户手动完成了一组（自动没有检测到）：从最近的动作里找出与录入次数相符（±1）的一串连续动作，
    /// 不经档案过滤，返回给档案学习；找不到返回空
    func repsForManualSet(count: Int, now: Double? = nil) -> [AutoSetRep] {
        guard count >= 2 else { return [] }
        let all = candidates.map(\.rep)
        guard !all.isEmpty else { return [] }
        let end = now ?? samples.last?.t ?? all.last!.t
        // 从最后往前，按节奏间隔切出最后一串
        var run: [AutoSetRep] = []
        for r in all.reversed() where r.t <= end {
            if let first = run.first, first.t - r.t > AutoSetSegmenter.setEndTimeout { break }
            run.insert(r, at: 0)
        }
        guard abs(run.count - count) <= 1 else { return [] }
        let rom = WristBarPath.median(run.map(\.rom))
        // 去掉明显不一致的（挂杠等）
        return run.filter { $0.rom >= 0.5 * rom && $0.rom <= 2 * rom }
    }
}
