import Foundation

/// 「健康」活动能量的拆分与计入。
///
/// 「健康」里的活动能量 = 日常走动（步行、上下楼、家务…）+ 所有体能训练（本 App 写入的、Apple Watch「体能训练」等其他 App 记录的）。
/// 本 App 已经把自己记录的训练和从「健康」导入的训练算作「运动消耗」，所以：
/// - 本 App 写入的活动能量：不再计入（重复）；
/// - 落在任何一条运动记录时间段内的其他来源活动能量：不再计入（已经算在那条运动里）；
/// - 其余就是日常活动。日常消耗公式（BMR × 活动系数）已经包含了一部分日常活动，
///   所以只把**超出活动系数所含部分**的日常活动计入预算：加成 = max(0, 日常活动 − (活动系数 − 1) × BMR)。
/// 开启「按实测体重变化校准每日消耗」时，校准值已经反映真实活动量，不再额外加成。
enum ActivityEnergy {
    struct Sample: Equatable {
        let start: Date
        let end: Date
        let kcal: Double
        /// 本 App（iPhone 或手表）写入的
        let fromThisApp: Bool
    }

    struct Breakdown: Equatable {
        var total: Double = 0
        /// 本 App 写入的（训练）
        var thisApp: Double = 0
        /// 其他来源、但落在已记录的运动时间段内（如 Apple Watch「体能训练」，已作为运动计入）
        var duringWorkouts: Double = 0
        /// 日常活动（步行等）
        var everyday: Double { max(0, total - thisApp - duringWorkouts) }
    }

    /// 按来源和运动时间段拆分；跨越运动时间段边界的样本按时间比例拆开
    static func split(_ samples: [Sample], workouts: [DateInterval]) -> Breakdown {
        let merged = merge(workouts)
        var b = Breakdown()
        for s in samples where s.kcal > 0 {
            b.total += s.kcal
            if s.fromThisApp { b.thisApp += s.kcal; continue }
            let length = s.end.timeIntervalSince(s.start)
            if length <= 0 {
                // 瞬时样本：落在运动时间段内就整条算运动
                if merged.contains(where: { $0.start <= s.start && s.start <= $0.end }) { b.duringWorkouts += s.kcal }
                continue
            }
            let overlap = merged.reduce(0.0) { acc, w in
                acc + max(0, min(s.end, w.end).timeIntervalSince(max(s.start, w.start)))
            }
            b.duringWorkouts += s.kcal * min(1, overlap / length)
        }
        return b
    }

    /// 计入预算的日常活动加成
    static func bonus(everyday: Double, bmr: Double, activityFactor: Double) -> Double {
        max(0, everyday - max(0, activityFactor - 1) * bmr)
    }

    /// 合并重叠的时间段
    static func merge(_ list: [DateInterval]) -> [DateInterval] {
        var out: [DateInterval] = []
        for w in list.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, w.start <= last.end {
                out[out.count - 1] = DateInterval(start: last.start, end: max(last.end, w.end))
            } else {
                out.append(w)
            }
        }
        return out
    }

    /// 一条运动记录覆盖的时间段（记录时间是开始时间）
    static func interval(of r: WorkoutRecord) -> DateInterval {
        DateInterval(start: r.date, duration: max(0, r.durationMinutes) * 60)
    }

    // MARK: - 设置

    static let enabledKey = "count_everyday_activity"
    /// 日常活动超出部分计入预算（默认开）
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// 校准每日消耗开启时不加成
    static var suppressedByCalibration: Bool {
        UserDefaults.standard.bool(forKey: WeightTrend.adaptiveKey)
            && UserDefaults.standard.double(forKey: WeightTrend.adaptiveValueKey) > 0
    }

    /// 今天计入预算的加成（关闭、校准中或不是今天时为 0）
    @MainActor
    static func todayBonus(profile: UserProfile, workouts: [WorkoutRecord], samples: [Sample], date: Date = .now) -> Double {
        guard enabled, !suppressedByCalibration, Calendar.current.isDateInToday(date) else { return 0 }
        let b = split(samples, workouts: workouts.map(interval(of:)))
        return bonus(everyday: b.everyday, bmr: CalorieCalculator.bmr(profile.body), activityFactor: profile.activity.factor)
    }
}
