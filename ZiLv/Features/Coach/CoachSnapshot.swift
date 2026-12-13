import Foundation
import SwiftData
import CryptoKit

// 智能建议发送给大模型的统计摘要。纯本地计算，不联网。
// 只包含聚合后的数字：没有姓名、照片、备注、食物名称、位置，也没有具体日期（只有「第几周」这类相对位置）。

struct CoachSnapshot: Codable, Equatable {
    struct Profile: Codable, Equatable {
        var sex: String
        /// 年龄段，如 "25-29"
        var ageRange: String
        var heightCm: Int
        var goal: String
        var experience: String
        var plannedDaysPerWeek: Int
        var dietMode: String
        var targetWeightKg: Double
        /// 计划每周体重变化（kg）；不按速度计算的目的为 nil
        var weeklyRateKg: Double?
    }

    struct Lift: Codable, Equatable {
        var exercise: String
        var sessions: Int
        /// 估算 1RM（kg）：时段内第一次、最后一次、最好
        var firstE1RM: Double
        var lastE1RM: Double
        var bestE1RM: Double
        /// 按时间分桶的最好估算 1RM（最多 8 个点，旧 → 新）
        var trend: [Double]
        /// 距离最近一次估算 1RM 提高过去了几周
        var weeksSinceProgress: Int
        /// 左右记录方式（最近一次；双侧为 nil）。双手各一个 / 交替的重量和估算 1RM 按每手，交替 / 逐边按每侧
        var sideMode: String? = nil
    }

    struct Cardio: Codable, Equatable {
        var sessions: Int
        var minutes: Int
        var kcal: Int
        var distanceKm: Double
        var outdoorSessions: Int
        var ascentM: Int
    }

    /// 带心率的训练的心率区间（HeartRateZoneSummary 汇总；没有心率数据时整个为 nil）
    struct HeartRate: Codable, Equatable {
        /// 有心率数据的训练次数
        var sessions: Int
        /// 区间方法：心率储备法 / 最大心率百分比
        var method: String
        /// 平均每周各区间分钟数 [Z1, Z2, Z3, Z4, Z5]
        var weeklyZoneMinutes: [Int]
        /// 平均每周 ACSM 中等 / 高强度分钟数，与 WHO 中等强度当量（中等 + 2 × 高强度；建议 150–300）
        var weeklyModerateMinutes: Int
        var weeklyVigorousMinutes: Int
        var weeklyWHOEquivalentMinutes: Int
        /// 力量训练 / 有氧的平均心率（占心率储备或最大心率的 %）
        var strengthAvgIntensityPct: Int?
        var cardioAvgIntensityPct: Int?
    }

    struct Training: Codable, Equatable {
        var sessions: Int
        var strengthSessions: Int
        var trainingDays: Int
        var daysPerWeek: Double
        /// 实际每周训练天数 ÷ 计划天数（%）
        var adherencePct: Int?
        /// 时段内最长连续不训练天数
        var longestGapDays: Int?
        /// 各部位平均每周正式组数（热身组不计）
        var weeklySetsByPart: [String: Double]
        /// 各部位平均每周容量（kg；单侧动作两侧都算）
        var weeklyVolumeKgByPart: [String: Int]
        var lifts: [Lift]
        /// 3 周以上没有进步的动作（至少练了 3 次）
        var stalls: [String]
        var avgRIR: Double?
        var cardio: Cardio
        var heartRate: HeartRate? = nil
    }

    struct Diet: Codable, Equatable {
        /// 统计的天数（不含今天）
        var days: Int
        var loggedDays: Int
        /// 记录完整（≥ 800 千卡）的天数占比
        var completenessPct: Int
        var avgKcal: Int?
        var avgTargetKcal: Int?
        var kcalOnTargetPct: Int?
        var kcalOverPct: Int?
        var kcalUnderPct: Int?
        var proteinGPerKg: Double?
        var proteinTargetGPerKg: Double?
        /// 蛋白质达到目标 90% 的天数占比
        var proteinOnTargetPct: Int?
        /// 热量占比：蛋白 / 碳水 / 脂肪（%）
        var macroSplitPct: [String: Int]?
        var mealsPerDay: Double?
        /// 饮食模式的执行率（%）与规则说明
        var modeAdherencePct: Int?
        var modeRule: String?
    }

    struct Body: Codable, Equatable {
        var weighIns: Int
        /// 平滑后的体重（kg）
        var startKg: Double?
        var endKg: Double?
        var changeKgPerWeek: Double?
        /// 平滑体重分桶（最多 8 个点）
        var trend: [Double]?
        var bodyFatStart: Double?
        var bodyFatEnd: Double?
        /// 围度（cm）：[时段内第一次, 最后一次]
        var measurementsCm: [String: [Double]]?
    }

    struct BarPath: Codable, Equatable {
        var exercise: String
        var sessions: Int
        /// 平均向心速度（m/s，只算已标定的）
        var meanVelocity: Double?
        var velocityLossPct: Double?
    }

    struct Cycle: Codable, Equatable {
        var currentPhase: String?
        var avgCycleLength: Int
        /// 各阶段的训练次数
        var sessionsByPhase: [String: Int]
    }

    var period: String
    var days: Int
    var profile: Profile
    var training: Training
    var diet: Diet
    var body: Body
    var barPath: [BarPath]?
    var cycle: Cycle?

    var isEmpty: Bool { training.sessions == 0 && training.cardio.sessions == 0 && diet.loggedDays == 0 && body.weighIns == 0 }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    var json: String { String(data: (try? Self.encoder.encode(self)) ?? Data(), encoding: .utf8) ?? "{}" }

    var hash: String {
        SHA256.hash(data: Data(json.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 输入（与 SwiftData 解耦，便于测试）

struct CoachInputs {
    struct ProfileInfo {
        var sex: Sex
        var age: Int
        var heightCm: Double
        var weightKg: Double
        var targetWeightKg: Double
        var goal: FitnessGoal
        var experience: ExperienceLevel
        var plannedDaysPerWeek: Int
        var dietMode: DietMode
        var weeklyRateKg: Double
    }
    struct Session { var date: Date; var exercises: [SessionExercise] }
    struct Record {
        var date: Date
        var category: ExerciseCategory
        var minutes: Double
        var kcal: Double
        var distanceKm: Double
        var ascentM: Double
        var outdoor: Bool
        var fromSession: Bool
        var zones: HeartRateZoneSummary? = nil
    }
    struct Food { var date: Date; var meal: MealType; var kcal, protein, carbs, fat: Double }
    struct Weight { var date: Date; var kg: Double; var bodyFat: Double }
    struct Measurement { var date: Date; var values: [String: Double] }
    struct BarPathRun { var date: Date; var exercise: String; var meanVelocity: Double; var lossPct: Double }
    struct CycleInfo { var phase: (Date) -> CyclePhase?; var currentPhase: CyclePhase?; var avgCycleLength: Int }
    /// 饮食模式执行情况的判断（按天）：返回 nil = 这天不判断
    struct ModeCheck { var rule: String; var dayOK: (_ day: Date, _ foods: [Food]) -> Bool? }

    var profile: ProfileInfo
    var sessions: [Session] = []
    var records: [Record] = []
    var foods: [Food] = []
    var weights: [Weight] = []
    var measurements: [Measurement] = []
    var barPaths: [BarPathRun] = []
    var cycle: CycleInfo? = nil
    var modeCheck: ModeCheck? = nil
    /// 某天的饮食目标
    var target: (Date) -> MacroTargets
}

// MARK: - 聚合

enum CoachAggregator {
    static let maxLifts = 6
    static let buckets = 8

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
    static func round05(_ x: Double) -> Double { (x * 2).rounded() / 2 }
    static func pct(_ a: Int, _ b: Int) -> Int? { b > 0 ? Int((Double(a) / Double(b) * 100).rounded()) : nil }

    /// 时段起点（含）：今天往前 days-1 天的零点；不早于最早一条记录那天（刚开始用的人，近一年 = 有记录以来，
    /// 否则执行率、记录完整度会被还没开始用的日子拉低）
    static func start(_ period: CoachPeriod, inputs i: CoachInputs, now: Date, cal: Calendar = .current) -> Date {
        let today = cal.startOfDay(for: now)
        let dates = i.sessions.map(\.date) + i.records.map(\.date) + i.foods.map(\.date) + i.weights.map(\.date)
        let first = cal.startOfDay(for: dates.filter { $0 <= now }.min() ?? today)
        guard let d = period.days else { return first }
        return max(first, cal.date(byAdding: .day, value: -(d - 1), to: today) ?? today)
    }

    static func snapshot(_ period: CoachPeriod, inputs i: CoachInputs, now: Date = .now, cal: Calendar = .current) -> CoachSnapshot {
        let start = start(period, inputs: i, now: now, cal: cal)
        let days = max(1, (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: now)).day ?? 0) + 1)
        let weeks = max(1, Double(days) / 7)
        let inRange: (Date) -> Bool = { $0 >= start && $0 <= now }
        let p = i.profile
        let ageLow = p.age / 5 * 5
        let profile = CoachSnapshot.Profile(
            sex: p.sex.title, ageRange: "\(ageLow)-\(ageLow + 4)", heightCm: Int(p.heightCm.rounded()),
            goal: p.goal.title, experience: p.experience.title, plannedDaysPerWeek: p.plannedDaysPerWeek,
            dietMode: p.dietMode.title, targetWeightKg: round1(p.targetWeightKg),
            weeklyRateKg: p.goal.rateOptions.isEmpty ? nil : p.weeklyRateKg)

        let sessions = i.sessions.filter { inRange($0.date) && $0.exercises.contains { !$0.doneSets.isEmpty } }.sorted { $0.date < $1.date }
        let records = i.records.filter { inRange($0.date) }
        let training = trainingStats(sessions: sessions, allSessions: i.sessions.filter { $0.date <= now },
                                     records: records, plannedDays: p.plannedDaysPerWeek,
                                     start: start, days: days, weeks: weeks, now: now, cal: cal)
        let diet = dietStats(i, start: start, now: now, weightKg: p.weightKg, cal: cal)
        let body = bodyStats(i, start: start, now: now, targetKg: p.targetWeightKg, cal: cal)

        let bars = Dictionary(grouping: i.barPaths.filter { inRange($0.date) }, by: \.exercise)
            .map { name, runs -> CoachSnapshot.BarPath in
                let v = runs.map(\.meanVelocity).filter { $0 > 0 }
                let l = runs.map(\.lossPct).filter { $0 > 0 }
                return .init(exercise: name, sessions: runs.count,
                             meanVelocity: v.isEmpty ? nil : (v.reduce(0, +) / Double(v.count) * 100).rounded() / 100,
                             velocityLossPct: l.isEmpty ? nil : round1(l.reduce(0, +) / Double(l.count)))
            }
            .sorted { $0.sessions > $1.sessions }.prefix(4).map { $0 }

        var cycle: CoachSnapshot.Cycle?
        if let c = i.cycle {
            var byPhase: [String: Int] = [:]
            for s in sessions { if let ph = c.phase(s.date) { byPhase[ph.title, default: 0] += 1 } }
            cycle = .init(currentPhase: c.currentPhase?.title, avgCycleLength: c.avgCycleLength, sessionsByPhase: byPhase)
        }

        return CoachSnapshot(period: period.title, days: days, profile: profile, training: training, diet: diet, body: body,
                             barPath: bars.isEmpty ? nil : bars, cycle: cycle)
    }

    // MARK: 训练

    static func trainingStats(sessions: [CoachInputs.Session], allSessions: [CoachInputs.Session], records: [CoachInputs.Record],
                              plannedDays: Int, start: Date, days: Int, weeks: Double, now: Date, cal: Calendar) -> CoachSnapshot.Training {
        var sets: [BodyPart: Int] = [:]
        var volume: [BodyPart: Double] = [:]
        var rirs: [Int] = []
        for s in sessions {
            for e in s.exercises {
                guard let part = ExerciseLibrary.named(e.name)?.bodyPart, part.isStrength else { continue }
                let working = e.sets.filter { $0.done && $0.kind != .warmup }
                sets[part, default: 0] += working.count
                volume[part, default: 0] += e.volume
                rirs += working.compactMap(\.rir)
            }
        }
        let trainingDaySet = Set(sessions.map { cal.startOfDay(for: $0.date) }
                                 + records.filter { $0.category != .daily }.map { cal.startOfDay(for: $0.date) })
        let daysPerWeek = round1(Double(trainingDaySet.count) / weeks)

        // 最长不训练天数（从时段开始到今天）
        var gap: Int?
        if !trainingDaySet.isEmpty {
            let sorted = ([cal.startOfDay(for: start).adding(days: -1)] + trainingDaySet.sorted() + [cal.startOfDay(for: now).adding(days: 1)])
            gap = zip(sorted, sorted.dropFirst()).map { (cal.dateComponents([.day], from: $0, to: $1).day ?? 1) - 1 }.max()
        }

        let lifts = liftStats(sessions: sessions, allSessions: allSessions, start: start, days: days, now: now, cal: cal)
        let cardioRecords = records.filter { $0.category == .cardio }
        let cardio = CoachSnapshot.Cardio(
            sessions: cardioRecords.count,
            minutes: Int(cardioRecords.reduce(0) { $0 + $1.minutes }.rounded()),
            kcal: Int(cardioRecords.reduce(0) { $0 + $1.kcal }.rounded()),
            distanceKm: round1(cardioRecords.reduce(0) { $0 + $1.distanceKm }),
            outdoorSessions: records.filter(\.outdoor).count,
            ascentM: Int(records.reduce(0) { $0 + $1.ascentM }.rounded()))
        let standaloneSessions = records.filter { !$0.fromSession && $0.category != .daily }.count

        return CoachSnapshot.Training(
            sessions: sessions.count + standaloneSessions,
            strengthSessions: sessions.filter { $0.exercises.contains { e in ExerciseLibrary.named(e.name)?.bodyPart.isStrength == true && !e.doneSets.isEmpty } }.count,
            trainingDays: trainingDaySet.count,
            daysPerWeek: daysPerWeek,
            adherencePct: plannedDays > 0 ? Int((daysPerWeek / Double(plannedDays) * 100).rounded()) : nil,
            longestGapDays: gap,
            weeklySetsByPart: Dictionary(uniqueKeysWithValues: sets.map { ($0.key.title, round1(Double($0.value) / weeks)) }),
            weeklyVolumeKgByPart: Dictionary(uniqueKeysWithValues: volume.filter { $0.value > 0 }.map { ($0.key.title, Int(($0.value / weeks).rounded())) }),
            lifts: lifts,
            stalls: lifts.filter { $0.sessions >= 3 && $0.weeksSinceProgress >= 3 }.map(\.exercise),
            avgRIR: rirs.isEmpty ? nil : round1(Double(rirs.reduce(0, +)) / Double(rirs.count)),
            cardio: cardio,
            heartRate: heartRateStats(records: records, weeks: weeks))
    }

    /// 心率区间汇总（只用有心率数据的记录）
    static func heartRateStats(records: [CoachInputs.Record], weeks: Double) -> CoachSnapshot.HeartRate? {
        let withHR = records.filter { $0.zones != nil }
        guard !withHR.isEmpty else { return nil }
        let zs = withHR.compactMap(\.zones)
        let t = zs.totals
        let perWeek = { (s: Double) in Int((s / 60 / weeks).rounded()) }
        func avgPct(_ list: [HeartRateZoneSummary]) -> Int? {
            let cov = list.reduce(0) { $0 + $1.coveredSeconds }
            guard cov > 0 else { return nil }
            return Int((list.reduce(0) { $0 + $1.model.fraction(of: $1.averageHR) * $1.coveredSeconds } / cov * 100).rounded())
        }
        let methods = Set(zs.map(\.method))
        return .init(sessions: withHR.count,
                     method: methods.count == 1 ? methods.first!.title : "混合",
                     weeklyZoneMinutes: (1...5).map { perWeek(t.zones[$0]) },
                     weeklyModerateMinutes: perWeek(t.moderate), weeklyVigorousMinutes: perWeek(t.vigorous),
                     weeklyWHOEquivalentMinutes: Int((WHOActivity.equivalentMinutes(moderateSeconds: t.moderate, vigorousSeconds: t.vigorous) / weeks).rounded()),
                     strengthAvgIntensityPct: avgPct(withHR.filter { $0.category == .strength }.compactMap(\.zones)),
                     cardioAvgIntensityPct: avgPct(withHR.filter { $0.category != .strength }.compactMap(\.zones)))
    }

    /// 主要动作（只统计动作库里的负重动作，不发送用户自建的动作名）
    static func liftStats(sessions: [CoachInputs.Session], allSessions: [CoachInputs.Session], start: Date, days: Int,
                          now: Date, cal: Calendar) -> [CoachSnapshot.Lift] {
        func best(_ e: SessionExercise) -> Double {
            TrainingScheme.e1RM(e.sets.filter { $0.done && $0.kind != .warmup }.flatMap(\.sidePairs).filter { $0.weight > 0 && $0.reps > 0 })
        }
        func eligible(_ e: SessionExercise) -> Bool {
            guard e.recordType == .weightReps, let ex = ExerciseLibrary.named(e.name) else { return false }
            return !ex.isCustom && ex.isStrength
        }
        var perLift: [String: [(Date, Double)]] = [:]
        for s in sessions {
            for e in s.exercises where eligible(e) {
                let rm = best(e)
                if rm > 0 { perLift[e.baseName, default: []].append((s.date, rm)) }
            }
        }
        let bucketDays = max(1, Int((Double(days) / Double(buckets)).rounded(.up)))
        return perLift.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(maxLifts).map { name, points in
                // 最近一次进步：用全部历史（时段之前的最好成绩也算），时段内第一次超过以往最好的那天
                var running = 0.0
                var lastProgress: Date?
                for s in allSessions.sorted(by: { $0.date < $1.date }) {
                    for e in s.exercises where eligible(e) && e.baseName == name {
                        let rm = best(e)
                        if rm > running + 0.25 { running = rm; lastProgress = s.date }
                    }
                }
                var trend: [Int: Double] = [:]
                for (d, rm) in points {
                    let b = (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: d)).day ?? 0) / bucketDays
                    trend[b] = max(trend[b] ?? 0, rm)
                }
                let weeksSince = lastProgress.map { (cal.dateComponents([.day], from: $0, to: now).day ?? 0) / 7 } ?? 0
                let mode = sessions.sorted { $0.date > $1.date }.lazy.flatMap(\.exercises).first { eligible($0) && $0.baseName == name }?.sideMode
                return CoachSnapshot.Lift(exercise: name, sessions: points.count,
                                          firstE1RM: round05(points.first!.1), lastE1RM: round05(points.last!.1),
                                          bestE1RM: round05(points.map(\.1).max()!),
                                          trend: trend.keys.sorted().map { round05(trend[$0]!) },
                                          weeksSinceProgress: weeksSince,
                                          sideMode: mode.flatMap { $0 == .bilateral ? nil : $0.shortTitle + ($0.perHand ? "（重量按每手）" : "（按每侧）") })
            }
    }

    // MARK: 饮食

    static func dietStats(_ i: CoachInputs, start: Date, now: Date, weightKg: Double, cal: Calendar) -> CoachSnapshot.Diet {
        let today = cal.startOfDay(for: now)
        let foods = i.foods.filter { $0.date >= start && $0.date < today }   // 今天还没吃完，不计
        let elapsed = max(0, cal.dateComponents([.day], from: start, to: today).day ?? 0)
        let byDay = Dictionary(grouping: foods) { cal.startOfDay(for: $0.date) }
        let complete = byDay.filter { $0.value.reduce(0) { $0 + $1.kcal } >= 800 }
        var out = CoachSnapshot.Diet(days: elapsed, loggedDays: byDay.count,
                                     completenessPct: pct(complete.count, elapsed) ?? 0)
        guard !complete.isEmpty else { return out }
        let n = Double(complete.count)
        var kcal = 0.0, p = 0.0, c = 0.0, f = 0.0, target = 0.0, targetP = 0.0
        var on = 0, over = 0, under = 0, proteinOK = 0, meals = 0
        for (day, list) in complete {
            let k = list.reduce(0) { $0 + $1.kcal }, pr = list.reduce(0) { $0 + $1.protein }
            kcal += k; p += pr
            c += list.reduce(0) { $0 + $1.carbs }; f += list.reduce(0) { $0 + $1.fat }
            let t = i.target(day)
            target += t.calories; targetP += t.protein
            if t.calories > 0 {
                let r = k / t.calories
                if r > 1.1 { over += 1 } else if r < 0.9 { under += 1 } else { on += 1 }
            }
            if t.protein > 0, pr >= t.protein * 0.9 { proteinOK += 1 }
            meals += Set(list.map(\.meal)).count
        }
        out.avgKcal = Int((kcal / n).rounded())
        out.avgTargetKcal = Int((target / n).rounded())
        out.kcalOnTargetPct = pct(on, complete.count)
        out.kcalOverPct = pct(over, complete.count)
        out.kcalUnderPct = pct(under, complete.count)
        if weightKg > 0 {
            out.proteinGPerKg = round1(p / n / weightKg)
            out.proteinTargetGPerKg = round1(targetP / n / weightKg)
        }
        out.proteinOnTargetPct = pct(proteinOK, complete.count)
        let macroKcal = p * 4 + c * 4 + f * 9
        if macroKcal > 0 {
            out.macroSplitPct = ["蛋白": Int((p * 4 / macroKcal * 100).rounded()), "碳水": Int((c * 4 / macroKcal * 100).rounded()),
                                 "脂肪": Int((f * 9 / macroKcal * 100).rounded())]
        }
        out.mealsPerDay = round1(Double(meals) / n)
        if let m = i.modeCheck {
            let judged = complete.compactMap { m.dayOK($0.key, $0.value) }
            out.modeRule = m.rule
            out.modeAdherencePct = pct(judged.filter { $0 }.count, judged.count)
        }
        return out
    }

    // MARK: 身体

    static func bodyStats(_ i: CoachInputs, start: Date, now: Date, targetKg: Double, cal: Calendar) -> CoachSnapshot.Body {
        let w = i.weights.filter { $0.date >= start && $0.date <= now && $0.kg > 0 }.sorted { $0.date < $1.date }
        var out = CoachSnapshot.Body(weighIns: w.count)
        let smooth = WeightTrend.smoothed(w.map { ($0.date, $0.kg) })
        if let a = smooth.first, let b = smooth.last {
            out.startKg = round1(a.trend)
            out.endKg = round1(b.trend)
            let span = cal.dateComponents([.day], from: a.date, to: b.date).day ?? 0
            if span >= 7 { out.changeKgPerWeek = (((b.trend - a.trend) / Double(span) * 7) * 100).rounded() / 100 }
            if smooth.count > 2 {
                let step = max(1, Int((Double(smooth.count) / Double(buckets)).rounded(.up)))
                var pts = stride(from: 0, to: smooth.count, by: step).map { round1(smooth[$0].trend) }
                if (smooth.count - 1) % step != 0 { pts.append(round1(b.trend)) }
                out.trend = pts
            }
        }
        let bf = w.filter { $0.bodyFat > 0 }
        out.bodyFatStart = bf.first.map { round1($0.bodyFat) }
        out.bodyFatEnd = bf.count > 1 ? bf.last.map { round1($0.bodyFat) } : nil
        let m = i.measurements.filter { $0.date >= start && $0.date <= now }.sorted { $0.date < $1.date }
        var meas: [String: [Double]] = [:]
        for key in Set(m.flatMap(\.values.keys)) {
            let vals = m.compactMap { $0.values[key] }.filter { $0 > 0 }
            if let a = vals.first, let b = vals.last { meas[key] = [round1(a), round1(b)] }
        }
        out.measurementsCm = meas.isEmpty ? nil : meas
        return out
    }
}

// MARK: - 从 SwiftData 读取

extension CoachInputs {
    /// 读取本机数据。includeCycle：用户在智能建议里打开了「包含经期阶段」且经期功能开启
    @MainActor
    static func load(_ ctx: ModelContext, profile p: UserProfile, includeCycle: Bool) -> CoachInputs {
        let sessions = ((try? ctx.fetch(FetchDescriptor<WorkoutSession>())) ?? []).filter { !$0.isActive }
            .map { Session(date: $0.startedAt, exercises: $0.exercises) }
        let records = ((try? ctx.fetch(FetchDescriptor<WorkoutRecord>())) ?? []).map {
            Record(date: $0.date, category: $0.category, minutes: $0.durationMinutes, kcal: $0.calories,
                   distanceKm: $0.distanceKm, ascentM: $0.ascentM, outdoor: $0.trackData != nil, fromSession: $0.sessionUID != nil,
                   zones: $0.heartRateZones)
        }
        let foods = ((try? ctx.fetch(FetchDescriptor<FoodEntry>())) ?? []).map {
            Food(date: $0.date, meal: $0.meal, kcal: $0.calories, protein: $0.protein, carbs: $0.carbs, fat: $0.fat)
        }
        let weights = ((try? ctx.fetch(FetchDescriptor<WeightRecord>())) ?? []).map {
            Weight(date: $0.date, kg: $0.weightKg, bodyFat: $0.bodyFatPercent)
        }
        let measurements = ((try? ctx.fetch(FetchDescriptor<BodyMeasurement>())) ?? []).map { m in
            Measurement(date: m.date, values: Dictionary(uniqueKeysWithValues: BodyMeasurement.fields.compactMap { f in
                m[keyPath: f.key] > 0 ? (f.title, m[keyPath: f.key]) : nil
            }))
        }
        let bars = ((try? ctx.fetch(FetchDescriptor<BarPathSession>())) ?? []).map {
            BarPathRun(date: $0.date, exercise: ExerciseLibrary.named($0.exerciseName).flatMap { $0.isCustom ? nil : $0.name } ?? "其他",
                       meanVelocity: $0.meanVelocity, lossPct: $0.velocityLossPercent)
        }
        var cycle: CycleInfo?
        if includeCycle, CycleSettings.isEnabled(for: p) {
            let days = (try? ctx.fetch(FetchDescriptor<PeriodDay>())) ?? []
            let pred = CyclePredictor(flowDays: days.map { ($0.date, $0.flow) })
            cycle = CycleInfo(phase: { pred.phase(on: $0) }, currentPhase: pred.phase(on: .now), avgCycleLength: pred.averageCycleLength)
        }
        let settings = DietPlanner.settings(for: p)
        var check: ModeCheck?
        switch settings.mode {
        case .timeRestricted:
            check = ModeCheck(rule: "进食窗口 \(Int(settings.fasting.eatingHours)) 小时内吃完") { _, list in
                !list.contains { DietPlanner.isOutsideWindow(settings, date: $0.date) }
            }
        case .lowCarb, .keto:
            let limit = settings.mode == .keto ? settings.ketoCarbLimitG : settings.lowCarbLimitG
            check = ModeCheck(rule: "每日碳水 ≤ \(Int(limit)) g") { _, list in list.reduce(0) { $0 + $1.carbs } <= limit * 1.1 }
        case .fiveTwo, .alternateDay:
            check = ModeCheck(rule: "轻断食日热量不超过目标") { day, list in
                guard DietPlanner.isLowDay(settings, date: day) else { return nil }
                return list.reduce(0) { $0 + $1.kcal } <= DietPlanner.day(for: p, on: day).targets.calories * 1.1
            }
        default:
            break
        }
        return CoachInputs(
            profile: ProfileInfo(sex: p.sex, age: p.age, heightCm: p.heightCm, weightKg: p.weightKg, targetWeightKg: p.targetWeightKg,
                                 goal: p.goal, experience: p.experience, plannedDaysPerWeek: p.trainingDaysPerWeek,
                                 dietMode: p.effectiveDietMode, weeklyRateKg: p.weeklyRateKg),
            sessions: sessions, records: records, foods: foods, weights: weights, measurements: measurements,
            barPaths: bars, cycle: cycle, modeCheck: check,
            target: { CalorieCalculator.targets(for: p, on: $0) })
    }
}
