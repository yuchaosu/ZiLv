import Foundation
import HealthKit

// iPhone 与 Apple Watch 之间通过 WatchConnectivity 传递的数据。
// 本文件同时编译进 iOS App 和手表 App，只包含普通 Codable 结构体（不共享 SwiftData 模型）。

/// 组的类型（原始值与 iOS 端 SetKind 一致）
enum WatchSetKind: String, Codable, CaseIterable, Sendable {
    case warmup, working, drop, failure

    var title: String {
        switch self {
        case .warmup: return "热身"
        case .working: return "正式"
        case .drop: return "递减"
        case .failure: return "力竭"
        }
    }

    var next: WatchSetKind {
        let all = WatchSetKind.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// 每组记录什么（原始值与 iOS 端 RecordType 一致）
enum WatchRecordType: String, Codable, Sendable {
    case weightReps, reps, time, distanceTime
}

/// 一组的数据
struct WatchSetDTO: Codable, Hashable, Identifiable, Sendable, HintedSet {
    var id = UUID()
    var kind: WatchSetKind = .working
    var weight: Double = 0
    var reps: Int = 0
    var seconds: Double = 0
    var distanceKm: Double = 0
    var done = false
    var rir: Int? = nil
    /// 单侧动作的右侧（左侧为 weight / reps / seconds）；旧版本没有这些键，解码为 nil = 双侧组
    var rightWeight: Double? = nil
    var rightReps: Int? = nil
    var rightSeconds: Double? = nil
    /// 输入的原值（数值 + 单位）；weight / rightWeight 仍是精确换算的公斤。旧版本没有这些键 = nil，按公斤换算显示
    var weightEntry: WeightAmount? = nil
    var rightWeightEntry: WeightAmount? = nil
    /// 逐边：左侧已做完、右侧还没（旧版本没有 = nil）
    var leftDone: Bool? = nil
    /// 灰色参考值与用户填过的字段（见 Shared/SetHint.swift；旧版本没有 = nil）
    var hint: SetHint? = nil
    var filled: SetFields? = nil

    /// 容量（重量 × 次数），热身组和未完成的组不计；单侧组两侧相加（双手各一个见 WatchFinishedExercise.volume）
    var volume: Double { sidedVolume }

    /// 简短描述，如 "60kg×8"；单侧 "20kg×左8/右7"；双手各一个 "每手12.5kg×10"。unit 为这个动作的重量单位
    func summary(_ type: WatchRecordType, unit: WeightUnit, mode: SideMode = .bilateral) -> String {
        if let s = sidedSummary(weightReps: type == .weightReps, timed: type == .time, mode: mode,
                                weightText: { weightText($0, in: unit, space: false) },
                                durationText: { ($0 >= 120 ? DurationUnit.minute : .second).text($0) }) { return s }
        switch type {
        case .weightReps: return "\(weightText(in: unit, space: false))×\(reps)"
        case .reps: return "\(reps)次"
        case .time: return (seconds >= 120 ? DurationUnit.minute : .second).text(seconds)
        case .distanceTime:
            let min = "\(Int((seconds / 60).rounded()))分"
            return distanceKm > 0 ? "\(distanceKm.watchClean)km/" + min : min
        }
    }

    /// 按指定单位的简短描述
    func summary(_ type: WatchRecordType, unit: WeightUnit, duration: DurationUnit, distance: DistanceUnit,
                 mode: SideMode = .bilateral) -> String {
        switch type {
        case .time:
            if isUnilateral { return "左\(duration.text(seconds)) 右\(duration.text(seconds(.right)))" }
            return duration.text(seconds)
        case .distanceTime:
            let t = duration.text(seconds)
            return distanceKm > 0 ? distance.text(distanceKm) + "/" + t : t
        default: return summary(type, unit: unit, mode: mode)
        }
    }
}

/// 计划中的一个动作（已换算成手表可直接使用的数字）
struct WatchPlanExercise: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var recordType: WatchRecordType
    /// 计划组数；0 表示有氧/拉伸这类按时长进行的动作（手表上作为一组）
    var sets: Int
    /// 每组次数（从 "8-10 次" 这类文字取下限）
    var reps: Int
    /// 计时类动作每组秒数；有氧动作为计划总时长（秒）
    var seconds: Int
    var restSeconds: Int
    var met: Double
    var isStrength: Bool
    /// 计时 / 距离的显示单位（iPhone 上为这个动作选的；旧数据为空 = 按默认）
    var durationUnit: DurationUnit? = nil
    var distanceUnit: DistanceUnit? = nil
    /// 旧版本的加减步长（哑铃/壶铃 1，其余 2.5）；新版本用 stepGroup + stepCustom
    var weightStep: Double = 2.5
    /// 器械分组（WeightEquipmentGroup 原始值；"other" = 不分组），决定动态步长
    var stepGroup: String? = nil
    /// iPhone 设置里这类器械的固定步长（按这个动作的单位）；nil = 自动
    var stepCustom: Double? = nil
    /// 这个动作的重量单位（iPhone 按动作 → 器械 → 训练单位解析；旧版本没有 = 训练单位）
    var weightUnit: WeightUnit? = nil
    /// 训练方式（旧数据没有 = 常规组）
    var scheme: TrainingScheme? = nil
    /// 个人纪录（手表上破纪录时提醒）
    var recordWeight: Double? = nil
    var record1RM: Double? = nil
    /// 力量增长建议（iPhone 按历史计算，只是建议）
    var adviceTitle: String? = nil
    var adviceReason: String? = nil
    var adviceWeight: Double? = nil
    var adviceReps: Int? = nil
    var adviceExtraSets: Int? = nil
    /// 手表自动记组的运动类别（iPhone 按动作库部位 / 器械判断；旧数据为空 = 手表按动作名判断）
    var autoSetMotion: AutoSetMotion? = nil
    /// 对应的 HKWorkoutActivityType.rawValue
    var healthActivityRaw: UInt
    /// 计划原文，如 "3 组 × 8-10 次"
    var prescription: String
    /// 单侧动作：每组左右分开记录（旧版本没有 = 否）。新版本同时写 sideMode，旧版手表只认这个
    var unilateral: Bool? = nil
    /// 左右记录方式（旧版本没有 = 按 unilateral）
    var sideMode: SideMode? = nil
    /// 变体（宽握、V把…；旧版本没有 = 标准）
    var variant: String? = nil
    /// 这个动作可选的变体（手表上换变体用；旧版本没有 = 不能换）
    var variantOptions: [String]? = nil
    /// 计划重量（公斤；旧版本 / 没填 = nil）。开始训练时正式组 / 力竭组用它，没有再按上次
    var plannedWeight: Double? = nil
    /// 计划重量的输入原值（数值 + 单位；旧版本没有 = nil，按公斤换算显示）
    var plannedWeightEntry: WeightAmount? = nil
    /// 待选项目的有氧 / HIIT（"cardio" / "hiit"）：计划不预设具体项目，开始前在手表上选。旧版本 / 普通动作没有
    var pickKind: String? = nil
    /// 力量动作在训练名称里的部位（「胸」「三头」，iPhone 按动作库算好，见 WorkoutTitles）。旧版本 / 有氧没有
    var titlePart: String? = nil
    /// 逐组计划（每组类型、重量、次数 / 秒数，见 Shared/PlannedSet.swift）。旧版本 iPhone 没有 = 按 sets / reps / seconds / plannedWeight 换算
    var setPlans: [PlannedSet]? = nil

    /// 显示名，如「坐姿划船 · V把」
    var displayName: String { WatchVariant.display(name, variant) }
    /// 实际使用的重量单位
    var unit: WeightUnit { weightUnit ?? WeightUnit.training }

    /// 自动记组的运动类别
    var resolvedAutoSetMotion: AutoSetMotion {
        autoSetMotion ?? AutoSetMotion.classify(name: name, recordType: recordType)
    }

    /// 计划的各组：iPhone 发来的逐组计划；旧版本按组数 × 每组次数 / 秒数 + 计划重量
    var plannedSets: [PlannedSet] {
        guard sets > 0 else { return [] }
        if let setPlans, let last = setPlans.last {
            // 组数被单独改过（如「随时练」选的组数）：多的去掉，少的按最后一组补
            return setPlans.count >= sets ? Array(setPlans.prefix(sets))
                : setPlans + Array(repeating: last, count: sets - setPlans.count)
        }
        let timed = recordType == .time || recordType == .distanceTime
        let one = PlannedSet(weightKg: recordType == .weightReps ? plannedWeight : nil,
                             weightEntry: recordType == .weightReps ? plannedWeightEntry : nil,
                             reps: timed ? nil : (reps > 0 ? reps : nil),
                             seconds: timed && seconds > 0 ? Double(seconds) : nil)
        return Array(repeating: one, count: sets)
    }

    /// 开始训练时这个动作的初始组。
    /// 力量动作：组数和组类型按计划的各组；每组的数值只写进灰色参考值 hint（计划这一组 → 上次同一组，见 SetHintBuilder），不当作已填。
    /// 有氧等按时长的：一组，按计划时长
    func initialSets(previous: [WatchSetDTO]) -> [WatchSetDTO] {
        if sets > 0, isStrength || setPlans != nil {
            var plan = plannedSets
            // 没有逐组计划、也没有任何计划数值（「随时练」）：组数和组类型按上次实际做的
            if setPlans == nil, !previous.isEmpty, plan.allSatisfy({ $0 == PlannedSet() }) {
                plan = previous.map { PlannedSet(kind: $0.kind) }
            }
            // 非常规训练方式：旧计划（没有逐组表）按计划重量排各组；各组都没填重量时按上次成绩估算 1RM，预测目标次数下的重量排各组
            if let scheme, scheme != .straight, recordType == .weightReps,
               setPlans == nil || !plan.contains(where: { $0.plannedWeight != nil }) {
                let e1 = TrainingScheme.e1RM(previous.filter { $0.kind == .working }.map { ($0.weight, $0.reps + ($0.rir ?? 0)) })
                let unit = self.unit
                let round: (Double) -> Double = { kg in
                    let step = unit.coarseStep(group: weightGroup, weightKg: kg, custom: stepCustom)
                    return unit.toKg((unit.fromKg(kg) / step).rounded() * step)
                }
                let r = max(plan.first(where: { $0.kind == .working })?.plannedReps ?? reps, 1)
                let n = max(plan.filter { $0.kind == .working }.count, 1)
                let planned = setPlans == nil ? plannedWeight.flatMap { $0 > 0 ? $0 : nil } : nil
                let base = planned ?? round(TrainingScheme.predictedWeight(e1RM: e1, reps: r))
                let baseEntry = planned != nil ? WeightAmount.valid(plannedWeightEntry, for: base) : nil
                if base > 0 {
                    plan = scheme.sets(baseWeight: base, reps: r, sets: n, round: round).map {
                        PlannedSet(kind: $0.kind, weightKg: $0.weight,
                                   weightEntry: $0.weight == base ? (baseEntry ?? unit.snapped(base)) : unit.snapped($0.weight), reps: $0.reps)
                    }
                }
            }
            let hints = SetHintBuilder.hints(plan: plan, previous: previous, kindOf: { $0.kind }, recordType: recordType)
            return plan.indices.map { i in
                var s = WatchSetDTO(kind: plan[i].kind)
                s.hint = hints[i]
                s.filled = []
                return s
            }
        }
        // 有氧 / 拉伸（按时长）：和以前一样，按上次实际做的组数（没有记录时按计划组数，至少一组），时长按计划；计时动作带上次的秒数
        let count = previous.isEmpty ? max(sets, 1) : previous.count
        return (0..<count).map { i in
            var s = WatchSetDTO()
            if i < previous.count { s.kind = previous[i].kind }
            switch recordType {
            case .weightReps, .reps: s.reps = reps
            case .time, .distanceTime: s.seconds = Double(seconds)
            }
            if !previous.isEmpty {
                let p = i < previous.count ? previous[i] : previous[previous.count - 1]
                switch recordType {
                case .weightReps:
                    s.copyWeight(from: p)
                    if p.reps > 0 { s.reps = p.reps }
                case .reps:
                    if p.reps > 0 { s.reps = p.reps }
                case .time:
                    if p.seconds > 0 { s.seconds = p.seconds }
                case .distanceTime:
                    // 有氧以计时为主：按计划时长；距离不按上次预填（结束时选填，不给建议值）
                    break
                }
            }
            return s
        }
    }

    /// 从计划文字中取次数下限："8-10 次" → 8，"45 秒" → 45，"稳态" → 0
    static func leadingNumber(_ text: String) -> Int {
        Int(text.drop { !$0.isNumber }.prefix { $0.isNumber }) ?? 0
    }
}

/// 计划中的一天
struct WatchPlanDay: Codable, Hashable, Identifiable, Sendable {
    var id: Int { weekdayIndex }
    /// 0 = 周一 … 6 = 周日
    var weekdayIndex: Int
    var title: String
    var focus: String
    var isRest: Bool
    var exercises: [WatchPlanExercise]
    /// 计划日的 id（滚动计划用来对应循环里的哪一天；旧版本没有）
    var planDayID: String? = nil

    /// 有没有待选项目的有氧 / HIIT
    var needsCardioPick: Bool { exercises.contains { $0.pickKind != nil } }

    /// 用这次选的项目替换待选的有氧（时长、计划原文保留）；运动类型随之按选中的项目
    func choosing(_ activity: WatchPlanExercise) -> WatchPlanDay {
        var d = self
        d.exercises = exercises.map { e in
            guard e.pickKind != nil else { return e }
            var c = activity
            c.id = e.id
            c.sets = 0
            c.reps = 0
            c.seconds = e.seconds
            c.restSeconds = 0
            c.prescription = e.prescription
            c.pickKind = nil
            return c
        }
        return d
    }

    /// 手表上 HKWorkoutSession 的运动类型：有力量动作（组数 > 0）就记为传统力量训练，否则取第一个动作的类型
    var activityTypeRaw: UInt {
        if exercises.contains(where: { $0.isStrength && $0.sets > 0 }) {
            return HKWorkoutActivityType.traditionalStrengthTraining.rawValue
        }
        return exercises.first?.healthActivityRaw ?? HKWorkoutActivityType.other.rawValue
    }
}

/// iPhone → 手表：当前训练计划 + 各动作上次的成绩
struct WatchPlanPayload: Codable, Sendable {
    static let contextKey = "plan"

    var planTitle: String
    var generatedAt: Date
    var days: [WatchPlanDay]
    /// 动作名 → 上次训练该动作完成的组
    var previousSets: [String: [WatchSetDTO]]
    /// iPhone 上的训练重量单位（旧版本没有，按公斤；旧版手表把它当作唯一的重量单位）
    var weightUnit: WeightUnit? = nil
    /// iPhone 上的体重单位（旧版本没有 = 同训练单位）
    var bodyWeightUnit: WeightUnit? = nil
    /// 减量周进行中
    var deload: Bool? = nil
    /// 滚动计划：days 是循环（weekdayIndex = 在循环里的位置），不按星期几显示
    var cycle: Bool? = nil
    /// 滚动计划今天要练的（循环日 + 附加项目）；休息 / 出行时为 nil
    var today: WatchPlanDay? = nil
    /// 今天的安排文字：「第 3 天 · 腿 + 有氧」「今天休息」「出行中」
    var todayLabel: String? = nil
    /// 「随时练」可选的动作（最近练过的 + 计划里的力量动作；组数 / 次数都为 0，手表上按上次成绩或留空）。旧版本没有
    var quick: [WatchPlanExercise]? = nil
    /// 逐边动作的换边时间（秒，0 = 不计时；旧版本没有 = 默认 10 秒）
    var sideSwitchSeconds: Int? = nil
    /// 今天的有氧没预设项目时可选的项目：最近做过的（新的在前）和其余的有氧。旧版本没有
    var cardioRecent: [WatchPlanExercise]? = nil
    var cardioOthers: [WatchPlanExercise]? = nil
    /// 心率区间模型（最大 / 静息心率，iPhone 按年龄和设置算好）；手表训练总结里显示区间。旧版本没有
    var heartRateZoneModel: HeartRateZoneModel? = nil

    var sortedDays: [WatchPlanDay] { days.sorted { $0.weekdayIndex < $1.weekdayIndex } }
}

/// 手表上完成的一个动作
struct WatchFinishedExercise: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var recordType: WatchRecordType
    var restSeconds: Int
    var sets: [WatchSetDTO]
    var scheme: TrainingScheme? = nil
    var durationUnit: DurationUnit? = nil
    var distanceUnit: DistanceUnit? = nil
    /// 单侧动作（左右分开记录）；旧版本没有 = 按计划 / 已有的组判断。新版本同时写 sideMode
    var unilateral: Bool? = nil
    /// 左右记录方式（旧版本没有 = 按 unilateral）
    var sideMode: SideMode? = nil
    /// 变体（旧版本没有 = 标准）
    var variant: String? = nil
    /// 可选的变体（手表上换变体用；旧版本没有 = 不能换）
    var variantOptions: [String]? = nil
    /// 这个动作的重量单位（旧版本没有 = 训练单位）
    var weightUnit: WeightUnit? = nil

    var doneSets: [WatchSetDTO] { sets.filter(\.done) }
    /// 显示名，如「坐姿划船 · V把」
    var displayName: String { WatchVariant.display(name, variant) }
    /// 实际使用的重量单位
    var unit: WeightUnit { weightUnit ?? WeightUnit.training }
    /// 简短描述某一组
    func summary(_ s: WatchSetDTO) -> String { s.summary(recordType, unit: unit, mode: sideMode(plan: nil)) }
    /// 容量：按记录方式（双手各一个 = 每手 × 2；交替 / 逐边两侧相加，只记了一行的组 × 2）
    var volume: Double { let m = sideMode(plan: nil); return sets.reduce(0) { $0 + $1.volume(m) } }
}

/// 手表 → iPhone：一次结束的训练
struct WatchFinishedSession: Codable, Identifiable, Sendable {
    static let userInfoKey = "finishedSession"

    var id: String { uid }
    var uid: String
    var title: String
    /// 来自计划的星期几（0 = 周一），用于在 iPhone 上标记该天已完成
    var planWeekdayIndex: Int?
    var startedAt: Date
    var endedAt: Date
    var exercises: [WatchFinishedExercise]
    /// 手表写入"健康"的体能训练 UUID
    var healthWorkoutUUID: String?
    var activeEnergyKcal: Double
    var averageHeartRate: Double?
    /// 计划日的 id（滚动计划；旧版本没有）
    var planDayID: String? = nil
    /// 「随时练」：不属于计划，不推进循环（旧版本没有 = 否）
    var isQuick: Bool? = nil
    /// 手表算好的心率区间（按 iPhone 推送的区间模型；旧版本没有 = nil）
    var heartRateZones: HeartRateZoneSummary? = nil

    var duration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
    var doneSetCount: Int { exercises.reduce(0) { $0 + $1.doneSets.count } }
    /// 总容量（kg），热身组不计；显示时用训练单位
    var totalVolume: Double { exercises.reduce(0) { $0 + $1.volume } }
}

/// 变体显示（iPhone、手表共用）
enum WatchVariant {
    static func display(_ name: String, _ variant: String?) -> String {
        guard let v = variant, !v.isEmpty else { return name }
        return name + " · " + v
    }
}

/// 编解码（WatchConnectivity 的字典里只放 Data）
enum WatchCoding {
    static func encode<T: Encodable>(_ value: T) -> Data? {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return try? e.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(type, from: data)
    }
}

extension Double {
    /// 去掉多余的小数位："60.0" → "60"，"62.5" → "62.5"
    var watchClean: String {
        truncatingRemainder(dividingBy: 1) == 0 ? String(Int(self)) : String(format: "%.1f", self)
    }
}

/// 手表上还没确认送达 iPhone 的训练。手表通过 applicationContext 把清单告诉 iPhone，
/// iPhone 和本地记录比对后提示用户同步。
struct WatchPendingItem: Codable, Hashable, Identifiable, Sendable {
    static let contextKey = "pendingSessions"

    var id: String { uid }
    var uid: String
    var title: String
    var endedAt: Date
}

/// iPhone 发给手表的请求
enum WatchSyncRequest {
    static let key = "request"
    /// 请手表立即补发待同步的训练
    static let flushPending = "flushPending"
}

/// iPhone 上「初始化紫律」后让手表清空本地数据（transferUserInfo 排队送达；旧版手表不认识这个键会忽略）
enum WatchResetRequest {
    static let userInfoKey = "resetAllData"
}

/// 手表训练进行中的实时状态（手表 → iPhone，可连接时即时发送；只用于显示，不落库）
struct WatchLiveState: Codable, Sendable, Equatable {
    static let key = "liveState"
    static let endedKey = "liveEnded"

    var uid: String
    var title: String
    var startedAt: Date
    /// 发送时已进行的时间（不含暂停）
    var elapsed: Double
    var sentAt: Date
    var heartRate: Double
    var activeEnergy: Double
    var exercises: [WatchFinishedExercise]
    var current: Int
    var currentSet: Int
    var restEnd: Date?
    var restTotal: Double
    var isPaused: Bool
    /// 这段倒计时是逐边动作的「换边」，不是组间休息（旧版本没有 = 否）
    var restIsSideSwitch: Bool? = nil
    /// 户外运动时的实时数据（力量训练时为 nil）
    var outdoor: OutdoorLive? = nil
    /// 在哪台设备上开始的（旧数据没有 = 手表）
    var origin: LiveOrigin? = nil
    /// 动作名 → 上次的成绩（iPhone 开始的训练发给手表，用于「上次」提示）
    var previousSets: [String: [WatchSetDTO]]? = nil
    /// iPhone 请手表为这场训练测量心率和消耗（旧版本没有 = 否；旧版手表不认识，忽略）
    var watchMeasure: Bool? = nil
    /// 测量用的体能训练类别（HKWorkoutActivityType 原始值）和是否室内
    var activityTypeRaw: UInt? = nil
    var indoor: Bool? = nil
    /// 进行中的一组计时（正计时 / 倒计时；没有 = nil）
    var setTimer: SetTimerSync? = nil
    /// 这份状态的版本号（每场训练内单调递增；接收方只应用更新的版本。旧版本没有 = 照旧应用）
    var version: Int? = nil
    /// 发送方已执行到对方的哪条操作（LiveCommandItem.seq）；更晚的操作接收方在这份状态上重放（旧版本没有）
    var commandSeq: Int? = nil

    var doneSetCount: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.done).count } }
    var totalSetCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    /// 在 now 时刻的已进行时间
    func elapsed(at now: Date) -> Double { isPaused ? elapsed : elapsed + max(0, now.timeIntervalSince(sentAt)) }
}

/// 户外运动的实时数据
struct OutdoorLive: Codable, Sendable, Equatable {
    var activityName: String
    var routeID: String?
    var routeName: String?
    var distanceM: Double
    var ascentM: Double
    var descentM: Double
    var altitude: Double?
    var speed: Double
    /// 按路线时的进度（0–1）和剩余距离
    var fraction: Double?
    var remainingM: Double?
    var isOffRoute: Bool
    var lastEvent: String?
    /// 轨迹（抽稀到 300 点以内）
    var track: [GeoPoint]
    /// 室内（距离为手表估算或没有距离；旧版本没有 = 户外）
    var indoor: Bool? = nil
    /// 距离来源（估算时界面标「估算」）
    var distanceSource: DistanceSource? = nil
    /// 倒计时目标（秒；nil = 正计时）
    var targetSeconds: Double? = nil
}

enum LiveOrigin: String, Codable, Sendable { case watch, phone }

/// iPhone 上进行中的训练发给手表的键
enum PhoneLive {
    static let stateKey = "phoneLiveState"
    static let endedKey = "phoneLiveEnded"
    /// 和 endedKey 一起：这场训练是在 iPhone 上放弃的（手表的测量也放弃，不存「健康」）；也放进 applicationContext（值为 uid）
    static let discardedKey = "phoneLiveDiscarded"
    /// 手表对 iPhone 训练的操作
    static let commandKey = "phoneLiveCommand"
}

/// iPhone 对手表进行中训练的操作（iPhone → 手表，手表执行后回传最新状态）
enum WatchLiveCommand: Codable, Sendable, Equatable {
    static let key = "liveCommand"

    /// 完成 / 取消完成某一组
    case toggleSet(exercise: Int, set: Int)
    case addSet(exercise: Int)
    /// entry：输入的原值（数值 + 单位；旧版本没有 = nil）
    case editSet(exercise: Int, set: Int, weight: Double, reps: Int, entry: WeightAmount? = nil)
    /// 一键修改：把重量和次数应用到该动作从 from 组到最后一组（跳过已完成的组）。旧版本没有 from = 从当前组开始
    case editRemaining(exercise: Int, weight: Double, reps: Int, entry: WeightAmount? = nil, from: Int? = nil)
    /// 只改一组里改动过的字段（setID 优先，找不到再按下标；旧版本不认识这条操作会忽略）
    case patchSet(exercise: Int, set: Int, setID: UUID?, patch: WatchSetPatch)
    case skipRest
    case shiftRest(Double)
    case togglePause
    case finish
    /// 调整训练顺序（器械被占用时先做别的）
    case moveExercise(from: Int, to: Int)
    /// 替换动作：没做过的组换成新动作；已做过的组保留在原动作，新动作插在后面
    case replaceExercise(index: Int, with: WatchPlanExercise, previous: [WatchSetDTO])
    case addExercise(WatchPlanExercise, previous: [WatchSetDTO])
    case removeExercise(index: Int)
    case removeSet(exercise: Int, set: Int)
    case setRest(exercise: Int, seconds: Int)
    /// 整份训练（手表镜像 iPhone 训练时，任何修改都发送完整状态）
    case syncTraining(exercises: [WatchFinishedExercise], current: Int, currentSet: Int)
    /// sideSwitch：逐边动作的「换边」倒计时（旧版本没有 = 组间休息）
    case startRest(seconds: Int, sideSwitch: Bool? = nil)
    /// 一组的计时开始 / 暂停 / 继续 / 取消（nil = 取消）：两台设备显示同一个计时
    case setTimer(SetTimerSync?)
    /// 结束计时并把用时记入这组（由训练所在的设备执行）
    case finishTimer
    /// 有氧 / 户外记录的倒计时目标加 / 减秒数
    case adjustTarget(Double)
}

/// 进行中训练的结构调整（手表、iPhone 共用，便于测试）
enum TrainingEdits {
    /// 移动动作，同时移动对应的计划设置；返回新的当前动作下标
    static func move<T, P>(_ items: inout [T], plan: inout [P], from: Int, to: Int, current: Int) -> Int {
        guard items.indices.contains(from), (0..<items.count).contains(to), from != to else { return current }
        let x = items.remove(at: from); items.insert(x, at: to)
        if plan.indices.contains(from), plan.count == items.count {
            let p = plan.remove(at: from); plan.insert(p, at: to)
        }
        if current == from { return to }
        if from < current && to >= current { return current - 1 }
        if from > current && to <= current { return current + 1 }
        return current
    }

    /// 替换：返回新动作所在下标
    static func replace(_ exercises: inout [WatchFinishedExercise], plan: inout [WatchPlanExercise], index i: Int,
                        with pe: WatchPlanExercise, previous: [WatchSetDTO]) -> Int {
        guard exercises.indices.contains(i) else { return i }
        let old = exercises[i]
        let remaining = max(1, old.sets.filter { !$0.done }.count)
        var newSets = pe.initialSets(previous: previous)
        if newSets.count > remaining { newSets = Array(newSets.prefix(remaining)) }
        while newSets.count < remaining { var s = newSets.last ?? WatchSetDTO(); s.id = UUID(); s.done = false; newSets.append(s) }
        let new = WatchFinishedExercise(name: pe.name, recordType: pe.recordType, restSeconds: pe.restSeconds, sets: newSets,
                                        durationUnit: pe.durationUnit, distanceUnit: pe.distanceUnit, unilateral: pe.unilateral,
                                        sideMode: pe.sideMode, variant: pe.variant, variantOptions: pe.variantOptions, weightUnit: pe.weightUnit)
        if old.sets.contains(where: \.done) {
            exercises[i].sets = old.sets.filter(\.done)
            exercises.insert(new, at: i + 1)
            if plan.count >= i + 1 { plan.insert(pe, at: min(i + 1, plan.count)) }
            return i + 1
        }
        exercises[i] = new
        if plan.indices.contains(i) { plan[i] = pe }
        return i
    }
}


extension WatchPlanExercise {
    /// 步长用的器械分组：新版本看 stepGroup，旧数据按 weightStep 推断（1 = 哑铃）
    var weightGroup: WeightEquipmentGroup? {
        if let stepGroup { return WeightEquipmentGroup(rawValue: stepGroup) }
        return weightStep < 2.5 ? .dumbbell : .barbell
    }
}

/// 「随时练」：计划外临时练一两个动作（iPhone、手表共用）
enum QuickTraining {
    static let prefix = "随时练"
    /// 默认组数
    static let defaultSets = 2
    /// 标题：「随时练 · 平板支撑」「随时练 · 平板支撑 + 俯卧撑」
    static func title(_ names: [String]) -> String {
        var seen: [String] = []
        for n in names where !seen.contains(n) { seen.append(n) }
        return seen.isEmpty ? prefix : prefix + " · " + seen.prefix(3).joined(separator: " + ")
    }
}
