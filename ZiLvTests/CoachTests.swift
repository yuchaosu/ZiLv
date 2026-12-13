import XCTest
@testable import ZiLv

/// 智能建议：统计摘要、模型回答解析、教练记忆、给其他页面的接口（不联网）
@MainActor
final class CoachTests: XCTestCase {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 20))!

    func day(_ n: Int, hour: Int = 18) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now.adding(days: -n))!
    }

    func profile() -> CoachInputs.ProfileInfo {
        .init(sex: .male, age: 31, heightCm: 178.4, weightKg: 80, targetWeightKg: 75, goal: .loseFat, experience: .intermediate,
              plannedDaysPerWeek: 3, dietMode: .standard, weeklyRateKg: 0.5)
    }

    func ex(_ name: String, _ sets: [(Double, Int)], warmup: Bool = false) -> SessionExercise {
        var e = SessionExercise(exercise: ExerciseLibrary.named(name)!, sets: sets.map { WorkoutSet(weight: $0.0, reps: $0.1, done: true) })
        if warmup { e.sets.insert(WorkoutSet(kind: .warmup, weight: 20, reps: 10, done: true), at: 0) }
        return e
    }

    func emptyInputs() -> CoachInputs {
        CoachInputs(profile: profile(), target: { _ in MacroTargets(calories: 2000, protein: 128, carbs: 200, fat: 60) })
    }

    /// 120 天：每周 3 次训练；深蹲前 8 周每周进步，之后停在 100 kg × 5；卧推一直进步
    func richInputs() -> CoachInputs {
        var i = emptyInputs()
        for n in stride(from: 119, through: 0, by: -1) where n % 7 == 1 || n % 7 == 3 || n % 7 == 5 {
            let week = (119 - n) / 7
            let squat = min(70 + Double(week) * 4, 100)
            let bench = 50 + Double(week) * 1.5
            i.sessions.append(.init(date: day(n), exercises: [ex("深蹲", [(squat, 5), (squat, 5), (squat, 5)], warmup: true),
                                                               ex("卧推", [(bench, 8), (bench, 8)])]))
            i.records.append(.init(date: day(n), category: .strength, minutes: 60, kcal: 300, distanceKm: 0, ascentM: 0,
                                   outdoor: false, fromSession: true))
        }
        for n in stride(from: 118, through: 0, by: -7) {
            i.records.append(.init(date: day(n), category: .cardio, minutes: 30, kcal: 250, distanceKm: 5, ascentM: 40,
                                   outdoor: true, fromSession: false))
        }
        for n in 1...120 {
            i.foods.append(.init(date: day(n, hour: 8), meal: .breakfast, kcal: 500, protein: 30, carbs: 60, fat: 15))
            i.foods.append(.init(date: day(n, hour: 12), meal: .lunch, kcal: 800, protein: 40, carbs: 90, fat: 30))
            if n % 2 == 0 { i.foods.append(.init(date: day(n, hour: 19), meal: .dinner, kcal: 700, protein: 40, carbs: 70, fat: 25)) }
        }
        for n in stride(from: 120, through: 0, by: -2) {
            i.weights.append(.init(date: day(n, hour: 7), kg: 85 - Double(120 - n) * 0.04, bodyFat: n % 10 == 0 ? 22 - Double(120 - n) * 0.02 : -1))
        }
        i.measurements = [.init(date: day(90), values: ["腰围": 90]), .init(date: day(5), values: ["腰围": 86.5])]
        i.barPaths = [.init(date: day(10), exercise: "深蹲", meanVelocity: 0.52, lossPct: 18)]
        return i
    }

    // MARK: 统计摘要

    func testEmptyDataEveryPeriod() {
        for p in CoachPeriod.allCases {
            let s = CoachAggregator.snapshot(p, inputs: emptyInputs(), now: now)
            XCTAssertTrue(s.isEmpty, p.title)
            XCTAssertEqual(s.training.sessions, 0)
            XCTAssertNil(s.diet.avgKcal)
            XCTAssertNil(s.body.startKg)
            XCTAssertNil(s.barPath)
            XCTAssertNil(s.cycle)
            XCTAssertEqual(s.profile.ageRange, "30-34")
            XCTAssertFalse(s.json.isEmpty)
        }
    }

    func testPeriodsCoverIncreasingRanges() {
        let i = richInputs()
        let snaps = CoachPeriod.allCases.map { CoachAggregator.snapshot($0, inputs: i, now: now) }
        XCTAssertEqual(snaps.map(\.days), [7, 30, 121, 121, 121])
        let counts = snaps.map(\.training.strengthSessions)
        XCTAssertEqual(counts[0], 3)
        XCTAssertEqual(counts, counts.sorted())
        XCTAssertEqual(counts[2], 51)          // 120 天内的全部训练
        XCTAssertEqual(counts[4], counts[2])
        // 每周 3 次 + 1 次有氧，计划 3 天
        XCTAssertEqual(snaps[2].training.cardio.sessions, 17)
        XCTAssertEqual(snaps[1].training.adherencePct.map { $0 >= 100 }, true)
        XCTAssertEqual(snaps[0].training.weeklySetsByPart["腿"], 9)     // 3 次 × 3 组，热身组不计
    }

    func testLiftTrendAndStall() {
        let s = CoachAggregator.snapshot(.month, inputs: richInputs(), now: now)
        let squat = s.training.lifts.first { $0.exercise == "深蹲" }!
        XCTAssertEqual(squat.firstE1RM, squat.lastE1RM)
        XCTAssertGreaterThanOrEqual(squat.weeksSinceProgress, 4)
        XCTAssertTrue(s.training.stalls.contains("深蹲"))
        XCTAssertFalse(s.training.stalls.contains("卧推"))
        let bench = s.training.lifts.first { $0.exercise == "卧推" }!
        XCTAssertGreaterThan(bench.lastE1RM, bench.firstE1RM)
        XCTAssertLessThanOrEqual(bench.trend.count, CoachAggregator.buckets)
        XCTAssertEqual(bench.trend, bench.trend.sorted())
    }

    func testUnilateralVolumeCountsBothSides() {
        var i = emptyInputs()
        var e = SessionExercise(exercise: ExerciseLibrary.named("保加利亚分腿蹲")!, sets: [WorkoutSet(weight: 10, reps: 10, done: true)])
        e.unilateralRaw = true     // 只记了一行：按两侧算
        i.sessions = [.init(date: day(1), exercises: [e])]
        let s = CoachAggregator.snapshot(.week, inputs: i, now: now)
        XCTAssertEqual(s.training.weeklyVolumeKgByPart["腿"], 200)
    }

    func testDietStats() {
        let s = CoachAggregator.snapshot(.month, inputs: richInputs(), now: now)
        XCTAssertEqual(s.diet.days, 29)
        XCTAssertEqual(s.diet.loggedDays, 29)
        XCTAssertEqual(s.diet.completenessPct, 100)
        // 一半天 1300、一半天 2000：目标 2000
        XCTAssertEqual(s.diet.kcalUnderPct.map { (45...55).contains($0) }, true)
        XCTAssertEqual(s.diet.avgTargetKcal, 2000)
        XCTAssertNotNil(s.diet.proteinGPerKg)
        XCTAssertEqual(s.diet.proteinTargetGPerKg, 1.6)
        XCTAssertEqual(s.diet.macroSplitPct?.values.reduce(0, +).isMultiple(of: 1), true)
        XCTAssertNil(s.diet.modeAdherencePct)
    }

    func testModeCheck() {
        var i = richInputs()
        i.modeCheck = .init(rule: "每日碳水 ≤ 150 g") { _, list in list.reduce(0) { $0 + $1.carbs } <= 150 }
        let s = CoachAggregator.snapshot(.month, inputs: i, now: now)
        XCTAssertEqual(s.diet.modeRule, "每日碳水 ≤ 150 g")
        XCTAssertEqual(s.diet.modeAdherencePct.map { (45...55).contains($0) }, true)
    }

    func testBodyStats() {
        let s = CoachAggregator.snapshot(.halfYear, inputs: richInputs(), now: now)
        XCTAssertLessThan(s.body.changeKgPerWeek ?? 0, 0)
        XCTAssertLessThan(s.body.endKg!, s.body.startKg!)
        XCTAssertLessThanOrEqual(s.body.trend?.count ?? 0, CoachAggregator.buckets + 1)
        XCTAssertNotNil(s.body.bodyFatEnd)
        XCTAssertEqual(s.body.measurementsCm?["腰围"], [90, 86.5])
        XCTAssertEqual(s.barPath?.first?.sessions, 1)
    }

    func testCycleOnlyAggregated() {
        var i = richInputs()
        i.cycle = .init(phase: { _ in .luteal }, currentPhase: .follicular, avgCycleLength: 29)
        let s = CoachAggregator.snapshot(.week, inputs: i, now: now)
        XCTAssertEqual(s.cycle?.sessionsByPhase, ["黄体期": 3])
        XCTAssertEqual(s.cycle?.currentPhase, "卵泡期")
    }

    func testPrivacyNoNamesNotesOrDates() {
        var i = richInputs()
        // 自建动作（不在动作库）的名字、备注不应出现
        var custom = ex("深蹲", [(60, 5)])
        custom.name = "张三的秘密动作"
        custom.note = "膝盖有点疼，私人备注"
        i.sessions.append(.init(date: day(2), exercises: [custom]))
        let snap = CoachAggregator.snapshot(.year, inputs: i, now: now)
        let store = CoachStore(url: nil)
        store.applyMemoryOps([.add(text: "深蹲停滞", kind: .training, surfaces: [.plan], evidence: "", confidence: .high, expiresInDays: nil)],
                             period: .month, now: now)
        let msg = CoachService.userMessage(snapshot: snap, memory: store.memoryPayload(now: now))
        for bad in ["张三", "秘密", "私人备注", "膝盖", "note", "name\"", "2026-", "2025-", "GeoPoint", "track"] {
            XCTAssertFalse(msg.contains(bad), bad)
        }
        XCTAssertTrue(msg.contains("\"snapshot\""))
        XCTAssertTrue(msg.contains("深蹲停滞"))
        XCTAssertNil(snap.training.lifts.first { $0.exercise.contains("张三") })
    }

    /// 发送量估算：一年数据（6 个动作、全部字段）+ 40 条记忆
    func testPayloadSize() {
        let snap = CoachAggregator.snapshot(.year, inputs: richInputs(), now: now)
        let store = CoachStore(url: nil)
        store.applyMemoryOps((0..<40).map { .add(text: "第\($0)条：深蹲估算 1RM 停在 100 kg 已 4 周，建议换个刺激", kind: .training,
                                                surfaces: [.plan, .workoutExercise], evidence: "近一月 6 次深蹲", confidence: .medium,
                                                expiresInDays: 60) }, period: .month, now: now)
        let empty = CoachService.userMessage(snapshot: snap, memory: [])
        let full = CoachService.userMessage(snapshot: snap, memory: store.memoryPayload(now: now))
        let system = CoachService.systemPrompt
        print("COACH_SIZE snapshot=\(empty.utf8.count)B/\(empty.count)ch memory40=\(full.count - empty.count)ch system=\(system.count)ch")
        print("COACH_SNAPSHOT \(snap.json)")
        XCTAssertLessThan(empty.count, 4000)
    }

    // MARK: 解析

    func testParseStub() throws {
        let r = try CoachParser.parse(CoachStub.response)
        XCTAssertEqual(r.training.count, 3)
        XCTAssertEqual(r.diet.count, 2)
        XCTAssertEqual(r.training[0].priority, .high)
        XCTAssertEqual(r.training[0].targets, [.plan, .workoutExercise])
        XCTAssertEqual(r.surfaces[.today] ?? nil, "今天记得把蛋白质吃够，早餐加个蛋。")
        XCTAssertEqual(r.surfaces[.cardio] ?? "x", nil)
        XCTAssertEqual(r.memoryOps.count, 3)
    }

    func testParseLenientAndMalformed() throws {
        XCTAssertThrowsError(try CoachParser.parse("抱歉，我无法回答"))
        XCTAssertThrowsError(try CoachParser.parse(#"{"training": [], "diet": []}"#))
        XCTAssertThrowsError(try CoachParser.parse(#"{"training": [{"title": "没有正文"}]}"#))
        XCTAssertThrowsError(try CoachParser.parse(#"{"training": [{"advice": "截断"#))
        let text = """
        ```json
        {"training": [{"advice": "多练背", "priority": 1, "targets": ["plan", "unknown_place"], "evidence": ["背 6 组", "胸 13 组"]}],
         "surfaces": {"today": {"advice": "练背日"}, "plan": {"no_change": true}, "bogus": "x"},
         "memory_ops": [{"op": "update"}, {"op": "resolve", "id": "m9"}, {"op": "explode", "id": "m1"}, {"op": "add", "text": "背弱", "kind": "weird"}]}
        ```
        """
        let r = try CoachParser.parse(text)
        let item = r.training[0]
        XCTAssertEqual(item.area, "训练")
        XCTAssertEqual(item.priority, .high)
        XCTAssertEqual(item.horizon, .short)
        XCTAssertEqual(item.targets, [.plan])
        XCTAssertEqual(item.evidence, "背 6 组；胸 13 组")
        XCTAssertEqual(r.surfaces[.today] ?? nil, "练背日")
        XCTAssertEqual(r.surfaces[.plan] ?? "x", nil)
        XCTAssertEqual(r.surfaces.count, CoachSurface.allCases.count)
        XCTAssertEqual(r.memoryOps, [.resolve(id: "m9", reason: ""),
                                     .add(text: "背弱", kind: .training, surfaces: [.general], evidence: "", confidence: .medium, expiresInDays: nil)])
    }

    // MARK: 教练记忆

    func testMemoryOps() {
        let s = CoachStore(url: nil)
        s.applyMemoryOps([.add(text: "深蹲停滞", kind: .training, surfaces: [.plan], evidence: "4 周", confidence: .high, expiresInDays: 30),
                          .add(text: "蛋白质偏低", kind: .diet, surfaces: [.diet], evidence: "", confidence: .medium, expiresInDays: nil),
                          .add(text: "深蹲停滞", kind: .training, surfaces: [.plan], evidence: "", confidence: .high, expiresInDays: nil)],
                         period: .month, now: now)
        XCTAssertEqual(s.state.memory.map(\.id), ["m1", "m2"])   // 重复内容不添加
        XCTAssertEqual(s.state.memory[0].expiresAt, now.addingTimeInterval(30 * 86400))

        s.applyMemoryOps([.update(id: "m1", text: "深蹲停滞 5 周", evidence: "5 周", surfaces: nil, confidence: nil, expiresInDays: nil),
                          .resolve(id: "m2", reason: "已达标"),
                          .update(id: "m99", text: "不存在", evidence: nil, surfaces: nil, confidence: nil, expiresInDays: nil),
                          .resolve(id: "m42", reason: ""),
                          .keep(id: "m77")], period: .week, now: now.adding(days: 7))
        XCTAssertEqual(s.state.memory.count, 2)
        XCTAssertEqual(s.state.memory[0].text, "深蹲停滞 5 周")
        XCTAssertEqual(s.state.memory[0].sourcePeriod, .week)
        XCTAssertEqual(s.state.memory[1].status, .resolved)
        XCTAssertEqual(s.state.memory[1].resolvedReason, "已达标")
        // 已解决的不能再更新
        s.applyMemoryOps([.update(id: "m2", text: "改", evidence: nil, surfaces: nil, confidence: nil, expiresInDays: nil)], period: nil, now: now)
        XCTAssertEqual(s.state.memory[1].text, "蛋白质偏低")
        // 过期的不再算活跃
        XCTAssertEqual(s.memoryPayload(now: now).count, 1)
        XCTAssertTrue(s.memoryPayload(now: now.adding(days: 40)).isEmpty)
    }

    func testMemoryCap() {
        let s = CoachStore(url: nil)
        s.setFeedbackFixture(now: now)
        s.applyMemoryOps((0..<50).map { .add(text: "条目\($0)", kind: .training, surfaces: [.plan], evidence: "",
                                             confidence: $0 < 10 ? .low : .high, expiresInDays: nil) }, period: .month, now: now)
        XCTAssertEqual(s.activeMemory.count, CoachStore.maxActiveMemory)
        // 先淘汰低置信度的，用户反馈的条目保留
        XCTAssertFalse(s.activeMemory.contains { $0.confidence == .low })
        XCTAssertTrue(s.activeMemory.contains { $0.fromUser })
        XCTAssertEqual(s.memoryPayload(now: now).count, CoachStore.maxActiveMemory)
    }

    func testModelCannotRewriteUserFeedback() {
        let s = CoachStore(url: nil)
        s.setFeedbackFixture(now: now)
        let id = s.state.memory[0].id
        s.applyMemoryOps([.update(id: id, text: "模型改写", evidence: nil, surfaces: nil, confidence: nil, expiresInDays: nil)], period: .month, now: now)
        XCTAssertNotEqual(s.state.memory[0].text, "模型改写")
    }

    // MARK: 反馈

    func testFeedbackBecomesMemory() throws {
        let s = CoachStore(url: nil)
        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "h", now: now)
        let item = s.result(for: .month)!.diet[0]
        s.setFeedback(.notApplicable, reason: "已经在做", itemID: item.id, period: .month, now: now)
        let fb = s.state.memory.last!
        XCTAssertEqual(fb.kind, .constraint)
        XCTAssertTrue(fb.fromUser)
        XCTAssertTrue(fb.text.contains(item.title) && fb.text.contains("已经在做"))
        XCTAssertEqual(fb.surfaces, item.targets)
        XCTAssertTrue(s.memoryPayload(now: now).contains { $0.id == fb.id && $0.fromUser == true })
        XCTAssertEqual(s.result(for: .month)!.diet[0].feedback, .notApplicable)

        // 改成有用：替换原来的反馈记忆
        s.setFeedback(.useful, itemID: item.id, period: .month, now: now)
        XCTAssertFalse(s.state.memory.contains { $0.id == fb.id })
        XCTAssertEqual(s.state.memory.last?.kind, .preference)
        // 撤销
        s.setFeedback(nil, itemID: item.id, period: .month, now: now)
        XCTAssertFalse(s.state.memory.contains { $0.fromUser })

        // 重新分析后同标题建议保留反馈
        s.setFeedback(.notApplicable, reason: "数据不准", itemID: item.id, period: .month, now: now)
        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "h2", now: now)
        XCTAssertEqual(s.result(for: .month)!.diet[0].feedback, .notApplicable)
    }

    func testPayloadExcludesDismissedAndResolved() {
        let s = CoachStore(url: nil)
        s.applyMemoryOps(["甲", "乙", "丙"].map { .add(text: $0, kind: .body, surfaces: [.weight], evidence: "", confidence: .medium, expiresInDays: nil) },
                         period: .month, now: now)
        s.dismissMemory(id: "m1", now: now)
        s.resolveMemory(id: "m2", now: now)
        XCTAssertEqual(s.memoryPayload(now: now).map(\.text), ["丙"])
        s.editMemory(id: "m3", text: "丙（我改过）", now: now)
        XCTAssertEqual(s.memoryPayload(now: now).first?.fromUser, true)
        s.reactivateMemory(id: "m2", now: now)
        XCTAssertEqual(Set(s.memoryPayload(now: now).map(\.text)), ["乙", "丙（我改过）"])
        s.clearMemory()
        XCTAssertTrue(s.memoryPayload(now: now).isEmpty)
    }

    // MARK: 给其他页面的接口

    func testHookFallsBackOnNoChange() throws {
        let s = CoachStore(url: nil)
        XCTAssertNil(CoachAdvice.text(for: .today, store: s, now: now))
        XCTAssertNil(CoachAdvice.items(for: .diet, store: s, now: now))
        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "h", now: now)
        XCTAssertEqual(CoachAdvice.text(for: .today, store: s, now: now), "今天记得把蛋白质吃够，早餐加个蛋。")
        XCTAssertNil(CoachAdvice.text(for: .cardio, store: s, now: now))           // no_change
        XCTAssertNil(CoachAdvice.text(for: .barPath, store: s, now: now))
        XCTAssertEqual(CoachAdvice.items(for: .diet, store: s, now: now)?.first?.priority, .high)
        XCTAssertNil(CoachAdvice.items(for: .barPath, store: s, now: now))
        XCTAssertEqual(CoachAdvice.memory(for: .workoutExercise, store: s, now: now).count, 1)
        // 过期
        XCTAssertNil(CoachAdvice.text(for: .today, store: s, now: now.adding(days: 31)))
        XCTAssertNil(CoachAdvice.items(for: .diet, store: s, now: now.adding(days: 31)))
        // 下一次分析改成 no_change：回到规则建议
        var r = try CoachParser.parse(CoachStub.response)
        r.surfaces[.today] = .some(nil)
        s.apply(r, period: .week, provider: "Kimi", model: "m", snapshotHash: "h", now: now)
        XCTAssertNil(CoachAdvice.text(for: .today, store: s, now: now))
        // 「不适用」的条目不返回
        let cardio = s.result(for: .week)!.training.first { $0.targets.contains(.cardio) }!
        s.setFeedback(.notApplicable, itemID: cardio.id, period: .week, now: now)
        let m = s.result(for: .month)!.training.first { $0.targets.contains(.cardio) }!
        s.setFeedback(.notApplicable, itemID: m.id, period: .month, now: now)
        XCTAssertNil(CoachAdvice.items(for: .cardio, store: s, now: now))
        // 用户关闭「在其他页面显示」
        UserDefaults.standard.set(false, forKey: CoachSettings.showInAppKey)
        defer { UserDefaults.standard.removeObject(forKey: CoachSettings.showInAppKey) }
        XCTAssertNil(CoachAdvice.items(for: .diet, store: s, now: now))
    }

    // MARK: 整体流程（假的模型）

    func testAnalyzeWithStubSender() async throws {
        let s = CoachStore(url: nil)
        s.applyMemoryOps([.add(text: "旧记忆", kind: .training, surfaces: [.plan], evidence: "", confidence: .high, expiresInDays: nil)],
                         period: .month, now: now)
        var sent = ""
        let r = try await CoachService.analyze(.month, inputs: richInputs(), store: s, now: now, provider: "Kimi", model: "k") { system, user in
            XCTAssertTrue(system.contains("no_change"))
            sent = user
            return CoachStub.response
        }
        XCTAssertTrue(sent.contains("旧记忆") && sent.contains("\"m1\""))
        XCTAssertTrue(sent.contains("近一月"))
        XCTAssertEqual(r.training.count, 3)
        XCTAssertEqual(s.result(for: .month)?.snapshotHash, CoachAggregator.snapshot(.month, inputs: richInputs(), now: now).hash)
        XCTAssertEqual(s.memoryPayload(now: now).count, 4)
        XCTAssertTrue(CoachView.ageText(r, now: now.adding(days: 3)).contains("基于近一月的数据，3 天前生成"))

        do {
            _ = try await CoachService.analyze(.week, inputs: emptyInputs(), store: s, now: now) { _, _ in XCTFail(); return "" }
            XCTFail()
        } catch CoachError.noData {}
        do {
            _ = try await CoachService.analyze(.week, inputs: richInputs(), store: s, now: now) { _, _ in "{\"oops\": 1}" }
            XCTFail()
        } catch CoachError.badResponse {}
        XCTAssertNil(s.result(for: .week))
    }

    func testPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "coach-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s = CoachStore(url: url)
        s.apply(try CoachParser.parse(CoachStub.response), period: .halfYear, provider: "Kimi", model: "m", snapshotHash: "h", now: now)
        let again = CoachStore(url: url)
        XCTAssertEqual(again.state, s.state)
        XCTAssertEqual(again.result(for: .halfYear)?.diet.count, 2)
    }

    // MARK: 原有建议框里的智能建议

    func testMergedPutsCoachFirstAndKeepsRules() throws {
        let rules = ["蛋白质偏低", "周末记录不完整"]
        let s = CoachStore(url: nil)
        // 没有分析过：原样返回规则建议
        XCTAssertEqual(CoachAdvice.merged(rules: rules, surface: .diet, store: s, now: now).map(\.text), rules)
        XCTAssertTrue(CoachAdvice.merged(rules: rules, surface: .diet, store: s, now: now).allSatisfy { $0.coach == nil })
        XCTAssertTrue(CoachAdvice.merged(rules: [], surface: .diet, store: s, now: now).isEmpty)

        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "", now: now)
        let m = CoachAdvice.merged(rules: rules, surface: .diet, store: s, now: now)
        XCTAssertEqual(m.map(\.text), ["蛋白质比目标少约 20%，优先补足。"] + rules)
        XCTAssertEqual(m.first?.coach?.source, .surface(.diet))
        XCTAssertEqual(m.dropFirst().map(\.coach), [nil, nil])
        // no_change 的页面：原样返回规则建议
        XCTAssertEqual(CoachAdvice.merged(rules: rules, surface: .barPath, store: s, now: now).map(\.text), rules)
        // 过期：原样返回
        XCTAssertEqual(CoachAdvice.merged(rules: rules, surface: .diet, store: s, now: now.adding(days: 40)).map(\.text), rules)
    }

    func testSurfaceFeedbackHidesLineAndBecomesMemory() throws {
        let s = CoachStore(url: nil)
        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "", now: now)
        let line = try XCTUnwrap(CoachAdvice.lines(for: .weight, store: s, now: now).first)
        s.setFeedback(.useful, line: line, now: now)
        XCTAssertEqual(CoachAdvice.lines(for: .weight, store: s, now: now).first?.feedback, .useful)
        XCTAssertTrue(s.activeMemory.contains { $0.fromUser && $0.kind == .preference && $0.surfaces == [.weight] })
        // 改成不适用：替换掉「有用」的记忆，这句不再显示，规则建议照常
        s.setFeedback(.notApplicable, reason: "数据不准", line: line, now: now)
        XCTAssertTrue(CoachAdvice.lines(for: .weight, store: s, now: now).isEmpty)
        XCTAssertFalse(s.activeMemory.contains { $0.fromUser && $0.kind == .preference })
        XCTAssertTrue(s.activeMemory.contains { $0.fromUser && $0.kind == .constraint && $0.text.contains("数据不准") })
        XCTAssertEqual(CoachAdvice.merged(rules: ["规则"], surface: .weight, store: s, now: now).map(\.text), ["规则"])
    }

    func testExerciseLinesMatchName() throws {
        let s = CoachStore(url: nil)
        s.apply(try CoachParser.parse(CoachStub.response), period: .month, provider: "Kimi", model: "m", snapshotHash: "", now: now)
        let squat = CoachAdvice.exerciseLines("深蹲", store: s, now: now)
        XCTAssertFalse(squat.isEmpty)
        XCTAssertLessThanOrEqual(squat.count, 3)
        XCTAssertEqual(squat.first?.source, .surface(.workoutExercise))
        XCTAssertTrue(squat.allSatisfy { $0.text.contains("深蹲") })
        XCTAssertTrue(CoachAdvice.exerciseLines("卧推", store: s, now: now).isEmpty)
        // 动作页里点「不适用」：建议条目也会被过滤
        let item = try XCTUnwrap(squat.first { if case .item = $0.source { return true }; return false })
        s.setFeedback(.notApplicable, reason: "不适合我", line: item, now: now)
        XCTAssertFalse(CoachAdvice.exerciseLines("深蹲", store: s, now: now).contains { $0.id == item.id })
    }

    // MARK: 智能建议的服务商

    func testProviderFallback() {
        // 选过且有 Key → 用它
        XCTAssertEqual(CoachSettings.resolveProvider(saved: .deepseek, current: .kimi, configured: [.kimi, .deepseek]), .deepseek)
        // 选过的没有 Key 了 → AI 设置当前的服务商
        XCTAssertEqual(CoachSettings.resolveProvider(saved: .claude, current: .kimi, configured: [.kimi, .deepseek]), .kimi)
        // 当前的也没有 Key → 第一个有 Key 的
        XCTAssertEqual(CoachSettings.resolveProvider(saved: .claude, current: .openai, configured: [.qwen, .deepseek]), .qwen)
        XCTAssertEqual(CoachSettings.resolveProvider(saved: nil, current: .openai, configured: [.deepseek]), .deepseek)
        // 都没有 Key → 不可用
        XCTAssertNil(CoachSettings.resolveProvider(saved: .kimi, current: .kimi, configured: []))
    }

    func testAnalyzerUsesCoachProvider() {
        let a = CoachService.analyzer(for: .deepseek)
        XCTAssertEqual(a.provider, .deepseek)
        XCTAssertEqual(a.model, AIProvider.deepseek.savedModel)
    }
}

private extension CoachStore {
    /// 一条用户反馈产生的记忆
    func setFeedbackFixture(now: Date) {
        apply(CoachResponse(summary: "", training: [CoachItem(area: "腿", title: "深蹲", advice: "多练", evidence: "", priority: .high,
                                                              horizon: .short, targets: [.plan])],
                            diet: [], surfaces: [:], memoryOps: []),
              period: .month, provider: "", model: "", snapshotHash: "", now: now)
        setFeedback(.notApplicable, reason: "不想被提醒", itemID: result(for: .month)!.training[0].id, period: .month, now: now)
    }
}
