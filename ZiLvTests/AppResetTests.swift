import XCTest
import SwiftData
@testable import ZiLv

/// 「初始化紫律」：只用内存数据库、独立的 UserDefaults、临时目录和假的密钥存储，不碰真实数据
@MainActor
final class AppResetTests: XCTestCase {

    // MARK: 模型清单

    /// 源码里所有 @Model 类都必须在 AppSchema.models 里（新增模型忘了加，初始化就会漏删）
    func testSchemaCoversEveryModelInSource() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var found = Set<String>()
        let regex = try NSRegularExpression(pattern: #"@Model\s+(?:public\s+|final\s+)*class\s+(\w+)"#)
        for dir in ["ZiLv", "Shared"] {
            let e = try XCTUnwrap(FileManager.default.enumerator(at: root.appending(path: dir), includingPropertiesForKeys: nil))
            for case let url as URL in e where url.pathExtension == "swift" {
                let s = try String(contentsOf: url, encoding: .utf8)
                for m in regex.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    if let r = Range(m.range(at: 1), in: s) { found.insert(String(s[r])) }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(found.count, 15, "应在源码里找到全部 @Model 类")
        let listed = Set(AppSchema.models.map { String(describing: $0) })
        XCTAssertEqual(found.subtracting(listed), [], "这些 @Model 没加进 AppSchema.models，初始化会漏删")
        XCTAssertEqual(listed.subtracting(found), [])
    }

    // MARK: 记录

    /// 每种模型各插入一条（新增模型时这里也要加，否则下面的覆盖断言失败）
    private func seed(_ c: ModelContext) -> Set<String> {
        let objects: [any PersistentModel] = [
            UserProfile(),
            FoodEntry(meal: .lunch, name: "米饭", grams: 100, calories: 116, protein: 2.6, carbs: 25.9, fat: 0.3, source: .manual),
            WorkoutRecord(exerciseName: "跑步", category: .cardio, durationMinutes: 30, met: 8, calories: 300),
            WeightRecord(weightKg: 70),
            WorkoutPlan(goal: .keepFit, title: "计划", summary: "", days: []),
            CustomFood(name: "燕麦奶", per100: Per100(kcal: 46, protein: 1, carbs: 6.6, fat: 1.5)),
            Recipe(name: "番茄炒蛋", ingredients: [], servings: 2),
            RecipeBatch(ingredients: []),
            CustomExercise(name: "自定义动作", category: .strength, met: 5, muscles: [.chest]),
            WorkoutSession(title: "上肢"),
            BarPathSession(exerciseName: "卧推", weightKg: 60, videoFilename: "a.mov", fps: 30, videoWidth: 1080,
                           videoHeight: 1920, plateDiameterCm: 45, pixelsPerMetre: 500, points: []),
            PeriodDay(date: .now, flow: .medium),
            OutdoorRoute(name: "环湖", path: [GeoPoint(lat: 39.9, lon: 116.4), GeoPoint(lat: 39.91, lon: 116.41)],
                         mode: .oneWay, source: .planned),
            BodyMeasurement(),
            ExerciseGroup(name: "胸"),
            BuiltInFoodPhoto(key: "鸡蛋", photoData: Data([1, 2, 3])),
        ]
        objects.forEach { c.insert($0) }
        try? c.save()
        return Set(objects.map { String(describing: type(of: $0)) })
    }

    private func count<T: PersistentModel>(_ t: T.Type, _ c: ModelContext) -> Int { (try? c.fetchCount(FetchDescriptor<T>())) ?? -1 }

    private func counts(_ c: ModelContext) -> [String: Int] {
        var out: [String: Int] = [:]
        for m in AppSchema.models { out[String(describing: m)] = count(m, c) }
        return out
    }

    func testResetDeletesEveryModelType() throws {
        let container = try ModelContainer(for: AppSchema.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let c = container.mainContext
        let seeded = seed(c)
        XCTAssertEqual(seeded, Set(AppSchema.models.map { String(describing: $0) }), "测试要给每种模型都插入数据")
        XCTAssertTrue(counts(c).values.allSatisfy { $0 >= 1 }, "\(counts(c))")

        let deleted = try AppReset.deleteAllRecords(c)
        XCTAssertGreaterThanOrEqual(deleted, AppSchema.models.count)
        XCTAssertTrue(counts(c).values.allSatisfy { $0 == 0 }, "初始化后还有数据：\(counts(c))")

        // 新上下文读到的也是空的（已保存）
        XCTAssertTrue(counts(ModelContext(container)).values.allSatisfy { $0 == 0 })
        // 再执行一次不出错
        XCTAssertEqual(try AppReset.deleteAllRecords(c), 0)
    }

    // MARK: 设置与偏好

    func testDefaultsClearedAndLaunchMarkersRestored() throws {
        let suite = "AppResetTests-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        d.set(2, forKey: TutorialState.seenVersionKey)
        d.set(true, forKey: TutorialState.chapterKey("quickStart"))
        d.set("lb", forKey: "trainingWeightUnit")
        d.set(false, forKey: "health_auto_sync")
        d.set(Data([1, 2, 3]), forKey: "anything")

        AppReset.clearDefaults(d, domain: suite)
        XCTAssertNil(d.object(forKey: TutorialState.seenVersionKey))
        XCTAssertNil(d.object(forKey: "health_auto_sync"))
        XCTAssertNil(d.object(forKey: "anything"))
        XCTAssertTrue(d.persistentDomain(forName: suite)?.isEmpty ?? true)
        // 引导回到从没看过：下次进入主界面先问要不要走引导
        XCTAssertEqual(TutorialState(defaults: d).launchAction(), .offerTour)

        AppReset.restoreLaunchMarkers(d)
        XCTAssertEqual(d.integer(forKey: ExerciseRenames.versionKey), ExerciseRenames.currentVersion, "迁移标记要补回，免得新数据再被迁移")
    }

    // MARK: 文件

    func testClearFilesKeepsOnlyProtectedItems() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "AppResetTests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let support = root.appending(path: "Application Support")
        let docs = root.appending(path: "Documents")
        for dir in [support.appending(path: "Coach"), support.appending(path: "BodyPhotos"), docs.appending(path: "BarPath")] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        for f in [support.appending(path: "default.store"), support.appending(path: "default.store-wal"),
                  support.appending(path: "Coach/coach.json"), docs.appending(path: "BarPath/a.mov"), docs.appending(path: "x.gpx")] {
            try Data([0]).write(to: f)
        }
        let removed = AppReset.clearFiles([
            AppReset.FileTarget(directory: support, keepPrefixes: ["default.store"]),
            AppReset.FileTarget(directory: docs),
        ])
        XCTAssertEqual(removed, 4)
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: support.path)), ["default.store", "default.store-wal"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: docs.path), [])
    }

    func testAppFileTargetsProtectDatabaseAndPreferences() {
        let group = URL(fileURLWithPath: "/tmp/group")
        let t = AppReset.appFileTargets(bundleID: "com.ycsu.ZiLv", groupContainer: group)
        let support = t.first { $0.directory == URL.applicationSupportDirectory }
        XCTAssertEqual(support?.keeps("default.store"), true)
        XCTAssertEqual(support?.keeps("default.store-shm"), true)
        XCTAssertEqual(support?.keeps("Coach"), false)
        XCTAssertEqual(support?.keeps("BodyPhotos"), false)
        XCTAssertEqual(support?.keeps("PendingRestore"), false, "待恢复的备份也要删，否则重启后会被恢复")
        XCTAssertEqual(t.first { $0.directory == URL.cachesDirectory }?.keeps("ZiLvMapTiles"), false)
        XCTAssertEqual(t.first { $0.directory == URL.documentsDirectory }?.keeps("BarPath"), false)
        XCTAssertEqual(t.first { $0.directory == URL.libraryDirectory }?.keeps("Preferences"), true)
        XCTAssertEqual(t.first { $0.directory == group }?.keeps("Library"), true)
        XCTAssertEqual(t.first { $0.directory == group.appending(path: "Library") }?.keeps("Preferences"), true)
        XCTAssertEqual(t.first { $0.directory == group.appending(path: "Library") }?.keeps("Caches"), false)
    }

    // MARK: 密钥

    final class FakeSecrets: SecretStore {
        var items = ["kimi_api_key": "sk-1", "ai_key_openai": "sk-2"]
        func removeAll() { items.removeAll() }
    }

    func testSecretsCleared() {
        let s = FakeSecrets()
        let store: SecretStore = s
        store.removeAll()
        XCTAssertTrue(s.items.isEmpty)
    }

    // MARK: 二次确认

    func testConfirmationPhrase() {
        XCTAssertTrue(AppReset.confirmationMatches("初始化"))
        XCTAssertTrue(AppReset.confirmationMatches("  初始化 \n"))
        XCTAssertFalse(AppReset.confirmationMatches(""))
        XCTAssertFalse(AppReset.confirmationMatches("初始"))
        XCTAssertFalse(AppReset.confirmationMatches("初始化紫律"))
        XCTAssertFalse(AppReset.confirmationMatches("確定"))
    }

    func testBlockers() {
        XCTAssertNil(AppReset.blocker(activeWorkouts: 0, phoneLiveWorkout: false, busy: [], watchLive: false, tutorialActive: false))
        XCTAssertNotNil(AppReset.blocker(activeWorkouts: 1, phoneLiveWorkout: false, busy: [], watchLive: false, tutorialActive: false))
        XCTAssertNotNil(AppReset.blocker(activeWorkouts: 0, phoneLiveWorkout: true, busy: [], watchLive: false, tutorialActive: false))
        XCTAssertEqual(AppReset.blocker(activeWorkouts: 0, phoneLiveWorkout: false, busy: ["outdoorSession"], watchLive: false, tutorialActive: false),
                       "正在户外记录，结束后才能初始化。")
        XCTAssertNotNil(AppReset.blocker(activeWorkouts: 0, phoneLiveWorkout: false, busy: [], watchLive: true, tutorialActive: false))
        XCTAssertEqual(AppReset.blocker(activeWorkouts: 1, phoneLiveWorkout: false, busy: [], watchLive: false, tutorialActive: true),
                       "正在进行使用指南，结束引导后才能初始化。")
    }

    /// 确认后先进入「正在初始化」（根视图换成进度页），重复点击不会再开始一次
    func testCenterPhases() {
        let c = AppResetCenter()
        XCTAssertEqual(c.phase, .idle)
        c.start()
        XCTAssertEqual(c.phase, .resetting)
        c.start()
        XCTAssertEqual(c.phase, .resetting)
        c.finish()
        XCTAssertEqual(c.phase, .idle)
    }
}
