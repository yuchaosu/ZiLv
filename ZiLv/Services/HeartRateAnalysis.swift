import Foundation
import HealthKit
import SwiftData

// MARK: - 设置（设置 → 训练 → 心率区间）

/// 最大 / 静息心率：用户可改，默认「自动」（最大 = Tanaka 按年龄；静息 = 「健康」近 30 天静息心率中位数）
enum HeartRateSettings {
    static let maxKey = "hr_max_override"
    static let restKey = "hr_rest_override"
    /// 从「健康」读到的静息心率（缓存，打开设置 / 训练结束时更新）
    static let healthRestKey = "hr_rest_health"

    static var maxOverride: Double? {
        get { positive(UserDefaults.standard.double(forKey: maxKey)) }
        set { UserDefaults.standard.set(newValue ?? 0, forKey: maxKey) }
    }
    static var restingOverride: Double? {
        get { positive(UserDefaults.standard.double(forKey: restKey)) }
        set { UserDefaults.standard.set(newValue ?? 0, forKey: restKey) }
    }
    static var healthResting: Double? {
        get { positive(UserDefaults.standard.double(forKey: healthRestKey)) }
        set { UserDefaults.standard.set(newValue ?? 0, forKey: healthRestKey) }
    }

    private static func positive(_ x: Double) -> Double? { x > 0 ? x : nil }

    /// 区间模型：最大心率 = 手动 ?? Tanaka(年龄)；静息 = 手动 ?? 「健康」；有静息心率用心率储备法，否则 %最大心率。
    /// 静息心率不合理（≥ 最大心率 − 20）时不用
    static func model(age: Int, maxOverride: Double? = maxOverride, restingOverride: Double? = restingOverride,
                      healthResting: Double? = healthResting) -> HeartRateZoneModel {
        let maxHR = maxOverride ?? HeartRateZoneModel.tanakaMax(age: max(10, age))
        let rest = (restingOverride ?? healthResting).flatMap { $0 >= 30 && $0 < maxHR - 20 ? $0 : nil }
        return HeartRateZoneModel(maxHR: maxHR, restingHR: rest)
    }

    @MainActor static func model(profile: UserProfile) -> HeartRateZoneModel { model(age: profile.age) }

    /// 「健康」静息心率样本 → 中位数（至少 3 天的数据）
    static func median(_ values: [Double]) -> Double? {
        let v = values.filter { $0 >= 30 && $0 <= 120 }.sorted()
        guard v.count >= 3 else { return nil }
        return v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
    }
}

// MARK: - 按心率估算消耗（Keytel 2005）

/// Keytel LR, Goedecke JH, Noakes TD, et al. Prediction of energy expenditure from heart rate monitoring
/// during submaximal exercise. J Sports Sci. 2005;23(3):289–297（不含 VO2max 的方程，单位 kJ/min）：
///   男：EE = −55.0969 + 0.6309 × HR + 0.1988 × 体重(kg) + 0.2017 × 年龄
///   女：EE = −20.4022 + 0.4472 × HR − 0.1263 × 体重(kg) + 0.074 × 年龄
/// ÷ 4.184 得千卡/分钟。方程由 18–45 岁规律运动者在稳态运动中建立，约在 HR ≥ 90 时才有意义，
/// 所以只在没有设备实测消耗、心率数据覆盖了大半训练时用，且平均心率 < 90 不用。
/// 结果和本 App 的 MET 估算一样是总消耗（含基础代谢）。
enum HeartRateEnergy {
    static let sourceText = "按心率估算（Keytel 公式）"
    static let minimumAverageHR = 90.0
    static let minimumCoverage = 0.5

    /// 每分钟千卡
    static func kcalPerMinute(heartRate hr: Double, weightKg: Double, age: Int, sex: Sex) -> Double {
        let a = Double(age)
        let kj: Double = sex == .male
            ? -55.0969 + 0.6309 * hr + 0.1988 * weightKg + 0.2017 * a
            : -20.4022 + 0.4472 * hr - 0.1263 * weightKg + 0.074 * a
        return max(0, kj / 4.184)
    }

    /// 整场训练：按有数据时段的平均心率 × 训练时长（方程对心率是线性的，平均心率 × 时长 = 逐段相加）
    static func kcal(_ z: HeartRateZoneSummary, body: BodyMetrics) -> Double? {
        guard z.coverage >= minimumCoverage, z.averageHR >= minimumAverageHR else { return nil }
        let k = kcalPerMinute(heartRate: z.averageHR, weightKg: body.weightKg, age: body.age, sex: body.sex) * z.durationSeconds / 60
        return k > 0 ? k : nil
    }
}

// MARK: - 训练中实时收到的心率

/// 训练进行中手表每 3 秒发来的心率、iPhone 实时记录（连接心率设备）的心率，按训练 uid 暂存。
/// 「健康」里还没同步到手表的心率样本时用它算区间
@MainActor
final class HeartRateLiveBuffer {
    static let shared = HeartRateLiveBuffer()
    private var samples: [String: [HeartRateSample]] = [:]

    func append(uid: String, bpm: Double, at time: Date = .now) {
        guard bpm > 0 else { return }
        var list = samples[uid, default: []]
        if let last = list.last, abs(last.time.timeIntervalSince(time)) < 1 { return }
        list.append(HeartRateSample(time: time, bpm: bpm))
        if list.count > 20_000 { list.removeFirst(list.count - 20_000) }
        samples[uid] = list
    }

    func samples(for uid: String) -> [HeartRateSample] { samples[uid] ?? [] }
    func clear(uid: String) { samples[uid] = nil }
}

// MARK: - 「健康」读取

extension HealthKitManager {
    /// 这段时间的所有心率样本（任何来源：紫律手表、Apple Watch 体能训练、心率带…）
    func heartRateSamples(start: Date, end: Date) async -> [HeartRateSample] {
        guard isAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-30), end: end)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: predicate)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let bpm = HKUnit.count().unitDivided(by: .minute())
        guard let list = try? await d.result(for: store) else { return [] }
        return list.map { HeartRateSample(time: $0.startDate, bpm: $0.quantity.doubleValue(for: bpm)) }
    }

    /// 近 days 天「健康」静息心率的中位数（不足 3 天为 nil）；同时更新缓存
    @discardableResult
    func refreshRestingHeartRate(days: Int = 30) async -> Double? {
        guard isAvailable else { return HeartRateSettings.healthResting }
        let predicate = HKQuery.predicateForSamples(withStart: Date.now.addingTimeInterval(-Double(days) * 86400), end: .now)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.restingHeartRate), predicate: predicate)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let bpm = HKUnit.count().unitDivided(by: .minute())
        guard let list = try? await d.result(for: store) else { return HeartRateSettings.healthResting }
        let m = HeartRateSettings.median(list.map { $0.quantity.doubleValue(for: bpm) })
        if let m { HeartRateSettings.healthResting = m }
        return m ?? HeartRateSettings.healthResting
    }
}

// MARK: - 存在运动记录上

extension WorkoutRecord {
    var heartRateZones: HeartRateZoneSummary? {
        get { heartRateZoneData.flatMap { try? JSONDecoder().decode(HeartRateZoneSummary.self, from: $0) } }
        set { heartRateZoneData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var endDate: Date { date.addingTimeInterval(durationMinutes * 60) }

    /// 手动改了消耗 / 恢复 MET 计算 / 晚到的手表实测替换后：消耗不再是按心率估算的
    func markEnergyNotFromHeartRate() {
        guard var z = heartRateZones, z.energyFromHeartRate == true else { return }
        z.energyFromHeartRate = nil
        heartRateZones = z
    }
}

// MARK: - 生成、补算

@MainActor
enum HeartRateAnalysis {
    /// 两份结果选哪个：「健康」样本优先（来源最全、可补算），实时心率明显覆盖更多时用实时的
    static func pick(health: HeartRateZoneSummary?, live: HeartRateZoneSummary?) -> HeartRateZoneSummary? {
        if let h = health, (live?.coveredSeconds ?? 0) <= h.coveredSeconds / 0.9 { return h }
        return live ?? health
    }

    /// 这段时间的心率区间：「健康」里的心率样本 + 训练中实时收到的心率（uid）
    static func zones(start: Date, end: Date, uid: String?, profile: UserProfile, health: HealthKitManager,
                      samples override: [HeartRateSample]? = nil) async -> HeartRateZoneSummary? {
        guard !TutorialCenter.isActive || override != nil else { return nil }
        await health.refreshRestingHeartRate()
        let model = HeartRateSettings.model(profile: profile)
        let hk: [HeartRateSample]
        if let override { hk = override } else { hk = await health.heartRateSamples(start: start, end: end) }
        let live = uid.map { HeartRateLiveBuffer.shared.samples(for: $0) } ?? []
        return pick(health: HeartRateZoneSummary.compute(samples: hk, start: start, end: end, model: model, source: .health),
                    live: HeartRateZoneSummary.compute(samples: live, start: start, end: end, model: model, source: .live))
    }

    /// 没有设备实测消耗时按心率估算的消耗（不够用为 nil）
    static func energyFallback(_ z: HeartRateZoneSummary?, measured: Bool, body: BodyMetrics) -> Double? {
        guard !measured, let z else { return nil }
        return HeartRateEnergy.kcal(z, body: body)
    }

    /// 打开记录时补算：没有区间数据，或现在的数据只来自实时心率 / 覆盖不全（「健康」后来同步到了更全的）。
    /// 只更新区间，不改消耗
    @discardableResult
    static func backfillIfNeeded(_ record: WorkoutRecord, profile: UserProfile, health: HealthKitManager) async -> HeartRateZoneSummary? {
        guard !TutorialCenter.isActive, record.durationMinutes >= 1 else { return nil }
        let old = record.heartRateZones
        if let z = old, z.source != .live, z.coverage >= 0.8 { return z }
        guard var z = await zones(start: record.date, end: record.endDate, uid: nil, profile: profile, health: health) else { return old }
        if let old, old.coveredSeconds >= z.coveredSeconds * 0.95 { return old }
        z.energyFromHeartRate = old?.energyFromHeartRate
        record.heartRateZones = z
        return z
    }

    /// 采用 Keytel 消耗：写到记录（「消耗来源」行写进备注；之后手表结果晚到仍可替换）
    static func apply(kcal: Double, zones: inout HeartRateZoneSummary, to record: WorkoutRecord, body: BodyMetrics) {
        record.calories = kcal.rounded()
        record.met = kcal / max(record.durationMinutes, 1) * 60 / max(CalorieCalculator.bmr(body) / 24, 1)
        record.caloriesEdited = true
        zones.energyFromHeartRate = true
        let lines = record.note.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix(SessionStore.sourcePrefix) }
        record.note = (lines + [sourceLine(zones)]).joined(separator: "\n")
    }

    static func sourceLine(_ z: HeartRateZoneSummary) -> String {
        SessionStore.sourcePrefix + HeartRateEnergy.sourceText + "，平均心率 \(Int(z.averageHR.rounded()))"
    }
}

// MARK: - 解读

/// 训练类型（解读用）
enum HeartRateWorkoutKind: Equatable {
    case strength, cardio, hiit

    static func of(category: ExerciseCategory, names: [String]) -> HeartRateWorkoutKind {
        if names.contains(where: { $0.localizedCaseInsensitiveContains("HIIT") || $0.contains("间歇") || $0.localizedCaseInsensitiveContains("Tabata") }) {
            return .hiit
        }
        return category == .strength ? .strength : .cardio
    }
}

/// 心率区间的通俗解读（中性措辞，只描述数据和常见做法，不下诊断）
enum HeartRateInsight {
    static let zoneNames = ["区间以下", "Z1 热身", "Z2 有氧基础", "Z3 有氧", "Z4 乳酸阈", "Z5 最大强度"]

    static func minutes(_ s: Double) -> String {
        let m = s / 60
        return m >= 10 ? "\(Int(m.rounded())) 分钟" : (m >= 1 ? String(format: "%.1f 分钟", m) : "\(Int(s.rounded())) 秒")
    }

    static func lines(_ z: HeartRateZoneSummary, kind: HeartRateWorkoutKind, anchors: [Date] = []) -> [String] {
        var out: [String] = []
        let pct = { (r: ClosedRange<Int>) in z.coveredSeconds > 0 ? Int((z.seconds(inZones: r) / z.coveredSeconds * 100).rounded()) : 0 }
        let avgPct = Int((z.model.fraction(of: z.averageHR) * 100).rounded())
        let unit = z.method == .reserve ? "心率储备" : "最大心率"
        switch kind {
        case .strength:
            out.append("平均强度约为\(unit)的 \(avgPct)%（\(zoneNames[z.model.zone(of: z.averageHR)])）。"
                       + (avgPct < 60 ? "力量训练的心率随组和休息起伏，平均偏低是正常的。" : "对力量训练来说整体强度偏高，组间休息较短时常见。"))
            let drops = z.recoveryDrops(anchors: anchors)
            if drops.count >= 2 {
                let med = drops.sorted()[drops.count / 2]
                out.append("做完一组后 1 分钟心率平均下降约 \(Int(med.rounded())) 次（\(drops.count) 次用力段的中位数）。"
                           + (med >= 20 ? "恢复得比较快。" : (med >= 12 ? "恢复速度一般。" : "下降不多，若想下一组状态更好，可以把组间休息稍微拉长。")))
            }
            if z.seconds(inZones: 4...5) >= 5 * 60 {
                out.append("Z4 以上共 \(minutes(z.seconds(inZones: 4...5)))：组数多、休息短或大重量复合动作时常见。")
            }
        case .cardio:
            let z2 = z.seconds(inZones: 2...2), z23 = z.seconds(inZones: 2...3), z45 = z.seconds(inZones: 4...5)
            out.append("Z2（有氧基础，常说的「燃脂区」）\(minutes(z2))，占 \(pct(2...2))%；Z2–Z3 共 \(pct(2...3))%。")
            if z45 > 0 { out.append("Z4–Z5 共 \(minutes(z45))（\(pct(4...5))%）：属于阈值 / 高强度部分。") }
            if z.dominantZone <= 1 {
                out.append("大部分时间低于 Z2；想练有氧基础，可以把配速或阻力稍微提高一点。")
            } else if z23 / max(z.coveredSeconds, 1) >= 0.6 {
                out.append("大部分时间在有氧区间，适合打有氧基础。")
            } else if z45 / max(z.coveredSeconds, 1) >= 0.4 {
                out.append("这次强度偏高，更接近阈值训练；如果原本想做轻松有氧，可以放慢一些。")
            }
        case .hiit:
            let z5 = z.seconds(inZones: 5...5), z45 = z.seconds(inZones: 4...5)
            out.append("Z4–Z5 共 \(minutes(z45))，其中 Z5 \(minutes(z5))。HIIT 的冲刺段通常会进入 Z4–Z5。")
            if z45 < 60 { out.append("高强度时间较少：冲刺段可以再用力一些，或者心率还没升上去就进入了休息。") }
            let drops = z.recoveryDrops(anchors: anchors)
            if drops.count >= 2 {
                let med = drops.sorted()[drops.count / 2]
                out.append("间歇后 1 分钟心率平均下降约 \(Int(med.rounded())) 次。")
            }
        }
        if z.maxObservedHR > z.maxHR + 3 {
            out.append("最高心率 \(Int(z.maxObservedHR)) 超过了设置的最大心率 \(Int(z.maxHR))：可以在 设置 → 训练 → 心率区间 里把最大心率调高。")
        }
        if z.coverage < 0.7 {
            out.append("心率只覆盖了训练时长的 \(Int((z.coverage * 100).rounded()))%，结果仅供参考。")
        }
        return out
    }
}

// MARK: - 每周 / 每月合计

struct HeartRatePeriodTotal: Identifiable, Equatable {
    var id: Date { start }
    var start: Date
    var zoneSeconds: [Double]
    var moderateSeconds: Double
    var vigorousSeconds: Double
    var workouts: Int

    var z2Minutes: Double { zoneSeconds[2] / 60 }
    var z45Minutes: Double { (zoneSeconds[4] + zoneSeconds[5]) / 60 }
    var equivalentMinutes: Double { WHOActivity.equivalentMinutes(moderateSeconds: moderateSeconds, vigorousSeconds: vigorousSeconds) }
}

enum HeartRateTotals {
    /// 按周（周一开始）或按月合计最近 count 个时段（旧 → 新）
    static func periods(_ records: [(date: Date, zones: HeartRateZoneSummary)], component: Calendar.Component = .weekOfYear,
                        count: Int = 8, now: Date = .now, cal: Calendar = .mondayFirst) -> [HeartRatePeriodTotal] {
        guard let current = cal.dateInterval(of: component, for: now)?.start else { return [] }
        return (0..<count).reversed().compactMap { k -> HeartRatePeriodTotal? in
            guard let s = cal.date(byAdding: component, value: -k, to: current),
                  let e = cal.date(byAdding: component, value: 1, to: s) else { return nil }
            let inside = records.filter { $0.date >= s && $0.date < e }.map(\.zones)
            let t = inside.totals
            return HeartRatePeriodTotal(start: s, zoneSeconds: t.zones, moderateSeconds: t.moderate, vigorousSeconds: t.vigorous,
                                        workouts: inside.count)
        }
    }

    @MainActor static func periods(records: [WorkoutRecord], component: Calendar.Component = .weekOfYear, count: Int = 8,
                                   now: Date = .now) -> [HeartRatePeriodTotal] {
        periods(records.compactMap { r in r.heartRateZones.map { (r.date, $0) } }, component: component, count: count, now: now)
    }

    /// WHO 周目标的通俗说明
    static func whoText(_ w: HeartRatePeriodTotal) -> String {
        let eq = Int(w.equivalentMinutes.rounded())
        let base = "中等强度 \(Int((w.moderateSeconds / 60).rounded())) 分钟 + 高强度 \(Int((w.vigorousSeconds / 60).rounded())) 分钟 ≈ 中等强度 \(eq) 分钟"
        if eq >= 300 { return base + "，已超过 WHO 建议的 150–300 分钟。" }
        if eq >= 150 { return base + "，在 WHO 建议的 150–300 分钟之内。" }
        return base + "；WHO 建议每周 150–300 分钟（1 分钟高强度算 2 分钟中等），还差约 \(150 - eq) 分钟。"
    }
}
