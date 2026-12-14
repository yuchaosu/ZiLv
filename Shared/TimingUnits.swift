import Foundation

/// 时长的显示 / 输入单位（内部一律按秒保存）
enum DurationUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case second, minute, hour
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .second: return "秒"
        case .minute: return "分钟"
        case .hour: return "小时"
        }
    }
    var short: String {
        switch self {
        case .second: return "秒"
        case .minute: return "分"
        case .hour: return "时"
        }
    }
    var seconds: Double {
        switch self {
        case .second: return 1
        case .minute: return 60
        case .hour: return 3600
        }
    }
    func value(fromSeconds s: Double) -> Double { s / seconds }
    func toSeconds(_ v: Double) -> Double { (v * seconds).rounded() }
    /// 表冠 / 加减按钮步长
    var step: Double {
        switch self {
        case .second: return 5
        case .minute: return 1
        case .hour: return 0.25
        }
    }
    var maxValue: Double {
        switch self {
        case .second: return 3600 * 3
        case .minute: return 600
        case .hour: return 12
        }
    }
    func text(_ seconds: Double) -> String {
        let v = value(fromSeconds: seconds)
        switch self {
        case .second: return "\(Int(v.rounded()))\(short)"
        case .minute, .hour: return v.trimmedNumber + short
        }
    }
}

extension Double {
    /// 最多两位小数并去掉末尾的 0：0.75 → "0.75"，12.5 → "12.5"，20 → "20"
    var trimmedNumber: String {
        var s = String(format: "%.2f", self)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

/// 距离的显示 / 输入单位（内部一律按公里保存）
enum DistanceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case km, mile, meter
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .km: return "km"
        case .mile: return "英里"
        case .meter: return "米"
        }
    }
    var km: Double {
        switch self {
        case .km: return 1
        case .mile: return 1.609344
        case .meter: return 0.001
        }
    }
    func value(fromKm k: Double) -> Double { k / km }
    func toKm(_ v: Double) -> Double { v * km }
    var step: Double { self == .meter ? 50 : 0.1 }
    var maxValue: Double { self == .meter ? 100_000 : (self == .mile ? 100 : 200) }
    func text(_ km: Double) -> String {
        let v = value(fromKm: km)
        return self == .meter ? "\(Int(v.rounded()))米" : String(format: "%.2f", v).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression) + (self == .km ? "km" : "英里")
    }
}

/// 每个动作记住自己选的单位（按动作名）
enum TimingUnitPrefs {
    private static let durationKey = "duration_units"
    private static let distanceKey = "distance_units"

    /// 有氧默认分钟，平板支撑等计时动作默认秒
    static func duration(for name: String, cardio: Bool) -> DurationUnit {
        if let raw = (UserDefaults.standard.dictionary(forKey: durationKey) as? [String: String])?[name],
           let u = DurationUnit(rawValue: raw) { return u }
        return cardio ? .minute : .second
    }
    static func setDuration(_ u: DurationUnit, for name: String) {
        var d = (UserDefaults.standard.dictionary(forKey: durationKey) as? [String: String]) ?? [:]
        d[name] = u.rawValue
        UserDefaults.standard.set(d, forKey: durationKey)
    }
    static func distance(for name: String) -> DistanceUnit {
        if let raw = (UserDefaults.standard.dictionary(forKey: distanceKey) as? [String: String])?[name],
           let u = DistanceUnit(rawValue: raw) { return u }
        return WeightUnit.body == .lb ? .mile : .km
    }
    static func setDistance(_ u: DistanceUnit, for name: String) {
        var d = (UserDefaults.standard.dictionary(forKey: distanceKey) as? [String: String]) ?? [:]
        d[name] = u.rawValue
        UserDefaults.standard.set(d, forKey: distanceKey)
    }
}

/// 计时方式
enum SetTimerMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case countUp, countDown
    var id: String { rawValue }
    var title: String { self == .countUp ? "正计时" : "倒计时" }
}

/// 计时的提醒设置
enum TimerPrefs {
    static let warnKey = "timer_warn_seconds"
    /// 倒计时剩多少秒时提示加时（默认 60 秒；0 = 不提示）
    static var warnSeconds: Double {
        get { UserDefaults.standard.object(forKey: warnKey) as? Double ?? 60 }
        set { UserDefaults.standard.set(max(0, newValue), forKey: warnKey) }
    }
    /// 加时按钮（分钟）
    static let extendMinutes: [Int] = [1, 5, 10]
}

/// 一组的计时器（按开始时间计算，切到后台、锁屏也不会停）
struct SetTimerState: Equatable, Sendable {
    var mode: SetTimerMode
    /// 倒计时目标（秒）
    var target: Double
    var startedAt: Date?
    /// 暂停前已累计的秒数
    var accumulated: Double = 0

    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: Date = .now) -> Double {
        accumulated + (startedAt.map { now.timeIntervalSince($0) } ?? 0)
    }
    func remaining(at now: Date = .now) -> Double { max(0, target - elapsed(at: now)) }
    func finished(at now: Date = .now) -> Bool { mode == .countDown && target > 0 && elapsed(at: now) >= target }

    mutating func start(at now: Date = .now) { if startedAt == nil { startedAt = now } }
    mutating func pause(at now: Date = .now) {
        guard let s = startedAt else { return }
        accumulated += now.timeIntervalSince(s)
        startedAt = nil
    }
    /// 结束时记入这组的秒数：按实际用时。倒计时到点后用户还没点完成，超出的时间照样算（不丢数据）
    func recordedSeconds(at now: Date = .now) -> Double { elapsed(at: now).rounded() }

    /// 倒计时到点后多走的秒数（正计时 / 没到点 = 0）
    func overtime(at now: Date = .now) -> Double {
        mode == .countDown && target > 0 ? max(0, elapsed(at: now) - target) : 0
    }

    /// 倒计时快到了（剩余 ≤ warn 秒、还没到点）：提示要不要加时
    func nearEnd(at now: Date = .now, warn: Double) -> Bool {
        guard mode == .countDown, target > 0, warn > 0, startedAt != nil else { return false }
        let r = target - elapsed(at: now)
        return r > 0 && r <= warn
    }

    /// 加 / 减时间（倒计时目标）：最少留 1 秒
    mutating func adjust(by seconds: Double) { target = max(1, target + seconds) }

    /// 显示：倒计时显示剩余，到点后显示「+超出」；正计时显示已用
    func display(at now: Date = .now) -> String {
        guard mode == .countDown else { return Self.clock(elapsed(at: now)) }
        let over = overtime(at: now)
        return over > 0 || finished(at: now) ? "+" + Self.clock(over) : Self.clock(remaining(at: now))
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

extension WatchPlanExercise {
    var resolvedDuration: DurationUnit {
        durationUnit ?? TimingUnitPrefs.duration(for: name, cardio: !isStrength || recordType == .distanceTime)
    }
    var resolvedDistance: DistanceUnit { distanceUnit ?? TimingUnitPrefs.distance(for: name) }
}

extension WatchFinishedExercise {
    /// 优先用随训练同步过来的单位，其次计划里的，最后按本机记住的 / 默认
    func resolvedDuration(plan: WatchPlanExercise?) -> DurationUnit {
        durationUnit ?? plan?.durationUnit
            ?? TimingUnitPrefs.duration(for: name, cardio: recordType == .distanceTime || plan.map { !$0.isStrength } ?? false)
    }
    func resolvedDistance(plan: WatchPlanExercise?) -> DistanceUnit {
        distanceUnit ?? plan?.distanceUnit ?? TimingUnitPrefs.distance(for: name)
    }
    /// 收到对方带来的单位时记到本机，之后默认用它
    func rememberUnits() {
        if let d = durationUnit { TimingUnitPrefs.setDuration(d, for: name) }
        if let d = distanceUnit { TimingUnitPrefs.setDistance(d, for: name) }
    }
}
