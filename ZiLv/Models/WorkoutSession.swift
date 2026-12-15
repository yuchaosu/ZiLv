import Foundation
import SwiftData

enum SetKind: String, Codable, CaseIterable {
    case warmup, working, drop, failure
    var short: String {
        switch self {
        case .warmup: return "热"
        case .working: return ""
        case .drop: return "递"
        case .failure: return "竭"
        }
    }
    var title: String {
        switch self {
        case .warmup: return "热身组"
        case .working: return "正式组"
        case .drop: return "递减组"
        case .failure: return "力竭组"
        }
    }
    var next: SetKind {
        let all = SetKind.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

struct WorkoutSet: Codable, Identifiable, Hashable, HintedSet {
    var id = UUID()
    var kind: SetKind = .working
    var weight: Double = 0
    var reps: Int = 0
    var seconds: Double = 0
    var distanceKm: Double = 0
    var done = false {
        didSet { if done != oldValue { doneAt = done ? .now : nil } }
    }
    /// 余力：这组做完还能再做几次（可不填）
    var rir: Int? = nil
    /// 单侧动作的右侧（weight / reps / seconds 为左侧）。都是可选值：旧数据解码得到 nil = 普通双侧组，见 Shared/Unilateral.swift
    var rightWeight: Double? = nil
    var rightReps: Int? = nil
    var rightSeconds: Double? = nil
    /// 用户输入的原值（数值 + 单位）；weight / rightWeight 是精确换算的公斤（计算、排序用）。旧数据没有 = nil，按公斤换算显示
    var weightEntry: WeightAmount? = nil
    var rightWeightEntry: WeightAmount? = nil
    /// 逐边：左侧已做完、右侧还没（旧数据没有 = nil）
    var leftDone: Bool? = nil
    /// 打勾完成的时间（心率区间里算组间心率恢复用；旧数据 / 手表发来的组没有 = nil）
    var doneAt: Date? = nil
    /// 距离的来源（DistanceSource.rawValue）：nil = 用户填的（旧数据也是）；「健康」自动取的为 health
    var distanceSourceRaw: String? = nil
    /// 灰色参考值与用户填过的字段（见 Shared/SetHint.swift；旧数据没有 = nil）
    var hint: SetHint? = nil
    var filled: SetFields? = nil

    var distanceSource: DistanceSource? {
        get { distanceSourceRaw.flatMap(DistanceSource.init(rawValue:)) }
        set { distanceSourceRaw = newValue?.rawValue }
    }
    /// 这组的距离是「健康」自动取的
    var distanceFromHealth: Bool { distanceKm > 0 && distanceSource == .health }

    /// 容量（重量 × 次数），热身组不计；单侧组两侧相加。双手各一个按动作的方式算，见 SessionExercise.volume
    var volume: Double { sidedVolume }
    /// Epley 公式估算 1RM；单侧组取较好的一侧
    var estimated1RM: Double {
        guard kind != .warmup else { return 0 }
        return sidePairs.map { p -> Double in
            guard p.weight > 0, p.reps > 0 else { return 0 }
            return p.reps == 1 ? p.weight : p.weight * (1 + Double(p.reps) / 30)
        }.max() ?? 0
    }
    /// 两侧中较重的重量
    var maxSideWeight: Double { max(weight, rightWeight ?? weight) }

    /// 简短描述；unit 为这个动作的重量单位
    func summary(_ type: RecordType, unit: WeightUnit, mode: SideMode = .bilateral) -> String {
        if let s = sidedSummary(weightReps: type == .weightReps, timed: type == .time, mode: mode,
                                weightText: { weightText($0, in: unit, space: false) },
                                durationText: { (($0 >= 120 ? DurationUnit.minute : .second)).text($0) }) { return s }
        switch type {
        case .weightReps: return "\(weightText(in: unit, space: false))×\(reps)"
        case .reps: return "\(reps)次"
        case .time: return (seconds >= 120 ? DurationUnit.minute : .second).text(seconds)
        case .distanceTime: return "\(distanceKm.cleanString)km/\(Int(seconds / 60))分"
        }
    }
}

extension WorkoutSet: SidedSet {
    var isWarmup: Bool { kind == .warmup }
}

struct SessionExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var recordType: RecordType
    var met: Double
    var musclesRaw: [String]
    var sets: [WorkoutSet]
    var restSeconds: Int
    var note: String = ""
    /// 训练方式（旧数据没有 = 常规组）
    var schemeRaw: String? = nil
    var scheme: TrainingScheme {
        get { schemeRaw.flatMap(TrainingScheme.init) ?? .straight }
        set { schemeRaw = newValue == .straight ? nil : newValue.rawValue }
    }
    /// 变体（宽握、V把…；nil = 标准 / 没选）。旧数据没有这个键，解码为 nil
    var variant: String? = nil
    /// 按计划开始时对应的计划动作 id（比较「和计划不同」用；替换动作时带到新动作上）。随时练、手表发来的、旧数据都没有 = nil
    var planExerciseID: UUID? = nil
    /// 旧版的单侧模式开关（只读迁移用；新数据写 sideModeRaw，同时写这个给旧版本看）
    var unilateralRaw: Bool? = nil
    /// 左右怎么记录（SideMode 原始值）。旧数据没有 = 单侧开关开 / 组里有右侧数据 → 逐边，否则双侧（显示不变）
    var sideModeRaw: String? = nil
    var sideMode: SideMode {
        get {
            sideModeRaw.flatMap(SideMode.init(rawValue:))
                ?? SideMode.legacy(unilateralRaw) ?? (sets.contains(where: \.isUnilateral) ? .sideBySide : .bilateral)
        }
        set {
            sideModeRaw = newValue.rawValue
            unilateralRaw = newValue.legacyUnilateral
            // 换方式：去掉新方式用不上的数据（已有的右侧不合并到左侧）；右侧默认与左侧相同，完成时确定
            for i in sets.indices { sets[i].conform(to: newValue) }
        }
    }
    /// 在训练里改方式：同时按动作记住（下次、计划、手表都按这个）
    mutating func changeSideMode(_ m: SideMode) {
        sideMode = m
        SideModePrefs.set(m, for: baseName, variant: effectiveVariant)
    }
    /// 每组分左右记录次数（交替、逐边）。设置 true = 逐边，false = 双侧（旧接口）
    var isUnilateral: Bool {
        get { sideMode.recordsSides }
        set { sideMode = newValue ? .sideBySide : .bilateral }
    }

    init(exercise: Exercise, sets: [WorkoutSet] = [WorkoutSet()]) {
        name = exercise.name
        recordType = exercise.recordType
        met = exercise.met
        musclesRaw = exercise.muscles.map(\.rawValue)
        self.sets = sets
        restSeconds = exercise.isStrength ? (exercise.equipment == .bodyweight ? 60 : 90) : 30
        variant = exercise.pickedVariant
        let m = exercise.sideMode(variant: exercise.pickedVariant)
        sideModeRaw = m.rawValue
        unilateralRaw = m.legacyUnilateral
    }

    /// 标准动作名（旧数据里的别名 / 变体全名也归到标准动作，历史连续）
    var baseName: String { ExerciseLibrary.canonicalName(name) }
    /// 实际的变体：选过的；没选过看名字本身是不是变体全名（旧数据「宽距卧推」= 卧推 · 宽距）
    var effectiveVariant: String? { variant ?? ExerciseLibrary.impliedVariant(name) }
    /// 显示名，如「坐姿划船 · V把」
    var displayName: String { ExerciseRef.display(baseName, effectiveVariant) }

    /// 换变体：变体的默认方式不同时跟着换（「单臂」→ 逐边，「交替」→ 交替，「哑铃」→ 双手各一个；还没做过组时；做过的组不动）
    mutating func setVariant(_ v: String?) {
        let old = effectiveVariant
        variant = v
        name = baseName
        guard !sets.contains(where: \.done) else { return }
        let ex = ExerciseLibrary.named(name)
        let was = ex?.sideMode(variant: old) ?? SideMode.infer(name: name, variant: old, equipment: nil)
        let now = ex?.sideMode(variant: v) ?? SideMode.infer(name: name, variant: v, equipment: nil)
        if was != now { sideMode = now }
    }

    var doneSets: [WorkoutSet] { sets.filter(\.done) }
    /// 动作名带上左右记录方式（双侧不写），训练记录备注、导出、智能建议用：「哑铃推举（双手各一个）」
    var nameWithMode: String { sideMode == .bilateral ? name : "\(name)（\(sideMode.shortTitle)）" }
    /// 容量：按记录方式（双手各一个 = 每手 × 2；交替 / 逐边两侧相加，只记了一行的组 × 2）
    var volume: Double { let m = sideMode; return sets.reduce(0) { $0 + $1.volume(m) } }
    /// 左右差距（没有分左右的组为 nil；双手各一个展开了左右手重量也算）
    var sideBalance: SideBalance? { SideBalance.of(sets, timed: recordType == .time) }

    /// 计时 / 距离的显示单位（这次训练里选的；没选过按动作名记住的；有氧默认分钟）
    var durationUnitRaw: String? = nil
    var distanceUnitRaw: String? = nil
    var durationUnit: DurationUnit {
        get {
            durationUnitRaw.flatMap(DurationUnit.init)
                ?? TimingUnitPrefs.duration(for: name, cardio: recordType == .distanceTime || ExerciseLibrary.named(name)?.category == .cardio)
        }
        set { durationUnitRaw = newValue.rawValue; TimingUnitPrefs.setDuration(newValue, for: name) }
    }
    var distanceUnit: DistanceUnit {
        get { distanceUnitRaw.flatMap(DistanceUnit.init) ?? TimingUnitPrefs.distance(for: name) }
        set { distanceUnitRaw = newValue.rawValue; TimingUnitPrefs.setDistance(newValue, for: name) }
    }
    /// 重量单位：动作单独设置 → 器械设置 → 训练单位（按标准动作名记住）
    var weightUnit: WeightUnit {
        get { WeightUnit.forExercise(baseName) }
        nonmutating set { WeightUnit.setExerciseOverride(newValue, for: baseName) }
    }
    func summary(_ s: WorkoutSet) -> String {
        switch recordType {
        case .time:
            if s.isUnilateral { return "左\(durationUnit.text(s.seconds)) 右\(durationUnit.text(s.seconds(.right)))" }
            return durationUnit.text(s.seconds)
        case .distanceTime:
            let t = durationUnit.text(s.seconds)
            return s.distanceKm > 0 ? distanceUnit.text(s.distanceKm) + "/" + t : t
        default: return s.summary(recordType, unit: weightUnit, mode: sideMode)
        }
    }
    var best1RM: Double { doneSets.map(\.estimated1RM).max() ?? 0 }
    var maxWeight: Double { doneSets.filter { $0.kind != .warmup }.map(\.maxSideWeight).max() ?? 0 }
    var muscles: [Muscle] { musclesRaw.compactMap(Muscle.init(rawValue:)) }

    /// 估算这个动作花的时间（分钟）：计时类按实际秒数，其余每组约 45 秒 + 组间休息；单侧组两侧都算（约 90 秒）
    var estimatedMinutes: Double {
        let n = Double(doneSets.count)
        switch recordType {
        case .time, .distanceTime: return doneSets.reduce(0) { $0 + $1.totalSeconds } / 60 + n * Double(restSeconds) / 60
        default:
            let side = sideMode == .sideBySide
            return doneSets.reduce(0) { $0 + ($1.isUnilateral || side ? 90 : 45) + Double(restSeconds) } / 60
        }
    }
}

/// 一次训练（训记式：一次训练包含多个动作，每个动作多组）
@Model
final class WorkoutSession {
    var uid: String
    var startedAt: Date
    var endedAt: Date?
    var title: String
    var note: String
    var exercisesData: Data
    /// 结束后生成的运动记录（用于日历、热量、同步"健康"）
    var recordUID: String?
    /// 「健身」App 体能训练类别（HKWorkoutActivityType.rawValue），0 表示按动作自动推荐
    var activityTypeRaw: Int = 0
    /// 室内 / 户外（跑步、步行、骑车有区分）
    var indoor: Bool = true
    /// 「随时练」：计划外临时练一两个动作。照常进历史、个人纪录、容量、热量和「健康」，
    /// 但滚动计划完全不看它（不算完成循环里的日子、不算当天练过、不问「算作完成」）
    var isQuick: Bool = false
    /// 按计划开始的训练：计划里那一天的 id（随时练、旧数据没有 = nil）。结束后和这一天比较，问要不要更新计划（见 PlanDiff）
    var planDayID: String? = nil
    /// 「本次和计划不同，要更新计划吗？」已处理（更新或不更新都算；旧数据没有 = nil）
    var planDiffHandled: Bool? = nil

    init(title: String = "", exercises: [SessionExercise] = [], startedAt: Date = .now) {
        self.uid = UUID().uuidString
        self.startedAt = startedAt
        self.title = title
        self.note = ""
        self.exercisesData = (try? JSONEncoder().encode(exercises)) ?? Data()
    }

    var exercises: [SessionExercise] {
        get { (try? JSONDecoder().decode([SessionExercise].self, from: exercisesData)) ?? [] }
        set { exercisesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var isActive: Bool { endedAt == nil }
    var duration: TimeInterval { (endedAt ?? .now).timeIntervalSince(startedAt) }
    var totalVolume: Double { exercises.reduce(0) { $0 + $1.volume } }
    var doneSetCount: Int { exercises.reduce(0) { $0 + $1.doneSets.count } }

    /// 显示名称：用户起的名字优先；没起名字（或旧版自动写的「力量日」「有氧」等日子性质）按实际做的项目，见 WorkoutTitles
    var displayTitle: String {
        WorkoutTitles.display(title) { WorkoutTitles.auto(exercises) }
    }
}

extension WorkoutTitles {
    /// 按实际做的动作起名：有做完的组只看做过的动作，否则（刚开始）看全部
    static func auto(_ exercises: [SessionExercise]) -> String {
        let done = exercises.filter { !$0.doneSets.isEmpty }
        var parts: [String] = [], strengthNames: [String] = [], cardio: [String] = [], other: [String] = []
        for e in done.isEmpty ? exercises : done {
            if let ex = ExerciseLibrary.named(e.name) {
                if ex.isStrength {
                    if let p = strengthPart(ex) { parts.append(p) } else { strengthNames.append(e.displayName) }
                } else if ex.category == .cardio {
                    cardio.append(e.displayName)   // 带变体：「跑步 · 户外」
                } else {
                    other.append(e.displayName)
                }
            } else if e.recordType == .weightReps || e.recordType == .reps {
                strengthNames.append(e.displayName)
            } else {
                other.append(e.baseName)
            }
        }
        return compose(strengthParts: parts, strengthNames: strengthNames, cardio: cardio, other: other)
    }

    /// 按动作名起名（计划里「完成」、旧记录备注里解析出的动作名，可带变体「跑步 · 户外」）；动作库不认得的名字原样当项目
    static func auto(names: [String]) -> String {
        var parts: [String] = [], cardio: [String] = [], other: [String] = []
        for n in names {
            let base = n.components(separatedBy: " · ").first ?? n
            guard let ex = ExerciseLibrary.named(n) ?? ExerciseLibrary.named(base) else { other.append(n); continue }
            if ex.isStrength { parts.append(strengthPart(ex) ?? mixedStrength) }
            else if ex.category == .cardio { cardio.append(n) }
            else { other.append(n) }
        }
        return compose(strengthParts: parts, cardio: cardio, other: other)
    }

    /// 力量动作的部位：手臂按主要肌群细分成「二头」「三头」「前臂」；不是力量部位（极少数）为 nil
    static func strengthPart(_ ex: Exercise) -> String? {
        guard ex.bodyPart.isStrength else { return nil }
        if ex.bodyPart == .arms {
            switch ex.muscles.first {
            case .biceps: return "二头"
            case .triceps: return "三头"
            case .forearms: return "前臂"
            default: return BodyPart.arms.title
            }
        }
        return ex.bodyPart.title
    }
}

/// 单侧动作每侧的最佳估算 1RM（历史里取最高）
struct SideBests: Equatable {
    var left: Double
    var right: Double

    static func of(_ exercises: [SessionExercise]) -> SideBests? {
        // 交替 / 逐边的分侧组，和双手各一个展开了左右手重量的组（1RM 按每手重量）
        let sets = exercises.flatMap(\.doneSets).filter { $0.hasSides && $0.kind != .warmup }
        guard !sets.isEmpty else { return nil }
        let rm: (Double, Int) -> Double = { w, r in w > 0 && r > 0 ? (r == 1 ? w : w * (1 + Double(r) / 30)) : 0 }
        return SideBests(left: sets.map { rm($0.weight, $0.reps) }.max() ?? 0,
                         right: sets.map { rm($0.weight(.right), $0.rightReps ?? ($0.isUnilateral ? 0 : $0.reps)) }.max() ?? 0)
    }
}

extension WorkoutTitles {
    /// 运动记录备注里记下的动作名（训练生成的「卧推（逐边）：…」、计划完成的「卧推（3 组 × 8 次）」）；只认动作库里有的
    static func noteExerciseNames(_ note: String) -> [String] {
        note.split(separator: "\n").compactMap { line -> String? in
            var s = String(line)
            if let i = s.firstIndex(of: "：") { s = String(s[..<i]) }
            if let i = s.firstIndex(of: "（") { s = String(s[..<i]) }
            s = s.trimmingCharacters(in: .whitespaces)
            let base = s.components(separatedBy: " · ").first ?? s
            guard !s.isEmpty, ExerciseLibrary.named(s) ?? ExerciseLibrary.named(base) != nil else { return nil }
            return s   // 保留变体：「坐姿划船 · V把」
        }
    }

    /// 旧版训练生成的运动记录名是「力量日」「有氧」这类日子性质的：改成训练现在的显示名称。
    /// 只改由训练生成的记录（名称本来就由训练决定，修改训练时也会重写），不碰手动记录。重复执行不会改错
    static let recordNamesMigratedKey = "workout_record_names_v1"

    /// 启动时执行一次
    @MainActor
    static func migrateRecordNamesIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: recordNamesMigratedKey) else { return }
        migrateRecordNames(context)
        defaults.set(true, forKey: recordNamesMigratedKey)
    }

    @MainActor @discardableResult
    static func migrateRecordNames(_ context: ModelContext) -> Int {
        let records = ((try? context.fetch(FetchDescriptor<WorkoutRecord>())) ?? [])
            .filter { $0.sessionUID != nil && isGeneric($0.exerciseName) }
        guard !records.isEmpty else { return 0 }
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let byUID = Dictionary(sessions.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        var n = 0
        for r in records {
            guard let uid = r.sessionUID, let s = byUID[uid] else { continue }
            let name = s.displayTitle
            if name != r.exerciseName { r.exerciseName = name; n += 1 }
        }
        if n > 0 { try? context.save() }
        return n
    }
}

extension WorkoutRecord {
    /// 旧版自动写的「力量日」「有氧」等日子性质，按备注里记下的实际动作显示（不改存的数据）；不是这类名称返回 nil
    var genericNameReplacement: String? {
        guard WorkoutTitles.isGeneric(exerciseName) else { return nil }
        let names = WorkoutTitles.noteExerciseNames(note)
        guard !names.isEmpty else { return nil }
        return WorkoutTitles.display(exerciseName) { WorkoutTitles.auto(names: names) }
    }
}

extension WatchLiveState {
    /// 手表进行中训练的显示名称（旧版手表发来「力量日」「有氧」时按实际项目）
    var displayTitle: String {
        WorkoutTitles.display(title) {
            let done = exercises.filter { !$0.doneSets.isEmpty }
            return WorkoutTitles.auto(names: (done.isEmpty ? exercises : done).map(\.displayName))
        }
    }
}
