import Foundation

/// 实际测得的消耗（和心率）
struct MeasuredWorkout: Equatable {
    enum Source: Equatable {
        /// 紫律手表为这场 iPhone 训练测量（iPhone 开始训练时自动启动）
        case watch
        /// 其他设备 / App 同时段记录的体能训练（Apple Watch「体能训练」等）
        case external(String)
        /// iPhone 实时记录（iOS 26+，连接心率设备时含心率）
        case iPhoneLive
    }

    var calories: Double
    /// 对应的「健康」体能训练（nil = 没有写入「健康」）
    var healthWorkoutID: UUID?
    var source: Source
    var averageHeartRate: Double?
    var maxHeartRate: Double? = nil
    /// 跑步 / 步行时设备测得的距离（米；室内为估算）。没测到 = nil
    var distanceM: Double? = nil
    /// 测量时的室内 / 户外
    var indoor: Bool? = nil

    static let watchSourceText = "Apple Watch（紫律）"

    var sourceText: String {
        switch source {
        case .watch: return Self.watchSourceText
        case .iPhoneLive: return "iPhone 实时记录"
        case .external(let name): return name
        }
    }

    /// 「健康」里的这条体能训练是不是别的 App / 设备写入的（删除运动记录时不删它）
    var isOtherSource: Bool {
        if case .iPhoneLive = source { return false }
        return true
    }

    /// 心率描述：「平均心率 128，最高 156」
    var heartRateText: String? {
        guard let avg = averageHeartRate, avg > 0 else { return nil }
        return "平均心率 \(Int(avg.rounded()))" + (maxHeartRate.flatMap { $0 > 0 ? "，最高 \(Int($0.rounded()))" : nil } ?? "")
    }
}

/// 训练消耗和心率的取用优先级（所有地方统一用这里）：
/// 1. 紫律手表为这场训练测得的（手表心率 + 活动能量）；
/// 2. 其他设备同时段记录的体能训练（Apple Watch「体能训练」等，也是手表实测）；
/// 3. iPhone 实时记录；
/// 4. 按心率估算（Keytel 公式，见 HeartRateEnergy；有心率但没有设备实测消耗时）；
/// 5. 按动作 MET 估算。
/// 「健康」里只保留一条体能训练：手表已经写入时，iPhone 不再写（实时记录放弃、估算也不写，只引用手表那条）。
enum WorkoutMeasurement {
    /// 手表的测量至少覆盖训练时长的这个比例才采用它的消耗（中途才开始测量的，消耗偏少）
    static let minimumCoverage = 0.5

    enum LiveAction: Equatable {
        /// 没有在 iPhone 上实时记录
        case none
        /// 结束 iPhone 实时记录并采用它（会写入「健康」）
        case finishAndUse
        /// 放弃 iPhone 实时记录（不写入「健康」，避免重复）
        case discard
    }

    struct Plan: Equatable {
        /// 采用的实测数据（nil 且 liveAction 不是 finishAndUse = 估算）
        var measured: MeasuredWorkout?
        var liveAction: LiveAction
        /// 估算时引用的「健康」体能训练（手表已写入但没测到消耗）：运动记录指向它，不再另写一条
        var linkHealthWorkoutID: UUID?

        var usesEstimate: Bool { measured == nil && liveAction != .finishAndUse }
    }

    /// 测得了消耗才算可用
    static func usable(_ m: MeasuredWorkout?) -> Bool { (m?.calories ?? 0) > 0 }

    /// 手表测量覆盖训练时长的比例（0–1）
    static func coverage(sessionStart: Date, sessionEnd: Date, watchStart: Date, watchEnd: Date) -> Double {
        let span = sessionEnd.timeIntervalSince(sessionStart)
        guard span > 60 else { return 1 }
        let overlap = min(sessionEnd, watchEnd).timeIntervalSince(max(sessionStart, watchStart))
        return min(1, max(0, overlap / span))
    }

    /// 结束训练时决定用谁的数据
    /// - watch: 紫律手表的测量结果（没有请求手表 / 没收到时为 nil）
    /// - watchCoverage: 手表测量覆盖训练时长的比例
    /// - external: 其他设备同时段的体能训练
    /// - iPhoneLiveRecording: iPhone 是否正在实时记录
    static func plan(watch: MeasuredWorkout?, watchCoverage: Double = 1, external: MeasuredWorkout?,
                     iPhoneLiveRecording: Bool) -> Plan {
        let live: LiveAction = iPhoneLiveRecording ? .discard : .none
        if usable(watch), watchCoverage >= minimumCoverage {
            return Plan(measured: watch, liveAction: live, linkHealthWorkoutID: nil)
        }
        if usable(external) {
            return Plan(measured: external, liveAction: live, linkHealthWorkoutID: nil)
        }
        // 手表写入了「健康」但消耗不可用（没戴好 / 中途才开始）：估算，引用手表那条，iPhone 不再另写
        if let id = watch?.healthWorkoutID {
            return Plan(measured: nil, liveAction: live, linkHealthWorkoutID: id)
        }
        if iPhoneLiveRecording {
            return Plan(measured: nil, liveAction: .finishAndUse, linkHealthWorkoutID: nil)
        }
        return Plan(measured: nil, liveAction: .none, linkHealthWorkoutID: nil)
    }

    // MARK: 消耗取用顺序

    enum EnergySource: Equatable {
        /// 设备实测（紫律手表 / 其他设备 / iPhone 实时记录）
        case device(String)
        /// 按心率估算（Keytel）
        case heartRate
        /// 按 MET 估算
        case met
    }

    /// 消耗取哪个：设备实测 > 按心率估算 > MET 估算
    static func energy(device: MeasuredWorkout?, heartRateKcal: Double?, metKcal: Double) -> (kcal: Double, source: EnergySource) {
        if let d = device, usable(d) { return (d.calories, .device(d.sourceText)) }
        if let h = heartRateKcal, h > 0 { return (h, .heartRate) }
        return (metKcal, .met)
    }

    // MARK: 距离

    /// 训练结束时运动记录的距离：组里填了距离（用户值）以用户为准；没填用设备测的（室内标估算）；都没有 = nil
    /// - setKm: 完成的有氧组里填的距离之和（公里）
    /// - healthKm: 组里从「健康」自动取的距离之和（用户没填的组；见 HealthDistance）
    /// 顺序：用户填的 > 紫律手表测的（GPS / 估算）> 从「健康」取的 > nil。
    /// 用户填了一部分组、其余从「健康」取：合计，算用户填写（有用户的值）
    static func distance(setKm: Double, healthKm: Double = 0, measured: MeasuredWorkout?) -> (km: Double, source: DistanceSource)? {
        if setKm > 0 { return (setKm + max(0, healthKm), .manual) }
        let auto = measured?.distanceM
        let source: DistanceSource = measured?.indoor == false ? .gps : .estimated
        let f = CardioDistance.final(autoMeters: auto, autoSource: source, manualKm: nil)
        if let m = f.meters, let s = f.source { return (m / 1000, s) }
        if healthKm > 0 { return (healthKm, .health) }
        return nil
    }

    // MARK: 晚到的手表结果

    enum LateAction: Equatable {
        /// 已经是这条 / 已用其他设备的实测，不动
        case ignore
        /// 改为引用手表那条；oldAppWorkoutID = 本 App 之前写入「健康」的那条（要删掉，避免重复）
        case adopt(oldAppWorkoutID: String?, replaceCalories: Bool)
    }

    /// 训练已经按 iPhone 实时记录或估算保存后，手表的结果才送到
    /// - recordWorkoutID / importedFromHealth: 运动记录当前引用的「健康」体能训练、是否其他来源
    /// - autoCalories: 运动记录的消耗是自动得出的（估算或 iPhone 实时记录，不是手动改的）
    static func late(watchWorkoutID: String?, watchCalories: Double, coverage: Double,
                     recordWorkoutID: String?, importedFromHealth: Bool, autoCalories: Bool) -> LateAction {
        guard let watchWorkoutID, recordWorkoutID != watchWorkoutID else { return .ignore }
        // 已采用其他设备（如 Apple Watch「体能训练」）的实测：同为手表数据，保持不变
        if importedFromHealth, recordWorkoutID != nil { return .ignore }
        let replace = autoCalories && watchCalories > 0 && coverage >= minimumCoverage
        return .adopt(oldAppWorkoutID: importedFromHealth ? nil : recordWorkoutID, replaceCalories: replace)
    }
}

extension WatchWorkoutResult {
    /// 手表结果 → 实测数据（放弃了 / 没写入也没测到消耗时为 nil）
    var measured: MeasuredWorkout? {
        guard discarded != true else { return nil }
        let id = healthWorkoutUUID.flatMap(UUID.init(uuidString:))
        guard id != nil || activeEnergyKcal > 0 else { return nil }
        return MeasuredWorkout(calories: activeEnergyKcal, healthWorkoutID: id, source: .watch,
                               averageHeartRate: averageHeartRate, maxHeartRate: maxHeartRate,
                               distanceM: distanceM, indoor: indoor)
    }
}
