import XCTest
import SwiftData
@testable import ZiLv

/// 动作变体：数据持久化与迁移默认值、手表数据兼容、别名 / 变体解析、历史连续与按变体筛选、动作库完整性
@MainActor
final class VariantTests: XCTestCase {
    private func done(_ w: Double, _ r: Int) -> WorkoutSet { WorkoutSet(weight: w, reps: r, done: true) }

    private func session(_ daysAgo: Int, _ items: [SessionExercise]) -> WorkoutSession {
        let d = Date().addingTimeInterval(Double(-daysAgo) * 86400)
        let s = WorkoutSession(title: "t", exercises: items, startedAt: d)
        s.endedAt = d.addingTimeInterval(3600)
        return s
    }

    private func exercise(_ name: String, variant: String? = nil, _ sets: [WorkoutSet]) -> SessionExercise {
        var e = SessionExercise(exercise: ExerciseLibrary.named(name)!.withVariant(variant), sets: sets)
        e.name = name
        return e
    }

    // MARK: - 持久化与迁移默认值

    func testSessionExerciseVariantRoundTripAndOldDataDefaults() throws {
        var e = SessionExercise(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("V把"), sets: [done(50, 10)])
        XCTAssertEqual(e.variant, "V把")
        XCTAssertEqual(e.displayName, "坐姿划船 · V把")
        let data = try JSONEncoder().encode([e])
        let back = try JSONDecoder().decode([SessionExercise].self, from: data)
        XCTAssertEqual(back.first?.variant, "V把")

        // 旧数据没有 variant 键：解码为 nil（= 标准）
        var obj = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(e)) as! [String: Any]
        obj.removeValue(forKey: "variant")
        let old = try JSONDecoder().decode(SessionExercise.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(old.variant)
        XCTAssertNil(old.effectiveVariant)
        XCTAssertEqual(old.displayName, "坐姿划船")

        // WorkoutSession 里保存后读回
        let s = WorkoutSession(exercises: [e])
        XCTAssertEqual(s.exercises.first?.variant, "V把")
        e.setVariant(nil)
        XCTAssertNil(e.variant)
    }

    func testLegacyVariantNameResolvesWithoutMigration() {
        // 旧版本把「宽距卧推」当独立动作记录：现在解析为「卧推 · 宽距」，历史连续
        var e = SessionExercise(exercise: ExerciseLibrary.named("卧推")!, sets: [done(60, 8)])
        e.name = "宽距卧推"
        XCTAssertEqual(e.baseName, "卧推")
        XCTAssertEqual(e.effectiveVariant, "宽距")
        XCTAssertEqual(e.displayName, "卧推 · 宽距")
        // 换成标准：名字改回标准动作名，不再隐含变体
        e.setVariant(nil)
        XCTAssertEqual(e.name, "卧推")
        XCTAssertNil(e.effectiveVariant)
    }

    func testPlanExerciseVariantDecodesOldData() throws {
        var pe = PlanExercise(from: ExerciseLibrary.named("坐姿划船")!.withVariant("宽握"))
        XCTAssertEqual(pe.variant, "宽握")
        XCTAssertEqual(pe.displayName, "坐姿划船 · 宽握")
        var obj = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(pe)) as! [String: Any]
        obj.removeValue(forKey: "variant")
        let old = try JSONDecoder().decode(PlanExercise.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(old.variant)
        pe.name = "单臂绳索划船"; pe.variant = nil
        XCTAssertEqual(pe.effectiveVariant, "单臂", "旧计划里的变体全名")
        XCTAssertTrue(pe.isUnilateral, "单臂变体按单侧记录")
    }

    func testCustomExerciseNewFieldsHaveDefaults() throws {
        let c = try ModelContainer(for: CustomExercise.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(c)
        let ex = CustomExercise(name: "我的划船", category: .strength, met: 5, muscles: [.lats])
        ctx.insert(ex)
        try ctx.save()
        let fetched = try ctx.fetch(FetchDescriptor<CustomExercise>()).first!
        XCTAssertEqual(fetched.variants, [])
        XCTAssertEqual(fetched.aliases, [])
        XCTAssertNil(fetched.unilateralDefault)

        fetched.variants = [" 宽握 ", "窄握", "宽握", ""]
        fetched.aliases = ["自定义划船"]
        fetched.unilateralDefault = true
        try ctx.save()
        XCTAssertEqual(fetched.variants, ["宽握", "窄握"], "去空白、去重")
        let e = fetched.asExercise
        XCTAssertEqual(e.variants, ["宽握", "窄握"])
        XCTAssertTrue(e.isUnilateral)
        XCTAssertTrue(ExerciseLibrary.matches(e, query: "自定义"))
        XCTAssertEqual(ExerciseLibrary.match(e, query: "窄握"), .some("窄握"))
    }

    func testEnumFallbacksForUnknownRawValues() {
        XCTAssertEqual(BodyPart.from("somethingNew"), .fullBody)
        XCTAssertEqual(BodyPart(rawValue: "neck"), .neck)
        XCTAssertEqual(Equipment(rawValue: "trx"), .trx)
        let c = CustomExercise(name: "x", category: .strength, met: 3, muscles: [])
        c.bodyPartRaw = "fromTheFuture"; c.equipmentRaw = "fromTheFuture"
        XCTAssertEqual(c.bodyPart, .fullBody)
        XCTAssertEqual(c.equipment, .none)
        // 原有原始值不变
        XCTAssertEqual(BodyPart.chest.rawValue, "chest")
        XCTAssertEqual(Equipment.band.rawValue, "band")
    }

    // MARK: - 手表数据兼容

    func testWatchPayloadsDecodeWithoutVariantFields() throws {
        let pe = WatchPlanExercise(name: "坐姿划船", recordType: .weightReps, sets: 3, reps: 10, seconds: 0, restSeconds: 90,
                                   met: 5, isStrength: true, healthActivityRaw: 50, prescription: "3 组",
                                   variant: "V把", variantOptions: ["宽握", "V把"])
        var obj = try JSONSerialization.jsonObject(with: WatchCoding.encode(pe)!) as! [String: Any]
        XCTAssertNotNil(obj["variant"])
        obj.removeValue(forKey: "variant"); obj.removeValue(forKey: "variantOptions")
        let old = WatchCoding.decode(WatchPlanExercise.self, from: try JSONSerialization.data(withJSONObject: obj))
        XCTAssertNotNil(old, "旧版本 iPhone 发来的计划能解码")
        XCTAssertNil(old?.variant)
        XCTAssertEqual(old?.displayName, "坐姿划船")

        let fe = WatchFinishedExercise(name: "坐姿划船", recordType: .weightReps, restSeconds: 90, sets: [WatchSetDTO(weight: 50, reps: 10, done: true)],
                                       variant: "宽握")
        var fobj = try JSONSerialization.jsonObject(with: WatchCoding.encode(fe)!) as! [String: Any]
        fobj.removeValue(forKey: "variant")
        let oldF = WatchCoding.decode(WatchFinishedExercise.self, from: try JSONSerialization.data(withJSONObject: fobj))
        XCTAssertNotNil(oldF)
        XCTAssertNil(oldF?.variant)

        // 旧版本只认识原有字段：新数据多出的键会被忽略
        struct OldFinished: Decodable { var name: String; var restSeconds: Int; var sets: [WatchSetDTO] }
        XCTAssertNotNil(WatchCoding.decode(OldFinished.self, from: WatchCoding.encode(fe)))
    }

    func testWatchMappingCarriesVariant() {
        var pe = PlanExercise(from: ExerciseLibrary.named("坐姿划船")!)
        pe.variant = "V把"
        let w = WatchPayloadMapper.exercise(pe)!
        XCTAssertEqual(w.variant, "V把")
        XCTAssertTrue(w.variantOptions?.contains("V把") ?? false)
        XCTAssertEqual(w.displayName, "坐姿划船 · V把")

        // 手表结束的训练 → iPhone
        let f = WatchFinishedSession(uid: "u1", title: "t", planWeekdayIndex: nil, startedAt: .now, endedAt: .now,
                                     exercises: [WatchFinishedExercise(name: "坐姿划船", recordType: .weightReps, restSeconds: 90,
                                                                       sets: [WatchSetDTO(weight: 50, reps: 10, done: true)], variant: "宽握")],
                                     healthWorkoutUUID: nil, activeEnergyKcal: 0, averageHeartRate: nil)
        XCTAssertEqual(WatchPayloadMapper.workoutSession(from: f).exercises.first?.variant, "宽握")

        // iPhone 训练 ⇄ 手表镜像：变体来回不丢
        let se = SessionExercise(exercise: ExerciseLibrary.named("坐姿划船")!.withVariant("单臂"))
        let watch = PhoneSessionBridge.watchExercises([se])
        XCTAssertEqual(watch.first?.variant, "单臂")
        XCTAssertEqual(watch.first?.variantOptions, ExerciseLibrary.builtinVariants(of: "坐姿划船"))
        var changed = watch
        changed[0].variant = "窄握"
        XCTAssertEqual(PhoneSessionBridge.sessionExercises(changed, existing: [se]).first?.variant, "窄握")
    }

    // MARK: - 别名 / 变体解析与搜索

    func testAliasAndVariantResolution() {
        XCTAssertEqual(ExerciseLibrary.resolve("杠铃卧推"), ExerciseRef(base: "卧推", variant: nil))
        XCTAssertEqual(ExerciseLibrary.resolve("卧推"), ExerciseRef(base: "卧推", variant: nil))
        // 半角括号 / 空格不同也能认出
        XCTAssertEqual(ExerciseLibrary.resolve("拉杆坐姿划船（宽握）"), ExerciseRef(base: "坐姿划船", variant: "宽握"))
        XCTAssertEqual(ExerciseLibrary.resolve("拉杆坐姿划船 (宽握)"), ExerciseRef(base: "坐姿划船", variant: "宽握"))
        XCTAssertEqual(ExerciseLibrary.resolve("V-bar 下拉"), ExerciseRef(base: "高位下拉", variant: "V把"))
        XCTAssertEqual(ExerciseLibrary.resolve("哑铃甩-tabata")?.base, "壶铃摇摆")
        XCTAssertNil(ExerciseLibrary.resolve("不存在的动作"))
        XCTAssertEqual(ExerciseLibrary.canonicalName("不存在的动作"), "不存在的动作")
        XCTAssertEqual(ExerciseLibrary.named("宽距卧推")?.name, "卧推")
    }

    func testSearchFindsBaseAndPreselectsVariant() {
        let row = ExerciseLibrary.named("坐姿划船")!
        XCTAssertEqual(ExerciseLibrary.match(row, query: "坐姿"), .some(nil), "名字匹配：不预选变体")
        XCTAssertEqual(ExerciseLibrary.match(row, query: "宽握"), .some("宽握"), "变体名")
        XCTAssertEqual(ExerciseLibrary.match(row, query: "拉杆坐姿划船(窄握)"), .some("窄握"), "变体全名")
        XCTAssertEqual(ExerciseLibrary.match(ExerciseLibrary.named("高位下拉")!, query: "v-bar"), .some("V把"))
        // match 返回 String??：外层 nil = 不匹配（.some(nil) 是名字匹配），所以比较外层
        XCTAssertTrue(ExerciseLibrary.match(row, query: "卧推") == .none, "不匹配")
        XCTAssertTrue(ExerciseLibrary.matches(ExerciseLibrary.named("卧推")!, query: "杠铃卧推"), "别名")

        // 从搜索结果选中：训练里带上变体；单臂变体自动单侧
        let picked = SessionExercise(exercise: row.withVariant("单臂"))
        XCTAssertEqual(picked.variant, "单臂")
        XCTAssertTrue(picked.isUnilateral)
        var plain = SessionExercise(exercise: row)
        XCTAssertFalse(plain.isUnilateral)
        plain.setVariant("单臂")
        XCTAssertTrue(plain.isUnilateral, "换成单臂变体时打开单侧")
        plain.setVariant("宽握")
        XCTAssertFalse(plain.isUnilateral)
    }

    // MARK: - 历史连续与按变体筛选

    func testHistoryContinuousAcrossVariantsWithFilter() {
        let ss = [
            session(1, [exercise("坐姿划船", variant: "V把", [done(60, 10)])]),
            session(3, [exercise("坐姿划船", [done(55, 10)])]),
            session(5, [exercise("单臂绳索划船", [done(25, 12)])]),  // 旧数据：变体全名
            session(7, [exercise("坐姿划船", variant: "V把", [done(70, 5)])]),
        ]
        let all = SessionStore.history(of: "坐姿划船", in: ss)
        XCTAssertEqual(all.count, 4, "所有变体连续")
        XCTAssertEqual(SessionStore.history(of: "坐姿划船", in: ss, variant: .only("V把")).count, 2)
        XCTAssertEqual(SessionStore.history(of: "坐姿划船", in: ss, variant: .only(nil)).count, 1)
        XCTAssertEqual(SessionStore.history(of: "坐姿划船", in: ss, variant: .only("单臂")).count, 1)
        XCTAssertEqual(SessionStore.history(of: "单臂绳索划船", in: ss).count, 4, "用旧名查也归到同一个动作")

        // 个人纪录按动作归并
        let prs = PersonalRecords.all(ss)
        XCTAssertEqual(prs.filter { $0.name == "坐姿划船" }.count, 1)
        XCTAssertEqual(prs.first { $0.name == "坐姿划船" }?.maxWeight, 70)

        // 各变体最佳
        let by = SessionStore.bestByVariant(all)
        XCTAssertEqual(Set(by.map { $0.variant ?? "标准" }), ["V把", "标准", "单臂"])
        XCTAssertEqual(by.first { $0.variant == "V把" }?.maxWeight, 70)
        XCTAssertEqual(by.first { $0.variant == "V把" }?.count, 2)

        // 估算 1RM：默认全部，筛选后只算该变体
        let best = SessionStore.best1RM("坐姿划船", sessions: ss, excluding: "")
        let bestStd = SessionStore.best1RM("坐姿划船", sessions: ss, excluding: "", variant: .only(nil))
        XCTAssertGreaterThan(best, bestStd)

        // 上次成绩：优先同一变体，没有再用最近一次
        XCTAssertEqual(SessionStore.previousSet("坐姿划船", variant: "V把", index: 0, sessions: ss, excluding: "")?.weight, 60)
        XCTAssertEqual(SessionStore.previousSet("坐姿划船", variant: nil, index: 0, sessions: ss, excluding: "")?.weight, 55)
        XCTAssertEqual(SessionStore.previousSet("坐姿划船", variant: "窄握", index: 0, sessions: ss, excluding: "")?.weight, 60)
    }

    // MARK: - 动作库完整性

    func testLibraryIntegrity() {
        let all = ExerciseLibrary.all
        XCTAssertGreaterThan(all.count, 300)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count, "动作名唯一")
        XCTAssertEqual(Set(all.map { ExerciseLibrary.normalize($0.name) }).count, all.count, "忽略空格 / 括号后仍唯一")
        let names = Set(all.map(\.name))
        for e in all {
            let g = ExerciseGuides.guide(for: e.name)
            XCTAssertNotNil(g, "缺少指导：\(e.name)")
            XCTAssertFalse(g?.steps.isEmpty ?? true, "指导没有步骤：\(e.name)")
            XCTAssertFalse(g?.summary.isEmpty ?? true, e.name)
            XCTAssertGreaterThan(e.met, 0, e.name)
            XCTAssertTrue(BodyPart.allCases.contains(e.bodyPart))
            XCTAssertTrue(Equipment.allCases.contains(e.equipment))
            XCTAssertTrue(RecordType.allCases.contains(e.recordType))
            if [.flexibility, .warmup].contains(e.bodyPart) { XCTAssertNotEqual(e.recordType, .weightReps, "拉伸 / 热身不记重量：\(e.name)") }
            XCTAssertEqual(ExerciseLibrary.named(e.name)?.name, e.name)
            XCTAssertEqual(Set(e.variants).count, e.variants.count, "变体不重复：\(e.name)")
            for v in e.variants { XCTAssertFalse(v.isEmpty || v.contains(" · "), "\(e.name) 变体名：\(v)") }
        }
        // 每个别名 / 变体全名都能解析到存在的动作，变体在该动作的变体列表里
        for (name, ref) in ExerciseLibrary.nameEntries {
            XCTAssertFalse(names.contains(name), "名称表里的名字与动作重名：\(name)")
            XCTAssertTrue(names.contains(ref.base), "\(name) → 不存在的 \(ref.base)")
            XCTAssertEqual(ExerciseLibrary.resolve(name), ref, name)
            if let v = ref.variant { XCTAssertTrue(ExerciseLibrary.builtinVariants(of: ref.base).contains(v), "\(name)：\(ref.base) 没有变体 \(v)") }
        }
        // 新增部位 / 器械都有动作
        for p in [BodyPart.neck, .warmup, .flexibility] { XCTAssertFalse(ExerciseLibrary.byPart(p).isEmpty, p.title) }
        XCTAssertTrue(all.contains { $0.equipment == .trx })
        XCTAssertTrue(all.contains { $0.equipment == .other })
        // 单侧默认
        XCTAssertTrue(ExerciseLibrary.named("单腿罗马尼亚硬拉")!.isUnilateral)
        XCTAssertTrue(ExerciseLibrary.named("登阶")!.isUnilateral)
        XCTAssertFalse(ExerciseLibrary.named("坐姿划船")!.isUnilateral)
    }

    func testEverySourceNameResolves() {
        var count = 0
        for line in SourceExerciseNames.table.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 2 else { continue }
            count += 1
            let ref = ExerciseLibrary.resolve(f[0])
            XCTAssertNotNil(ref, "无法识别：\(f[0])")
            XCTAssertEqual(ref?.base, f[1], f[0])
            XCTAssertEqual(ref?.variant, f.count > 2 && !f[2].isEmpty ? f[2] : nil, f[0])
        }
        XCTAssertGreaterThan(count, 1200)
    }
}
