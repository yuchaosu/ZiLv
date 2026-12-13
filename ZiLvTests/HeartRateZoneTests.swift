import XCTest
import SwiftData
@testable import ZiLv

/// 心率区间：区间边界（心率储备 / %最大心率、Tanaka、手动覆盖）、按样本算区间时间、Keytel 消耗、消耗优先级、旧数据解码、每周合计
@MainActor
final class HeartRateZoneTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func samples(_ list: [(Double, Double)]) -> [HeartRateSample] {
        list.map { HeartRateSample(time: t0.addingTimeInterval($0.0), bpm: $0.1) }
    }

    // MARK: 区间模型

    func testTanaka() {
        XCTAssertEqual(HeartRateZoneModel.tanakaMax(age: 40), 180, accuracy: 1e-9)
        XCTAssertEqual(HeartRateZoneModel.tanakaMax(age: 20), 194, accuracy: 1e-9)
        XCTAssertEqual(HeartRateZoneModel.tanakaMax(age: 60), 166, accuracy: 1e-9)
    }

    func testReserveBoundaries() {
        // 40 岁：最大 180，静息 60 → 储备 120；50/60/70/80/90% → 120/132/144/156/168
        let m = HeartRateSettings.model(age: 40, maxOverride: nil, restingOverride: nil, healthResting: 60)
        XCTAssertEqual(m.method, .reserve)
        XCTAssertEqual(m.lowerBounds.map { Int($0.rounded()) }, [120, 132, 144, 156, 168])
        XCTAssertEqual(m.zone(of: 119), 0)
        XCTAssertEqual(m.zone(of: 120), 1)
        XCTAssertEqual(m.zone(of: 143), 2)
        XCTAssertEqual(m.zone(of: 144), 3)
        XCTAssertEqual(m.zone(of: 170), 5)
        XCTAssertEqual(m.range(2).low, 132)
        XCTAssertEqual(m.range(2).high, 143)
        XCTAssertEqual(m.range(5).high, 180)
        // ACSM：40% HRR = 108 起中等，60% = 132 起高强度
        XCTAssertEqual(m.intensityLevel(of: 107), 0)
        XCTAssertEqual(m.intensityLevel(of: 108), 1)
        XCTAssertEqual(m.intensityLevel(of: 132), 2)
    }

    func testPercentMaxWithoutResting() {
        let m = HeartRateSettings.model(age: 40, maxOverride: nil, restingOverride: nil, healthResting: nil)
        XCTAssertEqual(m.method, .percentMax)
        XCTAssertNil(m.restingHR)
        XCTAssertEqual(m.lowerBounds.map { Int($0.rounded()) }, [90, 108, 126, 144, 162])
        // ACSM %HRmax：64% = 115.2 中等，77% = 138.6 高强度
        XCTAssertEqual(m.intensityLevel(of: 115), 0)
        XCTAssertEqual(m.intensityLevel(of: 116), 1)
        XCTAssertEqual(m.intensityLevel(of: 139), 2)
    }

    func testOverrides() {
        // 手动最大 / 静息心率优先于 Tanaka 和「健康」
        let m = HeartRateSettings.model(age: 40, maxOverride: 195, restingOverride: 50, healthResting: 70)
        XCTAssertEqual(m.maxHR, 195)
        XCTAssertEqual(m.restingHR, 50)
        XCTAssertEqual(m.lowerBounds[0], 122.5, accuracy: 1e-9)
        // 只改最大心率：静息仍用「健康」
        XCTAssertEqual(HeartRateSettings.model(age: 40, maxOverride: 190, restingOverride: nil, healthResting: 58).restingHR, 58)
        // 不合理的静息心率（离最大心率太近）不用，退回 %最大心率
        XCTAssertEqual(HeartRateSettings.model(age: 40, maxOverride: 120, restingOverride: 110, healthResting: nil).method, .percentMax)
    }

    func testRestingMedian() {
        XCTAssertNil(HeartRateSettings.median([60, 62]))
        XCTAssertEqual(HeartRateSettings.median([64, 58, 60]), 60)
        XCTAssertEqual(HeartRateSettings.median([58, 60, 62, 64]), 61)
        XCTAssertEqual(HeartRateSettings.median([58, 60, 62, 300, 10]), 60, "不合理的值去掉")
    }

    // MARK: 区间时间

    private let model = HeartRateZoneModel(maxHR: 180, restingHR: 60)

    func testTimeInZoneRegularSamples() throws {
        // 前 5 分钟 150（75% → Z3），后 5 分钟 170（91.7% → Z5），每 5 秒一个
        let list = (0..<120).map { i in (Double(i) * 5, i < 60 ? 150.0 : 170.0) }
        let z = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples(list), start: t0, end: t0.addingTimeInterval(600),
                                                           model: model, source: .health))
        XCTAssertEqual(z.zoneSeconds[3], 300, accuracy: 1e-6)
        XCTAssertEqual(z.zoneSeconds[5], 300, accuracy: 1e-6)
        XCTAssertEqual(z.coveredSeconds, 600, accuracy: 1e-6)
        XCTAssertEqual(z.coverage, 1, accuracy: 1e-9)
        XCTAssertEqual(z.averageHR, 160, accuracy: 1e-6)
        XCTAssertEqual(z.maxObservedHR, 170)
        XCTAssertEqual(z.minObservedHR, 150)
        XCTAssertEqual(z.vigorousSeconds, 600, accuracy: 1e-6)
        XCTAssertEqual(z.seconds(inZones: 4...5), 300, accuracy: 1e-6)
        XCTAssertEqual(z.fraction(3), 0.5, accuracy: 1e-9)
        XCTAssertEqual(z.bucketSeconds, 5)
        XCTAssertEqual(z.series.count, 120)
        XCTAssertEqual(z.series.first, 150)
        XCTAssertEqual(z.series.last, 170)
    }

    func testTimeInZoneWithGap() throws {
        // 0–295 秒每 5 秒，之后断到 600 秒，600–895 秒每 5 秒；间隔超过 30 秒只算 30 秒
        let first: [(Double, Double)] = (0..<60).map { (Double($0) * 5, 150.0) }
        let second: [(Double, Double)] = (0..<60).map { (600 + Double($0) * 5, 150.0) }
        let list = first + second
        let z = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples(list), start: t0, end: t0.addingTimeInterval(900),
                                                           model: model, source: .health))
        XCTAssertEqual(z.coveredSeconds, 625, accuracy: 1e-6)
        XCTAssertEqual(z.durationSeconds, 900)
        XCTAssertLessThan(z.coverage, 0.75)
        XCTAssertTrue(z.series.contains(0), "断开的那段曲线没有数据")
    }

    func testTimeInZoneIrregularAndClipped() throws {
        // 不规则间隔：开始前 10 秒的样本算进开始后的部分；结束后的样本不算
        let list = [(-10.0, 100.0), (10, 150), (40, 150), (61, 200), (500, 150)]
        let z = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples(list), start: t0, end: t0.addingTimeInterval(70),
                                                           model: model, source: .health))
        // -10 的样本持续到 10 秒 → 开始后 10 秒；10–40（30 秒）；40–61（21 秒，未超过 30）；61–70（9 秒）
        XCTAssertEqual(z.coveredSeconds, 70, accuracy: 1e-6)
        let expected: Double = (1000 + 7650 + 1800) / 70.0
        XCTAssertEqual(z.averageHR, expected, accuracy: 1e-6)
        XCTAssertEqual(z.zoneSeconds[0], 10, accuracy: 1e-6)
        XCTAssertEqual(z.maxObservedHR, 200)
        // 无效值（< 25 或 > 250）忽略；不足 60 秒没有结果
        XCTAssertNil(HeartRateZoneSummary.compute(samples: samples([(0, 150), (20, 150)]), start: t0, end: t0.addingTimeInterval(40),
                                                  model: model, source: .health))
        XCTAssertNil(HeartRateZoneSummary.compute(samples: samples((0..<30).map { (Double($0) * 5, 300) }), start: t0,
                                                  end: t0.addingTimeInterval(150), model: model, source: .health))
    }

    func testBucketSizeAndRezone() throws {
        XCTAssertEqual(HeartRateZoneSummary.bucketSize(for: 1800), 5)
        XCTAssertEqual(HeartRateZoneSummary.bucketSize(for: 7200), 10)
        let z = try XCTUnwrap(TourDemo.heartRateZones(start: t0, minutes: 50, kind: .cardio))
        XCTAssertLessThanOrEqual(z.series.count, 720)
        // 改成 %最大心率后重新分区，总时长不变
        let r = z.rezoned(HeartRateZoneModel(maxHR: 180, restingHR: nil))
        XCTAssertEqual(r.method, .percentMax)
        XCTAssertEqual(r.zoneSeconds.reduce(0, +), z.zoneSeconds.reduce(0, +), accuracy: 30)
    }

    func testRecoveryDrops() throws {
        let z = try XCTUnwrap(TourDemo.heartRateZones(start: t0, minutes: 30, kind: .strength))
        let drops = z.recoveryDrops()
        XCTAssertGreaterThanOrEqual(drops.count, 5)
        XCTAssertTrue(drops.allSatisfy { $0 > 10 }, "示例数据每组后 1 分钟都明显回落：\(drops)")
        // 用做完每组的时间
        let anchors = (0..<10).map { t0.addingTimeInterval(Double($0) * 150 + 45) }
        XCTAssertGreaterThanOrEqual(z.recoveryDrops(anchors: anchors).count, 8)
        XCTAssertFalse(HeartRateInsight.lines(z, kind: .strength).isEmpty)
        XCTAssertFalse(HeartRateInsight.lines(z, kind: .cardio).isEmpty)
        XCTAssertFalse(HeartRateInsight.lines(z, kind: .hiit).isEmpty)
    }

    // MARK: Keytel

    func testKeytelSanityValues() {
        // 男 30 岁 80 kg 心率 140：(−55.0969 + 88.326 + 15.904 + 6.051) / 4.184 ≈ 13.19 千卡/分钟
        XCTAssertEqual(HeartRateEnergy.kcalPerMinute(heartRate: 140, weightKg: 80, age: 30, sex: .male), 13.19, accuracy: 0.01)
        // 女 30 岁 60 kg 心率 140：(−20.4022 + 62.608 − 7.578 + 2.22) / 4.184 ≈ 8.81
        XCTAssertEqual(HeartRateEnergy.kcalPerMinute(heartRate: 140, weightKg: 60, age: 30, sex: .female), 8.81, accuracy: 0.01)
        // 心率越高消耗越多；很低的心率不会算出负数
        XCTAssertGreaterThan(HeartRateEnergy.kcalPerMinute(heartRate: 160, weightKg: 80, age: 30, sex: .male),
                             HeartRateEnergy.kcalPerMinute(heartRate: 120, weightKg: 80, age: 30, sex: .male))
        XCTAssertEqual(HeartRateEnergy.kcalPerMinute(heartRate: 30, weightKg: 50, age: 20, sex: .male), 0)
    }

    func testKeytelWholeWorkoutRequiresCoverageAndIntensity() throws {
        let body = BodyMetrics(sex: .male, age: 30, heightCm: 178, weightKg: 80)
        let full = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples((0..<360).map { (Double($0) * 5, 140) }), start: t0,
                                                              end: t0.addingTimeInterval(1800), model: model, source: .health))
        XCTAssertEqual(try XCTUnwrap(HeartRateEnergy.kcal(full, body: body)), 13.189 * 30, accuracy: 0.5)
        // 只覆盖了 20%：不用
        let partial = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples((0..<72).map { (Double($0) * 5, 140) }), start: t0,
                                                                 end: t0.addingTimeInterval(1800), model: model, source: .health))
        XCTAssertNil(HeartRateEnergy.kcal(partial, body: body))
        // 平均心率太低：不用
        let low = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples((0..<360).map { (Double($0) * 5, 80) }), start: t0,
                                                             end: t0.addingTimeInterval(1800), model: model, source: .health))
        XCTAssertNil(HeartRateEnergy.kcal(low, body: body))
    }

    // MARK: 优先级

    func testEnergyPrecedenceDeviceWins() {
        let device = MeasuredWorkout(calories: 250, healthWorkoutID: nil, source: .watch, averageHeartRate: 130)
        let r1 = WorkoutMeasurement.energy(device: device, heartRateKcal: 400, metKcal: 300)
        XCTAssertEqual(r1.kcal, 250)
        XCTAssertEqual(r1.source, .device(MeasuredWorkout.watchSourceText))
        let r2 = WorkoutMeasurement.energy(device: nil, heartRateKcal: 400, metKcal: 300)
        XCTAssertEqual(r2.kcal, 400)
        XCTAssertEqual(r2.source, .heartRate)
        // 设备没测到消耗（0）：退到心率估算
        let zero = MeasuredWorkout(calories: 0, healthWorkoutID: UUID(), source: .watch, averageHeartRate: nil)
        XCTAssertEqual(WorkoutMeasurement.energy(device: zero, heartRateKcal: 400, metKcal: 300).source, .heartRate)
        XCTAssertEqual(WorkoutMeasurement.energy(device: nil, heartRateKcal: nil, metKcal: 300).source, .met)
        // 有设备实测时不算心率估算
        let z = TourDemo.heartRateZones(start: t0, minutes: 30, kind: .cardio)
        XCTAssertNil(HeartRateAnalysis.energyFallback(z, measured: true, body: UserProfile().body))
        XCTAssertNotNil(HeartRateAnalysis.energyFallback(z, measured: false, body: UserProfile().body))
    }

    func testFinishUsesHeartRateEnergyAndStoresZones() throws {
        let c = try ModelContainer(for: WorkoutSession.self, WorkoutRecord.self, WorkoutPlan.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        var e = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [WorkoutSet(weight: 60, reps: 8), WorkoutSet(weight: 60, reps: 8)])
        for i in e.sets.indices { e.sets[i].done = true }
        XCTAssertNotNil(e.sets[0].doneAt, "打勾记下完成时间")
        let start = Date.now.addingTimeInterval(-1800)
        let s = WorkoutSession(title: "上肢", exercises: [e], startedAt: start)
        s.endedAt = .now
        ctx.insert(s)
        let health = HealthKitManager.shared
        let autoSync = health.autoSync
        health.autoSync = false
        defer { health.autoSync = autoSync }
        let z = TourDemo.heartRateZones(start: start, minutes: 30, kind: .strength)
        let sum = SessionStore.finish(s, profile: UserProfile(), sessions: [s], context: ctx, health: health,
                                      zones: z, heartRateKcal: 321)
        XCTAssertEqual(sum.calories, 321)
        XCTAssertEqual(sum.source, HeartRateEnergy.sourceText)
        XCTAssertEqual(sum.setTimes.count, 2)
        let r = try XCTUnwrap(ctx.fetch(FetchDescriptor<WorkoutRecord>()).first)
        XCTAssertEqual(r.calories, 321)
        XCTAssertTrue(r.caloriesEdited)
        XCTAssertEqual(r.heartRateZones?.energyFromHeartRate, true)
        XCTAssertTrue(r.note.contains("消耗来源：" + HeartRateEnergy.sourceText))
        r.markEnergyNotFromHeartRate()
        XCTAssertNil(r.heartRateZones?.energyFromHeartRate)
        XCTAssertNotNil(r.heartRateZones)
    }

    // MARK: 旧数据

    func testMigrationDecode() throws {
        // 旧的运动记录没有区间数据
        let r = WorkoutRecord(exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 8, calories: 300)
        XCTAssertNil(r.heartRateZoneData)
        XCTAssertNil(r.heartRateZones)
        // 旧版组没有 doneAt
        let set = try JSONDecoder().decode(WorkoutSet.self, from: Data(#"{"id":"\#(UUID().uuidString)","kind":"working","weight":60,"reps":8,"seconds":0,"distanceKm":0,"done":true}"#.utf8))
        XCTAssertTrue(set.done)
        XCTAssertNil(set.doneAt)
        // 区间汇总：没有 energyFromHeartRate 键也能解码
        let z = try XCTUnwrap(TourDemo.heartRateZones(start: t0, minutes: 10, kind: .cardio))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(z)) as? [String: Any])
        json["energyFromHeartRate"] = nil
        let back = try JSONDecoder().decode(HeartRateZoneSummary.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(back.zoneSeconds, z.zoneSeconds)
        XCTAssertNil(back.energyFromHeartRate)
        // 手表的训练、计划：旧版本没有区间字段
        let f = WatchFinishedSession(uid: "u", title: "t", planWeekdayIndex: nil, startedAt: t0, endedAt: t0.addingTimeInterval(600),
                                     exercises: [], healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        var fj = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(f)) as? [String: Any])
        XCTAssertNil(fj["heartRateZones"])
        fj["heartRateZones"] = nil
        XCTAssertNil(try JSONDecoder().decode(WatchFinishedSession.self, from: JSONSerialization.data(withJSONObject: fj)).heartRateZones)
        // 存到记录上再读出来
        r.heartRateZones = z
        XCTAssertEqual(r.heartRateZones, z)
    }

    // MARK: 每周合计

    func testWeeklyTotals() throws {
        let cal = Calendar.mondayFirst
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 20))! // 周四
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: now)!.start
        let z = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples((0..<120).map { (Double($0) * 5, 130) }), start: t0,
                                                           end: t0.addingTimeInterval(600), model: model, source: .health))
        // 130 = 58% HRR → Z1、ACSM 中等
        XCTAssertEqual(z.zoneSeconds[1], 600, accuracy: 1e-6)
        XCTAssertEqual(z.moderateSeconds, 600, accuracy: 1e-6)
        let v = try XCTUnwrap(HeartRateZoneSummary.compute(samples: samples((0..<120).map { (Double($0) * 5, 175) }), start: t0,
                                                           end: t0.addingTimeInterval(600), model: model, source: .health))
        let list = [(thisWeek.addingTimeInterval(3600), z), (thisWeek.addingTimeInterval(86400), v),
                    (thisWeek.addingTimeInterval(-86400), z)]
        let weeks = HeartRateTotals.periods(list, count: 4, now: now)
        XCTAssertEqual(weeks.count, 4)
        XCTAssertEqual(weeks.last?.start, thisWeek)
        XCTAssertEqual(weeks.last?.workouts, 2)
        XCTAssertEqual(weeks.last?.z45Minutes ?? 0, 10, accuracy: 1e-6)
        XCTAssertEqual(weeks.last?.equivalentMinutes ?? 0, 10 + 2 * 10, accuracy: 1e-6, "WHO：高强度 1 分钟算 2 分钟中等")
        XCTAssertEqual(weeks[2].workouts, 1)
        XCTAssertEqual(weeks[0].workouts, 0)
        XCTAssertTrue(HeartRateTotals.whoText(weeks.last!).contains("150–300"))
        let months = HeartRateTotals.periods(list, component: .month, count: 2, now: now)
        XCTAssertEqual(months.last?.workouts, 3)
    }

    // MARK: 智能建议

    func testCoachSnapshotIncludesZones() throws {
        let z = try XCTUnwrap(TourDemo.heartRateZones(start: t0, minutes: 40, kind: .cardio))
        let recs = [CoachInputs.Record(date: t0, category: .cardio, minutes: 40, kcal: 300, distanceKm: 6, ascentM: 0,
                                       outdoor: false, fromSession: false, zones: z),
                    CoachInputs.Record(date: t0, category: .strength, minutes: 60, kcal: 300, distanceKm: 0, ascentM: 0,
                                       outdoor: false, fromSession: true)]
        let hr = try XCTUnwrap(CoachAggregator.heartRateStats(records: recs, weeks: 2))
        XCTAssertEqual(hr.sessions, 1)
        XCTAssertEqual(hr.weeklyZoneMinutes.count, 5)
        XCTAssertEqual(hr.method, "心率储备法")
        XCTAssertNotNil(hr.cardioAvgIntensityPct)
        XCTAssertNil(hr.strengthAvgIntensityPct)
        XCTAssertNil(CoachAggregator.heartRateStats(records: [recs[1]], weeks: 2))
    }
}
