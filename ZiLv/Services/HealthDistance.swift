import Foundation
import HealthKit

/// 从「健康」取一段时间的运动距离（跑步、步行、徒步、骑行、游泳）。
/// 取数顺序：
/// 1. 同时段、同类的体能训练（紫律手表写的、Apple Watch「体能训练」等其他来源）：用这条训练的距离；
/// 2. 否则按时间段汇总距离样本（HKStatisticsQuery cumulativeSum：「健康」按数据来源优先级合并去重，
///    iPhone 和手表同时记的步行跑步距离不会重复计算）；
/// 3. 都没有 = nil（不是 0，也不猜）。
/// 本 App 在 iPhone 上写入「健康」的距离（来自用户填写或 GPS）不参与，避免拿自己写的数再填回来。
enum HealthDistance {
    /// 距离样本的种类
    enum Kind: String, Sendable, Equatable {
        case walkingRunning, cycling, swimming

        var quantityType: HKQuantityType {
            switch self {
            case .walkingRunning: return HKQuantityType(.distanceWalkingRunning)
            case .cycling: return HKQuantityType(.distanceCycling)
            case .swimming: return HKQuantityType(.distanceSwimming)
            }
        }
    }

    /// 「健康」里的一条体能训练（只留算距离用得上的）
    struct Workout: Equatable, Sendable {
        var id: UUID
        var activity: HKWorkoutActivityType
        var start: Date
        var end: Date
        /// 训练的距离（米；没有 = nil）
        var distanceM: Double?
        var sourceName: String = ""
    }

    /// 取到的距离
    struct Found: Equatable {
        var km: Double
        /// 来自哪条体能训练（nil = 按时间段汇总的距离样本）
        var workoutID: UUID?
        var sourceName: String?

        var fromWorkout: Bool { workoutID != nil }

        /// 说明（「已从健康的跑步训练取距离」）
        var note: String {
            fromWorkout ? "已从「健康」里同时段的训练取距离" + (sourceName.map { "（\($0)）" } ?? "")
                        : "已从「健康」取这段时间记录的距离"
        }
    }

    /// 一次查询：时间段 + 种类
    struct Request: Equatable {
        var kind: Kind
        var start: Date
        var end: Date
        /// 没有对应训练时，能不能按时间段汇总样本（力量 + 有氧混在一起的整段时间不行：会把走动也算进去）
        var allowSamples = true
    }

    // MARK: 种类

    static func kind(for activity: HKWorkoutActivityType) -> Kind? {
        switch activity {
        case .running, .walking, .hiking, .wheelchairRunPace, .wheelchairWalkPace: return .walkingRunning
        case .cycling, .handCycling: return .cycling
        case .swimming: return .swimming
        default: return nil
        }
    }

    /// 按动作名 / 记录名：「跑步」「跑步 · 室内」「出行 · 跑步」「骑行（户外）」都能认出来；认不出 = nil
    static func kind(forName name: String) -> Kind? {
        var candidates = [name]
        candidates += name.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
        for c in candidates where !c.isEmpty {
            if let ex = ExerciseLibrary.named(c), let k = kind(for: ex.healthType) { return k }
            if let p = CardioProfiles.profile(named: c),
               let t = HKWorkoutActivityType(rawValue: p.activityRaw), let k = kind(for: t) { return k }
        }
        return nil
    }

    // MARK: 取数（纯逻辑，provider 可注入）

    /// 训练和这段时间「基本是同一段」：重叠至少占两者中较长那段的 60%（一段长训练里的某一组不算）
    static let workoutMatchRatio = 0.6

    /// 时间段里最匹配的同类体能训练（有距离的）
    static func matchingWorkout(_ list: [Workout], kind: Kind, start: Date, end: Date) -> Workout? {
        let span = max(end.timeIntervalSince(start), 60)
        return list
            .filter { self.kind(for: $0.activity) == kind && ($0.distanceM ?? 0) > 0 }
            .map { w -> (Workout, Double) in
                let overlap = min(w.end, end).timeIntervalSince(max(w.start, start))
                return (w, overlap / max(span, max(w.end.timeIntervalSince(w.start), 60)))
            }
            .filter { $0.1 >= workoutMatchRatio }
            .max { $0.1 < $1.1 }?.0
    }

    @MainActor
    static func lookup(_ r: Request, provider: HealthDistanceProvider) async -> Found? {
        guard r.end > r.start else { return nil }
        let workouts = await provider.distanceWorkouts(start: r.start, end: r.end)
        if let w = matchingWorkout(workouts, kind: r.kind, start: r.start, end: r.end), let m = w.distanceM {
            return Found(km: rounded(m), workoutID: w.id, sourceName: w.sourceName.isEmpty ? nil : w.sourceName)
        }
        guard r.allowSamples, let m = await provider.distanceSum(r.kind, start: r.start, end: r.end), m >= 10 else { return nil }
        return Found(km: rounded(m), workoutID: nil, sourceName: nil)
    }

    /// 米 → 公里，保留到 10 米
    static func rounded(_ meters: Double) -> Double { (meters / 10).rounded() / 100 }

    // MARK: 一次训练（SessionView 结束、手表训练同步过来）

    /// 训练里每个距离类有氧动作，按它的时间段从「健康」取距离，填进没填距离的组（标「来自健康」）。
    /// 用户填过的组不动；取不到的保持空。返回是否填了。
    /// - sessionStart / sessionEnd: 整次训练的时间（组没有完成时间时，只有一个距离类动作才按整次训练取）
    @MainActor
    @discardableResult
    static func fill(_ exercises: inout [SessionExercise], sessionStart: Date, sessionEnd: Date,
                     provider: HealthDistanceProvider) async -> Bool {
        let targets = exercises.indices.filter { i in
            exercises[i].recordType == .distanceTime && kind(forName: exercises[i].baseName) != nil
        }
        var filled = false
        for i in targets {
            guard let k = kind(forName: exercises[i].baseName) else { continue }
            let done = exercises[i].sets.indices.filter { exercises[i].sets[$0].done }
            // 用户已经填了距离（或已经取过）的组不动
            let empty = done.filter { exercises[i].sets[$0].distanceKm <= 0 }
            guard !empty.isEmpty else { continue }
            // 每组有自己的时间段（完成时间 + 时长）：逐组取
            let windows = empty.map { j -> (Int, Date, Date)? in
                let s = exercises[i].sets[j]
                guard let at = s.doneAt, s.seconds > 0 else { return nil }
                return (j, at.addingTimeInterval(-s.seconds), at)
            }
            if windows.allSatisfy({ $0 != nil }) {
                for case let (j, a, b)? in windows {
                    if let f = await lookup(Request(kind: k, start: a, end: b), provider: provider) {
                        exercises[i].sets[j].distanceKm = f.km
                        exercises[i].sets[j].distanceSource = .health
                        filled = true
                    }
                }
            } else if targets.count == 1, done.count == 1, let j = empty.first {
                // 手表发来的组没有完成时间：只有一个距离类动作、一组时，按整次训练取
                if let f = await lookup(Request(kind: k, start: sessionStart, end: sessionEnd), provider: provider) {
                    exercises[i].sets[j].distanceKm = f.km
                    exercises[i].sets[j].distanceSource = .health
                    filled = true
                }
            }
        }
        return filled
    }

    // MARK: 运动记录（快速记录、计划登记、编辑记录）

    /// 记录的时间段：开始时间 + 时长
    static func request(for record: WorkoutRecord, allowSamples: Bool = true) -> Request? {
        guard let k = kind(forName: record.exerciseName), record.durationMinutes > 0 else { return nil }
        return Request(kind: k, start: record.date, end: record.date.addingTimeInterval(record.durationMinutes * 60),
                       allowSamples: allowSamples)
    }

    /// 记录还没有距离时从「健康」取并填上（标「来自健康」）；已有距离（用户填的、GPS、估算）不动。
    @MainActor
    @discardableResult
    static func fill(_ record: WorkoutRecord, request: Request?, provider: HealthDistanceProvider) async -> Found? {
        guard record.distanceKm <= 0, let request, let f = await lookup(request, provider: provider) else { return nil }
        // 查的时候用户可能已经自己填了
        guard record.distanceKm <= 0 else { return nil }
        record.distanceKm = f.km
        record.distanceSource = .health
        return f
    }
}

/// 「健康」距离的查询接口（HealthKitManager 实现；测试里换成假数据）
@MainActor
protocol HealthDistanceProvider {
    /// 和这段时间有重叠的体能训练（不含本 App 在 iPhone 上写入的）
    func distanceWorkouts(start: Date, end: Date) async -> [HealthDistance.Workout]
    /// 这段时间的距离样本合计（米；「健康」按来源优先级去重合并；没有样本 = nil）
    func distanceSum(_ kind: HealthDistance.Kind, start: Date, end: Date) async -> Double?
}

extension HealthKitManager: HealthDistanceProvider {
    /// 本 App 在 iPhone 上写入的数据（来自用户填写 / GPS）：取距离时排除，避免自己写的数再填回来
    private var notFromThisApp: NSPredicate {
        NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: [HKSource.default()]))
    }

    func distanceWorkouts(start: Date, end: Date) async -> [HealthDistance.Workout] {
        guard isAvailable else { return [] }
        let time = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-30 * 60), end: end.addingTimeInterval(30 * 60))
        let d = HKSampleQueryDescriptor(predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: [time, notFromThisApp]))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 50)
        let list = (try? await d.result(for: store)) ?? []
        return list.map { w in
            HealthDistance.Workout(id: w.uuid, activity: w.workoutActivityType, start: w.startDate, end: w.endDate,
                                   distanceM: Self.distanceMeters(of: w), sourceName: w.sourceRevision.source.name)
        }
    }

    func distanceSum(_ kind: HealthDistance.Kind, start: Date, end: Date) async -> Double? {
        guard isAvailable, end > start else { return nil }
        let time = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [time, notFromThisApp])
        let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: kind.quantityType, predicate: predicate),
                                            options: .cumulativeSum)
        guard let m = (try? await d.result(for: store))?.sumQuantity()?.doubleValue(for: .meter()), m > 0 else { return nil }
        return m
    }

    /// 一条体能训练的距离（米）：按项目选对应的距离统计，没有再用 totalDistance；都没有 = nil
    nonisolated static func distanceMeters(of w: HKWorkout) -> Double? {
        let kinds: [HealthDistance.Kind] = HealthDistance.kind(for: w.workoutActivityType).map { [$0] }
            ?? [.walkingRunning, .cycling, .swimming]
        for k in kinds {
            if let m = w.statistics(for: k.quantityType)?.sumQuantity()?.doubleValue(for: .meter()), m > 0 { return m }
        }
        if let m = w.totalDistance?.doubleValue(for: .meter()), m > 0 { return m }
        return nil
    }
}

/// 补记表单（快速记录、单次补记）里的距离：打开 / 改时间时从「健康」取来填上并标「来自健康」；
/// 用户改了以用户为准，之后不再自动覆盖。取不到保持空（nil ≠ 0）
struct HealthDistanceAutoFill: Equatable {
    /// 显示的距离（公里；空 = nil）
    private(set) var km: Double?
    /// 当前值来自「健康」时的取数结果
    private(set) var found: HealthDistance.Found?
    /// 用户自己改过
    private(set) var userEdited = false

    /// 记录的距离来源：空 = nil；自动取的 = 来自健康；用户填的 = 手动填写
    var source: DistanceSource? {
        guard let km, km > 0 else { return nil }
        return found != nil ? .health : .manual
    }
    /// 还要不要自动取（用户改过就不取）
    var wantsLookup: Bool { !userEdited }

    /// 用户输入（清空也算改过：不再自动填回去）
    mutating func userSet(_ v: Double?) {
        guard v != km else { return }
        km = v.flatMap { $0 > 0 ? $0 : nil }
        found = nil
        userEdited = true
    }

    /// 「健康」的结果（用户改过就不动；取不到 = 清掉之前自动填的）
    mutating func apply(_ f: HealthDistance.Found?) {
        guard !userEdited else { return }
        found = f
        km = f?.km
    }
}
